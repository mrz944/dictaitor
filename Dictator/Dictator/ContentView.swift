import SwiftUI

struct ContentView: View {
    @StateObject private var recognizer = SpeechRecognizer()

    var body: some View {
        VStack(spacing: 32) {
            Text("Dictator")
                .font(.largeTitle.bold())

            ScrollView {
                Text(recognizer.transcript.isEmpty ? "Tap the button and speak..." : recognizer.transcript)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding()
            }
            .frame(maxHeight: 300)
            .background(Color(.systemGray6))
            .cornerRadius(12)

            if recognizer.isLoading {
                ProgressView("Loading Parakeet v3 model...")
            }

            HStack(spacing: 20) {
                Button {
                    if recognizer.isRecording {
                        recognizer.stop()
                    } else {
                        recognizer.start()
                    }
                } label: {
                    Image(systemName: recognizer.isRecording ? "stop.circle.fill" : "mic.circle.fill")
                        .font(.system(size: 64))
                        .foregroundColor(recognizer.isRecording ? .red : .blue)
                }
                .disabled(recognizer.isLoading)

                Button {
                    UIPasteboard.general.string = recognizer.transcript
                    recognizer.copied = true
                    DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
                        recognizer.copied = false
                    }
                } label: {
                    Image(systemName: recognizer.copied ? "checkmark.circle.fill" : "doc.on.doc")
                        .font(.system(size: 44))
                        .foregroundColor(recognizer.copied ? .green : .secondary)
                }
                .disabled(recognizer.transcript.isEmpty)
            }

            if let error = recognizer.error {
                Text(error)
                    .foregroundColor(.red)
                    .font(.caption)
            }
        }
        .padding()
        .onAppear {
            recognizer.loadModel()
        }
    }
}
