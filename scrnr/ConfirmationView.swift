import SwiftUI

struct ConfirmationView: View {
    let question: String    // e.g. "Keep this resolution?"
    let newTitle: String    // e.g. "1920 × 1080 (HiDPI)"
    let onConfirm: () -> Void
    let onRevert: () -> Void

    @StateObject private var model = CountdownModel()

    var body: some View {
        VStack(spacing: 16) {
            Text(question)
                .font(.headline)

            Text(newTitle)
                .font(.subheadline)
                .foregroundColor(.secondary)

            VStack(spacing: 6) {
                Text("Reverting in \(model.secondsLeft) second\(model.secondsLeft == 1 ? "" : "s")…")
                    .font(.callout)
                    .foregroundColor(.secondary)
                    .monospacedDigit()

                ProgressView(value: Double(model.secondsLeft), total: 10)
                    .progressViewStyle(.linear)
                    .animation(.linear(duration: 0.95), value: model.secondsLeft)
            }

            HStack(spacing: 12) {
                Button("Change back") {
                    model.stop()
                    onRevert()
                }
                .keyboardShortcut(.defaultAction)

                Button("Looks good") {
                    model.stop()
                    onConfirm()
                }
            }
        }
        .padding(24)
        .frame(width: 300)
        .onAppear {
            model.onRevert = onRevert
            model.start()
        }
        .onDisappear {
            model.stop()
        }
    }
}

private class CountdownModel: ObservableObject {
    @Published var secondsLeft = 10
    var onRevert: (() -> Void)?
    private var timer: Timer?

    func start() {
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            guard let self else { return }
            self.secondsLeft -= 1
            if self.secondsLeft <= 0 {
                self.stop()
                self.onRevert?()
            }
        }
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }
}
