#!/usr/bin/env bash
# Runs ios/Tests through the podspec's Tests test_spec, from the prebuilt example app.
# Usage: scripts/c113-ios-unit.sh <workdir>
set -euo pipefail

PKG="$(cd "$(dirname "$0")/.." && pwd)"
WORK="$1"
mkdir -p "$WORK"
cp -R "$PKG/example/." "$WORK/"
cd "$WORK"

TARBALL="$(cd "$PKG" && npm pack --silent --pack-destination "$WORK")"
node -e "
  const fs = require('fs');
  const p = JSON.parse(fs.readFileSync('package.json', 'utf8'));
  p.dependencies['intempt-react-native'] = 'file:./$TARBALL';
  fs.writeFileSync('package.json', JSON.stringify(p, null, 2));
"
npm install --no-audit --no-fund
npx expo prebuild --platform ios --clean --no-install
python3 "$PKG/scripts/add-intempt-pod.py" ios/Podfile

# The npm package leaves ios/Tests out.
cp -R "$PKG/ios/Tests" node_modules/intempt-react-native/ios/
python3 - ios/Podfile <<'PY'
import re, sys
from pathlib import Path

path = Path(sys.argv[1])
line = "  pod 'IntemptReactNative', :path => '../node_modules/intempt-react-native', :testspecs => ['Tests']"
podfile, count = re.subn(r"^(\s*target\s+['\"].*['\"]\s+do\s*)$", lambda m: m.group(1) + "\n" + line,
                         path.read_text(), count=1, flags=re.M)
if count != 1:
    sys.exit("no app target block in the Podfile")
path.write_text(podfile)
PY
( cd ios && pod install )

udid=$(xcrun simctl list devices available -j \
  | python3 -c "import json,sys;d=json.load(sys.stdin)['devices'];print(next((x['udid'] for k,v in d.items() if 'iOS' in k for x in v if x.get('isAvailable')),''))")
[ -n "$udid" ] || { echo "no iOS simulator available" >&2; exit 2; }

SCHEME="$(basename "$(ls -d ios/*.xcworkspace | head -1)" .xcworkspace)"
cd ios
xcodebuild test -workspace "$SCHEME.xcworkspace" -scheme IntemptReactNative-Unit-Tests \
  -destination "id=$udid" CODE_SIGNING_ALLOWED=NO 2>&1 | tee "$WORK/unit.log" | tail -200
grep -E "Test Case .*(passed|failed|skipped)|Executed [0-9]+ tests" "$WORK/unit.log" || true
grep -qE "Executed [1-9][0-9]* tests" "$WORK/unit.log"
