import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:mediapipe_vision/mediapipe_vision.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  runApp(const MaterialApp(home: SignTest(), debugShowCheckedModeBanner: false));
}

const letters = 'ABCDEFGHIKLMNOPQRSTUVWXY';
const samplesPerScan = 40;

class SignTest extends StatefulWidget {
  const SignTest({super.key});
  @override
  State<SignTest> createState() => _SignTestState();
}

class _SignTestState extends State<SignTest> {
  CameraController? cam;
  HolisticLandmarker? detector;
  StreamSubscription? sub;
  final clock = Stopwatch()..start();
  int lastTs = 0;
  bool busy = false;
  bool loading = false;

  String status = 'ورك على حل الكاميرا';
  List<Offset> rightHand = [];
  List<Offset> leftHand = [];
  List<Offset> pose = [];
  List<Offset> face = [];
  Map<String, List<List<double>>> data = {};

  int letterIndex = 0;
  int scanLeft = 0;
  bool readMode = false;
  String text = '';
  String? current;
  int stable = 0;

  bool wordMode = false;
  bool wordRead = false;
  bool recordingWord = false;
  int wordScanLeft = 0;
  final wordName = TextEditingController();
  final List<List<double>> wordBuffer = [];
  Map<String, List<List<List<double>>>> wordData = {};
  String wordResult = 'كتب كلمة وورك على سكان كلمة';

  String get letter => letters[letterIndex];
  String get word => wordName.text.trim();

  @override
  void initState() {
    super.initState();
    loadData();
  }

  Future<void> loadData() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString('signs');
    final rawWords = prefs.getString('words2');
    if (!mounted) return;
    setState(() {
      if (raw != null) {
        final map = jsonDecode(raw) as Map<String, dynamic>;
        data = map.map((k, v) => MapEntry(
            k,
            (v as List)
                .map((s) => (s as List).map((n) => (n as num).toDouble()).toList())
                .toList()));
      }
      if (rawWords != null) {
        final map = jsonDecode(rawWords) as Map<String, dynamic>;
        wordData = map.map((k, v) => MapEntry(
            k,
            (v as List)
                .map((seq) => (seq as List)
                    .map((f) => (f as List).map((n) => (n as num).toDouble()).toList())
                    .toList())
                .toList()));
      }
    });
  }

  Future<void> saveData() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('signs', jsonEncode(data));
    await prefs.setString('words2', jsonEncode(wordData));
  }

  Future<void> startCamera() async {
    setState(() {
      loading = true;
      status = 'كنحاول نحل الكاميرا...';
    });
    try {
      final cams = await availableCameras();
      if (cams.isEmpty) throw 'ما لقيتش كاميرا';
      final front = cams.firstWhere(
        (c) => c.lensDirection == CameraLensDirection.front,
        orElse: () => cams.first,
      );
      detector = await HolisticLandmarker.create(HolisticLandmarkerOptions(
        model: VisionModels.holisticLandmarker,
        runningMode: RunningMode.liveStream,
      ));
      sub = detector!.results.listen(onResult);
      final controller = CameraController(
        front,
        ResolutionPreset.medium,
        enableAudio: false,
        imageFormatGroup: ImageFormatGroup.nv21,
      );
      await controller.initialize();
      if (!mounted) return;
      cam = controller;
      await controller.startImageStream(onFrame);
      setState(() {
        status = 'دير الحرف بيدك وورك على سكان';
        loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        status = 'خطأ: $e';
        loading = false;
      });
    }
  }

  void onFrame(CameraImage image) {
    var ts = clock.elapsedMilliseconds;
    if (busy || detector == null || ts - lastTs < 50) return;
    busy = true;
    lastTs = ts;
    try {
      final frame = toRgba(image, cam!.description.sensorOrientation);
      detector!.detectAsync(
        VisionImage.fromPixels(
          pixels: frame.pixels,
          width: frame.width,
          height: frame.height,
          format: VisionPixelFormat.rgba,
        ),
        timestampMilliseconds: ts,
      );
    } catch (e) {
      if (mounted) setState(() => status = 'خطأ فالصورة: $e');
    } finally {
      busy = false;
    }
  }

  ({Uint8List pixels, int width, int height}) toRgba(CameraImage img, int rotation) {
    final src = img.planes[0].bytes;
    final row = img.planes[0].bytesPerRow;
    final w = img.width ~/ 2, h = img.height ~/ 2;
    final swap = rotation == 90 || rotation == 270;
    final outW = swap ? h : w, outH = swap ? w : h;
    final out = Uint8List(outW * outH * 4);
    final uvStart = row * img.height;
    for (var y = 0; y < h; y++) {
      for (var x = 0; x < w; x++) {
        final sx = x * 2, sy = y * 2;
        final yy = src[sy * row + sx];
        final uv = uvStart + (sy ~/ 2) * row + (sx & ~1);
        final v = src[uv] - 128, u = src[uv + 1] - 128;
        var dx = x, dy = y;
        if (rotation == 90) {
          dx = h - 1 - y;
          dy = x;
        } else if (rotation == 180) {
          dx = w - 1 - x;
          dy = h - 1 - y;
        } else if (rotation == 270) {
          dx = y;
          dy = w - 1 - x;
        }
        final i = (dy * outW + dx) * 4;
        out[i] = (yy + 1.402 * v).round().clamp(0, 255);
        out[i + 1] = (yy - 0.344 * u - 0.714 * v).round().clamp(0, 255);
        out[i + 2] = (yy + 1.772 * u).round().clamp(0, 255);
        out[i + 3] = 255;
      }
    }
    return (pixels: out, width: outW, height: outH);
  }

  // كيخلي الخطوط يتحركو بسلاسة
  List<Offset> smooth(List<Offset> old, List<Offset> next) {
    if (old.length != next.length) return next;
    return [
      for (var i = 0; i < next.length; i++)
        Offset(old[i].dx + (next[i].dx - old[i].dx) * 0.6,
            old[i].dy + (next[i].dy - old[i].dy) * 0.6)
    ];
  }

  List<Offset> toOffsets(dynamic list) => [
        for (final p in list)
          Offset((p.x as num).toDouble(), (p.y as num).toDouble())
      ];

  ({List<double> f, double scale}) handFeatures(List<Offset> p, double w, double h) {
    final rel = [for (final q in p) Offset((q.dx - p[0].dx) * w, (q.dy - p[0].dy) * h)];
    final scale = rel.map((o) => o.distance).reduce(max);
    final s = scale == 0 ? 1.0 : scale;
    return (f: [for (final o in rel) ...[o.dx / s, o.dy / s]], scale: s);
  }

  // اليدين بجوج + الجسم + الوجه
  List<double> wordFeatures() {
    final preview = cam!.value.previewSize!;
    final w = preview.height, h = preview.width;
    final out = List<double>.filled(115, 0);
    final hands = [if (rightHand.length == 21) rightHand, if (leftHand.length == 21) leftHand];
    out[0] = hands.length.toDouble();
    if (hands.isNotEmpty) {
      final first = handFeatures(hands[0], w, h);
      out.setRange(1, 43, first.f);
      if (hands.length > 1) {
        final second = handFeatures(hands[1], w, h);
        out.setRange(43, 85, second.f);
        out[85] = (hands[1][0].dx - hands[0][0].dx) * w / first.scale;
        out[86] = (hands[1][0].dy - hands[0][0].dy) * h / first.scale;
      }
      out[87] = hands[0][0].dx;
      out[88] = hands[0][0].dy;
    }
    // الجسم: الكتاف، الكوع، المعصم، الحوض
    if (pose.length >= 33) {
      const idx = [11, 12, 13, 14, 15, 16, 23, 24];
      for (var i = 0; i < idx.length; i++) {
        out[89 + i * 2] = pose[idx[i]].dx;
        out[90 + i * 2] = pose[idx[i]].dy;
      }
    }
    // الوجه: النيف، الفم، العينين
    if (face.length > 263) {
      const idx = [1, 13, 14, 33, 263];
      for (var i = 0; i < idx.length; i++) {
        out[105 + i * 2] = face[idx[i]].dx;
        out[106 + i * 2] = face[idx[i]].dy;
      }
    }
    return out;
  }

  void addWordFrame(List<double> f) {
    if (wordScanLeft > 0) {
      wordBuffer.add(f);
      wordScanLeft--;
      wordResult = 'كنسكاني $word ... عاود الإشارة وبدل الزاوية ($wordScanLeft)';
      if (wordBuffer.length >= 15) {
        wordData.putIfAbsent(word, () => []).add(List.of(wordBuffer));
        wordBuffer.clear();
      }
      if (wordScanLeft == 0) {
        wordResult = 'تسجلات $word ✅ [${wordData[word]?.length ?? 0}]';
        saveData();
      }
    } else if (recordingWord) {
      wordBuffer.add(f);
      wordResult = 'كنقرا... ${wordBuffer.length}/15';
      if (wordBuffer.length >= 15) {
        recordingWord = false;
        predictWord();
      }
    }
  }

  void predictWord() {
    String? best;
    var bestD = double.infinity;
    wordData.forEach((label, samples) {
      for (final s in samples) {
        var d = 0.0;
        for (var t = 0; t < 15; t++) {
          for (var i = 0; i < 115; i++) {
            final diff = wordBuffer[t][i] - s[t][i];
            d += diff * diff;
          }
        }
        d = sqrt(d / 15);
        if (d < bestD) {
          bestD = d;
          best = label;
        }
      }
    });
    wordResult = best == null ? 'مازال ما علمتي حتى كلمة' : '$best  (${bestD.toStringAsFixed(2)})';
  }

  void onResult(dynamic result) {
    if (!mounted || cam == null) return;
    setState(() {
      rightHand = smooth(rightHand, toOffsets(result.rightHandLandmarks));
      leftHand = smooth(leftHand, toOffsets(result.leftHandLandmarks));
      pose = smooth(pose, toOffsets(result.poseLandmarks));
      face = smooth(face, toOffsets(result.faceLandmarks));

      if (wordMode) {
        addWordFrame(wordFeatures());
        return;
      }
      final hand = rightHand.length == 21 ? rightHand : leftHand;
      if (hand.length != 21) {
        current = null;
        stable = 0;
        return;
      }
      final features = handFeatures(hand, cam!.value.previewSize!.height,
              cam!.value.previewSize!.width)
          .f;
      if (scanLeft > 0) {
        data.putIfAbsent(letter, () => []).add(features);
        scanLeft--;
        status = 'كنسكاني $letter ... دور يدك بشوية ($scanLeft)';
        if (scanLeft == 0) {
          status = 'تسجل $letter ✅';
          saveData();
        }
      } else if (readMode) {
        final guess = classify(features);
        if (guess != null && guess == current) {
          stable++;
          if (stable == 10) text += guess;
        } else {
          current = guess;
          stable = 0;
        }
      }
    });
  }

  String? classify(List<double> f) {
    final all = <({String label, double d})>[];
    data.forEach((label, samples) {
      for (final s in samples) {
        var d = 0.0;
        for (var i = 0; i < f.length; i++) {
          d += (f[i] - s[i]) * (f[i] - s[i]);
        }
        all.add((label: label, d: sqrt(d)));
      }
    });
    if (all.isEmpty) return null;
    all.sort((a, b) => a.d.compareTo(b.d));
    if (all.first.d > 1.0) return null;
    final votes = <String, int>{};
    for (final n in all.take(5)) {
      votes[n.label] = (votes[n.label] ?? 0) + 1;
    }
    return votes.entries.reduce((a, b) => a.value >= b.value ? a : b).key;
  }

  @override
  void dispose() {
    sub?.cancel();
    cam?.dispose();
    detector?.dispose();
    wordName.dispose();
    super.dispose();
  }

  Widget button(String label, VoidCallback? onTap) => ElevatedButton(
        onPressed: onTap,
        child: Text(label),
      );

  @override
  Widget build(BuildContext context) {
    final ready = cam != null && cam!.value.isInitialized;
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: const Text('SIGN TEST'),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 16),
            child: Text(wordMode ? 'كلمات' : (readMode ? (current ?? '?') : letter),
                style: const TextStyle(fontSize: 28, fontWeight: FontWeight.bold)),
          ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.all(8),
              child: Text(
                wordMode
                    ? '$wordResult  [${wordData[word]?.length ?? 0}]'
                    : (readMode
                        ? (text.isEmpty ? '...' : text)
                        : '$status  [${data[letter]?.length ?? 0}]'),
                textAlign: TextAlign.center,
                style: const TextStyle(color: Colors.white, fontSize: 22),
              ),
            ),
            if (wordMode && !wordRead)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: TextField(
                  controller: wordName,
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: Colors.white, fontSize: 22),
                  decoration: const InputDecoration(
                    hintText: 'كتب الكلمة هنا',
                    hintStyle: TextStyle(color: Colors.white54),
                  ),
                  onChanged: (_) => setState(() {}),
                ),
              ),
            Expanded(
              child: Center(
                child: ready
                    ? CameraPreview(cam!,
                        child: CustomPaint(
                            painter: BodyPainter(rightHand, leftHand, pose, face)))
                    : button(loading ? 'كنتسنى...' : 'حل الكاميرا 📷',
                        loading ? null : startCamera),
              ),
            ),
            Wrap(
              spacing: 8,
              alignment: WrapAlignment.center,
              children: wordMode
                  ? (wordRead
                      ? [
                          button('قرا كلمة', ready && !recordingWord
                              ? () => setState(() {
                                    wordBuffer.clear();
                                    recordingWord = true;
                                    wordResult = 'كنقرا... 0/15';
                                  })
                              : null),
                          button('تعليم', () => setState(() => wordRead = false)),
                          button('حروف', () => setState(() => wordMode = false)),
                        ]
                      : [
                          button('سكان كلمة', ready && word.isNotEmpty && wordScanLeft == 0
                              ? () => setState(() {
                                    wordBuffer.clear();
                                    wordScanLeft = 90;
                                  })
                              : null),
                          button('حيد هاد الكلمة', word.isEmpty
                              ? null
                              : () {
                                  setState(() => wordData.remove(word));
                                  saveData();
                                }),
                          button('قرا', () => setState(() => wordRead = true)),
                          button('حروف', () => setState(() => wordMode = false)),
                        ])
                  : readMode
                      ? [
                          button('فراغ', () => setState(() => text += ' ')),
                          button('مسح', () => setState(() => text = '')),
                          button('تعليم', () => setState(() => readMode = false)),
                          button('كلمات', () => setState(() => wordMode = true)),
                        ]
                      : [
                          button('رجع', () => setState(() => letterIndex = (letterIndex - 1) % letters.length)),
                          button('سكان', ready ? () => setState(() => scanLeft = samplesPerScan) : null),
                          button('التالي', () => setState(() => letterIndex = (letterIndex + 1) % letters.length)),
                          button('حيد هاد الحرف', () {
                            setState(() => data.remove(letter));
                            saveData();
                          }),
                          button('قرا', () => setState(() {
                                readMode = true;
                                scanLeft = 0;
                              })),
                          button('كلمات', () => setState(() => wordMode = true)),
                        ],
            ),
          ],
        ),
      ),
    );
  }
}

class BodyPainter extends CustomPainter {
  BodyPainter(this.rightHand, this.leftHand, this.pose, this.face);
  final List<Offset> rightHand, leftHand, pose, face;

  static const handBones = [
    [0, 1, 2, 3, 4],
    [0, 5, 6, 7, 8],
    [5, 9, 10, 11, 12],
    [9, 13, 14, 15, 16],
    [13, 17, 18, 19, 20],
    [0, 17],
  ];
  static const poseBones = [
    [11, 12], [11, 13], [13, 15], [12, 14], [14, 16],
    [11, 23], [12, 24], [23, 24], [23, 25], [25, 27],
    [24, 26], [26, 28], [0, 11], [0, 12],
  ];
  static const faceLines = [
    [61, 185, 40, 39, 37, 0, 267, 269, 270, 409, 291],
    [61, 146, 91, 181, 84, 17, 314, 405, 321, 375, 291],
    [33, 160, 158, 133, 153, 144, 33],
    [263, 387, 385, 362, 380, 373, 263],
    [168, 6, 197, 195, 5, 4, 1],
    [10, 338, 297, 332, 284, 251, 389, 356, 454, 323, 361, 288, 397, 365, 379, 378, 400, 377, 152, 148, 176, 149, 150, 136, 172, 58, 132, 93, 234, 127, 162, 21, 54, 103, 67, 109, 10],
  ];

  @override
  void paint(Canvas canvas, Size size) {
    Offset at(List<Offset> p, int i) =>
        Offset((1 - p[i].dx) * size.width, p[i].dy * size.height);

    void draw(List<Offset> p, List<List<int>> bones, Color color, double width) {
      if (p.isEmpty) return;
      final line = Paint()
        ..color = color
        ..strokeWidth = width
        ..strokeCap = StrokeCap.round;
      for (final chain in bones) {
        for (var i = 0; i < chain.length - 1; i++) {
          if (chain[i] < p.length && chain[i + 1] < p.length) {
            canvas.drawLine(at(p, chain[i]), at(p, chain[i + 1]), line);
          }
        }
      }
      for (var i = 0; i < p.length; i++) {
        canvas.drawCircle(at(p, i), width, Paint()..color = color);
      }
    }

    draw(pose, poseBones, Colors.white, 2);
    draw(face, faceLines, Colors.yellowAccent, 1.5);
    draw(rightHand, handBones, Colors.pinkAccent, 2.5);
    draw(leftHand, handBones, Colors.cyanAccent, 2.5);
  }

  @override
  bool shouldRepaint(BodyPainter old) => true;
}
