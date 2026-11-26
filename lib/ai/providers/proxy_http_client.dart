import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';

/// Builds an [http.Client] configured with an optional manual HTTP proxy.
///
/// Dart on Windows does not automatically inherit Windows system proxy settings,
/// so users behind a proxy can specify e.g. `http://127.0.0.1:7890`.
http.Client createAiHttpClient({String proxy = ''}) {
  final trimmed = proxy.trim();
  if (trimmed.isEmpty) return http.Client();
  final candidate = trimmed.contains('://') ? trimmed : 'http://$trimmed';
  final uri = Uri.tryParse(candidate);
  if (uri == null || uri.host.isEmpty || uri.port <= 0) {
    return http.Client();
  }
  final ioClient = HttpClient()
    ..findProxy = (_) => 'PROXY ${uri.host}:${uri.port}; DIRECT';
  return IOClient(ioClient);
}
