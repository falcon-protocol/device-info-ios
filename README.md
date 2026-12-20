# iOS Device Info — Swift / Swift Package Manager

A Swift library that reads device, system, locale, network and screen
information on iPhone and iPad, for use as ad-ranking model features. It is the
iOS counterpart of `device-info-android`: the snapshot has **the same 35 field
names**, the same value vocabulary and the same rule that **`nil` means
unknown**. Like the Android library, it started from
[react-native-device-info](https://github.com/react-native-device-info/react-native-device-info)
but does not keep its names or semantics: every field measures exactly what
its name says, and `nil` means unknown.

Some Android fields have no iOS equivalent; they are always `nil` here. See
[Limitations](#limitations) and [Differences from Android](#differences-from-android).

The project has three parts:

- `Sources/DeviceInfoKit/` — the **device-info library**, a Swift package
  (product `DeviceInfoKit`) consumed by an iOS app.
- `Tests/DeviceInfoKitTests/` — unit tests.
- `Sample/` — a small iPhone/iPad app that shows every snapshot field, for
  testing the library on a real device.

`Tools/linux-typecheck/` is a development aid for Linux, described under
[Developing on Linux](#developing-on-linux).

## Getting started

Building an iOS library or app needs **a Mac with Xcode**: Apple's iOS SDK,
compiler for iOS and code signing exist only on macOS. All commands below run
on the Mac from the project's root directory (the one that contains
`Package.swift`), unless they say otherwise.

### 1. One-time setup

1. **Install Xcode 15 or newer** from the Mac App Store (or
   [developer.apple.com/xcode](https://developer.apple.com/xcode/)) and open it
   once to finish installing its components. Check with `xcodebuild -version`.
2. **Select it for the command line** if you have several Xcodes:
   `sudo xcode-select -s /Applications/Xcode.app`.
3. **Install an iOS Simulator runtime** if Xcode did not: Xcode → Settings →
   Components (or `xcodebuild -downloadPlatform iOS`).
4. **For the sample app only: install XcodeGen**, which generates the Xcode
   project from `Sample/project.yml`:

   ```sh
   brew install xcodegen
   ```

   (Skip this if `Sample/DeviceInfoSample.xcodeproj` already exists.)

### 2. Clean everything

```sh
swift package clean
rm -rf .build .swiftpm Sample/build ~/Library/Developer/Xcode/DerivedData/DeviceInfoSample-*
```

### 3. Build and test

| Goal | Command |
|---|---|
| Build the library and run the platform-independent tests on the Mac (fast) | `swift test` |
| Build the library **for iOS** and run all tests on an iOS simulator | `xcodebuild test -scheme device-info-ios -destination 'platform=iOS Simulator,name=iPhone 16'` |
| Only build the library for iOS devices | `xcodebuild build -scheme device-info-ios -destination 'generic/platform=iOS'` |
| List simulators you can use as `name=` | `xcrun simctl list devices available` |

`swift test` on macOS compiles everything except the iOS provider (it needs
UIKit and CoreTelephony), so use the `xcodebuild` line to check the iOS code.
`.github/workflows/ios.yml` runs all of these on a GitHub-hosted Mac on every
push, if the project lives on GitHub.

### 4. Run the sample app

**Generate and open the project:**

```sh
cd Sample
xcodegen generate          # creates DeviceInfoSample.xcodeproj from project.yml
open DeviceInfoSample.xcodeproj
```

**On a simulator:** pick an iPhone or iPad simulator in Xcode's toolbar and
press **Run** (⌘R). From the command line:

```sh
cd Sample
xcodebuild build -project DeviceInfoSample.xcodeproj -scheme DeviceInfoSample \
  -destination 'platform=iOS Simulator,name=iPhone 16' -derivedDataPath build
xcrun simctl boot "iPhone 16" 2>/dev/null; open -a Simulator
xcrun simctl install booted build/Build/Products/Debug-iphonesimulator/DeviceInfoSample.app
xcrun simctl launch booted com.falconlabs.deviceinfo.sample
```

**On an iPhone or iPad (once):**

1. Connect the device with a cable and tap **Trust** on it.
2. In Xcode, select the **DeviceInfoSample** target → **Signing &
   Capabilities** → choose your **Team** (a free Apple ID works). If the
   bundle ID is taken, change `com.falconlabs.deviceinfo.sample` to something
   unique. You can also set `DEVELOPMENT_TEAM` in `Sample/project.yml`.
3. On iOS 16+, turn on Settings → Privacy & Security → **Developer Mode** and
   restart the device when asked.
4. Pick the device in Xcode's toolbar and press **Run**. With a free Apple ID,
   the first launch fails until you allow the developer in Settings → General →
   VPN & Device Management.

The screen shows every field and how long the collection took
(`durationMillis`). **Refresh** collects again; **Copy JSON** copies the
snapshot as JSON. To check the dynamic values, plug in a charger, connect
headphones, turn on Low Power Mode or Low Data Mode, switch Wi-Fi off or a VPN
on, or rotate the device, then tap **Refresh**. The sample logs every value
publicly for debugging; production apps should not.

**Read the values without looking at the device:**

| Where | Command |
|---|---|
| Simulator | `xcrun simctl spawn booted log stream --level info --predicate 'subsystem == "com.falconlabs.deviceinfo.sample"'` |
| Device | Console.app on the Mac → select the device → search `DeviceInfoSample` |
| Either | Xcode's debug console while running from Xcode |

**If something goes wrong:**

| Problem | Fix |
|---|---|
| "Signing for DeviceInfoSample requires a development team" | Choose a Team in Signing & Capabilities (step 2). |
| "Failed to register bundle identifier" | Change the bundle ID to a unique one. |
| "Developer Mode disabled" | Step 3. |
| "Untrusted Developer" on the device | Settings → General → VPN & Device Management → trust your Apple ID. |
| `xcodegen: command not found` | `brew install xcodegen`. |
| The simulator shows battery and audio as `unknown` | Expected: the simulator has no battery or SIM. Use a real device. |

## Use in your iOS app

Runtime requirements: **iOS 15+** on iPhone or iPad (also runs as an iPad app
on Apple silicon Macs and under Mac Catalyst). Swift 5.9+ (Xcode 15+); host
apps may use Swift 5 or Swift 6 language mode. No runtime permission,
entitlement or `Info.plist` entry is needed. The library has no dependencies.
Its public API is Swift-only: an Objective-C, React Native, Flutter or Unity
host needs a small Swift wrapper.

**Add the package** in Xcode: File → Add Package Dependencies… → **Add
Local…** and pick this folder (or enter its Git URL once it is hosted). Or, in
another Swift package's `Package.swift`:

```swift
dependencies: [
    .package(path: "../device-info-ios")   // or .package(url: "https://…/device-info-ios.git", from: "1.0.0")
],
targets: [
    .target(name: "MyApp", dependencies: [.product(name: "DeviceInfoKit", package: "device-info-ios")])
]
```

### App Store privacy requirements

- **Privacy manifest.** The package ships `PrivacyInfo.xcprivacy`, which Xcode
  bundles into every app that links it. It truthfully declares no tracking, no
  tracking domains, no collected data (the library itself sends nothing off the
  device) and **no required-reason APIs**.
- **No required-reason APIs.** The library calls none of the APIs Apple lists
  as [required reason APIs](https://developer.apple.com/documentation/bundleresources/privacy-manifest-files/describing-use-of-required-reason-api).
  In particular it does **not** read disk space (`storageTotalMB` and
  `storageFreeMB` are always `nil`: none of Apple's approved reasons covers
  sending disk space to an ad server) and does not read user defaults (the
  language list comes from `Locale.preferredLanguages`).
  `Tools/check-required-reason-apis.sh` fails the build if the source names
  one (Swift, Objective-C or raw-key spellings). It is a regression guard over
  known spellings, not proof, so still check the privacy report of the
  archived app before every release.
- **The host app declares the data it sends.** Once an app sends these values
  off the device (e.g. in ad requests), that app must declare it in its own
  privacy manifest, App Store privacy labels and privacy policy.
- **Fingerprinting.** Apple forbids deriving a device or user identifier from
  device signals, with or without App Tracking Transparency consent. Use the
  fields as contextual model inputs only; never hash or combine them into an
  identifier, store them as one, or use them in place of an identifier when
  the user denied tracking. The library reads no IDFA, IDFV or other
  identifier.

## Usage

Reading device information calls system services, and a system call can stall.
There are two ways to use the library:

- **`DeviceInfoCollector` (recommended for ads).** The collector reads in the
  background; the ad request takes the latest finished snapshot and never
  waits.
- **Direct calls on `IOSDeviceInfoProvider`.** Each call reads the system
  right then; the caller waits (or, with `await`, suspends) until it is done.

Nothing in the library makes a thread wait for the main thread, so it cannot
deadlock with it, whichever way you use it.

### Background collector (recommended)

The collector is used at three moments:

**1. At app start**, e.g. in `application(_:didFinishLaunchingWithOptions:)`
(after any required consent). Create **one** collector for the whole process
and collect once, so a snapshot is ready before the first ad request:

```swift
import DeviceInfoKit

enum DeviceInfoShared {
    static let collector = DeviceInfoCollector(provider: IOSDeviceInfoProvider())
}

DeviceInfoShared.collector.refresh()  // returns at once; collection runs in the background
```

**2. When values may have changed:** when the app comes to the foreground and
ahead of an ad slot, so dynamic values such as battery and network are recent.
Not per video frame or per ad view:

```swift
DeviceInfoShared.collector.refresh()  // returns false (and does nothing) if a collection is already running
```

**3. In the ad request.** Take the last snapshot if it is recent enough; this
never waits. Without one, send the request without device features:

```swift
let collector = DeviceInfoShared.collector
if let snapshot = collector.latest(maxAgeMillis: 5 * 60 * 1000) {  // nil if none, or older than 5 minutes
    let info = snapshot.info  // DeviceInfo; any field can be nil = unknown

    // Every field as an ad request parameter. Unknown (nil) values are left out, never sent as 0, false or "unknown".
    let features: [String: Any?] = [
        // Static: fixed while the app runs
        "brand": info.brand,                             // always "Apple"
        "manufacturer": info.manufacturer,               // always "Apple"
        "model": info.model,                             // model identifier, e.g. "iPhone15,2"
        "hardware": info.hardware,                       // CPU core family, e.g. "everest_sawtooth" (A16)
        "board": info.board,                             // board codename, shared by every unit of a model, e.g. "D73AP"
        "osVersion": info.osVersion,                     // iOS version, e.g. "17.5.1"
        "sdkInt": info.sdkInt,                           // iOS major version, e.g. 17 (not an Android API level)
        "isEmulator": info.isEmulator,                   // runs in the iOS Simulator, e.g. false
        "isLowRamDevice": info.isLowRamDevice,           // always nil on iOS
        "ramTotalMB": info.ramTotalMB,                   // total RAM in MB, e.g. 6144 (6 GiB)
        "storageTotalMB": info.storageTotalMB,           // always nil on iOS (see App Store privacy requirements)

        // Dynamic: as they were when the snapshot was collected
        "deviceType": info.deviceType,                   // "handset", "tablet", "tv" or "desktop", e.g. "handset"
        "ramAvailableMB": info.ramAvailableMB,           // RAM free or inactive, in MB, e.g. 1828 (1.8 GiB)
        "storageFreeMB": info.storageFreeMB,             // always nil on iOS
        "batteryLevel": info.batteryLevel,               // charge from 0 to 1, e.g. 0.87
        "batteryStatus": info.batteryStatus,             // "charging", "discharging" or "full", e.g. "charging"
        "powerSource": info.powerSource,                 // "none" (on battery), or nil when plugged in
        "isPowerSaveMode": info.isPowerSaveMode,         // Low Power Mode is on, e.g. false
        "isAirplaneMode": info.isAirplaneMode,           // always nil on iOS
        "audioOutput": info.audioOutput,                 // "wired", "usb", "bluetooth", "hdmi" or "builtin", e.g. "builtin"
        "carrier": info.carrier,                         // always nil on iOS (Apple removed it)
        "locales": info.locales,                         // preferred languages, most preferred first, e.g. "en-US;es-419"
        "localeRegion": info.localeRegion,               // region of the first language, e.g. "US"
        "timezone": info.timezone,                       // time zone ID, e.g. "America/New_York"
        "epochMillis": info.epochMillis,                 // when the values were read, ms since 1970 UTC, e.g. 1791361154744
        "utcOffsetMinutes": info.utcOffsetMinutes,       // local offset from UTC, e.g. -240
        "localTime": info.localTime,                     // local wall-clock time, e.g. "2026-10-07 04:19:14"
        "connectionType": info.connectionType,           // "wifi", "cellular", "ethernet", "vpn" or "none", e.g. "wifi"
        "cellularGeneration": info.cellularGeneration,   // "2g", "3g", "4g" or "5g" on mobile data, e.g. "4g"
        "isVpn": info.isVpn,                             // default route looks like a VPN tunnel (heuristic), e.g. true
        "isMetered": info.isMetered,                     // iOS considers the network expensive (mobile data, hotspot), e.g. false
        "isInternetValidated": info.isInternetValidated, // false when offline, otherwise nil on iOS
        "screenWidthPx": info.screenWidthPx,             // screen width in pixels, e.g. 1179
        "screenHeightPx": info.screenHeightPx,           // screen height in pixels, e.g. 2556
        "screenScale": info.screenScale                  // pixels per point, e.g. 3.0
    ]
    let parameters = features.compactMapValues { $0 }
} else {
    // Nothing recent enough (app just started, or collection stalled): send the ad request without device features.
}
```

Or send the whole snapshot as JSON, with the same keys as on Android; unknown
fields are left out. Encoding can throw: if it does, leave the device
information out and send the ad request anyway:

```swift
let deviceJSON: Data? = collector.latest(maxAgeMillis: 5 * 60 * 1000).flatMap { try? JSONEncoder().encode($0.info) }
```

**For the backend:** put the platform (`"ios"`) in the request envelope next
to these fields: the names match Android, but several meanings differ (see
[Differences from Android](#differences-from-android)). Missing keys mean
unknown, and the receiver must accept any of them missing.

How the collector works:

- Each collection first reads the battery and the screen size on the main
  thread, because UIKit allows reading them only there (a few UIKit property
  reads, expected to be very short but not yet profiled; the main thread never
  waits for the background). Then it reads everything else on a
  background queue, never on the main thread.
- One collection runs at a time: while it runs, `refresh()` returns `false`
  instead of queuing work. (`false` can also mean too many earlier `onDone`
  callbacks have not returned; see below.)
- A system call can stall, and no code can cancel it. A collection running
  longer than `stallTimeoutMillis` (default 10 seconds) counts as stalled
  (`collector.isStalled`), and the next `refresh()` may start **one**
  replacement beside it. There is never more than one stalled collection
  plus its replacement, and a late result never replaces a newer snapshot.
  If both stay blocked forever, refreshes keep returning `false`; nothing
  restarts collection on its own. Meanwhile `latest(maxAgeMillis:)` returns
  `nil` once the last snapshot is too old, so ad requests carry on without
  device features.
- **Freshness counts from the start of a collection**, because the battery and
  screen are read then: a collection that took 4 minutes is already 4 minutes
  old when it finishes. Age is the larger of the wall clock (which keeps
  running while the device sleeps) and uptime (which the user cannot set
  back), so sleep alone or a clock change alone cannot make a snapshot look
  younger. Both together could fool both clocks, but the device sleeps only
  with the app in the background, so:
- **When the app returns to the foreground**, the collector drops every
  earlier snapshot from `latest(maxAgeMillis:)` and starts a new collection by
  itself. Until it finishes (normally milliseconds) ad requests go out without
  device features. `collector.invalidate()` does the same drop on demand.
- `refresh(callbackQueue:onDone:)` calls `onDone` with the snapshot on
  `callbackQueue` (a background queue by default; pass `.main` for UI). The
  collector is ready for the next refresh before `onDone` runs, so a slow
  `onDone` does not keep it busy. **`onDone` must return quickly**: a blocked
  callback holds a thread of `callbackQueue` (on a serial queue, also every
  callback queued behind it). As a guard against such a bug, while 8 earlier
  callbacks have not returned, `refresh` with an `onDone` returns `false`
  (without one it still works). Never block the main thread waiting for
  `onDone`, and never wait for a collection in an ad request: read
  `latest(maxAgeMillis:)` instead.
- `Snapshot.startedAtMillis` is when the collection started (no value is older),
  `collectedAtMillis` when it finished, and `durationMillis` the time between,
  including any wait for the main thread.

### Direct calls

Call `IOSDeviceInfoProvider` yourself when you want values right now. Create
**one provider per process** and reuse it: it keeps a network path monitor
running. No method throws; `nil` means unknown.

#### Everything at once

From Swift concurrency, `await provider.getDeviceInfo()` reads the battery and
screen on the main actor and everything else on a background queue; the caller
suspends meanwhile instead of blocking its thread. It has none of the
collector's limits: each call starts its own read, cancelling the task does
not stop it, and if a system call stalls the `await` never returns. So do not
call it in a loop or make an ad request wait for it:

```swift
let provider = IOSDeviceInfoProvider()  // one per process

Task {
    let info = await provider.getDeviceInfo()
    // The same DeviceInfo as `snapshot.info` above: info.brand, info.model, ... (all 35 fields).
}
```

From GCD code, read the UIKit part on the main thread and pass it in; the
rest runs on any thread without touching the main thread:

```swift
let state = provider.readMainThreadState()  // on the main thread: battery and screen, a few UIKit reads
DispatchQueue.global(qos: .utility).async {
    let info = provider.getDeviceInfo(mainThreadState: state)
}
```

#### By parts

Each getter reads only its own value. The time fields (`epochMillis`,
`utcOffsetMinutes`, `localTime`) have no getter; they come only with all the
fields. Getters marked `@MainActor` read UIKit and must be called on the main
thread (or with `await`); the others can be called from any thread, also
concurrently, but are best called off the main thread. Example values are
from an iPhone 14 Pro.

```swift
// Static: read once, then cached for the life of the process
provider.getBrand()                // always "Apple"
provider.getManufacturer()         // always "Apple"
provider.getModel()                // model identifier, e.g. "iPhone15,2"
provider.getHardware()             // CPU core family, e.g. "everest_sawtooth"
provider.getBoard()                // board codename, shared by every unit of a model, e.g. "D73AP"
provider.getOsVersion()            // iOS version, e.g. "17.5.1"
provider.getSdkInt()               // iOS major version, e.g. 17
provider.getDeviceType()           // "handset", "tablet", "tv" or "desktop", e.g. "handset"
provider.isEmulator()              // runs in the iOS Simulator, e.g. false
provider.isLowRamDevice()          // always nil on iOS
provider.getTotalMemoryMB()        // total RAM in MB, e.g. 6144 (6 GiB)
provider.getTotalDiskCapacityMB()  // always nil on iOS

// Dynamic: read from the system on every call
provider.getAvailableMemoryMB()    // RAM free or inactive right now, in MB, e.g. 1828
provider.getFreeDiskStorageMB()    // always nil on iOS
provider.isAirplaneMode()          // always nil on iOS
provider.getAudioOutput()          // "wired", "usb", "bluetooth", "hdmi" or "builtin", e.g. "builtin"
provider.getCarrier()              // always nil on iOS
provider.getLocales()              // preferred languages, most preferred first, e.g. "en-US;es-419"
provider.getLocaleRegion()         // region of the first language, e.g. "US"
provider.getTimeZone()             // time zone ID, e.g. "America/New_York"

let network = provider.getNetworkState()  // one reading of the app's default network path
network.connectionType           // "wifi", "cellular", "ethernet", "vpn" or "none", e.g. "wifi"
network.cellularGeneration       // "2g", "3g", "4g" or "5g" on mobile data, e.g. "4g"
network.isVpn                    // default route looks like a VPN tunnel (heuristic), e.g. true
network.isMetered                // iOS considers the network expensive, e.g. false
network.isInternetValidated      // false when offline, otherwise nil on iOS

// @MainActor: on the main thread, or `await` from elsewhere
let power = provider.getPowerState()      // one reading of battery and power
power.batteryLevel               // charge from 0 to 1, e.g. 0.87
power.batteryStatus              // "charging", "discharging" or "full", e.g. "charging"
power.powerSource                // "none" (on battery), or nil when plugged in
power.isPowerSaveMode            // Low Power Mode is on, e.g. false

let screen = provider.getScreenSize()     // whole built-in screen, in the current interface orientation
screen?.widthPx                  // width in physical pixels, e.g. 1179
screen?.heightPx                 // height in physical pixels, e.g. 2556
screen?.scale                    // pixels per point, e.g. 3.0
```

The first network read right after the provider is created waits up to one
second for the monitor's first reading when called off the main thread; on
the main thread it never waits, and the network fields are then unknown.

### Unknown values

**`nil` always means unknown**: the value could not be read, failed
validation, or iOS offers no way to read it. It never stands for "no", zero or
"none"; those are real values. When serializing for a model, encode `nil` as a
missing value, not as `0` or `false` (`JSONEncoder` leaves `nil` fields out).

Which fields are cached (static) and which are re-read on every collection
(dynamic) is listed under [Fields](#fields).

## Fields

The same 35 fields as on Android fall into the same two groups:

- **Static (11 fields):** fixed for the life of the app process (they change only
  with an OS update or new hardware, which restarts the app). Read once and cached.
- **Dynamic (24 fields):** can change while the app runs. Read again on every
  collection. (`deviceType` is listed here as on Android, where it follows the
  screen configuration; on iOS it is fixed per device and cached.)

Every field can be `nil` (unknown) unless its row says "always known". A static
field that is unknown is read again on the next collection; two threads may
both read it the first time, and the first value stored is kept.

Types: Android `Long` is `Int64`, `Int` is `Int`, `Float` is `Double`; they
serialize to the same JSON numbers.

RAM sizes (`ramTotalMB`, `ramAvailableMB`) are whole megabytes, where 1 MB =
1,048,576 bytes (2^20). The byte count is rounded to the nearest megabyte, not
truncated; exactly half a megabyte rounds up. For example, 6,442,450,944 bytes
is reported as `6144`. Exact byte counts would help fingerprint a device;
megabytes keep the values useful as features without that. (`storageTotalMB`
and `storageFreeMB` keep the Android names and units but are always `nil`.)

### Static fields (read once, cached)

| Field | Type, example | What it means | iOS source |
|---|---|---|---|
| `brand` | text, `"Apple"` | The consumer brand. Always `"Apple"`. | constant |
| `manufacturer` | text, `"Apple"` | The company that made the device. Always `"Apple"`. | constant |
| `model` | text, `"iPhone15,2"`, `"iPad13,18"` | The hardware model identifier (`"iPhone15,2"` is an iPhone 14 Pro). Many people own the same model; it does not identify a device. In the simulator, the simulated model; in an iPhone/iPad app on a Mac, the Mac's model, e.g. `"Mac14,2"`. | `hw.machine` (`hw.model` on a Mac; `SIMULATOR_MODEL_IDENTIFIER` in the simulator) |
| `hardware` | text, `"everest_sawtooth"` | The CPU core family, which names the chip generation (`"everest_sawtooth"` = A16, `"coll"` = A17 Pro). A family newer than this library is reported as `"cpufamily_0x…"`, which is still a stable category. Unknown in the simulator. | `hw.cpufamily`, named as in XNU's `<mach/machine.h>` |
| `board` | text, `"D73AP"` | The board's codename. Not a device identifier. Unknown in the simulator and on a Mac. | `hw.model` |
| `osVersion` | text, `"17.5.1"`, `"18.0"` | The iOS version the user sees in Settings. | `ProcessInfo.operatingSystemVersion` |
| `sdkInt` | number, `17` | The iOS **major** version. Not an SDK build number or an Android API level, and it cannot tell 15.0 from 15.1; use `osVersion` when the minor version matters. Always known. | `operatingSystemVersion.majorVersion` |
| `isEmulator` | `true` / `false` | Whether the app runs in the iOS Simulator. Unlike on Android, this is certain, not a guess. Always known. | compile-time `targetEnvironment(simulator)` |
| `isLowRamDevice` | — | **Always unknown:** iOS has no low-RAM device class like Android Go. | — |
| `ramTotalMB` | MB, `6144` (6 GB) | Physical RAM of the device. | `ProcessInfo.physicalMemory` |
| `storageTotalMB` | — | **Always unknown on iOS.** The disk-space APIs are Apple "required reason" APIs, and none of the approved reasons covers ads, so the library does not call them. | — |

### Dynamic fields (read on every collection)

#### Device and memory

| Field | Type, example | What it means | iOS source |
|---|---|---|---|
| `deviceType` | `"handset"`, `"tablet"`, `"tv"`, `"desktop"` | What kind of device this is: an iPhone or iPod is `"handset"`, an iPad `"tablet"`. `"desktop"` is iOS-only: an iPhone/iPad app running on a Mac. Fixed for a device on iOS (an iPhone-only app on an iPad still reports `"tablet"`), so cached. Not a screen- or window-size class. | model identifier prefix |
| `ramAvailableMB` | MB, `1828` (≈1.8 GB) | RAM that is free or inactive right now. A device-wide estimate, not all reclaimable memory, not Android's `availMem`, and not how much this app may allocate. | Mach `host_statistics64`: (free + inactive pages) × page size |
| `storageFreeMB` | — | **Always unknown on iOS**, like `storageTotalMB`. | — |

#### Power

| Field | Type, example | What it means | iOS source |
|---|---|---|---|
| `batteryLevel` | number 0..1, `0.3` (= 30 %) | Battery charge. Unknown in the simulator. | `UIDevice.batteryLevel` (main thread) |
| `batteryStatus` | `"charging"`, `"discharging"`, `"full"` | What the battery is doing. iOS never reports `"not_charging"`. | `UIDevice.batteryState` (main thread) |
| `powerSource` | `"none"` | `"none"` means it runs on battery. **Unknown when plugged in**: iOS does not say whether into AC, USB or a wireless charger. `batteryStatus` `"charging"` or `"full"` tells that it is plugged in. | `UIDevice.batteryState == .unplugged` |
| `isPowerSaveMode` | `true` / `false` | Whether Low Power Mode is on. | `ProcessInfo.isLowPowerModeEnabled` |

Reading the battery turns on `UIDevice.isBatteryMonitoringEnabled`, an
app-wide switch; see [Limitations](#limitations).

#### Connectivity and audio

| Field | Type, example | What it means | iOS source |
|---|---|---|---|
| `isAirplaneMode` | — | **Always unknown:** iOS has no public API for airplane mode. | — |
| `carrier` | — | **Always unknown on iOS.** Apple deprecated `CTCarrier` with no replacement; apps built with the iOS 16.4 SDK or later (every App Store build today) get only the placeholder `"--"`. | — |
| `connectionType` | `"wifi"`, `"cellular"`, `"ethernet"`, `"vpn"`, `"none"` | The physical network type the app's **default path** uses right now: the preferred interface's type when the path uses it, otherwise the only physical type the path uses. Under a VPN, the network it runs over when iOS shows which one, else `"vpn"`. `"none"` means no usable network. **Unknown** when ambiguous, or when the path could become usable only once a connection is attempted (VPN on demand, cellular waking up), which is not "offline". Not proof that a given server is reachable. iOS never reports `"bluetooth"`. | `NWPathMonitor`: `status`, `availableInterfaces`, `usesInterfaceType` |
| `cellularGeneration` | `"2g"`, `"3g"`, `"4g"`, `"5g"` | Mobile network generation when `connectionType` is `"cellular"`. With two SIMs, only the SIM iOS uses for data counts: if its value is missing, unknown (never the other SIM's). Not a measured speed. | `CTTelephonyNetworkInfo.serviceCurrentRadioAccessTechnology[dataServiceIdentifier]` |
| `isVpn` | `true` / `false` | **A heuristic with false positives and negatives** (iOS has no VPN API): `true` when the default path's preferred interface is a tunnel (`utun*`, `ipsec*`, `ppp*`, …), `false` when it is Wi-Fi, cellular or Ethernet and the path uses that type, unknown otherwise. Traffic excluded from a split-tunnel or per-app VPN sees `false`. Do not block or score users on it as if it were certain. | `NWPath.availableInterfaces` |
| `isMetered` | `true` / `false` | Whether iOS considers the network expensive: `true` on mobile data and personal hotspots, `false` on ordinary Wi-Fi. An OS cost class, not a billing guarantee. Low Data Mode alone does **not** make a network metered (it is a data-saving preference, which the library does not report). | `NWPath.isExpensive` |
| `isInternetValidated` | `false` | `false` when there is no network (as on Android). **Otherwise unknown:** iOS does not tell apps whether it checked that a network reaches the internet. | `NWPath.status` |
| `audioOutput` | `"wired"`, `"usb"`, `"bluetooth"`, `"hdmi"`, `"builtin"` | Where sound would play: wired headphones, a USB audio device, a Bluetooth device (AirPods, speaker, car), HDMI or DisplayPort, or the device's own speaker or earpiece. AirPlay, CarPlay and line out are not classified (unknown). | `AVAudioSession.currentRoute.outputs` |

#### Language and time

| Field | Type, example | What it means | iOS source |
|---|---|---|---|
| `locales` | text, `"en-US;es-419"` | The user's preferred languages, most preferred first, as standard language tags separated by `;`. These are the languages from Settings → General → Language & Region, **except that a language the user picked for this app alone (Settings → the app → Language) comes first**. iOS has no documented API for the system-wide list only. | `Locale.preferredLanguages` |
| `localeRegion` | text, `"US"`, `"419"` | The region part of the first language (`"419"` = Latin America). iOS usually adds the user's Region setting to the first language (`"en-BY"`). A language preference, not where the device is, the SIM country or the billing country; unknown if the language has no region. | first preferred language |
| `timezone` | text, `"America/New_York"` | The device's time zone setting, even if the app overrides its own default time zone. | `NSTimeZone.system` |
| `epochMillis` | number, `1791329890060` | When the snapshot was taken: milliseconds since 1 January 1970 UTC. Use it to join with other events. Always known. | device clock |
| `utcOffsetMinutes` | number, `-240` | How far the device's local time is ahead of UTC (positive) or behind it (negative) at that moment, daylight saving included (`-240` = UTC−4, New York in summer). | time zone at `epochMillis` |
| `localTime` | text, `"2026-10-06 19:38:10"` | The same moment on the user's local clock (always Gregorian, 24-hour), e.g. to tell night from day. Always known. | `epochMillis` in the device time zone |

#### Screen

| Field | Type, example | What it means | iOS source |
|---|---|---|---|
| `screenWidthPx` | number, `1179` | Width of the whole built-in screen in physical pixels, including the status bar and home indicator areas, in the app's current interface orientation (width and height swap when the interface rotates). Not reduced by iPad Split View or Stage Manager, and not an ad view's size. | `UIScreen.main.nativeBounds`, turned to the orientation of `bounds` (main thread) |
| `screenHeightPx` | number, `2556` | Height of the whole screen in physical pixels, likewise. | likewise |
| `screenScale` | number, `3.0` | Physical pixels per point. Usually 2 or 3; differs on models whose screen is scaled (e.g. `2.61` on the iPhone 8 Plus) and with Display Zoom. | `UIScreen.main.nativeScale` |

These fields are contextual model inputs. Do not hash or combine them into a
device or user identifier.

## Limitations

These come from how iOS works and apply on top of the field-by-field
[differences from Android](#differences-from-android):

- **UIKit values need the main thread.** UIKit allows reading the battery and
  the screen only there, so `readMainThreadState()`, `getPowerState()` and
  `getScreenSize()` are `@MainActor`. The library never makes another thread
  wait for the main thread. If the main thread is blocked, a collection starts
  only once it is free; after `stallTimeoutMillis` one replacement may be
  queued, and `latest(maxAgeMillis:)` turns `nil` when the snapshot gets old.
- **System calls cannot be cancelled.** A provider method that stalls inside
  the OS stalls its caller; Swift cannot interrupt it, and `try`/`catch` does
  not apply (no method throws). The collector bounds the damage as described
  under [Background collector](#background-collector-recommended).
- **No direct call belongs on the main thread** except the `@MainActor` ones:
  the others read system services synchronously.
- **The screen fields use `UIScreen.main`**, which Apple deprecated in iOS 16
  in favour of the screen of a window (`window.windowScene.screen`). It still
  works on every iOS version this library supports, and it is the only way to
  read the built-in screen without a window, the counterpart of Android's
  default display. If a future iOS removes it, the library will have to take
  a window from the app again. With an external display connected to an iPad,
  the fields still describe the built-in screen.
- **The screen orientation follows the app's interface, not the device.**
  Width and height swap when the app's interface rotates. An app locked to
  portrait keeps reporting portrait sizes while the device lies in landscape.
- **The screen fields describe the whole screen, not the app's window.** iPad
  Split View, Slide Over and Stage Manager do not change them.
- **Reading the battery turns on `UIDevice.isBatteryMonitoringEnabled`** for
  the whole app (iOS reports no battery values without it). If other code in
  the app turns it off, the library turns it on again at its next battery read.
- **The network fields need a moment after start.** The provider starts a
  network path monitor when it is created; the first collection waits up to one
  second for its first reading (never on the main thread), and the network
  fields are unknown if none arrives in time.
- **The network fields describe the default path**, the route a new
  connection to an ordinary internet host would take. They do not say which
  network a particular connection uses or whether a server is reachable.
- **The simulator has no battery, SIM or real hardware**, so the battery
  fields, `cellularGeneration`, `hardware` and `board` are unknown there.
  Check those on a device.
- **Deprecated Apple APIs.** `UIScreen.main` is deprecated (still working on
  every supported iOS); see above. The library no longer uses `CTCarrier`.

## Differences from Android

**Fields iOS cannot provide (always `nil`):**

| Field | Why |
|---|---|
| `isLowRamDevice` | iOS has no low-RAM device class. (The model identifier tells the device's RAM tier anyway.) |
| `isAirplaneMode` | No public API. Private APIs would get the app rejected. |
| `storageTotalMB`, `storageFreeMB` | Apple "required reason" APIs with no approved reason for ads; not read. |
| `carrier` | `CTCarrier` is deprecated and returns only `"--"` in apps built with current SDKs. |

**Fields iOS provides only partly:**

| Field | What is missing on iOS |
|---|---|
| `powerSource` | Only `"none"`; unknown when plugged in, since iOS does not tell the charger type. |
| `batteryStatus` | Never `"not_charging"`. |
| `isInternetValidated` | Only `false` (no network); otherwise unknown. |
| `connectionType` | Never `"bluetooth"`. |
| `isVpn` | A naming heuristic instead of an OS flag; unknown without evidence. |
| `isMetered` | iOS's "expensive" class (`isExpensive`) instead of Android's `NOT_METERED` capability. |

**Fields with an iOS-specific meaning:**

| Field | On Android | On iOS |
|---|---|---|
| `model` | Marketing-ish model name, e.g. `"SM-A245F"` | Model identifier, e.g. `"iPhone15,2"`; no lookup table, so it never goes stale |
| `hardware` | Hardware platform, e.g. `"qcom"` | CPU core family, e.g. `"everest_sawtooth"` |
| `board` | Board codename | Board codename from `hw.model`, e.g. `"D73AP"` |
| `sdkInt` | API level, e.g. `36` | iOS major version, e.g. `17` |
| `deviceType` | Follows the screen configuration | Fixed per device; adds `"desktop"` for iPhone/iPad apps on a Mac |
| `locales`, `localeRegion` | System locales; a per-app language does not change them | Preferred languages; a per-app language comes first |
| `connectionType` | Transport of the active network | Physical type of the default path; `"vpn"` when a VPN's transport is unknown |
| `screenScale` | Pixels per dp (`DisplayMetrics.density`) | Pixels per point (`UIScreen.nativeScale`) |

**API differences** (the field names are identical; the Swift API follows
Swift conventions):

| Android | iOS |
|---|---|
| `AndroidDeviceInfoProvider(context)` | `IOSDeviceInfoProvider()` |
| `provider.getDeviceInfo()` | `await provider.getDeviceInfo()`, or `getDeviceInfo(mainThreadState:)` with `readMainThreadState()` from the main thread |
| `provider.getPowerState()` | `provider.getPowerState()` — `@MainActor` |
| `provider.getScreenSize()` | `provider.getScreenSize()` — `@MainActor` |
| `DeviceInfoCollector.Snapshot` | `DeviceInfoCollector.Snapshot` (same fields plus `startedAtMillis`; `durationMillis` includes the wait for the main thread) |
| `collector.refresh(onDone)` | `collector.refresh(callbackQueue:onDone:)` |
| `collector.latest()` | `collector.latest()`, plus `latest(maxAgeMillis:)`, `invalidate()` and `isStalled` |

## Tests

`swift test` (any platform) runs:

- Rule tests: battery level, status and power source, audio output priority,
  network state from a path (offline, on-demand paths, preferred interface,
  VPN transport only with evidence, no "not a VPN" claim without evidence, ambiguous paths, Low Data Mode not
  metered, tunnel heuristic), data-SIM selection (never another SIM's value),
  radio generation, locale tags and region, UTC offset with daylight saving,
  local time, OS version, device type, CPU family names, bounded sysctl string
  decoding, byte and screen size validation.
- Collector tests: battery and screen read on the main thread and the rest in
  the background (also when `refresh` is called from a background thread and
  through `await getDeviceInfo()`), one collection at a time, refresh accepted
  from inside `onDone`, a hanging `onDone` not stopping later collections,
  `onDone` on the requested queue, a bound on callbacks that never return, a
  stalled collection allowing exactly one replacement whose newer result is
  kept, extreme stall timeouts clamped instead of crashing, and snapshot age
  counted from the collection's start, robust to a clock set back, to sleep
  and to both together (with an injected clock); invalidation and the
  automatic collection on return to the foreground; JSON keys.
- Cache tests: first known value cached, unknown read again, overlapping
  first reads keep the first stored value, also when the late read fails.

The iOS provider itself talks only to the system; check it on devices with the
sample app.

## Developing on Linux

Apple's iOS SDK is licensed only for Apple-branded computers and is not
available for Linux, so the iOS code cannot be compiled for iOS on Linux. Two
checks still run on Linux, with the official Swift Docker image (nothing to
install besides Docker):

```sh
# Unit tests (the platform-independent rules and the collector)
docker run --rm -v "$PWD":/src -w /src swift:6.1-jammy swift test --scratch-path /tmp/build

# Typecheck the iOS-only sources against signature stubs of UIKit, Network, CoreTelephony and AVFoundation
docker run --rm -v "$PWD":/src -w /src swift:6.1-jammy Tools/linux-typecheck/typecheck.sh

# Check that no known spelling of an Apple "required reason" API crept into the library (plain bash, no Docker)
Tools/check-required-reason-apis.sh
```

The typecheck catches Swift errors in the library (types, optionals,
main-actor isolation), not differences from the real SDK: always build on a
Mac (or the GitHub workflow) before release.

## References

- [UIDevice](https://developer.apple.com/documentation/uikit/uidevice) — battery
- [NWPathMonitor](https://developer.apple.com/documentation/network/nwpathmonitor) and [NWPath](https://developer.apple.com/documentation/network/nwpath)
- [CTTelephonyNetworkInfo](https://developer.apple.com/documentation/coretelephony/cttelephonynetworkinfo)
- [AVAudioSession.currentRoute](https://developer.apple.com/documentation/avfaudio/avaudiosession/currentroute)
- [Required reason APIs](https://developer.apple.com/documentation/bundleresources/privacy-manifest-files/describing-use-of-required-reason-api)
- [Adding a privacy manifest to an SDK](https://developer.apple.com/documentation/bundleresources/adding-a-privacy-manifest-to-your-app-or-third-party-sdk)
- [Apple: CTCarrier returns static values for apps built with the iOS 16.4 SDK](https://developer.apple.com/forums/thread/714876?answerId=752973022)
- [XNU `<mach/machine.h>`](https://github.com/apple-oss-distributions/xnu/blob/main/osfmk/mach/machine.h) — CPU family values
- [Apple Developer Forums: detecting a VPN with NWPathMonitor](https://developer.apple.com/forums/thread/671678)
- [XcodeGen](https://github.com/yonaskolb/XcodeGen)

## License

Licensed under the [Apache License, Version 2.0](LICENSE). You may use, modify
and distribute it freely, including in commercial apps.
