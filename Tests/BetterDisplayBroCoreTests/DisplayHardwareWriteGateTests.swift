import BetterDisplayBroCore
import BetterDisplayBroVirtual
import Foundation
import XCTest

final class DisplayHardwareWriteGateTests: XCTestCase {
    func testPreviewBetweenMonitorReadAndFinalSetInvalidatesQueuedPermit() throws {
        let gate = DisplayHardwareWriteGate()
        let permit = try XCTUnwrap(gate.writePermit())
        let readCompleted = expectation(description: "Mock DDC read complete")
        let writeChecked = expectation(description: "Final mock write checked")
        let resumeTransport = DispatchSemaphore(value: 0)
        DDCOperationQueues().enqueue(endpointID: 7) {
            readCompleted.fulfill()
            guard resumeTransport.wait(timeout: .now() + 5) == .success else { return }
            do {
                try permit.perform { XCTFail("The superseded command reached the hardware") }
                XCTFail("A preview must revoke the prior permit")
            } catch { XCTAssertTrue(error is CancellationError) }
            writeChecked.fulfill()
        }
        wait(for: [readCompleted], timeout: 2)
        let reservation = try XCTUnwrap(gate.reserveConfiguration())
        gate.setPreviewBlocked(true)
        reservation.release()
        XCTAssertNil(gate.writePermit())
        gate.setPreviewBlocked(false)
        resumeTransport.signal()
        wait(for: [writeChecked], timeout: 2)
        XCTAssertNotNil(gate.writePermit())
    }

    func testPreviewCannotStartWhileASetIsAlreadyInFlight() throws {
        let gate = DisplayHardwareWriteGate()
        let permit = try XCTUnwrap(gate.writePermit())
        let entered = expectation(description: "Mock DDC write in flight")
        let done = expectation(description: "Mock transport released")
        let release = DispatchSemaphore(value: 0)
        DDCOperationQueues().enqueue(endpointID: 7) {
            do {
                try permit.perform {
                    entered.fulfill()
                    _ = release.wait(timeout: .now() + 5)
                }
            } catch { XCTFail("Unexpected transport error: \(error)") }
            done.fulfill()
        }
        wait(for: [entered], timeout: 2)
        XCTAssertNil(gate.reserveConfiguration())
        release.signal()
        wait(for: [done], timeout: 2)
        let reservation = try XCTUnwrap(gate.reserveConfiguration())
        XCTAssertNil(gate.writePermit())
        reservation.release()
    }

    func testNativeRegistrySourcesMustIdentifyTheSameEntry() {
        XCTAssertTrue(DCPhysicalRegistryIDsAgree(7, 7))
        XCTAssertTrue(DCPhysicalRegistryIDsAgree(7, 0))
        XCTAssertFalse(DCPhysicalRegistryIDsAgree(7, 8))
        XCTAssertFalse(DCPhysicalRegistryIDsAgree(0, 8))
        XCTAssertFalse(DCPhysicalRegistryIDsAgree(0, 0))
    }
}
