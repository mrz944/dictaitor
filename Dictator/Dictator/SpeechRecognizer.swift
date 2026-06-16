import AVFoundation
import FluidAudio
import Speech
import UIKit

@MainActor
class SpeechRecognizer: ObservableObject {
    @Published var transcript = ""
    @Published var isRecording = false
    @Published var copied = false
    @Published var error: String?
    @Published var isLoading = false

    private var audioEngine = AVAudioEngine()
    private var models: AsrModels?
    private var audioSamples: [Float] = []

    // Apple Speech for live partial results
    private var speechRecognizer = SFSpeechRecognizer(locale: Locale(identifier: "pl-PL"))
    private var recognitionRequest: SFSpeechAudioBufferRecognitionRequest?
    private var recognitionTask: SFSpeechRecognitionTask?

    func loadModel() {
        guard models == nil else { return }
        isLoading = true
        Task.detached {
            do {
                let models = try await AsrModels.downloadAndLoad(version: .v3)
                await MainActor.run {
                    self.models = models
                    self.isLoading = false
                }
            } catch {
                await MainActor.run {
                    self.error = "Model load failed: \(error.localizedDescription)"
                    self.isLoading = false
                }
            }
        }

        SFSpeechRecognizer.requestAuthorization { _ in }
    }

    func start() {
        guard models != nil else {
            error = "Model not loaded"
            return
        }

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

        // Set up Apple Speech for live display
        recognitionRequest = SFSpeechAudioBufferRecognitionRequest()
        recognitionRequest?.shouldReportPartialResults = true

        recognitionTask = speechRecognizer?.recognitionTask(with: recognitionRequest!) { [weak self] result, _ in
            Task { @MainActor in
                guard let self else { return }
                if let result {
                    self.transcript = result.bestTranscription.formattedString
                }
            }
        }

        let inputNode = audioEngine.inputNode
        let recordingFormat = inputNode.outputFormat(forBus: 0)

        // Tap: feed both Apple Speech (live) and accumulate samples for Parakeet (final)
        let targetFormat = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 16000, channels: 1, interleaved: false)!
        let converter = AVAudioConverter(from: recordingFormat, to: targetFormat)!

        inputNode.installTap(onBus: 0, bufferSize: 1024, format: recordingFormat) { [weak self] buffer, _ in
            guard let self else { return }

            // Feed Apple Speech for real-time display
            self.recognitionRequest?.append(buffer)

            // Convert and accumulate for Parakeet
            let frameCount = AVAudioFrameCount(Double(buffer.frameLength) * 16000.0 / recordingFormat.sampleRate)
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
        recognitionRequest?.endAudio()
        recognitionTask?.cancel()
        recognitionTask = nil
        recognitionRequest = nil
        isRecording = false

        // Run Parakeet v3 for final accurate transcription
        guard let models, !audioSamples.isEmpty else { return }
        let samples = audioSamples

        Task.detached {
            do {
                let manager = AsrManager(config: .default, models: models)
                var state = TdtDecoderState.make()
                let result = try await manager.transcribe(samples, decoderState: &state)
                await MainActor.run {
                    self.transcript = result.text
                    UIPasteboard.general.string = result.text
                    self.copied = true
                }
                try? await Task.sleep(nanoseconds: 2_000_000_000)
                await MainActor.run {
                    self.copied = false
                }
            } catch {
                await MainActor.run {
                    // Keep Apple Speech result if Parakeet fails
                    if !self.transcript.isEmpty {
                        UIPasteboard.general.string = self.transcript
                        self.copied = true
                    }
                    self.error = "Parakeet refinement failed: \(error.localizedDescription)"
                }
            }
        }
    }
}
