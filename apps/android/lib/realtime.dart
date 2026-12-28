import 'dart:convert';
import 'package:http/http.dart' as http;

class DeviceFeed {
  final Uri server;

  http.Client? _client;
  DeviceFeed(this.server);
  static DeviceFeed? parse(String host) {
    final url = Uri.tryParse(host.trim());
    if (url == null ||
        url.scheme != 'https' ||
        url.host.isEmpty ||
        url.userInfo.isNotEmpty ||
        url.hasQuery ||
        url.hasFragment ||
        !['', '/'].contains(url.path))
      return null;
    return DeviceFeed(url);
  }

  Future<Map> recordings(String query) async {
    final client = http.Client();
    try {
      final req = http.Request('GET', server.resolve('/live?$query'))
        ..followRedirects = false;
      final response = await client
          .send(req)
          .timeout(const Duration(seconds: 120));
      if (response.statusCode == 403) throw const AccessDenied();
      if (response.statusCode != 200 ||
          response.headers['content-type']?.startsWith('application/json') !=
              true)
        throw const FormatException('Recording service unavailable');
      return jsonDecode(
            await response.stream.bytesToString().timeout(
              const Duration(seconds: 120),
            ),
          )
          as Map;
    } finally {
      client.close();
    }
  }

  void close() {
    _client?.close();
    _client = null;
  }

  Stream<Map> updates(int rank, {http.Client? client}) async* {
    close();
    final connection = _client = client ?? http.Client();
    try {
      final request = http.Request(
        'GET',
        server.resolve('/live?rank=$rank&scope=nse'),
      )..followRedirects = false;
      final result = await connection
          .send(request)
          .timeout(const Duration(seconds: 10));
      if ([401, 403].contains(result.statusCode)) throw const AccessDenied();
      if (result.statusCode != 200 ||
          result.headers['content-type']?.startsWith('application/x-ndjson') !=
              true)
        throw const FormatException();
      final lines = result.stream
          .transform(utf8.decoder)
          .transform(const LineSplitter())
          .timeout(const Duration(seconds: 16));
      await for (final line in lines) {
        final data = jsonDecode(line) as Map;
        if (data['items'] is! List || ![2, 3].contains(data['items'].length))
          throw const FormatException();
        yield data;
      }
    } finally {
      connection.close();
      if (identical(_client, connection)) _client = null;
    }
  }
}

class AccessDenied implements Exception {
  const AccessDenied();
}
