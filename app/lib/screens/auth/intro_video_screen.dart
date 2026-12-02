import 'package:flutter/material.dart';

import 'intro_video_platform.dart'
    if (dart.library.js_interop) 'intro_video_web.dart'
    as video;

class IntroVideoScreen extends StatefulWidget {
  const IntroVideoScreen({super.key, required this.onFinished});

  final VoidCallback onFinished;

  @override
  State<IntroVideoScreen> createState() => _IntroVideoScreenState();
}

class _IntroVideoScreenState extends State<IntroVideoScreen> {
  bool _finished = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _play();
    });
  }

  Future<void> _play() async {
    try {
      await video.playIntroVideo();
    } catch (error) {
      debugPrint('Farmmantra intro unavailable: ${error.runtimeType}');
    }
    _finish();
  }

  void _finish() {
    if (!mounted || _finished) return;
    _finished = true;
    widget.onFinished();
  }

  @override
  void dispose() {
    video.cancelIntroVideo();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF12382A),
      body: SafeArea(
        child: Align(
          alignment: Alignment.topRight,
          child: TextButton(
            onPressed: _finish,
            style: TextButton.styleFrom(foregroundColor: Colors.white),
            child: const Text('Skip intro'),
          ),
        ),
      ),
    );
  }
}
