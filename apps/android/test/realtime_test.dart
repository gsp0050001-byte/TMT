import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:tmt_cio/realtime.dart';

void main() {
  const host = 'https://feed.example.org';
  final code = 'tmt_${'f' * 64}';
  test('private origin and device code required', () {
    for (final url in [
      'http://feed.example.org',
      'https://me@feed.example.org',
      'https://feed.example.org/?key=value',
    ]) {
      expect(DeviceFeed.parse(url, code), isNull);
    }
    expect(DeviceFeed.parse(host, 'broker-token'), isNull);
  });
  test(
    'stream uses authorization header and delivers consecutive spot updates',
    () async {
      final client = MockClient((request) async {
        expect(request.url.toString(), '$host/live?rank=1');
        expect(request.headers['Authorization'], 'Bearer $code');
        expect(request.followRedirects, isFalse);
        return http.Response(
          [101, 102]
              .map(
                (v) => jsonEncode({
                  'state': 'connected',
                  'items': [
                    {
                      'price': {'spot': v},
                    },
                    {},
                    {},
                  ],
                }),
              )
              .join('\n'),
          200,
          headers: {'content-type': 'application/x-ndjson'},
        );
      });
      expect(
        await DeviceFeed.parse(host, code)!
            .updates(1, client: client)
            .map((e) => e['items'][0]['price']['spot'])
            .toList(),
        [101, 102],
      );
    },
  );
  test('device denial stops the stream', () async {
    final client = MockClient((_) async => http.Response('', 403));
    await expectLater(
      DeviceFeed.parse(host, code)!.updates(0, client: client).first,
      throwsA(isA<AccessDenied>()),
    );
  });
}
