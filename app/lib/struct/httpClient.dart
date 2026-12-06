import 'package:http/http.dart' as http;

/// Web build of [createHttpClient]: the browser's own stack, which already
/// trusts what the OS trusts. Android's lives in httpClientNative.dart.
http.Client createHttpClient() => http.Client();
