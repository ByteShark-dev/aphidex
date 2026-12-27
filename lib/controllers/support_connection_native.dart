import 'dart:io';

Future<bool> supportConnectionAvailable() async =>
    (await InternetAddress.lookup(
      'github.com',
    ).timeout(const Duration(seconds: 4))).isNotEmpty;
