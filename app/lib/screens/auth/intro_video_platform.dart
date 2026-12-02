import 'package:flutter/services.dart';

const _channel = MethodChannel('farmmantra/intro');

Future<void> playIntroVideo() async {
  try {
    await _channel.invokeMethod<void>('play');
  } on MissingPluginException {
    // Native playback is provided by the Android activity.
  }
}

void cancelIntroVideo() {}
