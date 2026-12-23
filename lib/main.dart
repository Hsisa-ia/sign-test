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

const letters = 'ABCDEFGHIKLMNOPQRSTUVWXY'; // J و Z فيهم حركة
const samplesPerScan = 40;

class SignTest extends StatefulWidget {
  const SignTest({super.key});
  @override
  State<SignTest> createState() => _SignTestState();
}

class _SignTestState extends State<SignTest> {
  CameraController? cam;
  HandLandmarker? detector;
  StreamSubscription? sub;
  final clock = Stopwatch()..start();
  int lastTs = 0;
  bool busy = false;
  bool loading = false;

  String status = 'ورك على حل الكاميرا';
  List<Offset> points = []; // 21 نقطة (0..1)
  Map<String, List<List<double>>> data = {};

  int letterIndex = 0;
  int scanLeft = 0;
  bool readMode = false;
  String text = '';
  String? current;
  int stable = 0;

  String get letter => letters[letterIndex];

  @override
  void initState() {
    super.initState();
    loadData();
  }

  Future<void> loadData() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString('signs');
    if (raw == null || !mounted) return;
    final map = jsonDecode(raw) as Map<String, dynamic>;
    setState(() {
      data = map.map((k, v) => MapEntry(
          k,
          (v as List)
              .map((s) => (s as List).map((n) => (n as num).toDouble()).toList())
              .toList()));
    });
  }

  Future<void> saveData() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('signs', jsonEncode(data));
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

      detector = await HandLandmarker.create(HandLandmarkerOptions(
        model: VisionModels.handLandmarker,
        runningMode: RunningMode.liveStream,
        numHands: 1,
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
    // فريم واحد كل 80ms باش ما يتقالش التيليفون
    var ts = clock.elapsedMilliseconds;
    if (busy || detector == null || ts - lastTs < 80) return;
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

  // NV21 -> RGBA مع تصغير بالنص وتدوير الصورة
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

  void onResult(dynamic result) {
    if (!mounted) return;
    if (result.handLandmarks.isEmpty) {
      setState(() {
        points = [];
        current = null;
        stable = 0;
      });
      return;
    }
    final hand = result.handLandmarks.first;
    final raw = <Offset>[
      for (final p in hand) Offset((p.x as num).toDouble(), (p.y as num).toDouble())
    ];
    final features = normalize(raw, cam!.value.previewSize!);

    setState(() {
      points = raw;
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

  // المعصم هو الأصل، والحجم ديال اليد ما كيأثرش
  List<double> normalize(List<Offset> p, Size preview) {
    // previewSize كيكون بالعرض، وحنا الصورة بالطول
    final sx = preview.height, sy = preview.width;
    final rel = [
      for (final q in p) Offset((q.dx - p[0].dx) * sx, (q.dy - p[0].dy) * sy)
    ];
    final scale = rel.map((o) => o.distance).reduce(max);
    return [for (final o in rel) ...[o.dx / scale, o.dy / scale]];
  }

  // أقرب 5 ديال العينات (kNN)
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
    if (all.first.d > 1.0) return null; // بعيد بزاف على كاع الحروف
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
            child: Text(readMode ? (current ?? '?') : letter,
                style: const TextStyle(fontSize: 36, fontWeight: FontWeight.bold)),
          ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.all(8),
              child: Text(
                readMode ? (text.isEmpty ? '...' : text) : '$status  [${data[letter]?.length ?? 0}]',
                textAlign: TextAlign.center,
                style: const TextStyle(color: Colors.white, fontSize: 18),
              ),
            ),
            Expanded(
              child: Center(
                child: ready
                    ? CameraPreview(cam!, child: CustomPaint(painter: HandPainter(points)))
                    : button(loading ? 'كنتسنى...' : 'حل الكاميرا 📷',
                        loading ? null : startCamera),
              ),
            ),
            Wrap(
              spacing: 8,
              alignment: WrapAlignment.center,
              children: readMode
                  ? [
                      button('فراغ', () => setState(() => text += ' ')),
                      button('مسح', () => setState(() => text = '')),
                      button('تعليم', () => setState(() => readMode = false)),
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
                    ],
            ),
          ],
        ),
      ),
    );
  }
}

class HandPainter extends CustomPainter {
  HandPainter(this.points);
  final List<Offset> points;

  static const bones = [
    [0, 1, 2, 3, 4],
    [0, 5, 6, 7, 8],
    [5, 9, 10, 11, 12],
    [9, 13, 14, 15, 16],
    [13, 17, 18, 19, 20],
    [0, 17],
  ];

  @override
  void paint(Canvas canvas, Size size) {
    if (points.length < 21) return;
    // الكاميرا القدامية كتبان بحال المراية
    Offset at(int i) => Offset((1 - points[i].dx) * size.width, points[i].dy * size.height);
    final line = Paint()
      ..color = Colors.white
      ..strokeWidth = 2;
    for (final chain in bones) {
      for (var i = 0; i < chain.length - 1; i++) {
        canvas.drawLine(at(chain[i]), at(chain[i + 1]), line);
      }
    }
    for (var i = 0; i < 21; i++) {
      canvas.drawCircle(at(i), 4, Paint()..color = Colors.pinkAccent);
    }
  }

  @override
  bool shouldRepaint(HandPainter old) => old.points != points;
}
