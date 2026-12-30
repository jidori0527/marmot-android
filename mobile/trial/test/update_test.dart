import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:yamabiko_trial/update.dart';

void main() {
  group('compareVersions', () {
    test('orders dotted versions', () {
      expect(compareVersions('2.0.17', '2.0.16'), greaterThan(0));
      expect(compareVersions('2.0.16', '2.0.17'), lessThan(0));
      expect(compareVersions('2.0.17', '2.0.17'), 0);
      expect(compareVersions('2.0.9', '2.0.10'), lessThan(0));
      expect(compareVersions('2.1', '2.0.99'), greaterThan(0));
    });
  });

  group('parseManifest', () {
    final m = {
      'version': '2.0.17',
      'notes': 'two fixes',
      'apks': {
        'arm64-v8a': {
          'url': 'https://example.test/a.apk',
          'size': 30586247,
          'sha256': 'ab' * 32,
        },
      },
    };

    test('reads version, notes and the per-ABI package', () {
      final info = parseManifest(jsonEncode(m));
      expect(info, isNotNull);
      expect(info!.version, '2.0.17');
      expect(info.notes, 'two fixes');
      final a = info.forAbi('arm64-v8a');
      expect(a, isNotNull);
      expect(a!.url, 'https://example.test/a.apk');
      expect(a.size, 30586247);
      expect(a.sha256, 'ab' * 32);
      expect(info.forAbi('x86_64'), isNull);
    });

    test('rejects what is not a manifest', () {
      expect(parseManifest('not json'), isNull);
      expect(parseManifest('{"version": "2.0.17"}'), isNull);
      expect(parseManifest('{"version": 17, "apks": {}}'), isNull);
    });
  });

  group('parseGithubRelease', () {
    test('reads the tag, body and the versioned assets', () {
      final rel = {
        'tag_name': 'v2.0.17',
        'body': 'notes from github',
        'assets': [
          {
            'name': 'yamabiko-android-arm64-v8a-2.0.17.apk',
            'browser_download_url': 'https://github.test/a.apk',
            'size': 1,
            'digest': 'sha256:cd' * 1,
          },
          {
            'name': 'yamabiko-android-arm64-v8a-2.0.16.apk',
            'browser_download_url': 'https://github.test/old.apk',
            'size': 1,
          },
          {
            'name': 'SHA256SUMS-2.0.17.txt',
            'browser_download_url': 'https://github.test/sums.txt',
            'size': 10,
          },
        ],
      };
      final info = parseGithubRelease(jsonEncode(rel));
      expect(info, isNotNull);
      expect(info!.version, '2.0.17');
      expect(info.notes, 'notes from github');
      expect(info.apks.keys, ['arm64-v8a']);
      expect(info.apks['arm64-v8a']!.url, 'https://github.test/a.apk');
      // 'sha256:' + 'cd' (a malformed digest in this sample, read as-is)
      expect(info.apks['arm64-v8a']!.sha256, 'cd');
    });

    test('rejects a release without matching assets', () {
      expect(parseGithubRelease('{}'), isNull);
      expect(
        parseGithubRelease(jsonEncode({'tag_name': 'v2.0.17', 'assets': []})),
        isNull,
      );
    });
  });
}
