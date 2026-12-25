import 'dart:convert';
import 'package:http/http.dart' as http;

class DeviceFeed {
  final Uri server;
  final String _code;
  http.Client? _client;
  DeviceFeed(this.server, this._code);
  static DeviceFeed? parse(String host, String code) {
    final url = Uri.tryParse(host.trim());
    if (url == null ||
        url.scheme != 'https' ||
        url.host.isEmpty ||
        url.userInfo.isNotEmpty ||
        url.hasQuery ||
        url.hasFragment ||
        !['', '/'].contains(url.path) ||
        !RegExp(r'^tmt_[0-9a-f]{64}$').hasMatch(code.trim()))
      return null;
    return DeviceFeed(url, code.trim());
  }

  Future<Map> recordings(String query) async {
    final client = http.Client();
    try {
      final req = http.Request('GET', server.resolve('/live?$query'))
        ..followRedirects = false
        ..headers['Authorization'] = 'Bearer $_code';
      final response = await client
          .send(req)
          .timeout(const Duration(seconds: 12));
      if (response.statusCode == 403) throw const AccessDenied();
      if (response.statusCode != 200 ||
          response.headers['content-type']?.startsWith('application/json') !=
              true)
        throw const FormatException('Recording service unavailable');
      return jsonDecode(
            await response.stream.bytesToString().timeout(
              const Duration(seconds: 25),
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
      final request = http.Request('GET', server.resolve('/live?rank=$rank'))
        ..followRedirects = false
        ..headers['Authorization'] = 'Bearer $_code';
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
          .timeout(const Duration(seconds: 8));
      await for (final line in lines) {
        final data = jsonDecode(line) as Map;
        if (data['items'] is! List || data['items'].length != 3)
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
