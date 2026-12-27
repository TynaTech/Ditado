import SwiftUI

/// The floating capsule: cancel, voice bars and confirm, or a short message. What was said so far goes above it.
struct PillView: View {
    static let height: CGFloat = 46

    let model: PillModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Latest voice levels, oldest first, one for each bar.
    @State private var history: [Float]

    init(model: PillModel) {
        self.model = model
        _history = State(initialValue: Array(repeating: model.level, count: VoiceBars.count))
    }

    var body: some View {
        VStack(spacing: 8) {
            if !model.liveText.isEmpty { LiveTextBalloon(text: model.liveText) }
            content
                .frame(height: Self.height)
                .background(Capsule(style: .circular).fill(.black))
                .overlay(Capsule(style: .circular).strokeBorder(Color(white: 0.3), lineWidth: 1).allowsHitTesting(false))
        }
        .environment(\.colorScheme, .dark)
        .task(id: reduceMotion) { await sampleLevel() }
    }

    @ViewBuilder private var content: some View {
        if case .message(let text) = model.phase {
            Text(verbatim: text)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(.white)
                .lineLimit(1)
                .fixedSize()
                .padding(.horizontal, 20)
        } else {
            HStack(spacing: 10) {
                cancelButton
                Group {
                    if model.phase == .transcribing {
                        ProgressView()
                            .controlSize(.small)
                            .accessibilityLabel(model.strings.transcribing)
                    } else {
                        // Without motion the bars do not travel: they all show the current level.
                        VoiceBars(history: reduceMotion ? Array(repeating: history[history.count - 1], count: VoiceBars.count) : history)
                            .animation(reduceMotion ? nil : .linear(duration: 0.1), value: history)
                    }
                }
                .frame(width: VoiceBars.width, height: VoiceBars.maxHeight)
                confirmButton
            }
            .padding(.horizontal, 8)
        }
    }

    private var cancelButton: some View {
        circleButton(symbol: "xmark", size: 15, foreground: .white, background: Color(white: 0.29), action: model.onCancel)
            .accessibilityLabel(model.strings.cancel)
    }

    private var confirmButton: some View {
        circleButton(symbol: "checkmark", size: 17, foreground: .black, background: .white, action: model.onConfirm)
            .disabled(model.phase == .transcribing)
            .opacity(model.phase == .transcribing ? 0.4 : 1)
            .accessibilityLabel(model.strings.confirm)
    }

    private func circleButton(symbol: String, size: CGFloat, foreground: Color, background: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: size, weight: .medium))
                .foregroundStyle(foreground)
                .frame(width: 32, height: 32)
                .background(Circle().fill(background))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
    }

    /// Polls instead of observing: an unchanged level (silence) must still move the history forward.
    private func sampleLevel() async {
        let interval: Duration = .milliseconds(reduceMotion ? 250 : 50)
        while !Task.isCancelled {
            try? await Task.sleep(for: interval)
            history.removeFirst()
            history.append(model.level)
        }
    }
}

/// The last two lines of what was said; the words that may still change are grey.
private struct LiveTextBalloon: View {
    private static let width: CGFloat = 430
    private static let twoLines: CGFloat = 36

    let text: LiveText

    var body: some View {
        Text("\(Text(verbatim: text.sure).foregroundStyle(.white))\(gap)\(Text(verbatim: text.unsure).foregroundStyle(Color(white: 0.6)))")
            .font(.system(size: 14))
            .lineSpacing(2)
            // Two lines from the start, so the balloon never changes size; more than two leave by the top.
            .frame(width: Self.width, alignment: .leading)
            .frame(minHeight: Self.twoLines, alignment: .top)
            .fixedSize(horizontal: false, vertical: true)
            .frame(height: Self.twoLines, alignment: .bottom)
            .clipped()
            .padding(.horizontal, 14)
            .padding(.vertical, 9)
            .background(RoundedRectangle(cornerRadius: 14).fill(.black))
            .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Color(white: 0.3), lineWidth: 1))
            .allowsHitTesting(false)
    }

    private var gap: String { text.sure.isEmpty ? "" : " " }
}

private struct VoiceBars: View {
    /// How much of its level each bar shows, so the middle ones stand taller.
    static let shape: [CGFloat] = [0.2, 0.35, 0.55, 0.75, 0.9, 1, 0.9, 0.75, 0.55, 0.35, 0.2]
    static let count = shape.count
    static let barWidth: CGFloat = 3
    static let spacing: CGFloat = 2
    static let width = CGFloat(count) * barWidth + CGFloat(count - 1) * spacing
    static let minHeight: CGFloat = 4
    static let maxHeight: CGFloat = 24

    let history: [Float]

    var body: some View {
        HStack(spacing: Self.spacing) {
            ForEach(0..<Self.count, id: \.self) { index in
                Capsule()
                    .fill(.white)
                    .frame(width: Self.barWidth, height: height(at: index))
            }
        }
        .accessibilityHidden(true)
    }

    private func height(at index: Int) -> CGFloat {
        let level = CGFloat(min(max(history[index], 0), 1))
        return Self.minHeight + (Self.maxHeight - Self.minHeight) * level * Self.shape[index]
    }
}
