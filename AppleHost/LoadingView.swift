import SwiftUI

/// Full-screen loading overlay shown before the first valid `RenderFrame` is
/// published. Text only: no spinner or animation. Dismisses automatically when
/// `loadingProgress` becomes `nil`.
struct LoadingView: View {
    let progress: LoadingProgress

    var body: some View {
        ZStack {
            Color(red: 0.02, green: 0.02, blue: 0.04, opacity: 0.95)

            VStack(spacing: 12) {
                // Main stage text
                Text(mainText(for: progress.stage))
                    .font(.system(.title2, design: .monospaced))
                    .foregroundStyle(.white)

                // Optional sub-stage message
                if let message = progress.message {
                    Text(message)
                        .font(.system(.body, design: .monospaced))
                        .foregroundStyle(.secondary)
                }

                // Optional numeric progress: "Current / Total (X%)"
                if let current = progress.current, let total = progress.total, total > 0 {
                    let pct = Int((Double(current) / Double(total)) * 100.0)
                    Text("\(current) / \(total) (\(pct)%)")
                        .font(.system(.body, design: .monospaced))
                        .foregroundStyle(.white)
                }

                // Error state
                if progress.stage == .error {
                    Text(progress.message ?? "Initialization failed")
                        .font(.system(.body, design: .monospaced))
                        .foregroundStyle(.red)
                        .padding(.top, 8)
                }
            }
            .padding(32)
            .background(.black.opacity(0.5), in: RoundedRectangle(cornerRadius: 16))
        }
    }

    private func mainText(for stage: LoadingProgress.Stage) -> String {
        switch stage {
        case .worldGen: return "Generating world…"
        case .creaturePlacement: return "Placing creatures…"
        case .audioSetup: return "Loading audio…"
        case .error: return "Error"
        }
    }
}