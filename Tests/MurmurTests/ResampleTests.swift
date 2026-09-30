import XCTest
@testable import Murmur

/// Regression coverage for the mic/system-audio sample-rate desync bug: macOS
/// delivers the microphone sub-stream at its native rate (not the requested
/// 16kHz), and MeetingRecorder's mixing silently garbled audio when the two
/// streams drifted out of sync. These tests lock in the resampler's correctness.
@available(macOS 13.0, *)
final class ResampleTests: XCTestCase {

    func testSameRatePassesThroughUnchanged() {
        let samples: [Float] = [0, 1, 2, 3, 4]
        let out = SystemAudioCapture.resample(samples, from: 16_000, to: 16_000)
        XCTAssertEqual(out, samples)
    }

    func testEmptyInputReturnsEmpty() {
        let out = SystemAudioCapture.resample([], from: 44_100, to: 16_000)
        XCTAssertTrue(out.isEmpty)
    }

    func testInvalidRatesReturnInputUnchanged() {
        let samples: [Float] = [1, 2, 3]
        XCTAssertEqual(SystemAudioCapture.resample(samples, from: 0, to: 16_000), samples)
        XCTAssertEqual(SystemAudioCapture.resample(samples, from: 16_000, to: 0), samples)
    }

    func testDownsampleHalvesSampleCount() {
        // Exactly the real-world bug scenario: mic arrives at 32kHz, must land at 16kHz.
        let samples = (0..<100).map { Float($0) }
        let out = SystemAudioCapture.resample(samples, from: 32_000, to: 16_000)
        XCTAssertEqual(out.count, 50)
    }

    func testDownsampleContentIsCorrectForLinearRamp() {
        let samples = (0..<100).map { Float($0) }
        let out = SystemAudioCapture.resample(samples, from: 32_000, to: 16_000)
        // ratio = 2.0, so output[j] should land exactly on samples[2j] (frac == 0).
        XCTAssertEqual(out[0], 0)
        XCTAssertEqual(out[1], 2)
        XCTAssertEqual(out[25], 50)
        XCTAssertEqual(out[49], 98)
    }

    func testUpsampleDoublesSampleCountApproximately() {
        let samples = (0..<100).map { Float($0) }
        let out = SystemAudioCapture.resample(samples, from: 8_000, to: 16_000)
        XCTAssertEqual(out.count, 200)
    }

    func testUpsampleInterpolatesBetweenPoints() {
        let samples = (0..<10).map { Float($0) }
        let out = SystemAudioCapture.resample(samples, from: 8_000, to: 16_000)
        // ratio = 0.5: out[0]=samples[0]=0, out[1]=interp(samples[0],samples[1],0.5)=0.5, out[2]=samples[1]=1
        XCTAssertEqual(out[0], 0, accuracy: 0.0001)
        XCTAssertEqual(out[1], 0.5, accuracy: 0.0001)
        XCTAssertEqual(out[2], 1, accuracy: 0.0001)
    }

    func testOutputNeverExceedsSourceBounds() {
        // Regression guard: interpolation must never read/produce garbage past
        // the end of the input array.
        let samples: [Float] = [1, 2, 3]
        let out = SystemAudioCapture.resample(samples, from: 48_000, to: 16_000)
        XCTAssertFalse(out.isEmpty)
        for v in out { XCTAssertTrue(v.isFinite) }
    }
}
