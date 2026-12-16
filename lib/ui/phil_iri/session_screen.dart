// lib/ui/phil_iri/session_screen.dart
// Assessment session (Screen 2 of the Phil-IRI flow — docs/handoff/screens/phil-iri.md):
// Individual Learner Session Detail workspace:
// - Full learner & section context header (Name, LRN, Section, Round, Date,
//   Finalized/Completed/In progress badge, and contextual lifecycle actions).
// - Full-width, equal-height 4-tile Session Summary Strip.
// - Spacious, expanded Passage Reading Cards showing Passage Title & Grade,
//   Words Read / WPM, Miscues, Comprehension Score, semantic Reading Level
//   badge, and crisp "Open reading →" CTA.
// - Rubric scoring section when the passage collection defines criteria.
import 'package:flutter/material.dart';

import '../../core/models/phil_iri_answer.dart';
import '../../core/models/phil_iri_assessment.dart';
import '../../core/models/phil_iri_collection.dart';
import '../../core/models/phil_iri_miscue.dart';
import '../../core/models/phil_iri_passage.dart';
import '../../core/models/phil_iri_question.dart';
import '../../core/models/phil_iri_reading.dart';
import '../../core/models/phil_iri_rubric_score.dart';
import '../../core/models/phil_iri_types.dart';
import '../../core/models/school.dart';
import '../../core/models/section.dart';
import '../../core/models/student.dart';
import '../common/screen_kit.dart';
import '../dashboard/dashboard_bento.dart' show schoolHierarchyPath;
import '../theme/basa_theme.dart';
import 'learner_results_screen.dart';
import 'phil_iri_section_screen.dart';
import 'reading_screen.dart';

String readingMethodLabel(PhilIriReadingMethod m) => switch (m) {
  PhilIriReadingMethod.wholeText => 'Whole text (timed)',
  PhilIriReadingMethod.oneMinute => 'One minute',
  PhilIriReadingMethod.silent => 'Silent',
};

/// How a Phil-IRI level reads at a glance: independent = good,
/// instructional = warn, frustration / struggling / non-reader = bad.
StatusTone philIriLevelTone(PhilIriLevel? l) => switch (l) {
  PhilIriLevel.independent => StatusTone.good,
  PhilIriLevel.instructional => StatusTone.warn,
  PhilIriLevel.frustration || PhilIriLevel.struggling || PhilIriLevel.nonReader => StatusTone.bad,
  null => StatusTone.neutral,
};

class PhilIriSessionScreen extends StatefulWidget {
  final int assessmentId;
  const PhilIriSessionScreen({super.key, required this.assessmentId});

  @override
  State<PhilIriSessionScreen> createState() => _PhilIriSessionScreenState();
}

class _ReadingCardData {
  final PhilIriReading reading;
  final PhilIriPassage? passage;
  final PhilIriPassageResult? score;
  final List<PhilIriMiscue> miscues;
  final List<PhilIriAnswer> answers;
  final List<PhilIriQuestion> questions;

  const _ReadingCardData({
    required this.reading,
    required this.passage,
    required this.score,
    required this.miscues,
    required this.answers,
    required this.questions,
  });
}

class _SessionData {
  final PhilIriAssessment session;
  final Student? student;
  final Section? section;
  final School? school;
  final PhilIriLevel? overallProfile;
  final String? adjustedLevelLabel;
  final bool showValues;
  final List<_ReadingCardData> readings;
  final List<PhilIriRubricCriterion> criteria;
  final List<PhilIriRubricScore> scores;

  const _SessionData({
    required this.session,
    required this.student,
    required this.section,
    required this.school,
    required this.overallProfile,
    required this.adjustedLevelLabel,
    required this.showValues,
    required this.readings,
    required this.criteria,
    required this.scores,
  });
}

class _PhilIriSessionScreenState extends State<PhilIriSessionScreen> {
  int _reload = 0;
  void _again() => setState(() => _reload++);

  final _dataNotifier = ValueNotifier<_SessionData?>(null);

  @override
  void dispose() {
    _dataNotifier.dispose();
    super.dispose();
  }

  Future<void> _openReading(int readingId) async {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => PhilIriReadingScreen(assessmentId: widget.assessmentId, readingId: readingId),
      ),
    );
    if (mounted) _again();
  }

  Future<void> _openAllResults(Student student, Section section) async {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => LearnerResultsScreen(student: student, section: section),
      ),
    );
    if (mounted) _again();
  }

  Future<void> _addReading() async {
    final vm = vmsOf(context).philIri;
    final method = await pickOne<PhilIriReadingMethod>(
      context,
      title: 'How is the passage read?',
      options: PhilIriReadingMethod.values,
      label: readingMethodLabel,
    );
    if (method == null || !mounted) return;
    final passages = await runAction(
      context,
      () => vm.availablePassages(widget.assessmentId, method: method),
      where: 'PhilIriSession',
    );
    if (passages == null || !mounted) return;
    if (passages.isEmpty) return showNote(context, 'No passage is left for this learner and round.');
    final p = await pickOne<PhilIriPassage>(
      context,
      title: 'Passage',
      options: passages,
      label: (p) =>
          '${p.title}${p.level == null ? '' : ' · Grade ${p.level}'}${p.setCode == null ? '' : ' · Set ${p.setCode}'}',
    );
    if (p == null || !mounted) return;
    final r = await runAction(
      context,
      () => vm.startReading(assessmentId: widget.assessmentId, passageId: p.id!, method: method),
      where: 'PhilIriSession',
    );
    if (r?.id != null && mounted) await _openReading(r!.id!);
  }

  Future<void> _status(String action) async {
    final vm = vmsOf(context).philIri;
    final id = widget.assessmentId;
    if (action == 'discard' &&
        !await confirm(
          context,
          title: 'Discard this session?',
          body: 'Its readings and answers are deleted.',
          action: 'Discard',
          destructive: true,
        )) {
      return;
    }
    if (!mounted) return;
    switch (action) {
      case 'complete':
        await runAction(context, () => vm.complete(id), done: 'Session completed.', where: 'PhilIriSession');
      case 'reopen':
        await runAction(context, () => vm.reopen(id), done: 'Session reopened.', where: 'PhilIriSession');
      default:
        if (await runStep(context, () => vm.discard(id), done: 'Session discarded.', where: 'PhilIriSession') &&
            mounted) {
          return Navigator.of(context).pop();
        }
    }
    _again();
  }

  Future<void> _score(PhilIriRubricCriterion c, PhilIriRubricScore? current) async {
    final f = await askFields(
      context,
      title: c.name,
      fields: [
        FieldSpec(
          's',
          'Score (${c.scaleMin} to ${c.scaleMax})',
          initial: current == null ? '' : '${current.score}',
          number: true,
        ),
      ],
    );
    final s = int.tryParse(f?['s'] ?? '');
    if (s == null || !mounted) return;
    final vm = vmsOf(context).philIri;
    await runAction(
      context,
      () => vm.scoreRubric(assessmentId: widget.assessmentId, criterionId: c.id!, score: s),
      done: 'Rubric saved.',
      where: 'PhilIriSession',
    );
    _again();
  }

  Widget _overflow() => ValueListenableBuilder<_SessionData?>(
    valueListenable: _dataNotifier,
    builder: (context, d, _) {
      if (d == null) return const SizedBox.shrink();
      final canResults = d.student != null && d.section != null;
      final canDiscard = !d.session.isFinalized;
      if (!canResults && !canDiscard) return const SizedBox.shrink();
      return PopupMenuButton<String>(
        tooltip: 'More options',
        onSelected: (value) {
          if (value == 'results' && canResults) {
            _openAllResults(d.student!, d.section!);
          } else if (value == 'discard') {
            _status('discard');
          }
        },
        itemBuilder: (_) => [
          if (canResults)
            const PopupMenuItem<String>(
              value: 'results',
              child: ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                leading: Icon(Icons.assessment_outlined, size: 19),
                title: Text('View all round results'),
              ),
            ),
          if (canDiscard)
            const PopupMenuItem<String>(
              value: 'discard',
              child: ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                leading: Icon(Icons.delete_outline, size: 19),
                title: Text('Discard session'),
              ),
            ),
        ],
      );
    },
  );

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Phil-IRI session'),
        actions: [
          IconButton(
            tooltip: 'Refresh',
            icon: const Icon(Icons.refresh_rounded),
            onPressed: _again,
          ),
          _overflow(),
        ],
      ),
      body: LoadView<_SessionData?>(
        where: 'PhilIriSession',
        reloadKey: _reload,
        loadingLabel: 'Loading assessment session…',
        load: (vms) async {
          final vm = vms.philIri;
          final session = await vm.getSession(widget.assessmentId);
          if (session == null) return null;

          Section? section;
          Student? student;
          School? school;
          try {
            final sections = await vms.section.localSections();
            section = sections.where((s) => s.id == session.sectionId).firstOrNull;
          } catch (_) {}
          try {
            final students = await vms.student.localStudents(session.sectionId);
            student = students.where((s) => s.id == session.studentId).firstOrNull;
          } catch (_) {}
          try {
            final schools = await vms.school.localSchools();
            school = schools.where((s) => s.id == session.schoolId).firstOrNull;
          } catch (_) {}

          final readings = <_ReadingCardData>[];
          int? collectionId;
          for (final r in await vm.readings(widget.assessmentId)) {
            final passageId = r.passageId;
            final p = passageId == null ? null : await vm.passage(passageId);
            collectionId ??= p?.collectionId;

            PhilIriPassageResult? score;
            if (r.isTimed || r.importedCorrect != null) {
              try {
                score = await vm.scoreReading(r.id!);
              } catch (e) {
                debugPrint('PhilIriSession: score ${r.id}: $e');
              }
            }
            List<PhilIriMiscue> miscues = const [];
            List<PhilIriAnswer> answers = const [];
            List<PhilIriQuestion> questions = const [];
            try {
              miscues = await vm.miscues(r.id!);
            } catch (_) {}
            try {
              answers = await vm.answers(r.id!);
            } catch (_) {}
            if (passageId != null) {
              try {
                questions = await vm.questions(passageId);
              } catch (_) {}
            }

            readings.add(_ReadingCardData(
              reading: r,
              passage: p,
              score: score,
              miscues: miscues,
              answers: answers,
              questions: questions,
            ));
          }

          PhilIriLevel? overallProfile;
          String? adjustedLevelLabel;
          var showValues = true;
          try {
            final res = await vm.learnerResults(
              studentId: session.studentId,
              sectionId: session.sectionId,
              schoolYear: session.schoolYear,
            );
            showValues = res.showValues;
            final v = res.view(session.round);
            if (!v.notAssessed && !v.notAssessedThisRound) {
              overallProfile = v.profile;
              adjustedLevelLabel = v.adjustedLevelLabel;
            }
          } catch (e) {
            debugPrint('PhilIriSession: learnerResults: $e');
          }
          // Fall back to the latest scored reading's profile if round view is empty.
          overallProfile ??= readings
              .where((x) => x.score != null)
              .map((x) => x.score!.profile)
              .lastOrNull;

          final criteria = collectionId == null
              ? <PhilIriRubricCriterion>[]
              : await vm.rubricCriteria(collectionId);
          final scores = await vm.rubricScores(widget.assessmentId);

          return _SessionData(
            session: session,
            student: student,
            section: section,
            school: school,
            overallProfile: overallProfile,
            adjustedLevelLabel: adjustedLevelLabel,
            showValues: showValues,
            readings: readings,
            criteria: criteria,
            scores: scores,
          );
        },
        builder: (context, d, _) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) _dataNotifier.value = d;
          });
          if (d == null) {
            return const PageBody(
              children: [
                EmptyNote('This session is not on this device.', icon: Icons.cloud_off_outlined),
              ],
            );
          }

          final s = d.session;
          final open = s.status == PhilIriStatus.inProgress;
          final timedCount = d.readings.where((x) => x.reading.isTimed).length;
          final rubricScored = d.criteria
              .where((c) => d.scores.any((x) => x.criterionId == c.id))
              .length;

          return PageBody(
            maxWidth: 1180,
            children: [
              _SessionContextHeader(
                data: d,
                onAddReading: open ? _addReading : null,
                onComplete: open ? () => _status('complete') : null,
                onReopen: s.status == PhilIriStatus.completed ? () => _status('reopen') : null,
              ),
              const SizedBox(height: 12),
              _SessionSummaryStrip(
                session: s,
                overallProfile: d.overallProfile,
                adjustedLevelLabel: d.showValues ? d.adjustedLevelLabel : null,
                readingsTotal: d.readings.length,
                readingsTimed: timedCount,
                rubricScored: rubricScored,
                rubricTotal: d.criteria.length,
              ),
              const SizedBox(height: 16),
              _ReadingsSection(
                readings: d.readings,
                open: open,
                onAddReading: open ? _addReading : null,
                onOpenReading: _openReading,
              ),
              if (d.criteria.isNotEmpty) ...[
                const SizedBox(height: 16),
                _RubricSection(
                  criteria: d.criteria,
                  scores: d.scores,
                  open: open,
                  onScore: _score,
                ),
              ],
            ],
          );
        },
      ),
    );
  }
}

String _learnerName(Student? s, int fallbackId) {
  if (s == null) return 'Learner #$fallbackId';
  final last = s.lastName.trim();
  final first = s.firstName.trim();
  final mid = (s.middleName ?? '').trim();
  final given = mid.isEmpty ? first : '$first ${mid[0]}.';
  if (last.isEmpty) return given.isEmpty ? s.lrn : given;
  if (given.isEmpty) return last;
  return '$last, $given';
}

String _schoolEyebrow(School? school) {
  if (school == null) return 'PHIL-IRI ASSESSMENT SESSION';
  final path = schoolHierarchyPath(school);
  return path.isEmpty ? school.schoolName : '$path › ${school.schoolName}';
}

String _formatDuration(int seconds) {
  final mins = seconds ~/ 60;
  final secs = seconds % 60;
  return '${mins.toString().padLeft(2, '0')}:${secs.toString().padLeft(2, '0')}';
}

// ---- Context Header ----

class _SessionContextHeader extends StatelessWidget {
  final _SessionData data;
  final VoidCallback? onAddReading;
  final VoidCallback? onComplete;
  final VoidCallback? onReopen;

  const _SessionContextHeader({
    required this.data,
    required this.onAddReading,
    required this.onComplete,
    required this.onReopen,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final text = theme.textTheme;
    final s = data.session;
    final name = _learnerName(data.student, s.studentId);
    final lrn = data.student?.lrn;
    final sectionText = data.section == null
        ? 'Section #${s.sectionId}'
        : 'Grade ${data.section!.gradeLevel} · ${data.section!.sectionName}';

    final contextLine = [
      if (lrn != null && lrn.isNotEmpty) 'LRN $lrn',
      sectionText,
      '${s.round.label} · ${formatHumanDate(s.assessedAt)}',
    ].join(' · ');

    final hasActions = onAddReading != null || onComplete != null || onReopen != null;

    final identity = Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        LetterBadge(initialOf(name), size: 46),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                _schoolEyebrow(data.school).toUpperCase(),
                style: text.labelSmall?.copyWith(
                  color: colors.primary,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.7,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              const SizedBox(height: 4),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(
                    name,
                    style: text.headlineSmall?.copyWith(
                      fontWeight: FontWeight.w800,
                      color: colors.onSurface,
                      letterSpacing: -0.3,
                    ),
                  ),
                  philIriStatusChip(s.status),
                  if ((s.attemptNo ?? 1) > 1)
                    StatusChip('Attempt #${s.attemptNo}', shrink: true),
                  if (s.isImported)
                    const StatusChip('Imported', icon: Icons.file_download_done_outlined, shrink: true),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                contextLine,
                style: text.bodySmall?.copyWith(
                  color: colors.onSurfaceVariant,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
        ),
      ],
    );

    final actions = Wrap(
      spacing: 8,
      runSpacing: 8,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        if (onAddReading != null)
          FilledButton.icon(
            onPressed: onAddReading,
            icon: const Icon(Icons.add_rounded, size: 19),
            label: const Text('Add passage reading'),
            style: FilledButton.styleFrom(
              minimumSize: const Size(0, 44),
              padding: const EdgeInsets.symmetric(horizontal: 16),
            ),
          ),
        if (onComplete != null)
          OutlinedButton.icon(
            onPressed: onComplete,
            icon: const Icon(Icons.task_alt_rounded, size: 18),
            label: const Text('Complete'),
            style: OutlinedButton.styleFrom(
              minimumSize: const Size(0, 44),
              padding: const EdgeInsets.symmetric(horizontal: 14),
            ),
          ),
        if (onReopen != null)
          OutlinedButton.icon(
            onPressed: onReopen,
            icon: const Icon(Icons.lock_open_rounded, size: 18),
            label: const Text('Reopen'),
            style: OutlinedButton.styleFrom(
              minimumSize: const Size(0, 44),
              padding: const EdgeInsets.symmetric(horizontal: 14),
            ),
          ),
      ],
    );

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
      decoration: BoxDecoration(
        color: colors.surfaceContainerLowest,
        borderRadius: BorderRadius.circular(BasaRadius.large),
        border: Border.all(color: colors.outlineVariant.withValues(alpha: 0.7)),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final compact = constraints.maxWidth < 760;
          if (compact || !hasActions) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                identity,
                if (hasActions) ...[
                  const SizedBox(height: 14),
                  actions,
                ],
              ],
            );
          }
          return Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(child: identity),
              const SizedBox(width: 16),
              actions,
            ],
          );
        },
      ),
    );
  }
}

// ---- Full-Width Equal-Height 4-Tile Session Summary Strip ----

class _SessionSummaryStrip extends StatelessWidget {
  final PhilIriAssessment session;
  final PhilIriLevel? overallProfile;
  final String? adjustedLevelLabel;
  final int readingsTotal;
  final int readingsTimed;
  final int rubricScored;
  final int rubricTotal;

  const _SessionSummaryStrip({
    required this.session,
    required this.overallProfile,
    required this.adjustedLevelLabel,
    required this.readingsTotal,
    required this.readingsTimed,
    required this.rubricScored,
    required this.rubricTotal,
  });

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;

    final stateTitle = switch (session.status) {
      PhilIriStatus.finalized => 'Finalized · Locked',
      PhilIriStatus.completed => 'Completed',
      PhilIriStatus.inProgress => 'In Progress',
    };
    final stateDetail = switch (session.status) {
      PhilIriStatus.finalized => 'Read-only record for this round',
      PhilIriStatus.completed => 'Can be reopened until finalized',
      PhilIriStatus.inProgress => 'Complete once all readings are done',
    };
    final stateColor = switch (session.status) {
      PhilIriStatus.finalized => colors.onSurface,
      PhilIriStatus.completed => colors.tertiary,
      PhilIriStatus.inProgress => colors.secondary,
    };

    final tiles = [
      _SummaryTile(
        icon: Icons.event_note_outlined,
        iconColor: colors.primary,
        label: 'Assessment Round & Date',
        valueWidget: Text(
          '${session.round.label} · ${formatHumanDate(session.assessedAt)}',
          style: Theme.of(context).textTheme.titleMedium?.copyWith(
            fontWeight: FontWeight.w800,
            color: colors.onSurface,
          ),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        detail: 'Attempt #${session.attemptNo ?? 1} · SY ${session.schoolYear}',
      ),
      _SummaryTile(
        icon: Icons.auto_graph_rounded,
        iconColor: overallProfile == null ? colors.onSurfaceVariant : colors.primary,
        label: 'Overall Reading Profile',
        valueWidget: Align(
          alignment: Alignment.centerLeft,
          child: overallProfile != null
              ? StatusChip(
                  overallProfile!.label,
                  tone: philIriLevelTone(overallProfile),
                  icon: switch (overallProfile!) {
                    PhilIriLevel.independent => Icons.check_circle_outline_rounded,
                    PhilIriLevel.instructional => Icons.trending_up_rounded,
                    PhilIriLevel.frustration ||
                    PhilIriLevel.struggling ||
                    PhilIriLevel.nonReader =>
                      Icons.priority_high_rounded,
                  },
                  shrink: true,
                )
              : const StatusChip('Pending reading', tone: StatusTone.neutral, shrink: true),
        ),
        detail: adjustedLevelLabel ??
            (overallProfile == null ? 'Complete a timed reading to compute' : 'Current session outcome'),
      ),
      _SummaryTile(
        icon: Icons.menu_book_outlined,
        iconColor: colors.primary,
        label: 'Readings Completed',
        valueWidget: Text(
          readingsTotal == 0 ? '0 passages' : '$readingsTimed / $readingsTotal timed',
          style: Theme.of(context).textTheme.titleMedium?.copyWith(
            fontWeight: FontWeight.w800,
            color: colors.onSurface,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        detail: rubricTotal > 0
            ? 'Rubric: $rubricScored / $rubricTotal criteria scored'
            : (readingsTotal == 1 ? '1 passage in this session' : '$readingsTotal passages in this session'),
      ),
      _SummaryTile(
        icon: session.isFinalized ? Icons.lock_outline : Icons.verified_outlined,
        iconColor: stateColor,
        label: 'Session State',
        valueWidget: Text(
          stateTitle,
          style: Theme.of(context).textTheme.titleMedium?.copyWith(
            fontWeight: FontWeight.w800,
            color: stateColor,
          ),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        detail: stateDetail,
      ),
    ];

    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth >= 780) {
          return IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var i = 0; i < tiles.length; i++) ...[
                  if (i > 0) const SizedBox(width: 12),
                  Expanded(child: tiles[i]),
                ],
              ],
            ),
          );
        }
        return Column(
          children: [
            IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(child: tiles[0]),
                  const SizedBox(width: 10),
                  Expanded(child: tiles[1]),
                ],
              ),
            ),
            const SizedBox(height: 10),
            IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(child: tiles[2]),
                  const SizedBox(width: 10),
                  Expanded(child: tiles[3]),
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}

class _SummaryTile extends StatelessWidget {
  final IconData icon;
  final Color iconColor;
  final String label;
  final Widget valueWidget;
  final String detail;

  const _SummaryTile({
    required this.icon,
    required this.iconColor,
    required this.label,
    required this.valueWidget,
    required this.detail,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
      decoration: BoxDecoration(
        color: colors.surfaceContainerLowest,
        borderRadius: BorderRadius.circular(BasaRadius.medium),
        border: Border.all(color: colors.outlineVariant.withValues(alpha: 0.7)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Row(
            children: [
              Icon(icon, size: 15, color: iconColor),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  label,
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: colors.onSurfaceVariant,
                    fontWeight: FontWeight.w600,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          valueWidget,
          const SizedBox(height: 6),
          Text(
            detail,
            style: theme.textTheme.labelSmall?.copyWith(color: colors.onSurfaceVariant),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ],
      ),
    );
  }
}

// ---- Expanded Passage Reading Cards ----

class _ReadingsSection extends StatelessWidget {
  final List<_ReadingCardData> readings;
  final bool open;
  final VoidCallback? onAddReading;
  final ValueChanged<int> onOpenReading;

  const _ReadingsSection({
    required this.readings,
    required this.open,
    required this.onAddReading,
    required this.onOpenReading,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.only(left: 2, bottom: 10),
          child: Row(
            children: [
              Icon(Icons.menu_book_outlined, size: 18, color: colors.primary),
              const SizedBox(width: 8),
              Text(
                'Passage Readings (${readings.length})',
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w800,
                  color: colors.onSurface,
                ),
              ),
            ],
          ),
        ),
        if (readings.isEmpty)
          Container(
            padding: const EdgeInsets.all(24),
            decoration: BoxDecoration(
              color: colors.surfaceContainerLowest,
              borderRadius: BorderRadius.circular(BasaRadius.large),
              border: Border.all(color: colors.outlineVariant.withValues(alpha: 0.7)),
            ),
            child: Column(
              children: [
                const EmptyNote('No passage reading recorded in this session yet.', icon: Icons.auto_stories_outlined),
                if (open && onAddReading != null) ...[
                  const SizedBox(height: 12),
                  FilledButton.icon(
                    onPressed: onAddReading,
                    icon: const Icon(Icons.add_rounded, size: 19),
                    label: const Text('Add passage reading'),
                  ),
                ],
              ],
            ),
          )
        else
          for (var i = 0; i < readings.length; i++) ...[
            if (i > 0) const SizedBox(height: 12),
            _ExpandedReadingCard(
              data: readings[i],
              onOpen: () => onOpenReading(readings[i].reading.id!),
            ),
          ],
      ],
    );
  }
}

class _ExpandedReadingCard extends StatefulWidget {
  final _ReadingCardData data;
  final VoidCallback onOpen;

  const _ExpandedReadingCard({required this.data, required this.onOpen});

  @override
  State<_ExpandedReadingCard> createState() => _ExpandedReadingCardState();
}

class _ExpandedReadingCardState extends State<_ExpandedReadingCard> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final d = widget.data;
    final r = d.reading;
    final p = d.passage;
    final score = d.score;

    final title = r.isUntitled
        ? 'Untitled${r.importedWordCount == null ? '' : ' (${r.importedWordCount} words)'}'
        : p?.title ?? 'Passage not on this device';

    final passageMeta = <String>[
      if (p?.level != null) 'Grade ${p!.level}',
      if (p?.setCode != null && p!.setCode!.trim().isNotEmpty) 'Set ${p.setCode}',
      if (p != null) '${p.wordCount} words',
      readingMethodLabel(r.method),
    ];

    final StatusChip levelBadge;
    if (!r.isTimed && score == null) {
      levelBadge = const StatusChip(
        'Time not entered yet',
        tone: StatusTone.warn,
        icon: Icons.timer_off_outlined,
        shrink: true,
      );
    } else if (score != null) {
      levelBadge = StatusChip(
        score.profile.label,
        tone: philIriLevelTone(score.profile),
        icon: switch (score.profile) {
          PhilIriLevel.independent => Icons.check_circle_outline_rounded,
          PhilIriLevel.instructional => Icons.trending_up_rounded,
          PhilIriLevel.frustration ||
          PhilIriLevel.struggling ||
          PhilIriLevel.nonReader =>
            Icons.priority_high_rounded,
        },
        shrink: true,
      );
    } else {
      levelBadge = const StatusChip('Unscored', tone: StatusTone.neutral, shrink: true);
    }

    // 1. Word Reading & WPM
    final String wordReadingValue;
    final String wordReadingSub;
    if (score == null) {
      wordReadingValue = r.method == PhilIriReadingMethod.oneMinute && r.wordsRead != null
          ? '${r.wordsRead} WPM'
          : 'Untimed';
      wordReadingSub = 'Enter timing to compute accuracy';
    } else if (score.wordReadingAssumed) {
      wordReadingValue = 'Not assessed';
      wordReadingSub = 'Comprehension-only import';
    } else if (score.silent) {
      final wpm = score.wordsPerMinute == null ? '' : ' · ${score.wordsPerMinute!.round()} WPM';
      wordReadingValue = '100%$wpm';
      wordReadingSub = 'Silent reading (accuracy not measured)';
    } else {
      final pct = score.wordReadingPercent == null ? '—' : '${score.wordReadingPercent}%';
      final wpm = score.wordsPerMinute == null ? '' : ' · ${score.wordsPerMinute!.round()} WPM';
      wordReadingValue = '$pct$wpm';
      wordReadingSub = [
        ?score.accuracyLevel?.label,
        ?score.speed?.label,
      ].join(' · ');
    }

    // 2. Miscues
    final selfCorrected = d.miscues.where((m) => m.selfCorrected).length;
    final String miscuesValue;
    final String miscuesSub;
    if (!r.method.isOral) {
      miscuesValue = 'N/A';
      miscuesSub = 'Silent reading';
    } else {
      miscuesValue = '${d.miscues.length} ${d.miscues.length == 1 ? 'miscue' : 'miscues'}';
      miscuesSub = selfCorrected > 0 ? '$selfCorrected self-corrected' : 'Recorded during oral reading';
    }

    // 3. Comprehension
    final String compValue;
    final String compSub;
    if (r.importedCorrect != null) {
      final maxQ = r.importedTotal ?? d.questions.length;
      final pctText = score?.comprehensionPercent == null ? '' : ' · ${score!.comprehensionPercent}%';
      compValue = maxQ > 0 ? '${r.importedCorrect}/$maxQ$pctText' : '${r.importedCorrect} correct';
      compSub = score != null ? '${score.comprehensionLevel.label} (imported)' : 'Imported count';
    } else if (d.questions.isEmpty && score == null) {
      compValue = '—';
      compSub = 'No questions';
    } else if (score != null && score.comprehensionBlank) {
      compValue = 'Blank';
      compSub = d.questions.isEmpty ? 'No questions answered' : '0 of ${d.questions.length} answered';
    } else {
      final qById = {for (final q in d.questions) q.id: q};
      final correctCount = d.answers.where((a) {
        final q = qById[a.questionId];
        return q != null && a.chosen != null && q.isCorrect(a.chosen!);
      }).length;
      final pctText = score?.comprehensionPercent == null ? '' : ' · ${score!.comprehensionPercent}%';
      compValue = d.questions.isNotEmpty
          ? '$correctCount/${d.questions.length}$pctText'
          : (score?.comprehensionPercent == null ? '—' : '${score!.comprehensionPercent}%');
      compSub = score?.comprehensionLevel.label ?? '${d.answers.length} answered';
    }

    // 4. Time / Words Read
    final String timeValue;
    final String timeSub;
    if (r.method == PhilIriReadingMethod.oneMinute) {
      timeValue = r.wordsRead == null ? 'Not recorded' : '${r.wordsRead} words';
      timeSub = 'One-minute oral check';
    } else {
      timeValue = r.readingSeconds == null ? 'Not timed' : _formatDuration(r.readingSeconds!);
      timeSub = r.readingSeconds == null ? 'Timer or manual entry needed' : '${r.readingSeconds} seconds total';
    }

    final metrics = [
      _ReadingMetricCell(label: 'Word Reading & Speed', value: wordReadingValue, sub: wordReadingSub),
      _ReadingMetricCell(label: 'Miscues', value: miscuesValue, sub: miscuesSub),
      _ReadingMetricCell(label: 'Comprehension', value: compValue, sub: compSub),
      _ReadingMetricCell(
        label: r.method == PhilIriReadingMethod.oneMinute ? 'Words Read' : 'Reading Time',
        value: timeValue,
        sub: timeSub,
      ),
    ];

    final observations = r.observation.labels;

    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 140),
        decoration: BoxDecoration(
          color: colors.surfaceContainerLowest,
          borderRadius: BorderRadius.circular(BasaRadius.large),
          border: Border.all(
            color: _hovered ? colors.primary.withValues(alpha: 0.6) : colors.outlineVariant.withValues(alpha: 0.7),
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: widget.onOpen,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    LetterBadge('#${r.sequenceNo}', size: 38),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            title,
                            style: theme.textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.w800,
                              color: colors.onSurface,
                            ),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            passageMeta.join(' · '),
                            style: theme.textTheme.bodySmall?.copyWith(color: colors.onSurfaceVariant),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 10),
                    levelBadge,
                  ],
                ),
              ),
              Divider(height: 1, thickness: 1, color: colors.outlineVariant.withValues(alpha: 0.5)),
              LayoutBuilder(
                builder: (context, constraints) {
                  if (constraints.maxWidth >= 700) {
                    return IntrinsicHeight(
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          for (var i = 0; i < metrics.length; i++) ...[
                            if (i > 0)
                              VerticalDivider(
                                width: 1,
                                thickness: 1,
                                color: colors.outlineVariant.withValues(alpha: 0.45),
                              ),
                            Expanded(child: metrics[i]),
                          ],
                        ],
                      ),
                    );
                  }
                  return Column(
                    children: [
                      IntrinsicHeight(
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Expanded(child: metrics[0]),
                            VerticalDivider(
                              width: 1,
                              thickness: 1,
                              color: colors.outlineVariant.withValues(alpha: 0.45),
                            ),
                            Expanded(child: metrics[1]),
                          ],
                        ),
                      ),
                      Divider(height: 1, thickness: 1, color: colors.outlineVariant.withValues(alpha: 0.45)),
                      IntrinsicHeight(
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Expanded(child: metrics[2]),
                            VerticalDivider(
                              width: 1,
                              thickness: 1,
                              color: colors.outlineVariant.withValues(alpha: 0.45),
                            ),
                            Expanded(child: metrics[3]),
                          ],
                        ),
                      ),
                    ],
                  );
                },
              ),
              Divider(height: 1, thickness: 1, color: colors.outlineVariant.withValues(alpha: 0.5)),
              Container(
                color: colors.surfaceContainerLow.withValues(alpha: 0.55),
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                child: Wrap(
                  spacing: 12,
                  runSpacing: 8,
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    if (observations.isNotEmpty)
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.visibility_outlined, size: 15, color: colors.onSurfaceVariant),
                          const SizedBox(width: 6),
                          Flexible(
                            child: Text(
                              'Observations: ${observations.take(2).join(', ')}${observations.length > 2 ? ' (+${observations.length - 2} more)' : ''}',
                              style: theme.textTheme.labelSmall?.copyWith(color: colors.onSurfaceVariant),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      )
                    else
                      Text(
                        'Tap to view or update timing, miscues, and comprehension',
                        style: theme.textTheme.labelSmall?.copyWith(color: colors.onSurfaceVariant),
                      ),
                    FilledButton.tonalIcon(
                      onPressed: widget.onOpen,
                      iconAlignment: IconAlignment.end,
                      icon: const Icon(Icons.arrow_forward_rounded, size: 17),
                      label: const Text('Open reading'),
                      style: FilledButton.styleFrom(
                        minimumSize: const Size(0, 36),
                        padding: const EdgeInsets.symmetric(horizontal: 14),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ReadingMetricCell extends StatelessWidget {
  final String label;
  final String value;
  final String sub;

  const _ReadingMetricCell({
    required this.label,
    required this.value,
    required this.sub,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: theme.textTheme.labelSmall?.copyWith(
              color: colors.onSurfaceVariant,
              fontWeight: FontWeight.w600,
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          const SizedBox(height: 4),
          Text(
            value,
            style: theme.textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.w800,
              color: colors.onSurface,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          if (sub.isNotEmpty) ...[
            const SizedBox(height: 2),
            Text(
              sub,
              style: theme.textTheme.labelSmall?.copyWith(color: colors.onSurfaceVariant),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ],
      ),
    );
  }
}

// ---- Rubric Section ----

class _RubricSection extends StatelessWidget {
  final List<PhilIriRubricCriterion> criteria;
  final List<PhilIriRubricScore> scores;
  final bool open;
  final void Function(PhilIriRubricCriterion c, PhilIriRubricScore? current) onScore;

  const _RubricSection({
    required this.criteria,
    required this.scores,
    required this.open,
    required this.onScore,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final scoredCount = criteria.where((c) => scores.any((x) => x.criterionId == c.id)).length;

    return ListCard(
      title: 'Reading Rubric',
      trailing: StatusChip('$scoredCount / ${criteria.length} scored', shrink: true),
      children: [
        for (final c in criteria)
          Builder(
            builder: (context) {
              final score = scores.where((x) => x.criterionId == c.id).firstOrNull;
              return ListRow(
                leading: const IconBadge(Icons.rule_rounded, size: 36),
                title: c.name,
                subtitle: 'Scale: ${c.scaleMin} to ${c.scaleMax}',
                trailing: [
                  score == null
                      ? Text('—', style: theme.textTheme.titleMedium?.copyWith(color: colors.onSurfaceVariant))
                      : LetterBadge(
                          '${score.score}',
                          size: 36,
                          background: colors.secondaryContainer,
                          foreground: colors.onSecondaryContainer,
                        ),
                  if (open) Icon(Icons.edit_outlined, size: 18, color: colors.onSurfaceVariant),
                ],
                onTap: open ? () => onScore(c, score) : null,
              );
            },
          ),
      ],
    );
  }
}
