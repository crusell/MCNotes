# Reading the results

## Two outputs, two questions

- **MIDI / "Transcribed notes"** answers: were the right notes heard? Timing is as played, nothing is rounded.
- **Score (MusicXML)** answers: is the notation readable? Notes are snapped to sixteenths at the tempo you gave.

If the MIDI sounds right but the score looks wrong, the tempo setting is usually the cause.

## What the score assumes

- Command-line tool: 4/4 time, C major, accidentals written as sharps. The app finds the key and lets you set time, key and shortest note (see [transcription settings](ios-app.md#transcription-settings)).
- Your first note is beat 1 of bar 1. Pickup bars are not understood.
- Command-line tool: notes at middle C and above go to the upper staff, the rest to the lower. The app moves the split when chords are too wide for one hand. Chords far below a melody note that is still held go to the lower staff.
- A piece that starts with an upbeat gets it in a first bar of its own, mostly rests, when the beats are followed. The first bass note is taken as the start of a bar.
- One voice per staff: notes that start together form a chord, and a chord ends where the next one starts.
- No triplets.

## What is heard

- A clearly struck key is written even when its sound fades at once, as high notes do in a phone recording.
- A held note is one note, also when other keys go down while it sounds.
- A note is as long as it sounds in the recording. High notes fade within a second or two and are then written shorter than they were held; with the pedal down, notes last as long as the pedal holds them.
- Overtones of loud bass notes are still sometimes written as notes an octave or more above.
- The listening model (Basic Pitch) is a small general one. On a phone recording of a real piano, expect the melody and bass to be mostly right and inner chord notes to be less sure.

## Noise filter

On by default. Two parts:

1. Sound that is there all the time at a fixed pitch or level is removed before listening: mains hum, fans, hiss.
2. High notes (C6 and up) that swell instead of being struck are dropped: whistles, bird calls.
3. Very faint notes are dropped: what is "heard" in the room before you start playing and in silences.

Without it, mains hum is written as a low G throughout and bird whistles as very high notes.

Limits:

- Room echo is not removed.
- Bird calls with a sharp start, or below C6, get through.
- Speech, doors and traffic are not handled.
- Very dense playing with the pedal down and no pauses may lose some quiet note endings.

## Known quirks

- An occasional short extra note an octave above a held bass note.
- Notes ring a little longer than played, so the last note can spill into an extra bar.
- Tested so far with synthesized piano and synthesized noise only.
