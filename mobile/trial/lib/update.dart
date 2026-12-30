// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0

// App self-update: where the client looks for a newer build, and how the
// package it downloads is checked before the system installer is asked to
// install it.
//
// The file host serves a small manifest (what `tool/update_manifest.py`
// writes at release time):
//
//   {"version": "2.0.17", "notes": "...",
//    "apks": {"arm64-v8a": {"url": "...", "size": 30586247, "sha256": "..."}, ...}}
//
// GitHub's newest release is asked first; the host's manifest is the
// fallback for when GitHub cannot be reached.

import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:yamabiko_core/yamabiko_core.dart';

import 'theme.dart';

/// The manifest the project's own file host serves (the fallback).
const kUpdateManifestUrl =
    'https://dl.1122275.xyz/yamabiko-android-update.json';

/// The project's newest GitHub release, same packages, asked first.
const kUpdateReleaseUrl =
    'https://api.github.com/repos/jidori0527/marmot-android/releases/latest';

class UpdateAsset {
  final String url;
  final int size;
  final String sha256;
  const UpdateAsset({
    required this.url,
    required this.size,
    required this.sha256,
  });
}

class UpdateInfo {
  final String version;
  final String notes;
  final Map<String, UpdateAsset> apks;
  const UpdateInfo({
    required this.version,
    required this.notes,
    required this.apks,
  });

  UpdateAsset? forAbi(String abi) => apks[abi];
}

/// Compares dotted version strings: positive when [a] is newer than [b]
/// ("2.0.17" against "2.0.16"). A part that is not a number counts as 0.
int compareVersions(String a, String b) {
  final pa = a.split('.');
  final pb = b.split('.');
  final n = pa.length > pb.length ? pa.length : pb.length;
  for (var i = 0; i < n; i++) {
    final x = i < pa.length ? (int.tryParse(pa[i]) ?? 0) : 0;
    final y = i < pb.length ? (int.tryParse(pb[i]) ?? 0) : 0;
    if (x != y) return x > y ? 1 : -1;
  }
  return 0;
}

/// Parses the manifest served by the file host. Null when [text] is not one.
UpdateInfo? parseManifest(String text) {
  try {
    final m = jsonDecode(text);
    if (m is! Map) return null;
    final version = m['version'];
    final apks = m['apks'];
    if (version is! String || apks is! Map) return null;
    final out = <String, UpdateAsset>{};
    apks.forEach((k, v) {
      if (k is! String || v is! Map) return;
      final url = v['url'];
      final size = v['size'];
      final sha = v['sha256'];
      if (url is String && size is num) {
        out[k] = UpdateAsset(
          url: url,
          size: size.toInt(),
          sha256: sha is String ? sha : '',
        );
      }
    });
    if (out.isEmpty) return null;
    return UpdateInfo(
      version: version,
      notes: (m['notes'] ?? '').toString(),
      apks: out,
    );
  } catch (_) {
    return null;
  }
}

/// Parses GitHub's "latest release" answer: `tag_name` (v2.0.17), `body` as
/// notes, and the `yamabiko-android-<abi>-<version>.apk` assets (GitHub puts
/// each asset's SHA-256 in `digest`).
UpdateInfo? parseGithubRelease(String text) {
  try {
    final m = jsonDecode(text);
    if (m is! Map) return null;
    final tag = m['tag_name'];
    if (tag is! String || tag.isEmpty) return null;
    final version = tag.startsWith('v') ? tag.substring(1) : tag;
    final re = RegExp(
      '^yamabiko-android-(arm64-v8a|armeabi-v7a|x86_64)-'
      '${RegExp.escape(version)}'
      r'\.apk$',
    );
    final out = <String, UpdateAsset>{};
    final assets = m['assets'];
    if (assets is List) {
      for (final a in assets) {
        if (a is! Map) continue;
        final name = a['name'];
        final url = a['browser_download_url'];
        final size = a['size'];
        if (name is! String || url is! String || size is! num) continue;
        final hit = re.firstMatch(name);
        if (hit == null) continue;
        final digest = a['digest'];
        var sha = '';
        if (digest is String && digest.startsWith('sha256:')) {
          sha = digest.substring(7);
        }
        out[hit.group(1)!] = UpdateAsset(
          url: url,
          size: size.toInt(),
          sha256: sha,
        );
      }
    }
    if (out.isEmpty) return null;
    return UpdateInfo(
      version: version,
      notes: (m['body'] ?? '').toString(),
      apks: out,
    );
  } catch (_) {
    return null;
  }
}

Future<String?> _get(Uri uri) async {
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
  try {
    final req = await client.getUrl(uri).timeout(const Duration(seconds: 10));
    req.headers.set('User-Agent', 'Yamabiko-Android/$kAppVersion');
    req.headers.set('Accept', 'application/json');
    final res = await req.close().timeout(const Duration(seconds: 10));
    if (res.statusCode != 200) return null;
    return await res
        .transform(utf8.decoder)
        .join()
        .timeout(const Duration(seconds: 20));
  } catch (_) {
    return null;
  } finally {
    client.close(force: true);
  }
}

/// Looks for the newest release: GitHub's release answer first, the
/// project's manifest after. Null when neither could be had.
Future<UpdateInfo?> fetchUpdateInfo() async {
  final gh = await _get(Uri.parse(kUpdateReleaseUrl));
  if (gh != null) {
    final info = parseGithubRelease(gh);
    if (info != null) return info;
  }
  final text = await _get(Uri.parse(kUpdateManifestUrl));
  if (text != null) {
    final info = parseManifest(text);
    if (info != null) return info;
  }
  return null;
}

Future<String> _sha256Of(File f) async {
  final d = await sha256.bind(f.openRead()).first;
  return d.toString();
}

/// Downloads [info]'s package for [abi] into the app's cache, checking its
/// size (when the server says one) and SHA-256; returns the file's path. A
/// package already there and intact is reused.
Future<String> downloadUpdatePackage(
  UpdateInfo info,
  String abi, {
  required void Function(int got, int total) onProgress,
}) async {
  final asset = info.forAbi(abi);
  if (asset == null) {
    throw StateError('没有适配本机 ($abi) 的安装包');
  }
  final cache = await YamabikoCore.cacheDir();
  if (cache.isEmpty) throw StateError('拿不到应用的缓存目录');
  final dir = Directory('$cache/updates');
  if (!await dir.exists()) await dir.create(recursive: true);
  final file = File('${dir.path}/yamabiko-android-$abi-${info.version}.apk');

  if (await file.exists()) {
    final ok = asset.sha256.isEmpty || await _sha256Of(file) == asset.sha256;
    if (ok) {
      onProgress(asset.size, asset.size);
      return file.path;
    }
    await file.delete();
  }

  final part = File('${file.path}.part');
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 15);
  try {
    final req = await client.getUrl(Uri.parse(asset.url));
    req.headers.set('User-Agent', 'Yamabiko-Android/$kAppVersion');
    final res = await req.close();
    if (res.statusCode != 200) {
      throw StateError('下载失败：HTTP ${res.statusCode}');
    }
    final total = res.contentLength > 0 ? res.contentLength : asset.size;
    var got = 0;
    final sink = part.openWrite();
    try {
      await for (final chunk in res) {
        sink.add(chunk);
        got += chunk.length;
        onProgress(got, total);
      }
    } finally {
      await sink.flush();
      await sink.close();
    }
    if (asset.size > 0 && got != asset.size) {
      await part.delete();
      throw StateError('下载不完整：$got / ${asset.size} 字节');
    }
    if (asset.sha256.isNotEmpty) {
      final digest = await _sha256Of(part);
      if (digest != asset.sha256) {
        await part.delete();
        throw StateError('安装包校验不符，请重试');
      }
    }
    await part.rename(file.path);
    return file.path;
  } catch (e) {
    try {
      if (await part.exists()) await part.delete();
    } catch (_) {}
    rethrow;
  } finally {
    client.close(force: true);
  }
}
