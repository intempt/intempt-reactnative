require 'json'

package = JSON.parse(File.read(File.join(__dir__, 'package.json')))

Pod::Spec.new do |s|
  s.name         = 'IntemptReactNative'
  s.version      = package['version']
  s.summary      = package['description']
  s.description  = package['description']
  s.license      = package['license']
  s.author       = { 'Intempt Technologies, Inc.' => 'support@intempt.com' }
  s.homepage     = package['homepage']
  s.source       = { :git => 'https://github.com/intempt/intempt-reactnative.git', :tag => s.version }

  # Matches intempt-swift's Package.swift floor. React Native 0.81 itself
  # requires iOS 15.1, so this is not the binding constraint.
  s.platforms    = { :ios => '15.1' }
  s.swift_version = '5.9'

  s.source_files = 'ios/**/*.{h,m,mm,swift}'
  s.exclude_files = 'ios/Tests/**/*'

  # INT-7453: the only Swift unit layer, and not in CI. It needs React, so it runs from an app
  # workspace whose Podfile opts in: `pod 'IntemptReactNative', :path => '..', :testspecs => ['Tests']`.
  s.test_spec 'Tests' do |test_spec|
    test_spec.source_files = 'ios/Tests/**/*.swift'
  end
  s.requires_arc = true
  s.preserve_paths = 'LICENSE', 'NOTICE', 'README.md', 'package.json'
  s.pod_target_xcconfig = { 'DEFINES_MODULE' => 'YES' }

  # PINNED EXACTLY, to the published release that carries the flag surface this PR bridges.
  #
  # This bridge calls FlagContext, variation, allFlags, IntemptInstance.initialize's
  # useIPAddressForGeolocation parameter, and trackPushOpen/trackPushReceived. Trunk serves
  # 0.1.0, 0.2.0, 0.3.0 and 0.4.0; the flag/variation surface arrived in 0.2.0,
  # useIPAddressForGeolocation in 0.3.0 (intempt-swift#11/#13), and 0.4.0
  # (intempt-swift#14) is where trackPushOpen/trackPushReceived started actually reporting
  # to the push webhook rather than only emitting analytics events — no new symbol, but the
  # bridge's push calls are silently a no-op against any earlier version — measured against
  # trunk.cocoapods.org and the sources of tag v0.4.0, not inferred.
  #
  # Earlier pins are recorded because each was wrong in an instructive way. '~> 0.1'
  # SELECTS 0.1.0, so a consumer got a successful dependency resolution followed by "cannot
  # find 'FlagContext' in scope" at IntemptReactNative.swift — a compile error inside a
  # vendored pod, which reads as a broken SDK rather than as a missing release. An exact
  # '0.1.1' replaced it so resolution would fail by NAME instead; trunk never served 0.1.1,
  # because intempt-swift shipped the flag surface as 0.2.0. '0.2.0' itself went stale the
  # same way once this PR added a call to useIPAddressForGeolocation, which 0.2.0 lacks.
  #
  # 0.5.0 (intempt-swift#34) changes what consent's validUntil means: seconds from now, not an
  # absolute time (INT-5956). The bridge converts JS's absolute Unix seconds before the call
  # (IntemptReactNative.consentDuration), so this pin and that conversion move together: against
  # 0.4.x the conversion would send a duration where an absolute epoch is expected. 0.5.0 also
  # merges the stored profileId into a caller's FlagContext (INT-7453).
  #
  # 0.6.0 is BREAKING for delivery, not for this bridge: each batch and consent is sent once
  # (only 503/429 get one resend) and failures go to onDeliveryFailure, while track/consent still
  # return whether the record was queued. No public symbol the bridge calls changed signature;
  # FlagDetail, FlagError and DeliveryFailure are additions it does not wrap yet.
  #
  # 0.6.2 changes no bridge-called symbol: 0.6.1 sends "Session start" for every session
  # (INT-5604) and 0.6.2 stops the SDK sending "Session end", which the server writes itself
  # (INT-5603). RN apps on iOS only get those fixes through this pin.
  #
  # 0.7.0 is BREAKING: variation reads flags only (/flags/evaluate; experiments and
  # personalizations moved to choose(), bridged here), and allFlags completes
  # with FlagValues, which records an exposure when a value is read. The bridge copies
  # snapshot() (no exposure) and calls the map's expose(_:) per key JS reads (FlagHandles).
  #
  # 1.0.1 is BREAKING: the short source token is the only credential
  # (`IntemptInstance.initialize(token:)`, `Authorization: Source <token>` plus the bundle id as
  # `X-Intempt-App-Id`); the apiKey/orgId/projectId/sourceId overload and malformedAPIKey are gone.
  #
  # Exact rather than '~> 0.3': this bridge compiles against symbols it does not own, so a
  # new SDK minor should not reach a customer's build before this repo's CI has seen it.
  #
  # `npm run check:native-pins` checks the intempt-swift SPM tag on every CI run and downloads
  # what it points at to confirm the symbol is really in there. Do not tag while it is red.
  #
  # iOS uses Swift Package Manager, not CocoaPods: trunk has refused new podspecs since
  # 2026-12-02 and serves Intempt only up to 0.7.0, so `s.dependency 'Intempt'` can never
  # resolve 1.0.1. intempt-swift publishes that exact release as SPM tag v1.0.1 (product and
  # module `Intempt`), so `import Intempt` in ios/*.swift is unchanged.
  #
  # `spm_dependency` is React Native's Podfile helper (react-native >= 0.75); it attaches the
  # package to this pod's Xcode target in react_native_post_install.
  if defined?(spm_dependency)
    spm_dependency(
      s,
      url: 'https://github.com/intempt/intempt-swift.git',
      requirement: { kind: 'exactVersion', version: '1.0.1' },
      products: ['Intempt'],
    )
  else
    # React Native < 0.75 has no spm_dependency. This package's peer range starts at 0.76, so
    # this is unreachable in a supported app: stop with the cause named rather than omit the SDK.
    raise 'IntemptReactNative requires React Native >= 0.76 (spm_dependency). CocoaPods trunk is read-only and cannot serve Intempt 1.0.1.'
  end

  # install_modules_dependencies wires React-Core, and on the new architecture
  # also ReactCommon, RCT-Folly, glog and the generated spec. Available in
  # react-native 0.71+.
  if respond_to?(:install_modules_dependencies, true)
    install_modules_dependencies(s)
  else
    s.dependency 'React-Core'
  end
end
