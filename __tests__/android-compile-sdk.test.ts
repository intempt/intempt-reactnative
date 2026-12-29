import { readFileSync } from 'node:fs';
import { join } from 'node:path';

// A fixed level breaks every new app whose React Native needs a higher one (checkReleaseAarMetadata).
// The Gradle build itself runs in CI's `android-build`; this only keeps the level from being pinned again.
it('compiles Android against the level of the consuming app', () => {
  const gradle = readFileSync(join(__dirname, '../android/build.gradle'), 'utf8');
  const level = /^ *compileSdk .*$/m.exec(gradle)?.[0];

  expect(level).toContain("rootProject.ext.get('compileSdkVersion')");
});
