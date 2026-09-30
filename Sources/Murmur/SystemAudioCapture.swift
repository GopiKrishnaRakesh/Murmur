import Foundation
import ScreenCaptureKit
import AVFoundation
import CoreMedia

/// Captures system audio (other apps) and, on macOS 15+, the microphone too, via
/// ScreenCaptureKit — delivered as 16 kHz mono Float samples. Requires the
/// Screen Recording permission.
@available(macOS 13.0, *)
final class SystemAudioCapture: NSObject, SCStreamOutput, SCStreamDelegate {

    var onSystem: (([Float]) -> Void)?
    var onMic: (([Float]) -> Void)?

    private var stream: SCStream?
    private let audioQueue = DispatchQueue(label: "murmur.capture.sys")
    private let micQueue = DispatchQueue(label: "murmur.capture.mic")
    private var sysBuffers = 0, micBuffers = 0, sysSamples = 0, micSamples = 0

    var capturesMic: Bool { if #available(macOS 15.0, *) { return true } else { return false } }

    func start() async throws {
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: false)
        guard let display = content.displays.first else {
            throw NSError(domain: "Murmur", code: 10, userInfo: [NSLocalizedDescriptionKey: "No display available for audio capture."])
        }
        let filter = SCContentFilter(display: display, excludingApplications: [], exceptingWindows: [])

        let config = SCStreamConfiguration()
        config.capturesAudio = true
        config.sampleRate = 16_000
        config.channelCount = 1
        config.excludesCurrentProcessAudio = true
        // Keep the (unused) video path minimal.
        config.width = 2
        config.height = 2
        config.minimumFrameInterval = CMTime(value: 1, timescale: 1)
        if #available(macOS 15.0, *) {
            config.captureMicrophone = true
        }

        let stream = SCStream(filter: filter, configuration: config, delegate: self)
        try stream.addStreamOutput(self, type: .audio, sampleHandlerQueue: audioQueue)
        if #available(macOS 15.0, *) {
            try stream.addStreamOutput(self, type: .microphone, sampleHandlerQueue: micQueue)
        }
        try await stream.startCapture()
        self.stream = stream
        Log.write("SystemAudioCapture: started (mic=\(capturesMic))")
    }

    func stop() async {
        try? await stream?.stopCapture()
        stream = nil
        Log.write("SystemAudioCapture: stopped")
    }

    // MARK: - SCStreamOutput

    /// Target rate everything is normalized to before it reaches MeetingRecorder.
    private static let targetRate: Double = 16_000

    func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer, of type: SCStreamOutputType) {
        guard sampleBuffer.isValid else { return }
        let raw = Self.pcmFloats(from: sampleBuffer)
        guard !raw.samples.isEmpty else { return }

        // IMPORTANT: SCStreamConfiguration.sampleRate/channelCount only govern the
        // `.audio` (system) output. The `.microphone` output ignores it and delivers
        // the mic's native format (commonly 32/48 kHz) — resample or the two
        // streams silently desync and MeetingRecorder's mixing garbles the audio.
        let floats = raw.sampleRate == Self.targetRate
            ? raw.samples
            : Self.resample(raw.samples, from: raw.sampleRate, to: Self.targetRate)

        switch type {
        case .audio:
            sysBuffers += 1; sysSamples += floats.count
            if sysBuffers % 40 == 1 { Log.write("capture SYS: buffers=\(sysBuffers) samples=\(sysSamples) lastCount=\(floats.count) nativeRate=\(raw.sampleRate)") }
            onSystem?(floats)
        default:
            if #available(macOS 15.0, *), type == .microphone {
                micBuffers += 1; micSamples += floats.count
                if micBuffers % 40 == 1 { Log.write("capture MIC: buffers=\(micBuffers) samples=\(micSamples) lastCount=\(floats.count) nativeRate=\(raw.sampleRate)") }
                onMic?(floats)
            }
        }
    }

    /// Simple linear-interpolation resampler — sufficient fidelity for speech-to-text.
    /// Internal (not private) so it's directly unit-testable via @testable import.
    static func resample(_ samples: [Float], from srcRate: Double, to dstRate: Double) -> [Float] {
        guard srcRate > 0, dstRate > 0, srcRate != dstRate, !samples.isEmpty else { return samples }
        let ratio = srcRate / dstRate
        let outCount = max(1, Int(Double(samples.count) / ratio))
        var out = [Float](); out.reserveCapacity(outCount)
        for i in 0..<outCount {
            let srcPos = Double(i) * ratio
            let idx = Int(srcPos)
            let frac = Float(srcPos - Double(idx))
            if idx + 1 < samples.count {
                out.append(samples[idx] * (1 - frac) + samples[idx + 1] * frac)
            } else if idx < samples.count {
                out.append(samples[idx])
            }
        }
        return out
    }

    func stream(_ stream: SCStream, didStopWithError error: Error) {
        Log.write("SystemAudioCapture: stream error \(error)")
    }

    // MARK: - PCM extraction

    /// Extracted mono samples plus the format's ACTUAL sample rate (never assumed).
    private static func pcmFloats(from sb: CMSampleBuffer) -> (samples: [Float], sampleRate: Double) {
        guard let fmt = CMSampleBufferGetFormatDescription(sb),
              let asbd = CMAudioFormatDescriptionGetStreamBasicDescription(fmt)?.pointee else { return ([], targetRate) }

        var abl = AudioBufferList()
        var block: CMBlockBuffer?
        let status = CMSampleBufferGetAudioBufferListWithRetainedBlockBuffer(
            sb,
            bufferListSizeNeededOut: nil,
            bufferListOut: &abl,
            bufferListSize: MemoryLayout<AudioBufferList>.size,
            blockBufferAllocator: nil,
            blockBufferMemoryAllocator: nil,
            flags: kCMSampleBufferFlag_AudioBufferList_Assure16ByteAlignment,
            blockBufferOut: &block
        )
        guard status == noErr, block != nil else { return ([], asbd.mSampleRate) }

        let buffers = UnsafeMutableAudioBufferListPointer(&abl)
        guard let first = buffers.first, let mData = first.mData else { return ([], asbd.mSampleRate) }

        let isFloat = asbd.mFormatFlags & kAudioFormatFlagIsFloat != 0
        let channels = max(1, Int(asbd.mChannelsPerFrame))
        guard isFloat else { return ([], asbd.mSampleRate) }   // SCStream audio is Float32

        let count = Int(first.mDataByteSize) / MemoryLayout<Float>.size
        let ptr = mData.assumingMemoryBound(to: Float.self)
        let interleaved = Array(UnsafeBufferPointer(start: ptr, count: count))

        if channels <= 1 { return (interleaved, asbd.mSampleRate) }
        // Downmix interleaved multi-channel to mono.
        var mono = [Float](); mono.reserveCapacity(count / channels)
        var i = 0
        while i + channels <= count {
            var s: Float = 0
            for c in 0..<channels { s += interleaved[i + c] }
            mono.append(s / Float(channels))
            i += channels
        }
        return (mono, asbd.mSampleRate)
    }
}
