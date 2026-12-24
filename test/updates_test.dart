import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:tvflow/core/updates.dart';

void main() {
  final bytes = List<int>.generate(5000, (i) => i % 251);
  final good = '${sha256.convert(bytes)}';

  test('the download name differs from the one copies signed with the lost key look for', () {
    expect(apkNameFor('1.3.0'), 'tvflow-1.3.0-android-universal.apk');
    expect(apkNameFor('1.3.0'), isNot('tvflow-1.3.0-android.apk'));
  });

  test('reads the Android package and checksum list from a release', () {
    final u = UpdateChecker.parseRelease({
      'tag_name': 'v1.2.0',
      'assets': [
        {'name': 'tvflow-1.2.0-android-universal.apk', 'browser_download_url': 'https://example.com/a.apk'},
        {'name': 'SHA256SUMS.txt', 'browser_download_url': 'https://example.com/s'},
      ],
    }, '1.1.0')!;
    expect(u.newer, isTrue);
    expect(u.apkUrl.toString(), 'https://example.com/a.apk');
    expect(u.sumsUrl, isNotNull);
  });

  test('ignores a download link that is not https', () {
    final u = UpdateChecker.parseRelease({
      'tag_name': 'v1.2.0',
      'assets': [
        {'name': 'tvflow-1.2.0-android-universal.apk', 'browser_download_url': 'http://example.com/a.apk'},
      ],
    }, '1.1.0')!;
    expect(u.apkUrl, isNull);
  });

  test('finds the checksum for exactly that file', () {
    final sums = '${'a' * 64}  other.apk\n$good  tvflow-1.2.0-android-universal.apk\n';
    expect(checksumFor(sums, 'tvflow-1.2.0-android-universal.apk'), good);
    expect(checksumFor(sums, 'missing.apk'), isNull);
  });

  test('keeps a download only when the checksum matches', () async {
    final dir = await Directory.systemTemp.createTemp('upd');
    addTearDown(() => dir.delete(recursive: true));
    final client = MockClient((_) async => http.Response.bytes(bytes, 200));
    final target = File('${dir.path}/updates/a.apk');
    final url = Uri.parse('https://example.com/a.apk');

    await expectLater(AppUpdater.fetchVerified(client, url, 'b' * 64, target, (_) {}), throwsA(isA<UpdateError>()));
    expect(target.existsSync(), isFalse);
    expect(File('${target.path}.part').existsSync(), isFalse);

    final f = await AppUpdater.fetchVerified(client, url, good, target, (_) {});
    expect(await f.readAsBytes(), bytes);

    // A good copy is reused without downloading again.
    final offline = MockClient((_) async => throw const SocketException('offline'));
    expect((await AppUpdater.fetchVerified(offline, url, good, target, (_) {})).path, target.path);
  });
}
