import SwiftUI

/// Explains the microphone before the system prompt (design section 09).
/// Shown on the first tap of Record. If access was denied earlier, the same screen
/// offers Open Settings instead of the prompt.
struct MicrophoneExplainerView: View {
    /// Access was denied earlier: pass `AVAudioApplication.shared.recordPermission == .denied`.
    let denied: Bool
    /// Asked to continue: the caller shows the system prompt.
    let onContinue: () -> Void
    /// Access was denied earlier: the caller opens the app's page in Settings.
    let onOpenSettings: () -> Void
    let onCancel: () -> Void

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                ZStack {
                    Circle().fill(.fjordWash.opacity(0.45)).frame(width: 220, height: 220)
                    Circle().fill(.fjordWash.opacity(0.8)).frame(width: 160, height: 160)
                    Circle().fill(.fjord).frame(width: 96, height: 96)
                    Image(systemName: "mic")
                        .font(.system(size: 36, weight: .regular))
                        .foregroundStyle(.white)
                }
                .padding(.top, 92)
                .accessibilityHidden(true)

                Text("Let MCNotes hear\nyour piano")
                    .textStyle(.scoreTitle)
                    .foregroundStyle(.ink)
                    .padding(.top, 44)
                    .accessibilityAddTraits(.isHeader)
                Text("The microphone is used only while you record, and only to write down the notes.")
                    .textStyle(.body)
                    .foregroundStyle(.slate)
                    .padding(.top, Spacing.s12)

                Card {
                    VStack(spacing: 0) {
                        assurance("Sound is analysed on this \(Device.name)")
                        Rectangle().fill(.ink.opacity(0.1)).frame(height: 0.5)
                        assurance("Nothing is uploaded or shared")
                    }
                }
                .padding(.horizontal, -Spacing.s8)
                .padding(.top, Spacing.s48)
            }
            .multilineTextAlignment(.center)
            .padding(.horizontal, Spacing.s32)
            .padding(.bottom, Spacing.s24)
            .centredColumn()
        }
        .scrollBounceBehavior(.basedOnSize)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            VStack(spacing: Spacing.s4) {
                if denied {
                    PrimaryButton("Open Settings", action: onOpenSettings)
                } else {
                    PrimaryButton("Allow microphone", action: onContinue)
                }
                QuietButton("Not now", action: onCancel)
            }
            .padding(.horizontal, Spacing.s24)
            .padding(.bottom, Spacing.s8)
            .centredColumn()
        }
        .background(.snow)
    }

    private func assurance(_ text: LocalizedStringKey) -> some View {
        AssuranceRow(systemImage: "checkmark", text: text, iconSize: 17, minHeight: 28)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, Spacing.s16)
            .padding(.vertical, 10)
    }
}

#Preview("Microphone") {
    MicrophoneExplainerView(denied: false, onContinue: {}, onOpenSettings: {}, onCancel: {})
}

#Preview("Microphone, denied") {
    MicrophoneExplainerView(denied: true, onContinue: {}, onOpenSettings: {}, onCancel: {})
}
