// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:yamabiko_gui/main.dart';

void main() {
  // The core at a socket file: the panel reaches it with no port.
  test('Api.at reaches a core through a socket file', () async {
    final dir = await Directory.systemTemp.createTemp('yamabiko-gui');
    addTearDown(() => dir.delete(recursive: true));
    final path = '${dir.path}${Platform.pathSeparator}yamabiko.sock';
    final server = await HttpServer.bind(
        InternetAddress(path, type: InternetAddressType.unix), 0);
    addTearDown(server.close);
    String? asked;
    server.listen((r) {
      asked = '${r.method} ${r.uri.path} ${r.headers.host}';
      r.response
        ..headers.contentType = ContentType.json
        ..write(jsonEncode({
          'active': 'a',
          'exits': ['a']
        }))
        ..close();
    });
    final api = Api.at('unix:$path');
    addTearDown(api.close);
    expect((await api.status()).active, 'a');
    expect(asked, 'GET /status localhost');
    // An address and port is asked as before.
    expect(Api.at('http://127.0.0.1:9311').base, 'http://127.0.0.1:9311');
  });

  test('switchExit uses POST and preserves the exit name', () async {
    late http.Request seen;
    final client = MockClient((request) async {
      seen = request;
      return http.Response(
        jsonEncode({
          'active': 'Tokyo & Osaka',
          'exits': ['Tokyo & Osaka'],
          'stats': <String, dynamic>{},
        }),
        200,
        headers: {'content-type': 'application/json'},
      );
    });
    final api = Api('http://127.0.0.1:9301', client: client);
    addTearDown(api.close);

    final status = await api.switchExit('Tokyo & Osaka');

    expect(seen.method, 'POST');
    expect(seen.url.path, '/switch');
    expect(seen.url.queryParameters['exit'], 'Tokyo & Osaka');
    expect(status.active, 'Tokyo & Osaka');
  });

  // The http package reads JSON as UTF-8 when no charset is named; this holds
  // it to that, for exits named in kana and the dashes in the log.
  test('what yamabiko sends is read as UTF-8, charset named or not', () async {
    for (final type in [
      'application/json',
      'application/json; charset=utf-8'
    ]) {
      final client = MockClient((request) async {
        final body = request.url.path == '/logs'
            ? {
                'last': 1,
                'lines': [
                  {'n': 1, 'text': 'split tunnel up — 8796 direct · やまびこ'}
                ]
              }
            : {
                'active': 'せんだい',
                'exits': ['せんだい'],
                'stats': <String, dynamic>{},
              };
        return http.Response.bytes(utf8.encode(jsonEncode(body)), 200,
            headers: {'content-type': type});
      });
      final api = Api('http://127.0.0.1:9301', client: client);
      addTearDown(api.close);
      expect((await api.status()).active, 'せんだい', reason: type);
      final page = await api.logs(0);
      expect(page.lines.single.text, 'split tunnel up — 8796 direct · やまびこ',
          reason: type);
    }
  });

  test('Status tolerates omitted optional statistics', () {
    final status = Status.fromJson({
      'active': 'a',
      'exits': ['a', 'b'],
    });
    expect(status.active, 'a');
    expect(status.exits, ['a', 'b']);
    expect(status.stats, isEmpty);
    expect(status.hops, isEmpty);
  });
}
