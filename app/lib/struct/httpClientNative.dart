import 'dart:io';

import 'package:cronet_http/cronet_http.dart';
import 'package:http/http.dart' as http;

/// On Android, a Cronet client: Android's own network stack, so TLS is checked
/// against res/xml/network_security_config.xml, which trusts CAs the user
/// installed on the phone. dart:io's HttpClient knows only the system roots,
/// so a server behind a private CA failed every request.
///
/// APKs are built with `--dart-define=cronetHttpNoPlay=true`, which bundles
/// Cronet in the APK instead of taking it from Google Play Services.
http.Client createHttpClient() {
  if (Platform.isAndroid) {
    try {
      return CronetClient.fromCronetEngine(_cronetEngine);
    } catch (e) {
      // Never let a broken Cronet take sync down: dart:io still reaches a
      // publicly trusted server. See specs/01-local-first-invariant.md.
      print("Cronet unavailable, falling back to dart:io: $e");
    }
  }
  return http.Client();
}

// One engine shared by every client: it owns the connection pool.
final CronetEngine _cronetEngine = CronetEngine.build();
