# MCNotes — design

Mockups: open [`index.html`](index.html) in a browser. One self-contained file (HTML, CSS and a small inline script that draws the notation as SVG). No network, no dependencies.
Add `?only=s05` (s01–s10) to the URL to see one section alone.

Design only. Nothing here is wired to the app.

## Principles

1. **The score is the interface.** Paper white, full-bleed. Tempo, key and metre are said once, in the notation, where a musician looks.
2. **Two colours with one job each.** Fjord = anything you can touch, or that is moving (selection, cursor, sounding notes, links). Lingon = recording, and deleting. Nothing else is coloured.
3. **Show the thing, not a symbol for it.** Library rows show the opening bars. Transcribing shows bars appearing. Share shows the page.
4. **Controls float and recede.** Glass capsules over the score; palettes fade while you drag a note.
5. **Honest about doubt.** Compare shows what the model heard under what it wrote, and offers the notes it left out.
6. **iPhone and iPad from the start.** Same components; iPad shows more of them at once instead of new ones.

## Colour

| Name | Hex | Use |
|---|---|---|
| Snow | `#F6F7F5` | App background, sheets |
| Paper | `#FFFFFF` | Score, cards, white keys |
| Fog | `#EDEFEC` | Quiet fills: segmented controls, secondary buttons |
| Mist | `#DFE3DF` | Hairlines, tracks, inactive dots |
| Stone | `#8B949B` | Secondary text, eyebrows, recorded waveform |
| Slate | `#55606A` | Body text on Snow, inactive icons |
| Ink | `#161B20` | Text, notation, primary buttons, black keys |
| Fjord | `#235F7A` | Interactive and live: selection, cursor, toggles, links |
| Fjord light | `#6E9FB2` | Left-hand notes in the piano roll |
| Fjord wash | `#E6EFF3` | Selection fills, tinted pills, left-hand key range |
| Lingon | `#D5492F` | Record, recording state, delete |
| Lingon wash | `#FBE9E4` | Destructive button fill |

Staff lines are Ink at 50% so noteheads carry the page. Light mode only for v1; a dark "stage" mode is a later decision.

## Type

SF Pro for interface, New York (`.serif` design) for titles and pitch names, so titles read like a printed score.

| Style | Font | Size / line | Weight | Use |
|---|---|---|---|---|
| Hero | New York | 44 / 48 | Semibold | Welcome only |
| Display | New York | 34 / 40 | Semibold | Screen titles |
| Score title | New York | 30 / 36 | Semibold | Piece title on the score |
| Title | New York | 24 / 30 | Semibold | Sheet titles, empty state |
| Headline | SF Pro | 17 / 22 | Semibold | Row titles, buttons |
| Body | SF Pro | 17 / 24 | Regular | Explanations |
| Callout | SF Pro | 15 / 20 | Regular | Short assurances |
| Footnote | SF Pro | 13 / 18 | Regular | Metadata, Stone |
| Eyebrow | SF Pro | 11 / 14 | Semibold, +9% tracking, caps | Section labels |
| Timer | SF Pro | 92 / 100 | Ultralight, tabular | Elapsed time |

All numbers that change use tabular figures. Everything scales with Dynamic Type except the notation and the timer.

## Spacing and shape

- 4 pt grid: 4, 8, 12, 16, 20, 24, 32, 48.
- Screen margins: 20 for text, 16 for cards and bars. iPad: 20 chrome, 52–60 around the score.
- Radii: 12 segmented, 14–18 palette keys, 22 cards and groups, 36 sheets, capsule for every button.
- Touch targets 44 minimum. Palette keys 48 high.
- Elevation: cards have a hairline only; glass has one soft shadow. No other shadows.
- Notation: staff space 6.5 pt reading on iPhone, 7.4 on iPad, 9.6 when editing on iPhone, 8.6 on iPad, 5 for incipits.

## Components

| Component | Notes |
|---|---|
| Glass button / capsule | 44 pt, circular or capsule. Toolbar actions, Done, Cancel. |
| Record button | 84 pt glass ring, 64 pt Lingon disc. Becomes a rounded square while recording. |
| Primary button | 54 pt Ink capsule, full width. One per screen. |
| Incipit card | First two bars on a single staff, title, key · metre · tempo · bars, duration. Untranscribed variant shows the waveform and a Transcribe pill. |
| Score system | Grand staff, brace, clefs, key, time, tempo mark, bar numbers. Options: cursor, selected note, drag ghost, reveal-up-to. |
| Playback cursor | 1.75 pt Fjord line with a short trailing wash; sounding notes turn Fjord. |
| Selection | Fjord notehead, ring around it, pale column across both staves. |
| Transport | Glass panel: scrubber, tempo pill, previous bar, play/pause, next bar, Compare pill. |
| Note inspector | Pitch name in serif, description, semitone stepper. |
| Duration palette | Whole, half, quarter, eighth, sixteenth, dot, rest. Selected key is Ink. |
| Tool palette | Sharp, flat, natural, tie, hand, add, delete. |
| Keyboard | Scrollable; active key Fjord, previous pitch dashed. Range strip above it. |
| Waveform | Rounded bars. Stone for recorded, Ink for live, Fjord for processed. |
| Piano roll | Fjord right hand, Fjord light left hand, grey blur underlay = model activation, dashed outline = heard but not written. |
| Segmented control, stepper, toggle, grouped rows, sheet | System controls, tinted Fjord. |
| Format row | Icon tile, name, purpose, radio. |

## Screens and SwiftUI mapping

Sections match the mockup numbering.

**01 Library** (`LibraryView`)
`NavigationStack` with a `ScrollView` of `LazyVStack` sections grouped by date (cards, not a plain `List`, to keep the incipits wide). Each card is a `NavigationLink` to the score; the incipit is the same `ScoreSystemView` used everywhere, in single-staff mode, rendered once and cached as an image. Search and the menu are `ToolbarItem`s. Record is an overlay in `safeAreaInset(edge: .bottom)`. Empty state: `ContentUnavailableView`-style layout with an empty `ScoreSystemView`. Swipe actions: rename, delete.

**02 Recording** (`RecordingView`)
`fullScreenCover` from Record. Timer is a `TimelineView(.animation)` driven by the recorder clock, `.monospacedDigit()`. Waveform is a `Canvas` fed by input-level samples. Metronome dots follow a beat clock; tempo uses a custom stepper with tap-tempo. "Headphone click" is enabled only when the audio route has headphones. Stop dismisses into Transcribing. `sensoryFeedback` on start and stop.

**03 Transcribing** (`TranscribingView`)
Pushed onto the stack for the new recording. Needs the core to report progress (fraction and current stage); the waveform tint and the revealed bars both follow that fraction. If per-bar results are not available, reveal bars by fraction once notes exist and keep the checklist. Cancel is a `.cancel` role button. On completion, cross-fade to the score.

**04 Score** (`ScoreView`)
`ScrollView` of `ScoreSystemView`s laid out by a `ScoreLayout` that breaks bars into systems for the available width (2 bars per system on iPhone portrait, 4 on iPad). Title is editable in place. Transport is a glass panel in `safeAreaInset(edge: .bottom)` (`glassEffect` on iOS 26, `.ultraThinMaterial` before). Cursor position comes from the playback clock; the scroll view follows it with `scrollTo`. Toolbar: Edit, Share, menu (Compare, Transcription settings, Rename, Delete).

**05 Editor** (`ScoreEditorView`)
Same score view at a larger staff space, horizontally paged by bar, with a hit-testing layer: tap selects the nearest notehead, vertical drag changes pitch in staff steps (snapped to the key; hold for chromatic), horizontal drag moves in time by the grid. Each change plays the pitch. Below: inspector, duration palette, tool palette, keyboard (`Canvas`, horizontally scrollable). Edits go through `UndoManager`; the two glass buttons bind to it. Palettes get `.opacity(0.3)` while a drag is active. Add mode: tap a key to insert after the selection, tap the staff to place. Done returns to the score.

**06 Compare** (`CompareView`)
Two `Canvas` lanes on one time axis inside a horizontal `ScrollView`: recorded waveform, then piano roll. The underlay is the model's note activations; a region above threshold with no written note becomes a dashed candidate with an Add button. One `AVAudioEngine` graph plays the recording and the synthesised score through a mixer; the slider sets their balance, the segmented control is its three presets. Loop and speed are small glass pills.

**07 Transcription settings** (`TranscriptionSettingsView`)
`.sheet` with `.presentationDetents([.large])` from the score menu. `Form`-like grouped rows: tempo stepper, time `Picker(.segmented)`, key `Menu`, shortest note `Picker`, hand split as a small keyboard with a draggable marker, noise filter `Toggle`. Today only tempo and noise filter are live; the others appear when the core supports them. "Transcribe again" states what happens to edits before it runs.

**08 Export and share** (`ShareView`)
`.sheet`. Preview is the first page of the PDF, generated from the same layout. Format is a single selection; the button is a `ShareLink` whose item is produced through `Transferable` for the chosen format (PDF, MusicXML, MIDI, M4A).

**09 First run and microphone** (`WelcomeView`, `MicrophoneExplainerView`)
Welcome shows once (`@AppStorage`). The microphone explainer appears on the first tap of Record, before `AVAudioApplication.requestRecordPermission`. If permission was denied earlier, the same screen offers "Open Settings" instead.

**10 iPad**
- Library + score: `NavigationSplitView`; the sidebar is the library with compact incipit rows, the detail is `ScoreView`. Record lives in the sidebar. On iPhone the same split view collapses to the stack.
- Editor: score at four bars per system, inspector as a trailing column (`.inspector`), five-octave keyboard along the bottom, mode switch (Select, Add, Erase) in the toolbar. Apple Pencil: tap selects, drag changes pitch, squeeze switches mode.
- Compare: same two lanes, four bars across.
- Recording, transcribing, settings, share, welcome: the iPhone layouts in a centred column of at most 520 pt; settings and share as form sheets.

Size classes decide, not device: compact width gets the iPhone layouts (including iPad Slide Over), regular width gets the iPad ones.

## Notation in the real app

The mockups draw notes with a small script and borrow clefs from the system symbol font. The app should engrave with a SMuFL font (Bravura or Leland, both SIL OFL) drawn in a `Canvas`, or adopt an engraving library, and must handle what the mockup avoids: rests of every length, ties across bars, accidentals within a bar, chords with seconds, collisions, and proper spacing. The score view, incipits, PDF and the editor should all share one layout engine.

## Accessibility

- Text contrast: Ink on Snow 16:1, Slate on Snow 6:1, Fjord on white 7:1. Stone is 2.9:1, below AA: use it for non-essential metadata only and switch it to Slate under Increase Contrast.
- Selection and cursor never rely on colour alone (ring, column, line).
- VoiceOver reads notes as "E5, quarter note, bar 2, beat 2, right hand"; the pitch stepper is an adjustable element.
- Reduce Motion: cursor steps per beat instead of gliding; bars appear without animation.

## Open questions

1. Does the core report progress and per-note confidence? Screens 03 and 06 assume both.
2. Is a visual-only metronome acceptable for v1, or is a count-in needed?
3. Names in the mockups ("First Snow") assume the user titles pieces; default title is the date and time.
