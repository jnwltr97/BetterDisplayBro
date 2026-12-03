import Dispatch
import BetterDisplayBroCore
import Foundation
import XCTest

final class DDCOperationQueuesTests: XCTestCase {
    func testUnresponsiveEndpointDoesNotBlockAnotherMonitor() {
        let queues = DDCOperationQueues()
        let firstStarted = expectation(description: "First monitor transaction started")
        let firstFinished = expectation(description: "First monitor transaction finished")
        let secondFinished = expectation(description: "Second monitor remained responsive")
        let releaseFirst = DispatchSemaphore(value: 0)
        defer { releaseFirst.signal() }
        queues.enqueue(endpointID: 1) {
            firstStarted.fulfill()
            _ = releaseFirst.wait(timeout: .now() + 5)
            firstFinished.fulfill()
        }
        queues.enqueue(endpointID: 2) { secondFinished.fulfill() }
        wait(for: [firstStarted, secondFinished], timeout: 2)
        releaseFirst.signal()
        wait(for: [firstFinished], timeout: 2)
    }

    func testSameEndpointKeepsWholeTransactionsInSubmissionOrder() {
        let queues = DDCOperationQueues()
        let firstStarted = expectation(description: "Read/write/readback transaction started")
        let allFinished = expectation(description: "Queued transactions finished")
        let releaseFirst = DispatchSemaphore(value: 0)
        defer { releaseFirst.signal() }
        let events = TransactionEvents()
        queues.enqueue(endpointID: 7) {
            events.append(0)
            firstStarted.fulfill()
            _ = releaseFirst.wait(timeout: .now() + 5)
            events.append(1)
        }
        for value in 2...32 {
            queues.enqueue(endpointID: 7) {
                events.append(value)
                if value == 32 { allFinished.fulfill() }
            }
        }
        wait(for: [firstStarted], timeout: 2)
        XCTAssertEqual(events.values, [0], "Other commands cannot interleave inside a monitor transaction")
        releaseFirst.signal()
        wait(for: [allFinished], timeout: 2)
        XCTAssertEqual(events.values, Array(0...32))
    }
}

private final class TransactionEvents: @unchecked Sendable {
    private let lock = NSLock()
    private var storage: [Int] = []

    func append(_ value: Int) {
        lock.lock()
        storage.append(value)
        lock.unlock()
    }

    var values: [Int] {
        lock.lock()
        defer { lock.unlock() }
        return storage
    }
}
