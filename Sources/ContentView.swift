import SwiftUI

struct ScanResult: Identifiable {
    let id = UUID()
    let recognizedText: String
    let answer: String
    let date = Date()
}

struct ContentView: View {
    @State private var apiKey: String = KeychainStore.load(key: "anthropic_api_key") ?? ""
    @StateObject private var controller = ScanController()

    var body: some View {
        VStack(spacing: 16) {
            Text("ScanSpeak")
                .font(.largeTitle.bold())

            if (KeychainStore.load(key: "anthropic_api_key") ?? "").isEmpty {
                Text("One-time setup")
                    .foregroundStyle(.secondary)
                SecureField("Anthropic API key", text: $apiKey)
                    .textFieldStyle(.roundedBorder)
                    .padding(.horizontal)
                Button("Save key and start") {
                    KeychainStore.save(key: "anthropic_api_key", value: apiKey)
                    controller.start()
                }
                .buttonStyle(.borderedProminent)
            } else {
                Text("Hold the camera steady on text \u{2014} it answers automatically. No tapping needed.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal)

                List(controller.results.reversed()) { result in
                    VStack(alignment: .leading, spacing: 6) {
                        Text(result.answer)
                            .font(.body)
                        Text(result.recognizedText)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                        Text(result.date, style: .time)
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                    }
                    .padding(.vertical, 4)
                }
                .listStyle(.plain)
            }
        }
        .padding(.top)
        .onAppear { if !apiKey.isEmpty { controller.start() } }
    }
}

/// Wires the camera's OCR, the AI call, and a silent haptic cue together.
/// Capture is fully automatic (no voice, no button) and the answer shows up
/// as text in the list — nothing is spoken.
final class ScanController: ObservableObject {
    @Published var results: [ScanResult] = []

    private let camera = CameraTextService()
    private let haptic = HapticCue()
    private var isBusy = false

    func start() {
        camera.onStableText = { [weak self] text in self?.handle(recognizedText: text) }
        camera.requestPermissionAndStart()
    }

    private func handle(recognizedText: String) {
        guard !isBusy else { return }
        isBusy = true
        haptic.tap(.heard)

        Task { @MainActor in
            do {
                let answer = try await AIClient.ask(about: recognizedText)
                haptic.tap(.answered)
                results.append(ScanResult(recognizedText: recognizedText, answer: answer))
            } catch {
                results.append(ScanResult(recognizedText: recognizedText, answer: error.localizedDescription))
            }
            // Brief cooldown so the same held-up page doesn't re-fire every frame.
            try? await Task.sleep(nanoseconds: 2_000_000_000)
            isBusy = false
        }
    }
}
