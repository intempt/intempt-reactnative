# @intempt-technologies/react-native

Intempt SDK for React Native. Wraps [intempt-swift](https://github.com/intempt/intempt-swift)
on iOS and [intempt-android](https://github.com/intempt/intempt-android) on Android.

> **Not yet published to npm.** Both native prerequisites are satisfied — see
> [Status](#status). The JavaScript layer, the bridge contract and the test suite are
> complete and reviewable now; publishing this package is the one remaining step.

## Status

| Piece | State |
|---|---|
| JavaScript / TypeScript layer | complete |
| TurboModule spec + codegen config | complete |
| Contract fixture corpus | complete, 32 fixtures over 29 methods |
| iOS native module | complete, **typechecked** against intempt-swift v1.0.1 |
| Android native module | complete against `intempt-android` 3.1; 3 push methods reject |
| iOS distribution | **available** — intempt-swift `v1.0.1` as a git-sourced CocoaPods pod |
| Android distribution | **published** — `intempt-android` 3.1.0 on Maven Central |
| npm distribution | **not yet published** — release workflow ready, no tag cut yet |

## Install

```sh
npm install @intempt-technologies/react-native
```

`Intempt` is not on CocoaPods trunk (trunk stopped accepting new podspecs on 2026-12-02), so your
app's `Podfile` supplies it from the intempt-swift git tag. Add this inside your app target:

```ruby
pod 'Intempt', :git => 'https://github.com/intempt/intempt-swift.git', :tag => 'v1.0.1'
```

```sh
cd ios && pod install
```

**Bare React Native:** the `Podfile` line is required. Without it, `pod install` cannot satisfy this
package's `Intempt` 1.0.1 dependency (trunk tops out at 0.7.0).

**Expo:** `expo prebuild` rewrites `ios/Podfile`, so keep the line either by committing `ios/` or
with a config plugin that uses `withDangerousMod` to insert it before `pod install`.

No JavaScript dependencies. Everything this package needs is generated natively.

**Requirements:** React Native 0.76+, iOS 15.1+, Android API 24+.

## Where this SDK runs — and where it does not

This SDK is **mobile-only**: Android and iOS devices, simulators and emulators. It is a
wrapper over the native Intempt SDKs, so it works exactly where they do and nowhere else.

- **No web.** react-native-web has no native module. On any platform without one, importing
  the SDK is safe, but `init()` (and every other call) rejects with an `IntemptError` whose
  `isUnsupported` is true — catch it and fall back to
  [intemptjs](https://github.com/intempt/intempt-js). A cross-platform app should split at
  bundle time (`analytics.native.ts` / `analytics.web.ts`); a runtime `Platform.OS` check is
  too late for web bundlers that cannot resolve the native import.
- **No desktop.** react-native-windows / react-native-macos are not supported — same
  `isUnsupported` rejection as web.
- **No servers.** Backend tracking belongs to the
  [Node.js SDK](https://github.com/intempt/intempt-node) (or PHP/Python), with server
  credentials — never this package.
- **No Expo Go.** Native modules require a dev build: `npx expo prebuild`, then
  `expo run:android` / `expo run:ios`.
- **Production only.** The delivery endpoint (`https://api.intempt.com`) is compiled into the
  native SDKs and is not configurable. Credentials from a non-production environment will
  queue events locally and deliver nothing.
- **Platform gaps are errors, not crashes.** A method the current platform's native SDK does
  not implement (for example push methods on Android before `intempt-android` covers them)
  rejects with `isUnsupported` — the same shape as the wrong-platform case, so one branch
  handles both.

## Quick start

```ts
import { init } from '@intempt-technologies/react-native';

const intempt = await init({
  token: 'your-24-character-source-token',
});

await intempt.track('Signed up', { plan: 'pro', seats: 3, trial: false });
```

`init()` resolves to an instance. Every method on it returns a Promise.

### Verifying it worked

`track()` resolves to whether the event was **accepted into the queue** — not whether
it was delivered.

```ts
const queued = await intempt.track('Signed up');
if (!queued) {
  // opted out, invalid property, encoding failure, or storage unavailable
}

const delivered = await intempt.flush();
console.log(`${delivered} events delivered`);
```

## API

### Identity

```ts
await intempt.identify('user-123', { userAttributes: { email: 'a@b.com' } });
await intempt.group('acct-9', { accountAttributes: { tier: 'enterprise' } });

await intempt.getProfileId();
await intempt.getSessionId();

await intempt.logOut();  // rotate identity, keep the queue
await intempt.reset();   // rotate identity AND empty the queue
```

`logOut()` exists so the next person using a shared device does not inherit the previous
identity. `reset()` additionally discards events not yet delivered. They are not
interchangeable.

### Events

```ts
await intempt.track('Viewed pricing', { source: 'nav' });

await intempt.record('Renewed', {
  userId: 'user-123',
  accountId: 'acct-9',
  data: { mrr: 120 },
});
```

Property values may be strings, numbers, booleans, `null`, `Date`, arrays or nested
objects. `Date` crosses the bridge as ISO 8601 and is re-typed natively.

### Commerce

```ts
await intempt.productView('sku-1');
await intempt.productAdd('sku-1', 2);
await intempt.productOrdered([
  { productId: 'sku-1', quantity: 2 },
  { productId: 'sku-2', quantity: 1 },
]);
```

### Consent

```ts
import { ConsentAction } from 'intempt-react-native';

await intempt.consent(ConsentAction.Accept, 1798761600, { email: 'a@b.com' });
```

Three behaviours to know:

- Consent transmits **even when the user is opted out** — a withdrawal has to reach the
  server.
- It goes to its own endpoint, unbatched.
- `Reject` opts out; `Accept` opts in. You do not need to call `optOut()` yourself.

### Opt in / out

```ts
await intempt.optOut();          // stops collection AND discards the queue
await intempt.optIn();
await intempt.hasOptedOut();
await intempt.isOptedIn();
```

`optOut()` discards events already collected. Setting a flag alone would leave events
gathered before the objection to be uploaded after it. Queued **consent** records are
preserved — they are the evidence of the decision.

### Feature flags

```ts
// Flags only. Experiments and personalizations are read with choose() (below).
const on = await intempt.boolVariation('new_checkout', { userId: 'user-123' }, false);

const copy = await intempt.stringVariation('checkout_copy', { userId: 'user-123' }, 'Buy now');
const limit = await intempt.numberVariation('free_shipping', { userId: 'user-123' }, 50);

// A payload is arbitrary JSON. You branch on it; there is no visual editor for a
// native surface, so the value is authored as a payload in the studio.
const theme = await intempt.variation<{ accent: string }>(
  'checkout_theme',
  { userId: 'user-123' },
  { accent: '#000' }
);

const all = await intempt.allFlags({ userId: 'user-123' });
if (all.new_checkout === true) { /* ... */ }

// Why the value came back, and a read that records no exposure.
const detail = await intempt.variationDetail('new_checkout', { userId: 'user-123' }, false, {
  disableExposure: true,
});
// detail.reason: 'targeted' | 'off' | 'error' | ...; detail.errorCode on an error

// Experiments and personalizations.
const choices = await intempt.choose({ userId: 'user-123' }, { names: ['hero_banner'] });
```

**`allFlags` records an exposure only for the keys you read.** The prefetch itself records
nothing; reading `all.new_checkout` records that flag's exposure once for that object.
`Object.keys(all)` and `'new_checkout' in all` record nothing, but a spread, `Object.entries`
or `JSON.stringify(all)` reads, and so exposes, every flag in it. A flag literally named `then` is never exposed by a read, because awaiting
the result reads `then`.

**Failed flag requests are reported, not thrown.** Set `intempt.onFlagError = (error) => ...` to
receive each one as `{ key, kind, status? }` (`kind`: `auth`, `bad_request`, `server`, `timeout`,
`network`, `parse`; `key` is null for `allFlags`). The read itself still returns your default.
Set it to `null` to stop.

**`defaultValue` is part of every read, and it is a real decision.** It is what renders when
Intempt cannot be reached — a 5xx, a timeout, an unknown key. An `undefined` default does not
throw: it is sent as `null`, which accepts any type. Choose the behaviour you already have.
A flag lookup never throws for a service failure on either platform.

**A wrong-typed value falls back; it is never coerced.** A flag configured as a string and
read with `boolVariation` returns your default, not `true`. `Boolean('false')` is `true`, and
a silent coercion is indistinguishable from a deliberate value.

**A flag read never throws.** A blank key, a key outside `^[a-zA-Z0-9_-]+$` (the server's own
pattern) or a missing context returns your default, as it does in the native SDKs;
`variationDetail` reports it as `reason: 'error'` with an `errorCode` (`FLAG_NOT_FOUND`,
`TARGETING_KEY_MISSING`, `TYPE_MISMATCH`, `GENERAL`).

`FlagContext` takes `userId` and `profileId`, both optional. **Omit `profileId`** and the native
SDK supplies the device identifier it already holds — the one that survives sign-in, and
therefore the one that keeps a person's assignment stable across it.


> **Both native pins resolve to a release that carries the flag surface**: intempt-swift
> `v1.0.1` from its git tag (add `pod 'Intempt', :git => …, :tag => 'v1.0.1'` to your Podfile,
> because CocoaPods trunk is read-only) and `com.intempt.sdk:intempt-android:9.0.1` on Maven
> Central. Earlier pins selected releases that predated `FlagContext`, and a consumer's first build
> failed with `cannot find 'FlagContext' in scope`. `npm run check:native-pins` re-measures both
> sources on every CI run — it downloads what each pin selects and looks for the symbol, so a
> version number is never taken as evidence.

### Recommendations

```ts
const products = await intempt.products({ feedId: 'feed-1', count: 10 });
```

Recommendation feeds are a different thing from flags and from assignment, and are here.

`products()` defaults `fields` to `productId`, `title`, `price`, `imageUrl`, `url`.

**Do not widen it by omission.** An unfielded request returns every catalog column
including raw ML embedding vectors — measured at **443x** the payload for the same ten
products, 503 bytes against 222,919. Ask for the columns your screen renders.

### Automatic events

```ts
await intempt.setAutomaticEvents({
  sessions: true,
  versionChanges: false,
  appStateChanges: false,
});
```

Only `sessions` is on by default. An SDK that silently emits events you never asked for
is how an event-volume bill surprises someone.

### Autocapture

Different from automatic events, and easy to confuse with them. Automatic events are
lifecycle facts the SDK already knows. **Autocapture hooks the view layer** — on iOS it
swizzles UIKit — so it installs nothing until you start it.

> **On Android this needs intempt-android 5.0.0, which this package bundles from 0.3.0.**
> intempt-android 4.x starts autocapture at `init()`, so an app that overrides
> `intemptAndroidVersion` in its `gradle.properties` back to 4.x gets that behaviour back.

What a user types into a text field is never captured on either platform, with no switch
to turn it on. A field's name, a switch's state and a button's label still come through.
On Android that holds from intempt-android 5.0.0 (bundled from 0.3.0). To send a typed value on purpose, pass
it in a `track()` or `record()` call.

See [Autocapture and automatic events](https://docs.intempt.com/api/sdk/autocapture) for how
this compares with the web SDK.

```ts
await intempt.autocapture.configure({
  screenViews: true,
  controlInteractions: true,
});
await intempt.autocapture.start();

await intempt.autocapture.isRunning();
await intempt.autocapture.stop();
```

`configure()` alone changes nothing. `start()` is the point at which instrumentation is
installed.

The two options map onto finer native ones. On iOS, `screenViews` covers screen
appearances and exits; `controlInteractions` covers button presses and value changes.
iOS's `rawTouches` is deliberately **not** exposed here — a tap on a control already emits
its own event, so enabling raw touches alongside it double-counts every button press.

### Push

```ts
await intempt.setPushToken(hexToken);
await intempt.trackPushOpen(notification.data);
await intempt.trackPushReceived(notification.data);
```

iOS: `setPushToken` takes the APNs token as a hex string, since `Data` has no bridge
representation.

Android: registration needs Google Play Services. **An emulator running the `default`
system image has none** — use a `google_apis` image, or token registration fails in a way
that is hard to read.

### Multiple instances

```ts
const eu = await init({ ...config, instanceName: 'eu' });
const us = await init({ ...config, instanceName: 'us' });
```

Each instance has its own credentials, queue and identity.

## Errors

Every rejection is an `IntemptError` with a `code`.

```ts
import { IntemptError, IntemptErrorCode } from 'intempt-react-native';

try {
  await intempt.track('e');
} catch (error) {
  if (error instanceof IntemptError) {
    if (error.isUnsupported) {
      // contract method not on this platform yet
    } else if (error.isRetryable) {
      // transport or 5xx; error.retryAfter may be set
    }
  }
}
```

A `401` is **terminal**, not retryable — a bad credential cannot succeed on retry. The
queued events are kept, because the data is valid and the integration is what is broken.

### Platform gaps

A contract method missing on one platform rejects with `unsupported_on_android` or
`unsupported_on_ios` plus the method name. It never resolves silently.

Currently unsupported on Android, pending `intempt-android` 3.0: `reset`,
`getProfileId`, `getSessionId`, `flush`, `getFlushInterval`, `setFlushInterval`,
`experiments`, `products`, `getAutomaticEvents`, `setAutomaticEvents`, the whole
`autocapture` object, `setPushToken`, `trackPushOpen`, `trackPushReceived`.

Android also ignores the credentials passed to `init()` until 3.0 — it reads
`android/app/src/main/assets/intempt-config.json`. `init()` fails loudly when that file
is absent rather than reporting success and sending events nowhere.

## The contract

This package implements
[`intempt-swift/docs/SDK-API-CONTRACT.md`](https://github.com/intempt/intempt-swift/blob/main/docs/SDK-API-CONTRACT.md),
the surface every Intempt client SDK conforms to. `docs/CONTRACT.md` beside it defines
the wire.

Conformance is enforced by a fixture corpus, not by review:

```sh
node scripts/check-corpus.mjs   # no dependencies; runs before npm install
npm run typecheck               # tsc
npm test                        # 57 tests
./scripts/typecheck-ios.sh      # the Swift bridge against the real SDK
```

`typecheck-ios.sh` resolves every Intempt symbol the bridge uses against an actual
`intempt-swift` build. It does **not** verify React Native itself — the promise blocks are
stubbed, so `@objc` export shape, the `RCT_EXTERN_METHOD` declarations, autolinking and
codegen still need a real `pod install` and an Xcode build.

Adding a method to the TurboModule spec without a fixture fails the build.

## Contributing

```sh
npm install
npm run typecheck
npm test               # 131 tests
npm run mutation       # Stryker; gate is 95, currently 99.03
./scripts/typecheck-ios.sh   # Swift bridge against the real SDK
```

**The package runs on Node 18+. The dev toolchain needs Node 22+** — Stryker
refuses anything older, which is how CI failed while it passed locally on 23.

Design and open questions: `docs/superpowers/specs/2026-08-15-intempt-reactnative-design.md`.

## License

Apache 2.0. See [LICENSE](LICENSE) and [NOTICE](NOTICE) — the package structure is
adapted from [mixpanel-react-native](https://github.com/mixpanel/mixpanel-react-native),
also Apache 2.0.
