import MCNotesCore
import SwiftUI

enum Onboarding {
    /// `@AppStorage` key: true once Welcome has been continued past.
    static let seenKey = "hasSeenWelcome"
}

/// First-run screen (design section 09). Shown once: the root shows it while
/// `@AppStorage(Onboarding.seenKey)` is false and sets the flag in `onContinue`.
///
/// `artwork` is the score excerpt at the top of the mockup (two bars, staff space `StaffSpace.welcome`,
/// 520 pt wide, with a cursor). It is leading-aligned, may be wider than the screen and fades out to the right.
struct WelcomeView<Artwork: View>: View {
    private let onContinue: () -> Void
    private let artwork: Artwork

    init(onContinue: @escaping () -> Void, @ViewBuilder artwork: () -> Artwork) {
        self.onContinue = onContinue
        self.artwork = artwork()
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                artwork
                    .fixedSize()
                    .frame(minWidth: 0, maxWidth: .infinity, minHeight: 240, alignment: .leading)
                    .padding(.leading, Spacing.s20)
                    .clipped()
                    .overlay(alignment: .trailing) {
                        LinearGradient(colors: [.paper.opacity(0), .paper], startPoint: .leading, endPoint: .trailing)
                            .frame(width: 120)
                    }
                    .padding(.top, Spacing.s48)
                    .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 0) {
                    Eyebrow("MCNotes")
                    Text("Play it.\nRead it back.")
                        .textStyle(.hero)
                        .foregroundStyle(.ink)
                        .padding(.top, 10)
                        .accessibilityAddTraits(.isHeader)
                    Text("Record your piano. Get sheet music you can correct, play back and share.")
                        .textStyle(.body)
                        .foregroundStyle(.slate)
                        .padding(.top, 14)

                    VStack(alignment: .leading, spacing: 0) {
                        AssuranceRow(systemImage: "lock", text: "Offline. Nothing leaves your \(Device.name).")
                        AssuranceRow(systemImage: "doc", text: "Exports PDF, MusicXML and MIDI.")
                    }
                    .padding(.top, Spacing.s48)
                }
                .padding(.horizontal, 28)
                .padding(.top, Spacing.s32)
                .padding(.bottom, Spacing.s24)
            }
            .centredColumn()
        }
        .scrollBounceBehavior(.basedOnSize)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            PrimaryButton("Continue", action: onContinue)
                .padding(.horizontal, Spacing.s24)
                .padding(.bottom, Spacing.s8)
                .centredColumn()
        }
        .background(.paper)
    }
}

/// The score excerpt of the Welcome screen: two empty bars in 4/4 with the cursor in the first.
struct WelcomeArtwork: View {
    var body: some View {
        ScoreSystemView(
            layout: ScoreLayout(
                piece: Piece(title: ""), width: 520, barsPerSystem: 2,
                style: ScoreStyle(staffSpace: StaffSpace.welcome), barRange: 0..<2),
            system: 0, cursorUnit: 12)
    }
}

#Preview("Welcome") {
    WelcomeView(onContinue: {}) { WelcomeArtwork() }
}

#Preview("Welcome, iPad", traits: .landscapeLeft) {
    WelcomeView(onContinue: {}) { WelcomeArtwork() }
}
