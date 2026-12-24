import SwiftUI

/// 44 pt glass control: a circle with an icon, or a capsule with a title.
/// Toolbar actions, Done, Cancel.
struct GlassButton: View {
    private let title: String
    private let systemImage: String?
    private let weight: Font.Weight
    private let action: () -> Void

    /// Circular icon button. `label` is read by VoiceOver.
    init(systemImage: String, label: String, action: @escaping () -> Void) {
        self.title = label
        self.systemImage = systemImage
        self.weight = .medium
        self.action = action
    }

    /// Capsule with a title. The design uses medium weight for Cancel, semibold otherwise.
    init(_ title: String, weight: Font.Weight = .semibold, action: @escaping () -> Void) {
        self.title = title
        self.systemImage = nil
        self.weight = weight
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            if let systemImage {
                Image(systemName: systemImage)
                    .font(.system(size: 18, weight: weight))
                    .frame(width: Size.touchTarget, height: Size.touchTarget)
                    .contentShape(.circle)
                    .glassEffect(.regular.interactive(), in: .circle)
                    .accessibilityLabel(title)
            } else {
                Text(title)
                    .textStyle(.headline)
                    .fontWeight(weight)
                    .padding(.horizontal, Spacing.s16)
                    .frame(minHeight: Size.touchTarget)
                    .contentShape(.capsule)
                    .glassEffect(.regular.interactive(), in: .capsule)
            }
        }
        .buttonStyle(.plain)
        .foregroundStyle(.ink)
    }
}

/// 54 pt Ink capsule, full width. One per screen.
struct PrimaryButton: View {
    let title: String
    let action: () -> Void

    init(_ title: String, action: @escaping () -> Void) {
        self.title = title
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            Text(title)
                .textStyle(.headline)
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity, minHeight: Size.primaryButton)
                .background(.ink, in: .capsule)
                .contentShape(.capsule)
        }
        .buttonStyle(.plain)
    }
}

/// Text-only Fjord button, full width, 44 pt. The secondary choice under a primary button.
struct QuietButton: View {
    let title: String
    let action: () -> Void

    init(_ title: String, action: @escaping () -> Void) {
        self.title = title
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            Text(title)
                .textStyle(.headline)
                .foregroundStyle(.fjord)
                .frame(maxWidth: .infinity, minHeight: Size.touchTarget)
                .contentShape(.capsule)
        }
        .buttonStyle(.plain)
    }
}

/// 84 pt glass ring with a 64 pt Lingon disc. The disc becomes a rounded square while recording.
struct RecordButton: View {
    let isRecording: Bool
    let action: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let side = isRecording ? Size.recordStop : Size.recordDisc
        // Circular corners: at half the side this is a true circle, and it still morphs to the stop square.
        let disc = RoundedRectangle(cornerRadius: isRecording ? 8 : Size.recordDisc / 2, style: .circular)
        Button(action: action) {
            disc
                .fill(.lingon)
                .strokeBorder(.black.opacity(0.08), lineWidth: 0.5)
                .frame(width: side, height: side)
                // The glow of the mockup; point 1 of the wave 0 review in docs/development/app-plan.md.
                .shadow(color: .lingon.opacity(isRecording ? 0 : 0.55), radius: 8, y: 6)
                .frame(width: Size.recordRing, height: Size.recordRing)
                .contentShape(.circle)
                .glassEffect(.regular.interactive(), in: .circle)
        }
        .buttonStyle(.plain)
        .animation(reduceMotion ? nil : .snappy(duration: 0.25), value: isRecording)
        .accessibilityLabel(isRecording ? "Stop recording" : "Record")
    }
}

#Preview("Buttons") {
    @Previewable @State var recording = false
    VStack(spacing: Spacing.s24) {
        HStack(spacing: Spacing.s12) {
            GlassButton("Cancel", weight: .medium) {}
            Spacer()
            GlassButton(systemImage: "square.and.arrow.up", label: "Share") {}
            GlassButton("Done") {}
        }
        PrimaryButton("Continue") {}
        QuietButton("Not now") {}
        RecordButton(isRecording: recording) { recording.toggle() }
    }
    .padding(Spacing.s24)
    .frame(maxHeight: .infinity)
    .background(.snow)
}
