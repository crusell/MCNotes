import MCNotesCore
import SwiftUI

/// The editor (design sections 05 and 10): the score at the larger editing size with direct
/// touches on the notes, and under it the inspector, the palettes and the keyboard.
///
/// Compact width: the score paged by bar, then inspector, duration palette, tool palette and keyboard.
/// Regular width: the whole score at four bars to a system, the inspector as a trailing column, a
/// five-octave keyboard along the bottom and the mode switch in the toolbar.
///
/// Leaving saves the piece to the library, if it changed, and so does the app going to the
/// background; Done dismisses.
struct ScoreEditorView: View {
    let entryID: UUID

    @Environment(Library.self) private var library
    @Environment(PlaybackEngine.self) private var engine
    @Environment(\.dismiss) private var dismiss
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.verticalSizeClass) private var height
    @Environment(\.scenePhase) private var scenePhase
    @State private var model: EditorModel?
    /// The piece as the library has it.
    @State private var saved: Piece?
    @ScaledMetric(relativeTo: .subheadline) private var modeTextSize: CGFloat = 14

    /// The height of everything above the keyboard in the compact mockup, and of the strip above the keys.
    private static let compactContent: CGFloat = 582
    private static let rangeStrip: CGFloat = 32

    var body: some View {
        // A ZStack and not a Group: the model is made in `onAppear`, and with nothing in a Group yet
        // there is no view for `onAppear` to belong to, so the editor would stay empty.
        ZStack {
            if let model {
                if sizeClass == .regular { regular(model) } else { compact(model) }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background((sizeClass == .regular ? Color.paper : Color.snow).ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
        .sensoryFeedback(.selection, trigger: model?.selected?.pitch)
        .onChange(of: model?.piece) {
            if engine.isPlaying { engine.pause() }
        }
        // The app may be ended in the background without another word.
        .onChange(of: scenePhase) {
            if scenePhase != .active { save() }
        }
        .onAppear {
            // The editor plays the score alone, as written: Compare may have left its speed and loop.
            engine.balance = 1
            engine.rate = 1
            engine.loop = nil
            guard model == nil else { return }
            let piece = library.entry(entryID)?.piece ?? Piece(title: library.entry(entryID)?.title ?? "")
            saved = piece
            model = EditorModel(piece: piece) { [engine] in engine.sound(pitch: $0) }
        }
        .onDisappear {
            // Every way out saves: Done, the back swipe, another entry chosen in the sidebar.
            save()
            engine.stop()
        }
        .hidesLibrary()
    }

    private func save() {
        guard let model, model.piece != saved, library.entry(entryID) != nil else { return }
        library.save(model.piece, for: entryID)
        saved = model.piece
    }

    // MARK: Layouts

    private func compact(_ model: EditorModel) -> some View {
        GeometryReader { geometry in
            let room = geometry.size.height + geometry.safeAreaInsets.bottom - Self.compactContent - Self.rangeStrip
            VStack(spacing: 0) {
                HStack {
                    doneButton(model)
                    Spacer()
                    undoButtons(model)
                    Spacer()
                    playButton(model)
                }
                .padding(.horizontal, Spacing.cardMargin)
                .padding(.top, 2)
                .padding(.bottom, Spacing.s12)

                if height == .compact {
                    // A phone on its side: the score to the left, the tools beside it, lower keys.
                    HStack(alignment: .top, spacing: 0) {
                        ScrollView { EditorPagedScore(model: model) }
                        ScrollView { tools(model) }.frame(width: 372)
                    }
                    .scrollBounceBehavior(.basedOnSize)
                } else {
                    ScrollView {
                        VStack(spacing: 0) {
                            EditorPagedScore(model: model)
                            tools(model)
                        }
                    }
                    .scrollBounceBehavior(.basedOnSize)

                }
                // The keys run to the bottom edge; on a short screen they give room to the palettes.
                EditorKeyboard(model: model, keysHeight: height == .compact ? 92 : min(184, max(120, room)))
            }
            .ignoresSafeArea(.container, edges: .bottom)
        }
    }

    /// What is chosen, and the palettes of note values and tools.
    @ViewBuilder private func tools(_ model: EditorModel) -> some View {
        NoteInspector(model: model)
            .padding(.leading, Spacing.textMargin)
            .padding(.trailing, Spacing.cardMargin)
            .padding(.top, 14)
        VStack(spacing: 10) {
            DurationPalette(model: model)
            ToolPalette(model: model)
        }
        .padding(.horizontal, Spacing.cardMargin)
        .padding(.top, Spacing.s16)
        .padding(.bottom, Spacing.s20)
        .opacity(model.drag == nil ? 1 : 0.3)
        .animation(.easeOut(duration: 0.15), value: model.drag == nil)
    }

    private func regular(_ model: EditorModel) -> some View {
        HStack(spacing: 0) {
            VStack(spacing: 0) {
                HStack(spacing: 0) {
                    doneButton(model)
                    Spacer(minLength: Spacing.s8)
                    modeSwitch(model)
                    Spacer(minLength: Spacing.s8)
                    undoButtons(model).padding(.trailing, Spacing.s8)
                    playButton(model)
                }
                .padding(.horizontal, Spacing.regularChromeMargin)
                .padding(.top, Spacing.s12)

                EditorFullScore(model: model)
                EditorKeyboard(
                    model: model, whiteKeysInView: 36, keysHeight: 158, labelInset: 26, showsRange: false, firstPitch: 36)
            }
            InspectorColumn(model: model)
        }
        .ignoresSafeArea(.container, edges: .bottom)
    }

    // MARK: Toolbar

    private func doneButton(_ model: EditorModel) -> some View {
        Button {
            dismiss()
        } label: {
            Text("Done")
                .textStyle(.headline)
                .foregroundStyle(.fjord)
                .padding(.horizontal, Spacing.s16)
                .frame(minHeight: Size.touchTarget)
                .contentShape(.capsule)
                .glassEffect(.regular.interactive(), in: .capsule)
        }
        .buttonStyle(.plain)
    }

    /// Undo and redo in one glass capsule.
    private func undoButtons(_ model: EditorModel) -> some View {
        HStack(spacing: 0) {
            undoButton("arrow.uturn.backward", "Undo", enabled: model.canUndo) { model.undo() }
            undoButton("arrow.uturn.forward", "Redo", enabled: model.canRedo) { model.redo() }
        }
        .padding(.horizontal, 6)
        .glassEffect(.regular.interactive(), in: .capsule)
    }

    private func undoButton(_ systemImage: String, _ label: LocalizedStringKey, enabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 18, weight: .medium))
                .foregroundStyle(enabled ? Color.ink : Color.stone.opacity(0.5))
                .frame(width: 40, height: Size.touchTarget)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .accessibilityLabel(label)
    }

    /// Plays the score from the bar in view (compact) or the bar of the selected note.
    private func playButton(_ model: EditorModel) -> some View {
        GlassButton(systemImage: engine.isPlaying ? "pause.fill" : "play.fill", label: engine.isPlaying ? "Pause" : "Play") {
            if engine.isPlaying {
                engine.pause()
            } else {
                let bar = sizeClass == .regular ? model.selected.map { model.bar(of: $0) - 1 } ?? 0 : model.page ?? 0
                engine.load(piece: model.piece, recording: library.entry(entryID)?.recording)
                engine.seek(toUnit: Double(bar * model.piece.unitsPerBar))
                engine.play()
            }
        }
    }

    /// Regular width: Select, Add, Erase in a glass capsule, 230 pt wide.
    private func modeSwitch(_ model: EditorModel) -> some View {
        let modes: [(mode: EditorModel.Mode, title: LocalizedStringKey)] = [(.select, "Select"), (.add, "Add"), (.erase, "Erase")]
        return HStack(spacing: 0) {
            ForEach(modes, id: \.mode) { item in
                let chosen = model.mode == item.mode
                Button {
                    model.mode = item.mode
                } label: {
                    // Drawn 36 pt high, 44 pt to touch.
                    Text(item.title)
                        .font(.system(size: modeTextSize, weight: chosen ? .semibold : .medium))
                        .foregroundStyle(chosen ? Color.ink : Color.slate)
                        .frame(maxWidth: .infinity, minHeight: 36)
                        .background {
                            if chosen {
                                Capsule().fill(.white).overlay { Capsule().strokeBorder(.hairline, lineWidth: 0.5) }
                            }
                        }
                        .frame(minHeight: Size.touchTarget)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(chosen ? .isSelected : [])
            }
        }
        .padding(.horizontal, 4)
        .frame(width: 230)
        .glassEffect(.regular, in: .capsule)
        .sensoryFeedback(.selection, trigger: model.mode)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Mode")
    }
}

#if DEBUG
private struct EditorPreview: View {
    @State private var library = Library(folder: .temporaryDirectory.appending(path: "preview-editor-\(UUID().uuidString)"))
    @State private var engine = PlaybackEngine()
    @State private var entry: UUID?

    var body: some View {
        ZStack {
            if let entry { ScoreEditorView(entryID: entry) }
        }
        .environment(library)
        .environment(engine)
        .onAppear {
            let take = library.newRecordingURL()
            library.add(recording: take.id, duration: 14)
            library.save(.preview, for: take.id)
            entry = take.id
        }
    }
}

#Preview("Editor") {
    EditorPreview()
}

#Preview("Palettes and inspector, E5 selected") {
    let piece = Piece.preview
    let model = EditorModel(piece: piece)
    model.selection = piece.notes.first { $0.start == 20 && $0.hand == .right }?.id
    return VStack(spacing: Spacing.s16) {
        NoteInspector(model: model)
        DurationPalette(model: model)
        ToolPalette(model: model)
    }
    .padding(Spacing.cardMargin)
    .frame(maxHeight: .infinity)
    .background(.snow)
}

#Preview("Keyboard") {
    let piece = Piece.preview
    let model = EditorModel(piece: piece)
    model.selection = piece.notes.first { $0.start == 20 && $0.hand == .right }?.id
    return VStack {
        Spacer()
        EditorKeyboard(model: model)
    }
    .background(.snow)
}

#Preview("Inspector column") {
    let piece = Piece.preview
    let model = EditorModel(piece: piece)
    model.selection = piece.notes.first { $0.start == 20 && $0.hand == .right }?.id
    return HStack(spacing: 0) {
        Color.paper
        InspectorColumn(model: model)
    }
}
#endif
