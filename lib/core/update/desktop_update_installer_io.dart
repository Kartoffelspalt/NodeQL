import 'dart:convert';
import 'dart:ffi';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as path;

import 'desktop_update_handoff.dart';
import 'desktop_update_scripts.dart';
import 'github_release_update_service.dart';

class DesktopUpdateInstaller {
  String? get _target {
    final executable = Platform.resolvedExecutable;
    final directory = path.dirname(executable);
    if (Platform.isWindows &&
        Abi.current() == Abi.windowsX64 &&
        File(path.join(directory, 'unins000.exe')).existsSync()) {
      return directory;
    }
    if (Platform.isLinux &&
        Abi.current() == Abi.linuxX64 &&
        executable == '/usr/lib/nodeql/nodeql' &&
        File('/usr/bin/pkexec').existsSync() &&
        File('/usr/bin/dpkg').existsSync()) {
      return executable;
    }
    return null;
  }

  bool canInstall(AppUpdate update) {
    final suffix = switch (Abi.current()) {
      Abi.windowsX64 => '-setup.exe',
      Abi.linuxX64 => '_amd64.deb',
      _ => null,
    };
    return suffix != null &&
        update.assetName.endsWith(suffix) &&
        update.installDigest != null &&
        _target != null;
  }

  Future<void> install(AppUpdate update) async {
    final target = _target;
    if (target == null || !canInstall(update)) {
      throw StateError('This installation cannot be updated automatically');
    }
    final directory = await Directory.systemTemp.createTemp('nodeql-update-');
    final client = http.Client();
    var handedOff = false;
    try {
      final extension = path.extension(update.assetName);
      final installer = File(path.join(directory.path, 'update$extension'));
      final request = http.Request('GET', update.downloadUrl);
      final response = await client
          .send(request)
          .timeout(const Duration(seconds: 30));
      if (response.statusCode != 200) {
        throw HttpException('Update download failed: ${response.statusCode}');
      }
      await response.stream
          .timeout(const Duration(seconds: 30))
          .pipe(installer.openWrite());
      final digest = await sha256.bind(installer.openRead()).single;
      if ('sha256:$digest' != update.installDigest) {
        throw const FormatException('Update checksum mismatch');
      }

      final windows = Platform.isWindows;
      final hex = '$digest';
      final arguments = [pid.toString(), target, installer.path];
      if (windows) {
        final helper = File(path.join(directory.path, 'install.ps1'));
        await helper.writeAsString(windowsUpdateHelper);
        await File(
          path.join(directory.path, 'update.json'),
        ).writeAsString(jsonEncode(arguments));
        await Process.start(
          path.join(
            Platform.environment['SystemRoot'] ?? r'C:\Windows',
            r'System32\WindowsPowerShell\v1.0\powershell.exe',
          ),
          [
            '-NoProfile',
            '-ExecutionPolicy',
            'Bypass',
            '-WindowStyle',
            'Hidden',
            '-File',
            helper.path,
            hex,
          ],
          mode: ProcessStartMode.detached,
        );
      } else {
        // Passed as a string: a script file could be edited while it waits.
        await Process.start('/bin/sh', [
          '-c',
          unixUpdateHelper,
          'nodeql-update',
          ...arguments,
          hex,
          linuxRootInstallScript(),
        ], mode: ProcessStartMode.detached);
      }
      handedOff = true;
      await finishDesktopUpdateHandoff(
        directory,
        waitForWindowsHelper: windows,
      );
    } finally {
      client.close();
      if (!handedOff) {
        await directory.delete(recursive: true);
      }
    }
  }
}
