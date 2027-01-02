/// Helper scripts that finish a desktop update after NodeQL has quit. The
/// installer lies in the user's temporary folder until it runs with elevated
/// rights, so each platform verifies it again at that point.
library;

import 'dart:convert';

/// Arguments that hand PowerShell the helper and its values directly, so that
/// nothing it acts on can be edited in the user's temporary folder.
List<String> windowsUpdateArguments({
  required int parent,
  required String target,
  required String installer,
  required String digest,
  required String work,
}) {
  // Base64 keeps paths from ever being read as PowerShell code.
  final data = base64.encode(
    utf8.encode(
      jsonEncode({
        'parent': parent,
        'target': target,
        'installer': installer,
        'digest': digest,
        'work': work,
      }),
    ),
  );
  final script =
      """
\$data = [System.Text.Encoding]::UTF8.GetString([System.Convert]::FromBase64String('$data')) | ConvertFrom-Json
$windowsUpdateHelper""";
  return [
    '-NoProfile',
    '-WindowStyle',
    'Hidden',
    '-EncodedCommand',
    // PowerShell expects UTF-16LE.
    base64.encode([
      for (final unit in script.codeUnits) ...[unit & 0xff, unit >> 8],
    ]),
  ];
}

const windowsUpdateHelper = r'''
$ErrorActionPreference = 'Stop'
$parent = $data.parent
$target = $data.target
$installer = $data.installer
$digest = $data.digest
$work = $data.work
try {
  $process = Get-Process -Id ([int]$parent) -ErrorAction SilentlyContinue
  $cancel = Join-Path $work 'cancel'
  [System.IO.File]::WriteAllText((Join-Path $work 'ready'), '')
  if ($process) {
    for ($attempt = 0; !$process.WaitForExit(1000); $attempt++) {
      if ($attempt -ge 59 -or (Test-Path -LiteralPath $cancel)) { return }
    }
  }
  if (Test-Path -LiteralPath $cancel) { return }
  $stream = $null
  try {
    # Deny writing and renaming from the check until the installer has run.
    $stream = [System.IO.File]::Open($installer, [System.IO.FileMode]::Open,
      [System.IO.FileAccess]::Read, [System.IO.FileShare]::Read)
    $hash = [System.Security.Cryptography.SHA256]::Create().ComputeHash($stream)
    if (-join ($hash | ForEach-Object { $_.ToString('x2') }) -ne $digest) {
      throw 'Update checksum mismatch'
    }
    # While the file is open its folder cannot be swapped, but either one could
    # already have been a link that can be pointed elsewhere.
    foreach ($item in (Get-Item -LiteralPath $work), (Get-Item -LiteralPath $installer)) {
      if ($item.Attributes -band [System.IO.FileAttributes]::ReparsePoint) {
        throw 'Update files were redirected'
      }
    }
    $setup = Start-Process -FilePath $installer -Verb RunAs -PassThru -Wait -ArgumentList @(
      '/VERYSILENT', '/SUPPRESSMSGBOXES', '/NORESTART', '/NORESTARTAPPLICATIONS',
      '/RESTARTEXITCODE=3010', ('/DIR="' + $target + '"')
    )
    if ($setup.ExitCode -ne 0) { throw "Installer exit code: $($setup.ExitCode)" }
  } catch {
    Add-Type -AssemblyName System.Windows.Forms
    [void][System.Windows.Forms.MessageBox]::Show($_.Exception.Message, 'NodeQL update')
  } finally {
    if ($stream) { $stream.Close() }
  }
  Start-Process -FilePath (Join-Path $target 'nodeql.exe') -WorkingDirectory $target
} finally {
  Remove-Item -LiteralPath $work -Recurse -Force -ErrorAction SilentlyContinue
}
''';

const unixUpdateHelper = r'''
parent=$1
target=$2
installer=$3
digest=$4
root_install=$5
work=${installer%/*}
trap '/bin/rm -rf "$work"' EXIT

attempt=0
while kill -0 "$parent" 2>/dev/null; do
  [ "$attempt" -lt 60 ] && [ ! -e "$work/cancel" ] || exit 0
  attempt=$((attempt + 1))
  sleep 1
done
[ ! -e "$work/cancel" ] || exit 0

if ! /usr/bin/pkexec /bin/sh -c "$root_install" sh "$installer" "$digest"; then
  if command -v zenity >/dev/null; then
    zenity --error --title=NodeQL --text='The update could not be installed.'
  elif command -v kdialog >/dev/null; then
    kdialog --title NodeQL --error 'The update could not be installed.'
  fi
fi
"$target" </dev/null >/dev/null 2>&1 &
''';

/// Runs as root: copies the package out of reach of other user processes, and
/// only then verifies and installs it.
String linuxRootInstallScript([String dpkg = '/usr/bin/dpkg']) =>
    '''
set -eu
directory=\$(mktemp -d)
trap 'rm -rf "\$directory"' EXIT
cp "\$1" "\$directory/update.deb"
echo "\$2  \$directory/update.deb" | sha256sum -c - >/dev/null
"$dpkg" --install "\$directory/update.deb"
''';
