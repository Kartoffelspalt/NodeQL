@TestOn('mac-os || linux')
library;

import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nodeql/core/update/desktop_update_scripts.dart';

void main() {
  late Directory directory;

  setUp(() {
    directory = Directory.systemTemp.createTempSync('nodeql-update-script-');
  });
  tearDown(() => directory.deleteSync(recursive: true));

  for (final tampered in [false, true]) {
    test('root installs only the verified package (tampered: $tampered)', () {
      final package = File('${directory.path}/update.deb')
        ..writeAsStringSync('verified package');
      final digest = '${sha256.convert(package.readAsBytesSync())}';
      if (tampered) package.writeAsStringSync('swapped package');
      final installed = File('${directory.path}/installed');
      final dpkg = File('${directory.path}/dpkg')
        ..writeAsStringSync('#!/bin/sh\ncat "\$2" > "${installed.path}"\n');
      Process.runSync('chmod', ['+x', dpkg.path]);

      final result = Process.runSync('/bin/sh', [
        '-c',
        linuxRootInstallScript(dpkg.path),
        'sh',
        package.path,
        digest,
      ]);

      expect(result.exitCode == 0, !tampered, reason: '${result.stderr}');
      expect(installed.existsSync(), !tampered);
      if (!tampered) {
        expect(installed.readAsStringSync(), 'verified package');
      }
    });
  }

  test('the Windows helper locks and re-checks the installer', () {
    final script = windowsUpdateHelper;
    final lock = script.indexOf('[System.IO.FileShare]::Read)');
    final check = script.indexOf('Update checksum mismatch');
    final run = script.indexOf('-Verb RunAs');
    expect(lock, greaterThan(0));
    expect(check, greaterThan(lock));
    expect(run, greaterThan(check));
    expect(script.indexOf(r'$stream.Close()'), greaterThan(run));
  });
}
