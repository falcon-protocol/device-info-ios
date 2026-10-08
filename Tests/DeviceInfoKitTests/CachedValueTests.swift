import XCTest
@testable import DeviceInfoKit

final class CachedValueTests: XCTestCase {
    func testCachesTheFirstKnownValue() {
        var reads = 0
        let cached = CachedValue<Int> { reads += 1; return 42 }
        XCTAssertEqual(cached.get(), 42)
        XCTAssertEqual(cached.get(), 42)
        XCTAssertEqual(reads, 1)
    }

    func testReadsAgainWhileUnknown() {
        var results: [Int?] = [nil, nil, 7]
        var reads = 0
        let cached = CachedValue<Int> { reads += 1; return results.removeFirst() }
        XCTAssertNil(cached.get())
        XCTAssertNil(cached.get())
        XCTAssertEqual(cached.get(), 7)
        XCTAssertEqual(cached.get(), 7)
        XCTAssertEqual(reads, 3)
    }

    func testTheFirstStoredValueWinsWhenTwoReadsOverlap() {
        let slowReadStarted = DispatchSemaphore(value: 0)
        let releaseSlowRead = DispatchSemaphore(value: 0)
        let lock = NSLock()
        var reads = 0
        let cached = CachedValue<Int> {
            lock.lock()
            reads += 1
            let isFirst = reads == 1
            lock.unlock()
            if isFirst {
                slowReadStarted.signal()
                releaseSlowRead.wait()
                return 1
            }
            return 2
        }
        let slowDone = DispatchSemaphore(value: 0)
        let slowResult = ResultBox()
        DispatchQueue.global().async {
            slowResult.value = cached.get()
            slowDone.signal()
        }
        slowReadStarted.wait()
        XCTAssertEqual(cached.get(), 2, "a stalled first read does not block other callers")
        releaseSlowRead.signal()
        slowDone.wait()
        XCTAssertEqual(slowResult.value, 2, "the late read returns the value already stored instead of replacing it")
        XCTAssertEqual(cached.get(), 2)
    }
}

extension CachedValueTests {
    func testALateFailedReadReturnsTheValueAlreadyStored() {
        let slowReadStarted = DispatchSemaphore(value: 0)
        let releaseSlowRead = DispatchSemaphore(value: 0)
        let lock = NSLock()
        var reads = 0
        let cached = CachedValue<Int> {
            lock.lock()
            reads += 1
            let isFirst = reads == 1
            lock.unlock()
            if isFirst {
                slowReadStarted.signal()
                releaseSlowRead.wait()
                return nil // the slow read fails
            }
            return 42
        }
        let slowDone = DispatchSemaphore(value: 0)
        let slowResult = ResultBox()
        DispatchQueue.global().async {
            slowResult.value = cached.get()
            slowDone.signal()
        }
        slowReadStarted.wait()
        XCTAssertEqual(cached.get(), 42)
        releaseSlowRead.signal()
        slowDone.wait()
        XCTAssertEqual(slowResult.value, 42, "a failed read returns the value another caller already stored")
    }
}

/// Written by one thread before a semaphore signal, read by another after the wait.
private final class ResultBox: @unchecked Sendable {
    var value: Int?
}
