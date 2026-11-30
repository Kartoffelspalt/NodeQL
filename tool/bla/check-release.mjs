import { existsSync, lstatSync, mkdirSync, readdirSync, realpathSync, renameSync, statSync, unlinkSync, writeFileSync } from 'node:fs';
import { basename, dirname, isAbsolute, join, relative, resolve, sep } from 'node:path';
import { pathToFileURL } from 'node:url';
import { auditTarget, inspectReleaseExposure, lintReleaseHygieneFile } from 'bla-agents';

function isInside(root, path) {
  const rel = relative(root, path);
  return rel === '' || (!isAbsolute(rel) && rel !== '..' && !rel.startsWith(`..${sep}`));
}

// Inspect the shipping tree, never the source checkout or the parent build tree.
// BLA's native defense score is informational: it does not prove runtime safety.
export function checkRelease(bundle, { nativePaths = [] } = {}) {
  const root = realpathSync(bundle);
  if (!statSync(root).isDirectory()) throw new Error('Expected a release bundle directory.');
  const findings = [];
  const limitations = [];
  let filesInspected = 0;
  let entries = 0;
  const label = (path) => relative(root, path).split(sep).join('/');
  const finding = (path, kind) => findings.push({ file: label(path), kind });

  function visit(path, depth = 0) {
    if (++entries > 20000 || depth > 32) throw new Error('Release tree exceeds inspection limits.');
    const stat = lstatSync(path);
    if (stat.isSymbolicLink()) {
      // macOS frameworks contain aliases to files also visited through Versions/.
      // Reject dangling links and links that would ship references outside the app.
      if (!isInside(root, realpathSync(path))) finding(path, 'external-symlink');
      return;
    }
    const name = path.split(sep).at(-1).toLowerCase();
    if (/\.(?:dsym|pdb|dwp|symbols)$/.test(name) || /(?:obfuscation.*\.json|\.map\.json)$/.test(name)) {
      finding(path, 'debug-or-obfuscation-symbols');
    }
    if (/^(?:\.git|\.blarc|\.bla-hardened|\.bla-protected|node_modules|key\.properties)$/.test(name)
      || /^\.env(?:\.|$)/.test(name) || /\.(?:p12|pfx|jks|keystore)$/.test(name)) {
      finding(path, 'private-build-material');
    }
    if (stat.isDirectory()) {
      for (const name of readdirSync(path).sort()) visit(join(path, name), depth + 1);
      return;
    }
    if (!stat.isFile()) throw new Error(`Unsupported release entry: ${label(path)}`);
    filesInspected++;
    for (const leak of lintReleaseHygieneFile(path).findings) {
      // NodeQL intentionally ships workshop exercises and their solutions.
      if (leak.kind !== 'leaked-solution-or-writeup') finding(path, leak.kind);
    }
    if (/\.(?:map|[cm]?js|jsx|[cm]?ts|tsx|css)$/i.test(name)) {
      const exposure = inspectReleaseExposure(path);
      findings.push(...exposure.findings.map((item) => ({ file: label(path), kind: item.kind })));
      limitations.push(...exposure.limitations.map((item) => ({ file: label(path), reason: item.reason })));
      if (exposure.status !== 'complete' && exposure.limitations.length === 0) {
        limitations.push({ file: label(path), reason: 'incomplete-bla-inspection' });
      }
    }
  }
  visit(root);
  if (filesInspected === 0) throw new Error('Release bundle is empty.');

  const nativeAudits = nativePaths.map((path) => {
    if (isAbsolute(path)) throw new Error('Native paths must be relative to the bundle.');
    const target = realpathSync(resolve(root, path));
    if (!isInside(root, target) || !statSync(target).isFile() || statSync(target).size === 0) {
      throw new Error(`Invalid native release artifact: ${path}`);
    }
    const audit = auditTarget(target);
    if (!['native-macho', 'native-elf', 'native-pe'].includes(audit.detectedFormat)) {
      throw new Error(`Expected a native release artifact: ${path}`);
    }
    return {
      file: label(target),
      sha256: audit.sha256,
      format: audit.detectedFormat,
      exposureScore: audit.exposureScore,
      protectionStatus: audit.protectionStatus,
    };
  });
  return {
    passed: findings.length === 0 && limitations.length === 0,
    blaVersion: '3.7.0',
    scope: 'release-hygiene-and-native-exposure-only',
    targetModified: false,
    filesInspected,
    findings,
    limitations,
    nativeAudits,
  };
}

function main(args) {
  const bundle = args.shift();
  if (!bundle) throw new Error('Usage: node tool/bla/check-release.mjs BUNDLE [--native RELATIVE_PATH] [--report FILE]');
  const nativePaths = [];
  let reportPath;
  while (args.length) {
    const flag = args.shift();
    const value = args.shift();
    if (!value) throw new Error(`Missing value for ${flag}`);
    if (flag === '--native') nativePaths.push(value);
    else if (flag === '--report') reportPath = resolve(value);
    else throw new Error(`Unknown option: ${flag}`);
  }
  if (reportPath) {
    let parent = dirname(reportPath);
    const parts = [basename(reportPath)];
    while (!existsSync(parent)) {
      parts.unshift(basename(parent));
      parent = dirname(parent);
    }
    reportPath = resolve(realpathSync(parent), ...parts);
    if (isInside(realpathSync(bundle), reportPath)) {
      throw new Error('Save the report outside the shipping bundle.');
    }
  }
  const report = checkRelease(bundle, { nativePaths });
  const json = `${JSON.stringify(report, null, 2)}\n`;
  if (reportPath) {
    mkdirSync(dirname(reportPath), { recursive: true });
    const temporary = `${reportPath}.${process.pid}.tmp`;
    writeFileSync(temporary, json, { flag: 'wx', mode: 0o600 });
    try {
      // Replace the directory entry, never follow a report symlink/hard link.
      renameSync(temporary, reportPath);
    } finally {
      if (existsSync(temporary)) unlinkSync(temporary);
    }
  }
  process.stdout.write(json);
  process.exitCode = report.passed ? 0 : 1;
}

if (process.argv[1] && import.meta.url === pathToFileURL(resolve(process.argv[1])).href) {
  try {
    main(process.argv.slice(2));
  } catch (error) {
    console.error(`Release inspection failed: ${error.message}`);
    process.exitCode = 1;
  }
}
