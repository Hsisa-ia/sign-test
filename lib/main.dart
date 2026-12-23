import 'dart:async';
import 'dart:io';
import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:google_mlkit_pose_detection/google_mlkit_pose_detection.dart';
import 'package:flutter_tts/flutter_tts.dart';

void main() { runApp(const MaterialApp(home: SignTest(), debugShowCheckedModeBanner: false)); }

class SignTest extends StatefulWidget { const SignTest({super.key}); @override State<SignTest> createState() => _SignTestState(); }

class _SignTestState extends State<SignTest> {
  CameraController? cam;
  late final PoseDetector poseDetector;
  Pose? pose;
  Size? imgSize;
  String word = '';
  String sentence = '';
  String sentenceAr = '';
  String lastWord = '';
  DateTime lastTime = DateTime.now();
  bool busy = false;
  bool camReady = false;

  static const Map<String, String> tr = {
    'A': 'أ', 'B': 'ب', 'C': 'ج', 'E': 'ه', 'I LOVE YOU': 'أحبك', 'HELLO': 'سلام', 'YES': 'آه', 'NO': 'لا',
  };

  @override void initState() {
    super.initState();
    poseDetector = PoseDetector(options: PoseDetectorOptions(mode: PoseDetectionMode.stream));
    start();
  }

  Future<void> start() async {
    try {
      final cams = await availableCameras();
      final front = cams.firstWhere((c) => c.lensDirection == CameraLensDirection.front, orElse: () => cams.first);
      cam = CameraController(front, ResolutionPreset.medium, enableAudio: false, imageFormatGroup: Platform.isAndroid ? ImageFormatGroup.nv21 : ImageFormatGroup.bgra8888);
      await cam!.initialize();
      if (!mounted) return;
      setState(() => camReady = true);
      await cam!.startImageStream((img) async {
        if (busy) return;
        busy = true;
        try {
          final input = _toInputImage(img, front);
          if (input != null) {
            final poses = await poseDetector.processImage(input);
            if (poses.isNotEmpty && mounted) {
              final p = poses.first;
              final w = _detect(p);
              setState(() { pose = p; imgSize = Size(img.width.toDouble(), img.height.toDouble()); });
              if (w.isNotEmpty && w != lastWord && DateTime.now().difference(lastTime).inMilliseconds > 1200) {
                lastWord = w; lastTime = DateTime.now();
                setState(() { word = w; sentence = (sentence + ' ' + w).trim(); sentenceAr = (sentenceAr + ' ' + (tr[w] ?? w)).trim(); });
                final t = FlutterTts();
                try { await t.setLanguage('ar-SA'); await t.setSpeechRate(0.9); await t.speak(tr[w] ?? w); } catch (e) {}
              }
            }
          }
        } catch (e) {}
        busy = false;
      });
    } catch (e) {
      if (mounted) setState(() => word = 'ما تحلاتش الكاميرا');
    }
  }

  InputImage? _toInputImage(CameraImage img, CameraDescription desc) {
    try {
      final format = InputImageFormatValue.fromRawValue(img.format.raw);
      if (format == null) return null;
      if (img.planes.length != 1) return null;
      final plane = img.planes[0];
      return InputImage.fromBytes(
        bytes: plane.bytes,
        metadata: InputImageMetadata(
          size: Size(img.width.toDouble(), img.height.toDouble()),
          rotation: InputImageRotation.rotation0deg,
          format: format,
          bytesPerRow: plane.bytesPerRow,
        ),
      );
    } catch (e) { return null; }
  }

  String _detect(Pose p) {
    final rw = p.landmarks[PoseLandmarkType.rightWrist];
    final lw = p.landmarks[PoseLandmarkType.leftWrist];
    final re = p.landmarks[PoseLandmarkType.rightElbow];
    final rs = p.landmarks[PoseLandmarkType.rightShoulder];
    final ls = p.landmarks[PoseLandmarkType.leftShoulder];
    if (rw == null || rs == null || re == null) return '';
    // I LOVE YOU - يد للفوق بزاف و بعيدة على الجسم
    final dx = (rw.x - rs.x).abs();
    final dy = rs.y - rw.y;
    if (dy > 120 && dx > 80) return 'I LOVE YOU';
    if (dy > 100) return 'B';
    if (dy > 40) return 'C';
    if (dy.abs() < 30) return 'A';
    if (dy < -80) return 'E';
    if (lw != null && ls != null && (ls.y - lw.y) > 100) return 'HELLO';
    return '';
  }

  @override void dispose() { cam?.dispose(); poseDetector.close(); super.dispose(); }

  @override Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(backgroundColor: Colors.black, title: const Text('SIGN TEST - بحال الفيديو', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold))),
      body: Column(children: [
        Container(width: double.infinity, padding: const EdgeInsets.all(16), color: Colors.green.withOpacity(0.2), child: Column(children: [
          Text(sentence.isEmpty ? 'دير أي حركة بيدك و بقى شادها...' : sentence, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white, fontSize: 26, fontWeight: FontWeight.bold)),
          const SizedBox(height: 4),
          Text(sentenceAr.isEmpty ? '' : 'بالعربية: $sentenceAr', style: const TextStyle(color: Colors.greenAccent, fontSize: 16)),
          const SizedBox(height: 8),
          Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            ElevatedButton(onPressed: () => setState(() { sentence += ' '; sentenceAr += ' '; }), child: const Text('مسافة')),
            const SizedBox(width: 8),
            ElevatedButton(onPressed: () => setState(() { sentence = ''; sentenceAr = ''; word = ''; lastWord = ''; }), child: const Text('مسح')),
          ]),
        ])),
        Expanded(child: Stack(children: [
          if (camReady && cam != null) Positioned.fill(child: CameraPreview(cam!)) else const Center(child: CircularProgressIndicator(color: Colors.green)),
          if (pose != null && imgSize != null) Positioned.fill(child: CustomPaint(painter: PosePainter(pose!, imgSize!))),
          Center(child: Container(width: 280, height: 340, decoration: BoxDecoration(border: Border.all(color: Colors.greenAccent, width: 2), borderRadius: BorderRadius.circular(20)))),
          if (word.isNotEmpty) Positioned(top: 16, right: 16, child: Container(padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12), decoration: BoxDecoration(color: Colors.black87, borderRadius: BorderRadius.circular(20)), child: Text(word, style: const TextStyle(color: Colors.white, fontSize: 32, fontWeight: FontWeight.bold)))),
          Positioned(bottom: 12, left: 0, right: 0, child: Center(child: Container(padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8), decoration: BoxDecoration(color: Colors.black87, borderRadius: BorderRadius.circular(20)), child: Text(busy ? 'Hsisa كيشوف...' : 'الكلمة دابا: $word', style: const TextStyle(color: Colors.greenAccent))))),
        ])),
        const Padding(padding: EdgeInsets.all(10), child: Text('جرب: يدك للفوق = B | يدك قريبة من كتفك = A | يدك للفوق بزاف و بعيدة = I LOVE YOU', textAlign: TextAlign.center, style: TextStyle(color: Colors.white70, fontSize: 12))),
      ]),
    );
  }
}

class PosePainter extends CustomPainter {
  final Pose pose; final Size imgSize; PosePainter(this.pose, this.imgSize);
  @override void paint(Canvas canvas, Size size) {
    final line = Paint()..color = Colors.white..strokeWidth = 2.5..style = PaintingStyle.stroke;
    final dot = Paint()..color = Colors.greenAccent..style = PaintingStyle.fill;
    final pairs = [
      [PoseLandmarkType.leftShoulder, PoseLandmarkType.rightShoulder],
      [PoseLandmarkType.leftShoulder, PoseLandmarkType.leftElbow],
      [PoseLandmarkType.leftElbow, PoseLandmarkType.leftWrist],
      [PoseLandmarkType.rightShoulder, PoseLandmarkType.rightElbow],
      [PoseLandmarkType.rightElbow, PoseLandmarkType.rightWrist],
      [PoseLandmarkType.leftShoulder, PoseLandmarkType.leftHip],
      [PoseLandmarkType.rightShoulder, PoseLandmarkType.rightHip],
      [PoseLandmarkType.leftHip, PoseLandmarkType.rightHip],
      [PoseLandmarkType.leftHip, PoseLandmarkType.leftKnee],
      [PoseLandmarkType.leftKnee, PoseLandmarkType.leftAnkle],
      [PoseLandmarkType.rightHip, PoseLandmarkType.rightKnee],
      [PoseLandmarkType.rightKnee, PoseLandmarkType.rightAnkle],
      [PoseLandmarkType.leftShoulder, PoseLandmarkType.nose],
      [PoseLandmarkType.rightShoulder, PoseLandmarkType.nose],
    ];
    Offset toOff(PoseLandmark l) {
      // قلب الصورة - كاميرا أمامية
      final x = 1 - (l.x / imgSize.width);
      final y = l.y / imgSize.height;
      return Offset(x * size.width, y * size.height);
    }
    for (final pair in pairs) {
      final a = pose.landmarks[pair[0]]; final b = pose.landmarks[pair[1]];
      if (a != null && b != null) canvas.drawLine(toOff(a), toOff(b), line);
    }
    for (final e in pose.landmarks.entries) {
      canvas.drawCircle(toOff(e.value), 5, dot);
    }
  }
  @override bool shouldRepaint(PosePainter o) => true;
}
