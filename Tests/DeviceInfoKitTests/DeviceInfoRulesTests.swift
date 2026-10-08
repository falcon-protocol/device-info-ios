import Foundation
import XCTest
@testable import DeviceInfoKit

final class DeviceInfoRulesTests: XCTestCase {
    // MARK: Battery

    func testBatteryLevelRoundsToWholePercents() {
        XCTAssertEqual(batteryLevel(0.3), 0.3)
        XCTAssertEqual(batteryLevel(0.27000001), 0.27)
        XCTAssertEqual(batteryLevel(0), 0)
        XCTAssertEqual(batteryLevel(1), 1)
    }

    func testBatteryLevelRejectsUnknownAndNonsense() {
        XCTAssertNil(batteryLevel(-1)) // UIKit's "unknown"
        XCTAssertNil(batteryLevel(1.5))
        XCTAssertNil(batteryLevel(.nan))
        XCTAssertNil(batteryLevel(.infinity))
    }

    func testBatteryStatusAndPowerSource() {
        XCTAssertEqual(batteryStatus(.unplugged), "discharging")
        XCTAssertEqual(batteryStatus(.charging), "charging")
        XCTAssertEqual(batteryStatus(.full), "full")
        XCTAssertNil(batteryStatus(.unknown))

        XCTAssertEqual(powerSource(.unplugged), "none")
        XCTAssertNil(powerSource(.charging))
        XCTAssertNil(powerSource(.full))
        XCTAssertNil(powerSource(.unknown))
    }

    // MARK: Audio

    func testAudioOutputPriority() {
        XCTAssertEqual(audioOutput([.builtin, .bluetooth, .wired]), "wired")
        XCTAssertEqual(audioOutput([.builtin, .bluetooth, .usb]), "usb")
        XCTAssertEqual(audioOutput([.hdmi, .bluetooth]), "bluetooth")
        XCTAssertEqual(audioOutput([.builtin, .hdmi]), "hdmi")
        XCTAssertEqual(audioOutput([.builtin]), "builtin")
        XCTAssertNil(audioOutput([.other]))
        XCTAssertNil(audioOutput([]))
    }

    // MARK: Network

    private let wifi = InterfaceReading(name: "en0", kind: .wifi)
    private let cellular = InterfaceReading(name: "pdp_ip0", kind: .cellular)
    private let ethernet = InterfaceReading(name: "en2", kind: .wiredEthernet)
    private let tunnel = InterfaceReading(name: "utun4", kind: .other)

    /// A path; by default it uses exactly the kinds of its interfaces.
    private func path(
        _ interfaces: [InterfaceReading], status: PathStatus = .satisfied, uses: Set<InterfaceKind>? = nil,
        expensive: Bool = false
    ) -> PathReading {
        PathReading(
            status: status, interfaces: interfaces, usedKinds: uses ?? Set(interfaces.map(\.kind)), isExpensive: expensive
        )
    }

    func testUnsatisfiedPathIsNoNetwork() {
        let state = networkState(path([wifi], status: .unsatisfied)) { XCTFail("radio asked offline"); return nil }
        XCTAssertEqual(state, NetworkState(
            connectionType: "none", cellularGeneration: nil, isVpn: false, isMetered: nil, isInternetValidated: false
        ))
    }

    func testPathThatRequiresAConnectionIsUnknownNotOffline() {
        XCTAssertEqual(networkState(path([wifi], status: .requiresConnection)) { nil }, .unknown)
    }

    func testSatisfiedPathWithoutInterfacesIsUnknown() {
        XCTAssertEqual(networkState(path([])) { nil }, .unknown)
    }

    func testPreferredInterfaceGivesTheType() {
        XCTAssertEqual(networkState(path([wifi, cellular], uses: [.wifi])) { "5g" }, NetworkState(
            connectionType: "wifi", cellularGeneration: nil, isVpn: false, isMetered: false, isInternetValidated: nil
        ))
        XCTAssertEqual(networkState(path([cellular, wifi], uses: [.cellular], expensive: true)) { "5g" }, NetworkState(
            connectionType: "cellular", cellularGeneration: "5g", isVpn: false, isMetered: true, isInternetValidated: nil
        ))
        XCTAssertEqual(networkState(path([ethernet])) { nil }.connectionType, "ethernet")
        XCTAssertNil(networkState(path([InterfaceReading(name: "lo0", kind: .loopback)])) { nil }.connectionType)
    }

    func testLowDataModeAloneIsNotMetered() {
        // isConstrained (Low Data Mode) is no longer an input: only isExpensive makes a path metered.
        XCTAssertEqual(networkState(path([wifi])) { nil }.isMetered, false)
        XCTAssertEqual(networkState(path([wifi], expensive: true)) { nil }.isMetered, true)
    }

    func testVpnTransportComesFromTheTypesThePathUses() {
        let overWifi = networkState(path([tunnel, wifi, cellular], uses: [.other, .wifi])) { "4g" }
        XCTAssertEqual(overWifi.connectionType, "wifi")
        XCTAssertEqual(overWifi.isVpn, true)
        XCTAssertNil(overWifi.cellularGeneration)
        XCTAssertNil(overWifi.isInternetValidated)

        let overCellular = networkState(path([tunnel, cellular], uses: [.other, .cellular], expensive: true)) { "4g" }
        XCTAssertEqual(overCellular.connectionType, "cellular")
        XCTAssertEqual(overCellular.cellularGeneration, "4g")
        XCTAssertEqual(overCellular.isMetered, true)
    }

    func testVpnWithoutEvidenceOfItsTransportIsVpn() {
        // Wi-Fi and cellular are available, but the path does not say it uses either:
        // the first available physical interface is not taken as the VPN's transport.
        XCTAssertEqual(networkState(path([tunnel, wifi, cellular], uses: [.other])) { "4g" }.connectionType, "vpn")
        XCTAssertEqual(networkState(path([tunnel])) { nil }.connectionType, "vpn")
        // The path uses both: ambiguous.
        XCTAssertEqual(networkState(path([tunnel, wifi, cellular], uses: [.other, .wifi, .cellular])) { nil }.connectionType, "vpn")
    }

    func testAmbiguousPathsStayUnknown() {
        let bridge = InterfaceReading(name: "bridge100", kind: .other)
        let state = networkState(path([bridge, wifi, cellular], uses: [.other, .wifi, .cellular])) { "4g" }
        XCTAssertNil(state.connectionType)
        XCTAssertNil(state.isVpn)
        XCTAssertNil(state.cellularGeneration)
        // An unrecognized virtual interface over one physical type: the type is known, VPN is not.
        let overWifi = networkState(path([bridge, wifi], uses: [.other, .wifi])) { nil }
        XCTAssertEqual(overWifi.connectionType, "wifi")
        XCTAssertNil(overWifi.isVpn)
    }

    func testTunnelHeuristic() {
        for name in ["utun0", "utun12", "ipsec0", "ppp0", "tap1", "tun0", "wg0"] {
            XCTAssertTrue(isTunnel(InterfaceReading(name: name, kind: .other)), name)
        }
        XCTAssertFalse(isTunnel(InterfaceReading(name: "utun0", kind: .wifi)))
        XCTAssertFalse(isTunnel(InterfaceReading(name: "bridge100", kind: .other)))
        // A tunnel that is not the preferred interface does not carry the default path's traffic.
        XCTAssertEqual(networkState(path([wifi, tunnel])) { nil }.isVpn, false)
        // A preferred physical interface that the path does not use is no evidence against a VPN.
        let unused = networkState(path([wifi, tunnel], uses: [.other])) { nil }
        XCTAssertNil(unused.isVpn)
        XCTAssertNil(unused.connectionType)
    }

    func testDataServiceValueNeverTakesAnotherSim() {
        // The selected SIM has a value: that one.
        XCTAssertEqual(dataServiceValue(["A": "LTE", "B": "NR"], selected: "B"), "NR")
        // The selected SIM has no entry (e.g. just switched or removed): unknown, not SIM A's value.
        XCTAssertNil(dataServiceValue(["A": "LTE"], selected: "B"))
        // No SIM selected: only an unambiguous single SIM counts.
        XCTAssertEqual(dataServiceValue(["A": "LTE"], selected: nil), "LTE")
        XCTAssertNil(dataServiceValue(["A": "LTE", "B": "LTE"], selected: nil))
        XCTAssertNil(dataServiceValue([String: String](), selected: nil))
    }

    func testCellularGeneration() {
        XCTAssertEqual(cellularGeneration("CTRadioAccessTechnologyEdge"), "2g")
        XCTAssertEqual(cellularGeneration("CTRadioAccessTechnologyGPRS"), "2g")
        XCTAssertEqual(cellularGeneration("CTRadioAccessTechnologyCDMA1x"), "2g")
        XCTAssertEqual(cellularGeneration("CTRadioAccessTechnologyWCDMA"), "3g")
        XCTAssertEqual(cellularGeneration("CTRadioAccessTechnologyHSDPA"), "3g")
        XCTAssertEqual(cellularGeneration("CTRadioAccessTechnologyeHRPD"), "3g")
        XCTAssertEqual(cellularGeneration("CTRadioAccessTechnologyLTE"), "4g")
        XCTAssertEqual(cellularGeneration("CTRadioAccessTechnologyNRNSA"), "5g")
        XCTAssertEqual(cellularGeneration("CTRadioAccessTechnologyNR"), "5g")
        XCTAssertNil(cellularGeneration("CTRadioAccessTechnologySomethingNew"))
    }

    // MARK: Locale and time

    func testLocaleTags() {
        XCTAssertEqual(localeTags(["en-US", "es-419", "en-US", "zh_Hans_CN"]), "en-US;es-419;zh-Hans-CN")
        XCTAssertNil(localeTags([]))
        XCTAssertNil(localeTags(["", "und"]))
    }

    func testLocaleRegion() {
        XCTAssertEqual(localeRegion("en-US"), "US")
        XCTAssertEqual(localeRegion("es-419"), "419")
        XCTAssertEqual(localeRegion("zh-Hans-CN"), "CN")
        XCTAssertEqual(localeRegion("en_gb"), "GB")
        XCTAssertNil(localeRegion("en"))
        XCTAssertNil(localeRegion("sr-Latn"))
        XCTAssertNil(localeRegion("de-u-co-phonebk"))
        XCTAssertNil(localeRegion(nil))
    }

    func testUtcOffsetIncludesDaylightSaving() {
        let berlin = TimeZone(identifier: "Europe/Berlin")!
        XCTAssertEqual(utcOffsetMinutes(berlin, epochMillis: 1_751_328_000_000), 120) // 2025-07-01, summer time
        XCTAssertEqual(utcOffsetMinutes(berlin, epochMillis: 1_735_689_600_000), 60) // 2025-01-01
        XCTAssertEqual(utcOffsetMinutes(TimeZone(identifier: "Asia/Kolkata")!, epochMillis: 0), 330)
    }

    func testLocalTime() {
        let minsk = TimeZone(identifier: "Europe/Minsk")!
        XCTAssertEqual(localTime(epochMillis: 1_791_329_890_060, zone: minsk), "2026-10-07 02:38:10")
        let newYork = TimeZone(identifier: "America/New_York")!
        XCTAssertEqual(localTime(epochMillis: 1_751_328_000_999, zone: newYork), "2025-06-30 20:00:00")
        XCTAssertEqual(localTime(epochMillis: 0, zone: TimeZone(identifier: "UTC")!), "1970-01-01 00:00:00")
    }

    // MARK: Device

    func testOsVersion() {
        XCTAssertEqual(osVersionString(major: 17, minor: 5, patch: 1), "17.5.1")
        XCTAssertEqual(osVersionString(major: 18, minor: 0, patch: 0), "18.0")
        XCTAssertNil(osVersionString(major: 0, minor: 0, patch: 0))
    }

    func testDeviceType() {
        XCTAssertEqual(deviceType(modelIdentifier: "iPhone15,2", isAppOnMac: false), "handset")
        XCTAssertEqual(deviceType(modelIdentifier: "iPod9,1", isAppOnMac: false), "handset")
        XCTAssertEqual(deviceType(modelIdentifier: "iPad13,18", isAppOnMac: false), "tablet")
        XCTAssertEqual(deviceType(modelIdentifier: "AppleTV14,1", isAppOnMac: false), "tv")
        XCTAssertEqual(deviceType(modelIdentifier: "Mac14,2", isAppOnMac: true), "desktop")
        XCTAssertNil(deviceType(modelIdentifier: "Watch7,1", isAppOnMac: false))
        XCTAssertNil(deviceType(modelIdentifier: nil, isAppOnMac: false))
    }

    func testCpuFamilyName() {
        XCTAssertEqual(cpuFamilyName(0x8765_edea), "everest_sawtooth")
        XCTAssertEqual(cpuFamilyName(0x1b58_8bb3), "firestorm_icestorm")
        XCTAssertEqual(cpuFamilyName(0x0012_abcd), "cpufamily_0x0012abcd")
        XCTAssertNil(cpuFamilyName(0))
    }

    func testSysctlStringIsDecodedOnlyWithinTheWrittenBytes() {
        XCTAssertEqual(decodeSysctlString(Array("iPhone15,2\0".utf8), count: 11), "iPhone15,2")
        // Stops at the first NUL.
        XCTAssertEqual(decodeSysctlString(Array("D73AP\0junk".utf8), count: 10), "D73AP")
        // No NUL within the bytes the kernel wrote: never scans further.
        XCTAssertNil(decodeSysctlString(Array("iPhone15,2\0".utf8), count: 10))
        // Implausible sizes and invalid text.
        XCTAssertNil(decodeSysctlString([0], count: 0))
        XCTAssertNil(decodeSysctlString([65, 0], count: 3))
        XCTAssertNil(decodeSysctlString([UInt8](repeating: 65, count: 300) + [0], count: 301))
        XCTAssertNil(decodeSysctlString([0xff, 0xfe, 0], count: 3))
    }

    func testKnownValue() {
        XCTAssertEqual(knownValue("D73AP"), "D73AP")
        XCTAssertNil(knownValue(" "))
        XCTAssertNil(knownValue(nil))
    }

    // MARK: Sizes

    func testByteValidation() {
        XCTAssertEqual(positiveOrNil(5), 5)
        XCTAssertNil(positiveOrNil(0))
        XCTAssertNil(positiveOrNil(nil))

        XCTAssertEqual(withinTotal(10, total: 100), 10)
        XCTAssertEqual(withinTotal(0, total: 100), 0)
        XCTAssertNil(withinTotal(101, total: 100))
        XCTAssertNil(withinTotal(-1, total: 100))
        XCTAssertNil(withinTotal(10, total: nil))
        XCTAssertNil(withinTotal(nil, total: 100))
    }

    func testBytesRoundToNearestMegabyteHalvesUp() {
        let mb: Int64 = 1_048_576
        XCTAssertEqual(roundedMegabytes(6_442_450_944), 6144)
        XCTAssertEqual(roundedMegabytes(7_848_001_536), 7484)
        XCTAssertEqual(roundedMegabytes(7484 * mb + 524_287), 7484)
        XCTAssertEqual(roundedMegabytes(7484 * mb + 524_288), 7485)
        XCTAssertEqual(roundedMegabytes(7485 * mb - 1), 7485)
        XCTAssertEqual(roundedMegabytes(mb), 1)
        XCTAssertEqual(roundedMegabytes(524_288), 1)
        XCTAssertEqual(roundedMegabytes(524_287), 0)
        XCTAssertEqual(roundedMegabytes(0), 0)
        XCTAssertEqual(roundedMegabytes(Int64.max), Int64.max / mb)
    }

    func testScreenSize() {
        // iPhone 14 Pro: nativeBounds 1179 x 2556 (portrait).
        XCTAssertEqual(
            screenSizeOf(nativeWidthPx: 1179, nativeHeightPx: 2556, isLandscape: false, scale: 3),
            ScreenSize(widthPx: 1179, heightPx: 2556, scale: 3)
        )
        XCTAssertEqual(
            screenSizeOf(nativeWidthPx: 1179, nativeHeightPx: 2556, isLandscape: true, scale: 3),
            ScreenSize(widthPx: 2556, heightPx: 1179, scale: 3)
        )
        // iPhone 8 Plus: 1080 x 1920 physical pixels, 2.61 pixels per point.
        XCTAssertEqual(
            screenSizeOf(nativeWidthPx: 1080, nativeHeightPx: 1920, isLandscape: false, scale: 2.608695652173913)?.widthPx,
            1080
        )
        XCTAssertNil(screenSizeOf(nativeWidthPx: 0, nativeHeightPx: 2556, isLandscape: false, scale: 3))
        XCTAssertNil(screenSizeOf(nativeWidthPx: 1179, nativeHeightPx: 2556, isLandscape: false, scale: 0))
        XCTAssertNil(screenSizeOf(nativeWidthPx: .nan, nativeHeightPx: 2556, isLandscape: false, scale: 3))
        XCTAssertNil(screenSizeOf(nativeWidthPx: 1179, nativeHeightPx: .infinity, isLandscape: false, scale: 3))
    }
}
