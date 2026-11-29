import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'app/full_app.dart';
import 'core/api_client.dart';

void main() {
  const configured = String.fromEnvironment('PHERK_API_BASE_URL');
  final host = !kIsWeb && defaultTargetPlatform == TargetPlatform.android
      ? '10.0.2.2'
      : '127.0.0.1';
  final url = configured.isEmpty ? 'http://$host:8080' : configured;
  runApp(BaristaApplication(api: ApiClient(Uri.parse(url))));
}
