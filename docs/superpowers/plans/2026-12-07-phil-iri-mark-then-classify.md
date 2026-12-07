# Phil-IRI mark live, choose types after: Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** During a Phil-IRI oral reading the tutor taps missed words without any drawer or save; afterwards a list sets each word's type (Mispronunciation preselected) and one button saves them all.

**Architecture:** Marks not yet saved ("held marks") live only in the reading screen's `State`, so a tap is a `setState` with no ViewModel call and no reload. A new file holds the held-mark model, the tap cycle and the list card; `reading_screen.dart` wires them in. Saving uses the existing `PhilIriViewModel.markMiscue`, one call per mark, then one reload. No backend, schema or ViewModel change.

**Tech Stack:** Flutter/Dart, `flutter_test` widget tests (sqflite FFI, offline owner sign-in, as in the existing reading screen test).

**Spec:** `docs/superpowers/specs/2026-12-07-phil-iri-mark-then-classify-design.md`

## Global Constraints

- Branch `don` (UI). No file under `lib/core/`, `lib/viewmodels/` or `supabase/` changes.
- `lib/ui/` imports only ViewModels, models and their framework (`dart run tool/check_vm_boundary.dart` must pass).
- The seven DepEd types only (`PhilIriMiscueType.values`); no "generic" type.
- Default type of every held mark: `PhilIriMiscueType.mispronunciation`.
- Tap cycle on a word with no saved miscue: none -> miscue -> self-corrected -> none.
- A word that already has a saved miscue keeps today's behaviour: the tap opens the miscue drawer.
- While `timer.minuteEndNeeded` is true, a tap still records the last word (`_minuteEnd`), and held marks are kept.
- Exact copy: card title `Choose the miscue types`; note `Saved as Mispronunciation unless you change them. You can change a type later by tapping the word.`; save button `Save 1 miscue` / `Save N miscues`; legend item `Marked, not saved yet`; leave dialog title `Discard N marked words?` (singular `Discard 1 marked word?`), body `They are not saved yet.`, action `Discard`; past-the-end dialog title `N marked words come after the last word read` (singular `1 marked word comes after the last word read`), actions `Remove them` / `Save anyway`.
- Owner rule: no git commands are run; each task ends by giving the owner the commit message.
- After each task: `dart analyze` (no errors), `dart run tool/check_vm_boundary.dart`, `dart run tool/check_tutor_imports.dart`.

## Review Focus

1. A tap on an already-saved miscue while marks are held: must open the drawer and leave the held marks untouched (test in Task 1).
2. Save when one `markMiscue` call fails (e.g. the session was finalized meanwhile): the saved marks leave the list, the failed one stays with the error shown, nothing is lost silently (test in Task 2).
3. Back / app-bar back with held marks: asks first; Cancel keeps the marks (test in Task 2).
4. One-minute reading: marks past the last word read are pointed out on Save (test in Task 2); held marks survive the last-word tap because a reload never clears `_held` (Task 1's drawer-while-held test reloads with marks held).
5. Rebuilds that are not reloads (keyboard opening for the "said" field, a timer tick, rotation) must not clear held marks or their chosen types (test in Task 1: type a "said" text, then change a type, values kept).

---

### Task 1: Held marks, tap cycle and the "Choose the miscue types" card

**Files:**
- Create: `lib/ui/phil_iri/held_miscues.dart`
- Modify: `lib/ui/phil_iri/reading_screen.dart` (state of `_PhilIriReadingScreenState`; `_WordTarget` at ~line 551; `_Legend` at ~line 597; the word `onTap` at ~line 325; the miscues `SectionCard` at ~line 306)
- Test: `test/ui/phil_iri_reading_screen_test.dart`

**Interfaces:**
- Produces, in `held_miscues.dart`:
  - `class HeldMiscue { final int wordIndex; PhilIriMiscueType type; bool selfCorrected; String spoken; }` (mutable except `wordIndex`; constructor `HeldMiscue(this.wordIndex, {this.selfCorrected = false})`, `type` starts `PhilIriMiscueType.mispronunciation`, `spoken` starts `''`).
  - `HeldMiscue? cycleHeldMiscue(HeldMiscue? current, int wordIndex)`: null -> `HeldMiscue(wordIndex)`; not self-corrected -> same object with `selfCorrected = true`; self-corrected -> null.
  - `class HeldMiscuesCard extends StatefulWidget` with `({required List<HeldMiscue> marks, required List<String> words, required VoidCallback onChanged, required VoidCallback onSave, bool saving = false})`. Lists `marks` sorted by `wordIndex`; each row: the word, a `ChoiceChip` per type, a self-corrected `Switch`/`CheckboxListTile`, a "What the learner said (optional)" `TextField` (keep one `TextEditingController` per `wordIndex` in the card's `State`, disposed on dispose), and the insertion note `This records the added word before “<word>”.` when Insertion is chosen. The save `FilledButton` and the note sit at the top of the card.
- Produces, in `reading_screen.dart`: `final Map<int, HeldMiscue> _held` (key = word index) on `_PhilIriReadingScreenState`; `Future<void> _saveHeld(List<String> words, int? wordsRead)` (Task 2 extends it).

- [ ] **Step 1: Replace the drawer-on-first-tap tests with failing held-mark tests**

In the `miscue drawer` group, delete `tap opens the drawer`, `pick and done saves` and `outside tap saves nothing` (they test the old first tap). Keep `outside tap on a marked word keeps it`, `cancel discards an edit on a narrow phone`, `remove` (saved miscues still open the drawer). Add a group `held marks`:

```dart
testWidgets('tap marks without a drawer or a save', (tester) async {
  final r = (await tester.runAsync(_reading))!;
  await _open(tester, r);
  await _tapWord(tester, 'boat');
  expect(find.byType(BottomSheet), findsNothing);
  expect(find.text('Choose the miscue types'), findsOneWidget);
  expect(find.text('Save 1 miscue'), findsOneWidget);
  expect(await tester.runAsync(() => _t.philIriVm.miscues(r.reading)), isEmpty);
});

testWidgets('tap again = self-corrected, third tap clears', (tester) async {
  // tap 'boat' twice: the row's self-corrected switch is on; third tap: card gone
});

testWidgets('save all keeps Mispronunciation by default', (tester) async {
  // tap 'boat', tap 'shore' twice; tap 'Save 2 miscues'
  // expect miscues == [(1, mispronunciation, sc false), (6, mispronunciation, sc true)]
  // expect the card is gone
});

testWidgets('a changed type and said text are saved', (tester) async {
  // tap 'boat'; enter 'bot' in the said field; pick Substitution in that row;
  // the said field still shows 'bot' (rebuild keeps it); save
  // expect single miscue (1, substitution, spokenText 'bot')
});

testWidgets('a saved word still opens the drawer while marks are held', (tester) async {
  // markMiscue(word 1, substitution) beforehand; open; tap 'shore' (held), tap 'boat'
  // expect BottomSheet shown; pick Omission, tap 'Done' (saves and reloads the reading)
  // expect the saved miscue is now omission AND 'Save 1 miscue' is still shown (reload kept the held mark)
});
```

Fill in each commented test in the style of the existing tests (`_tapWord`, `find.widgetWithText(ChoiceChip, …)` scoped with `find.ancestor`/`find.descendant` to the row, `tester.runAsync(() => _t.philIriVm.miscues(...))`). Word indices in `_passage`: `boat` = 1, `shore` = 6, `nets` = 12.

Update `marking a late word keeps the scroll position`: tap `nets`, then tap `Save 1 miscue` instead of the drawer steps; keep the no-spinner and same-scroll assertions.

- [ ] **Step 2: Run the tests to see them fail**

**DO NOT PLAY RESOURCE INTENSIVE GAMES**

Run: `flutter test test/ui/phil_iri_reading_screen_test.dart`
Expected: the new `held marks` tests FAIL (a BottomSheet opens on the first tap; no `Choose the miscue types`).

- [ ] **Step 3: Create `held_miscues.dart` with `HeldMiscue`, `cycleHeldMiscue` and `HeldMiscuesCard`**

Use the screen kit's `SectionCard` for the card so it matches the page. Button label: `marks.length == 1 ? 'Save 1 miscue' : 'Save ${marks.length} miscues'`; disabled while `saving`.

- [ ] **Step 4: Wire it into `reading_screen.dart`**

- Word `onTap`: `minuteEndNeeded` -> `_minuteEnd(i)` (unchanged); word has a saved miscue (`byWord[i] != null`) -> `_word(...)` (drawer, unchanged); else `setState` with `cycleHeldMiscue(_held[i], i)` (remove the key when null).
- `_WordTarget` gets `HeldMiscue? held`: when held, use the miscue or self-corrected colours plus a visible "not saved" distinction (your choice, e.g. a 2 px border in `colors.primary` with no fill); `_Legend` gains `Marked, not saved yet`.
- Show `HeldMiscuesCard` when `_held.isNotEmpty`, directly under the miscues `SectionCard` (narrow and wide layouts both, in the left column on wide).
- `_saveHeld`: set `saving`, call `vm.markMiscue(readingId:, wordIndex:, type:, spokenText:, selfCorrected:)` for each held mark in word order through `runAction` (where `PhilIriReading`); remove each one that returns non-null from `_held`; then `_again()` once.
- Miscue count tile and section title stay "saved" counts (held marks are not miscues yet).

- [ ] **Step 5: Run the tests to see them pass**

**DO NOT PLAY RESOURCE INTENSIVE GAMES**

Run: `flutter test test/ui/phil_iri_reading_screen_test.dart`
Expected: all tests PASS (timer bar group unchanged).

- [ ] **Step 6: Checks**

Run: `dart analyze` (0 errors), `dart run tool/check_vm_boundary.dart` (`OK: commands and ui import only ViewModels, models and their framework`), `dart run tool/check_tutor_imports.dart` (`OK: no admin file reachable from the tutor entries`).

- [ ] **Step 7: Give the owner the commit message**

```
feat(ui): Phil-IRI reading marks words live, types chosen after

- a tap on a word marks it (again = self-corrected, again = cleared) with no drawer and no save
- "Choose the miscue types" lists the marked words, Mispronunciation preselected; one button saves them all
- a word with a saved miscue still opens the drawer to change or remove it
```

---

### Task 2: Guards (leaving, failed save, one-minute end) and the handoff note

**Files:**
- Modify: `lib/ui/phil_iri/reading_screen.dart` (`build` -> wrap the `Scaffold` in `PopScope`; `_saveHeld`)
- Modify: `docs/handoff/screens/phil-iri.md` (section `### Timed reading: the digitized oral reading`, the drawer lines ~45-72)
- Test: `test/ui/phil_iri_reading_screen_test.dart`

**Interfaces:**
- Consumes: `_held`, `HeldMiscue`, `_saveHeld(List<String> words, int? wordsRead)` from Task 1.

- [ ] **Step 1: Write the failing tests (group `held marks`)**

```dart
testWidgets('back with held marks asks; cancel keeps them', (tester) async {
  // open the screen pushed from a plain route (so it can pop); tap 'boat';
  // tester.pageBack(); expect 'Discard 1 marked word?'; tap Cancel;
  // expect 'Save 1 miscue' still shown; pageBack again, tap 'Discard'; expect the screen gone
});

testWidgets('a failed save keeps the marks', (tester) async {
  // tap 'boat' and 'shore'; then, in runAsync, make markMiscue refuse by closing the session:
  //   _ctx.localDb.update('phil_iri_assessments', {'status': 'completed'}, where: 'id = ?', whereArgs: [r.session])
  // tap 'Save 2 miscues'
  // expect miscues isEmpty, a SnackBar is shown, and 'Save 2 miscues' is still shown
});

testWidgets('one minute: marks past the last word are pointed out', (tester) async {
  // one-minute reading; startTimer(at: now - 70 s); open; tap 'shore' = last word (wordsRead 7)
  // tap 'boat' (index 1) and 'nets' (index 12): both held; tap 'Save 2 miscues'
  // expect '1 marked word comes after the last word read'; tap 'Remove them'
  // expect miscues == [(1, mispronunciation)] and the card is gone
});
```

Fill the comments into real code in the style of the Task 1 tests. (Held marks made before the 60 s stop can't be set up in a widget test without waiting a real minute; that they survive the last-word tap follows from `_held` living in the screen's `State`, which a reload does not touch: covered by Task 1's "a saved word still opens the drawer while marks are held".)

- [ ] **Step 2: Run them to see them fail**

**DO NOT PLAY RESOURCE INTENSIVE GAMES**

Run: `flutter test test/ui/phil_iri_reading_screen_test.dart`
Expected: the three new tests FAIL (no dialog; no past-the-end check).

- [ ] **Step 3: Implement**

- `PopScope(canPop: _held.isEmpty, onPopInvokedWithResult: …)`: when the pop was blocked, `confirm(context, title: 'Discard N marked words?', body: 'They are not saved yet.', action: 'Discard', destructive: true)`; on yes clear `_held` and `Navigator.of(context).pop()`.
- `_saveHeld`: when `wordsRead != null` (one-minute reading with its last word saved), held marks with `wordIndex >= wordsRead` are past the end; ask with a dialog titled as in Global Constraints, actions `Remove them` (drop those from `_held`, then save the rest) and `Save anyway`; dismissing the dialog saves nothing.
- A failed `markMiscue` (runAction returns null) leaves that mark in `_held`; go on with the next ones.

- [ ] **Step 4: Run all the reading screen tests**

**DO NOT PLAY RESOURCE INTENSIVE GAMES**

Run: `flutter test test/ui/phil_iri_reading_screen_test.dart`
Expected: all PASS.

- [ ] **Step 5: Update the handoff note**

In `docs/handoff/screens/phil-iri.md`, Timed reading section: replace "tap a word and a drawer slides up" with the new flow (tap = mark, tap again = self-corrected, third = clear; "Choose the miscue types" list with Mispronunciation preselected, saving at once is fine; a saved miscue's tap opens the drawer), citing the spec path. Keep the ASCII mock in step with it (the drawer line becomes "saved word: drawer on tap").

- [ ] **Step 6: Checks**

**DO NOT PLAY RESOURCE INTENSIVE GAMES**

Run: `dart analyze`, `dart run tool/check_vm_boundary.dart`, `dart run tool/check_tutor_imports.dart`, then the whole UI test folder `flutter test test/ui/` (expected: all PASS).

- [ ] **Step 7: Give the owner the commit message**

```
feat(ui): Phil-IRI held marks: leave guard, failed saves, one-minute end

- leaving the reading with marks not saved asks first
- a mark whose save fails stays in the list; the others are saved
- one-minute reading: marks past the last word read are pointed out on save
- handoff phil-iri.md: mark live, choose types after

Known follow-ups not included here:
- marks not saved are lost if the app is closed mid-reading (spec approach C, deferred)
- the CRLA marking screen still reloads after every tap
```
