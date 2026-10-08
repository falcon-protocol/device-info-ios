import Dispatch
import Foundation
import XCTest
@testable import DeviceInfoKit

final class DeviceInfoCollectorTests: XCTestCase {
    func testLatestIsNilBeforeTheFirstCollection() {
        XCTAssertNil(DeviceInfoCollector(provider: FakeProvider()).latest())
    }

    func testRefreshReadsBatteryAndScreenOnTheMainThreadAndTheRestInTheBackground() {
        let provider = FakeProvider()
        let collector = DeviceInfoCollector(provider: provider)

        let done = expectation(description: "collected")
        XCTAssertTrue(collector.refresh { _ in
            XCTAssertFalse(Thread.isMainThread)
            done.fulfill()
        })
        wait(for: [done], timeout: 5)
        let collected = collector.latest()

        XCTAssertEqual(provider.mainThreadStateReadOnMainThread, true)
        XCTAssertEqual(provider.collectedOnMainThread, false)
        XCTAssertEqual(collected?.info.batteryLevel, 0.5)
        XCTAssertEqual(collected?.info.batteryStatus, "charging")
        XCTAssertEqual(collected?.info.screenWidthPx, 1179)
        XCTAssertEqual(collected?.info.screenHeightPx, 2556)
        XCTAssertEqual(collected?.info.screenScale, 3)
        XCTAssertGreaterThanOrEqual(collected?.durationMillis ?? -1, 0)
    }

    func testRefreshFromABackgroundThreadStillReadsUIKitOnTheMainThread() {
        let provider = FakeProvider()
        let collector = DeviceInfoCollector(provider: provider)
        let done = expectation(description: "collected")
        DispatchQueue.global().async {
            XCTAssertTrue(collector.refresh { _ in done.fulfill() })
        }
        wait(for: [done], timeout: 5)
        XCTAssertEqual(provider.mainThreadStateReadOnMainThread, true)
        XCTAssertEqual(collector.latest()?.info.screenWidthPx, 1179)
    }

    func testOnlyOneCollectionRunsAtATime() {
        let provider = FakeProvider()
        let gate = provider.addGate()
        let collector = DeviceInfoCollector(provider: provider)

        let first = expectation(description: "first collected")
        XCTAssertTrue(collector.refresh { _ in first.fulfill() })
        XCTAssertFalse(collector.refresh(), "a second refresh must be skipped while one is running")
        XCTAssertNil(collector.latest())
        XCTAssertFalse(collector.isStalled)

        gate.signal()
        wait(for: [first], timeout: 5)
        XCTAssertNotNil(collector.latest())

        // The collector is ready again before onDone runs, so a new refresh is accepted at once.
        let second = expectation(description: "second collected")
        XCTAssertTrue(collector.refresh { _ in second.fulfill() })
        wait(for: [second], timeout: 5)
        XCTAssertEqual(provider.collections, 2)
    }

    func testRefreshFromInsideOnDoneIsAccepted() {
        let collector = DeviceInfoCollector(provider: FakeProvider())
        let accepted = expectation(description: "refresh from onDone accepted")
        collector.refresh { _ in
            XCTAssertTrue(collector.refresh())
            accepted.fulfill()
        }
        wait(for: [accepted], timeout: 5)
    }

    func testAHangingCallbackDoesNotStopLaterCollections() {
        let provider = FakeProvider()
        let collector = DeviceInfoCollector(provider: provider)
        let hang = DispatchSemaphore(value: 0)
        let firstDone = expectation(description: "first callback started")
        collector.refresh { _ in
            firstDone.fulfill()
            hang.wait() // a badly behaved host callback
        }
        wait(for: [firstDone], timeout: 5)

        let second = expectation(description: "second collected while the first callback hangs")
        XCTAssertTrue(collector.refresh { _ in second.fulfill() })
        wait(for: [second], timeout: 5)
        XCTAssertEqual(provider.collections, 2)
        hang.signal()
    }

    func testOnDoneRunsOnTheGivenQueue() {
        let collector = DeviceInfoCollector(provider: FakeProvider())
        let done = expectation(description: "collected")
        collector.refresh(callbackQueue: .main) { _ in
            XCTAssertTrue(Thread.isMainThread)
            done.fulfill()
        }
        wait(for: [done], timeout: 5)
    }

    func testAStalledCollectionAllowsOneReplacementAndNoMore() {
        let provider = FakeProvider()
        let stalledGate = provider.addGate()
        let replacementGate = provider.addGate()
        let collector = DeviceInfoCollector(provider: provider, stallTimeoutMillis: 50)

        let stalledDone = expectation(description: "stalled collection finally done")
        XCTAssertTrue(collector.refresh { snapshot in
            XCTAssertEqual(snapshot.info.epochMillis, 1, "onDone gets the snapshot its own refresh collected")
            stalledDone.fulfill()
        })
        XCTAssertFalse(collector.refresh(), "not stalled yet")

        waitUntil { collector.isStalled }
        let replacementDone = expectation(description: "replacement collected")
        XCTAssertTrue(collector.refresh { _ in replacementDone.fulfill() }, "one replacement may start")
        Thread.sleep(forTimeInterval: 0.1) // the replacement is now overdue as well
        XCTAssertFalse(collector.refresh(), "never more than one stalled collection plus one replacement")

        replacementGate.signal()
        wait(for: [replacementDone], timeout: 5)
        XCTAssertEqual(collector.latest()?.info.epochMillis, 2)

        // The stalled collection ends after the newer one: its result must not replace the newer snapshot.
        stalledGate.signal()
        wait(for: [stalledDone], timeout: 5)
        XCTAssertEqual(collector.latest()?.info.epochMillis, 2)
        XCTAssertFalse(collector.isStalled)
    }

    func testLatestWithAMaximumAge() {
        let collector = DeviceInfoCollector(provider: FakeProvider())
        XCTAssertNil(collector.latest(maxAgeMillis: 60_000))
        let done = expectation(description: "collected")
        collector.refresh { _ in done.fulfill() }
        wait(for: [done], timeout: 5)
        XCTAssertNotNil(collector.latest(maxAgeMillis: 60_000))
        XCTAssertNil(collector.latest(maxAgeMillis: -1), "older than allowed")
    }

    // MARK: Freshness

    func testAgeCountsFromTheStartOfTheCollection() {
        let provider = FakeProvider()
        let gate = provider.addGate()
        let clock = FakeClock()
        let collector = DeviceInfoCollector(provider: provider, stallTimeoutMillis: 10_000, clock: clock.clock)
        let done = expectation(description: "collected")
        collector.refresh { _ in done.fulfill() }
        clock.advance(millis: 200) // the collection is slow: battery and screen were read 200 ms before it ends
        gate.signal()
        wait(for: [done], timeout: 5)

        XCTAssertEqual(collector.latest()?.durationMillis, 200)
        XCTAssertNil(collector.latest(maxAgeMillis: 100), "inputs older than allowed, although just finished")
        XCTAssertNotNil(collector.latest(maxAgeMillis: 200))
    }

    func testSettingTheWallClockBackDoesNotMakeASnapshotYounger() {
        let clock = FakeClock()
        let collector = collected(clock: clock)
        clock.advance(millis: 600_000)
        clock.setEpoch(byAdding: -590_000) // the user sets the clock back: wall-clock age 10 s, real age 10 min
        XCTAssertNil(collector.latest(maxAgeMillis: 300_000))
    }

    func testTimeAsleepCounts() {
        let clock = FakeClock()
        let collector = collected(clock: clock)
        clock.setEpoch(byAdding: 600_000) // ten minutes asleep: uptime stood still, the wall clock did not
        XCTAssertNil(collector.latest(maxAgeMillis: 300_000))
    }

    func testASnapshotFromTheFutureIsTooOld() {
        let clock = FakeClock()
        let collector = collected(clock: clock)
        clock.setEpoch(byAdding: -1)
        XCTAssertNil(collector.latest(maxAgeMillis: 300_000))
    }

    func testSleepWithTheClockSetBackIsCaughtByTheReturnToTheForeground() {
        let clock = FakeClock()
        let provider = FakeProvider()
        provider.addGate().signal() // the first collection runs freely
        let foregroundGate = provider.addGate()
        let collector = collected(clock: clock, provider: provider)
        clock.setEpoch(byAdding: 600_000)  // ten minutes asleep in the background: uptime stood still
        clock.setEpoch(byAdding: -590_000) // and the clock was set back: both clocks now say "10 s old"
        NotificationCenter.default.post(name: DeviceInfoCollector.willEnterForeground, object: nil)
        XCTAssertNil(collector.latest(maxAgeMillis: 300_000), "nothing from before the background counts as recent")
        foregroundGate.signal()
        waitUntil { collector.latest(maxAgeMillis: 300_000)?.info.epochMillis == 2 } // the automatic new collection
    }

    func testInvalidateHidesEarlierSnapshotsUntilANewCollectionFinishes() {
        let collector = DeviceInfoCollector(provider: FakeProvider())
        let first = expectation(description: "first collected")
        collector.refresh { _ in first.fulfill() }
        wait(for: [first], timeout: 5)

        collector.invalidate()
        XCTAssertNil(collector.latest(maxAgeMillis: 300_000))
        XCTAssertEqual(collector.latest()?.info.epochMillis, 1, "latest() still returns it, for diagnostics")

        let second = expectation(description: "second collected")
        collector.refresh { _ in second.fulfill() }
        wait(for: [second], timeout: 5)
        XCTAssertEqual(collector.latest(maxAgeMillis: 300_000)?.info.epochMillis, 2)
    }

    func testReturningToTheForegroundInvalidatesAndCollectsAgain() {
        let provider = FakeProvider()
        provider.addGate().signal() // the first collection runs freely
        let secondGate = provider.addGate()
        let collector = DeviceInfoCollector(provider: provider)
        let first = expectation(description: "first collected")
        collector.refresh { _ in first.fulfill() }
        wait(for: [first], timeout: 5)

        NotificationCenter.default.post(name: DeviceInfoCollector.willEnterForeground, object: nil)
        XCTAssertNil(collector.latest(maxAgeMillis: 300_000), "the old snapshot no longer counts while the new one runs")
        XCTAssertFalse(collector.refresh(), "the foreground collection is already running")
        secondGate.signal()
        waitUntil { collector.latest(maxAgeMillis: 300_000)?.info.epochMillis == 2 }
    }

    func testACollectionRunningAcrossInvalidationIsNotEligibleAndDoesNotBlockRefresh() {
        let provider = FakeProvider()
        let staleGate = provider.addGate()
        let freshGate = provider.addGate()
        let collector = DeviceInfoCollector(provider: provider)
        XCTAssertTrue(collector.refresh())
        waitUntil { provider.started == 1 }

        collector.invalidate()
        XCTAssertTrue(collector.refresh(), "an invalidated collection does not block a new one")
        XCTAssertFalse(collector.refresh(), "still at most two collections")

        staleGate.signal()
        waitUntil { collector.latest()?.info.epochMillis == 1 }
        XCTAssertNil(collector.latest(maxAgeMillis: 300_000), "started before invalidate(): not recent")

        freshGate.signal()
        waitUntil { collector.latest(maxAgeMillis: 300_000)?.info.epochMillis == 2 }
    }

    private func collected(clock: FakeClock, provider: FakeProvider = FakeProvider()) -> DeviceInfoCollector {
        let collector = DeviceInfoCollector(provider: provider, stallTimeoutMillis: 10_000, clock: clock.clock)
        let done = expectation(description: "collected")
        collector.refresh { _ in done.fulfill() }
        wait(for: [done], timeout: 5)
        XCTAssertNotNil(collector.latest(maxAgeMillis: 300_000))
        return collector
    }

    // MARK: Robustness

    func testExtremeStallTimeoutsAreClampedInsteadOfCrashing() {
        for timeout in [Int.max, Int.min, 0, -1, DeviceInfoCollector.maxStallTimeoutMillis + 1] {
            let collector = DeviceInfoCollector(provider: FakeProvider(), stallTimeoutMillis: timeout)
            let done = expectation(description: "collected with timeout \(timeout)")
            XCTAssertTrue(collector.refresh { _ in done.fulfill() })
            wait(for: [done], timeout: 5)
        }
    }

    func testBlockedCallbacksAreBounded() {
        let collector = DeviceInfoCollector(provider: FakeProvider())
        let hang = DispatchSemaphore(value: 0)
        for index in 0..<DeviceInfoCollector.maxPendingCallbacks {
            let started = expectation(description: "callback \(index) started")
            XCTAssertTrue(collector.refresh { _ in
                started.fulfill()
                hang.wait()
            })
            wait(for: [started], timeout: 5)
        }
        XCTAssertFalse(collector.refresh { _ in }, "too many callbacks have not returned")
        let collected = expectation(description: "collected without a callback")
        XCTAssertTrue(collector.refresh(), "a refresh without a callback is still accepted")
        waitUntil { collector.latest()?.info.epochMillis == Int64(DeviceInfoCollector.maxPendingCallbacks + 1) }
        collected.fulfill()
        wait(for: [collected], timeout: 1)

        for _ in 0..<DeviceInfoCollector.maxPendingCallbacks { hang.signal() }
        let afterRelease = expectation(description: "callback accepted again")
        waitUntil { collector.refresh { _ in afterRelease.fulfill() } }
        wait(for: [afterRelease], timeout: 5)
    }

    func testAsyncGetDeviceInfoReadsUIKitOnTheMainActorAndTheRestInTheBackground() async {
        let provider = FakeProvider()
        let info = await provider.getDeviceInfo()
        XCTAssertEqual(provider.mainThreadStateReadOnMainThread, true)
        XCTAssertEqual(provider.collectedOnMainThread, false)
        XCTAssertEqual(info.screenWidthPx, 1179)
    }

    private func waitUntil(_ condition: () -> Bool, file: StaticString = #filePath, line: UInt = #line) {
        let deadline = Date().addingTimeInterval(5)
        while !condition() {
            guard Date() < deadline else { return XCTFail("condition never became true", file: file, line: line) }
            Thread.sleep(forTimeInterval: 0.01)
        }
    }

    func testDeviceInfoEncodesWithTheAndroidFieldNames() throws {
        let info = FakeProvider().getDeviceInfo(mainThreadState: .unknown)
        let json = try JSONSerialization.jsonObject(with: JSONEncoder().encode(info)) as? [String: Any]
        let keys = Set(json?.keys.map { $0 } ?? [])
        // Unknown (nil) fields are left out, as missing values.
        XCTAssertEqual(keys, ["brand", "sdkInt", "isEmulator", "epochMillis", "localTime"])
    }
}

/// A settable clock; starts at 2026-10-08 00:00 UTC by the wall clock and 1 s of uptime.
private final class FakeClock: @unchecked Sendable {
    private let lock = NSLock()
    private var epochMillis: Int64 = 1_791_417_600_000
    private var uptimeNanos: UInt64 = 1_000_000_000

    var clock: DeviceInfoCollector.Clock {
        DeviceInfoCollector.Clock(
            epochMillis: { [self] in locked { epochMillis } },
            uptimeNanos: { [self] in locked { uptimeNanos } }
        )
    }

    /// Both clocks move on, as while the device is awake.
    func advance(millis: Int64) {
        locked {
            epochMillis += millis
            uptimeNanos += UInt64(millis) * 1_000_000
        }
    }

    /// Only the wall clock moves: the user sets it, or the device sleeps.
    func setEpoch(byAdding millis: Int64) {
        locked { epochMillis += millis }
    }

    private func locked<T>(_ body: () -> T) -> T {
        lock.lock()
        defer { lock.unlock() }
        return body()
    }
}

/// Returns fixed values; records how it was called. Collection number n (from 1) reports `epochMillis` n,
/// and waits for the n-th gate added with `addGate()`, if any.
private final class FakeProvider: DeviceInfoProvider, @unchecked Sendable {
    private let lock = NSLock()
    private var gates: [DispatchSemaphore] = []
    private var startedCount = 0
    private var finished = 0
    var mainThreadStateReadOnMainThread: Bool?
    var collectedOnMainThread: Bool?

    var started: Int {
        lock.lock()
        defer { lock.unlock() }
        return startedCount
    }

    var collections: Int {
        lock.lock()
        defer { lock.unlock() }
        return finished
    }

    func addGate() -> DispatchSemaphore {
        let gate = DispatchSemaphore(value: 0)
        lock.lock()
        gates.append(gate)
        lock.unlock()
        return gate
    }

    func getDeviceInfo(mainThreadState: MainThreadState) -> DeviceInfo {
        lock.lock()
        startedCount += 1
        let number = startedCount
        let gate = number <= gates.count ? gates[number - 1] : nil
        lock.unlock()
        gate?.wait()
        lock.lock()
        finished += 1
        collectedOnMainThread = Thread.isMainThread
        lock.unlock()
        let battery = mainThreadState.battery
        let screen = mainThreadState.screen
        return DeviceInfo(
            brand: "Apple", manufacturer: nil, model: nil, hardware: nil, board: nil, osVersion: nil, sdkInt: 17,
            deviceType: nil, isEmulator: true, isLowRamDevice: nil, ramTotalMB: nil, ramAvailableMB: nil,
            storageTotalMB: nil, storageFreeMB: nil, batteryLevel: battery.batteryLevel,
            batteryStatus: battery.batteryStatus, powerSource: battery.powerSource, isPowerSaveMode: nil,
            isAirplaneMode: nil, audioOutput: nil, carrier: nil, locales: nil, localeRegion: nil, timezone: nil,
            epochMillis: Int64(number), utcOffsetMinutes: nil, localTime: "1970-01-01 00:00:00", connectionType: nil,
            cellularGeneration: nil, isVpn: nil, isMetered: nil, isInternetValidated: nil,
            screenWidthPx: screen?.widthPx, screenHeightPx: screen?.heightPx, screenScale: screen?.scale
        )
    }

    @MainActor func readMainThreadState() -> MainThreadState {
        mainThreadStateReadOnMainThread = Thread.isMainThread
        return MainThreadState(
            battery: BatteryReading(batteryLevel: 0.5, batteryStatus: "charging", powerSource: nil),
            screen: ScreenSize(widthPx: 1179, heightPx: 2556, scale: 3)
        )
    }

    func getBrand() -> String? { "Apple" }
    func getManufacturer() -> String? { nil }
    func getModel() -> String? { nil }
    func getHardware() -> String? { nil }
    func getBoard() -> String? { nil }
    func getOsVersion() -> String? { nil }
    func getSdkInt() -> Int { 17 }
    func isEmulator() -> Bool { true }
    func isLowRamDevice() -> Bool? { nil }
    func getTotalMemoryMB() -> Int64? { nil }
    func getTotalDiskCapacityMB() -> Int64? { nil }
    func getDeviceType() -> String? { nil }
    func getAvailableMemoryMB() -> Int64? { nil }
    func getFreeDiskStorageMB() -> Int64? { nil }
    func getPowerState() -> PowerState {
        PowerState(batteryLevel: nil, batteryStatus: nil, powerSource: nil, isPowerSaveMode: nil)
    }
    func isAirplaneMode() -> Bool? { nil }
    func getAudioOutput() -> String? { nil }
    func getCarrier() -> String? { nil }
    func getLocales() -> String? { nil }
    func getLocaleRegion() -> String? { nil }
    func getTimeZone() -> String? { nil }
    func getNetworkState() -> NetworkState { .unknown }
    func getScreenSize() -> ScreenSize? { nil }
}
