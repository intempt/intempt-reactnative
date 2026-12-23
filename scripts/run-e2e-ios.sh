#!/usr/bin/env bash
#
# End-to-end: run the committed Expo example app on a simulator, against the
# live API, and read its results from a file.
#
# Everything else in this repo stops at a boundary. Unit tests stop at the
# bridge, the corpus stops at the arguments handed to native, the compile jobs
# stop at "it links". This runs JavaScript -> TurboModule -> native SDK -> HTTP
# -> api.intempt.com and asserts the server accepted the events.
#
# WHY THE APP IS COMMITTED RATHER THAN SCAFFOLDED PER RUN
#
# The previous harness scaffolded a bare React Native app at CI time and copied
# a probe into it. That app could not depend on a filesystem module, so the
# probe's only reporting channel was console.log — and console.log does not
# reach os_log in a `--dev false` bundle. CI captured nothing while the app ran
# perfectly. Two strategies were tried, `log stream` and `log show`; both came
# back empty, and the second ruled out timing and identified the channel.
#
# example/ can depend on expo-file-system, so the probe writes a file and this
# script reads it with `simctl get_app_container` afterwards. No streaming, no
# race — and the same app is something a developer can open and run by hand,
# which is what Android's :sample and intempt-swift's IntemptDemo already are.
#
# Credentials come from EXPO_PUBLIC_INTEMPT_* in the environment. Absent, the
# app writes a SKIP result and this fails: a skipped run would read as a pass.
#
# Usage: scripts/run-e2e-ios.sh [workdir]

set -euo pipefail

PKG="$(cd "$(dirname "$0")/.." && pwd)"
WORK="${1:-$(mktemp -d)}"
DEVICE_NAME="intempt-e2e"
BUNDLE_ID="com.intempt.example"
RESULTS_FILE="intempt-e2e-results.txt"

if [ -d /Applications/Xcode.app ]; then
  export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
fi

echo "==> preparing the example app in $WORK"
mkdir -p "$WORK"
cp -R "$PKG/example/." "$WORK/"
cd "$WORK"

# The example depends on the package as `file:..`, which points outside this
# copy. Repoint it at a packed tarball so the app consumes exactly what a
# consumer downloads from npm — a `main` that pointed at a non-existent file was
# caught this way once already.
echo "==> packing the SDK and pointing the example at it"
TARBALL="$(cd "$PKG" && npm pack --silent --pack-destination "$WORK")"
node -e "
  const fs = require('fs');
  const p = JSON.parse(fs.readFileSync('package.json', 'utf8'));
  p.dependencies['intempt-react-native'] = 'file:./$TARBALL';
  fs.writeFileSync('package.json', JSON.stringify(p, null, 2));
"

echo "==> installing dependencies"
npm install --no-audit --no-fund

echo "==> expo prebuild (generates the native iOS project)"
npx expo prebuild --platform ios --clean --no-install

python3 "$PKG/scripts/c113-request-log.py" ios

# CocoaPods trunk is read-only, so the app's Podfile names the intempt-swift git tag (derived
# from the podspec pin by the shared helper). This resolves the same release a consumer resolves.
python3 "$PKG/scripts/add-intempt-pod.py" ios/Podfile
( cd ios && pod install )

echo "==> preparing a simulator"
RUNTIME="$(xcrun simctl list runtimes --json | python3 -c "
import json,sys
rs=[r for r in json.load(sys.stdin)['runtimes'] if r['isAvailable'] and 'iOS' in r['name']]
print(sorted(rs, key=lambda r: r['version'])[-1]['identifier'] if rs else '')
")"
[ -n "$RUNTIME" ] || { echo "no iOS simulator runtime available" >&2; exit 2; }

xcrun simctl delete "$DEVICE_NAME" >/dev/null 2>&1 || true
DEVICE_ID="$(xcrun simctl create "$DEVICE_NAME" 'iPhone 16' "$RUNTIME")"
xcrun simctl boot "$DEVICE_ID"
xcrun simctl bootstatus "$DEVICE_ID" -b
trap 'xcrun simctl shutdown "$DEVICE_ID" >/dev/null 2>&1 || true' EXIT

SCHEME="$(basename "$(ls -d ios/*.xcworkspace | head -1)" .xcworkspace)"
echo "==> building $SCHEME"
(
  cd ios
  xcodebuild -workspace "$SCHEME.xcworkspace" -scheme "$SCHEME" \
    -configuration Debug -destination "id=$DEVICE_ID" \
    -derivedDataPath build -quiet build
)

APP_PATH="$(find ios/build/Build/Products -maxdepth 3 -name '*.app' | head -1)"
[ -d "$APP_PATH" ] || { echo "build produced no .app" >&2; exit 1; }

echo "==> bundling JavaScript into the app"
# Without this the app expects a Metro server on launch and the probe never runs.
npx expo export:embed --platform ios --dev false \
  --entry-file index.js --bundle-output "$APP_PATH/main.jsbundle" \
  --assets-dest "$APP_PATH" >/dev/null

echo "==> installing and launching"
xcrun simctl install "$DEVICE_ID" "$APP_PATH"
xcrun simctl launch "$DEVICE_ID" "$BUNDLE_ID" >/dev/null

echo "==> waiting for the results file"
RESULTS=""
for _ in $(seq 1 60); do
  CONTAINER="$(xcrun simctl get_app_container "$DEVICE_ID" "$BUNDLE_ID" data 2>/dev/null || true)"
  if [ -n "$CONTAINER" ] && [ -f "$CONTAINER/Documents/$RESULTS_FILE" ]; then
    RESULTS="$(cat "$CONTAINER/Documents/$RESULTS_FILE")"
    break
  fi
  sleep 3
done

echo
echo "==================== E2E RESULTS ===================="
if [ -n "$RESULTS" ]; then echo "$RESULTS" | sed 's/^/  /'; else echo "  (none)"; fi
echo "====================================================="

[ -n "$RESULTS" ] || { echo "the app never wrote $RESULTS_FILE" >&2; exit 1; }

if echo "$RESULTS" | grep -q 'E2E|SKIP|credentials'; then
  echo "no credentials in the environment: a skipped run proves nothing" >&2
  exit 1
fi

echo "==> requests the app sent"
HTTP_LOG="$CONTAINER/Documents/c113-http.txt"
[ -f "$HTTP_LOG" ] || { echo "no request was recorded" >&2; exit 1; }
sed 's/^/  /' "$HTTP_LOG"
if grep -vq "|appId=$BUNDLE_ID|auth=Source:24\$" "$HTTP_LOG"; then
  echo "a request lacks the app id header or the short source token" >&2
  exit 1
fi
for path in /v1/track /v1/consents/data /v1/choose /v1/expose; do
  grep -q "^C113|HTTP|$path|status=2" "$HTTP_LOG" || { echo "no accepted request to $path" >&2; exit 1; }
done

DONE_LINE="$(echo "$RESULTS" | grep -oE 'E2E\|DONE\|[0-9]+\|[0-9]+' | tail -1 || true)"
[ -n "$DONE_LINE" ] || { echo "no DONE marker in the results" >&2; exit 1; }

PASSED="$(echo "$DONE_LINE" | cut -d'|' -f3)"
TOTAL="$(echo "$DONE_LINE" | cut -d'|' -f4)"
echo "e2e: $PASSED/$TOTAL passed"
[ "$PASSED" = "$TOTAL" ] && [ "$TOTAL" != "0" ]
