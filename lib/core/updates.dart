import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path/path.dart' as path;
import 'package:path_provider/path_provider.dart';

/// Where releases are published. The app only reads the public "latest release" and never sends anything.
const _repo = 'reachneoagent-commits/tvflow';
const releasesPage = 'https://github.com/$_repo/releases/latest';

/// Android (phones, Android TV, Fire TV) can download and install a newer version itself.
@visibleForTesting
bool installsUpdates = Platform.isAndroid;

class UpdateInfo {
  UpdateInfo({required this.current, required this.latest, required this.newer, this.apkUrl, this.sumsUrl, this.notes = ''});
  final String current;
  final String latest;
  final bool newer;

  /// The release's Android package and checksum list; null when the release has none.
  final Uri? apkUrl;
  final Uri? sumsUrl;
  final String notes;

  String get apkName => apkNameFor(latest);

  /// Offered in a pop-up inside TVflow. Elsewhere the FlowApps Launcher or the download page is used.
  bool get inApp => installsUpdates && newer;
  bool get canSelfUpdate => inApp && apkUrl != null && sumsUrl != null;
}

/// Copies up to 1.2.0 look for `tvflow-<version>-android.apk`. They were signed with a key that was lost, so Android
/// refuses to update them. The different name makes them open the download page instead of failing to install.
String apkNameFor(String version) => 'tvflow-$version-android-universal.apk';

/// Checks GitHub for a newer TVflow. Returns null when offline or when there is no release yet.
class UpdateChecker {
  static String? _version;

  static Future<String> currentVersion() async =>
      _version ??= (await PackageInfo.fromPlatform()).version;

  static Future<UpdateInfo?> check() async {
    try {
      final cur = await currentVersion();
      final r = await http
          .get(Uri.https('api.github.com', '/repos/$_repo/releases/latest'), headers: {'Accept': 'application/vnd.github+json'})
          .timeout(const Duration(seconds: 8));
      if (r.statusCode != 200) return null;
      final info = parseRelease(jsonDecode(r.body) as Map, cur);
      if (info != null && !info.newer && Platform.isAndroid) unawaited(AppUpdater.cleanUp());
      return info;
    } catch (e) {
      debugPrint('Update check failed: $e');
      return null;
    }
  }

  @visibleForTesting
  static UpdateInfo? parseRelease(Map release, String current) {
    final tag = release['tag_name'] as String? ?? '';
    final latest = tag.replaceFirst(RegExp(r'^[vV]'), '');
    if (latest.isEmpty) return null;
    Uri? asset(String name) {
      for (final a in (release['assets'] as List? ?? const [])) {
        if (a is Map && a['name'] == name) {
          final u = Uri.tryParse(a['browser_download_url'] as String? ?? '');
          if (u != null && u.scheme == 'https') return u;
        }
      }
      return null;
    }

    return UpdateInfo(
      current: current,
      latest: latest,
      newer: _isNewer(latest, current),
      apkUrl: asset(apkNameFor(latest)),
      sumsUrl: asset('SHA256SUMS.txt'),
      notes: release['body'] as String? ?? '',
    );
  }

  static bool _isNewer(String a, String b) {
    List<int> parts(String v) => v.split('+').first.split('.').map((x) => int.tryParse(x) ?? 0).toList();
    final x = parts(a), y = parts(b);
    for (var i = 0; i < 3; i++) {
      final p = i < x.length ? x[i] : 0, q = i < y.length ? y[i] : 0;
      if (p != q) return p > q;
    }
    return false;
  }
}

/// The published SHA-256 of [name] in a `shasum`-style list, or null.
String? checksumFor(String sums, String name) {
  for (final line in const LineSplitter().convert(sums)) {
    final m = RegExp(r'^([0-9a-fA-F]{64})\s+\*?(.+?)\s*$').firstMatch(line);
    if (m != null && m.group(2) == name) return m.group(1)!.toLowerCase();
  }
  return null;
}

class UpdateError implements Exception {
  UpdateError(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Downloads a release's APK, checks it and hands it to Android's installer. Android asks the
/// user to confirm, and refuses any package not signed with the same key as the installed app.
class AppUpdater {
  static const _channel = MethodChannel('tvflow/device');

  static Future<Directory> _dir() async =>
      Directory(path.join((await getTemporaryDirectory()).path, 'updates'));

  /// Removes downloaded packages once they are no longer needed.
  static Future<void> cleanUp() async {
    try {
      final d = await _dir();
      if (await d.exists()) await d.delete(recursive: true);
    } catch (e) {
      debugPrint('Update clean-up failed: $e');
    }
  }

  static Future<File> download(UpdateInfo u, {required void Function(double? fraction) onProgress, required Future<void> cancel}) async {
    final client = http.Client();
    var cancelled = false;
    unawaited(cancel.then((_) {
      cancelled = true;
      client.close();
    }));
    try {
      final sums = await client.get(u.sumsUrl!).timeout(const Duration(seconds: 20));
      final want = sums.statusCode == 200 ? checksumFor(sums.body, u.apkName) : null;
      if (want == null) throw UpdateError('This release has no checksum, so it was not installed.');
      return await fetchVerified(client, u.apkUrl!, want, File(path.join((await _dir()).path, u.apkName)), onProgress);
    } on UpdateError {
      rethrow;
    } catch (e) {
      debugPrint('Update download failed: $e');
      throw UpdateError(cancelled ? 'Cancelled' : 'The download failed. Check your internet connection and free space, then try again.');
    } finally {
      client.close();
    }
  }

  /// Saves [url] to [target] only if its SHA-256 is [sha]. An already-downloaded good copy is reused.
  @visibleForTesting
  static Future<File> fetchVerified(
      http.Client client, Uri url, String sha, File target, void Function(double? fraction) onProgress) async {
    if (await target.exists() && '${await sha256.bind(target.openRead()).first}' == sha) return target;
    // Only one package is ever kept.
    if (await target.parent.exists()) await target.parent.delete(recursive: true);
    await target.parent.create(recursive: true);
    final part = File('${target.path}.part');
    final res = await client.send(http.Request('GET', url)).timeout(const Duration(seconds: 20));
    if (res.statusCode != 200) throw UpdateError('The download failed (error ${res.statusCode}). Try again later.');
    final total = res.contentLength;
    var got = 0, shown = -1;
    final out = part.openWrite();
    try {
      await for (final chunk in res.stream.timeout(const Duration(seconds: 30))) {
        out.add(chunk);
        await out.flush();
        got += chunk.length;
        final pct = total == null || total == 0 ? -1 : got * 100 ~/ total;
        if (pct != shown) onProgress((shown = pct) < 0 ? null : pct / 100);
      }
    } finally {
      await out.close();
    }
    if ('${await sha256.bind(part.openRead()).first}' != sha) {
      await part.delete();
      throw UpdateError('The downloaded file did not match the published checksum, so it was not installed.');
    }
    return part.rename(target.path);
  }

  /// Whether Android currently lets TVflow install packages.
  static Future<bool> canInstall() async => await _channel.invokeMethod<bool>('canInstall') ?? true;

  static Future<bool> openInstallSettings() async => await _channel.invokeMethod<bool>('openInstallSettings') ?? false;

  static Future<bool> install(File apk) async => await _channel.invokeMethod<bool>('installApk', apk.path) ?? false;
}
