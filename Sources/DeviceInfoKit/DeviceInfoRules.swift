import Foundation

// Pure rules, kept framework-free (no UIKit, Network or CoreTelephony) so they are unit-tested on any platform.

/// UIKit's battery level (0..1, or -1 when unknown) rounded to whole percents; nil outside 0..1.
func batteryLevel(_ level: Float) -> Double? {
    guard level.isFinite, level >= 0, level <= 1 else { return nil }
    return (Double(level) * 100).rounded() / 100
}

/// UIKit's battery state, independent of UIKit so it can be tested.
enum BatteryState {
    case unknown, unplugged, charging, full
}

/// "discharging", "charging" or "full"; nil when unknown. iOS has no "not charging" state.
func batteryStatus(_ state: BatteryState) -> String? {
    switch state {
    case .unplugged: return "discharging"
    case .charging: return "charging"
    case .full: return "full"
    case .unknown: return nil
    }
}

/// "none" on battery; nil when plugged in (iOS does not say into what) or unknown.
func powerSource(_ state: BatteryState) -> String? {
    state == .unplugged ? "none" : nil
}

/// The kind of an audio output port, independent of AVFoundation so it can be tested.
enum AudioPortKind {
    case wired, usb, bluetooth, hdmi, builtin, other
}

/**
 * Where audio would play, from the current route's output ports: a wired, USB, Bluetooth or
 * HDMI device wins over the built-in speaker, in that order. Nil if nothing is recognized.
 */
func audioOutput(_ ports: [AudioPortKind]) -> String? {
    if ports.contains(.wired) { return "wired" }
    if ports.contains(.usb) { return "usb" }
    if ports.contains(.bluetooth) { return "bluetooth" }
    if ports.contains(.hdmi) { return "hdmi" }
    if ports.contains(.builtin) { return "builtin" }
    return nil
}

/// The kind of a network interface, independent of the Network framework so it can be tested.
enum InterfaceKind: Hashable {
    case wifi, cellular, wiredEthernet, loopback, other
}

/// One interface of a network path.
struct InterfaceReading: Equatable {
    var name: String
    var kind: InterfaceKind
}

/// `NWPath.Status`, independent of the Network framework so it can be tested.
enum PathStatus {
    /// The path can be used.
    case satisfied
    /// No usable network.
    case unsatisfied
    /// Not usable now, but may become usable once a connection is attempted (e.g. VPN on demand, cellular waking up).
    case requiresConnection
}

/// One reading of a network path, independent of the Network framework so it can be tested.
struct PathReading {
    var status: PathStatus
    /// `NWPath.availableInterfaces`, most preferred first.
    var interfaces: [InterfaceReading]
    /// The interface kinds for which `NWPath.usesInterfaceType` is true: the path may send traffic over them.
    var usedKinds: Set<InterfaceKind>
    var isExpensive: Bool
}

/// Name prefixes of tunnel interfaces that VPNs create (utun is used by NetworkExtension VPNs, including WireGuard).
private let tunnelPrefixes = ["utun", "ipsec", "ppp", "tap", "tun", "wg"]

/// Whether the interface looks like a VPN tunnel. iOS has no API for this; it is a naming heuristic.
func isTunnel(_ interface: InterfaceReading) -> Bool {
    interface.kind == .other && tunnelPrefixes.contains { interface.name.hasPrefix($0) }
}

/// Connection type of a physical interface; nil for loopback and unrecognized ones.
func connectionType(_ kind: InterfaceKind) -> String? {
    switch kind {
    case .wifi: return "wifi"
    case .cellular: return "cellular"
    case .wiredEthernet: return "ethernet"
    case .loopback, .other: return nil
    }
}

private let physicalKinds: [InterfaceKind] = [.wifi, .cellular, .wiredEthernet]

/**
 * The network state of the app's default path. Every claim needs evidence from the path; anything
 * ambiguous stays unknown:
 * - Only `.unsatisfied` is "none". `.requiresConnection` may become usable, so it is unknown.
 * - `isVpn` is a heuristic, never proof either way: true when the preferred interface is a
 *   tunnel-named virtual interface, false when it is a physical one that the path also uses,
 *   unknown otherwise.
 * - `connectionType` is a physical type the path uses (`NWPath.usesInterfaceType`): the preferred
 *   interface's when the path uses it, else the only physical type the path uses. Under a VPN whose
 *   underlying network cannot be told that way, "vpn". Unknown when ambiguous.
 * - `isMetered` is `NWPath.isExpensive` only; Low Data Mode is a user preference, not a cost.
 * [radioGeneration] is asked only on mobile data.
 */
func networkState(_ path: PathReading, radioGeneration: () -> String?) -> NetworkState {
    switch path.status {
    case .unsatisfied: return .noNetwork
    case .requiresConnection: return .unknown
    case .satisfied: break
    }
    guard let preferred = path.interfaces.first else { return .unknown }

    let isVpn: Bool?
    if isTunnel(preferred) {
        isVpn = true
    } else if physicalKinds.contains(preferred.kind) && path.usedKinds.contains(preferred.kind) {
        isVpn = false
    } else {
        isVpn = nil
    }

    let usedPhysical = physicalKinds.filter { path.usedKinds.contains($0) }
    let type: String?
    if physicalKinds.contains(preferred.kind) && path.usedKinds.contains(preferred.kind) {
        type = connectionType(preferred.kind)
    } else if usedPhysical.count == 1 {
        type = connectionType(usedPhysical[0])
    } else if isVpn == true {
        type = "vpn"
    } else {
        type = nil
    }

    return NetworkState(
        connectionType: type,
        cellularGeneration: type == "cellular" ? radioGeneration() : nil,
        isVpn: isVpn,
        isMetered: path.isExpensive,
        // iOS does not say whether it checked that the network reaches the internet.
        isInternetValidated: nil
    )
}

/**
 * The value that belongs to the SIM used for mobile data, from a per-service dictionary of
 * `CTTelephonyNetworkInfo`. When iOS names that SIM, only its own entry counts: a missing entry is
 * unknown, never another SIM's value. When iOS names none, the value of the only SIM, if there is
 * exactly one.
 */
func dataServiceValue<T>(_ values: [String: T], selected: String?) -> T? {
    if let selected { return values[selected] }
    return values.count == 1 ? values.first?.value : nil
}

/// Radio generation from a `CTRadioAccessTechnology…` constant; nil when unknown.
func cellularGeneration(_ radioAccessTechnology: String) -> String? {
    switch radioAccessTechnology {
    case "CTRadioAccessTechnologyGPRS",
         "CTRadioAccessTechnologyEdge",
         "CTRadioAccessTechnologyCDMA1x":
        return "2g"
    case "CTRadioAccessTechnologyWCDMA",
         "CTRadioAccessTechnologyHSDPA",
         "CTRadioAccessTechnologyHSUPA",
         "CTRadioAccessTechnologyCDMAEVDORev0",
         "CTRadioAccessTechnologyCDMAEVDORevA",
         "CTRadioAccessTechnologyCDMAEVDORevB",
         "CTRadioAccessTechnologyeHRPD":
        return "3g"
    case "CTRadioAccessTechnologyLTE":
        return "4g"
    case "CTRadioAccessTechnologyNRNSA",
         "CTRadioAccessTechnologyNR":
        return "5g"
    default:
        return nil
    }
}

/// BCP 47 tags in preference order ("_" normalized to "-"), without duplicates, joined by ";"; nil if none is usable.
func localeTags(_ languages: [String]) -> String? {
    var seen = Set<String>()
    let tags = languages
        .map { $0.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: "_", with: "-") }
        .filter { !$0.isEmpty && $0.lowercased() != "und" && seen.insert($0).inserted }
    return tags.isEmpty ? nil : tags.joined(separator: ";")
}

/**
 * The region subtag of a BCP 47 tag (ISO 3166 code or UN M.49 number, e.g. "419"), uppercased;
 * nil if it has none. "zh-Hans-CN" has region "CN"; "sr-Latn" has none.
 */
func localeRegion(_ tag: String?) -> String? {
    guard let tag else { return nil }
    let subtags = tag.replacingOccurrences(of: "_", with: "-").split(separator: "-").dropFirst()
    for subtag in subtags {
        if subtag.count == 1 { return nil } // an extension ("-u-…", "-x-…") starts: no region came before it
        let isAlpha = subtag.allSatisfy { $0.isASCII && $0.isLetter }
        let isDigit = subtag.allSatisfy { $0.isASCII && $0.isNumber }
        if subtag.count == 2 && isAlpha { return subtag.uppercased() }
        if subtag.count == 3 && isDigit { return String(subtag) }
        if subtag.count == 4 && isAlpha { continue } // a script, e.g. "Hans"; the region may follow
        if subtag.count == 3 && isAlpha { continue } // an extended language subtag, e.g. "yue"
        return nil // a variant: regions come before variants
    }
    return nil
}

/// Offset of `zone` from UTC at `epochMillis`, in minutes (daylight saving included).
func utcOffsetMinutes(_ zone: TimeZone, epochMillis: Int64) -> Int {
    zone.secondsFromGMT(for: Date(timeIntervalSince1970: Double(epochMillis) / 1000)) / 60
}

/// `epochMillis` in `zone` as "yyyy-MM-dd HH:mm:ss" on the Gregorian calendar, whatever the user's calendar is.
/// Built from calendar components rather than a `DateFormatter`, which is costly to create.
func localTime(epochMillis: Int64, zone: TimeZone) -> String {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = zone
    let date = Date(timeIntervalSince1970: (Double(epochMillis) / 1000).rounded(.down))
    let c = calendar.dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
    func pad(_ value: Int?, _ width: Int) -> String {
        let text = String(value ?? 0)
        return String(repeating: "0", count: max(0, width - text.count)) + text
    }
    return "\(pad(c.year, 4))-\(pad(c.month, 2))-\(pad(c.day, 2)) \(pad(c.hour, 2)):\(pad(c.minute, 2)):\(pad(c.second, 2))"
}

/// "17.5.1", or "18.0" when the patch version is 0, as iOS Settings shows it.
func osVersionString(major: Int, minor: Int, patch: Int) -> String? {
    guard major > 0, minor >= 0, patch >= 0 else { return nil }
    return patch > 0 ? "\(major).\(minor).\(patch)" : "\(major).\(minor)"
}

/// Device type from the model identifier, e.g. "iPhone15,2" -> "handset"; nil if not recognized.
func deviceType(modelIdentifier: String?, isAppOnMac: Bool) -> String? {
    if isAppOnMac { return "desktop" }
    guard let model = modelIdentifier else { return nil }
    if model.hasPrefix("iPhone") || model.hasPrefix("iPod") { return "handset" }
    if model.hasPrefix("iPad") { return "tablet" }
    if model.hasPrefix("AppleTV") { return "tv" }
    return nil
}

/// A sysctl or system string, or nil when blank.
func knownValue(_ value: String?) -> String? {
    guard let value, !value.trimmingCharacters(in: .whitespaces).isEmpty else { return nil }
    return value
}

/// Longest sysctl string accepted; model and board names are a few dozen bytes.
let maxSysctlStringBytes = 256

/**
 * A sysctl string from the bytes the kernel wrote (`count` of them): the UTF-8 text before the first
 * NUL. Nil when there is no NUL within those bytes, the size is implausible, or the text is not UTF-8,
 * so nothing ever reads past the buffer.
 */
func decodeSysctlString(_ bytes: [UInt8], count: Int) -> String? {
    guard count > 0, count <= bytes.count, count <= maxSysctlStringBytes,
          let end = bytes[..<count].firstIndex(of: 0) else { return nil }
    return String(bytes: bytes[..<end], encoding: .utf8)
}

/// `hw.cpufamily` values from XNU's `<mach/machine.h>`, with the chips they appear in.
private let cpuFamilies: [UInt32: String] = [
    0x37a0_9642: "cyclone", // A7
    0x2c91_a47e: "typhoon", // A8
    0x92fb_37c8: "twister", // A9
    0x67ce_ee93: "hurricane", // A10
    0xe81e_7ef6: "monsoon_mistral", // A11
    0x07d3_4b9f: "vortex_tempest", // A12
    0x4625_04d2: "lightning_thunder", // A13
    0x1b58_8bb3: "firestorm_icestorm", // A14, M1
    0xda33_d83d: "blizzard_avalanche", // A15, M2
    0x8765_edea: "everest_sawtooth", // A16
    0xfa33_415e: "ibiza", // M3
    0x7201_5832: "palma", // M3 Max
    0x2876_f5b5: "coll", // A17 Pro
    0x5f4d_ea93: "lobos", // M3 Pro
    0x6f51_29ac: "donan", // M4
    0x17d5_b93a: "brava" // M4 Pro, M4 Max
]

/// The CPU family name, or "cpufamily_0x…" for a newer family; nil when the value is unknown (0).
func cpuFamilyName(_ family: UInt32) -> String? {
    guard family != 0 else { return nil }
    if let name = cpuFamilies[family] { return name }
    let hex = String(family, radix: 16)
    return "cpufamily_0x" + String(repeating: "0", count: max(0, 8 - hex.count)) + hex
}

func positiveOrNil(_ value: Int64?) -> Int64? {
    guard let value, value > 0 else { return nil }
    return value
}

/// A byte count that lies within a known positive total, or nil.
func withinTotal(_ value: Int64?, total: Int64?) -> Int64? {
    guard let value, let total, total > 0, value >= 0, value <= total else { return nil }
    return value
}

private let bytesPerMegabyte: Int64 = 1_048_576

/**
 * Bytes as whole megabytes (1 MB = 1,048,576 bytes), rounded to the nearest one with halves up, so exact
 * sizes cannot help fingerprint a device, e.g. 6442450944 bytes is 6144 MB.
 */
func roundedMegabytes(_ bytes: Int64) -> Int64 {
    let (sum, overflow) = bytes.addingReportingOverflow(bytesPerMegabyte / 2)
    return (overflow ? Int64.max : sum) / bytesPerMegabyte
}

/**
 * Screen size from the screen's physical pixels (`UIScreen.nativeBounds`, always portrait) turned to
 * the interface orientation, and its pixels per point. Nil unless every input is positive and finite.
 */
func screenSizeOf(nativeWidthPx: Double, nativeHeightPx: Double, isLandscape: Bool, scale: Double) -> ScreenSize? {
    guard nativeWidthPx.isFinite, nativeHeightPx.isFinite, scale.isFinite,
          nativeWidthPx > 0, nativeHeightPx > 0, scale > 0 else { return nil }
    let shortSide = min(nativeWidthPx, nativeHeightPx).rounded()
    let longSide = max(nativeWidthPx, nativeHeightPx).rounded()
    guard shortSide >= 1, longSide < Double(Int32.max) else { return nil }
    return isLandscape
        ? ScreenSize(widthPx: Int(longSide), heightPx: Int(shortSide), scale: scale)
        : ScreenSize(widthPx: Int(shortSide), heightPx: Int(longSide), scale: scale)
}
