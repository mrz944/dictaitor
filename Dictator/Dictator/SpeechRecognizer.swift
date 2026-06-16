import AVFoundation
import FluidAudio

@MainActor
class SpeechRecognizer: ObservableObject {
    @Published var transcript = ""
    @Published var isRecording = false
    @Published var copied = false
    @Published var error: String?
    @Published var isLoading = false

    private var audioEngine = AVAudioEngine()
    private var asrManager: AsrManager?
    private var audioSamples: [Float] = []

    func loadModel() {
        guard asrManager == nil else { return }
        isLoading = true
        Task.detached {
            do {
                let models = try await AsrModels.downloadAndLoad(version: .v3)
                let manager = AsrManager(config: .default, models: models)
                await MainActor.run {
                    self.asrManager = manager
                    self.isLoading = false
                }
            } catch {
                await MainActor.run {
                    self.error = "Model load failed: \(error.localizedDescription)"
                    self.isLoading = false
                }
            }
        }
    }

    func start() {
        error = nil
        transcript = ""
        audioSamples = []

        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.record, mode: .measurement, options: .duckOthers)
            try session.setActive(true, options: .notifyOthersOnDeactivation)
        } catch {
            self.error = "Audio session error: \(error.localizedDescription)"
            return
        }

        let inputNode = audioEngine.inputNode
        let outputFormat = inputNode.outputFormat(forBus: 0)
        let targetFormat = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 16000, channels: 1, interleaved: false)!

        guard let converter = AVAudioConverter(from: outputFormat, to: targetFormat) else {
            self.error = "Cannot create audio converter"
            return
        }

        inputNode.installTap(onBus: 0, bufferSize: 4096, format: outputFormat) { [weak self] buffer, _ in
            guard let self else { return }

            let frameCount = AVAudioFrameCount(Double(buffer.frameLength) * 16000.0 / outputFormat.sampleRate)
            guard let convertedBuffer = AVAudioPCMBuffer(pcmFormat: targetFormat, frameCapacity: frameCount) else { return }

            var error: NSError?
            converter.convert(to: convertedBuffer, error: &error) { _, outStatus in
                outStatus.pointee = .haveData
                return buffer
            }

            if let channelData = convertedBuffer.floatChannelData?[0] {
                let samples = Array(UnsafeBufferPointer(start: channelData, count: Int(convertedBuffer.frameLength)))
                Task { @MainActor in
                    self.audioSamples.append(contentsOf: samples)
                }
            }
        }

        do {
            audioEngine.prepare()
            try audioEngine.start()
            isRecording = true
        } catch {
            self.error = "Audio engine error: \(error.localizedDescription)"
        }
    }

    func stop() {
        audioEngine.stop()
        audioEngine.inputNode.removeTap(onBus: 0)
        isRecording = false
        transcribe()
    }

    private func transcribe() {
        guard let asrManager, !audioSamples.isEmpty else {
            error = "No audio or model not loaded"
            return
        }

        let samples = audioSamples
        Task.detached {
            do {
                var state = TdtDecoderState.make()
                let result = try await asrManager.transcribe(samples, decoderState: &state)
                await MainActor.run {
                    self.transcript = result.text
                }
            } catch {
                await MainActor.run {
                    self.error = "Transcription failed: \(error.localizedDescription)"
                }
            }
        }
    }
}
