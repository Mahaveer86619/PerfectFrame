import 'package:flutter/material.dart';

import 'src/ui/camera_screen.dart';

void main() {
  runApp(const PerfectFramePocApp());
}

class PerfectFramePocApp extends StatelessWidget {
  const PerfectFramePocApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'PerfectFrame PoC',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF4ADE80),
          brightness: Brightness.dark,
        ),
        useMaterial3: true,
      ),
      // Orientation is left unlocked on purpose: rotating the device is how the
      // PoC exercises the sensor-to-preview coordinate transform.
      home: const CameraScreen(),
    );
  }
}
