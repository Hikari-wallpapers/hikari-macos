import Accelerate
import AVFoundation
import CoreMedia
import Foundation
import ScreenCaptureKit

struct AudioAnalysisFrame: Equatable, Sendable {
    var bands: [Float]
    var energy: Float
    var bass: Float
    var mid: Float
    var treble: Float
    var beatPulse: Float
}

/// Real FFT frequency analyzer (Accelerate vDSP_fft_zrip) with Hann window, Bass/Mid/Treble split,
/// AGC normalization, and beat-pulse detection. Supports ScreenCaptureKit loopback + mic fallback.
@MainActor
final class AudioAnalyzerService: NSObject, SCStreamOutput {
    var onBandsUpdated: (([Float], Float) -> Void)?
    var onFrameUpdated: ((AudioAnalysisFrame) -> Void)?

    private let engine = AVAudioEngine()
    private var scStream: SCStream?
    private let scQueue = DispatchQueue(label: "local.osman.hikari.audio", qos: .userInteractive)
    private var isRunning = false
    private var activeSource: AudioCaptureSource = .systemAudio
    private let bandCount = 48
    private var smoothedBands: [Float]
    private var runningPeak: Float = 0.25
    private var prevBass: Float = 0.0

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
        runningPeak = 0.25
        prevBass = 0.0
        onBandsUpdated?(smoothedBands, 0)
    }

    /// Pure FFT helper exposed for unit testing (computes Bass/Mid/Treble + 48 log-like bands).
    nonisolated static func computeFFTFrame(samples: [Float], sampleRate: Float = 48_000, bandCount: Int = 48) -> AudioAnalysisFrame {
        let n = 512
        var windowed = [Float](repeating: 0, count: n)
        let copyCount = min(n, samples.count)
        if copyCount > 0 {
            var window = [Float](repeating: 0, count: n)
            vDSP_hann_window(&window, vDSP_Length(n), Int32(vDSP_HANN_NORM))
            for i in 0..<copyCount {
                windowed[i] = samples[i] * window[i]
            }
        }

        let halfN = n / 2
        let log2n = vDSP_Length(log2(Double(n)))
        var real = [Float](repeating: 0, count: halfN)
        var imag = [Float](repeating: 0, count: halfN)
        var mags = [Float](repeating: 0, count: halfN)

        if let setup = vDSP_create_fftsetup(log2n, FFTRadix(kFFTRadix2)) {
            defer { vDSP_destroy_fftsetup(setup) }
            real.withUnsafeMutableBufferPointer { rPtr in
                imag.withUnsafeMutableBufferPointer { iPtr in
                    var split = DSPSplitComplex(realp: rPtr.baseAddress!, imagp: iPtr.baseAddress!)
                    windowed.withUnsafeBufferPointer { wPtr in
                        wPtr.baseAddress!.withMemoryRebound(to: DSPComplex.self, capacity: halfN) { cPtr in
                            vDSP_ctoz(cPtr, 2, &split, 1, vDSP_Length(halfN))
                        }
                    }
                    vDSP_fft_zrip(setup, &split, 1, log2n, FFTDirection(FFT_FORWARD))
                    vDSP_zvabs(&split, 1, &mags, 1, vDSP_Length(halfN))
                }
            }
        }

        let hzPerBin = sampleRate / Float(n)
        func avgRange(lowHz: Float, highHz: Float) -> Float {
            let start = max(1, Int(lowHz / hzPerBin))
            let end = min(halfN - 1, max(start + 1, Int(highHz / hzPerBin)))
            var sum: Float = 0
            for i in start..<end { sum += mags[i] }
            return min(1.0, (sum / Float(max(1, end - start))) * 0.08)
        }

        let bass = avgRange(lowHz: 20, highHz: 250)
        let mid = avgRange(lowHz: 250, highHz: 2500)
        let treble = avgRange(lowHz: 2500, highHz: 14000)

        var bands = [Float](repeating: 0, count: bandCount)
        let binsPerBand = max(1, halfN / bandCount)
        for i in 0..<bandCount {
            let start = i * binsPerBand
            let end = min(halfN, start + binsPerBand)
            var sum: Float = 0
            for b in start..<end { sum += mags[b] }
            bands[i] = min(1.0, (sum / Float(max(1, end - start))) * 0.08)
        }

        let energy = min(1.0, bass * 0.5 + mid * 0.35 + treble * 0.15)
        return AudioAnalysisFrame(bands: bands, energy: energy, bass: bass, mid: mid, treble: treble, beatPulse: 0)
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
            let count = Int(buffer.frameLength)
            let arr = Array(UnsafeBufferPointer(start: channelData, count: min(512, count)))
            self.processBuffer(arr, sampleRate: Float(format.sampleRate))
        }

        do { try engine.start() }
        catch { inputNode.removeTap(onBus: 0) }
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
        guard status == noErr, let data = audioBufferList.mBuffers.mData else { return }
        let floatCount = Int(audioBufferList.mBuffers.mDataByteSize) / MemoryLayout<Float>.size
        guard floatCount > 0 else { return }
        let ptr = data.assumingMemoryBound(to: Float.self)
        let arr = Array(UnsafeBufferPointer(start: ptr, count: min(512, floatCount)))
        processBuffer(arr, sampleRate: 48_000)
    }

    nonisolated private func processBuffer(_ samples: [Float], sampleRate: Float) {
        let frame = Self.computeFFTFrame(samples: samples, sampleRate: sampleRate, bandCount: 48)
        Task { @MainActor [weak self] in
            guard let self, self.isRunning else { return }
            // AGC peak tracking
            self.runningPeak = max(0.18, max(self.runningPeak * 0.992, frame.energy))
            let gain = min(3.0, 0.85 / self.runningPeak)
            for i in 0..<self.bandCount {
                let target = min(1.0, frame.bands[i] * gain)
                self.smoothedBands[i] = self.smoothedBands[i] * 0.62 + target * 0.38
            }
            let normBass = min(1.0, frame.bass * gain)
            let beat = max(0.0, normBass - self.prevBass - 0.08) * 3.0
            self.prevBass = normBass * 0.8 + self.prevBass * 0.2
            let outFrame = AudioAnalysisFrame(
                bands: self.smoothedBands,
                energy: min(1.0, frame.energy * gain),
                bass: normBass,
                mid: min(1.0, frame.mid * gain),
                treble: min(1.0, frame.treble * gain),
                beatPulse: min(1.0, beat)
            )
            self.onBandsUpdated?(outFrame.bands, outFrame.energy)
            self.onFrameUpdated?(outFrame)
        }
    }
}
