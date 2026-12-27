import 'dart:js_interop';

@JS('navigator.onLine')
external bool get _browserOnline;

Future<bool> supportConnectionAvailable() async => _browserOnline;
