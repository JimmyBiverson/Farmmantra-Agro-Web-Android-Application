import 'package:farmmantra/services/tap_vibration_settings.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('Android feedback happens on control taps and respects the persisted setting', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final preferences = await SharedPreferences.getInstance();
    final settings = TapVibrationSettings(preferences);
    addTearDown(settings.dispose);

    final messenger = tester.binding.defaultBinaryMessenger;
    final vibrations = <Object?>[];
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'HapticFeedback.vibrate') vibrations.add(call.arguments);
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(SystemChannels.platform, null));
    await tester.pumpWidget(AndroidTapVibration(
      settings: settings,
      child: MaterialApp(home: Scaffold(
        body: Center(child: TextButton(onPressed: () {}, child: const Text('Action'))),
      )),
    ));

    await tester.tap(find.text('Action'));
    await tester.pump();
    expect(vibrations, ['HapticFeedbackType.mediumImpact']);

    await tester.tapAt(const Offset(40, 40));
    expect(vibrations, hasLength(1));

    await settings.setEnabled(false);
    await tester.tap(find.text('Action'));
    await tester.pump();
    expect(vibrations, hasLength(1));
    final reloaded = TapVibrationSettings(preferences);
    expect(reloaded.enabled, isFalse);
    reloaded.dispose();
  });
}
