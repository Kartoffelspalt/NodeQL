@TestOn('mac-os || linux')
library;

import 'dart:convert';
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

  test('the Windows helper takes nothing from the writable folder', () {
    const values = [r"C:\Temp\it's", '‘quoted’', 'digest'];
    final arguments = windowsUpdateArguments(
      parent: 42,
      target: values[0],
      installer: values[1],
      digest: values[2],
      work: r'C:\Temp\work',
    );
    expect(arguments, contains('-EncodedCommand'));
    expect(arguments, isNot(contains('-File')));

    final bytes = base64.decode(arguments.last);
    final script = String.fromCharCodes([
      for (var i = 0; i < bytes.length; i += 2) bytes[i] | bytes[i + 1] << 8,
    ]);
    final data = RegExp("FromBase64String\\('([^']*)'\\)").firstMatch(script)!;
    final decoded = jsonDecode(utf8.decode(base64.decode(data[1]!))) as Map;
    expect(decoded['target'], values[0]);
    expect(decoded['installer'], values[1]);
    expect(decoded['digest'], values[2]);
    expect(script, isNot(contains('update.json')));
    expect(script, contains('ReparsePoint'));
  });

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
