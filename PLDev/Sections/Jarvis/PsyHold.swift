import SwiftUI

// No casual yes for danger (the PC app's rule, jarvis-os native/src/hands.rs consequence and hold_to_approve; spec S368 item 8).
// An approval that deletes, spends or cannot be undone shows that in one line, and its Approve is a press held for 2 seconds.

/// The one line a dangerous approval shows above its buttons.
struct PsyConsequence: View {
    let line: String
    var body: some View {
        Label(line, systemImage: "exclamationmark.triangle")
            .font(Font.pl(.footnote, weight: .semibold))
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// Approve for a dangerous approval. A quick tap approves nothing and says so with a warning tap; a press held for 2 seconds approves.
/// With VoiceOver on, where a timed hold is hard, the double tap asks first with the consequence as the question.
struct PsyHoldButton: View {
    let title: String
    let consequence: String
    let approve: () -> Void
    static let seconds = 2.0
    @State private var fired = false   // the hold ran out, so the lift that follows is not a quick tap
    @State private var refused = 0
    @State private var asking = false
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver

    var body: some View {
        SwiftUI.Button {
            if fired { fired = false } else if voiceOver { asking = true } else { refused += 1 }
        } label: {
            Label("Hold 2 s: \(title)", systemImage: "checkmark").frame(maxWidth: .infinity, minHeight: PLMetric.touch)
        }
        .buttonStyle(PsyHoldStyle(seconds: Self.seconds) { fired = true; approve() })
        .sensoryFeedback(.warning, trigger: refused)
        .accessibilityLabel(title)
        .accessibilityHint("Asks first. \(consequence)")
        .confirmationDialog(consequence, isPresented: $asking, titleVisibility: .visible) {
            SwiftUI.Button(title, role: .destructive) { approve() }
            SwiftUI.Button("Cancel", role: .cancel) {}
        }
    }
}

private struct PsyHoldStyle: ButtonStyle {
    let seconds: Double
    let fire: () -> Void
    func makeBody(configuration: Configuration) -> some View { PsyHoldBody(configuration: configuration, seconds: seconds, fire: fire) }
}

/// The button's face: it fills left to right while the press is held, and empties the moment the finger lifts or slides off.
private struct PsyHoldBody: View {
    let configuration: ButtonStyleConfiguration
    let seconds: Double
    let fire: () -> Void
    @State private var fill = 0.0
    @State private var done = 0

    var body: some View {
        let pressed = configuration.isPressed
        configuration.label
            .font(Font.pl(.body, weight: .semibold))
            .foregroundStyle(.primary)
            .background {
                GeometryReader { g in
                    ZStack(alignment: .leading) {
                        PLOS.ok.opacity(0.3)
                        PLOS.ok.frame(width: g.size.width * fill)
                    }
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 8))
            .onChange(of: pressed) { _, now in
                withAnimation(now ? .linear(duration: seconds) : .easeOut(duration: 0.2)) { fill = now ? 1 : 0 }
            }
            .task(id: pressed) {   // a lift or a scroll ends the press, which cancels this wait, so only an unbroken hold counts
                guard pressed else { return }
                try? await Task.sleep(for: .seconds(seconds))
                if !Task.isCancelled { done += 1 }
            }
            .onChange(of: done) { fire() }
    }
}
