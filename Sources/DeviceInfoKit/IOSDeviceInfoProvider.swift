#if canImport(UIKit) && canImport(CoreTelephony)
import AVFoundation
import CoreTelephony
import Foundation
import Network
import UIKit

/**
 * iOS 15+ on iPhone and iPad (also Mac Catalyst and iPhone/iPad apps on Apple silicon Macs).
 * Create one instance per process (e.g. in the AppDelegate) and reuse it: it keeps one network
 * path monitor running, so the network fields are ready when a collection asks for them.
 *
 * No method throws: a failing call makes only the affected values `nil` (unknown). Values that
 * cannot change while the process lives are cached once known; everything else is read from
 * the system on every call. No permission or Info.plist entry is needed.
 *
 * It calls none of the APIs Apple lists as "required reason" APIs: disk space is not read
 * (`storageTotalMB` and `storageFreeMB` are always unknown) and the language list comes from
 * `Locale.preferredLanguages`, not from user defaults. Nor does it read anything that
 * identifies a device or a user (no IDFA, IDFV or persistent ID).
 */
public final class IOSDeviceInfoProvider: DeviceInfoProvider, @unchecked Sendable {
    private let pathMonitor = NWPathMonitor()
    private let pathLock = NSLock()
    private var latestPath: NWPath?
    private let firstPath = DispatchGroup()
    private let telephony = CTTelephonyNetworkInfo()
    private let host = mach_host_self()
    private let osVersion: String?
    private let osMajorVersion: Int

    private let cachedModel = CachedValue<String> { IOSDeviceInfoProvider.readModel() }
    private let cachedHardware = CachedValue<String> { IOSDeviceInfoProvider.readHardware() }
    private let cachedBoard = CachedValue<String> { IOSDeviceInfoProvider.readBoard() }
    private static func physicalMemoryBytes() -> Int64? {
        positiveOrNil(Int64(clamping: ProcessInfo.processInfo.physicalMemory))
    }
    private let cachedTotalMemory = CachedValue<Int64> {
        IOSDeviceInfoProvider.physicalMemoryBytes().map(roundedMegabytes)
    }
    private let cachedDeviceType: CachedValue<String>

    public init() {
        let version = ProcessInfo.processInfo.operatingSystemVersion
        osVersion = osVersionString(major: version.majorVersion, minor: version.minorVersion, patch: version.patchVersion)
        osMajorVersion = version.majorVersion
        let model = cachedModel
        cachedDeviceType = CachedValue {
            deviceType(modelIdentifier: model.get(), isAppOnMac: IOSDeviceInfoProvider.isAppOnMac)
        }

        firstPath.enter()
        pathMonitor.pathUpdateHandler = { [weak self] path in
            guard let self else { return }
            self.pathLock.lock()
            let isFirst = self.latestPath == nil
            self.latestPath = path
            self.pathLock.unlock()
            if isFirst {
                self.firstPath.leave()
            }
        }
        pathMonitor.start(queue: DispatchQueue(label: "device-info.network", qos: .utility))
    }

    deinit {
        pathMonitor.cancel()
        // libdispatch crashes when a group is freed with an unbalanced enter().
        pathLock.lock()
        let isWaiting = latestPath == nil
        pathLock.unlock()
        if isWaiting {
            firstPath.leave()
        }
    }

    public func getDeviceInfo(mainThreadState: MainThreadState) -> DeviceInfo {
        let network = getNetworkState()
        let now = currentEpochMillis()
        let zone = systemTimeZone()
        let languages = Locale.preferredLanguages
        let battery = mainThreadState.battery
        let screen = mainThreadState.screen
        return DeviceInfo(
            brand: getBrand(),
            manufacturer: getManufacturer(),
            model: getModel(),
            hardware: getHardware(),
            board: getBoard(),
            osVersion: getOsVersion(),
            sdkInt: getSdkInt(),
            deviceType: getDeviceType(),
            isEmulator: isEmulator(),
            isLowRamDevice: isLowRamDevice(),
            ramTotalMB: getTotalMemoryMB(),
            ramAvailableMB: getAvailableMemoryMB(),
            storageTotalMB: getTotalDiskCapacityMB(),
            storageFreeMB: getFreeDiskStorageMB(),
            batteryLevel: battery.batteryLevel,
            batteryStatus: battery.batteryStatus,
            powerSource: battery.powerSource,
            isPowerSaveMode: isPowerSaveMode(),
            isAirplaneMode: isAirplaneMode(),
            audioOutput: getAudioOutput(),
            carrier: getCarrier(),
            locales: localeTags(languages),
            localeRegion: localeRegion(languages.first),
            timezone: knownValue(zone.identifier),
            epochMillis: now,
            utcOffsetMinutes: utcOffsetMinutes(zone, epochMillis: now),
            localTime: localTime(epochMillis: now, zone: zone),
            connectionType: network.connectionType,
            cellularGeneration: network.cellularGeneration,
            isVpn: network.isVpn,
            isMetered: network.isMetered,
            isInternetValidated: network.isInternetValidated,
            screenWidthPx: screen?.widthPx,
            screenHeightPx: screen?.heightPx,
            screenScale: screen?.scale
        )
    }

    // MARK: Fixed for the life of the process

    public func getBrand() -> String? { "Apple" }
    public func getManufacturer() -> String? { "Apple" }
    public func getModel() -> String? { cachedModel.get() }
    public func getHardware() -> String? { cachedHardware.get() }
    public func getBoard() -> String? { cachedBoard.get() }

    public func getOsVersion() -> String? { osVersion }

    /// The OS major version, e.g. 17; not an SDK or API level.
    public func getSdkInt() -> Int { osMajorVersion }

    /// From the model identifier, so an iPhone-only app running on an iPad still reports "tablet".
    public func getDeviceType() -> String? { cachedDeviceType.get() }

    public func isEmulator() -> Bool {
        #if targetEnvironment(simulator)
        return true
        #else
        return false
        #endif
    }

    /// iOS has no low-RAM device class (Android Go); always unknown.
    public func isLowRamDevice() -> Bool? { nil }

    public func getTotalMemoryMB() -> Int64? { cachedTotalMemory.get() }

    /// Always nil: Apple lists the disk-space APIs as "required reason" APIs, and none of the approved
    /// reasons covers sending disk space to an ad server, so the library does not call them.
    public func getTotalDiskCapacityMB() -> Int64? { nil }

    // MARK: Can change while the app runs

    /// Free plus inactive (reclaimable) pages, device-wide. Not this app's own memory use.
    public func getAvailableMemoryMB() -> Int64? {
        var stats = vm_statistics64_data_t()
        var count = mach_msg_type_number_t(
            MemoryLayout<vm_statistics64_data_t>.size / MemoryLayout<integer_t>.size
        )
        let result = withUnsafeMutablePointer(to: &stats) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(host, HOST_VM_INFO64, $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return nil }
        var pageSize: vm_size_t = 0
        guard host_page_size(host, &pageSize) == KERN_SUCCESS, pageSize > 0 else { return nil }
        let pages = UInt64(stats.free_count) + UInt64(stats.inactive_count)
        let (bytes, overflow) = pages.multipliedReportingOverflow(by: UInt64(pageSize))
        guard !overflow else { return nil }
        // Checked against the exact total, then rounded: rounding keeps the order, so it stays within the total.
        return withinTotal(Int64(clamping: bytes), total: IOSDeviceInfoProvider.physicalMemoryBytes()).map(roundedMegabytes)
    }

    /// Always nil; see `getTotalDiskCapacityMB()`.
    public func getFreeDiskStorageMB() -> Int64? { nil }

    /// iOS has no public API for airplane mode; always unknown.
    public func isAirplaneMode() -> Bool? { nil }

    public func getAudioOutput() -> String? {
        let outputs = AVAudioSession.sharedInstance().currentRoute.outputs
        return audioOutput(outputs.map { Self.audioPortKind($0.portType) })
    }

    /// Always nil: Apple deprecated `CTCarrier` with no replacement, and in apps built with the iOS 16.4
    /// SDK or later (every App Store build today) it returns only the placeholder "--".
    public func getCarrier() -> String? { nil }

    /// `Locale.preferredLanguages`. A language the user picked for this app alone (Settings → the app →
    /// Language) comes first.
    public func getLocales() -> String? { localeTags(Locale.preferredLanguages) }

    public func getLocaleRegion() -> String? { localeRegion(Locale.preferredLanguages.first) }

    public func getTimeZone() -> String? { knownValue(systemTimeZone().identifier) }

    /**
     * One reading of the app's default network path: every field describes the same moment. Right
     * after the provider is created, waits up to one second for the monitor's first reading, but
     * only off the main thread; on the main thread it never waits (the fields are then unknown).
     */
    public func getNetworkState() -> NetworkState {
        guard let path = currentPath() else { return .unknown }
        let status: PathStatus
        switch path.status {
        case .satisfied: status = .satisfied
        case .unsatisfied: status = .unsatisfied
        case .requiresConnection: status = .requiresConnection
        @unknown default: return .unknown
        }
        let kinds: [(NWInterface.InterfaceType, InterfaceKind)] = [
            (.wifi, .wifi), (.cellular, .cellular), (.wiredEthernet, .wiredEthernet),
            (.loopback, .loopback), (.other, .other)
        ]
        let reading = PathReading(
            status: status,
            interfaces: path.availableInterfaces.map {
                InterfaceReading(name: $0.name, kind: Self.interfaceKind($0.type))
            },
            usedKinds: Set(kinds.filter { path.usesInterfaceType($0.0) }.map { $0.1 }),
            isExpensive: path.isExpensive
        )
        return networkState(reading, radioGeneration: radioGeneration)
    }

    @MainActor public func getPowerState() -> PowerState {
        let battery = readBattery()
        return PowerState(
            batteryLevel: battery.batteryLevel,
            batteryStatus: battery.batteryStatus,
            powerSource: battery.powerSource,
            isPowerSaveMode: isPowerSaveMode()
        )
    }

    @MainActor public func getScreenSize() -> ScreenSize? { readScreenSize() }

    // MARK: Main thread (UIKit)

    @MainActor public func readMainThreadState() -> MainThreadState {
        MainThreadState(battery: readBattery(), screen: readScreenSize())
    }

    /// Turns on `UIDevice.isBatteryMonitoringEnabled` (app-wide) the first time; iOS reports nothing without it.
    @MainActor private func readBattery() -> BatteryReading {
        let device = UIDevice.current
        if !device.isBatteryMonitoringEnabled {
            device.isBatteryMonitoringEnabled = true
        }
        let state: BatteryState
        switch device.batteryState {
        case .unplugged: state = .unplugged
        case .charging: state = .charging
        case .full: state = .full
        case .unknown: state = .unknown
        @unknown default: state = .unknown
        }
        return BatteryReading(
            batteryLevel: batteryLevel(device.batteryLevel),
            batteryStatus: batteryStatus(state),
            powerSource: powerSource(state)
        )
    }

    /// The device's built-in screen in physical pixels (`nativeBounds`, always portrait), turned to the
    /// interface orientation that its `bounds` follow.
    @MainActor private func readScreenSize() -> ScreenSize? {
        let screen = (MainScreenReader() as MainScreenReading).mainScreen()
        return screenSizeOf(
            nativeWidthPx: Double(screen.nativeBounds.width),
            nativeHeightPx: Double(screen.nativeBounds.height),
            isLandscape: screen.bounds.width > screen.bounds.height,
            scale: Double(screen.nativeScale)
        )
    }

    // MARK: Helpers

    private func isPowerSaveMode() -> Bool? { ProcessInfo.processInfo.isLowPowerModeEnabled }

    private func currentPath() -> NWPath? {
        if !Thread.isMainThread {
            _ = firstPath.wait(timeout: .now() + 1)
        }
        pathLock.lock()
        defer { pathLock.unlock() }
        return latestPath
    }

    /// Generation of the radio of the SIM used for mobile data; see `dataServiceValue`.
    private func radioGeneration() -> String? {
        dataServiceValue(
            telephony.serviceCurrentRadioAccessTechnology ?? [:], selected: telephony.dataServiceIdentifier
        ).flatMap(cellularGeneration)
    }

    /// The device's time zone setting, not an app-wide override of `NSTimeZone.default`.
    private func systemTimeZone() -> TimeZone {
        NSTimeZone.resetSystemTimeZone()
        return NSTimeZone.system
    }

    private static let isAppOnMac =
        ProcessInfo.processInfo.isMacCatalystApp || ProcessInfo.processInfo.isiOSAppOnMac

    private static func readModel() -> String? {
        #if targetEnvironment(simulator)
        return knownValue(ProcessInfo.processInfo.environment["SIMULATOR_MODEL_IDENTIFIER"])
        #else
        // On a Mac, hw.machine names the CPU architecture and hw.model the Mac, e.g. "Mac14,2".
        return knownValue(sysctlString(isAppOnMac ? "hw.model" : "hw.machine"))
        #endif
    }

    private static func readHardware() -> String? {
        #if targetEnvironment(simulator)
        return nil // the host Mac's CPU, not the simulated device's
        #else
        return sysctlUInt32("hw.cpufamily").flatMap(cpuFamilyName)
        #endif
    }

    private static func readBoard() -> String? {
        #if targetEnvironment(simulator)
        return nil // the host Mac's model
        #else
        return isAppOnMac ? nil : knownValue(sysctlString("hw.model"))
        #endif
    }

    /// A sysctl string, read into a bounded buffer and decoded only within the bytes the kernel wrote.
    private static func sysctlString(_ name: String) -> String? {
        var size = 0
        guard sysctlbyname(name, nil, &size, nil, 0) == 0, size > 0, size <= maxSysctlStringBytes else { return nil }
        var buffer = [UInt8](repeating: 0, count: size)
        guard sysctlbyname(name, &buffer, &size, nil, 0) == 0 else { return nil }
        return decodeSysctlString(buffer, count: size)
    }

    private static func sysctlUInt32(_ name: String) -> UInt32? {
        var value: UInt32 = 0
        var size = MemoryLayout<UInt32>.size
        guard sysctlbyname(name, &value, &size, nil, 0) == 0, size == MemoryLayout<UInt32>.size else { return nil }
        return value
    }

    private static func interfaceKind(_ type: NWInterface.InterfaceType) -> InterfaceKind {
        switch type {
        case .wifi: return .wifi
        case .cellular: return .cellular
        case .wiredEthernet: return .wiredEthernet
        case .loopback: return .loopback
        case .other: return .other
        @unknown default: return .other
        }
    }

    /// Line out and AirPlay, CarPlay and other network or car outputs are not classified.
    private static func audioPortKind(_ port: AVAudioSession.Port) -> AudioPortKind {
        switch port {
        case .headphones: return .wired
        case .usbAudio: return .usb
        case .bluetoothA2DP, .bluetoothHFP, .bluetoothLE: return .bluetooth
        case .HDMI, .displayPort: return .hdmi
        case .builtInSpeaker, .builtInReceiver: return .builtin
        default: return .other
        }
    }
}

/// Called through this protocol so the deprecated `UIScreen.main` does not warn at every build. It is the
/// built-in screen, Android's "default display"; the replacement Apple suggests needs a window.
@MainActor private protocol MainScreenReading {
    func mainScreen() -> UIScreen
}

@MainActor private struct MainScreenReader: MainScreenReading {
    @available(iOS, deprecated: 16.0)
    func mainScreen() -> UIScreen { UIScreen.main }
}

#endif
