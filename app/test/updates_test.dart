import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:arman_vpn/app_info.dart';
import 'package:arman_vpn/core/updates.dart';

/// A release server on loopback in GitHub's place: [routes] maps
/// "METHOD /path" to a status and a body; anything else is 404.
Future<String> serve(
  Map<String, (int, String)> routes, {
  List<String>? requests,
}) async {
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  addTearDown(() => server.close(force: true));
  server.listen((req) {
    requests?.add('${req.method} ${req.uri.path}');
    final (status, body) = routes['${req.method} ${req.uri.path}'] ?? (404, '');
    req.response.statusCode = status;
    if (req.method != 'HEAD') req.response.write(body);
    req.response.close();
  });
  return 'http://127.0.0.1:${server.port}';
}

void main() {
  const page = 'https://github.com/o/r/releases/tag/v1.2.3';

  test('a Download link fetches the newest release, passed on later too', () {
    expect(
      latestLink(
        'https://github.com/o/r/releases/download/v1.0.22/Arman-VPN-Android-universal.apk',
      ),
      'https://github.com/o/r/releases/latest/download/MozillaVPN-Android-universal.apk',
    );
    // A release page's file.
    expect(
      latestLink(apkUrl(page, 'arm64-v8a')),
      'https://github.com/o/r/releases/latest/download/MozillaVPN-Android-arm64-v8a.apk',
    );
    expect(
      latestLink(releaseFileUrl(page, windowsName(installed: true))),
      'https://github.com/o/r/releases/latest/download/MozillaVPN-Windows-Setup-x64.exe',
    );
    // Other hosts' links stay as they are.
    for (final url in [
      'https://downloads.example/download/v1.2.3/Arman-VPN-Android-universal.apk',
      'https://github.com/o/r/releases/tag/v1.2.3',
      'https://github.com/o/r/releases/download/v1.2.3/file?x=1',
    ]) {
      expect(latestLink(url), url);
    }
  });

  test('a version just installed looks for the next one at once', () {
    final now = DateTime(2026, 12, 10, 12);
    final hourAgo = now.subtract(const Duration(hours: 1));
    // Never looked, or a day ago: due.
    expect(Updates.checkDue(null, '', now, version: '1.0.24'), isTrue);
    expect(
      Updates.checkDue(
        now.subtract(Updates.every),
        '1.0.24',
        now,
        version: '1.0.24',
      ),
      isTrue,
    );
    // This version looked an hour ago: not yet.
    expect(Updates.checkDue(hourAgo, '1.0.24', now, version: '1.0.24'), isFalse);
    // The version this update replaced looked an hour ago (or one from
    // before the version was kept): due.
    expect(Updates.checkDue(hourAgo, '1.0.23', now, version: '1.0.24'), isTrue);
    expect(Updates.checkDue(hourAgo, '', now, version: '1.0.24'), isTrue);
  });

  test('a phone downloads the APK for its processor', () {
    expect(
      apkUrl(page, 'arm64-v8a'),
      'https://github.com/o/r/releases/download/v1.2.3/MozillaVPN-Android-arm64-v8a.apk',
    );
    expect(
      apkUrl(page, 'armeabi-v7a'),
      endsWith('/v1.2.3/MozillaVPN-Android-armeabi-v7a.apk'),
    );
    expect(apkUrl(page, 'x86_64'), endsWith('-x86_64.apk'));
  });

  test('another processor gets the universal APK', () {
    expect(
      apkUrl(page, 'x86'),
      endsWith('/MozillaVPN-Android-universal.apk'),
    );
    expect(
      apkUrl(page, ''),
      endsWith('/MozillaVPN-Android-universal.apk'),
    );
  });

  test('a computer downloads the file for its kind of copy', () {
    expect(
      releaseFileUrl(page, windowsName(installed: true)),
      'https://github.com/o/r/releases/download/v1.2.3/MozillaVPN-Windows-Setup-x64.exe',
    );
    expect(
      releaseFileUrl(page, windowsName(installed: false)),
      endsWith('/MozillaVPN-Windows-x64.zip'),
    );
    expect(linuxName('3.10.0 (stable) on "linux_arm64"'), 'Linux-arm64.tar.gz');
    expect(linuxName('3.10.0 (stable) on "linux_x64"'), 'Linux-amd64.tar.gz');
  });

  test('a copy that runs from the AppImage takes the AppImage', () {
    const x64 = '3.10.0 (stable) on "linux_x64"';
    const arm = '3.10.0 (stable) on "linux_arm64"';
    expect(linuxName(x64, packaging: 'appimage'), 'Linux-x86_64.AppImage');
    expect(linuxName(arm, packaging: 'appimage'), 'Linux-aarch64.AppImage');
    expect(archiveKey('linux', x64, packaging: 'appimage'), 'appimage-amd64');
    expect(archiveKey('linux', arm, packaging: 'appimage'), 'appimage-arm64');
    expect(archiveKey('linux', arm, packaging: ''), 'arm64');
    const env = {
      'APPIMAGE': '/home/u/Apps/MozillaVPN-Linux-x86_64.AppImage',
      'APPDIR': '/tmp/.mount_ArmanAb12',
    };
    expect(
      appImageOf(env, '/tmp/.mount_ArmanAb12/arman-vpn/arman-vpn'),
      '/home/u/Apps/MozillaVPN-Linux-x86_64.AppImage',
    );
    // Started from elsewhere with the variables set (by an AppImage that
    // started it): not running from it.
    expect(appImageOf(env, '/home/u/.local/share/arman-vpn/app'), isNull);
    expect(appImageOf(env, '/tmp/.mount_ArmanAb12x/arman-vpn'), isNull);
    expect(appImageOf(const {}, '/tmp/.mount_ArmanAb12/arman-vpn'), isNull);
  });

  test('a copy a .deb or .rpm installed takes the same kind', () {
    const x64 = '3.10.0 (stable) on "linux_x64"';
    const arm = '3.10.0 (stable) on "linux_arm64"';
    expect(linuxName(x64, packaging: 'deb'), 'Linux-amd64.deb');
    expect(linuxName(arm, packaging: 'deb'), 'Linux-arm64.deb');
    expect(linuxName(x64, packaging: 'rpm'), 'Linux-x86_64.rpm');
    expect(linuxName(arm, packaging: 'rpm'), 'Linux-aarch64.rpm');
    expect(archiveKey('linux', x64, packaging: 'rpm'), 'rpm-amd64');
    expect(archiveKey('linux', arm, packaging: 'deb'), 'deb-arm64');

    final dir = Directory.systemTemp.createTempSync('packaging');
    addTearDown(() => dir.deleteSync(recursive: true));
    expect(packagingOf(null, dir.path), isNull);
    File('${dir.path}/package').writeAsStringSync('rpm\n');
    expect(packagingOf(null, dir.path), 'rpm');
    expect(packagingOf('/home/u/a.AppImage', dir.path), 'appimage');
    File('${dir.path}/package').writeAsStringSync('snap\n');
    expect(packagingOf(null, dir.path), isNull);

    // A release without this kind still counts by its tar.gz.
    const downloads = {'amd64': 'tar', 'deb-arm64': 'deb'};
    expect(ownDownload(downloads, 'linux', x64, packaging: 'deb'), 'tar');
    expect(ownDownload(downloads, 'linux', arm, packaging: 'deb'), 'deb');
    expect(ownDownload(downloads, 'linux', arm, packaging: 'rpm'), isNull);

    // The core installs none of them: the package manager does.
    final release = releaseFromJson({
      'version': '1.2.3',
      'release_url': 'https://github.com/o/r/releases/tag/v1.2.3',
      'checksums_url': 'https://github.com/o/r/releases/download/v1.2.3/SHA256SUMS.txt',
      'signature_url':
          'https://github.com/o/r/releases/download/v1.2.3/SHA256SUMS.txt.sig',
      'downloads': {
        'deb-amd64': {
          'file': 'MozillaVPN-Linux-amd64.deb',
          'url':
              'https://github.com/o/r/releases/download/v1.2.3/MozillaVPN-Linux-amd64.deb',
        },
      },
    })!;
    expect(
      () => release.installSource(
        os: 'linux',
        platformVersion: x64,
        packaging: 'deb',
      ),
      throwsFormatException,
    );
  });

  group('the update check', () {
    // 1.0.6 changed nothing for the phone, which stays at 1.0.4.
    const updates =
        '{"android": "1.0.4", "linux": "1.0.6", "windows": "1.0.6"}';
    const latest =
        '{"tag_name": "v1.0.6", "html_url": "https://example.invalid/releases/tag/v1.0.6"}';

    test('offers the version that updates.json names for the system', () async {
      final url = await serve({
        'GET /updates.json': (200, updates),
        // GitHub sends a published release's file on to its storage.
        'HEAD /releases/download/v1.0.6/MozillaVPN-Windows-x64.zip': (
          302,
          '',
        ),
        'HEAD /releases/download/v1.0.4/MozillaVPN-Android-universal.apk':
            (302, ''),
      });
      final release = await checkForUpdate(
        server: url,
        os: 'windows',
        current: '1.0.5',
      );
      expect(release?.version, '1.0.6');
      expect(release?.url, '$url/releases/tag/v1.0.6');
      final phone = await checkForUpdate(
        server: url,
        os: 'android',
        current: '1.0.3',
      );
      expect(phone?.version, '1.0.4');
    });

    test('a valid primary file takes precedence over the mirror', () async {
      final mirrorRequests = <String>[];
      final mirror = await serve({
        'GET /updates.json': (200, '{"android":"9.9.9"}'),
      }, requests: mirrorRequests);
      final primary = await serve({'GET /updates.json': (200, updates)});
      expect(
        await checkForUpdate(
          server: primary,
          updatesMirror: '$mirror/updates.json',
          os: 'android',
          current: '1.0.4',
        ),
        isNull,
      );
      expect(mirrorRequests, isEmpty);
    });

    test('Android without a network says so, not only unavailable', () async {
      // A port nothing listens on: both addresses refuse the connection.
      final socket = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      final closed = 'http://127.0.0.1:${socket.port}';
      await socket.close();
      await expectLater(
        checkForUpdate(
          server: closed,
          updatesMirror: '$closed/updates.json',
          os: 'android',
          current: '1.0.4',
        ),
        throwsA(isA<SocketException>()),
      );
    });

    test('Android with an unusable answer is unavailable', () async {
      final primary = await serve({'GET /updates.json': (503, '')});
      await expectLater(
        checkForUpdate(server: primary, os: 'android', current: '1.0.4'),
        throwsA(isA<HttpException>()),
      );
    });

    test('the mirror supplies metadata when the primary is unusable', () async {
      for (final response in [
        (503, ''),
        (200, 'not JSON'),
        (200, '{"windows":"invalid"}'),
        (200, '{"android":"1.0.4"}'),
      ]) {
        final primaryRequests = <String>[];
        final mirrorRequests = <String>[];
        final primary = await serve({
          'GET /updates.json': response,
          'HEAD /releases/download/v1.0.6/MozillaVPN-Windows-x64.zip': (
            302,
            '',
          ),
        }, requests: primaryRequests);
        final mirror = await serve({
          'GET /updates.json': (200, updates),
        }, requests: mirrorRequests);
        final release = await checkForUpdate(
          server: primary,
          updatesMirror: '$mirror/updates.json',
          os: 'windows',
          current: '1.0.5',
        );
        expect(release?.version, '1.0.6', reason: '$response');
        expect(release?.url, '$primary/releases/tag/v1.0.6');
        expect(primaryRequests, [
          'GET /updates.json',
          'HEAD /releases/download/v1.0.6/MozillaVPN-Windows-x64.zip',
        ]);
        expect(mirrorRequests, ['GET /updates.json']);
      }
    });

    test('an unreachable primary uses the mirror', () async {
      final mirror = await serve({'GET /updates.json': (200, updates)});
      final unavailable = await HttpServer.bind(
        InternetAddress.loopbackIPv4,
        0,
      );
      final primary = 'http://127.0.0.1:${unavailable.port}';
      await unavailable.close(force: true);
      expect(
        await checkForUpdate(
          server: primary,
          updatesMirror: '$mirror/updates.json',
          os: 'android',
          current: '1.0.4',
        ),
        isNull,
      );
    });

    test(
      'an unusable primary and mirror fall back to the release API',
      () async {
        final requests = <String>[];
        final primary = await serve({
          'GET /updates.json': (503, ''),
          'GET /releases/latest': (200, latest),
        }, requests: requests);
        final mirror = await serve({'GET /updates.json': (200, 'not JSON')});
        final release = await checkForUpdate(
          server: primary,
          updatesMirror: '$mirror/updates.json',
          os: 'macos',
          current: '1.0.4',
        );
        expect(release?.version, '1.0.6');
        expect(requests, ['GET /updates.json', 'GET /releases/latest']);
      },
    );

    test(
      'a mirrored version still requires its published release file',
      () async {
        final primary = await serve({'GET /updates.json': (503, '')});
        final mirror = await serve({'GET /updates.json': (200, updates)});
        await expectLater(
          checkForUpdate(
            server: primary,
            updatesMirror: '$mirror/updates.json',
            os: 'windows',
            current: '1.0.5',
          ),
          throwsA(isA<HttpException>()),
        );
      },
    );

    test('a phone is not offered a release made for the computers', () async {
      final url = await serve({
        'GET /updates.json': (200, updates),
        // The latest release, which must not be asked for.
        'GET /releases/latest': (200, latest),
      });
      expect(
        await checkForUpdate(server: url, os: 'android', current: '1.0.4'),
        isNull,
      );
    });

    test('a version not published yet is an error, so the app looks again '
        'soon', () async {
      final url = await serve({'GET /updates.json': (200, updates)});
      await expectLater(
        checkForUpdate(server: url, os: 'linux', current: '1.0.5'),
        throwsA(isA<HttpException>()),
      );
    });

    test('a release without the system\'s file is not offered', () async {
      final url = await serve({
        'GET /updates.json': (200, updates),
        // Published, but built without Windows (PLATFORMS).
        'HEAD /releases/download/v1.0.6/SHA256SUMS.txt': (302, ''),
      });
      await expectLater(
        checkForUpdate(server: url, os: 'windows', current: '1.0.5'),
        throwsA(isA<HttpException>()),
      );
    });

    test('without updates.json, or without the system in it, the latest '
        'release decides', () async {
      for (final file in [
        null,
        'not JSON',
        '{"windows": "1.0.6"}',
        '{"macos": "v1.0.6"}',
      ]) {
        final url = await serve({
          if (file != null) 'GET /updates.json': (200, file),
          'GET /releases/latest': (200, latest),
        });
        final release = await checkForUpdate(
          server: url,
          os: 'macos',
          current: '1.0.4',
        );
        expect(release?.version, '1.0.6', reason: '$file');
        expect(release?.url, 'https://example.invalid/releases/tag/v1.0.6');
      }
    });

    test('updates.json names versions only', () {
      expect(versionFor({'linux': '1.2.3'}, 'linux'), '1.2.3');
      expect(versionFor({'linux': 'v1.2.3'}, 'linux'), isNull);
      expect(versionFor({'linux': 123}, 'linux'), isNull);
      expect(versionFor({'linux': '1.2.3'}, 'android'), isNull);
      expect(versionFor(['1.2.3'], 'linux'), isNull);
    });
  });
}
