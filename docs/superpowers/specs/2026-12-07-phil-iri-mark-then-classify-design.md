# Phil-IRI oral reading: mark live, choose types after (design)

Date: 2026-12-07. Size: small change (reading screen only). Follows the
digitized assessment screens (M1-01).

## Why

The reading coordinator tried the digitized Phil-IRI reading. Today a tap on
a word opens the miscue drawer and the tutor picks a type before going on.
While the drawer is open the learner keeps reading, so the tutor falls behind
and misses miscues. Tutors on paper mark the missed words first and sort the
types out afterwards. BASA should follow that: keep pace with the learner
during the reading, classify after.

## Goals

- During the reading, one tap marks a word; nothing slows the tutor down.
- Self-corrections are marked live: tap the word again.
- After the reading, every marked word gets one of the seven DepEd miscue
  types (the types feed the Form 3 Part B metrics).

## Non-goals / anti-goals

- No "generic" miscue type: it is not in the 2018 manual, and BASA does not
  invent categories (owner, 2026-12-07).
- No backend, schema or sync change. The ViewModel calls stay as they are.
- Not a fix for crash safety: marks not yet saved are lost if the app is
  closed mid-reading (approach C below, deferred).

## Approaches

- **A. Hold the marks on the screen until the types are chosen (picked).**
  Screen only; taps cost nothing (no database write mid-reading, which also
  removes the per-tap reload lag); a miscue can never be saved without a
  type. Risk: marks are lost if the app closes before they are saved.
- B. Save each tap at once with no type yet. Survives a crash, but needs a
  migration (app update required), a completion check on device and server,
  and keeps one write per tap. Rejected: too heavy for the gain.
- C. A plus a device-only draft file of the held marks. Deferred; can be
  added later without changing A.

## Design

1. **Live marking.** Tapping a word that has no saved miscue cycles its held
   mark: none -> miscue -> self-corrected -> none. Held marks show at once
   with the existing colours (miscue / self-corrected) plus a "not saved"
   hint (e.g. dashed border), so the legend explains them. No ViewModel call,
   no reload.
2. **Saved miscues** keep today's behaviour: tapping one opens the miscue
   drawer to change or remove it.
3. **Choosing the types.** While any marks are held, a "Choose the miscue
   types" card lists them in passage order: the word, the seven type chips
   with **Mispronunciation preselected**, the self-corrected switch (set by
   the live taps, changeable), and the optional "what the learner said"
   field. The insertion note ("the added word comes before X") shows when
   Insertion is picked. The card can be used while the timer is paused or
   after it stops.
   Going over the list is optional: a tutor short on time saves straight
   away and every mark is saved as mispronunciation (owner, 2026-12-07). The
   save button sits at the top of the card, visible without scrolling, and
   the card says so ("Saved as Mispronunciation unless you change them; you
   can change a type later by tapping the word").
4. **Saving.** "Save N miscues" writes each held mark with the existing
   `markMiscue` and then reloads the reading once. A mark that fails stays
   in the list with the error; the ones saved leave it.
5. **One-minute reading.** Unchanged: at 60 s the next tap records the last
   word reached (`setMinuteEnd`); held marks are kept through it. Marks after
   the last word reached are pointed out on Save (the tutor removes them or
   saves anyway).
6. **Leaving the screen** with marks not saved asks first ("Discard N marked
   words?").
7. Typed-time (paper) readings use the same flow.

## Left to the builder

The exact look of the "not saved" hint and of the list card; whether the list
sits under the passage or beside it on wide screens (follow the screen's
existing two-column layout); test updates in
`test/ui/phil_iri_reading_screen_test.dart`; the handoff note in
`docs/handoff/screens/phil-iri.md`.
