import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

class IntroVideoScreen extends StatefulWidget {
  const IntroVideoScreen({super.key, required this.onFinished});

  final VoidCallback onFinished;

  @override
  State<IntroVideoScreen> createState() => _IntroVideoScreenState();
}

class _IntroVideoScreenState extends State<IntroVideoScreen> {
  static const _channel = MethodChannel('farmmantra/intro');

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _play();
    });
  }

  Future<void> _play() async {
    try {
      await _channel.invokeMethod<void>('play');
    } on MissingPluginException {
      // The intro can safely be skipped on unsupported test hosts.
    } on PlatformException catch (error) {
      debugPrint('Farmmantra intro unavailable: ${error.code}');
    }
    if (mounted) widget.onFinished();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF12382A),
      body: SafeArea(
        child: Align(
          alignment: Alignment.topRight,
          child: TextButton(
            onPressed: widget.onFinished,
            style: TextButton.styleFrom(foregroundColor: Colors.white),
            child: const Text('Skip intro'),
          ),
        ),
      ),
    );
  }
}
