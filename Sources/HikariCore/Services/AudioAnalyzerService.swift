import Accelerate
import AVFoundation
import CoreMedia
import Foundation
import ScreenCaptureKit

/// Audio-reactive analyzer supporting both system audio loopback (ScreenCaptureKit, no mic required)
/// and microphone/input fallback via AVAudioEngine.
@MainActor
final class AudioAnalyzerService: NSObject, SCStreamOutput {
    var onBandsUpdated: (([Float], Float) -> Void)?

    private let engine = AVAudioEngine()
    private var scStream: SCStream?
    private let scQueue = DispatchQueue(label: "local.osman.hikari.audio", qos: .userInteractive)
    private var isRunning = false
    private var activeSource: AudioCaptureSource = .systemAudio
    private let bandCount = 48
    private var smoothedBands: [Float]

    override init() {
        smoothedBands = [Float](repeating: 0, count: 48)
        super.init()
    }

    func start(source: AudioCaptureSource = .systemAudio) {
        if isRunning && activeSource == source { return }
        stop()
        activeSource = source
        isRunning = true

        switch source {
        case .systemAudio:
            Task { [weak self] in
                let started = await self?.startScreenCaptureAudio() ?? false
                if !started, let self, self.isRunning, self.activeSource == .systemAudio {
                    // Graceful fallback to microphone input when SCK permission isn't granted
                    self.startMicrophoneInput()
                }
            }
        case .microphone:
            startMicrophoneInput()
        }
    }

    func stop() {
        guard isRunning else { return }
        isRunning = false

        if let stream = scStream {
            scStream = nil
            Task { try? await stream.stopCapture() }
        }
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()

        smoothedBands = [Float](repeating: 0, count: bandCount)
        onBandsUpdated?(smoothedBands, 0)
    }

    private func startScreenCaptureAudio() async -> Bool {
        do {
            let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: false)
            guard let display = content.displays.first else { return false }
            let filter = SCContentFilter(display: display, excludingWindows: [])
            let config = SCStreamConfiguration()
            config.capturesAudio = true
            config.excludesCurrentProcessAudio = true
            config.sampleRate = 48_000
            config.channelCount = 2
            // Minimal video dimensions because ScreenCaptureKit requires non-zero video config
            config.width = 2
            config.height = 2
            config.minimumFrameInterval = CMTime(value: 1, timescale: 1)

            let stream = SCStream(filter: filter, configuration: config, delegate: nil)
            try stream.addStreamOutput(self, type: .audio, sampleHandlerQueue: scQueue)
            try await stream.startCapture()
            self.scStream = stream
            return true
        } catch {
            return false
        }
    }

    private func startMicrophoneInput() {
        let inputNode = engine.inputNode
        let format = inputNode.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else { return }

        inputNode.removeTap(onBus: 0)
        inputNode.installTap(onBus: 0, bufferSize: 512, format: format) { [weak self] buffer, _ in
            guard let self, let channelData = buffer.floatChannelData?[0] else { return }
            self.processSamples(channelData, count: Int(buffer.frameLength), gain: 6.0)
        }

        do {
            try engine.start()
        } catch {
            inputNode.removeTap(onBus: 0)
        }
    }

    nonisolated func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer, of type: SCStreamOutputType) {
        guard type == .audio, sampleBuffer.isValid else { return }
        var blockBuffer: CMBlockBuffer?
        var audioBufferList = AudioBufferList()
        let status = CMSampleBufferGetAudioBufferListWithRetainedBlockBuffer(
            sampleBuffer,
            bufferListSizeNeededOut: nil,
            bufferListOut: &audioBufferList,
            bufferListSize: MemoryLayout<AudioBufferList>.size,
            blockBufferAllocator: nil,
            blockBufferMemoryAllocator: nil,
            flags: 0,
            blockBufferOut: &blockBuffer
        )
        guard status == noErr,
              let data = audioBufferList.mBuffers.mData else { return }
        let floatCount = Int(audioBufferList.mBuffers.mDataByteSize) / MemoryLayout<Float>.size
        guard floatCount > 0 else { return }
        let floats = data.assumingMemoryBound(to: Float.self)
        processSamples(floats, count: floatCount, gain: 3.5)
    }

    nonisolated private func processSamples(_ ptr: UnsafePointer<Float>, count: Int, gain: Float) {
        guard count > 0 else { return }
        let totalBands = 48
        var rms: Float = 0
        vDSP_rmsqv(ptr, 1, &rms, vDSP_Length(count))
        let energy = min(max(rms * gain, 0), 1)

        var bands = [Float](repeating: 0, count: totalBands)
        let chunk = max(1, count / totalBands)
        for i in 0..<totalBands {
            let start = i * chunk
            let len = min(chunk, count - start)
            if len > 0 {
                var mag: Float = 0
                vDSP_rmsqv(ptr.advanced(by: start), 1, &mag, vDSP_Length(len))
                bands[i] = min(max(mag * gain * 1.25, 0), 1)
            }
        }

        Task { @MainActor [weak self] in
            guard let self, self.isRunning else { return }
            for i in 0..<self.bandCount {
                self.smoothedBands[i] = self.smoothedBands[i] * 0.65 + bands[i] * 0.35
            }
            self.onBandsUpdated?(self.smoothedBands, energy)
        }
    }
}
