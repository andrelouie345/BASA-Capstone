// lib/ui/crla/crla_marking_screen.dart
// Digitized CRLA (docs/handoff/screens/crla.md, "Digitized CRLA"; spec
// docs/superpowers/specs/2026-11-28-digitized-assessment-screens-design.md):
// Calm Static 2-Pane Live Assessor Console (assessor-only; no learner side).
// - Pinned top context strip with Learner Name, Grade/Section, Round/Language,
//   and live Reading Profile pill.
// - Desktop (>= 860x520): 44% Part 1 (Task 1 / Task 2) on left, 56% Part 2
//   (Pinned Timer + Live Counters bar + natural reading-flow story passage +
//   Comprehension questions) on right, each scrolling independently.
// - Phone (< 860): single smooth vertical scroll preserving scroll position on
//   rapid word taps (zero spinner blink).
import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/models/crla_assessment.dart';
import '../../core/models/crla_form.dart';
import '../../core/models/crla_result.dart';
import '../../core/models/section.dart';
import '../../core/models/student.dart';
import '../../viewmodels/crla_viewmodel.dart';
import '../../viewmodels/viewmodel_exception.dart';
import '../common/screen_kit.dart';
import '../theme/basa_theme.dart';
import 'crla_section_screen.dart';

/// The refusal that asks to confirm a Task 1 change (handoff: ask, then repeat
/// with confirm: true).
const _switchTask2 = 'This changes which Task 2 is given; confirm to clear its marks.';

String crlaTaskLabel(CrlaTask t) => switch (t) {
      CrlaTask.task1 => 'Task 1',
      CrlaTask.task2Low => 'Task 2 low',
      CrlaTask.task2High => 'Task 2 high',
      CrlaTask.task2 => 'Task 2',
    };

class CrlaMarkingScreen extends StatefulWidget {
  final int assessmentId;
  const CrlaMarkingScreen({super.key, required this.assessmentId});

  @override
  State<CrlaMarkingScreen> createState() => _CrlaMarkingScreenState();
}

class _MarkData {
  final CrlaAssessment? attempt;
  final CrlaForm form;
  final CrlaDigitizedState state;
  final CrlaResult? result;
  final Student? learner;
  final Section? section;
  const _MarkData(this.attempt, this.form, this.state, this.result, this.learner, this.section);
}

enum _ItemMark { right, wrong, self }

class _CrlaMarkingScreenState extends State<CrlaMarkingScreen> {
  int _reload = 0;
  int? _pickedStory;
  bool _editingWordMarks = false;
  // One marking call at a time: a quick double tap must not mark and unmark.
  bool _busy = false;
  // The state the last marking call returned, shown instead of the loaded
  // one, so a mark needs no reload of the whole attempt; cleared by a reload.
  CrlaDigitizedState? _live;
  CrlaResult? _liveResult;
  // Story words tapped but not saved yet: index -> the kind they will have
  // (null = no mark). Shown at once so the tutor keeps pace with the reader;
  // the ViewModel saves the taps one after another, in order.
  final _wordsTapped = <int, CrlaWordMarkKind?>{};
  int _wordSaves = 0;

  final ScrollController _part1Scroll = ScrollController();
  final ScrollController _part2Scroll = ScrollController();

  @override
  void dispose() {
    _part1Scroll.dispose();
    _part2Scroll.dispose();
    super.dispose();
  }

  void _again() => setState(() => _reload++);

  int get _id => widget.assessmentId;

  /// After a call: show what it returned, and the profile it may have changed.
  Future<void> _took(CrlaViewModel crla, CrlaDigitizedState state) async {
    if (!state.lastWordNeeded) _editingWordMarks = false;
    _live = state;
    final result = await crla.getResult(_id);
    if (!mounted) return;
    setState(() => _liveResult = result);
  }

  /// Runs a marking call; the Task 2 switch is confirmed, then repeated.
  Future<void> _mark(Future<CrlaDigitizedState> Function(CrlaViewModel vm, bool confirmed) call) async {
    if (_busy) return;
    _busy = true;
    final crla = vmsOf(context).crla;
    try {
      await _took(crla, await call(crla, false));
      return;
    } on ViewModelException catch (e) {
      if (!mounted) return;
      if (e.message == _switchTask2) {
        if (await confirm(context, title: 'Change Task 2?', body: e.message, action: 'Confirm') && mounted) {
          await runAction(context, () => call(crla, true), where: 'CrlaMarking');
        }
      } else {
        await runAction(context, () => Future<void>.error(e), where: 'CrlaMarking');
      }
    } catch (e) {
      if (mounted) await runAction(context, () => Future<void>.error(e), where: 'CrlaMarking');
    } finally {
      _busy = false;
    }
    if (mounted) _again();
  }

  /// A story word tap or hold: shown at once, saved in the order tapped. A
  /// tap is never dropped for an earlier one still being saved. A refusal is
  /// shown and the page reloaded, which takes back the taps not saved.
  Future<void> _tapWord(int index, CrlaWordMarkKind kind, CrlaWordMarkKind? shown) async {
    final crla = vmsOf(context).crla;
    setState(() {
      _wordsTapped[index] = shown == kind ? null : kind;
      _wordSaves++;
    });
    try {
      final state = await crla.toggleWord(_id, index, kind: kind);
      if (!mounted) return;
      _live = state;
    } catch (e) {
      if (!mounted) return;
      _wordsTapped.clear();
      await runAction(context, () => Future<void>.error(e), where: 'CrlaMarking');
    } finally {
      _wordSaves--;
    }
    if (!mounted) return;
    if (_wordSaves == 0) {
      // Everything tapped is saved (or taken back): the saved marks show.
      _wordsTapped.clear();
      if (_live == null) {
        _again();
      } else {
        await _took(crla, _live!);
      }
    }
  }

  /// "Done": the items not marked count as wrong, so ask first when there are any.
  Future<void> _done(CrlaTask task, int unmarked) async {
    if (unmarked > 0) {
      final ok = await confirm(
        context,
        title: 'Done with ${task == CrlaTask.task1 ? 'Task 1' : 'Task 2'}?',
        body: unmarked == 1 ? '1 item not marked will count as wrong.' : '$unmarked items not marked will count as wrong.',
        action: 'Done',
      );
      if (!ok || !mounted) return;
    }
    await _mark((vm, _) => vm.closeTask(_id, task));
  }

  Future<void> _item(CrlaTask task, int itemNo, _ItemMark? current, _ItemMark tapped) => _mark((vm, ok) =>
      current == tapped
          ? vm.unmarkItem(_id, task, itemNo, confirm: ok)
          : vm.markItem(
              _id,
              task,
              itemNo,
              correct: tapped != _ItemMark.wrong,
              selfCorrected: tapped == _ItemMark.self,
              confirm: ok,
            ));

  Future<void> _observation(CrlaResult? r) async {
    String v(num? x) => x == null ? '' : '$x';
    final f = await askFields(context, title: 'Observation', fields: [
      FieldSpec('exp', 'Learner experience rating', initial: v(r?.learnerExperienceRating), number: true, optional: true),
      FieldSpec('obs', 'Observation level', initial: v(r?.observationLevel), number: true, optional: true),
      FieldSpec('remarks', 'Remarks', initial: r?.remarks ?? '', optional: true, multiline: true),
    ]);
    if (f == null || !mounted) return;
    final crla = vmsOf(context).crla;
    await runAction(
      context,
      () => crla.saveObservation(
        _id,
        learnerExperienceRating: int.tryParse(f['exp'] ?? ''),
        observationLevel: int.tryParse(f['obs'] ?? ''),
        remarks: (f['remarks'] ?? '').trim().isEmpty ? null : f['remarks']!.trim(),
      ),
      done: 'Observation saved.',
      where: 'CrlaMarking',
    );
    _again();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Mark CRLA')),
      body: LayoutBuilder(
        builder: (context, viewport) {
          final split = viewport.maxWidth >= 880 && viewport.maxHeight >= 520;
          final loadView = LoadView<_MarkData?>(
            where: 'CrlaMarking',
            reloadKey: _reload,
            loadingLabel: 'Loading CRLA form…',
            load: (vms) async {
              final crla = vms.crla;
              final form = await crla.form(_id);
              final attempt = await crla.getAssessment(_id);
              final state = await crla.storyTimer(_id);
              final result = await crla.getResult(_id);
              Student? learner;
              Section? section;
              if (attempt != null) {
                try {
                  section = (await vms.section.localSections()).where((s) => s.id == attempt.sectionId).firstOrNull;
                } catch (_) {}
                try {
                  learner = (await vms.student.localStudents(attempt.sectionId))
                      .where((s) => s.id == attempt.studentId)
                      .firstOrNull;
                } catch (_) {}
              }
              // A reload is the newest state: what the last call returned is older.
              _live = null;
              _liveResult = null;
              return _MarkData(attempt, form, state, result, learner, section);
            },
            builder: (context, loaded, _) {
              if (loaded == null) return const EmptyNote('This attempt is not on this device.');
              final d = _live == null
                  ? loaded
                  : _MarkData(loaded.attempt, loaded.form, _live!, _liveResult ?? loaded.result, loaded.learner,
                      loaded.section);
              final s = d.state;
              final header = _MarkingContextStrip(data: d);
              final endedAtTask1 = s.task1Done && s.task2 == null;

              if (endedAtTask1) {
                return PageBody(
                  maxWidth: 920,
                  children: [
                    header,
                    _buildPart1Content(context, d),
                  ],
                );
              }

              if (!split) {
                return PageBody(
                  maxWidth: 920,
                  children: [
                    header,
                    _buildPart1Content(context, d),
                    _buildPart2Card(context, d, scrollable: false),
                  ],
                );
              }

              // Static 2-Pane Desktop Assessor Console (44% Part 1 / 56% Part 2)
              return Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 1280),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        header,
                        const SizedBox(height: 12),
                        Expanded(
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Expanded(
                                flex: 44,
                                child: Scrollbar(
                                  controller: _part1Scroll,
                                  thumbVisibility: true,
                                  child: SingleChildScrollView(
                                    controller: _part1Scroll,
                                    child: _buildPart1Content(context, d),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 14),
                              Expanded(
                                flex: 56,
                                child: _buildPart2Card(context, d, scrollable: true),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            },
          );

          return split ? SizedBox.expand(child: loadView) : loadView;
        },
      ),
    );
  }

  Widget _buildPart1Content(BuildContext context, _MarkData d) {
    final s = d.state;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final marks = {for (final m in s.evidence.part1) (m.task, m.itemNo): m};

    Widget buildTaskCard(CrlaTask t, int? score, {bool? done}) {
      final items = d.form.items[t] ?? const <CrlaPart1Item>[];
      final marked = items.where((item) => marks.containsKey((t, item.itemNo))).length;
      final complete = done ?? marked == items.length;

      return Material(
        color: colors.surfaceContainerLow,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(BasaRadius.large),
          side: BorderSide(color: colors.outlineVariant.withValues(alpha: 0.7)),
        ),
        clipBehavior: Clip.antiAlias,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              color: colors.surfaceContainer,
              padding: const EdgeInsets.fromLTRB(16, 11, 14, 11),
              child: Wrap(
                spacing: 8,
                runSpacing: 6,
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.abc_rounded, size: 19, color: colors.primary),
                      const SizedBox(width: 8),
                      Text(
                        crlaTaskLabel(t),
                        style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w900),
                      ),
                    ],
                  ),
                  Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    children: [
                      _InlineBadge(
                        label: 'Score: ${score ?? 0}/${items.length}',
                        tint: colors.primary,
                      ),
                      _InlineBadge(
                        label: complete ? 'Complete' : '$marked of ${items.length} marked',
                        tint: complete ? colors.tertiary : null,
                      ),
                    ],
                  ),
                ],
              ),
            ),
            Divider(height: 1, color: colors.outlineVariant.withValues(alpha: 0.5)),
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 6, 14, 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (var idx = 0; idx < items.length; idx++) ...[
                    if (idx > 0) Divider(height: 1, color: colors.outlineVariant.withValues(alpha: 0.3)),
                    _ItemRow(
                      task: t,
                      item: items[idx],
                      mark: switch (marks[(t, items[idx].itemNo)]) {
                        null => null,
                        final m when m.selfCorrected => _ItemMark.self,
                        final m => m.correct ? _ItemMark.right : _ItemMark.wrong,
                      },
                      onTap: (current, tapped) => _item(t, items[idx].itemNo, current, tapped),
                    ),
                  ],
                ],
              ),
            ),
            if (!complete) ...[
              Divider(height: 1, color: colors.outlineVariant.withValues(alpha: 0.45)),
              Container(
                color: colors.surfaceContainer.withValues(alpha: 0.5),
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                child: Align(
                  alignment: Alignment.centerRight,
                  child: OutlinedButton.icon(
                    onPressed: () => _done(t, items.length - marked),
                    icon: const Icon(Icons.check_rounded, size: 16),
                    label: Text('Done with ${t == CrlaTask.task1 ? 'Task 1' : 'Task 2'}'),
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size(0, 34),
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                    ),
                  ),
                ),
              ),
            ],
          ],
        ),
      );
    }

    final t2 = s.task2;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        buildTaskCard(CrlaTask.task1, s.task1Score, done: s.task1Done),
        if (s.task1Done) ...[
          const SizedBox(height: 12),
          if (t2 == null)
            const EmptyNote('No Task 2: the test ends at Task 1.', icon: Icons.flag_outlined)
          else
            buildTaskCard(t2, s.task2Score),
        ],
      ],
    );
  }

  Widget _buildPart2Card(BuildContext context, _MarkData d, {required bool scrollable}) {
    final s = d.state;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final stories = d.form.stories;
    final storyNo = s.storyNo ?? _pickedStory ?? (stories.isEmpty ? null : stories.first.storyNo);
    final story = stories.where((x) => x.storyNo == storyNo).firstOrNull;
    if (story == null) return const EmptyNote('No story in this form.');

    final words = <int, CrlaWordMarkKind>{
      for (final w in s.evidence.words)
        if (w.storyNo == story.storyNo) w.wordIndex: w.kind,
    };
    for (final MapEntry(key: i, value: kind) in _wordsTapped.entries) {
      kind == null ? words.remove(i) : words[i] = kind;
    }
    final answers = {
      for (final x in s.evidence.answers)
        if (x.storyNo == story.storyNo) x.questionNo: x.mark,
    };
    final timed = s.timerStatus == TimerStatus.stopped;
    final editingWordMarks = s.lastWordNeeded && _editingWordMarks;
    final choosingLastWord = s.lastWordNeeded && !editingWordMarks;
    final liveMiscues = _wordsTapped.isEmpty
        ? s.miscues
        : words.values.where((k) => k == CrlaWordMarkKind.miscue).length;

    VoidCallback? wordTap(int index) {
      if (choosingLastWord) return () => _mark((vm, _) => vm.setLastWordReached(_id, index));
      if (!editingWordMarks) return () => _tapWord(index, CrlaWordMarkKind.miscue, words[index]);
      final kind = words[index];
      return kind == null ? null : () => _tapWord(index, kind, kind);
    }

    final storyBody = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (s.lastWordNeeded) ...[
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: colors.primaryContainer.withValues(alpha: 0.45),
              borderRadius: BorderRadius.circular(BasaRadius.small),
              border: Border.all(color: colors.primary.withValues(alpha: 0.45)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Icon(Icons.touch_app_outlined, size: 18, color: colors.primary),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        editingWordMarks
                            ? 'Tap a marked word to remove its mark.'
                            : 'Tap the last word the learner reached',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: colors.onSurface,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ],
                ),
                if (words.isNotEmpty || editingWordMarks)
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: TextButton(
                      onPressed: () => setState(() => _editingWordMarks = !editingWordMarks),
                      style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
                      child: Text(editingWordMarks ? 'Choose last word' : 'Remove mistaken marks'),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 10),
        ] else ...[
          Text(
            s.timerStatus == TimerStatus.none
                ? 'Start the timer before marking words.'
                : 'Tap a word to mark or remove a miscue. Hold it for a self-correction.',
            style: theme.textTheme.labelSmall?.copyWith(color: colors.onSurfaceVariant),
          ),
          const SizedBox(height: 10),
        ],

        // Natural reading-flow passage surface (no hashtag pill wall!)
        Container(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
          decoration: BoxDecoration(
            color: colors.surfaceContainer.withValues(alpha: 0.45),
            borderRadius: BorderRadius.circular(BasaRadius.medium),
            border: Border.all(color: colors.outlineVariant.withValues(alpha: 0.5)),
          ),
          child: Wrap(
            spacing: 4,
            runSpacing: 6,
            children: [
              for (var i = 0; i < story.words.length; i++)
                _StoryWord(
                  word: story.words[i],
                  kind: words[i],
                  afterLast: s.lastWordReached != null && i > s.lastWordReached!,
                  onTap: wordTap(i),
                  onLongPress: s.lastWordNeeded ? null : () => _tapWord(i, CrlaWordMarkKind.selfCorrected, words[i]),
                ),
            ],
          ),
        ),

        // Comprehension questions & Observation after timing stops
        if (timed) ...[
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: Text(
                  'COMPREHENSION QUESTIONS',
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: colors.primary,
                    fontWeight: FontWeight.w900,
                    letterSpacing: 0.8,
                  ),
                ),
              ),
              OutlinedButton.icon(
                onPressed: () => _observation(d.result),
                icon: const Icon(Icons.rate_review_outlined, size: 16),
                label: const Text('Observation'),
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(0, 32),
                  padding: const EdgeInsets.symmetric(horizontal: 11),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          for (final q in story.questions)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Container(
                padding: const EdgeInsets.fromLTRB(14, 11, 14, 11),
                decoration: BoxDecoration(
                  color: colors.surfaceContainer.withValues(alpha: 0.5),
                  borderRadius: BorderRadius.circular(BasaRadius.medium),
                  border: Border.all(color: colors.outlineVariant.withValues(alpha: 0.55)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${q.questionNo}. ${q.question}',
                      style: theme.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      'Accepted: ${q.acceptedAnswers}',
                      style: theme.textTheme.bodySmall?.copyWith(color: colors.onSurfaceVariant),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        for (final (m, label) in [
                          (CrlaAnswerMark.correct, 'Correct'),
                          (CrlaAnswerMark.incorrect, 'Wrong'),
                          (CrlaAnswerMark.notAsked, 'Not asked'),
                        ])
                          ChoiceChip(
                            key: Key('q-${q.questionNo}-${switch (m) {
                              CrlaAnswerMark.correct => 'correct',
                              CrlaAnswerMark.incorrect => 'wrong',
                              CrlaAnswerMark.notAsked => 'notasked',
                            }}'),
                            label: Text(label),
                            selected: answers[q.questionNo] == m,
                            visualDensity: VisualDensity.compact,
                            onSelected: (_) => _mark((vm, _) => vm.answerQuestion(_id, q.questionNo, m)),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
        ],
      ],
    );

    return Material(
      color: colors.surfaceContainerLow,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(BasaRadius.large),
        side: BorderSide(color: colors.outlineVariant.withValues(alpha: 0.7)),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Pinned Story Header + Story 1/2 Switcher
          Container(
            color: colors.surfaceContainer,
            padding: const EdgeInsets.fromLTRB(16, 11, 14, 11),
            child: Wrap(
              spacing: 10,
              runSpacing: 6,
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.menu_book_outlined, size: 18, color: colors.primary),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        'Part 2 · ${story.title}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w900),
                      ),
                    ),
                  ],
                ),
                if (s.storyNo == null && stories.length > 1)
                  Wrap(
                    spacing: 6,
                    children: [
                      for (final x in stories)
                        ChoiceChip(
                          label: Text('Story ${x.storyNo}'),
                          selected: x.storyNo == story.storyNo,
                          visualDensity: VisualDensity.compact,
                          onSelected: (_) => setState(() => _pickedStory = x.storyNo),
                        ),
                    ],
                  ),
              ],
            ),
          ),
          Divider(height: 1, color: colors.outlineVariant.withValues(alpha: 0.45)),

          // Pinned Timer + Live Counters Strip (Miscues / Words / Comp ALWAYS visible!)
          Container(
            color: colors.surfaceContainer.withValues(alpha: 0.55),
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
            child: Wrap(
              spacing: 16,
              runSpacing: 10,
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                _StoryClock(assessmentId: _id, state: s, storyNo: story.storyNo, onChanged: _again, run: _mark),
                Wrap(
                  spacing: 14,
                  runSpacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    _LiveCounterPill(
                      label: 'Miscues',
                      value: '$liveMiscues',
                      tint: liveMiscues > 0 ? colors.error : null,
                    ),
                    _LiveCounterPill(
                      label: 'Words',
                      value: s.wordsRead?.toString() ?? '—',
                    ),
                    _LiveCounterPill(
                      label: 'Comp',
                      value: '${s.comprehension}',
                      tint: s.comprehension > 0 ? colors.tertiary : null,
                    ),
                  ],
                ),
              ],
            ),
          ),
          Divider(height: 1, color: colors.outlineVariant.withValues(alpha: 0.45)),

          // Passage & Questions
          if (scrollable)
            Expanded(
              child: Scrollbar(
                controller: _part2Scroll,
                thumbVisibility: true,
                child: SingleChildScrollView(
                  controller: _part2Scroll,
                  padding: const EdgeInsets.all(16),
                  child: storyBody,
                ),
              ),
            )
          else
            Padding(
              padding: const EdgeInsets.all(16),
              child: storyBody,
            ),
        ],
      ),
    );
  }
}

class _MarkingContextStrip extends StatelessWidget {
  final _MarkData data;
  const _MarkingContextStrip({required this.data});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final a = data.attempt;
    final s = data.state;
    final profile = data.result?.readingProfile;
    final learnerName = data.learner == null
        ? null
        : [data.learner!.lastName, data.learner!.firstName].where((p) => p.isNotEmpty).join(', ');
    final sectionText = data.section == null
        ? 'Grade ${data.form.grade}'
        : 'Grade ${data.section!.gradeLevel} · ${data.section!.sectionName}';

    final profileAccent = switch (crlaProfileTone(profile)) {
      StatusTone.good => colors.tertiary,
      StatusTone.warn => HSLColor.fromAHSL(1, 42, theme.brightness == Brightness.dark ? 0.88 : 0.84,
              theme.brightness == Brightness.dark ? 0.62 : 0.40)
          .toColor(),
      StatusTone.bad => colors.error,
      StatusTone.neutral => colors.onSurfaceVariant,
    };

    return Material(
      color: colors.surfaceContainerLow,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(BasaRadius.medium),
        side: BorderSide(color: colors.outlineVariant.withValues(alpha: 0.7)),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
        child: Wrap(
          spacing: 12,
          runSpacing: 8,
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (learnerName != null)
                  Text(
                    '$learnerName  ·  $sectionText',
                    style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w900),
                  ),
                Text(
                  a == null
                      ? 'CRLA attempt · Grade ${data.form.grade}'
                      : '${a.round.label} · ${crlaVariantLabel(a.subjectVariant)} (${a.language}) · Grade ${data.form.grade}',
                  style: learnerName == null
                      ? theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w800)
                      : theme.textTheme.labelSmall?.copyWith(color: colors.onSurfaceVariant),
                ),
              ],
            ),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (s.isDigitized) _InlineBadge(label: s.label),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: profile == null ? colors.surfaceContainer : profileAccent.withValues(alpha: 0.11),
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(
                      color: profile == null
                          ? colors.outlineVariant.withValues(alpha: 0.6)
                          : profileAccent.withValues(alpha: 0.38),
                    ),
                  ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.auto_graph_rounded, size: 13, color: profileAccent),
                        const SizedBox(width: 5),
                        Flexible(
                          child: Text(
                            'Profile: ${profile ?? 'not yet'}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: profileAccent,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                      ],
                    ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _InlineBadge extends StatelessWidget {
  final String label;
  final Color? tint;
  const _InlineBadge({required this.label, this.tint});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: tint == null ? colors.surfaceContainer : tint!.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(
          color: tint == null ? colors.outlineVariant.withValues(alpha: 0.6) : tint!.withValues(alpha: 0.35),
        ),
      ),
      child: Text(
        label,
        style: theme.textTheme.labelSmall?.copyWith(
          color: tint ?? colors.onSurfaceVariant,
          fontWeight: FontWeight.w800,
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
      ),
    );
  }
}

class _LiveCounterPill extends StatelessWidget {
  final String label;
  final String value;
  final Color? tint;

  const _LiveCounterPill({required this.label, required this.value, this.tint});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          label,
          style: theme.textTheme.labelSmall?.copyWith(color: colors.onSurfaceVariant, fontWeight: FontWeight.w600),
        ),
        const SizedBox(width: 5),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2.5),
          decoration: BoxDecoration(
            color: tint == null ? colors.surfaceContainerLow : tint!.withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(7),
            border: Border.all(
              color: tint == null ? colors.outlineVariant.withValues(alpha: 0.55) : tint!.withValues(alpha: 0.4),
            ),
          ),
          child: Text(
            value,
            style: theme.textTheme.labelMedium?.copyWith(
              color: tint ?? colors.onSurface,
              fontWeight: FontWeight.w900,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ),
      ],
    );
  }
}

/// One Part 1 item: its prompt and Right / Wrong / Self-corrected (tap the
/// chosen one again to clear it).
class _ItemRow extends StatelessWidget {
  final CrlaTask task;
  final CrlaPart1Item item;
  final _ItemMark? mark;
  final void Function(_ItemMark? current, _ItemMark tapped) onTap;
  const _ItemRow({required this.task, required this.item, required this.mark, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    Widget choice(_ItemMark m, String label, String key) {
      final selected = mark == m;
      final Color accent = switch (m) {
        _ItemMark.right => colors.tertiary,
        _ItemMark.wrong => colors.error,
        _ItemMark.self => colors.primary,
      };
      return Material(
        key: Key('item-${task.value}-${item.itemNo}-$key'),
        color: selected ? accent.withValues(alpha: 0.14) : colors.surfaceContainer,
        borderRadius: BorderRadius.circular(BasaRadius.small),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => onTap(mark, m),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(BasaRadius.small),
              border: Border.all(
                color: selected ? accent.withValues(alpha: 0.55) : colors.outlineVariant.withValues(alpha: 0.55),
                width: selected ? 1.3 : 1,
              ),
            ),
            child: Text(
              label,
              style: theme.textTheme.labelSmall?.copyWith(
                color: selected ? accent : colors.onSurfaceVariant,
                fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
              ),
            ),
          ),
        ),
      );
    }

    final prompt = Text(
      '${item.itemNo}. ${item.text}${item.answerKey == null ? '' : ' (${item.answerKey})'}',
      style: theme.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w700),
    );
    final choices = [
      choice(_ItemMark.right, 'Right', 'right'),
      choice(_ItemMark.wrong, 'Wrong', 'wrong'),
      choice(_ItemMark.self, 'Self-corrected', 'self'),
    ];

    return LayoutBuilder(
      builder: (context, constraints) {
        final narrow = constraints.maxWidth < 420;
        return Padding(
          padding: EdgeInsets.symmetric(vertical: narrow ? 9 : 7),
          child: narrow
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    prompt,
                    const SizedBox(height: 6),
                    Wrap(spacing: 6, runSpacing: 5, children: choices),
                  ],
                )
              : Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Expanded(child: prompt),
                    const SizedBox(width: 10),
                    Wrap(spacing: 6, runSpacing: 4, children: choices),
                  ],
                ),
        );
      },
    );
  }
}

/// Natural reading-flow story word token: unmarked words stay calm inline text
/// (no cluttered box border on every word); marked words highlight subtly with
/// strikethrough for miscues and soft green for self-corrections.
class _StoryWord extends StatelessWidget {
  final String word;
  final CrlaWordMarkKind? kind;
  final bool afterLast;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  const _StoryWord({
    required this.word,
    required this.kind,
    required this.afterLast,
    required this.onTap,
    required this.onLongPress,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final (bg, fg, border) = switch (kind) {
      null => (
          Colors.transparent,
          afterLast ? colors.onSurfaceVariant.withValues(alpha: 0.45) : colors.onSurface,
          Colors.transparent,
        ),
      CrlaWordMarkKind.selfCorrected => (
          colors.tertiary.withValues(alpha: 0.14),
          colors.tertiary,
          colors.tertiary.withValues(alpha: 0.45),
        ),
      CrlaWordMarkKind.miscue => (
          colors.error.withValues(alpha: 0.14),
          colors.error,
          colors.error.withValues(alpha: 0.45),
        ),
    };

    return Material(
      color: bg,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(8),
        side: BorderSide(color: border),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        onLongPress: onLongPress,
        borderRadius: BorderRadius.circular(8),
        hoverColor: colors.primary.withValues(alpha: 0.08),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 5),
          child: Text(
            word,
            style: theme.textTheme.bodyLarge?.copyWith(
              fontSize: 16.5,
              height: 1.35,
              color: fg,
              fontWeight: kind == null ? FontWeight.w500 : FontWeight.w800,
              decoration: kind == CrlaWordMarkKind.miscue ? TextDecoration.lineThrough : null,
              decorationColor: fg,
              decorationThickness: 1.8,
            ),
          ),
        ),
      ),
    );
  }
}

/// The story timer: the clock against the grade's limit and the buttons for
/// its state. While it runs it asks the ViewModel once a second; at the limit
/// the timer stops itself and the screen reloads (then: tap the last word).
class _StoryClock extends StatefulWidget {
  final int assessmentId;
  final CrlaDigitizedState state;
  final int storyNo;
  final VoidCallback onChanged;
  final Future<void> Function(Future<CrlaDigitizedState> Function(CrlaViewModel vm, bool confirmed) call) run;
  const _StoryClock({
    required this.assessmentId,
    required this.state,
    required this.storyNo,
    required this.onChanged,
    required this.run,
  });

  @override
  State<_StoryClock> createState() => _StoryClockState();
}

class _StoryClockState extends State<_StoryClock> {
  late CrlaDigitizedState _s = widget.state;
  Timer? _tick;

  @override
  void initState() {
    super.initState();
    _sync();
  }

  bool _ticking = false;

  @override
  void didUpdateWidget(_StoryClock old) {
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
    _tick = _s.timerStatus == TimerStatus.running ? Timer.periodic(const Duration(seconds: 1), (_) => _refresh()) : null;
  }

  Future<void> _refresh() async {
    if (!mounted || _ticking) return; // the last tick is still on its way
    _ticking = true;
    final crla = vmsOf(context).crla;
    try {
      final s = await crla.storyTimer(widget.assessmentId);
      if (!mounted) return;
      if (s.timerStatus != TimerStatus.running) {
        _tick?.cancel();
        widget.onChanged();
      } else {
        setState(() => _s = s);
      }
    } catch (e) {
      debugPrint('CrlaMarking timer: $e');
    } finally {
      _ticking = false;
    }
  }

  Future<void> _restart() async {
    if (!await confirm(
          context,
          title: 'Time this story again?',
          body: 'The first timing stays in the record.',
          action: 'Restart',
        ) ||
        !mounted) {
      return;
    }
    await widget.run((vm, _) => vm.resetStoryTimer(widget.assessmentId));
  }

  static String _clock(Duration d) =>
      '${d.inMinutes.toString().padLeft(2, '0')}:${(d.inSeconds % 60).toString().padLeft(2, '0')}';

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final id = widget.assessmentId;
    final limit = Duration(seconds: _s.timeLimitSeconds);
    final isRunning = _s.timerStatus == TimerStatus.running;
    final buttons = switch (_s.timerStatus) {
      TimerStatus.none => [
          FilledButton.icon(
            onPressed: () => widget.run((vm, _) => vm.startStoryTimer(id, widget.storyNo)),
            icon: const Icon(Icons.play_arrow_rounded, size: 18),
            label: const Text('Start'),
            style: FilledButton.styleFrom(minimumSize: const Size(0, 34), padding: const EdgeInsets.symmetric(horizontal: 14)),
          ),
        ],
      TimerStatus.running => [
          OutlinedButton.icon(
            onPressed: () => widget.run((vm, _) => vm.pauseStoryTimer(id)),
            icon: const Icon(Icons.pause_rounded, size: 17),
            label: const Text('Pause'),
            style: OutlinedButton.styleFrom(minimumSize: const Size(0, 34), padding: const EdgeInsets.symmetric(horizontal: 12)),
          ),
          FilledButton.icon(
            onPressed: () => widget.run((vm, _) => vm.stopStoryTimer(id)),
            icon: const Icon(Icons.stop_rounded, size: 17),
            label: const Text('Stop'),
            style: FilledButton.styleFrom(minimumSize: const Size(0, 34), padding: const EdgeInsets.symmetric(horizontal: 12)),
          ),
        ],
      TimerStatus.paused => [
          FilledButton.icon(
            onPressed: () => widget.run((vm, _) => vm.resumeStoryTimer(id)),
            icon: const Icon(Icons.play_arrow_rounded, size: 17),
            label: const Text('Resume'),
            style: FilledButton.styleFrom(minimumSize: const Size(0, 34), padding: const EdgeInsets.symmetric(horizontal: 12)),
          ),
          OutlinedButton.icon(
            onPressed: () => widget.run((vm, _) => vm.stopStoryTimer(id)),
            icon: const Icon(Icons.stop_rounded, size: 17),
            label: const Text('Stop'),
            style: OutlinedButton.styleFrom(minimumSize: const Size(0, 34), padding: const EdgeInsets.symmetric(horizontal: 12)),
          ),
        ],
      TimerStatus.stopped => [
          OutlinedButton.icon(
            onPressed: _restart,
            icon: const Icon(Icons.replay_rounded, size: 16),
            label: const Text('Restart'),
            style: OutlinedButton.styleFrom(minimumSize: const Size(0, 34), padding: const EdgeInsets.symmetric(horizontal: 12)),
          ),
        ],
    };

    return Wrap(
      spacing: 10,
      runSpacing: 6,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Text(
          '${_clock(_s.elapsed)} / ${_clock(limit)}',
          style: theme.textTheme.titleLarge?.copyWith(
            fontWeight: FontWeight.w900,
            color: isRunning ? colors.primary : colors.onSurface,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
        ...buttons,
      ],
    );
  }
}
