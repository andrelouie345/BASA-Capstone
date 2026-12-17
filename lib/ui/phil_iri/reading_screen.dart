// lib/ui/phil_iri/reading_screen.dart
// One passage reading of a Phil-IRI session (Screen 3 of the Phil-IRI flow —
// docs/handoff/screens/phil-iri.md):
// Calm, assessor-only live reading workspace:
// - App bar shows Learner Name, Grade/Section, Round, and live save status
//   ("All changes saved" vs. "Unsaved changes").
// - Top Compact Timer & Counter Bar (passage title, 00:00 clock, Start/Pause/
//   Stop/Restart, clean tonal "Enter the time", Words read / Time, Miscues,
//   and compact live result badge).
// - Desktop (>= 1000px): 58% Left full-height Reading Passage with natural
//   flow, high-contrast interactive word states (Not marked, Miscue,
//   Self-corrected, Last word read, Held) + 42% Right tabbed Comprehension
//   (full-width tappable answer rows) & Observations panel with an anchored
//   "Save reading" footer.
// - Phone (< 1000px): single scroll flow preserving scroll position on live
//   word marks (mark live, choose types after).
import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/models/phil_iri_answer.dart';
import '../../core/models/phil_iri_assessment.dart';
import '../../core/models/phil_iri_miscue.dart';
import '../../core/models/phil_iri_passage.dart';
import '../../core/models/phil_iri_question.dart';
import '../../core/models/phil_iri_reading.dart';
import '../../core/models/phil_iri_timer_event.dart';
import '../../core/models/phil_iri_types.dart';
import '../../core/models/section.dart';
import '../../core/models/student.dart';
import '../../viewmodels/phil_iri_viewmodel.dart';
import '../common/screen_kit.dart';
import '../theme/basa_theme.dart';
import 'held_miscues.dart';
import 'session_screen.dart';

class PhilIriReadingScreen extends StatefulWidget {
  final int assessmentId;
  final int readingId;
  const PhilIriReadingScreen({super.key, required this.assessmentId, required this.readingId});

  @override
  State<PhilIriReadingScreen> createState() => _PhilIriReadingScreenState();
}

enum _RightPaneTab { comprehension, observations }

/// Where a miscue is: the word, or "position not recorded" (imported).
String _miscueWhere(int? i, List<String> words) =>
    i == null ? 'Position not recorded' : '“${i < words.length ? words[i] : '?'}”';

String _learnerDisplayName(Student? s) {
  if (s == null) return 'Reading';
  final last = s.lastName.trim();
  final first = s.firstName.trim();
  final mid = (s.middleName ?? '').trim();
  final given = mid.isEmpty ? first : '$first ${mid[0]}.';
  if (last.isEmpty) return given.isEmpty ? s.lrn : given;
  if (given.isEmpty) return last;
  return '$last, $given';
}

class _ReadingData {
  final PhilIriReading reading;
  final PhilIriAssessment? session;
  final Student? student;
  final Section? section;
  /// Null = imported from the workbook without a passage ("Untitled"):
  /// no words to mark, and the ViewModel refuses edits (it may be deleted).
  final PhilIriPassage? passage;
  final List<PhilIriMiscue> miscues;
  final List<PhilIriQuestion> questions;
  final List<PhilIriAnswer> answers;
  final PhilIriPassageResult? result;
  final String? resultNote;
  /// The reading's timer (null for an Untitled imported reading: no timer).
  final PhilIriTimerState? timer;
  /// "Grade 7 · MOSY #1" for the timer bar.
  final String header;
  const _ReadingData(
    this.reading,
    this.session,
    this.student,
    this.section,
    this.passage,
    this.miscues,
    this.questions,
    this.answers,
    this.result,
    this.resultNote,
    this.timer,
    this.header,
  );
}

class _PhilIriReadingScreenState extends State<PhilIriReadingScreen> {
  int _reload = 0;
  void _again() => setState(() => _reload++);

  /// Words marked during the reading, not saved yet (key = word index).
  /// Lives here, not in the loaded data, so a reload never clears it.
  final _held = <int, HeldMiscue>{};
  bool _saving = false;
  _RightPaneTab? _rightTab;
  int _questionPage = 0;

  final _headerContext = ValueNotifier<({String title, String? subtitle})>((title: 'Reading', subtitle: null));

  @override
  void dispose() {
    _headerContext.dispose();
    super.dispose();
  }

  void _tapHeld(int index) => setState(() {
    final next = cycleHeldMiscue(_held[index], index);
    if (next == null) {
      _held.remove(index);
    } else {
      _held[index] = next;
    }
  });

  /// Saves every held mark with its type, in passage order; a mark whose
  /// save fails stays held (runAction shows why). One reload at the end.
  Future<void> _saveHeld(List<String> words, int? wordsRead) async {
    // One save at a time; while it runs, words and Back are inert (final review I1/I2).
    if (_saving) return;
    setState(() => _saving = true);
    final vm = vmsOf(context).philIri;
    // One minute: marks after the last word read are pointed out first.
    if (wordsRead != null) {
      final past = _held.keys.where((i) => i >= wordsRead).toList();
      if (past.isNotEmpty) {
        final n = past.length;
        final choice = await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: Text(
              n == 1
                  ? '1 marked word comes after the last word read'
                  : '$n marked words come after the last word read',
            ),
            content: Text(past.map((i) => '“${i < words.length ? words[i] : '?'}”').join(', ')),
            actions: [
              TextButton(onPressed: () => Navigator.of(context).pop(false), child: const Text('Save anyway')),
              FilledButton(onPressed: () => Navigator.of(context).pop(true), child: const Text('Remove them')),
            ],
          ),
        );
        if (!mounted) return;
        if (choice == null) {
          setState(() => _saving = false);
          return;
        }
        if (choice) setState(() => past.forEach(_held.remove));
        if (_held.isEmpty) {
          setState(() => _saving = false);
          return;
        }
      }
    }
    final marks = _held.values.toList()..sort((a, b) => a.wordIndex.compareTo(b.wordIndex));
    for (final m in marks) {
      if (!mounted) return;
      final saved = await runAction(
        context,
        () => vm.markMiscue(
          readingId: widget.readingId,
          wordIndex: m.wordIndex,
          type: m.type,
          spokenText: m.spoken.trim().isEmpty ? null : m.spoken.trim(),
          selfCorrected: m.selfCorrected,
        ),
        where: 'PhilIriReading',
      );
      if (saved != null) _held.remove(m.wordIndex);
    }
    if (!mounted) return;
    setState(() => _saving = false);
    _again();
  }

  /// Explicit Save reading button: saves any held marks, or confirms all changes are already saved.
  Future<void> _saveReading(List<String> words, int? wordsRead) async {
    if (_saving) return;
    if (_held.isNotEmpty) {
      await _saveHeld(words, wordsRead);
      if (mounted && _held.isEmpty) {
        showNote(context, 'Reading saved.');
      }
      return;
    }
    showNote(context, 'All changes are already saved.');
  }

  Future<void> _timing(PhilIriReading r) async {
    final oneMinute = r.method == PhilIriReadingMethod.oneMinute;
    final f = await askFields(
      context,
      title: oneMinute ? 'Words read in one minute' : 'Reading time',
      fields: [
        oneMinute
            ? FieldSpec('v', 'Words read', initial: r.wordsRead?.toString() ?? '', number: true)
            : FieldSpec('v', 'Reading time in seconds', initial: r.readingSeconds?.toString() ?? '', number: true),
      ],
    );
    final v = int.tryParse(f?['v'] ?? '');
    if (v == null || !mounted) return;
    final vm = vmsOf(context).philIri;
    await runAction(
      context,
      () => oneMinute ? vm.saveTiming(r.id!, wordsRead: v) : vm.saveTiming(r.id!, readingSeconds: v),
      done: 'Timing saved.',
      where: 'PhilIriReading',
    );
    _again();
  }

  Future<void> _word(int index, String word, PhilIriMiscue? existing) async {
    // The miscue drawer slides up from the bottom; tapping outside closes it
    // without a change (owner, 2026-11-28).
    final r = await showModalBottomSheet<_MiscueChoice>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _MiscueDrawer(word: word, existing: existing),
    );
    if (r == null || !mounted) return;
    final vm = vmsOf(context).philIri;
    if (r.remove) {
      await runAction(context, () => vm.removeMiscue(existing!.id!), where: 'PhilIriReading');
    } else if (existing != null) {
      await runAction(
        context,
        () => vm.updateMiscue(PhilIriMiscue(
          id: existing.id,
          readingId: existing.readingId,
          wordIndex: existing.wordIndex,
          type: r.type!,
          spokenText: r.spoken,
          selfCorrected: r.selfCorrected,
        )),
        where: 'PhilIriReading',
      );
    } else {
      await runAction(
        context,
        () => vm.markMiscue(
          readingId: widget.readingId,
          wordIndex: index,
          type: r.type!,
          spokenText: r.spoken,
          selfCorrected: r.selfCorrected,
        ),
        where: 'PhilIriReading',
      );
    }
    _again();
  }

  /// One minute: the word the learner reached when the timer stopped at 60 s.
  Future<void> _minuteEnd(int index) async {
    final vm = vmsOf(context).philIri;
    await runAction(
      context,
      () => vm.setMinuteEnd(widget.readingId, index),
      done: 'Last word saved.',
      where: 'PhilIriReading',
    );
    _again();
  }

  Future<void> _observe(PhilIriObservation o) async {
    final vm = vmsOf(context).philIri;
    await runAction(context, () => vm.saveObservation(widget.readingId, o), where: 'PhilIriReading');
    _again();
  }

  Future<void> _answer(PhilIriQuestion q, String? chosen, bool lookedBack) async {
    final vm = vmsOf(context).philIri;
    await runAction(
      context,
      () => vm.answer(readingId: widget.readingId, questionId: q.id!, chosen: chosen, lookedBack: lookedBack),
      where: 'PhilIriReading',
    );
    _again();
  }

  Future<void> _delete() async {
    if (!await confirm(
      context,
      title: 'Delete this reading?',
      body: 'Its miscues and answers are deleted too.',
      action: 'Delete',
      destructive: true,
    )) {
      return;
    }
    if (!mounted) return;
    final vm = vmsOf(context).philIri;
    final nav = Navigator.of(context);
    if (await runStep(
      context,
      () => vm.deleteReading(widget.readingId),
      done: 'Reading deleted.',
      where: 'PhilIriReading',
    )) {
      nav.pop();
    }
  }

  /// Back with marks not saved: ask before they are thrown away.
  Future<void> _leave(bool didPop) async {
    if (didPop || _held.isEmpty || _saving) return; // saving: the pop waits for it
    final n = _held.length;
    final nav = Navigator.of(context);
    if (!await confirm(
      context,
      title: n == 1 ? 'Discard 1 marked word?' : 'Discard $n marked words?',
      body: 'They are not saved yet.',
      action: 'Discard',
      destructive: true,
    )) {
      return;
    }
    if (!mounted) return;
    setState(_held.clear);
    nav.pop();
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: _held.isEmpty,
      onPopInvokedWithResult: (didPop, _) => _leave(didPop),
      child: _page(context),
    );
  }

  Widget _page(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final hasUnsaved = _held.isNotEmpty;

    return Scaffold(
      appBar: AppBar(
        title: ValueListenableBuilder<({String title, String? subtitle})>(
          valueListenable: _headerContext,
          builder: (context, info, _) {
            if (info.subtitle == null) {
              return Text(info.title, maxLines: 1, overflow: TextOverflow.ellipsis);
            }
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  info.title,
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w800,
                    color: colors.onSurface,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                Text(
                  info.subtitle!,
                  style: theme.textTheme.labelSmall?.copyWith(color: colors.onSurfaceVariant),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            );
          },
        ),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 4),
            child: Center(
              child: StatusChip(
                _saving
                    ? 'Saving…'
                    : hasUnsaved
                    ? 'Unsaved changes'
                    : 'All changes saved',
                tone: hasUnsaved ? StatusTone.warn : StatusTone.good,
                icon: hasUnsaved ? Icons.edit_note_rounded : Icons.cloud_done_outlined,
                shrink: true,
              ),
            ),
          ),
          PopupMenuButton<String>(
            tooltip: 'More options',
            onSelected: (_) => _delete(),
            itemBuilder: (_) => const [
              PopupMenuItem(
                value: 'delete',
                child: ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(Icons.delete_outline),
                  title: Text('Delete reading'),
                ),
              ),
            ],
          ),
        ],
      ),
      body: LoadView<_ReadingData?>(
        where: 'PhilIriReading',
        reloadKey: _reload,
        load: (vms) async {
          final vm = vms.philIri;
          final reading = (await vm.readings(widget.assessmentId))
              .where((r) => r.id == widget.readingId)
              .firstOrNull;
          if (reading == null) return null;
          final passageId = reading.passageId;
          final passage = passageId == null ? null : await vm.passage(passageId);
          if (passageId != null && passage == null) return null;
          // timer() also adds the one-minute stop when it is due (the app may have been closed),
          // so the reading is read again after it.
          final timer = passage == null ? null : await vm.timer(reading.id!);
          final session = await vm.getSession(widget.assessmentId);
          final current = timer == null
              ? reading
              : (await vm.readings(widget.assessmentId))
                    .where((r) => r.id == widget.readingId)
                    .firstOrNull ??
                reading;

          Section? section;
          Student? student;
          if (session != null) {
            try {
              final sections = await vms.section.localSections();
              section = sections.where((s) => s.id == session.sectionId).firstOrNull;
            } catch (_) {}
            try {
              final students = await vms.student.localStudents(session.sectionId);
              student = students.where((s) => s.id == session.studentId).firstOrNull;
            } catch (_) {}
          }

          PhilIriPassageResult? result;
          String? note;
          if (current.isTimed) {
            try {
              result = await vm.scoreReading(current.id!);
            } catch (e) {
              note = e.toString();
              debugPrint('PhilIriReading: $e');
            }
          }
          return _ReadingData(
            current,
            session,
            student,
            section,
            passage,
            await vm.miscues(reading.id!),
            passage == null ? const <PhilIriQuestion>[] : await vm.questions(passage.id!),
            await vm.answers(reading.id!),
            result,
            note,
            timer,
            [if (passage != null) 'Grade ${passage.level}', if (session != null) session.round.label].join(' · '),
          );
        },
        builder: (context, d, _) {
          if (d == null) {
            return const EmptyNote('This reading is not on this device.', icon: Icons.cloud_off_outlined);
          }

          final contextTitle = _learnerDisplayName(d.student);
          final contextSub = [
            if (d.section != null) 'Grade ${d.section!.gradeLevel} · ${d.section!.sectionName}',
            if (d.session != null) d.session!.round.label,
          ].join(' · ');
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (!mounted) return;
            final next = (title: contextTitle, subtitle: contextSub.isEmpty ? null : contextSub);
            if (_headerContext.value != next) _headerContext.value = next;
          });

          final r = d.reading;
          final passage = d.passage;
          final byWord = {
            for (final m in d.miscues)
              if (m.wordIndex != null) m.wordIndex!: m,
          };
          final words = passage?.words ?? const <String>[];
          final oneMinute = r.method == PhilIriReadingMethod.oneMinute;
          final imported = r.importedCorrect != null;
          final countedMiscues = d.miscues.where((m) => m.counts).length;
          final lastWordIndex = oneMinute && r.wordsRead != null && r.wordsRead! > 0
              ? r.wordsRead! - 1
              : null;

          final canManualTime =
              passage != null &&
              (d.timer == null || (d.timer!.status == PhilIriTimerStatus.none && d.timer!.events.isEmpty));

          final activeTab = _rightTab ??
              (d.questions.isNotEmpty ? _RightPaneTab.comprehension : _RightPaneTab.observations);

          final topBar = _ReadingTopBar(
            passageTitle: passage?.title ?? 'Untitled',
            headerMeta: d.header,
            reading: r,
            timer: d.timer,
            oneMinute: oneMinute,
            countedMiscues: countedMiscues,
            canManualTime: canManualTime,
            result: d.result,
            resultNote: d.resultNote,
            onTimerChanged: _again,
            onManualTime: () => _timing(r),
            passageMissingNote: passage == null
                ? 'Imported from the workbook without a passage'
                      '${r.importedWordCount == null ? '' : ' (${r.importedWordCount} words, typed)'}'
                      '${r.importedCorrect == null ? '' : ' · comprehension ${r.importedCorrect}/${r.importedTotal}'}. '
                      'It cannot be edited here; it can be deleted.'
                : null,
          );

          final minuteBanner = d.timer?.minuteEndNeeded == true
              ? Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                  decoration: BoxDecoration(
                    color: colors.tertiaryContainer,
                    borderRadius: BorderRadius.circular(BasaRadius.medium),
                    border: Border.all(color: colors.tertiary.withValues(alpha: 0.4)),
                  ),
                  child: Row(
                    children: [
                      Icon(Icons.touch_app_outlined, color: colors.onTertiaryContainer),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          'Tap the last word the learner read',
                          style: theme.textTheme.titleSmall?.copyWith(
                            color: colors.onTertiaryContainer,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
                  ),
                )
              : null;

          final passagePane = !r.method.isOral
              ? Material(
                  color: colors.surfaceContainerLowest,
                  elevation: 0,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(BasaRadius.large),
                    side: BorderSide(color: colors.outlineVariant.withValues(alpha: 0.55)),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Container(
                        height: 4,
                        color: colors.primary.withValues(alpha: 0.65),
                      ),
                      Padding(
                        padding: const EdgeInsets.all(22),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Icon(Icons.auto_stories_outlined, size: 18, color: colors.primary),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    passage?.title ?? 'Silent Reading',
                                    style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800),
                                  ),
                                ),
                                const StatusChip('Silent reading', shrink: true),
                              ],
                            ),
                            if (passage?.body != null) ...[
                              const SizedBox(height: 16),
                              Text(
                                passage!.body,
                                style: theme.textTheme.bodyLarge?.copyWith(fontSize: 18, height: 1.8),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ],
                  ),
                )
              : Container(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(BasaRadius.large),
                    boxShadow: [
                      BoxShadow(
                        color: colors.shadow.withValues(alpha: 0.08),
                        blurRadius: 18,
                        offset: const Offset(0, 6),
                      ),
                    ],
                  ),
                  child: Material(
                    color: colors.surfaceContainerLowest,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(BasaRadius.large),
                      side: BorderSide(color: colors.outlineVariant.withValues(alpha: 0.5)),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
                          decoration: BoxDecoration(
                            color: colors.surfaceContainerLow.withValues(alpha: 0.55),
                            border: Border(
                              bottom: BorderSide(color: colors.outlineVariant.withValues(alpha: 0.45)),
                            ),
                          ),
                          child: Wrap(
                            spacing: 12,
                            runSpacing: 8,
                            alignment: WrapAlignment.spaceBetween,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Container(
                                    width: 3,
                                    height: 18,
                                    decoration: BoxDecoration(
                                      color: colors.primary,
                                      borderRadius: BorderRadius.circular(2),
                                    ),
                                  ),
                                  const SizedBox(width: 10),
                                  Flexible(
                                    child: Text(
                                      passage == null ? 'Reading Passage' : 'Reading Sheet · tap any word to mark',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: theme.textTheme.titleSmall?.copyWith(
                                        fontWeight: FontWeight.w800,
                                        color: colors.onSurface,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              _Legend(showLastWord: lastWordIndex != null),
                            ],
                          ),
                        ),
                        Padding(
                          padding: const EdgeInsets.fromLTRB(22, 18, 22, 22),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              if (passage?.motivation != null && passage!.motivation!.trim().isNotEmpty) ...[
                                Container(
                                  width: double.infinity,
                                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                                  decoration: BoxDecoration(
                                    color: colors.primaryContainer.withValues(alpha: 0.25),
                                    borderRadius: BorderRadius.circular(BasaRadius.small),
                                    border: Border(
                                      left: BorderSide(color: colors.primary, width: 3),
                                    ),
                                  ),
                                  child: Text(
                                    passage.motivation!,
                                    style: theme.textTheme.bodySmall?.copyWith(
                                      color: colors.onSurfaceVariant,
                                      fontStyle: FontStyle.italic,
                                      height: 1.45,
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 16),
                              ],
                              Wrap(
                                spacing: 1,
                                runSpacing: 4,
                                children: [
                                  for (var i = 0; i < words.length; i++)
                                    _WordTarget(
                                      word: words[i],
                                      miscue: byWord[i],
                                      held: _held[i],
                                      isLastWordRead: lastWordIndex == i,
                                      // Last word of a one-minute reading; a saved miscue opens the drawer;
                                      // any other word is marked live (no drawer, no save).
                                      onTap: _saving
                                          ? null
                                          : () => d.timer?.minuteEndNeeded == true
                                              ? _minuteEnd(i)
                                              : byWord[i] != null
                                              ? _word(i, words[i], byWord[i])
                                              : _tapHeld(i),
                                    ),
                                ],
                              ),
                              if (d.miscues.isNotEmpty) ...[
                                const SizedBox(height: 20),
                                Divider(height: 1, color: colors.outlineVariant.withValues(alpha: 0.5)),
                                const SizedBox(height: 12),
                                Text(
                                  'Saved miscues (${d.miscues.length})',
                                  style: theme.textTheme.labelLarge?.copyWith(
                                    color: colors.onSurfaceVariant,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                const SizedBox(height: 6),
                                for (final m in d.miscues)
                                  ListRow(
                                    leading: IconBadge(
                                      m.selfCorrected ? Icons.undo_rounded : Icons.close_rounded,
                                      size: 32,
                                      background: m.selfCorrected
                                          ? colors.secondaryContainer
                                          : colors.errorContainer,
                                      foreground: m.selfCorrected
                                          ? colors.onSecondaryContainer
                                          : colors.onErrorContainer,
                                    ),
                                    // Imported miscues have no word position: listed, not tappable.
                                    title:
                                        '${_miscueWhere(m.wordIndex, words)}: ${m.type.label}'
                                        '${m.spokenText == null ? '' : ' (said “${m.spokenText}”)'}'
                                        '${m.selfCorrected ? ' · self-corrected' : ''}',
                                    trailing: m.wordIndex != null && m.wordIndex! < words.length
                                        ? const [Icon(Icons.edit_outlined, size: 17)]
                                        : const [],
                                    onTap: m.wordIndex != null && m.wordIndex! < words.length
                                        ? () => _word(m.wordIndex!, words[m.wordIndex!], m)
                                        : null,
                                  ),
                              ],
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                );

          final heldCard = !r.method.isOral || _held.isEmpty
              ? null
              : HeldMiscuesCard(
                  marks: _held.values.toList(),
                  words: words,
                  saving: _saving,
                  onChanged: () => setState(() {}),
                  onSave: () => _saveHeld(words, oneMinute ? r.wordsRead : null),
                );

          final safeQuestionPage = d.questions.isEmpty
              ? 0
              : _questionPage.clamp(0, d.questions.length - 1);

          final scoringPanel = _RightScoringPanel(
            activeTab: activeTab,
            onTabChanged: (t) => setState(() => _rightTab = t),
            questions: d.questions,
            questionIndex: safeQuestionPage,
            onQuestionChanged: (idx) => setState(() => _questionPage = idx),
            answers: d.answers,
            imported: imported,
            importedCorrect: r.importedCorrect,
            observation: r.observation,
            onAnswer: _answer,
            onObserve: _observe,
            unsavedCount: _held.length,
            saving: _saving,
            onSaveReading: () => _saveReading(words, oneMinute ? r.wordsRead : null),
          );

          return LayoutBuilder(
            builder: (context, c) {
              if (c.maxWidth >= 1000) {
                // Desktop: full-width compact timer bar on top, then 58% Left Passage / 42% Right Scoring Panel.
                return PageBody(
                  maxWidth: 1320,
                  children: [
                    topBar,
                    if (minuteBanner != null) ...[
                      const SizedBox(height: 12),
                      minuteBanner,
                    ],
                    const SizedBox(height: 14),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          flex: 58,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              passagePane,
                              if (heldCard != null) ...[
                                const SizedBox(height: 14),
                                heldCard,
                              ],
                            ],
                          ),
                        ),
                        const SizedBox(width: 16),
                        Expanded(
                          flex: 42,
                          child: scoringPanel,
                        ),
                      ],
                    ),
                  ],
                );
              }

              // Phone / narrow: single scroll flow preserving scroll stability during live marking.
              return PageBody(
                children: [
                  topBar,
                  ?minuteBanner,
                  passagePane,
                  ?heldCard,
                  scoringPanel,
                ],
              );
            },
          );
        },
      ),
    );
  }
}

// ---- Top Compact Timer & Counter Bar ----

class _ReadingTopBar extends StatelessWidget {
  final String passageTitle;
  final String headerMeta;
  final PhilIriReading reading;
  final PhilIriTimerState? timer;
  final bool oneMinute;
  final int countedMiscues;
  final bool canManualTime;
  final PhilIriPassageResult? result;
  final String? resultNote;
  final VoidCallback onTimerChanged;
  final VoidCallback onManualTime;
  final String? passageMissingNote;

  const _ReadingTopBar({
    required this.passageTitle,
    required this.headerMeta,
    required this.reading,
    required this.timer,
    required this.oneMinute,
    required this.countedMiscues,
    required this.canManualTime,
    required this.result,
    required this.resultNote,
    required this.onTimerChanged,
    required this.onManualTime,
    required this.passageMissingNote,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final res = result;

    final timeValue = oneMinute
        ? (reading.wordsRead?.toString() ?? 'Not yet')
        : (reading.readingSeconds == null ? 'Not yet' : '${reading.readingSeconds} s');

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: colors.surfaceContainerLowest,
        borderRadius: BorderRadius.circular(BasaRadius.large),
        border: Border.all(color: colors.outlineVariant.withValues(alpha: 0.7)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: 10,
            runSpacing: 8,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.auto_stories_outlined, size: 18, color: colors.primary),
                  const SizedBox(width: 8),
                  Flexible(
                    child: Text(
                      [passageTitle, if (headerMeta.isNotEmpty) headerMeta].join(' · '),
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w800,
                        color: colors.onSurface,
                      ),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  StatusChip(readingMethodLabel(reading.method), shrink: true),
                  if (canManualTime)
                    OutlinedButton.icon(
                      onPressed: onManualTime,
                      icon: const Icon(Icons.edit_calendar_outlined, size: 17),
                      label: const Text('Enter the time'),
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size(0, 38),
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                      ),
                    ),
                ],
              ),
            ],
          ),
          if (passageMissingNote != null) ...[
            const SizedBox(height: 10),
            Text(
              passageMissingNote!,
              style: theme.textTheme.bodySmall?.copyWith(color: colors.onSurfaceVariant),
            ),
          ],
          const SizedBox(height: 12),
          LayoutBuilder(
            builder: (context, constraints) {
              final wide = constraints.maxWidth >= 780;
              final timerWidget = timer == null
                  ? null
                  : _TimerBar(
                      readingId: reading.id!,
                      state: timer!,
                      oneMinute: oneMinute,
                      header: headerMeta,
                      onChanged: onTimerChanged,
                      typed: timer!.events.isNotEmpty
                          ? null
                          : oneMinute
                          ? (reading.wordsRead == null ? null : '${reading.wordsRead} words')
                          : (reading.readingSeconds == null ? null : '${reading.readingSeconds} s'),
                    );

              final counters = Wrap(
                spacing: 10,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  _MiniCounter(
                    icon: Icons.timer_outlined,
                    label: oneMinute ? 'Words read' : 'Time',
                    value: timeValue,
                  ),
                  if (reading.method.isOral)
                    _MiniCounter(
                      icon: Icons.spellcheck_rounded,
                      label: 'Miscues',
                      value: '$countedMiscues',
                    ),
                  if (res != null)
                    _LiveResultPill(result: res)
                  else if (resultNote != null)
                    const StatusChip('No result yet', tone: StatusTone.neutral, shrink: true),
                ],
              );

              if (wide && timerWidget != null) {
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Flexible(flex: 3, child: timerWidget),
                    const SizedBox(width: 14),
                    Expanded(
                      flex: 2,
                      child: Align(alignment: Alignment.centerRight, child: counters),
                    ),
                  ],
                );
              }
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  ?timerWidget,
                  if (timerWidget != null) const SizedBox(height: 10),
                  counters,
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}

class _MiniCounter extends StatelessWidget {
  final IconData icon;
  final String label;
  final String value;

  const _MiniCounter({
    required this.icon,
    required this.label,
    required this.value,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: colors.surfaceContainerLow,
        borderRadius: BorderRadius.circular(BasaRadius.small),
        border: Border.all(color: colors.outlineVariant.withValues(alpha: 0.6)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 16, color: colors.primary),
          const SizedBox(width: 8),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                label,
                style: theme.textTheme.labelSmall?.copyWith(color: colors.onSurfaceVariant),
              ),
              Text(
                value,
                style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w800,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _LiveResultPill extends StatelessWidget {
  final PhilIriPassageResult result;
  const _LiveResultPill({required this.result});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final parts = <String>[
      if (!result.silent && result.wordReadingPercent != null) '${result.wordReadingPercent}% acc',
      if (result.wordsPerMinute != null) '${result.wordsPerMinute!.round()} WPM',
      if (result.comprehensionPercent != null) 'Comp ${result.comprehensionPercent}%',
    ];

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: colors.surfaceContainerLow,
        borderRadius: BorderRadius.circular(BasaRadius.small),
        border: Border.all(color: colors.outlineVariant.withValues(alpha: 0.6)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          StatusChip(result.profile.label, tone: philIriLevelTone(result.profile), shrink: true),
          if (parts.isNotEmpty) ...[
            const SizedBox(height: 3),
            Text(
              parts.join(' · '),
              style: theme.textTheme.labelSmall?.copyWith(
                color: colors.onSurfaceVariant,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

// ---- Right Pane: Elevated Scoring Deck (Paginated Comprehension & Observations) ----

class _RightScoringPanel extends StatelessWidget {
  final _RightPaneTab activeTab;
  final ValueChanged<_RightPaneTab> onTabChanged;
  final List<PhilIriQuestion> questions;
  final int questionIndex;
  final ValueChanged<int> onQuestionChanged;
  final List<PhilIriAnswer> answers;
  final bool imported;
  final int? importedCorrect;
  final PhilIriObservation observation;
  final void Function(PhilIriQuestion q, String? chosen, bool lookedBack) onAnswer;
  final ValueChanged<PhilIriObservation> onObserve;
  final int unsavedCount;
  final bool saving;
  final VoidCallback onSaveReading;

  const _RightScoringPanel({
    required this.activeTab,
    required this.onTabChanged,
    required this.questions,
    required this.questionIndex,
    required this.onQuestionChanged,
    required this.answers,
    required this.imported,
    required this.importedCorrect,
    required this.observation,
    required this.onAnswer,
    required this.onObserve,
    required this.unsavedCount,
    required this.saving,
    required this.onSaveReading,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final obsCount = observation.labels.length;
    final hasQuestions = questions.isNotEmpty;
    final answerByQuestion = {for (final a in answers) a.questionId: a};
    final activeQuestion = hasQuestions ? questions[questionIndex] : null;
    final progressRatio = hasQuestions ? (answers.length / questions.length).clamp(0.0, 1.0) : 0.0;

    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(BasaRadius.large),
        boxShadow: [
          BoxShadow(
            color: colors.shadow.withValues(alpha: 0.08),
            blurRadius: 18,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Material(
        color: colors.surfaceContainerLow,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(BasaRadius.large),
          side: BorderSide(color: colors.outlineVariant.withValues(alpha: 0.55)),
        ),
        clipBehavior: Clip.antiAlias,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 14, 14, 12),
              child: SegmentedButton<_RightPaneTab>(
                selected: {activeTab},
                showSelectedIcon: false,
                onSelectionChanged: (set) => onTabChanged(set.first),
                segments: [
                  ButtonSegment<_RightPaneTab>(
                    value: _RightPaneTab.comprehension,
                    icon: const Icon(Icons.quiz_outlined, size: 17),
                    label: Text(
                      hasQuestions ? 'Comprehension (${answers.length}/${questions.length})' : 'Comprehension',
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  ButtonSegment<_RightPaneTab>(
                    value: _RightPaneTab.observations,
                    icon: const Icon(Icons.visibility_outlined, size: 17),
                    label: Text(
                      obsCount > 0 ? 'Observations ($obsCount)' : 'Observations',
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
            ),
            Divider(height: 1, thickness: 1, color: colors.outlineVariant.withValues(alpha: 0.5)),
            Padding(
              padding: const EdgeInsets.all(14),
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 180),
                child: activeTab == _RightPaneTab.comprehension
                    ? KeyedSubtree(
                        key: const ValueKey<String>('tab-comprehension'),
                        child: !hasQuestions
                            ? const EmptyNote(
                                'This passage has no comprehension questions.',
                                icon: Icons.quiz_outlined,
                              )
                            : imported
                            ? Material(
                                color: colors.surfaceContainerLowest,
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(BasaRadius.medium),
                                  side: BorderSide(color: colors.outlineVariant.withValues(alpha: 0.55)),
                                ),
                                child: Padding(
                                  padding: const EdgeInsets.all(16),
                                  child: Text(
                                    'Comprehension: $importedCorrect/${questions.length} (imported, no per-question answers)',
                                    style: theme.textTheme.bodyMedium,
                                  ),
                                ),
                              )
                            : Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  // Progress & quick-jump question navigator
                                  Row(
                                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                    children: [
                                      Text(
                                        'Question ${questionIndex + 1} of ${questions.length}',
                                        style: theme.textTheme.labelLarge?.copyWith(
                                          fontWeight: FontWeight.w800,
                                          color: colors.onSurface,
                                          fontFeatures: const [FontFeature.tabularFigures()],
                                        ),
                                      ),
                                      Text(
                                        '${answers.length} of ${questions.length} answered',
                                        style: theme.textTheme.labelSmall?.copyWith(
                                          color: colors.onSurfaceVariant,
                                          fontWeight: FontWeight.w600,
                                          fontFeatures: const [FontFeature.tabularFigures()],
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 6),
                                  ClipRRect(
                                    borderRadius: BorderRadius.circular(4),
                                    child: LinearProgressIndicator(
                                      value: progressRatio,
                                      minHeight: 5,
                                      backgroundColor: colors.surfaceContainerHighest,
                                      color: colors.primary,
                                    ),
                                  ),
                                  const SizedBox(height: 12),
                                  Wrap(
                                    spacing: 6,
                                    runSpacing: 6,
                                    children: [
                                      for (var i = 0; i < questions.length; i++)
                                        _QuestionStepPill(
                                          key: ValueKey<String>('comp-step-${i + 1}'),
                                          number: i + 1,
                                          active: i == questionIndex,
                                          answer: answerByQuestion[questions[i].id],
                                          onTap: () => onQuestionChanged(i),
                                        ),
                                    ],
                                  ),
                                  const SizedBox(height: 14),
                                  AnimatedSwitcher(
                                    duration: const Duration(milliseconds: 160),
                                    child: KeyedSubtree(
                                      key: ValueKey<int>(activeQuestion!.id ?? questionIndex),
                                      child: _QuestionTile(
                                        question: activeQuestion,
                                        answer: answerByQuestion[activeQuestion.id],
                                        onAnswer: (chosen, lb) => onAnswer(activeQuestion, chosen, lb),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(height: 12),
                                  Row(
                                    children: [
                                      Expanded(
                                        child: OutlinedButton.icon(
                                          onPressed: questionIndex > 0
                                              ? () => onQuestionChanged(questionIndex - 1)
                                              : null,
                                          icon: const Icon(Icons.arrow_back_rounded, size: 17),
                                          label: const Text('Previous'),
                                          style: OutlinedButton.styleFrom(
                                            minimumSize: const Size(0, 40),
                                            padding: const EdgeInsets.symmetric(horizontal: 12),
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 10),
                                      Expanded(
                                        child: FilledButton.icon(
                                          onPressed: questionIndex + 1 < questions.length
                                              ? () => onQuestionChanged(questionIndex + 1)
                                              : null,
                                          iconAlignment: IconAlignment.end,
                                          icon: const Icon(Icons.arrow_forward_rounded, size: 17),
                                          label: const Text('Next'),
                                          style: FilledButton.styleFrom(
                                            backgroundColor: colors.primaryContainer,
                                            foregroundColor: colors.onPrimaryContainer,
                                            side: BorderSide(color: colors.primary.withValues(alpha: 0.45)),
                                            minimumSize: const Size(0, 40),
                                            padding: const EdgeInsets.symmetric(horizontal: 12),
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                      )
                    : KeyedSubtree(
                        key: const ValueKey<String>('tab-observations'),
                        child: Material(
                          color: colors.surfaceContainerLowest,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(BasaRadius.medium),
                            side: BorderSide(color: colors.outlineVariant.withValues(alpha: 0.55)),
                          ),
                          clipBehavior: Clip.antiAlias,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                            child: _Observations(value: observation, onChanged: onObserve),
                          ),
                        ),
                      ),
              ),
            ),
            Divider(height: 1, thickness: 1, color: colors.outlineVariant.withValues(alpha: 0.5)),
            Container(
              color: colors.surfaceContainerLowest,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              child: Wrap(
                spacing: 12,
                runSpacing: 8,
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        unsavedCount > 0 ? Icons.pending_outlined : Icons.check_circle_outline_rounded,
                        size: 16,
                        color: unsavedCount > 0 ? colors.secondary : colors.tertiary,
                      ),
                      const SizedBox(width: 6),
                      Text(
                        unsavedCount > 0
                            ? '$unsavedCount unsaved ${unsavedCount == 1 ? 'mark' : 'marks'}'
                            : 'All changes saved',
                        style: theme.textTheme.labelMedium?.copyWith(
                          color: colors.onSurfaceVariant,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                  FilledButton.icon(
                    onPressed: saving ? null : onSaveReading,
                    icon: saving
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.save_outlined, size: 18),
                    label: Text(saving ? 'Saving…' : 'Save reading'),
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(0, 40),
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _QuestionStepPill extends StatelessWidget {
  final int number;
  final bool active;
  final PhilIriAnswer? answer;
  final VoidCallback onTap;

  const _QuestionStepPill({
    super.key,
    required this.number,
    required this.active,
    required this.answer,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final answered = answer != null;
    final correct = answer?.isCorrect == true;

    final Color bg;
    final Color fg;
    final Color border;
    if (active) {
      bg = colors.primary;
      fg = colors.onPrimary;
      border = colors.primary;
    } else if (answered && correct) {
      bg = colors.tertiaryContainer;
      fg = colors.onTertiaryContainer;
      border = colors.tertiary.withValues(alpha: 0.6);
    } else if (answered) {
      bg = colors.errorContainer.withValues(alpha: 0.75);
      fg = colors.onErrorContainer;
      border = colors.error.withValues(alpha: 0.55);
    } else {
      bg = colors.surfaceContainerLowest;
      fg = colors.onSurfaceVariant;
      border = colors.outlineVariant.withValues(alpha: 0.75);
    }

    return Material(
      color: bg,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: BorderSide(color: border, width: active ? 1.5 : 1),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                '$number',
                style: theme.textTheme.labelMedium?.copyWith(
                  color: fg,
                  fontWeight: FontWeight.w800,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
              if (answered && !active) ...[
                const SizedBox(width: 4),
                Icon(
                  correct ? Icons.check_rounded : Icons.close_rounded,
                  size: 13,
                  color: fg,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// The reading timer (handoff phil-iri.md, Timed reading): the clock and the
/// buttons for its state. While it runs it asks the ViewModel once a second
/// for the clock; when the timer has stopped (a one-minute reading at 60 s)
/// the whole reading reloads.
class _TimerBar extends StatefulWidget {
  final int readingId;
  final PhilIriTimerState state;
  final bool oneMinute;
  final String header;
  final VoidCallback onChanged;
  final String? typed;
  const _TimerBar({
    required this.readingId,
    required this.state,
    required this.oneMinute,
    required this.header,
    required this.onChanged,
    this.typed,
  });

  @override
  State<_TimerBar> createState() => _TimerBarState();
}

class _TimerBarState extends State<_TimerBar> {
  late PhilIriTimerState _s = widget.state;
  Timer? _tick;

  @override
  void initState() {
    super.initState();
    _sync();
  }

  bool _ticking = false;

  @override
  void didUpdateWidget(_TimerBar old) {
    super.didUpdateWidget(old);
    // A rebuild (keyboard, rotation, resize) mustn't put the clock back to the
    // last load's value or restart the ticker; only a new state does.
    if (!identical(old.state, widget.state)) {
      _s = widget.state;
      _sync();
    }
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  void _sync() {
    _tick?.cancel();
    _tick = _s.status == PhilIriTimerStatus.running
        ? Timer.periodic(const Duration(seconds: 1), (_) => _refresh())
        : null;
  }

  Future<void> _refresh() async {
    if (!mounted || _ticking) return; // the last tick is still on its way
    _ticking = true;
    final vm = vmsOf(context).philIri;
    try {
      final s = await vm.timer(widget.readingId);
      if (!mounted) return;
      if (s.status != PhilIriTimerStatus.running) {
        _tick?.cancel();
        widget.onChanged();
      } else {
        setState(() => _s = s);
      }
    } catch (e) {
      debugPrint('PhilIriReading timer: $e');
    } finally {
      _ticking = false;
    }
  }

  /// Start; on a reading timed on paper, ask first: the timer replaces the typed time.
  Future<void> _start() async {
    final typed = widget.typed;
    if (typed != null &&
        (!await confirm(
              context,
              title: 'Start the timer?',
              body: 'This replaces the typed time ($typed).',
              action: 'Start',
            ) ||
            !mounted)) {
      return;
    }
    await _act((vm) => vm.startTimer(widget.readingId));
  }

  Future<void> _act(Future<PhilIriTimerState> Function(PhilIriViewModel vm) call) async {
    final vm = vmsOf(context).philIri;
    final r = await runAction(context, () => call(vm), where: 'PhilIriReading');
    if (r != null && mounted) widget.onChanged();
  }

  Future<void> _restart() async {
    if (!await confirm(
      context,
      title: 'Time this reading again?',
      body: 'The first timing stays in the record.',
      action: 'Restart',
    )) {
      return;
    }
    if (mounted) await _act((vm) => vm.resetTimer(widget.readingId));
  }

  static String _clock(Duration d) =>
      '${d.inMinutes.toString().padLeft(2, '0')}:${(d.inSeconds % 60).toString().padLeft(2, '0')}';

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final id = widget.readingId;
    final statusLabel = switch (_s.status) {
      PhilIriTimerStatus.none => 'Ready to time',
      PhilIriTimerStatus.running => 'Timing',
      PhilIriTimerStatus.paused => 'Paused',
      PhilIriTimerStatus.stopped when widget.oneMinute => 'Time limit reached',
      PhilIriTimerStatus.stopped => 'Stopped',
    };
    final buttons = switch (_s.status) {
      PhilIriTimerStatus.none => [
        FilledButton.icon(
          onPressed: _start,
          icon: const Icon(Icons.play_arrow_rounded),
          label: const Text('Start'),
          style: FilledButton.styleFrom(minimumSize: const Size(0, 42)),
        ),
      ],
      PhilIriTimerStatus.running => [
        FilledButton.tonalIcon(
          onPressed: () => _act((vm) => vm.pauseTimer(id)),
          icon: const Icon(Icons.pause_rounded),
          label: const Text('Pause'),
          style: FilledButton.styleFrom(minimumSize: const Size(0, 42)),
        ),
        // A one-minute reading stops by itself at 60 s.
        if (!widget.oneMinute)
          FilledButton.icon(
            onPressed: () => _act((vm) => vm.stopTimer(id)),
            icon: const Icon(Icons.stop_rounded),
            label: const Text('Stop'),
            style: FilledButton.styleFrom(minimumSize: const Size(0, 42)),
          ),
      ],
      PhilIriTimerStatus.paused => [
        FilledButton.tonalIcon(
          onPressed: () => _act((vm) => vm.resumeTimer(id)),
          icon: const Icon(Icons.play_arrow_rounded),
          label: const Text('Resume'),
          style: FilledButton.styleFrom(minimumSize: const Size(0, 42)),
        ),
        if (!widget.oneMinute)
          FilledButton.icon(
            onPressed: () => _act((vm) => vm.stopTimer(id)),
            icon: const Icon(Icons.stop_rounded),
            label: const Text('Stop'),
            style: FilledButton.styleFrom(minimumSize: const Size(0, 42)),
          ),
      ],
      PhilIriTimerStatus.stopped => [
        OutlinedButton.icon(
          onPressed: _restart,
          icon: const Icon(Icons.replay_rounded),
          label: const Text('Restart'),
          style: OutlinedButton.styleFrom(minimumSize: const Size(0, 42)),
        ),
      ],
    };

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: colors.surfaceContainerLow,
        borderRadius: BorderRadius.circular(BasaRadius.medium),
        border: Border.all(
          color: _s.status == PhilIriTimerStatus.running
              ? colors.primary.withValues(alpha: 0.6)
              : colors.outlineVariant.withValues(alpha: 0.6),
        ),
      ),
      child: Wrap(
        spacing: 14,
        runSpacing: 8,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Wrap(
            spacing: 10,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                _clock(_s.elapsed),
                style: theme.textTheme.headlineMedium?.copyWith(
                  fontWeight: FontWeight.w800,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(statusLabel, style: theme.textTheme.labelLarge?.copyWith(fontWeight: FontWeight.w700)),
                  if (widget.oneMinute && _s.status != PhilIriTimerStatus.stopped)
                    Text(
                      'Stops automatically at 01:00',
                      style: theme.textTheme.labelSmall?.copyWith(color: colors.onSurfaceVariant),
                    ),
                  if (_s.events.isNotEmpty)
                    Text(
                      _s.timedInBasa ? 'Timed in BASA' : 'Time typed in',
                      style: theme.textTheme.labelSmall?.copyWith(color: colors.onSurfaceVariant),
                    ),
                ],
              ),
            ],
          ),
          ...buttons,
        ],
      ),
    );
  }
}

/// One passage word: flows like clean book prose when unmarked, and pops as
/// a tactile semantic pill when marked as a miscue, self-correction, or flag.
class _WordTarget extends StatelessWidget {
  final String word;
  final PhilIriMiscue? miscue;
  /// Marked during the reading, not saved yet.
  final HeldMiscue? held;
  final bool isLastWordRead;
  final VoidCallback? onTap;
  const _WordTarget({
    required this.word,
    required this.miscue,
    this.held,
    this.isLastWordRead = false,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final m = miscue;
    final h = held;
    final marked = m != null || h != null;
    final selfCorrected = m?.selfCorrected ?? h?.selfCorrected ?? false;

    final Color bg;
    final Color fg;
    final BorderSide side;

    if (!marked && !isLastWordRead) {
      bg = Colors.transparent;
      fg = colors.onSurface;
      side = BorderSide.none;
    } else if (!marked && isLastWordRead) {
      bg = colors.tertiaryContainer.withValues(alpha: 0.45);
      fg = colors.onTertiaryContainer;
      side = BorderSide(color: colors.tertiary, width: 1.5);
    } else if (selfCorrected) {
      bg = colors.secondaryContainer;
      fg = colors.onSecondaryContainer;
      side = h != null
          ? BorderSide(color: colors.primary, width: 2.5)
          : BorderSide(color: colors.secondary.withValues(alpha: 0.7));
    } else {
      bg = colors.errorContainer;
      fg = colors.onErrorContainer;
      side = h != null
          ? BorderSide(color: colors.primary, width: 2.5)
          : BorderSide(color: colors.error.withValues(alpha: 0.75));
    }

    final target = Material(
      color: bg,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8), side: side),
      child: InkWell(
        onTap: onTap,
        hoverColor: colors.surfaceContainerHigh.withValues(alpha: 0.7),
        borderRadius: BorderRadius.circular(8),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 40),
          child: Padding(
            padding: EdgeInsets.symmetric(
              horizontal: marked || isLastWordRead ? 7 : 4,
              vertical: 6,
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  word,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodyLarge?.copyWith(
                    fontSize: 18,
                    height: 1.35,
                    color: fg,
                    fontWeight: marked || isLastWordRead ? FontWeight.w700 : FontWeight.w400,
                    decoration: marked && !selfCorrected ? TextDecoration.lineThrough : null,
                    decorationColor: fg,
                  ),
                ),
                if (isLastWordRead) ...[
                  const SizedBox(width: 5),
                  Icon(Icons.flag_rounded, size: 15, color: colors.tertiary),
                ],
              ],
            ),
          ),
        ),
      ),
    );
    return m == null ? target : Tooltip(message: m.type.label, child: target);
  }
}

/// Clean color-key legend for word states.
class _Legend extends StatelessWidget {
  final bool showLastWord;
  const _Legend({this.showLastWord = false});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    Widget item(String label, Color bg, Color border, {IconData? icon}) => Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 14,
          height: 14,
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(4),
            border: Border.all(color: border, width: 1.5),
          ),
          child: icon == null ? null : Icon(icon, size: 10, color: border),
        ),
        const SizedBox(width: 6),
        Flexible(
          child: Text(
            label,
            style: theme.textTheme.labelSmall?.copyWith(
              color: colors.onSurfaceVariant,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ],
    );

    return Wrap(
      spacing: 14,
      runSpacing: 6,
      children: [
        item('Not marked', colors.surfaceContainerLowest, colors.outlineVariant),
        item('Miscue', colors.errorContainer, colors.error),
        item('Self-corrected', colors.secondaryContainer, colors.secondary),
        if (showLastWord)
          item('Last word read', colors.tertiaryContainer, colors.tertiary, icon: Icons.flag_rounded),
      ],
    );
  }
}

class _MiscueChoice {
  final bool remove;
  final PhilIriMiscueType? type;
  final String? spoken;
  final bool selfCorrected;
  const _MiscueChoice({this.remove = false, this.type, this.spoken, this.selfCorrected = false});
}

class _MiscueDrawer extends StatefulWidget {
  final String word;
  final PhilIriMiscue? existing;
  const _MiscueDrawer({required this.word, this.existing});

  @override
  State<_MiscueDrawer> createState() => _MiscueDrawerState();
}

class _MiscueDrawerState extends State<_MiscueDrawer> {
  late PhilIriMiscueType? _type = widget.existing?.type;
  late bool _self = widget.existing?.selfCorrected ?? false;
  late final _spoken = TextEditingController(text: widget.existing?.spokenText ?? '');

  @override
  void dispose() {
    _spoken.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final type = _type;
    return SafeArea(
      child: Padding(
        // Keeps the "said" field above the keyboard.
        padding: EdgeInsets.fromLTRB(20, 0, 20, 16 + MediaQuery.viewInsetsOf(context).bottom),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('“${widget.word}”', style: theme.textTheme.titleLarge),
              const SizedBox(height: 12),
              Text('Choose a miscue type', style: theme.textTheme.titleSmall),
              const SizedBox(height: 6),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final t in PhilIriMiscueType.values)
                    ChoiceChip(
                      label: Text(t.label),
                      selected: _type == t,
                      onSelected: (_) => setState(() => _type = t),
                    ),
                ],
              ),
              if (type == PhilIriMiscueType.insertion)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                    'This records the added word before “${widget.word}”.',
                    style: theme.textTheme.bodySmall,
                  ),
                ),
              const SizedBox(height: 12),
              TextField(
                controller: _spoken,
                decoration: const InputDecoration(labelText: 'What the learner said (optional)'),
              ),
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                value: _self,
                onChanged: (v) => setState(() => _self = v ?? false),
                title: const Text('Self-corrected (recorded, not counted)'),
              ),
              const SizedBox(height: 8),
              OverflowBar(
                alignment: MainAxisAlignment.end,
                overflowAlignment: OverflowBarAlignment.end,
                spacing: 8,
                overflowSpacing: 8,
                children: [
                  if (widget.existing != null)
                    TextButton.icon(
                      onPressed: () => Navigator.of(context).pop(const _MiscueChoice(remove: true)),
                      icon: const Icon(Icons.delete_outline),
                      label: const Text('Remove miscue'),
                    ),
                  TextButton(
                    onPressed: () => Navigator.of(context).pop(),
                    child: const Text('Cancel'),
                  ),
                  FilledButton(
                    onPressed: type == null
                        ? null
                        : () {
                            final spoken = _spoken.text.trim();
                            Navigator.of(context).pop(_MiscueChoice(
                              type: type,
                              spoken: spoken.isEmpty ? null : spoken,
                              selfCorrected: _self,
                            ));
                          },
                    child: const Text('Done'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Observations extends StatelessWidget {
  final PhilIriObservation value;
  final ValueChanged<PhilIriObservation> onChanged;
  const _Observations({required this.value, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    final o = value;
    PhilIriObservation copy({bool? a, bool? b, bool? c, bool? d, bool? e, bool? f}) => PhilIriObservation(
      wordByWord: a ?? o.wordByWord,
      lacksExpression: b ?? o.lacksExpression,
      voiceInaudible: c ?? o.voiceInaudible,
      disregardsPunctuation: d ?? o.disregardsPunctuation,
      pointsToWords: e ?? o.pointsToWords,
      littleAnalysis: f ?? o.littleAnalysis,
      other: o.other,
    );
    Widget box(String label, bool v, PhilIriObservation Function(bool) set) => CheckboxListTile(
      dense: true,
      contentPadding: EdgeInsets.zero,
      value: v,
      title: Text(label),
      onChanged: (x) => onChanged(set(x ?? false)),
    );
    return Column(
      children: [
        box('Does word-by-word reading', o.wordByWord, (x) => copy(a: x)),
        box('Lacks expression; monotonous tone', o.lacksExpression, (x) => copy(b: x)),
        box('Voice is hardly audible', o.voiceInaudible, (x) => copy(c: x)),
        box('Disregards punctuation', o.disregardsPunctuation, (x) => copy(d: x)),
        box('Points to each word with finger', o.pointsToWords, (x) => copy(e: x)),
        box('Employs little or no method of analysis', o.littleAnalysis, (x) => copy(f: x)),
      ],
    );
  }
}

/// Focused Comprehension Question Card with tactile letter-badge option tiles.
class _QuestionTile extends StatelessWidget {
  final PhilIriQuestion question;
  final PhilIriAnswer? answer;
  final void Function(String? chosen, bool lookedBack) onAnswer;
  const _QuestionTile({required this.question, required this.answer, required this.onAnswer});

  String? _questionTypeLabel(PhilIriQuestionType? t) => switch (t) {
    PhilIriQuestionType.literal => 'Literal',
    PhilIriQuestionType.inferential => 'Inferential',
    PhilIriQuestionType.critical => 'Critical',
    null => null,
  };

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final a = answer;
    final letters = [for (var i = 0; i < question.choices.length; i++) String.fromCharCode(97 + i)];
    final typeLabel = _questionTypeLabel(question.questionType);

    Widget optionTile({
      required String badge,
      required String label,
      required bool selected,
      required VoidCallback onTap,
    }) {
      return Material(
        color: selected ? colors.primaryContainer.withValues(alpha: 0.6) : colors.surfaceContainer,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(BasaRadius.medium),
          side: BorderSide(
            color: selected ? colors.primary : colors.outlineVariant.withValues(alpha: 0.75),
            width: selected ? 1.5 : 1,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
            child: Row(
              children: [
                Container(
                  width: 28,
                  height: 28,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: selected ? colors.primary : colors.surfaceContainerLowest,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                      color: selected ? colors.primary : colors.outlineVariant.withValues(alpha: 0.7),
                    ),
                  ),
                  child: Text(
                    badge,
                    style: theme.textTheme.labelMedium?.copyWith(
                      fontWeight: FontWeight.w800,
                      color: selected ? colors.onPrimary : colors.onSurfaceVariant,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    label,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                      color: selected ? colors.onPrimaryContainer : colors.onSurface,
                      height: 1.35,
                    ),
                  ),
                ),
                if (selected) ...[
                  const SizedBox(width: 8),
                  Icon(Icons.check_circle_rounded, size: 19, color: colors.primary),
                ],
              ],
            ),
          ),
        ),
      );
    }

    final dontKnowSelected = a != null && a.chosen == null;

    return Material(
      color: colors.surfaceContainerLowest,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(BasaRadius.medium),
        side: BorderSide(color: colors.outlineVariant.withValues(alpha: 0.55)),
      ),
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              spacing: 8,
              runSpacing: 6,
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                      decoration: BoxDecoration(
                        color: colors.primaryContainer,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        'Q${question.questionNo}',
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: colors.onPrimaryContainer,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                    if (typeLabel != null)
                      StatusChip(typeLabel, tone: StatusTone.neutral, shrink: true),
                  ],
                ),
                if (a != null)
                  StatusChip(
                    a.isCorrect ? 'Correct' : 'Wrong',
                    tone: a.isCorrect ? StatusTone.good : StatusTone.bad,
                    icon: a.isCorrect ? Icons.check_rounded : Icons.close_rounded,
                    shrink: true,
                  ),
              ],
            ),
            const SizedBox(height: 12),
            Text(
              question.prompt,
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w700,
                color: colors.onSurface,
                height: 1.4,
              ),
            ),
            const SizedBox(height: 14),
            for (var i = 0; i < letters.length; i++) ...[
              if (i > 0) const SizedBox(height: 8),
              optionTile(
                badge: letters[i].toUpperCase(),
                label: question.choices[i],
                selected: a?.chosen == letters[i],
                onTap: () => onAnswer(letters[i], a?.lookedBack ?? false),
              ),
            ],
            const SizedBox(height: 14),
            Divider(height: 1, color: colors.outlineVariant.withValues(alpha: 0.5)),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                ChoiceChip(
                  label: const Text("Doesn't know"),
                  selectedColor: colors.primaryContainer,
                  checkmarkColor: colors.onPrimaryContainer,
                  avatar: Icon(
                    Icons.help_outline_rounded,
                    size: 16,
                    color: dontKnowSelected ? colors.onPrimaryContainer : colors.onSurfaceVariant,
                  ),
                  selected: dontKnowSelected,
                  onSelected: (_) => onAnswer(null, a?.lookedBack ?? false),
                ),
                if (a != null)
                  FilterChip(
                    label: const Text('Looked back'),
                    selected: a.lookedBack,
                    selectedColor: colors.primaryContainer,
                    checkmarkColor: colors.onPrimaryContainer,
                    visualDensity: VisualDensity.compact,
                    onSelected: (v) => onAnswer(a.chosen, v),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
