// Signature stubs of the UIKit API the library uses; for typechecking on Linux only.
import Foundation

@MainActor open class UIDevice {
    public enum BatteryState: Int { case unknown, unplugged, charging, full }
    public static var current = UIDevice()
    open var isBatteryMonitoringEnabled = false
    open var batteryLevel: Float { -1 }
    open var batteryState: BatteryState { .unknown }
}

@MainActor open class UIScreen {
    @available(iOS, deprecated: 16.0)
    public static var main = UIScreen()
    open var bounds: CGRect { .zero }
    open var nativeBounds: CGRect { .zero }
    open var nativeScale: CGFloat { 1 }
}
