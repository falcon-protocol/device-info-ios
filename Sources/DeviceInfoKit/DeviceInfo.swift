/// A snapshot taken by `DeviceInfoProvider.getDeviceInfo`; it does not update itself.
///
/// `nil` always means **unknown**: the value could not be read, failed validation, or iOS
/// has no way to read it. It never means "no", "zero" or "none"; those are real values.
/// Category strings are lowercase constants listed on each field. Field names are the same
/// as in the Android library, so both platforms serialize to the same keys.
public struct DeviceInfo: Equatable, Codable, Sendable {
    // Device and system

    /// Always "Apple".
    public var brand: String?
    /// Always "Apple".
    public var manufacturer: String?
    /// Hardware model identifier, e.g. "iPhone15,2", "iPad13,18". A model, not a unique device.
    public var model: String?
    /// CPU core family from `hw.cpufamily`, e.g. "everest_sawtooth" (A16); "cpufamily_0x…" for a family this library does not name.
    public var hardware: String?
    /// Board codename from `hw.model`, e.g. "D73AP". Not a user or device identifier.
    public var board: String?
    /// The user-visible OS version, e.g. "17.5.1", "18.0".
    public var osVersion: String?
    /// The iOS **major** version, e.g. 17. Not an SDK build number or an Android API level: it cannot
    /// tell 15.0 from 15.1, so use `osVersion` when the minor version matters.
    public var sdkInt: Int
    /// "handset", "tablet", "tv" or "desktop" (an iPhone/iPad app running on a Mac).
    public var deviceType: String?
    /// True in the iOS Simulator.
    public var isEmulator: Bool
    /// Always nil: iOS has no low-RAM device class.
    public var isLowRamDevice: Bool?
    /// Physical RAM in whole megabytes (1 MB = 1,048,576 bytes, rounded to the nearest), e.g. 6144.
    public var ramTotalMB: Int64?
    /// Device-wide RAM that is free or reclaimable right now, in whole megabytes (rounded like `ramTotalMB`), e.g. 1828.
    public var ramAvailableMB: Int64?
    /// Always nil on iOS: the disk-space APIs are Apple "required reason" APIs with no approved reason for ads.
    public var storageTotalMB: Int64?
    /// Always nil on iOS, like `storageTotalMB`.
    public var storageFreeMB: Int64?

    // Power

    /// Battery charge in 0..1, e.g. 0.27 for 27%.
    public var batteryLevel: Double?
    /// "charging", "discharging" or "full". iOS never reports "not_charging".
    public var batteryStatus: String?
    /// "none" (on battery); nil when plugged in, because iOS does not say into what.
    public var powerSource: String?
    /// Low Power Mode is on.
    public var isPowerSaveMode: Bool?
    /// Always nil: iOS has no public API for airplane mode.
    public var isAirplaneMode: Bool?

    // Audio and telephony

    /// Where audio would play: "wired", "usb", "bluetooth", "hdmi" or "builtin" (device speaker or receiver).
    public var audioOutput: String?
    /// Always nil on iOS: `CTCarrier` is deprecated and returns only "--" in apps built with the iOS 16.4 SDK or later.
    public var carrier: String?

    // Locale and time

    /**
     * The user's preferred languages as BCP 47 tags, most preferred first, joined by ";", e.g. "en-US;es-419"
     * (`Locale.preferredLanguages`). A language the user picked for this app alone in Settings comes first.
     */
    public var locales: String?
    /// Region of the most preferred language, e.g. "US", "419". A language setting, not the device's location.
    public var localeRegion: String?
    /// Time zone ID, e.g. "Europe/Minsk".
    public var timezone: String?
    /// The moment the snapshot was taken, in milliseconds since the Unix epoch (UTC).
    public var epochMillis: Int64
    /// Offset of `timezone` from UTC at `epochMillis`, in minutes, e.g. 180.
    public var utcOffsetMinutes: Int?
    /// `epochMillis` on the user's local clock as "yyyy-MM-dd HH:mm:ss", e.g. "2026-10-06 21:31:54".
    public var localTime: String

    // Network (one reading of the app's default network path, not of any particular connection)

    /**
     * "wifi", "cellular" or "ethernet": the physical network type the default path uses (also under a
     * VPN, when iOS shows which one); "vpn" when a VPN's underlying network cannot be told; "none" when
     * there is no usable network. Nil when ambiguous, or when the path could become usable only once a
     * connection is attempted (e.g. VPN on demand).
     */
    public var connectionType: String?
    /// "2g", "3g", "4g" or "5g" when `connectionType` is "cellular" and the data SIM's radio technology is known.
    public var cellularGeneration: String?
    /// The default path's preferred interface is a VPN tunnel. A naming heuristic with false positives and
    /// negatives (iOS has no VPN API): false only when the preferred interface is physical and the path uses
    /// it; nil when there is no evidence either way. Never use it as a security or user-blocking signal.
    public var isVpn: Bool?
    /// iOS considers the path expensive (`NWPath.isExpensive`: mobile data, personal hotspot). An OS cost
    /// class, not a billing guarantee. Low Data Mode alone does not make a path metered.
    public var isMetered: Bool?
    /// False when there is no network; otherwise nil, because iOS does not expose internet validation.
    public var isInternetValidated: Bool?

    // Screen (the whole built-in screen, including the status bar and home indicator areas, in the current
    // interface orientation; not the app's window)

    /// Screen width in physical pixels (`UIScreen.nativeBounds`), e.g. 1179.
    public var screenWidthPx: Int?
    /// Screen height in physical pixels, e.g. 2556.
    public var screenHeightPx: Int?
    /// Physical pixels per point (`UIScreen.nativeScale`), e.g. 3.0. Follows Display Zoom.
    public var screenScale: Double?

    public init(
        brand: String?, manufacturer: String?, model: String?, hardware: String?, board: String?,
        osVersion: String?, sdkInt: Int, deviceType: String?, isEmulator: Bool, isLowRamDevice: Bool?,
        ramTotalMB: Int64?, ramAvailableMB: Int64?, storageTotalMB: Int64?, storageFreeMB: Int64?,
        batteryLevel: Double?, batteryStatus: String?, powerSource: String?, isPowerSaveMode: Bool?,
        isAirplaneMode: Bool?, audioOutput: String?, carrier: String?,
        locales: String?, localeRegion: String?, timezone: String?, epochMillis: Int64,
        utcOffsetMinutes: Int?, localTime: String,
        connectionType: String?, cellularGeneration: String?, isVpn: Bool?, isMetered: Bool?,
        isInternetValidated: Bool?,
        screenWidthPx: Int?, screenHeightPx: Int?, screenScale: Double?
    ) {
        self.brand = brand
        self.manufacturer = manufacturer
        self.model = model
        self.hardware = hardware
        self.board = board
        self.osVersion = osVersion
        self.sdkInt = sdkInt
        self.deviceType = deviceType
        self.isEmulator = isEmulator
        self.isLowRamDevice = isLowRamDevice
        self.ramTotalMB = ramTotalMB
        self.ramAvailableMB = ramAvailableMB
        self.storageTotalMB = storageTotalMB
        self.storageFreeMB = storageFreeMB
        self.batteryLevel = batteryLevel
        self.batteryStatus = batteryStatus
        self.powerSource = powerSource
        self.isPowerSaveMode = isPowerSaveMode
        self.isAirplaneMode = isAirplaneMode
        self.audioOutput = audioOutput
        self.carrier = carrier
        self.locales = locales
        self.localeRegion = localeRegion
        self.timezone = timezone
        self.epochMillis = epochMillis
        self.utcOffsetMinutes = utcOffsetMinutes
        self.localTime = localTime
        self.connectionType = connectionType
        self.cellularGeneration = cellularGeneration
        self.isVpn = isVpn
        self.isMetered = isMetered
        self.isInternetValidated = isInternetValidated
        self.screenWidthPx = screenWidthPx
        self.screenHeightPx = screenHeightPx
        self.screenScale = screenScale
    }
}

/// What UIKit reports about the battery; part of `MainThreadState`.
public struct BatteryReading: Equatable, Sendable {
    public var batteryLevel: Double?
    public var batteryStatus: String?
    public var powerSource: String?

    public init(batteryLevel: Double?, batteryStatus: String?, powerSource: String?) {
        self.batteryLevel = batteryLevel
        self.batteryStatus = batteryStatus
        self.powerSource = powerSource
    }

    public static let unknown = BatteryReading(batteryLevel: nil, batteryStatus: nil, powerSource: nil)
}

/// Battery and power-saving state; see the same-named `DeviceInfo` fields.
public struct PowerState: Equatable, Sendable {
    public var batteryLevel: Double?
    public var batteryStatus: String?
    public var powerSource: String?
    public var isPowerSaveMode: Bool?

    public init(batteryLevel: Double?, batteryStatus: String?, powerSource: String?, isPowerSaveMode: Bool?) {
        self.batteryLevel = batteryLevel
        self.batteryStatus = batteryStatus
        self.powerSource = powerSource
        self.isPowerSaveMode = isPowerSaveMode
    }
}

/// One reading of the app's default network path; see the same-named `DeviceInfo` fields.
public struct NetworkState: Equatable, Sendable {
    public var connectionType: String?
    public var cellularGeneration: String?
    public var isVpn: Bool?
    public var isMetered: Bool?
    public var isInternetValidated: Bool?

    public init(
        connectionType: String?, cellularGeneration: String?, isVpn: Bool?, isMetered: Bool?, isInternetValidated: Bool?
    ) {
        self.connectionType = connectionType
        self.cellularGeneration = cellularGeneration
        self.isVpn = isVpn
        self.isMetered = isMetered
        self.isInternetValidated = isInternetValidated
    }

    static let unknown = NetworkState(
        connectionType: nil, cellularGeneration: nil, isVpn: nil, isMetered: nil, isInternetValidated: nil
    )
    static let noNetwork = NetworkState(
        connectionType: "none", cellularGeneration: nil, isVpn: false, isMetered: nil, isInternetValidated: false
    )
}

/// Size of the whole screen; see the screen fields of `DeviceInfo`. Only built from valid, positive values.
public struct ScreenSize: Equatable, Sendable {
    /// Width in physical pixels, e.g. 1179.
    public var widthPx: Int
    /// Height in physical pixels, e.g. 2556.
    public var heightPx: Int
    /// Physical pixels per point, e.g. 3.0.
    public var scale: Double

    public init(widthPx: Int, heightPx: Int, scale: Double) {
        self.widthPx = widthPx
        self.heightPx = heightPx
        self.scale = scale
    }
}

/// The values UIKit lets apps read only on the main thread, read together.
public struct MainThreadState: Equatable, Sendable {
    public var battery: BatteryReading
    public var screen: ScreenSize?

    public init(battery: BatteryReading, screen: ScreenSize?) {
        self.battery = battery
        self.screen = screen
    }

    public static let unknown = MainThreadState(battery: .unknown, screen: nil)
}
