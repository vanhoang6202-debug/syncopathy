import 'dart:convert';
import 'dart:io';

import 'package:syncopathy/logging.dart';

class LocalControlServer {
  HttpServer? _server;
  final Set<WebSocket> _clients = {};

  final void Function(int min, int max) onSetStrokeRange;
  final void Function(bool paused) onSetPaused;
  final Map<String, dynamic> Function() onGetStatus;

  LocalControlServer({
    required this.onSetStrokeRange,
    required this.onSetPaused,
    required this.onGetStatus,
  });

  Future<void> start({int port = 12349}) async {
    try {
      _server = await HttpServer.bind(InternetAddress.loopbackIPv4, port);
      Logger.info('LocalControlServer listening on 127.0.0.1:$port');
      _server!.listen(_handleRequest);
    } catch (e) {
      Logger.warning('LocalControlServer failed to bind port $port: $e');
    }
  }

  Future<void> stop() async {
    for (final ws in _clients.toList()) {
      try {
        await ws.close();
      } catch (_) {}
    }
    _clients.clear();
    await _server?.close(force: true);
    _server = null;
  }

  void _applyPayload(Map<String, dynamic> data) {
    final rawMin = data['min'];
    final rawMax = data['max'];
    if (rawMin is num && rawMax is num) {
      final minVal = rawMin.round().clamp(0, 99);
      final maxVal = rawMax.round().clamp(minVal + 1, 100);
      onSetStrokeRange(minVal, maxVal);
    }
    final rawPaused = data['paused'];
    if (rawPaused is bool) {
      onSetPaused(rawPaused);
    }
  }

  Future<void> _handleRequest(HttpRequest req) async {
    try {
      req.response.headers.set('Access-Control-Allow-Origin', '*');
      req.response.headers.set('Access-Control-Allow-Methods', 'GET, POST, OPTIONS');
      req.response.headers.set('Access-Control-Allow-Headers', 'Content-Type');

      if (req.method == 'OPTIONS') {
        req.response.statusCode = HttpStatus.noContent;
        await req.response.close();
        return;
      }

      if (req.uri.path == '/ws' && WebSocketTransformer.isUpgradeRequest(req)) {
        final ws = await WebSocketTransformer.upgrade(req);
        _clients.add(ws);
        ws.add(jsonEncode({'ok': true, 'status': onGetStatus()}));
        ws.listen(
          (raw) {
            try {
              final data = jsonDecode(raw.toString());
              if (data is Map<String, dynamic>) {
                _applyPayload(data);
                if (data['getStatus'] == true) {
                  ws.add(jsonEncode({'ok': true, 'status': onGetStatus()}));
                }
              }
            } catch (_) {}
          },
          onDone: () => _clients.remove(ws),
          onError: (_) => _clients.remove(ws),
        );
        return;
      }

      if (req.method == 'POST' && req.uri.path == '/control') {
        final body = await utf8.decoder.bind(req).join();
        final data = jsonDecode(body);
        if (data is Map<String, dynamic>) {
          _applyPayload(data);
        }
        req.response
          ..headers.contentType = ContentType.json
          ..write(jsonEncode({'ok': true, 'status': onGetStatus()}));
        await req.response.close();
        return;
      }

      if (req.method == 'GET' && req.uri.path == '/status') {
        req.response
          ..headers.contentType = ContentType.json
          ..write(jsonEncode(onGetStatus()));
        await req.response.close();
        return;
      }

      req.response.statusCode = HttpStatus.notFound;
      await req.response.close();
    } catch (_) {
      try {
        req.response.statusCode = HttpStatus.internalServerError;
        await req.response.close();
      } catch (_) {}
    }
  }
}
