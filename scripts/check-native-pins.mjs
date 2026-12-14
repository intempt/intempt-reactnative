#!/usr/bin/env node
/**
 * Native pin gate — does the SHIPPED pin resolve to an artifact that can compile this bridge?
 *
 * A red check here means DO NOT SHIP, and it stays a standing gate after it first goes green:
 * every future pin move, and every SDK release that changes what a coordinate contains, is
 * measured by it.
 *
 * The failure it exists to prevent already happened, silently, across twelve green checks. Every
 * native CI job built this bridge against `feature/experiences-flags` of both SDKs — a pod from
 * a git branch, and an Android artifact republished into mavenLocal under the SAME coordinate
 * Maven Central serves, so `3.0.4` stopped denoting fixed bytes on any machine that had run that
 * job. `Android build`, `iOS build`, `iOS typecheck` and `E2E` were all green while the two
 * versions THIS PACKAGE SHIPPED could not compile a line of it. A consumer's first build was
 * `cannot find 'FlagContext' in scope`, and nothing in CI said so. Those overrides are gone;
 * this gate is what keeps them gone.
 *
 * So this gate ignores every override CI applies and asks only what a consumer's build asks:
 *
 *   1. Which version does the requirement in the shipped podspec / build.gradle actually select
 *      from the source a consumer resolves from? (The intempt-swift git tag via Swift Package
 *      Manager, and Maven Central. Not a branch, not mavenLocal.)
 *   2. Does THAT artifact contain the symbol this bridge calls?
 *
 * Step 2 is why this is a content check and not a version check. A version check needs someone to
 * guess the number each SDK will publish next and to keep a floor file in sync; this one needs
 * nothing kept in sync, cannot be satisfied by republishing different bytes under an old
 * coordinate, and turns green on the same day a consumer's build starts working.
 *
 * Zero dependencies, two small downloads (~310KB total). Runs before `npm install`, so a broken
 * dev tree cannot skip it.
 */

import { readFileSync } from 'node:fs';
import { fileURLToPath } from 'node:url';
import { dirname, join } from 'node:path';
import { execFileSync } from 'node:child_process';
import { mkdtempSync, writeFileSync, rmSync } from 'node:fs';
import { tmpdir } from 'node:os';

const root = join(dirname(fileURLToPath(import.meta.url)), '..');

// The symbol every flag call on both bridges goes through. Chosen because it is a TYPE: a
// release can rename a method and still compile the bridge, but it cannot lack this type and
// compile `FlagContext(userId:profileId:)` on either side.
const REQUIRED_SYMBOL = 'FlagContext';

const podspec = readFileSync(join(root, 'IntemptReactNative.podspec'), 'utf8');
const gradle = readFileSync(join(root, 'android/build.gradle'), 'utf8');

const spmMatch = podspec.match(
  /spm_dependency\([\s\S]*?kind:\s*'exactVersion',\s*version:\s*'([^']+)'[\s\S]*?products:\s*\[\s*'Intempt'\s*\]/
);
const gradleMatch = gradle.match(
  /com\.intempt\.sdk:intempt-android:\$\{project\.findProperty\('intemptAndroidVersion'\)\s*\?:\s*'([^']+)'\}/
);
if (!spmMatch) die('could not read the intempt-swift SPM version out of IntemptReactNative.podspec');
if (!gradleMatch) die('could not read the intempt-android version out of android/build.gradle');

const swiftVersion = spmMatch[1];
const androidVersion = gradleMatch[1];

async function bytes(url) {
  const res = await fetch(url, { redirect: 'follow' });
  if (!res.ok) return null;
  return Buffer.from(await res.arrayBuffer());
}

/** Whether `symbol` appears anywhere in a gzipped tar or a zip, without unpacking to disk twice. */
function archiveContains(buffer, kind, symbol) {
  const dir = mkdtempSync(join(tmpdir(), 'intempt-pins-'));
  try {
    const file = join(dir, kind === 'tgz' ? 'a.tgz' : 'a.zip');
    writeFileSync(file, buffer);
    const out =
      kind === 'tgz'
        ? execFileSync('tar', ['xzOf', file], { maxBuffer: 1 << 28 })
        : execFileSync('unzip', ['-p', file], { maxBuffer: 1 << 28 });
    return out.includes(symbol);
  } finally {
    rmSync(dir, { recursive: true, force: true });
  }
}

function die(...lines) {
  console.error('native pin check FAILED');
  for (const line of lines.flat()) console.error(`  - ${line}`);
  console.error(
    '\n  This gate measures the artifacts a CONSUMER resolves — the intempt-swift SPM tag and\n' +
      '  Maven Central — and never a branch or a mavenLocal publish. A version number is not\n' +
      '  evidence: it downloads what the pin selects and looks for the symbol.\n' +
      '\n' +
      '  DO NOT TAG A RELEASE WHILE THIS IS RED. The pins that ship cannot compile this bridge,\n' +
      '  and a consumer\'s first build fails with "cannot find \'FlagContext\' in scope".\n' +
      '\n' +
      '  To clear it: point the spm_dependency version in IntemptReactNative.podspec and the\n' +
      '  intempt-android version in android/build.gradle at a PUBLISHED release that contains\n' +
      '  the surface, and make sure no CI override is standing in for one\n' +
      '  (.github/workflows/ci.yml, scripts/run-e2e-ios.sh).'
  );
  process.exit(1);
}

const metadata = await (
  await fetch('https://repo1.maven.org/maven2/com/intempt/sdk/intempt-android/maven-metadata.xml')
).text();
const mavenVersions = [...metadata.matchAll(/<version>([^<]+)<\/version>/g)].map((m) => m[1]);

const problems = [];

// ---- iOS ----------------------------------------------------------------------------------
// The podspec takes intempt-swift from SPM, so the release a consumer resolves is the git tag,
// not a CocoaPods trunk pod. A missing tag fails `pod install`; a present tag without the
// symbol fails the build.
const swiftTarball = await bytes(
  `https://codeload.github.com/intempt/intempt-swift/tar.gz/refs/tags/v${swiftVersion}`
);
if (!swiftTarball) {
  problems.push(
    `IntemptReactNative.podspec takes intempt-swift from SPM at exactVersion ${swiftVersion}, ` +
      `but github.com/intempt/intempt-swift has no tag v${swiftVersion}. A consumer's ` +
      `\`pod install\` cannot resolve it.`
  );
} else if (!archiveContains(swiftTarball, 'tgz', REQUIRED_SYMBOL)) {
  problems.push(
    `intempt-swift v${swiftVersion} (the SPM tag a consumer resolves) contains no ` +
      `\`${REQUIRED_SYMBOL}\`. That release cannot compile ios/IntemptReactNative.swift.`
  );
}

// ---- Android ------------------------------------------------------------------------------
if (!mavenVersions.includes(androidVersion)) {
  problems.push(
    `android/build.gradle pins com.intempt.sdk:intempt-android:${androidVersion}, which is NOT ` +
      `on Maven Central. Central serves: ${mavenVersions.join(', ')}`
  );
} else {
  const jar = await bytes(
    `https://repo1.maven.org/maven2/com/intempt/sdk/intempt-android/${androidVersion}/` +
      `intempt-android-${androidVersion}-sources.jar`
  );
  if (!jar) {
    problems.push(`could not download intempt-android ${androidVersion} sources jar`);
  } else if (!archiveContains(jar, 'zip', REQUIRED_SYMBOL)) {
    problems.push(
      `com.intempt.sdk:intempt-android:${androidVersion} is published, and its sources jar ` +
        `contains no \`${REQUIRED_SYMBOL}\`. That is the artifact a consumer resolves. Do not ` +
        `answer this by republishing different bytes under the same coordinate, or by shadowing ` +
        `it from mavenLocal in CI — both were tried, and this gate exists because they passed.`
    );
  }
}

if (problems.length) die(problems);

console.log(
  `native pins OK — intempt-swift v${swiftVersion} is a published SPM tag whose source carries ` +
    `${REQUIRED_SYMBOL}; intempt-android ${androidVersion} is published and its sources carry ` +
    `${REQUIRED_SYMBOL}.`
);
