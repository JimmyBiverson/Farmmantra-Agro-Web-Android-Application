import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';

/// Reuse persistent connections and avoid opening large simultaneous bursts
/// when several dashboards and notification requests refresh together.
http.Client createPlatformApiClient() {
  final client = http.Client();
  // Preserve injected clients, including the widget tests' HTTP fixtures.
  if (client is! IOClient) return client;

  client.close();
  return IOClient(HttpClient()..maxConnectionsPerHost = 2);
}
