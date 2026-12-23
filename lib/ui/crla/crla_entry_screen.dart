// lib/ui/crla/crla_entry_screen.dart
// Part 1 and Part 2 entry (docs/handoff/screens/crla.md):
// Unified Attempt Dossier & Entry Console showing learner & section context,
// compact Reading Profile status strip, header-integrated "Mark in BASA" CTA,
// and equal-height balanced Part 1 & Part 2 cards (4-column fluency metric
// strip — zero orphaned rows or lopsided voids).
import 'package:flutter/material.dart';

import '../../core/models/crla_assessment.dart';
import '../../core/models/crla_result.dart';
import '../../core/models/crla_story.dart';
import '../../core/models/section.dart';
import '../../core/models/student.dart';
import '../../viewmodels/viewmodel_exception.dart';
import '../common/screen_kit.dart';
import '../theme/basa_theme.dart';
import 'crla_marking_screen.dart';
import 'crla_section_screen.dart';
import 'crla_story_help_screen.dart';

/// "1 · Bagyo sa Baryo (121 words)".
String crlaStoryLine(CrlaStory s) => '${s.storyNo} · ${s.title} (${s.wordCount} words)';

Color _entryAmber(BuildContext context) {
  final dark = Theme.of(context).brightness == Brightness.dark;
  return HSLColor.fromAHSL(1, 42, dark ? 0.88 : 0.84, dark ? 0.62 : 0.40).toColor();
}

class _EntryPayload {
  final CrlaAssessment? assessment;
  final CrlaResult? result;
  final List<CrlaStory> stories;
  final bool markable;
  final bool isDigitized;
  final Student? learner;
  final Section? section;

  const _EntryPayload({
    required this.assessment,
    required this.result,
    required this.stories,
    required this.markable,
    required this.isDigitized,
    required this.learner,
    required this.section,
  });
}

class CrlaEntryScreen extends StatefulWidget {
  final int assessmentId;
  const CrlaEntryScreen({super.key, required this.assessmentId});

  @override
  State<CrlaEntryScreen> createState() => _CrlaEntryScreenState();
}

class _CrlaEntryScreenState extends State<CrlaEntryScreen> {
  int _reload = 0;

  /// Asks Task 1 first, then only the Task 2 that its score calls for (the
  /// scoresheet's rule), so the wrong Task 2 can't be filled in.
  Future<void> _part1(CrlaAssessment a) async {
    final english = a.subjectVariant == 'eng';
    final title = english ? 'Part 1 (English)' : 'Part 1';
    final first = await askFields(context,
        title: title, fields: const [FieldSpec('t1', 'Task 1 score (0 to 10)', number: true)]);
    if (first == null || !mounted) return;
    final t1 = int.tryParse(first['t1']!);
    if (t1 == null) return showNote(context, 'Task 1 must be a whole number.');
    // English: Task 2 for a Task 1 of 1 or more. Standard: Task 2 low (rhymes
    // and words) for 0 to 6, Task 2 high (sentences) for 7 or more.
    final (String? key, String? label) = english
        ? (t1 >= 1 ? ('t2', 'Task 2 score (0 to 10)') : (null, null))
        : (t1 < 7 ? ('low', 'Task 2 low: rhymes and words (0 to 10)') : ('high', 'Task 2 high: sentences (0 to 10)'));
    int? t2;
    if (key != null) {
      if (!mounted) return;
      final second = await askFields(context,
          title: title,
          note: 'Task 1 is $t1, so enter ${english ? 'Task 2' : t1 < 7 ? 'Task 2 low' : 'Task 2 high'}.',
          fields: [FieldSpec(key, label!, number: true)]);
      if (second == null || !mounted) return;
      t2 = int.tryParse(second[key]!);
      if (t2 == null) return showNote(context, 'Task 2 must be a whole number.');
    }
    if (!mounted) return;
    final crla = vmsOf(context).crla;
    await runAction(
      context,
      () => english
          ? crla.savePart1English(assessmentId: a.id!, task1Score: t1, task2Score: t2)
          : crla.savePart1Standard(
              assessmentId: a.id!,
              task1Score: t1,
              task2LowScore: key == 'low' ? t2 : null,
              task2HighScore: key == 'high' ? t2 : null,
            ),
      done: 'Part 1 saved.',
      where: 'CrlaEntry',
    );
    setState(() => _reload++);
  }

  Future<void> _part2(CrlaAssessment a, CrlaResult? r, List<CrlaStory> stories) async {
    String v(num? x) => x == null ? '' : '$x';
    const ask = 'Not sure which story? Ask your coordinator.';
    final f = await askFields(
      context,
      title: 'Part 2 (reading the story)',
      onHelp: () => CrlaStoryHelpScreen.open(context),
      helpTooltip: 'Story number and words read',
      fields: [
        FieldSpec('story', 'Story number',
            initial: v(r?.storyNo),
            number: true,
            helper: stories.isEmpty
                ? 'No story list for this region, language and grade. $ask'
                : [...stories.map(crlaStoryLine), ask].join('\n')),
        FieldSpec('miscues', 'Miscues', initial: v(r?.miscues), number: true),
        FieldSpec('words', 'Words read',
            initial: v(r?.wordsRead),
            number: true,
            optional: true,
            helper: stories.isEmpty
                ? "Needed here: the story's total words minus the miscues."
                : 'Leave blank: BASA works it out (story words minus miscues).'),
        const FieldSpec('min', 'Time: minutes', number: true),
        const FieldSpec('sec', 'Time: seconds', number: true),
        FieldSpec('comp', 'Comprehension: correct answers', initial: v(r?.comprehensionCorrect), number: true),
        FieldSpec('exp', 'Learner experience rating', initial: v(r?.learnerExperienceRating), number: true, optional: true),
        FieldSpec('obs', 'Observation level', initial: v(r?.observationLevel), number: true, optional: true),
        FieldSpec('remarks', 'Remarks', initial: r?.remarks ?? '', optional: true, multiline: true),
      ],
    );
    if (f == null || !mounted) return;
    int? n(String k) => int.tryParse(f[k] ?? '');
    final required = [n('story'), n('miscues'), n('min'), n('sec'), n('comp')];
    if (required.contains(null)) {
      return showNote(context, 'Story, miscues, time and comprehension must be whole numbers.');
    }
    final crla = vmsOf(context).crla;
    await runAction(
      context,
      () => crla.savePart2Fluency(
        assessmentId: a.id!,
        storyNo: n('story')!,
        miscues: n('miscues')!,
        wordsRead: n('words'),
        timeMinutes: n('min')!,
        timeSeconds: n('sec')!,
        comprehensionCorrect: n('comp')!,
        learnerExperienceRating: n('exp'),
        observationLevel: n('obs'),
        remarks: (f['remarks'] ?? '').isEmpty ? null : f['remarks'],
      ),
      done: 'Part 2 saved.',
      where: 'CrlaEntry',
    );
    setState(() => _reload++);
  }

  /// An attempt started by mistake (wrong learner, test, language or round):
  /// only on this device alone (negative id); the ViewModel also checks it is
  /// the learner's latest.
  Future<void> _remove(CrlaAssessment a) async {
    final ok = await confirm(
      context,
      title: 'Remove this attempt?',
      body: 'Attempt ${a.attemptNo} (${a.round.label}, ${crlaVariantLabel(a.subjectVariant)}) and its Part 1 and '
          'Part 2 are removed from this device.\n\n$removeUnsentWarning',
      action: 'Remove',
      destructive: true,
    );
    if (!ok || !mounted) return;
    final crla = vmsOf(context).crla;
    final navigator = Navigator.of(context);
    if (await runStep(context, () => crla.removeAttempt(a.id!), done: 'Attempt removed.', where: 'CrlaEntry')) {
      navigator.pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('CRLA attempt')),
      body: LoadView<_EntryPayload>(
        where: 'CrlaEntry',
        reloadKey: _reload,
        loadingLabel: 'Loading CRLA attempt…',
        load: (vms) async {
          final a = await vms.crla.getAssessment(widget.assessmentId);
          final r = await vms.crla.getResult(widget.assessmentId);
          var stories = const <CrlaStory>[];
          Student? learner;
          Section? section;
          if (a != null) {
            try {
              stories = await vms.crla.storiesForAttempt(widget.assessmentId);
            } on ViewModelException catch (e) {
              debugPrint('CrlaEntry: no story list: ${e.message}');
            }
            try {
              final secs = await vms.section.localSections();
              section = secs.where((s) => s.id == a.sectionId).firstOrNull;
            } catch (_) {}
            try {
              final students = await vms.student.localStudents(a.sectionId);
              learner = students.where((s) => s.id == a.studentId).firstOrNull;
            } catch (_) {}
          }
          // "Mark in BASA" where the region has a digitized form, unless the
          // attempt already has typed totals (it can't be marked then).
          var markable = false;
          var isDigitized = false;
          if (a != null) {
            try {
              await vms.crla.form(widget.assessmentId);
              final marks = await vms.crla.digitized(widget.assessmentId);
              isDigitized = marks.isDigitized;
              markable = marks.isDigitized || (r?.part1TotalScore == null && r?.storyNo == null);
            } catch (e) {
              // Never breaks the entry screen: no form, or any other failure, just hides the button.
              debugPrint('CrlaEntry: not markable: $e');
            }
          }
          return _EntryPayload(
            assessment: a,
            result: r,
            stories: stories,
            markable: markable,
            isDigitized: isDigitized,
            learner: learner,
            section: section,
          );
        },
        builder: (context, payload, _) {
          final a = payload.assessment;
          final r = payload.result;
          final stories = payload.stories;
          if (a == null) return const EmptyNote('This attempt is not on this device.');

          final theme = Theme.of(context);
          final colors = theme.colorScheme;
          String v(Object? x) => x == null ? '—' : '$x';
          final profile = r?.readingProfile ?? a.readingProfile;
          final part1Done = r?.part1TotalScore != null;
          final part2Done = r?.storyNo != null;

          final learnerName = payload.learner == null
              ? '${a.round.label} · ${crlaVariantLabel(a.subjectVariant)} (${a.language})'
              : [payload.learner!.lastName, payload.learner!.firstName].where((p) => p.isNotEmpty).join(', ');
          final eyebrow = payload.section != null
              ? 'GRADE ${payload.section!.gradeLevel} · ${payload.section!.sectionName.toUpperCase()} · SY ${a.schoolYear}'
              : 'CRLA ATTEMPT · SY ${a.schoolYear}';

          final profileAccent = switch (crlaProfileTone(profile)) {
            StatusTone.good => colors.tertiary,
            StatusTone.warn => _entryAmber(context),
            StatusTone.bad => colors.error,
            StatusTone.neutral => colors.primary,
          };

          final part1Card = _PartCardShell(
            eyebrow: 'PART 1',
            title: 'Word & Sentence Recognition',
            icon: Icons.abc_rounded,
            done: part1Done,
            actionButton: OutlinedButton(
              onPressed: () => _part1(a),
              style: OutlinedButton.styleFrom(
                minimumSize: const Size(0, 34),
                padding: const EdgeInsets.symmetric(horizontal: 14),
              ),
              child: Text(part1Done ? 'Change' : 'Enter'),
            ),
            body: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: _MetricTileBox(
                        label: 'TOTAL SCORE',
                        value: v(r?.part1TotalScore),
                        accent: part1Done ? colors.primary : null,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: _MetricTileBox(
                        label: 'READING LEVEL',
                        value: v(r?.part1ReadingLevel),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: colors.surfaceContainer.withValues(alpha: 0.5),
                    borderRadius: BorderRadius.circular(BasaRadius.small),
                    border: Border.all(color: colors.outlineVariant.withValues(alpha: 0.45)),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(Icons.info_outline_rounded, size: 16, color: colors.onSurfaceVariant),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          payload.isDigitized
                              ? 'Scored digitally via Mark in BASA. Open Mark in BASA above to adjust individual Task 1 or Task 2 items.'
                              : payload.markable
                                  ? 'Enter paper totals using Enter above, or tap Mark in BASA to score items live on screen.'
                                  : 'Task 1 (0–10) determines which Task 2 applies per the DepEd CRLA scoring guide.',
                          style: theme.textTheme.bodySmall?.copyWith(color: colors.onSurfaceVariant),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          );

          final matchedStory = stories.where((s) => s.storyNo == r?.storyNo).firstOrNull;
          final storyDisplay = matchedStory != null ? crlaStoryLine(matchedStory) : v(r?.storyNo);

          Widget buildPart2Card({required bool fourUp}) => _PartCardShell(
            eyebrow: 'PART 2',
            title: 'Story Fluency & Comprehension',
            icon: Icons.menu_book_outlined,
            done: part2Done,
            extraTrailing: IconButton(
              icon: const Icon(Icons.help_outline, size: 19),
              tooltip: 'Help',
              visualDensity: VisualDensity.compact,
              onPressed: () => CrlaStoryHelpScreen.open(context),
            ),
            actionButton: OutlinedButton(
              onPressed: () => _part2(a, r, stories),
              style: OutlinedButton.styleFrom(
                minimumSize: const Size(0, 34),
                padding: const EdgeInsets.symmetric(horizontal: 14),
              ),
              child: Text(part2Done ? 'Change' : 'Enter'),
            ),
            body: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                () {
                  final metrics = [
                    _MetricTileBox(
                      label: 'WPM',
                      value: r?.wpm == null ? '—' : r!.wpm!.toStringAsFixed(1),
                    ),
                    _MetricTileBox(
                      label: 'CORRECT',
                      value: r?.pctCorrectWordsRead == null ? '—' : '${r!.pctCorrectWordsRead!.toStringAsFixed(1)}%',
                    ),
                    _MetricTileBox(
                      label: 'COMP.',
                      value: v(r?.comprehensionCorrect),
                    ),
                    _MetricTileBox(
                      label: 'MISCUES',
                      value: v(r?.miscues),
                    ),
                  ];
                  if (fourUp) {
                    return Row(
                      children: [
                        for (var i = 0; i < metrics.length; i++) ...[
                          if (i > 0) const SizedBox(width: 8),
                          Expanded(child: metrics[i]),
                        ],
                      ],
                    );
                  }
                  return Column(
                    children: [
                      Row(children: [Expanded(child: metrics[0]), const SizedBox(width: 8), Expanded(child: metrics[1])]),
                      const SizedBox(height: 8),
                      Row(children: [Expanded(child: metrics[2]), const SizedBox(width: 8), Expanded(child: metrics[3])]),
                    ],
                  );
                }(),
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  decoration: BoxDecoration(
                    color: colors.surfaceContainer.withValues(alpha: 0.5),
                    borderRadius: BorderRadius.circular(BasaRadius.small),
                    border: Border.all(color: colors.outlineVariant.withValues(alpha: 0.45)),
                  ),
                  child: Column(
                    children: [
                      _KeyValueLine(label: 'Story', value: storyDisplay),
                      const SizedBox(height: 6),
                      _KeyValueLine(label: 'Words read', value: v(r?.wordsRead)),
                      if ((r?.remarks ?? '').trim().isNotEmpty) ...[
                        const SizedBox(height: 6),
                        _KeyValueLine(label: 'Remarks', value: r!.remarks!.trim()),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          );

          return PageBody(
            maxWidth: 1120,
            children: [
              // Context & Action Header
              LayoutBuilder(
                builder: (context, box) {
                  final compact = box.maxWidth < 700;
                  final titleBlock = Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        eyebrow,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: colors.primary,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 0.9,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Wrap(
                        spacing: 10,
                        runSpacing: 6,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            learnerName,
                            style: theme.textTheme.headlineSmall?.copyWith(
                              fontWeight: FontWeight.w900,
                              letterSpacing: -0.3,
                            ),
                          ),
                          if (payload.learner != null && payload.learner!.lrn.isNotEmpty)
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2.5),
                              decoration: BoxDecoration(
                                color: colors.surfaceContainerHighest.withValues(alpha: 0.7),
                                borderRadius: BorderRadius.circular(999),
                                border: Border.all(color: colors.outlineVariant.withValues(alpha: 0.6)),
                              ),
                              child: Text(
                                'LRN ${payload.learner!.lrn}',
                                style: theme.textTheme.labelSmall?.copyWith(
                                  color: colors.onSurfaceVariant,
                                  fontWeight: FontWeight.w700,
                                  fontFeatures: const [FontFeature.tabularFigures()],
                                ),
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          _MetaPill(
                            icon: Icons.record_voice_over_outlined,
                            label: '${a.round.label} · ${crlaVariantLabel(a.subjectVariant)} (${a.language})',
                          ),
                          _MetaPill(icon: Icons.replay_rounded, label: 'Attempt ${v(a.attemptNo)}'),
                          _MetaPill(icon: Icons.event_outlined, label: a.assessedAt),
                          if ((a.id ?? 0) < 0)
                            const _MetaPill(icon: Icons.cloud_off_outlined, label: 'Not uploaded yet'),
                          if (a.administeredBy != null && a.administeredBy == vmsOf(context).auth.currentUser?.id)
                            const _MetaPill(icon: Icons.person_outline, label: 'By you'),
                        ],
                      ),
                    ],
                  );

                  final actionButtons = Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      if ((a.id ?? 0) < 0)
                        OutlinedButton.icon(
                          icon: const Icon(Icons.delete_outline, size: 17),
                          label: const Text('Remove'),
                          onPressed: () => _remove(a),
                        ),
                      if (payload.markable)
                        FilledButton.icon(
                          onPressed: () async {
                            await Navigator.of(context).push(
                              MaterialPageRoute<void>(builder: (_) => CrlaMarkingScreen(assessmentId: a.id!)),
                            );
                            if (mounted) setState(() => _reload++);
                          },
                          icon: const Icon(Icons.touch_app_outlined, size: 18),
                          label: const Text('Mark in BASA'),
                        ),
                    ],
                  );

                  if (compact) {
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [titleBlock, const SizedBox(height: 10), actionButtons],
                    );
                  }
                  return Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      Expanded(child: titleBlock),
                      const SizedBox(width: 14),
                      actionButtons,
                    ],
                  );
                },
              ),

              // Compact Reading Profile Status Strip
              Material(
                color: profile == null
                    ? colors.surfaceContainerLow
                    : Color.alphaBlend(profileAccent.withValues(alpha: 0.08), colors.surfaceContainerLow),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(BasaRadius.medium),
                  side: BorderSide(
                    color: profile == null
                        ? colors.outlineVariant.withValues(alpha: 0.7)
                        : profileAccent.withValues(alpha: 0.4),
                  ),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                  child: Wrap(
                    spacing: 16,
                    runSpacing: 8,
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            width: 34,
                            height: 34,
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: profile == null
                                  ? colors.surfaceContainerHighest.withValues(alpha: 0.7)
                                  : profileAccent.withValues(alpha: 0.14),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Icon(
                              Icons.auto_graph_rounded,
                              size: 18,
                              color: profile == null ? colors.onSurfaceVariant : profileAccent,
                            ),
                          ),
                          const SizedBox(width: 12),
                          Flexible(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'READING PROFILE',
                                  style: theme.textTheme.labelSmall?.copyWith(
                                    color: colors.onSurfaceVariant,
                                    fontWeight: FontWeight.w800,
                                    letterSpacing: 0.7,
                                    fontSize: 10.5,
                                  ),
                                ),
                                Text(
                                  profile ?? 'Pending — complete Part 1 and Part 2',
                                  style: profile == null
                                      ? theme.textTheme.bodyMedium?.copyWith(
                                          color: colors.onSurfaceVariant,
                                          fontWeight: FontWeight.w600,
                                        )
                                      : theme.textTheme.titleMedium?.copyWith(
                                          color: profileAccent,
                                          fontWeight: FontWeight.w900,
                                        ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        children: [
                          _StepCheckPill(label: 'Part 1', done: part1Done),
                          _StepCheckPill(label: 'Part 2', done: part2Done),
                        ],
                      ),
                    ],
                  ),
                ),
              ),

              // Balanced Equal-Height Part 1 & Part 2 Workspace
              LayoutBuilder(
                builder: (context, c) => c.maxWidth >= 860
                    ? IntrinsicHeight(
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Expanded(flex: 46, child: part1Card),
                            const SizedBox(width: 14),
                            Expanded(flex: 54, child: buildPart2Card(fourUp: true)),
                          ],
                        ),
                      )
                    : Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          part1Card,
                          const SizedBox(height: 12),
                          buildPart2Card(fourUp: false),
                        ],
                      ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _PartCardShell extends StatelessWidget {
  final String eyebrow;
  final String title;
  final IconData icon;
  final bool done;
  final Widget? extraTrailing;
  final Widget actionButton;
  final Widget body;

  const _PartCardShell({
    required this.eyebrow,
    required this.title,
    required this.icon,
    required this.done,
    this.extraTrailing,
    required this.actionButton,
    required this.body,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final tint = done ? colors.tertiary : _entryAmber(context);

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
            padding: const EdgeInsets.fromLTRB(16, 12, 12, 12),
            child: Row(
              children: [
                Icon(icon, size: 19, color: colors.primary),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        eyebrow,
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: colors.primary,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 0.7,
                          fontSize: 10,
                        ),
                      ),
                      Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w800),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2.5),
                  decoration: BoxDecoration(
                    color: tint.withValues(alpha: 0.10),
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(color: tint.withValues(alpha: 0.35)),
                  ),
                  child: Text(
                    done ? 'Done' : 'To do',
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: tint,
                      fontWeight: FontWeight.w800,
                      fontSize: 10.5,
                    ),
                  ),
                ),
                ?extraTrailing,
                const SizedBox(width: 6),
                actionButton,
              ],
            ),
          ),
          Divider(height: 1, color: colors.outlineVariant.withValues(alpha: 0.5)),
          Padding(padding: const EdgeInsets.all(16), child: body),
        ],
      ),
    );
  }
}

class _MetricTileBox extends StatelessWidget {
  final String label;
  final String value;
  final Color? accent;

  const _MetricTileBox({required this.label, required this.value, this.accent});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
      decoration: BoxDecoration(
        color: colors.surfaceContainer.withValues(alpha: 0.65),
        borderRadius: BorderRadius.circular(BasaRadius.medium),
        border: Border.all(color: colors.outlineVariant.withValues(alpha: 0.55)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.labelSmall?.copyWith(
              color: colors.onSurfaceVariant,
              fontWeight: FontWeight.w800,
              letterSpacing: 0.6,
              fontSize: 10,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w900,
              color: accent ?? colors.onSurface,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }
}

class _KeyValueLine extends StatelessWidget {
  final String label;
  final String value;

  const _KeyValueLine({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 86,
          child: Text(
            label,
            style: theme.textTheme.bodySmall?.copyWith(color: colors.onSurfaceVariant, fontWeight: FontWeight.w600),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            value,
            style: theme.textTheme.bodySmall?.copyWith(fontWeight: FontWeight.w700),
          ),
        ),
      ],
    );
  }
}

class _MetaPill extends StatelessWidget {
  final IconData icon;
  final String label;
  const _MetaPill({required this.icon, required this.label});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: colors.surfaceContainer.withValues(alpha: 0.75),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: colors.outlineVariant.withValues(alpha: 0.55)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 13, color: colors.onSurfaceVariant),
          const SizedBox(width: 5),
          Text(
            label,
            style: theme.textTheme.labelSmall?.copyWith(
              color: colors.onSurfaceVariant,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

class _StepCheckPill extends StatelessWidget {
  final String label;
  final bool done;
  const _StepCheckPill({required this.label, required this.done});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final tint = done ? colors.tertiary : colors.onSurfaceVariant;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3.5),
      decoration: BoxDecoration(
        color: done ? tint.withValues(alpha: 0.10) : colors.surfaceContainer,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: done ? tint.withValues(alpha: 0.38) : colors.outlineVariant.withValues(alpha: 0.55)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(done ? Icons.check_circle_rounded : Icons.radio_button_unchecked_rounded, size: 13, color: tint),
          const SizedBox(width: 5),
          Text(
            '$label: ${done ? 'Done' : 'To do'}',
            style: theme.textTheme.labelSmall?.copyWith(
              color: tint,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}
