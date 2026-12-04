import 'dart:convert';

import 'package:shelf/shelf.dart';
import 'package:sqlite3/sqlite3.dart';

import '../auth/auth_service.dart';
import 'budget_data.dart';
import 'mcp_tools.dart';

/// The stateless revision: no handshake, per-request `_meta`, mirrored headers.
const modernProtocolVersion = '2026-07-28';

/// Revisions with an `initialize` handshake, served here without sessions.
const legacyProtocolVersions = ['2025-11-25', '2025-06-18', '2025-03-26'];

const _maxBodyBytes = 1024 * 1024;

// JSON-RPC and MCP error codes.
const _parseError = -32700;
const _invalidRequest = -32600;
const _methodNotFound = -32601;
const _invalidParams = -32602;
const _headerMismatch = -32020;
const _unsupportedVersion = -32022;

Response _json(int status, Object body) =>
    Response(status, body: jsonEncode(body), headers: {'content-type': 'application/json'});

Response _rpcError(int status, Object? id, int code, String message, [Object? data]) => _json(status, {
      'jsonrpc': '2.0',
      'id': id,
      'error': {'code': code, 'message': message, if (data != null) 'data': data},
    });

/// `POST /mcp`: the Model Context Protocol over Streamable HTTP, for AI agents
/// holding an API token. See specs/10-mcp-server.md and docs/server/mcp.md.
///
/// Serves both protocol eras from one endpoint, told apart by the
/// `MCP-Protocol-Version` header, and answers every request with one JSON body
/// -- no sessions, no SSE, no server-to-client requests.
Handler buildMcpHandler(AuthService authService, Database db, {String? serverVersion}) {
  return (Request request) async {
    // DNS-rebinding guard the transport spec requires. Agents are not
    // browsers and send no Origin; a browser page on another site does.
    final origin = request.headers['origin'];
    if (origin != null && Uri.tryParse(origin)?.host != request.requestedUri.host) {
      return _json(403, {'error': 'origin not allowed'});
    }

    // API tokens only, and only from the header: a session cookie riding along
    // from a browser must not reach this.
    final header = request.headers['authorization'];
    final AuthUser user;
    final ApiToken token;
    try {
      if (header == null || !header.startsWith('Bearer ')) throw InvalidSessionException();
      (user, token) = authService.authenticateApiToken(header.substring('Bearer '.length).trim());
    } on InvalidSessionException {
      return Response(401,
          body: 'API token missing, invalid or revoked',
          headers: {'www-authenticate': 'Bearer realm="cashew-mcp"'});
    }

    final body = await _readCapped(request);
    if (body == null) return _json(413, {'error': 'request body over 1 MiB'});
    final Object? message;
    try {
      message = jsonDecode(utf8.decode(body));
    } on FormatException {
      return _rpcError(400, null, _parseError, 'Parse error');
    }
    if (message is! Map<String, dynamic> || message['jsonrpc'] != '2.0' || message['method'] is! String) {
      return _rpcError(400, null, _invalidRequest, 'Expected one JSON-RPC 2.0 request or notification');
    }
    final method = message['method'] as String;
    final id = message['id'];
    final isNotification = !message.containsKey('id');
    final params = message['params'] is Map<String, dynamic> ? message['params'] as Map<String, dynamic> : const <String, dynamic>{};

    final version = request.headers['mcp-protocol-version'];
    final modern = version == modernProtocolVersion;
    if (version != null && !modern && !legacyProtocolVersions.contains(version)) {
      return _rpcError(400, id, _unsupportedVersion, 'Unsupported protocol version',
          {'supported': [modernProtocolVersion, ...legacyProtocolVersions], 'requested': version});
    }

    if (isNotification) return Response(202);

    if (modern) {
      final mismatch = _findHeaderMismatch(request, method, params);
      if (mismatch != null) return _rpcError(400, id, _headerMismatch, 'Header mismatch: $mismatch');
    }

    final call = _Call(BudgetData(db, user.datasetId), token, serverVersion ?? 'dev');
    final Map<String, dynamic>? result;
    try {
      result = modern ? call.modern(method, params) : call.legacy(method, params);
    } on _RpcException catch (e) {
      return _rpcError(200, id, e.code, e.message);
    }
    if (result == null) {
      return _rpcError(modern ? 404 : 200, id, _methodNotFound, 'Method not found: $method');
    }
    return _json(200, {
      'jsonrpc': '2.0',
      'id': id,
      'result': modern ? {'resultType': 'complete', ...result} : result,
    });
  };
}

/// What the 2026-07-28 transport requires to agree between headers and body,
/// or null when it does.
String? _findHeaderMismatch(Request request, String method, Map<String, dynamic> params) {
  if (request.headers['mcp-method'] != method) return 'Mcp-Method does not match the body method';
  final meta = params['_meta'];
  if (meta is! Map || meta['io.modelcontextprotocol/protocolVersion'] != modernProtocolVersion) {
    return 'MCP-Protocol-Version does not match _meta io.modelcontextprotocol/protocolVersion';
  }
  if (method == 'tools/call' && _decodeHeaderValue(request.headers['mcp-name']) != params['name']) {
    return 'Mcp-Name does not match the body tool name';
  }
  return null;
}

/// Undoes the `=?base64?…?=` sentinel the transport uses for header values
/// that are not plain ASCII.
String? _decodeHeaderValue(String? value) {
  if (value == null || !value.startsWith('=?base64?') || !value.endsWith('?=')) return value;
  try {
    return utf8.decode(base64.decode(value.substring(9, value.length - 2)));
  } on FormatException {
    return null;
  }
}

/// The body, or null once it passes the cap. Reads no further than the cap, so
/// an oversized body costs at most 1 MiB of memory.
Future<List<int>?> _readCapped(Request request) async {
  if ((request.contentLength ?? 0) > _maxBodyBytes) return null;
  final bytes = <int>[];
  await for (final chunk in request.read()) {
    bytes.addAll(chunk);
    if (bytes.length > _maxBodyBytes) return null;
  }
  return bytes;
}

class _RpcException implements Exception {
  final int code;
  final String message;
  _RpcException(this.code, this.message);
}

/// One request's view: the caller's dataset and token.
class _Call {
  final BudgetData data;
  final ApiToken token;
  final String serverVersion;

  _Call(this.data, this.token, this.serverVersion);

  Map<String, dynamic> get _serverInfo => {'name': 'cashew-selfhosted', 'version': serverVersion};
  static const _capabilities = {'tools': {'listChanged': false}};

  /// Write tools are not even listed for a read-only token.
  Iterable<McpTool> get _visibleTools => mcpTools.where((t) => token.canWrite || !t.writes);

  Map<String, dynamic>? legacy(String method, Map<String, dynamic> params) => switch (method) {
        'initialize' => {
            'protocolVersion': legacyProtocolVersions.contains(params['protocolVersion'])
                ? params['protocolVersion']
                : legacyProtocolVersions.first,
            'capabilities': _capabilities,
            'serverInfo': _serverInfo,
            'instructions': mcpInstructions,
          },
        'ping' => {},
        'tools/list' => _toolsList(),
        'tools/call' => _toolsCall(params),
        _ => null,
      };

  Map<String, dynamic>? modern(String method, Map<String, dynamic> params) => switch (method) {
        'server/discover' => {
            'supportedVersions': [modernProtocolVersion, ...legacyProtocolVersions],
            'capabilities': _capabilities,
            '_meta': {'io.modelcontextprotocol/serverInfo': _serverInfo},
            'instructions': mcpInstructions,
            // Private and uncached: what a token may do can change at any time.
            'ttlMs': 0,
            'cacheScope': 'private',
          },
        'tools/list' => {..._toolsList(), 'ttlMs': 0, 'cacheScope': 'private'},
        'tools/call' => _toolsCall(params),
        _ => null,
      };

  Map<String, dynamic> _toolsList() => {
        'tools': [for (final t in _visibleTools) t.toJson()],
      };

  Map<String, dynamic> _toolsCall(Map<String, dynamic> params) {
    final name = params['name'];
    final tool = mcpTools.where((t) => t.name == name).firstOrNull;
    if (tool == null) throw _RpcException(_invalidParams, 'Unknown tool: $name');
    final arguments = params['arguments'] ?? const <String, dynamic>{};
    if (arguments is! Map<String, dynamic>) throw _RpcException(_invalidParams, '"arguments" must be an object');

    Map<String, dynamic> fail(String message) => {
          'content': [
            {'type': 'text', 'text': message},
          ],
          'isError': true,
        };
    // Checked before the tool runs, so a read-only token never reaches a
    // write path at all.
    if (tool.writes && !token.canWrite) return fail('This API token is read-only.');
    try {
      final result = tool.run(data, arguments, 'mcp:${token.id}');
      return {
        'content': [
          {'type': 'text', 'text': jsonEncode(result)},
        ],
        'structuredContent': result,
      };
    } on ToolError catch (e) {
      return fail(e.message);
    }
  }
}
