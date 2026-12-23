import 'dart:io';
import 'package:camera/camera.dart';
import 'package:flutter/material.dart';

void main() {
  runApp(const MaterialApp(home: SignTest(), debugShowCheckedModeBanner: false));
}

class SignTest extends StatefulWidget {
  const SignTest({super.key});
  @override
  State<SignTest> createState() => _SignTestState();
}

class _SignTestState extends State<SignTest> {
  CameraController? cam;
  String status = 'التطبيق حل مزيان ✅';
  bool loading = false;

  Future<void> startCamera() async {
    setState(() { loading = true; status = 'كنحاول نحل الكاميرا...'; });
    try {
      final cams = await availableCameras();
      if (cams.isEmpty) {
        setState(() { status = 'ما لقيتش كاميرا فهاد التيليفون'; loading = false; });
        return;
      }
      final front = cams.firstWhere(
        (c) => c.lensDirection == CameraLensDirection.front,
        orElse: () => cams.first,
      );
      cam?.dispose();
      final controller = CameraController(
        front,
        ResolutionPreset.medium,
        enableAudio: false,
        imageFormatGroup: Platform.isAndroid ? ImageFormatGroup.nv21 : ImageFormatGroup.bgra8888,
      );
      await controller.initialize();
      if (!mounted) return;
      setState(() { cam = controller; status = 'الكاميرا حلات ✅ دابا خدام'; loading = false; });
    } catch (e) {
      if (!mounted) return;
      setState(() { status = 'خطأ: $e'; loading = false; });
    }
  }

  @override
  void dispose() {
    cam?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(backgroundColor: Colors.black, title: const Text('SIGN TEST', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold))),
      body: Column(
        children: [
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(16),
            color: Colors.green.withOpacity(0.2),
            child: Text(status, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.bold)),
          ),
          Expanded(
            child: cam != null && cam!.value.isInitialized
                ? CameraPreview(cam!)
                : const Center(child: Text('ورك لتحت باش تحل الكاميرا', style: TextStyle(color: Colors.white70))),
          ),
          Padding(
            padding: const EdgeInsets.all(16),
            child: ElevatedButton(
              onPressed: loading ? null : startCamera,
              style: ElevatedButton.styleFrom(backgroundColor: Colors.green, minimumSize: const Size(double.infinity, 55)),
              child: Text(loading ? 'كنتسنى...' : 'حل الكاميرا 📷', style: const TextStyle(fontSize: 20, color: Colors.white)),
            ),
          ),
        ],
      ),
    );
  }
}
