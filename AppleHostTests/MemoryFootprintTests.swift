#if os(macOS)
import Darwin
import XCTest
@testable import Noirpx

final class MemoryFootprintTests: XCTestCase {
    func testTouching256MBRaisesCurrentFootprintAndPeakStaysAtOrAboveCurrent() throws {
        let length = 256 << 20
        let before = try MemoryFootprint.read()
        let memory = UnsafeMutableRawPointer.allocate(byteCount: length, alignment: Int(getpagesize()))
        defer { memory.deallocate() }
        memset(memory, 0xA5, length)
        let after = try MemoryFootprint.read()

        XCTAssertGreaterThanOrEqual(after.currentBytes - before.currentBytes, 200_000_000)
        XCTAssertGreaterThanOrEqual(before.peakBytes, before.currentBytes)
        XCTAssertGreaterThanOrEqual(after.peakBytes, after.currentBytes)
        XCTAssertGreaterThanOrEqual(after.peakBytes, before.peakBytes)
        // Read back, so the writes cannot be optimised away.
        XCTAssertEqual(memory.load(fromByteOffset: length - 1, as: UInt8.self), 0xA5)
    }

    func testKernelFailureIsAnExplicitError() {
        XCTAssertThrowsError(try MemoryFootprint.read { _, _ in KERN_FAILURE }) { error in
            XCTAssertEqual(error as? MemoryFootprint.ReadError, .kernel(KERN_FAILURE))
            XCTAssertTrue("\(error)".contains("TASK_VM_INFO"), "\(error)")
        }
    }

    func testReplyWithoutThePeakFieldIsTruncated() {
        let needed = MemoryFootprint.requiredCount
        XCTAssertThrowsError(try MemoryFootprint.read { _, count in
            count.pointee = needed - 1
            return KERN_SUCCESS
        }) { error in
            XCTAssertEqual(error as? MemoryFootprint.ReadError, .truncated(count: needed - 1, needed: needed))
            XCTAssertTrue("\(error)".contains("TASK_VM_INFO"), "\(error)")
        }
    }

    func testZeroFootprintIsRejected() {
        XCTAssertThrowsError(try MemoryFootprint.read { _, _ in KERN_SUCCESS }) { error in
            XCTAssertEqual(error as? MemoryFootprint.ReadError, .notPositive(current: 0, peak: 0))
            XCTAssertTrue("\(error)".contains("TASK_VM_INFO"), "\(error)")
        }
    }
}
#endif
