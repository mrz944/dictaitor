import SwiftUI

struct ContentView: View {
    @StateObject private var recognizer = SpeechRecognizer()

    var body: some View {
        VStack(spacing: 32) {
            Text("Dictaitor")
                .font(.largeTitle.bold())

            ScrollView {
                if recognizer.transcript.isEmpty {
                    if recognizer.isRecording {
                        HStack(spacing: 8) {
                            ProgressView()
                            Text("Listening...")
                                .foregroundColor(.secondary)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding()
                    } else {
                        Text("Tap the button and speak...")
                            .foregroundColor(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding()
                    }
                } else {
                    Text(recognizer.transcript)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding()
                }
            }
            .frame(maxHeight: 300)
            .background(Color(.systemGray6))
            .cornerRadius(12)

            if recognizer.isLoading {
                ProgressView("Loading Parakeet v3 model...")
            }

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

            if recognizer.copied {
                Label("Copied to clipboard", systemImage: "checkmark.circle.fill")
                    .foregroundColor(.green)
                    .transition(.opacity)
            }

            if let error = recognizer.error {
                Text(error)
                    .foregroundColor(.red)
                    .font(.caption)
            }
        }
        .padding()
        .animation(.easeInOut, value: recognizer.copied)
        .animation(.easeInOut, value: recognizer.isRecording)
        .onAppear {
            recognizer.loadModel()
        }
    }
}
