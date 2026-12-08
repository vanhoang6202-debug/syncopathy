import 'dart:convert';
import 'dart:io';

class LocalControlServer {
  HttpServer? _server;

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
      _server!.listen(_handleRequest);
    } catch (e) {
      // Bỏ qua nếu cổng bận để không làm ảnh hưởng khởi động app
    }
  }

  Future<void> stop() async {
    await _server?.close(force: true);
    _server = null;
  }

  void _applyPayload(Map<String, dynamic> data) {
    if (data.containsKey('min') && data.containsKey('max')) {
      final minVal = (data['min'] as num).round().clamp(0, 95);
      final maxVal = (data['max'] as num).round().clamp(minVal + 5, 100);
      onSetStrokeRange(minVal, maxVal);
    }
    if (data.containsKey('paused')) {
      onSetPaused(data['paused'] == true);
    }
  }

  Future<void> _handleRequest(HttpRequest req) async {
    try {
      if (req.uri.path == '/ws' && WebSocketTransformer.isUpgradeRequest(req)) {
        final ws = await WebSocketTransformer.upgrade(req);
        ws.add(jsonEncode({'ok': true, 'status': onGetStatus()}));
        ws.listen((raw) {
          try {
            final data = jsonDecode(raw.toString());
            if (data is Map<String, dynamic>) {
              _applyPayload(data);
            }
          } catch (_) {}
        });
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
