import Dispatch
import Foundation

/**
 * Keeps the latest `DeviceInfo` snapshot, collected in the background, so an ad request never
 * waits for system services: it reads `latest(maxAgeMillis:)` and proceeds with whatever is there,
 * or without device features when there is nothing recent enough.
 *
 * Create one per process and call `refresh` whenever a fresh snapshot is useful (app start,
 * foreground, ahead of an ad slot). Each collection first reads the battery and screen on the main
 * thread (UIKit allows nothing else; the main thread never waits for the background), then
 * everything else on a background queue, never on the main thread.
 *
 * One collection runs at a time; further refreshes are skipped while it runs, so work never piles
 * up. A system call can stall, and no Swift code can cancel it. So when a collection has run longer
 * than `stallTimeoutMillis`, the collector counts it as stalled (`isStalled`) and the next `refresh`
 * may start one new collection beside it. It never keeps more than one stalled collection: while the
 * stalled one and its replacement both run, refreshes are skipped. A result never replaces a snapshot
 * from a newer collection.
 *
 * When the app returns to the foreground, every earlier snapshot stops counting as recent (see
 * `invalidate()`) and a new collection starts, because the device may have slept meanwhile.
 */
public final class DeviceInfoCollector: @unchecked Sendable {
    /// A snapshot plus when it was collected and how long collecting it took.
    public struct Snapshot: Sendable {
        public let info: DeviceInfo
        /// When the collection started (the `refresh` call), in milliseconds since the Unix epoch;
        /// `latest(maxAgeMillis:)` measures age from here. The battery and screen were read just after
        /// it, the other dynamic values later. Not a timestamp of every value: static values come from
        /// caches, and the network path is the one the path monitor last reported.
        public let startedAtMillis: Int64
        /// When the collection finished, in milliseconds since the Unix epoch.
        public let collectedAtMillis: Int64
        /// From the `refresh` call to the end of the collection, including the wait for the main thread.
        public let durationMillis: Int64
        /// `DispatchTime` uptime at the start, to measure age without trusting the adjustable wall clock.
        let startedAtUptimeNanos: UInt64
    }

    /// The clocks the collector reads; replaced in tests.
    struct Clock: Sendable {
        /// Wall-clock time in milliseconds since the Unix epoch. Keeps running while the device sleeps,
        /// but the user or the network can set it.
        var epochMillis: @Sendable () -> Int64
        /// Monotonic nanoseconds that cannot be set, but stop while the device sleeps.
        var uptimeNanos: @Sendable () -> UInt64

        static let system = Clock(
            epochMillis: { currentEpochMillis() },
            uptimeNanos: { DispatchTime.now().uptimeNanoseconds }
        )
    }

    /// Longest accepted `stallTimeoutMillis`: one day.
    public static let maxStallTimeoutMillis = 86_400_000
    /// Most `onDone` callbacks that may be scheduled or running at once; see `refresh`.
    static let maxPendingCallbacks = 8

    private let provider: DeviceInfoProvider
    private let stallTimeoutNanos: UInt64
    private let clock: Clock
    private let lock = NSLock()
    private var latestSnapshot: Snapshot?
    /// The collection that produced `latestSnapshot`; collections are numbered in start order.
    private var latestGeneration: UInt64 = 0
    private var lastStartedGeneration: UInt64 = 0
    /// Start uptime of each running collection, by generation; at most two.
    private var running: [UInt64: UInt64] = [:]
    /// `onDone` callbacks scheduled but not yet returned.
    private var pendingCallbacks = 0
    /// Snapshots of earlier collections do not count as recent; see `invalidate()`.
    private var minEligibleGeneration: UInt64 = 0
    private var foregroundObserver: NSObjectProtocol?

    /// `UIApplication.willEnterForegroundNotification`, by its raw name so this file needs no UIKit.
    static let willEnterForeground = Notification.Name("UIApplicationWillEnterForegroundNotification")

    /// - Parameter stallTimeoutMillis: how long a collection may run before it counts as stalled
    ///   and one replacement may start. Clamped to 1...`maxStallTimeoutMillis`.
    public convenience init(provider: DeviceInfoProvider, stallTimeoutMillis: Int = 10_000) {
        self.init(provider: provider, stallTimeoutMillis: stallTimeoutMillis, clock: .system)
    }

    init(provider: DeviceInfoProvider, stallTimeoutMillis: Int, clock: Clock) {
        self.provider = provider
        self.clock = clock
        let millis = min(max(stallTimeoutMillis, 1), Self.maxStallTimeoutMillis)
        self.stallTimeoutNanos = UInt64(millis) * 1_000_000
        // The device sleeps only while the app is in the background. Sleep stops uptime, and the wall
        // clock can be set back meanwhile, so after a return to the foreground no clock can prove an
        // earlier snapshot recent: drop them from `latest(maxAgeMillis:)` and collect anew.
        foregroundObserver = NotificationCenter.default.addObserver(
            forName: Self.willEnterForeground, object: nil, queue: nil
        ) { [weak self] _ in
            self?.invalidate()
            self?.refresh()
        }
    }

    deinit {
        if let foregroundObserver {
            NotificationCenter.default.removeObserver(foregroundObserver)
        }
    }

    /**
     * Makes every snapshot collected so far, and every collection already running, ineligible for
     * `latest(maxAgeMillis:)` (`latest()` still returns them) until a collection started after this
     * call finishes. A running collection then no longer blocks `refresh` (the two-collection limit
     * still holds). Called automatically when the app returns to the foreground; call it yourself when
     * you know the values went out of date.
     */
    public func invalidate() {
        lock.lock()
        minEligibleGeneration = lastStartedGeneration + 1
        lock.unlock()
    }

    /// The most recent snapshot, or nil before the first one completes, however old it is. Does no
    /// system I/O; only takes a lock held for a few instructions.
    public func latest() -> Snapshot? {
        lock.lock()
        defer { lock.unlock() }
        return latestSnapshot
    }

    /**
     * The most recent snapshot if its collection started at most `maxAgeMillis` ago, else nil. Use
     * this in an ad request, and send the request without device features when it is nil.
     *
     * Age counts from the start of the collection, because the battery and screen are read then, so
     * a collection that took long is already old when it finishes. Age is the larger of two clocks:
     * the wall clock (which keeps running while the device sleeps) and uptime (which the user cannot
     * set back). A snapshot that seems to come from the future by the wall clock counts as too old.
     * Sleep together with a clock set back could fool both clocks, but the device sleeps only with the
     * app in the background, and returning to the foreground invalidates earlier snapshots.
     */
    public func latest(maxAgeMillis: Int64) -> Snapshot? {
        lock.lock()
        let eligible = latestGeneration >= minEligibleGeneration ? latestSnapshot : nil
        lock.unlock()
        guard let snapshot = eligible else { return nil }
        let wallAge = clock.epochMillis() - snapshot.startedAtMillis
        let now = clock.uptimeNanos()
        let uptimeAge = now >= snapshot.startedAtUptimeNanos
            ? Int64(clamping: (now - snapshot.startedAtUptimeNanos) / 1_000_000)
            : Int64.max
        guard wallAge >= 0 else { return nil }
        return max(wallAge, uptimeAge) <= maxAgeMillis ? snapshot : nil
    }

    /// True while some collection has run longer than the stall timeout. Useful for logging; the
    /// collector already handles it.
    public var isStalled: Bool {
        let now = clock.uptimeNanos()
        lock.lock()
        defer { lock.unlock() }
        return running.values.contains { isOverdue(startedAt: $0, now: now) }
    }

    /**
     * Starts collecting a new snapshot and returns true, or returns false if a collection is already
     * running (and has neither stalled nor been invalidated), or if `onDone` is given and too many
     * earlier callbacks have not returned (see below). Returns at once when called off the main thread; on the main
     * thread it first reads the battery and screen, which is a few UIKit property reads.
     *
     * `onDone` receives the snapshot this refresh collected and runs on `callbackQueue` (a global
     * background queue unless you pass e.g. `.main`), after the collector is ready for the next
     * refresh, so a slow `onDone` does not keep the collector busy. `onDone` must return quickly and
     * must never wait for the main thread while the main thread waits for it: a blocked callback holds
     * a thread of `callbackQueue` (and, on a serial queue, every callback behind it). As a guard against
     * such a bug, a refresh with an `onDone` returns false while `maxPendingCallbacks` earlier callbacks
     * have not returned yet. Prefer reading `latest(maxAgeMillis:)` over waiting for `onDone`.
     */
    @discardableResult
    public func refresh(
        callbackQueue: DispatchQueue = .global(qos: .utility),
        onDone: (@Sendable (Snapshot) -> Void)? = nil
    ) -> Bool {
        let startedUptime = clock.uptimeNanos()
        let startedEpoch = clock.epochMillis()
        lock.lock()
        // A running collection may get one companion once it has stalled or was started before `invalidate()`.
        let mayStart = running.isEmpty || (running.count == 1 && running.allSatisfy {
            isOverdue(startedAt: $0.value, now: startedUptime) || $0.key < minEligibleGeneration
        })
        guard mayStart, onDone == nil || pendingCallbacks < Self.maxPendingCallbacks else {
            lock.unlock()
            return false
        }
        lastStartedGeneration += 1
        let generation = lastStartedGeneration
        running[generation] = startedUptime
        if onDone != nil {
            pendingCallbacks += 1
        }
        lock.unlock()

        let start: @Sendable () -> Void = { [self] in
            let state = MainActor.assumeIsolated { provider.readMainThreadState() }
            DispatchQueue.global(qos: .utility).async {
                self.collect(
                    generation: generation, startedUptime: startedUptime, startedEpoch: startedEpoch,
                    mainThreadState: state, callbackQueue: callbackQueue, onDone: onDone
                )
            }
        }
        if Thread.isMainThread {
            start()
        } else {
            DispatchQueue.main.async(execute: start)
        }
        return true
    }

    private func collect(
        generation: UInt64,
        startedUptime: UInt64,
        startedEpoch: Int64,
        mainThreadState: MainThreadState,
        callbackQueue: DispatchQueue,
        onDone: (@Sendable (Snapshot) -> Void)?
    ) {
        let info = provider.getDeviceInfo(mainThreadState: mainThreadState)
        let finished = clock.uptimeNanos()
        let snapshot = Snapshot(
            info: info,
            startedAtMillis: startedEpoch,
            collectedAtMillis: clock.epochMillis(),
            durationMillis: Int64(clamping: (finished >= startedUptime ? finished - startedUptime : 0) / 1_000_000),
            startedAtUptimeNanos: startedUptime
        )
        lock.lock()
        running[generation] = nil
        if generation > latestGeneration {
            latestSnapshot = snapshot
            latestGeneration = generation
        }
        lock.unlock()
        if let onDone {
            callbackQueue.async {
                onDone(snapshot)
                self.lock.lock()
                self.pendingCallbacks -= 1
                self.lock.unlock()
            }
        }
    }

    private func isOverdue(startedAt: UInt64, now: UInt64) -> Bool {
        now >= startedAt && now - startedAt >= stallTimeoutNanos
    }
}

func currentEpochMillis() -> Int64 {
    Int64((Date().timeIntervalSince1970 * 1000).rounded(.down))
}
