# Changelog

## 1.0.0 — unreleased

**BREAKING.** Pins intempt-android 9.0.1 and intempt-swift 1.0.1 (git-sourced CocoaPods pod, tag
`v1.0.1`), which accept the short source token only. intempt-swift 1.0.1 is tagged on GitHub;
intempt-android 9.0.1 must be on Maven Central. `npm run check:native-pins` must be green before a
release is tagged.

### Changed

- **iOS takes intempt-swift from its git tag as a CocoaPods pod.** CocoaPods trunk stopped accepting
  new podspecs on 2026-12-02, so add `pod 'Intempt', :git => 'https://github.com/intempt/intempt-swift.git',
  :tag => 'v1.0.1'` to your app's Podfile (see README). `import Intempt` and the module name are
  unchanged.
- **`init({ token })` replaces `init({ apiKey, orgId, projectId, sourceId })`.** `token` is the
  24-character source token created with the source. The apiKey path is removed, as in the native
  SDKs. Requests carry `Authorization: Source <token>` and the app's package name / bundle id as
  `X-Intempt-App-Id`; add that identifier to the source's allowed apps.
- `IntemptErrorCode.MalformedApiKey` is now `MalformedSourceToken` (`malformed_source_token`).
- **Android compiles against your app's `compileSdkVersion`** when it is higher than 35. A new app on a
  React Native that needs Android 36 or higher failed to build at `checkReleaseAarMetadata`.
- The native bridge `initialize` now takes `(instanceName, token, useIpAddressForGeolocation)`
  instead of the apiKey/orgId/projectId/sourceId arguments.

## 0.6.0 — 2026-11-30

**BREAKING.** Pins intempt-swift (CocoaPods `Intempt`) 0.7.0 and intempt-android 8.0.0, both
semver-major. Both are published (intempt-android 8.0.0 on Maven Central, `Intempt` 0.7.0 on
CocoaPods trunk, 2026-11-30). `npm run check:native-pins` must be green before a release is tagged.

### Changed

- **`variation` and the typed variations read feature flags only.** Both native SDKs now read
  `/flags/evaluate` instead of `/optimization/choose-api`. A key that names an experiment or a
  personalization returns your default; read those with `choose()` (below).
- **`allFlags` records an exposure only for the keys you read.** The native SDKs record a flag's
  exposure when its value is read from the allFlags map, so copying the map into JavaScript would
  expose every served flag on every call. The bridge copies the native `snapshot()`, which records
  nothing, and the first read of a key in the returned object asks that map to `expose` it (once
  per object). `Object.keys` and `in` record nothing; a spread, `Object.entries` or `JSON.stringify`
  reads, and exposes, every key. Off flags are not in the object on either platform. The native map
  is kept until every key in the object has been read, or its instance resets or logs out; at most
  64 are kept per platform module, the oldest evicted first (its unread keys then record no exposure).
  A flag named `then` is never exposed by a read, since awaiting the result reads it.
- **A flag read never throws (S11).** A blank or malformed key, a missing or non-object context,
  or an `undefined` default no longer throws `MissingConfiguration`: the read returns the default,
  and `variationDetail` says why (`reason: 'error'`, `errorCode: 'FLAG_NOT_FOUND'` for a bad key,
  as the native SDKs answer). An `undefined` default is sent as `null`, which accepts any type.
  Calling before `init()` still rejects with `not_initialized`.
- Every flag read now crosses the bridge as the native `variationDetail`, so the native SDK owns
  the reason, the type check against your default (`TYPE_MISMATCH`) and the exposure. Native reads
  keep a 60 s cache while their flag stream is connected. When the answer is your default with no
  error code (an `off` or `killed` flag), an object default comes back as an equal copy, not the
  same reference.

### Added

- **`choose(context?, {names?, groups?, disableExposure?})`** resolves the served experiences and
  personalizations as `Choice` objects (`name`, `group`, `body`, `experienceId`, `variantId`,
  `reason`), the native SDKs' `choose()`. An empty list when the service does not answer.
- **`variationDetail(key, context, defaultValue, {disableExposure}?)`** resolves `FlagDetail`:
  `value`, `reason` (wire spelling: `targeted`, `not_in_rollout`, `off`, `killed`, `cached`,
  `error`, ...), `errorCode`, `error` (`kind`, `status`), `variationId`, `valueType`, `rule`,
  `variant`. iOS can answer `unanswered` (no reason on the wire); Android reads that case as `off`.
- **`onFlagError`**, the native SDKs' property: set a function to receive every failed flag
  request as `{key, kind, status?}` (`key` null for `allFlags`); `null` clears it. A hook that
  throws is caught.
- **`jsonVariation`**, and **`{disableExposure: true}`** on every flag read, to evaluate without
  recording an exposure (a pre-render or prefetch read the person may never see).
- `context` is optional on every flag read, `allFlags` and `choose`; omitted, the native SDK uses
  the device's profileId.

## 0.5.1 — unreleased

Bumps the pinned intempt-swift (CocoaPods `Intempt`) from 0.6.0 to 0.6.2. iOS only; the JS API
and the Android pin (intempt-android 7.0.0) are unchanged. Re-run `npm run check:native-pins`
before releasing.

### Fixed

- **iOS: the SDK no longer sends "Session end" (INT-5603).** The server writes session_end itself
  with the source stamped; the SDK's copy arrived without a sourceId, showed as source "-1" in
  Events > Live and created a separate profile for each ended session.
- **iOS: every session sends "Session start", not only sessions with a tracked event
  (INT-5604).** An app that only called `initialize` used to send ends and no starts.

## 0.5.0 — unreleased

Bumps the pinned native SDKs to intempt-android 7.0.0 and intempt-swift (CocoaPods `Intempt`)
0.6.0. Both are breaking releases underneath, so this package moves to 0.5.0 even though its JS
API is unchanged. Both are published; re-run `npm run check:native-pins` before releasing.

### Changed

- **Send-once delivery (INT-7436).** Each event batch and each consent is sent once. Only a `503`
  or `429` gets one resend, after its `Retry-After` (1–60 s). Any other answered status, and a
  failure after the request was written (a timeout), drops it on the first answer. Only a request
  that never reached the server (offline, DNS, connection refused) is kept for the next flush,
  with no backoff. Events that used to sit in the queue on a bad key or a `5xx` are now dropped.
- **Write calls report failures instead of throwing.** `track`, `identify`, `group`, `record`,
  the product calls and `consent` still resolve to whether the record was queued, and never
  reject for a delivery problem. The native SDKs report a dropped or kept batch once, on its final
  outcome, through their delivery-failure hooks (`onDeliveryFailure` on iOS, `setErrorListener`
  with `IntemptError.DeliveryFailure` on Android); this package does not surface those to JS yet.
- **`allFlags` no longer records exposures (INT-7456).** A bulk read evaluates without recording
  an exposure or spending a `ONCE` display; a single-key `variation` read records as before. Takes
  effect once audience-service honours the field; until then the service records as before.
- **Android: an untitled `group()` is now named "Identify" (INT-7448)**, like iOS and every other
  Intempt SDK; since intempt-android 3.0.0 it was "Group". Reports, segments or metrics that filter
  on the event name "Group" stop matching new Android data; filter on type `group` instead.
- Android: the session id is minted before `init()` resolves, so the first event no longer carries
  an empty session id (INT-7446).

## 0.4.1

Same code as 0.4.0, which was tagged but never reached npm: its publish ran on the self-hosted
runner and npm rejected the provenance (E422). The release job now runs on GitHub-hosted
`ubuntu-latest`. Everything listed under 0.4.0 ships in this version.

## 0.4.0 (not published)

Bumps the pinned native SDKs to intempt-android 6.0.0 and intempt-swift 0.5.0. Both are
published; re-run `npm run check:native-pins` before releasing this package. 6.0.0 is MAJOR only
for a binary break in `consent$default` / `products$default`, which this bridge recompiles past.

### Fixed

- **iOS: consent `validUntil` keeps meaning absolute Unix seconds.** intempt-swift 0.5.0 reads it
  as seconds from now (its INT-5956 fix), so the bridge now converts before the call. A time in
  the past is sent as "expires now". Android needs no conversion: intempt-android 6.0.0 still
  takes absolute epoch milliseconds.
- **Android: consent `validUntil` is sent in milliseconds (INT-7449).** The bridge passed JS's
  seconds straight to intempt-android, which takes epoch milliseconds, so every consent expired in
  January 1970. A `validUntil` in the past or NaN is sent as "expires now" and `Infinity` as
  unlimited (-1), as on iOS.
- **Android: flag values arrive as plain JS values (INT-7450).** kotlinx JSON leaves are unwrapped
  before the bridge converts them. kotlinx-serialization-json is now declared by the bridge, at
  intempt-android's own version (1.5.1), instead of arriving only transitively.
- **iOS: a flag context without a profileId uses the stored one (INT-7453).** A `{}` or `{userId}`
  context reached the server without a profileId (a 400 for `{}`, which resolved to the default).

### Changed

- Android: flag lookups give up after 2000 ms and return the default (intempt-android 6.0.0,
  INT-7445).
- Android: what the native bump from 5.0.0 brings (see intempt-android's CHANGELOG for 5.1.0 and
  6.0.0). Events rejected with 401 or 402 are dropped on the first answer, not retried (INT-7438).
  From 5.1.0, a logOut() or reset() on a device with a push token sends two "App
  install/upgrade" events carrying `data.reason`; journeys triggered on that event must exclude
  them. `apiUrl` is validated at init (https, or http to a local host only); an invalid one
  rejects `init()`. `ANDROID_ID` is no longer collected. Invalid flag keys were already rejected
  by this package's JS layer before reaching native.
- iOS: the swift bump from 0.4.0 also brings 0.4.1's fix for USER-input product feeds (INT-5952).

## 0.3.0

Bumps the pinned Android SDK to intempt-android 5.0.0 (intempt-swift stays at 0.4.0, already
current). 5.0.0 is a breaking release, and both of its breaks bring Android in line with what
this package already did on iOS. No RN-side code changed and no RN surface moved: no public
signature this bridge calls changed between 4.0.1 and 5.0.0.

### Changed

- **BREAKING (Android): autocapture no longer starts at `init()`.** It installs nothing until
  `autocapture.start()` is called, or the app's `intempt-config.json` sets
  `"isAutoCaptureEnabled": true`. This matches iOS. An app that relied on Android autocapture
  starting by itself must now start it.
- **BREAKING (Android): what a user types into a text field is never captured.** Change and touch
  events on an `EditText` carry `*****` in `targetText` and `targetValue`, whatever `captureText`
  is set to. The event still fires. Labels, switch state and button labels are unchanged. This
  matches iOS. To send a typed value on purpose, pass it in `track()` or `record()`.
- An app can still pin a different Android SDK with `intemptAndroidVersion` in its own
  `gradle.properties`; pinning it back to 4.x restores the old autocapture behaviour.

## 0.2.2

Bumps the pinned Android SDK to intempt-android 4.0.1 (intempt-swift stays at 0.4.0, already
current). 4.0.1 fixes FCM token registration, and the bug was invisible from the RN side: the
token reaches the platform through one carrier — the install/upgrade event's
`userAttributes.fcm_token_<sourceId>` — and that event was gated on
`AutomaticEventsOptions.versionChanges`, which defaults to `false`. Up to and including 4.0.0 an
RN app on Android obtained a real token from Firebase and never registered it, with no error, no
warning and no log line. This bridge calls no push-registration API of its own, so the pin bump
is the entire fix; no RN-side code changed and no RN surface moved.

### Fixed

- Android push registration reaches Intempt. Previously an RN app's Android device token was
  never announced unless the host app had explicitly enabled `versionChanges` — an unrelated
  analytics flag that is off by default and documented nowhere as a push prerequisite — so
  pushes to those profiles went nowhere. Token rotation was broken by the same root cause and is
  also fixed. iOS was unaffected.

## 0.2.1

Bumps the vendored iOS SDK to intempt-swift 0.4.0 (intempt-android stays at 4.0.0, already
current). `trackPushOpen`/`trackPushReceived` were already bridged straight through to the
native SDK's own methods of the same name, so nothing here changes RN's own surface — but on
iOS, against 0.3.0 and earlier, those calls only fired analytics events. Against 0.4.0 they
also POST delivered/bounced/opened to the push webhook, the same one Android has always used
via `intempt-swift#14`. An app already calling `trackPushOpen`/`trackPushReceived` gets the
webhook report for free on upgrade; no code change needed on the RN side.

### Fixed

- iOS push webhook reporting reaches Intempt. Previously the pin (0.3.0) predated the feature
  entirely, so an RN app's push events on iOS were silently dropped after being emitted as
  ordinary analytics events — Android never had this gap, since it originated the wire
  contract this SDK now shares.

## 0.2.0

Server-side geolocation opt-out, matching intempt-swift and intempt-android.

### Added

- `useIpAddressForGeolocation` on `IntemptConfig` (`init`). Controls whether Intempt derives
  country, region and city from the address a request already arrives on — the SDK never reads
  or sends the device's address itself; it sends `?ip=1` / `?ip=0` and the platform resolves and
  discards the connection address. Defaults to `true`, matching intempt-swift and android-sdk.
  Leaving it on means the app collects Coarse Location for Apple's privacy-label purposes; see
  `src/types.ts`'s doc comment on the field.
- A second `init()` call for an existing instance that asks for a *different*
  `useIpAddressForGeolocation` now warns (via `console.warn`) instead of silently discarding the
  request — matches both native SDKs' own warning on the same case.

### Removed

- **BREAKING:** `IntemptInstance.alias(userId, anotherUserId)`. Linking two user identities is
  the CDP's job, not the caller's: identity resolution already converges two user ids the moment
  they share any identifier, so `alias` only reached the case where two ids never co-occur at
  all — an id-scheme migration, which belongs in a server-side backfill. `identify` is unchanged
  and remains the stitch trigger.

## 0.1.2 — unreleased

Feature flags: read a value by key from the same serving endpoint the rest of Experiences uses.

### Removed

- **BREAKING:** `alias(userId, anotherUserId)`. Linking two user identities is the CDP's job,
  not the caller's: identity resolution already converges two user ids the moment they share
  any identifier, so `alias` only reached the case where two ids never co-occur at all — an
  id-scheme migration, which belongs in a server-side backfill. A wrong call permanently fused
  two real people and there is no unmerge. `identify` is unchanged and remains the stitch
  trigger. Removed on all three sides of the bridge: the TS surface, the iOS `RCT_EXTERN_METHOD`
  and its Swift implementation, and the Android `@ReactMethod`. The pinned native versions are
  untouched — each native SDK drops `alias` on its own release.

### Added

- `variation(key, context, defaultValue)` — the value assigned for a key, or the caller's
  default. Ask for a KEY, never a mode: the platform's serving query filters on channel and
  status and never on mode, so the same call reads an experiment, a personalization or a flag.
- `boolVariation` / `stringVariation` / `numberVariation` — typed narrowing over `variation`.
  A wrongly-typed served value returns the default; it is never coerced, because `Boolean('false')`
  is `true` and a silent coercion is indistinguishable from a real answer.
- `allFlags(context)` — every key assigned to this person, in one call.
- `waitForInitialization(timeoutMs?)` — resolves immediately. Evaluation is remote on both
  platforms, so there is no local flag store to wait for. Present so the cross-SDK surface is
  identical everywhere.
- `FlagContext` — `userId` and `profileId`, both optional. Omitting `profileId` lets the native
  SDK supply the device identifier it already holds, which is what keeps an assignment stable
  across sign-in (`EXP-ASSIGN-005`).
- `check-no-local-bucketing.mjs`, a dependency-free CI guard. The server buckets, so no second
  implementation can disagree with it (`EXP-ASSIGN-004` / `EXP-ASSIGN-005`).

### Behaviour worth knowing before you upgrade

- **A service failure never throws.** A 5xx, a timeout or an unknown key returns your
  `defaultValue` on both platforms. An SDK that throws when the service is unreachable takes the
  application down with it, which is the opposite of what a kill switch is for.
- **A programming error does throw.** A blank key, a key outside `^[a-zA-Z0-9_-]+$`, or an
  `undefined` default fails at the call site rather than silently becoming a default.
- `variationDetail` is deliberately **not** exposed. See `docs/CONVENTIONS.md`; it is
  `EXP-SERVE-001` pending at the platform, and closing it here will be a breaking major.

### Known gaps

- Flags are unobserved by the mutation gate and by every unit test, because both live in the
  native bridges. See `docs/TESTING.md`.

### Fixed

- Version bumped 0.1.1 → 0.1.2 because **0.1.1 is already on npm** (published 2026-08-21) and
  contains no flag surface. Publishing this tree as 0.1.1 would republish a different artifact
  under a version a consumer already resolves.
- **Both native pins now resolve to a release that carries the flag surface.** `Intempt` moves
  0.1.1 → **0.2.0** (CocoaPods trunk; 0.1.1 was never published, intempt-swift shipped the
  surface as 0.2.0) and `com.intempt.sdk:intempt-android` moves 3.0.4 → **3.1.0** (Maven
  Central). Both verified by download, not by version number.
- **Every CI override that stood in for those releases is deleted**, so no native job builds
  against a branch: the `INTEMPT_SWIFT_REF` / `INTEMPT_ANDROID_REF` workflow variables, the
  `:git`/`:branch` Podfile append in `ios-build` and `scripts/run-e2e-ios.sh`, and
  `android-build`'s intempt-android checkout, `publishToMavenLocal` and repository-reordering
  init script. Four jobs had been green against artifacts no consumer could obtain.
  `ios-typecheck` now derives the intempt-swift tag from the podspec pin rather than holding a
  second copy of the version.

## Unreleased

Initial scaffold. Not published.

### Added

- TypeScript public API implementing the Intempt SDK API contract
- TurboModule spec with codegen config, legacy bridge interop retained
- iOS native module over `intempt-swift`
- Android native module over `intempt-android`, with named rejections for the
  13 contract methods that SDK has not adopted yet
- Contract fixture corpus (30 fixtures, 26 methods) plus a dependency-free
  completeness gate that runs before `npm install`

### Fixed before first release

- iOS module called `Intempt.initialize` and `Intempt.instance(named:)`. Both
  are statics on `IntemptInstance`; the `Intempt` enum holds only SDK-wide
  constants. Neither call would have compiled.

### Known gaps

- `intempt-android` 3.0.0 is not on Maven Central — the latest published
  version is 2.0.1, so a consumer's Gradle sync cannot resolve the dependency
  this package requires. CI resolves it only via a local `3.0.0-LOCAL` publish
- `setPushToken`, `trackPushOpen` and `trackPushReceived` reject with
  `unsupported_on_android`; push registration lives inside `FirebaseService`
  and is not on 3.0's public surface
- `eventTitle` on `identify()` and `group()` is left unset by default because
  the two SDKs disagree: `intempt-android` reserves the name "identify" and
  rejects it case-insensitively, while `intempt-swift` defaults to it. Each
  platform now names the event itself

### Not a gap, previously misreported

The 2026-08-11 audit with 58 findings was against `ios-source`
(`intempt/intempt-ios`), the deprecated Objective-C SDK — not against
`intempt-swift`. That audit is why `intempt-swift` exists. The real risk to
carry is that 0.1.0 is a first release with no production mileage, which is why
the podspec pins it exactly rather than with `~>`.
