import 'dart:js_interop';

@JS('playFarmmantraIntro')
external JSPromise<JSAny?> _play();

@JS('cancelFarmmantraIntro')
external JSFunction? get _cancel;

Future<void> playIntroVideo() async {
  await _play().toDart;
}

void cancelIntroVideo() => _cancel?.callAsFunction();
