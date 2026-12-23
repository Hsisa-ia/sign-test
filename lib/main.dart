import 'dart:async';
import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:google_mlkit_pose_detection/google_mlkit_pose_detection.dart';
import 'package:flutter_tts/flutter_tts.dart';

void main() { runApp(const MaterialApp(home: SignTest(), debugShowCheckedModeBanner: false)); }

class SignTest extends StatefulWidget { const SignTest({super.key}); @override State<SignTest> createState() => _SignTestState(); }

class _SignTestState extends State<SignTest> {
  CameraController? cam;
  final poseDetector = PoseDetector(options: PoseDetectorOptions(mode: PoseDetectionMode.stream));
  Pose? pose;
  String word = '';
  String sentence = '';
  String lastLetter = '';
  DateTime lastTime = DateTime.now();
  bool busy = false;

  String detectLetter(Pose p) {
    final rw = p.landmarks[PoseLandmarkType.rightWrist];
    final wrist = rw ?? p.landmarks[PoseLandmarkType.leftWrist];
    if (wrist == null) return '';
    final shoulder = p.landmarks[PoseLandmarkType.rightShoulder];
    if (shoulder == null) return '';
    final handY = wrist.y;
    final shoulderY = shoulder.y;
    if ((handY - shoulderY).abs() < 30) return 'A';
    if (handY < shoulderY - 80) return 'B';
    if (handY < shoulderY - 40) return 'C';
    if (handY > shoulderY + 80) return 'E';
    return '';
  }

  @override void initState() { super.initState(); start(); }
  Future<void> start() async {
    final cams = await availableCameras();
    cam = CameraController(cams.firstWhere((c) => c.lensDirection == CameraLensDirection.front, orElse: () => cams.first), ResolutionPreset.medium, enableAudio: false);
    await cam!.initialize();
    if (!mounted) return;
    setState(() {});
    cam!.startImageStream((img) async {
      if (busy) return;
      busy = true;
      try {
        final input = InputImage.fromBytes(bytes: img.planes[0].bytes, metadata: InputImageMetadata(size: Size(img.width.toDouble(), img.height.toDouble()), rotation: InputImageRotation.rotation0deg, format: InputImageFormat.nv21, bytesPerRow: img.planes[0].bytesPerRow));
        final poses = await poseDetector.processImage(input);
        if (poses.isNotEmpty && mounted) {
          final p = poses.first;
          final letter = detectLetter(p);
          setState(() { pose = p; });
          if (letter.isNotEmpty && letter != lastLetter && DateTime.now().difference(lastTime).inSeconds > 1) {
            lastLetter = letter; lastTime = DateTime.now();
            setState(() { word = letter; sentence += letter; });
            final t = FlutterTts(); await t.setLanguage('en-US'); await t.speak(letter);
          }
        }
      } catch (e) {}
      busy = false;
    });
  }
  @override void dispose() { cam?.dispose(); poseDetector.close(); super.dispose(); }

  @override Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(backgroundColor: Colors.black, title: const Text('SIGN TEST - بحال الفيديو', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold))),
      body: Column(children: [
        Container(width: double.infinity, padding: const EdgeInsets.all(16), color: Colors.green.withOpacity(0.2), child: Column(children: [
          Text(sentence.isEmpty ? 'دير أي حركة بيدك...' : sentence, style: const TextStyle(color: Colors.white, fontSize: 28, fontWeight: FontWeight.bold)),
          Text('الحرف دابا: $word', style: const TextStyle(color: Colors.greenAccent, fontSize: 18)),
          const SizedBox(height: 8),
          Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            ElevatedButton(onPressed: () => setState(() => sentence += ' '), child: const Text('مسافة')),
            const SizedBox(width: 8),
            ElevatedButton(onPressed: () => setState(() { sentence = ''; word = ''; }), child: const Text('مسح')),
          ]),
        ])),
        Expanded(child: Stack(children: [
          if (cam != null && cam!.value.isInitialized) Positioned.fill(child: CameraPreview(cam!)) else const Center(child: CircularProgressIndicator()),
          if (pose != null) Positioned.fill(child: CustomPaint(painter: PosePainter(pose!))),
          if (word.isNotEmpty) Positioned(top: 20, right: 20, child: Container(padding: const EdgeInsets.all(16), decoration: BoxDecoration(color: Colors.black87, borderRadius: BorderRadius.circular(20)), child: Text(word, style: const TextStyle(color: Colors.white, fontSize: 60, fontWeight: FontWeight.bold)))),
        ])),
        const Padding(padding: EdgeInsets.all(12), child: Text('هادا غير تجريبي - الهيكل كيتبع يدك و جسمك Live بحال الفيديو', textAlign: TextAlign.center, style: TextStyle(color: Colors.white70))),
      ]),
    );
  }
}

class PosePainter extends CustomPainter {
  final Pose pose; PosePainter(this.pose);
  @override void paint(Canvas canvas, Size size) {
    final p = Paint()..color = Colors.white..strokeWidth = 2..style = PaintingStyle.stroke;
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
    ];
    Offset toOff(PoseLandmark l) => Offset(l.x / 1000 * size.width, l.y / 1000 * size.height);
    for (final pair in pairs) {
      final a = pose.landmarks[pair[0]]; final b = pose.landmarks[pair[1]];
      if (a != null && b != null) canvas.drawLine(toOff(a), toOff(b), p);
    }
    for (final e in pose.landmarks.entries) {
      canvas.drawCircle(toOff(e.value), 5, dot);
    }
  }
  @override bool shouldRepaint(PosePainter o) => true;
}
