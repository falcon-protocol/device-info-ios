import Dispatch

/// Reads device information. No method throws; `nil` means unknown.
///
/// Every method that is not `@MainActor` can be called from any thread, also concurrently. They
/// read system services synchronously and can take a while (the first network read waits up to one
/// second off the main thread), so call them off the main thread, or use `DeviceInfoCollector`.
///
/// The battery and screen come from UIKit, which allows reading them only on the main thread, so
/// the methods that read them are `@MainActor`. Nothing in this library makes a thread wait for the
/// main thread, so it cannot deadlock with it.
public protocol DeviceInfoProvider: AnyObject, Sendable {
    /// Every field: cached static values plus a fresh reading of every dynamic one, with the UIKit
    /// values already read by `readMainThreadState()`. Does not touch the main thread.
    func getDeviceInfo(mainThreadState: MainThreadState) -> DeviceInfo

    /// The battery and screen values, which UIKit allows reading only on the main thread: a few UIKit property reads.
    @MainActor func readMainThreadState() -> MainThreadState

    // Fixed for the life of the process: read once, then cached
    func getBrand() -> String?
    func getManufacturer() -> String?
    func getModel() -> String?
    func getHardware() -> String?
    func getBoard() -> String?
    func getOsVersion() -> String?
    func getSdkInt() -> Int
    func getDeviceType() -> String?
    func isEmulator() -> Bool
    func isLowRamDevice() -> Bool?
    func getTotalMemoryMB() -> Int64?
    func getTotalDiskCapacityMB() -> Int64?

    // Can change while the app runs: read on every call
    func getAvailableMemoryMB() -> Int64?
    func getFreeDiskStorageMB() -> Int64?
    func isAirplaneMode() -> Bool?
    func getAudioOutput() -> String?
    func getCarrier() -> String?
    func getLocales() -> String?
    func getLocaleRegion() -> String?
    func getTimeZone() -> String?
    func getNetworkState() -> NetworkState

    /// Battery and Low Power Mode. UIKit allows reading the battery only on the main thread.
    @MainActor func getPowerState() -> PowerState

    /// The whole built-in screen, including the status bar and home indicator areas, in the current
    /// interface orientation. UIKit allows reading it only on the main thread.
    @MainActor func getScreenSize() -> ScreenSize?
}

extension DeviceInfoProvider {
    /**
     * Every field, read now: the battery and screen on the main actor, then everything else on a
     * background queue. The caller suspends instead of blocking its thread, so it cannot deadlock with
     * the main thread; it finishes only after the main thread has had a moment to run.
     *
     * None of `DeviceInfoCollector`'s limits apply: each call starts its own read, cancelling the task
     * does not stop it, and a stalled system call means the `await` never returns. Do not call it in a
     * loop or make an ad request wait for it; use the collector there.
     */
    public func getDeviceInfo() async -> DeviceInfo {
        let state = await readMainThreadState()
        return await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .utility).async {
                continuation.resume(returning: self.getDeviceInfo(mainThreadState: state))
            }
        }
    }
}
