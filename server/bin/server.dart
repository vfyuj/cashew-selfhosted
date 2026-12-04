import 'dart:io';

import 'package:shelf/shelf.dart';
import 'package:shelf/shelf_io.dart' as shelf_io;

import 'package:server/src/api.dart';
import 'package:server/src/auth/auth_service.dart';
import 'package:server/src/database.dart';
import 'package:server/src/web_handler.dart';

Future<void> main(List<String> args) async {
  final port = int.parse(Platform.environment['PORT'] ?? '8080');
  final dataDir = Platform.environment['DATA_DIR'] ?? './data';
  // Unset in local API-only dev; set (by the Dockerfile) to the compiled
  // Flutter web build so one server serves both the UI and the API from
  // the same origin -- no separate web container, no CORS needed.
  final webDir = Platform.environment['WEB_DIR'];

  final db = openDatabase(dataDir);
  final authService = AuthService(db);

  // Sessions are only cleared lazily when their own token shows up again, so
  // anything belonging to a device that never came back would otherwise stay
  // forever. Startup is the natural place to sweep.
  final prunedSessions = authService.pruneExpiredSessions();
  if (prunedSessions > 0) {
    print('Pruned $prunedSessions expired session(s)');
  }

  // Reported by /health so a deploy can be confirmed without opening the app.
  // Read from the web build itself, so it always matches what the browser gets.
  final appVersion = webDir == null ? null : readWebBuildVersion(webDir);

  final apiHandler = buildApiRouter(authService, db, dataDir, appVersion: appVersion).call;
  final rootHandler = webDir == null
      ? apiHandler
      // 404 only: Cascade's default also falls through on 405, which would turn /mcp's 405 into index.html.
      : Cascade(statusCodes: const [404]).add(apiHandler).add(buildWebHandler(webDir)).handler;

  // On by default: the operator is more likely to need "what did the server
  // see?" than to need the last few megabytes of SD card. Kept affordable by
  // log rotation in docker-compose.yml rather than by staying silent. Set
  // LOG_REQUESTS=false to turn it off entirely.
  final logRequestsEnabled =
      (Platform.environment['LOG_REQUESTS'] ?? 'true').toLowerCase() != 'false';
  final handler = logRequestsEnabled
      ? const Pipeline().addMiddleware(logRequests()).addHandler(rootHandler)
      : rootHandler;

  final server = await shelf_io.serve(handler, InternetAddress.anyIPv4, port);
  print('Server listening on port ${server.port}');
  if (authService.countUsers() == 0) {
    print('This instance has no accounts yet -- open it in a browser to create');
    print('the administrator account.');
  }
}
