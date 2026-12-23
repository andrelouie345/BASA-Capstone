// lib/ui/phil_iri/learner_results_screen.dart
// Learner results (docs/handoff/screens/phil-iri.md):
// - LearnerResultsPickScreen: Class-Wide Outcome Matrix for Grades 4–10
//   (smart default section + Quick-Pick section browser, school hierarchy
//   header, school year picker, Excel-only export, End Result filter chips,
//   live search, sort, aligned outcome matrix / phone tiles, and pagination).
// - LearnerResultsScreen: one learner's Phil-IRI results for the section's
//   school year, round by round, with the GST and the end result.
import 'package:flutter/material.dart';

import '../../core/models/export_table.dart';
import '../../core/models/phil_iri_assessment.dart' show PhilIriAssessment, PhilIriRound;
import '../../core/models/phil_iri_gst_result.dart';
import '../../core/models/phil_iri_types.dart';
import '../../core/models/report_setting.dart' show PhilIriValues, philIriValuesLabel;
import '../../core/models/school.dart';
import '../../core/models/section.dart';
import '../../core/models/student.dart';
import '../../viewmodels/phil_iri_viewmodel.dart';
import '../common/pickers.dart';
import '../common/screen_kit.dart';
import '../common/signed_in_user.dart';
import '../dashboard/dashboard_bento.dart' show schoolHierarchyPath;
import 'gst_screen.dart' show philIriGrade;
import 'session_screen.dart';

class LearnerResultsScreen extends StatefulWidget {
  final Student student;
  final Section section;
  const LearnerResultsScreen({super.key, required this.student, required this.section});

  @override
  State<LearnerResultsScreen> createState() => _LearnerResultsScreenState();
}

class _LearnerResultsScreenState extends State<LearnerResultsScreen> {
  PhilIriRound? _selectedRound;
  bool _compareAll = false;
  bool _exporting = false;
  int _reload = 0;

  static String _fullName(Student s) {
    final middle = s.middleName?.trim();
    final middlePart = (middle == null || middle.isEmpty) ? '' : ' $middle';
    return '${s.lastName}, ${s.firstName}$middlePart';
  }

  Future<void> _openSession(int assessmentId) async {
    await Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => PhilIriSessionScreen(assessmentId: assessmentId)),
    );
    if (mounted) setState(() => _reload++);
  }

  Future<void> _exportExcel(PhilIriLearnerResults r) async {
    if (_exporting) return;
    final tableExport = vmsOf(context).tableExport;
    final fullName = _fullName(widget.student);
    final show = r.showValues;
    final end = r.endView();
    final endSummary = end == null
        ? (show ? 'Not assessed' : 'No reading yet')
        : roundViewText(end, showValues: show);
    final gstSummary = r.gst == null
        ? 'Not taken'
        : '${r.gst!.totalScore}/${r.gst!.maxScore} (${r.gst!.wholePercent}%)';

    final table = ExportTable(
      'Phil-IRI Report Card - $fullName',
      schoolYear: r.schoolYear,
      filters: [
        'LRN: ${widget.student.lrn}',
        'Grade ${r.learnerGrade} · ${widget.section.sectionName}',
        'GST: $gstSummary',
        'End result: $endSummary',
        if (show) philIriValuesLabel(r.values),
      ],
      columns: const [
        ExportColumn('LRN'),
        ExportColumn('Learner Name'),
        ExportColumn('Round'),
        ExportColumn('Profile'),
        ExportColumn('Word Recognition'),
        ExportColumn('Reading Speed'),
        ExportColumn('Comprehension'),
        ExportColumn('Reading Grade Level'),
      ],
      rows: [
        for (final x in r.rounds)
          () {
            final v = r.view(x.round);
            final unassessed = _noReadingFor(v);
            final profileText = unassessed
                ? (!show
                    ? _noReading
                    : v.notAssessedThisRound
                        ? 'Not assessed this round'
                        : 'Not assessed')
                : (v.profile?.label ?? '—');
            final wordText = unassessed
                ? '—'
                : v.wordReadingAssumed
                    ? 'Not assessed'
                    : v.wordReadingPercent == null
                        ? '—'
                        : '${v.wordReadingPercent}%${v.silentOnly ? ' (silent)' : ''}${v.wordReadingLevel != null ? ' (${v.wordReadingLevel!.label})' : ''}';
            final speedText = unassessed || v.wordsPerMinute == null
                ? '—'
                : '${v.wordsPerMinute!.toStringAsFixed(0)} WPM${v.speed != null ? ' (${v.speed!.label})' : ''}';
            final compText = unassessed
                ? '—'
                : v.comprehensionPercent == null
                    ? 'Blank'
                    : '${v.comprehensionPercent}%${v.comprehensionLevel != null ? ' (${v.comprehensionLevel!.label})' : ''}';
            final levelText = (!show && unassessed)
                ? '—'
                : [
                    if (v.adjustedLevelLabel != null) v.adjustedLevelLabel!,
                    if (v.levelsDownLabel != null) v.levelsDownLabel!,
                  ].join(' · ');
            return [
              widget.student.lrn,
              fullName,
              x.round.label,
              profileText,
              wordText,
              speedText,
              compText,
              levelText.isEmpty ? '—' : levelText,
            ];
          }(),
      ],
    );

    setState(() => _exporting = true);
    final path = await runAction(
      context,
      () async {
        final bytes = await tableExport.xlsx(table);
        final fileName = tableExport.fileName(table, 'xlsx');
        return saveBytesExport(fileName, bytes);
      },
      where: 'LearnerResultsScreen.exportExcel',
    );
    if (!mounted) return;
    setState(() => _exporting = false);
    if (path != null) await showSaved(context, path);
  }

  @override
  Widget build(BuildContext context) {
    final fullName = _fullName(widget.student);
    return Scaffold(
      appBar: AppBar(
        title: Text(fullName),
        actions: [
          IconButton(
            tooltip: 'Refresh',
            icon: const Icon(Icons.refresh_rounded),
            onPressed: () => setState(() => _reload++),
          ),
        ],
      ),
      body: LoadView<PhilIriLearnerResults>(
        where: 'LearnerResults',
        reloadKey: '${widget.student.id}-${widget.section.id}-$_reload',
        loadingLabel: 'Loading reading report card…',
        load: (vms) => vms.philIri.learnerResults(
          studentId: widget.student.id!,
          sectionId: widget.section.id!,
          schoolYear: widget.section.schoolYear,
        ),
        builder: (context, r, _) {
          // One kind of value, as the school's learner-pages switch says; a
          // tutor is never told which (showValues).
          final show = r.showValues;
          final views = <PhilIriRound, PhilIriRoundView>{
            for (final x in r.rounds) x.round: r.view(x.round),
          };
          final assessedRounds = [
            for (final x in r.rounds)
              if (!_noReadingFor(views[x.round]!)) x.round,
          ];
          final end = r.endView();

          // Default to the latest assessed round (or first round if none yet).
          final activeRound = (_selectedRound != null && views.containsKey(_selectedRound))
              ? _selectedRound!
              : (assessedRounds.isNotEmpty
                  ? assessedRounds.last
                  : (r.rounds.isNotEmpty ? r.rounds.first.round : PhilIriRound.bosy));

          final anyNotAssessedThisRound = show &&
              r.rounds.any((x) => views[x.round]?.notAssessedThisRound == true);

          return PageBody(
            maxWidth: 1200,
            children: [
              _StudentReportBanner(
                fullName: fullName,
                lrn: widget.student.lrn,
                grade: r.learnerGrade,
                sectionName: widget.section.sectionName,
                schoolYear: r.schoolYear,
                gst: r.gst,
                assessedCount: assessedRounds.length,
                totalRounds: r.rounds.length,
                endView: end,
                valuesLabel: show ? philIriValuesLabel(r.values) : null,
                showValues: show,
                exporting: _exporting,
                onExportExcel: () => _exportExcel(r),
              ),
              if (r.rounds.isEmpty)
                const EmptyNote('No Phil-IRI rounds for this learner yet.', icon: Icons.menu_book_outlined)
              else ...[
                _RoundProgressionTimeline(
                  rounds: r.rounds,
                  views: views,
                  selectedRound: activeRound,
                  compareAll: _compareAll,
                  showValues: show,
                  showFallbackFootnote: anyNotAssessedThisRound,
                  onSelectRound: (round) => setState(() {
                    _selectedRound = round;
                    _compareAll = false;
                  }),
                  onToggleCompareAll: () => setState(() => _compareAll = !_compareAll),
                ),
                AnimatedSwitcher(
                  duration: const Duration(milliseconds: 220),
                  switchInCurve: Curves.easeOutCubic,
                  switchOutCurve: Curves.easeInCubic,
                  child: _compareAll
                      ? _CompareAllRoundsCard(
                          key: const ValueKey('compare-all'),
                          rounds: r.rounds,
                          views: views,
                          sessions: r.sessions,
                          showValues: show,
                          onInspectRound: (round) => setState(() {
                            _selectedRound = round;
                            _compareAll = false;
                          }),
                          onOpenSession: _openSession,
                        )
                      : _SelectedRoundDetailCard(
                          key: ValueKey('round-${activeRound.name}'),
                          round: activeRound,
                          view: views[activeRound]!,
                          session: r.sessions[activeRound],
                          showValues: show,
                          onOpenSession: _openSession,
                        ),
                ),
              ],
            ],
          );
        },
      ),
    );
  }
}

class _StudentReportBanner extends StatelessWidget {
  final String fullName;
  final String lrn;
  final int grade;
  final String sectionName;
  final String schoolYear;
  final PhilIriGstResult? gst;
  final int assessedCount;
  final int totalRounds;
  final PhilIriRoundView? endView;
  final String? valuesLabel;
  final bool showValues;
  final bool exporting;
  final VoidCallback onExportExcel;

  const _StudentReportBanner({
    required this.fullName,
    required this.lrn,
    required this.grade,
    required this.sectionName,
    required this.schoolYear,
    required this.gst,
    required this.assessedCount,
    required this.totalRounds,
    required this.endView,
    required this.valuesLabel,
    required this.showValues,
    required this.exporting,
    required this.onExportExcel,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;

    final hasEndResult = endView != null && !_noReadingFor(endView!);
    final endProfile = hasEndResult ? endView!.profile : null;
    final endTone = endProfile != null ? philIriLevelTone(endProfile) : StatusTone.neutral;
    final (pillBg, pillFg, pillBorder) = switch (endTone) {
      StatusTone.good => (cs.primaryContainer, cs.onPrimaryContainer, cs.primary.withValues(alpha: 0.35)),
      StatusTone.warn => (cs.tertiaryContainer, cs.onTertiaryContainer, cs.tertiary.withValues(alpha: 0.35)),
      StatusTone.bad => (cs.errorContainer, cs.onErrorContainer, cs.error.withValues(alpha: 0.35)),
      StatusTone.neutral => (cs.surfaceContainerHighest, cs.onSurfaceVariant, cs.outlineVariant),
    };

    final endPillLabel = hasEndResult
        ? [
            endProfile?.label ?? 'No profile',
            if (endView!.adjustedLevelLabel != null) endView!.adjustedLevelLabel!,
          ].join(' · ')
        : (showValues ? 'Not assessed yet' : 'No reading yet');

    final gstText = gst == null ? 'Not taken' : '${gst!.totalScore}/${gst!.maxScore} · ${gst!.wholePercent}%';

    return Material(
      color: cs.surfaceContainerLow,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(color: cs.outlineVariant.withValues(alpha: 0.75)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: LayoutBuilder(builder: (context, c) {
          final compact = c.maxWidth < 720;
          final identity = Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              LetterBadge(initialOf(fullName)),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      fullName,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: (compact ? tt.titleLarge : tt.headlineSmall)?.copyWith(
                        fontWeight: FontWeight.w800,
                        letterSpacing: -0.3,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          'LRN $lrn · Grade $grade · $sectionName · SY $schoolYear',
                          style: tt.bodyMedium?.copyWith(color: cs.onSurfaceVariant),
                        ),
                        if (valuesLabel != null)
                          StatusChip(
                            valuesLabel!,
                            icon: Icons.tune_rounded,
                            shrink: true,
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          );

          final exportButton = FilledButton.icon(
            onPressed: exporting ? null : onExportExcel,
            icon: exporting
                ? SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2, color: cs.onPrimary),
                  )
                : const Icon(Icons.table_view_outlined, size: 18),
            label: Text(exporting ? 'Exporting…' : 'Export to Excel'),
          );

          final badges = Wrap(
            spacing: 10,
            runSpacing: 10,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              // End Result Pill — generous padding & maxLines: 1 prevents mid-word wrapping.
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
                decoration: BoxDecoration(
                  color: pillBg,
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(color: pillBorder),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      hasEndResult ? Icons.flag_rounded : Icons.remove_circle_outline,
                      size: 16,
                      color: pillFg,
                    ),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        endPillLabel,
                        maxLines: 1,
                        softWrap: false,
                        overflow: TextOverflow.ellipsis,
                        style: tt.labelLarge?.copyWith(
                          color: pillFg,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              _BannerMetricBadge(
                icon: Icons.quiz_outlined,
                label: 'GST',
                value: gstText,
              ),
              _BannerMetricBadge(
                icon: Icons.event_available_outlined,
                label: 'Rounds assessed',
                value: '$assessedCount/$totalRounds',
              ),
            ],
          );

          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (compact) ...[
                identity,
                const SizedBox(height: 12),
                Align(alignment: Alignment.centerLeft, child: exportButton),
              ] else
                Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Expanded(child: identity),
                    const SizedBox(width: 16),
                    exportButton,
                  ],
                ),
              const SizedBox(height: 16),
              Divider(height: 1, color: cs.outlineVariant.withValues(alpha: 0.6)),
              const SizedBox(height: 14),
              badges,
            ],
          );
        }),
      ),
    );
  }
}

class _BannerMetricBadge extends StatelessWidget {
  final IconData icon;
  final String label;
  final String value;

  const _BannerMetricBadge({
    required this.icon,
    required this.label,
    required this.value,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: cs.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: cs.outlineVariant.withValues(alpha: 0.75)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 16, color: cs.primary),
          const SizedBox(width: 8),
          Text(
            '$label: ',
            style: tt.labelMedium?.copyWith(color: cs.onSurfaceVariant),
          ),
          Text(
            value,
            maxLines: 1,
            softWrap: false,
            style: tt.labelLarge?.copyWith(
              fontWeight: FontWeight.w700,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }
}

class _RoundProgressionTimeline extends StatelessWidget {
  final List<PhilIriRoundResult> rounds;
  final Map<PhilIriRound, PhilIriRoundView> views;
  final PhilIriRound selectedRound;
  final bool compareAll;
  final bool showValues;
  final bool showFallbackFootnote;
  final ValueChanged<PhilIriRound> onSelectRound;
  final VoidCallback onToggleCompareAll;

  const _RoundProgressionTimeline({
    required this.rounds,
    required this.views,
    required this.selectedRound,
    required this.compareAll,
    required this.showValues,
    required this.showFallbackFootnote,
    required this.onSelectRound,
    required this.onToggleCompareAll,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;

    return Material(
      color: cs.surfaceContainerLow,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(color: cs.outlineVariant.withValues(alpha: 0.75)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              spacing: 12,
              runSpacing: 8,
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'ROUND PROGRESSION',
                      style: tt.labelSmall?.copyWith(
                        color: cs.primary,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.8,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      compareAll
                          ? 'Comparing all ${rounds.length} rounds side by side'
                          : 'Select any round to inspect its reading profile',
                      style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
                    ),
                  ],
                ),
                FilterChip(
                  selected: compareAll,
                  showCheckmark: false,
                  avatar: Icon(
                    compareAll ? Icons.view_agenda_outlined : Icons.table_rows_outlined,
                    size: 16,
                    color: compareAll ? cs.onSecondaryContainer : cs.primary,
                  ),
                  label: Text(compareAll ? 'Inspect single round' : 'Compare all rounds'),
                  onSelected: (_) => onToggleCompareAll(),
                ),
              ],
            ),
            const SizedBox(height: 16),
            LayoutBuilder(builder: (context, c) {
              final wide = c.maxWidth >= 700;
              Widget buildNode(int i) {
                final x = rounds[i];
                final v = views[x.round]!;
                final assessed = !_noReadingFor(v);
                final isSelected = !compareAll && x.round == selectedRound;
                final isFirst = i == 0;
                final isLast = i == rounds.length - 1;
                final prevAssessed = i > 0 && !_noReadingFor(views[rounds[i - 1].round]!);
                final nextAssessed = i + 1 < rounds.length && !_noReadingFor(views[rounds[i + 1].round]!);

                return _TimelineStepNode(
                  round: x.round,
                  view: v,
                  assessed: assessed,
                  selected: isSelected,
                  showValues: showValues,
                  hasLeftRail: !isFirst,
                  hasRightRail: !isLast,
                  leftRailActive: assessed && prevAssessed,
                  rightRailActive: assessed && nextAssessed,
                  onTap: () => onSelectRound(x.round),
                );
              }

              if (wide) {
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (int i = 0; i < rounds.length; i++) Expanded(child: buildNode(i)),
                  ],
                );
              }

              return SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (int i = 0; i < rounds.length; i++)
                      SizedBox(width: 132, child: buildNode(i)),
                  ],
                ),
              );
            }),
            if (showFallbackFootnote) ...[
              const SizedBox(height: 14),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                decoration: BoxDecoration(
                  color: cs.surface,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: cs.outlineVariant.withValues(alpha: 0.6)),
                ),
                child: Row(
                  children: [
                    Icon(Icons.info_outline_rounded, size: 16, color: cs.onSurfaceVariant),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Rounds without a reading of their own are marked Not assessed this round and counted as Struggling under actual values.',
                        style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _TimelineStepNode extends StatelessWidget {
  final PhilIriRound round;
  final PhilIriRoundView view;
  final bool assessed;
  final bool selected;
  final bool showValues;
  final bool hasLeftRail;
  final bool hasRightRail;
  final bool leftRailActive;
  final bool rightRailActive;
  final VoidCallback onTap;

  const _TimelineStepNode({
    required this.round,
    required this.view,
    required this.assessed,
    required this.selected,
    required this.showValues,
    required this.hasLeftRail,
    required this.hasRightRail,
    required this.leftRailActive,
    required this.rightRailActive,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;

    final tone = assessed ? philIriLevelTone(view.profile) : StatusTone.neutral;
    final (dotBg, dotFg, accent) = switch (tone) {
      StatusTone.good => (cs.primaryContainer, cs.onPrimaryContainer, cs.primary),
      StatusTone.warn => (cs.tertiaryContainer, cs.onTertiaryContainer, cs.tertiary),
      StatusTone.bad => (cs.errorContainer, cs.onErrorContainer, cs.error),
      StatusTone.neutral => (cs.surfaceContainerHighest, cs.onSurfaceVariant, cs.outlineVariant),
    };

    final statusLabel = assessed
        ? (view.profile?.label ?? 'Assessed')
        : (showValues ? 'Not assessed' : 'No reading');

    return Material(
      color: selected ? cs.primaryContainer.withValues(alpha: 0.35) : Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(
          color: selected ? cs.primary : Colors.transparent,
          width: selected ? 1.5 : 1,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 10),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Container(
                      height: 2,
                      color: hasLeftRail
                          ? (leftRailActive ? cs.primary : cs.outlineVariant.withValues(alpha: 0.6))
                          : Colors.transparent,
                    ),
                  ),
                  Container(
                    width: 28,
                    height: 28,
                    decoration: BoxDecoration(
                      color: assessed ? dotBg : cs.surface,
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: assessed ? accent : (selected ? cs.primary : cs.outlineVariant),
                        width: selected ? 2.2 : 1.5,
                      ),
                    ),
                    alignment: Alignment.center,
                    child: Icon(
                      assessed
                          ? switch (tone) {
                              StatusTone.good => Icons.check_rounded,
                              StatusTone.warn => Icons.trending_up_rounded,
                              StatusTone.bad => Icons.priority_high_rounded,
                              StatusTone.neutral => Icons.circle,
                            }
                          : Icons.remove_rounded,
                      size: 15,
                      color: assessed ? dotFg : cs.onSurfaceVariant,
                    ),
                  ),
                  Expanded(
                    child: Container(
                      height: 2,
                      color: hasRightRail
                          ? (rightRailActive ? cs.primary : cs.outlineVariant.withValues(alpha: 0.6))
                          : Colors.transparent,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                round.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: tt.labelLarge?.copyWith(
                  fontWeight: selected ? FontWeight.w800 : FontWeight.w700,
                  color: selected ? cs.primary : cs.onSurface,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                statusLabel,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: tt.labelSmall?.copyWith(
                  color: assessed ? accent : cs.onSurfaceVariant,
                  fontWeight: assessed ? FontWeight.w700 : FontWeight.w500,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SelectedRoundDetailCard extends StatelessWidget {
  final PhilIriRound round;
  final PhilIriRoundView view;
  final PhilIriAssessment? session;
  final bool showValues;
  final ValueChanged<int> onOpenSession;

  const _SelectedRoundDetailCard({
    super.key,
    required this.round,
    required this.view,
    required this.session,
    required this.showValues,
    required this.onOpenSession,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final unassessed = _noReadingFor(view);
    final carriedNote = showValues &&
        view.values == PhilIriValues.carried &&
        view.status == PhilIriRoundStatus.carriedOver;

    return Material(
      color: cs.surfaceContainerLow,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(color: cs.outlineVariant.withValues(alpha: 0.75)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(20),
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
                    Icon(Icons.event_note_outlined, size: 20, color: cs.primary),
                    const SizedBox(width: 8),
                    Text(
                      round.label,
                      style: tt.titleLarge?.copyWith(fontWeight: FontWeight.w800),
                    ),
                    if (session != null && session!.assessedAt.trim().isNotEmpty) ...[
                      const SizedBox(width: 10),
                      Text(
                        session!.assessedAt,
                        style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
                      ),
                    ],
                  ],
                ),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    if (carriedNote)
                      const StatusChip(
                        'Carried from an earlier round',
                        icon: Icons.history_rounded,
                        shrink: true,
                      ),
                    _compactRoundChip(view, showValues: showValues),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 16),
            if (unassessed)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
                decoration: BoxDecoration(
                  color: cs.surface,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: cs.outlineVariant.withValues(alpha: 0.65)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(Icons.event_busy_outlined, size: 20, color: cs.onSurfaceVariant),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            !showValues
                                ? '$_noReading.'
                                : view.notAssessedThisRound
                                    ? 'Not assessed this round.'
                                    : 'Not assessed yet.',
                            style: tt.titleSmall?.copyWith(fontWeight: FontWeight.w700),
                          ),
                        ),
                      ],
                    ),
                    if (showValues && view.notAssessedThisRound && view.adjustedLevelLabel != null) ...[
                      const SizedBox(height: 8),
                      Text(
                        'Standing level: ${view.adjustedLevelLabel}${view.levelsDownLabel != null ? ' (${view.levelsDownLabel})' : ''}',
                        style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
                      ),
                    ],
                  ],
                ),
              )
            else
              LayoutBuilder(builder: (context, c) {
                final wordCard = _WordRecognitionGaugeCard(view: view);
                final speedCard = _ReadingSpeedGaugeCard(view: view);
                final compCard = _ComprehensionGaugeCard(view: view);

                if (c.maxWidth >= 760) {
                  return IntrinsicHeight(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Expanded(child: wordCard),
                        const SizedBox(width: 12),
                        Expanded(child: speedCard),
                        const SizedBox(width: 12),
                        Expanded(child: compCard),
                      ],
                    ),
                  );
                }

                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    wordCard,
                    const SizedBox(height: 10),
                    speedCard,
                    const SizedBox(height: 10),
                    compCard,
                  ],
                );
              }),
            const SizedBox(height: 16),
            Divider(height: 1, color: cs.outlineVariant.withValues(alpha: 0.6)),
            const SizedBox(height: 12),
            Wrap(
              spacing: 12,
              runSpacing: 10,
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.auto_stories_outlined, size: 18, color: cs.primary),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        (!showValues && unassessed)
                            ? 'Reading Grade Level: —'
                            : view.adjustedLevelLabel == null
                                ? 'Reading Grade Level: —'
                                : 'Reading Grade Level: ${view.adjustedLevelLabel}${view.levelsDownLabel != null ? ' · ${view.levelsDownLabel}' : ''}',
                        style: tt.bodyMedium?.copyWith(fontWeight: FontWeight.w600),
                      ),
                    ),
                  ],
                ),
                if (session?.id != null)
                  OutlinedButton.icon(
                    onPressed: () => onOpenSession(session!.id!),
                    icon: const Icon(Icons.open_in_new_rounded, size: 16),
                    label: const Text('View session'),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _WordRecognitionGaugeCard extends StatelessWidget {
  final PhilIriRoundView view;
  const _WordRecognitionGaugeCard({required this.view});

  @override
  Widget build(BuildContext context) {
    final pct = view.wordReadingPercent;
    final assumed = view.wordReadingAssumed;
    final headline = assumed
        ? 'Not assessed'
        : pct == null
            ? '—'
            : '$pct%';
    final progress = assumed || pct == null ? null : (pct.clamp(0, 100) / 100.0);
    final badgeLabel = assumed
        ? 'Counted as ${view.wordReadingLevel?.label ?? 'Struggling'}'
        : view.silentOnly
            ? 'Silent (not measured)'
            : (view.wordReadingLevel?.label ?? '—');
    final tone = philIriLevelTone(view.wordReadingLevel);

    return _PillarGaugeCard(
      icon: Icons.record_voice_over_outlined,
      title: 'Word Recognition',
      headline: headline,
      progress: progress,
      tone: tone,
      subtitle: badgeLabel,
    );
  }
}

class _ReadingSpeedGaugeCard extends StatelessWidget {
  final PhilIriRoundView view;
  const _ReadingSpeedGaugeCard({required this.view});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final wpm = view.wordsPerMinute;
    final speed = view.speed;
    final activeBands = switch (speed) {
      PhilIriSpeed.struggling => 1,
      PhilIriSpeed.slow => 2,
      PhilIriSpeed.average => 3,
      PhilIriSpeed.fast => 4,
      null => 0,
    };
    final barColor = switch (speed) {
      PhilIriSpeed.fast || PhilIriSpeed.average => cs.primary,
      PhilIriSpeed.slow => cs.tertiary,
      PhilIriSpeed.struggling => cs.error,
      null => cs.outlineVariant,
    };

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: cs.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: cs.outlineVariant.withValues(alpha: 0.7)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.speed_rounded, size: 17, color: cs.primary),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  'READING SPEED',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: tt.labelSmall?.copyWith(
                    color: cs.onSurfaceVariant,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.6,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            wpm == null ? 'Not assessed' : '${wpm.toStringAsFixed(0)} WPM',
            style: tt.headlineSmall?.copyWith(
              fontWeight: FontWeight.w800,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              for (int i = 1; i <= 4; i++) ...[
                if (i > 1) const SizedBox(width: 4),
                Expanded(
                  child: Container(
                    height: 8,
                    decoration: BoxDecoration(
                      color: i <= activeBands ? barColor : cs.surfaceContainerHighest,
                      borderRadius: BorderRadius.circular(999),
                    ),
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 8),
          Text(
            speed?.label ?? '—',
            style: tt.labelMedium?.copyWith(
              color: speed != null ? barColor : cs.onSurfaceVariant,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}

class _ComprehensionGaugeCard extends StatelessWidget {
  final PhilIriRoundView view;
  const _ComprehensionGaugeCard({required this.view});

  @override
  Widget build(BuildContext context) {
    final pct = view.comprehensionPercent;
    final headline = pct == null ? 'Blank' : '$pct%';
    final progress = pct == null ? 0.0 : (pct.clamp(0, 100) / 100.0);
    final tone = philIriLevelTone(view.comprehensionLevel);

    return _PillarGaugeCard(
      icon: Icons.psychology_alt_outlined,
      title: 'Comprehension',
      headline: headline,
      progress: progress,
      tone: tone,
      subtitle: view.comprehensionLevel?.label ?? '—',
    );
  }
}

class _PillarGaugeCard extends StatelessWidget {
  final IconData icon;
  final String title;
  final String headline;
  final double? progress;
  final StatusTone tone;
  final String subtitle;

  const _PillarGaugeCard({
    required this.icon,
    required this.title,
    required this.headline,
    required this.progress,
    required this.tone,
    required this.subtitle,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final accent = switch (tone) {
      StatusTone.good => cs.primary,
      StatusTone.warn => cs.tertiary,
      StatusTone.bad => cs.error,
      StatusTone.neutral => cs.onSurfaceVariant,
    };

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: cs.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: cs.outlineVariant.withValues(alpha: 0.7)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 17, color: cs.primary),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  title.toUpperCase(),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: tt.labelSmall?.copyWith(
                    color: cs.onSurfaceVariant,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.6,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            headline,
            style: tt.headlineSmall?.copyWith(
              fontWeight: FontWeight.w800,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
          const SizedBox(height: 10),
          ClipRRect(
            borderRadius: BorderRadius.circular(999),
            child: LinearProgressIndicator(
              value: progress ?? 0.0,
              minHeight: 8,
              backgroundColor: cs.surfaceContainerHighest,
              valueColor: AlwaysStoppedAnimation<Color>(progress == null ? cs.outlineVariant : accent),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            subtitle,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: tt.labelMedium?.copyWith(
              color: accent,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}

class _CompareAllRoundsCard extends StatelessWidget {
  final List<PhilIriRoundResult> rounds;
  final Map<PhilIriRound, PhilIriRoundView> views;
  final Map<PhilIriRound, PhilIriAssessment> sessions;
  final bool showValues;
  final ValueChanged<PhilIriRound> onInspectRound;
  final ValueChanged<int> onOpenSession;

  const _CompareAllRoundsCard({
    super.key,
    required this.rounds,
    required this.views,
    required this.sessions,
    required this.showValues,
    required this.onInspectRound,
    required this.onOpenSession,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final headerStyle = tt.labelSmall?.copyWith(
      color: cs.onSurfaceVariant,
      fontWeight: FontWeight.w700,
      letterSpacing: 0.6,
    );

    return Material(
      color: cs.surfaceContainerLow,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(color: cs.outlineVariant.withValues(alpha: 0.75)),
      ),
      clipBehavior: Clip.antiAlias,
      child: LayoutBuilder(builder: (context, c) {
        final wide = c.maxWidth >= 780;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (wide)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                decoration: BoxDecoration(
                  color: cs.surfaceContainer,
                  border: Border(bottom: BorderSide(color: cs.outlineVariant.withValues(alpha: 0.65))),
                ),
                child: Row(
                  children: [
                    Expanded(flex: 2, child: Text('ROUND', style: headerStyle)),
                    const SizedBox(width: 8),
                    Expanded(flex: 3, child: Text('PROFILE', style: headerStyle)),
                    const SizedBox(width: 8),
                    Expanded(flex: 2, child: Text('WORD REC.', style: headerStyle)),
                    const SizedBox(width: 8),
                    Expanded(flex: 2, child: Text('SPEED', style: headerStyle)),
                    const SizedBox(width: 8),
                    Expanded(flex: 2, child: Text('COMP.', style: headerStyle)),
                    const SizedBox(width: 8),
                    Expanded(flex: 3, child: Text('READING LEVEL', style: headerStyle)),
                  ],
                ),
              ),
            for (int i = 0; i < rounds.length; i++) ...[
              if (i > 0) Divider(height: 1, color: cs.outlineVariant.withValues(alpha: 0.45)),
              () {
                final x = rounds[i];
                final v = views[x.round]!;
                final unassessed = _noReadingFor(v);
                final session = sessions[x.round];
                final wrText = unassessed
                    ? '—'
                    : v.wordReadingAssumed
                        ? 'Not assessed'
                        : v.wordReadingPercent == null
                            ? '—'
                            : '${v.wordReadingPercent}%';
                final speedText = unassessed || v.wordsPerMinute == null
                    ? '—'
                    : '${v.wordsPerMinute!.toStringAsFixed(0)} WPM';
                final compText = unassessed
                    ? '—'
                    : v.comprehensionPercent == null
                        ? 'Blank'
                        : '${v.comprehensionPercent}%';
                final levelText = (!showValues && unassessed)
                    ? '—'
                    : (v.adjustedLevelLabel ?? '—');

                return Material(
                  color: i.isOdd ? cs.surfaceContainer.withValues(alpha: 0.3) : Colors.transparent,
                  child: InkWell(
                    onTap: () => onInspectRound(x.round),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                      child: wide
                          ? Row(
                              children: [
                                Expanded(
                                  flex: 2,
                                  child: Text(
                                    x.round.label,
                                    style: tt.bodyMedium?.copyWith(fontWeight: FontWeight.w700),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  flex: 3,
                                  child: Align(
                                    alignment: Alignment.centerLeft,
                                    child: _compactRoundChip(v, showValues: showValues),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Expanded(flex: 2, child: Text(wrText, style: tt.bodyMedium)),
                                const SizedBox(width: 8),
                                Expanded(flex: 2, child: Text(speedText, style: tt.bodyMedium)),
                                const SizedBox(width: 8),
                                Expanded(flex: 2, child: Text(compText, style: tt.bodyMedium)),
                                const SizedBox(width: 8),
                                Expanded(
                                  flex: 3,
                                  child: Row(
                                    children: [
                                      Expanded(
                                        child: Text(
                                          levelText,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
                                        ),
                                      ),
                                      if (session?.id != null)
                                        IconButton(
                                          tooltip: 'View session',
                                          icon: Icon(Icons.open_in_new_rounded, size: 17, color: cs.primary),
                                          onPressed: () => onOpenSession(session!.id!),
                                        ),
                                    ],
                                  ),
                                ),
                              ],
                            )
                          : Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Wrap(
                                  spacing: 8,
                                  runSpacing: 6,
                                  alignment: WrapAlignment.spaceBetween,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  children: [
                                    Text(
                                      x.round.label,
                                      style: tt.titleSmall?.copyWith(fontWeight: FontWeight.w800),
                                    ),
                                    _compactRoundChip(v, showValues: showValues),
                                  ],
                                ),
                                const SizedBox(height: 8),
                                Wrap(
                                  spacing: 12,
                                  runSpacing: 4,
                                  children: [
                                    Text('Word rec.: $wrText', style: tt.bodySmall),
                                    Text('Speed: $speedText', style: tt.bodySmall),
                                    Text('Comp.: $compText', style: tt.bodySmall),
                                    Text('Level: $levelText', style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant)),
                                  ],
                                ),
                              ],
                            ),
                    ),
                  ),
                );
              }(),
            ],
          ],
        );
      }),
    );
  }
}

/// Pick a section and inspect its class-wide Phil-IRI Outcome Matrix.
class LearnerResultsPickScreen extends StatefulWidget {
  const LearnerResultsPickScreen({super.key});

  @override
  State<LearnerResultsPickScreen> createState() => _LearnerResultsPickScreenState();
}

enum _ResultsSort {
  name('Name A–Z'),
  endResult('End Result'),
  gstScore('GST Score');

  final String label;
  const _ResultsSort(this.label);
}

/// Filter key for End Result chips: [all], [notAssessed], or a specific [PhilIriLevel].
class _EndResultFilter {
  final PhilIriLevel? level;
  final bool isNotAssessed;

  const _EndResultFilter._({this.level, this.isNotAssessed = false});

  static const all = _EndResultFilter._();
  static const notAssessed = _EndResultFilter._(isNotAssessed: true);
  factory _EndResultFilter.ofLevel(PhilIriLevel level) => _EndResultFilter._(level: level);

  String get label => isNotAssessed
      ? 'Not Assessed'
      : level == null
          ? 'All'
          : level!.label;

  @override
  bool operator ==(Object other) =>
      other is _EndResultFilter && other.level == level && other.isNotAssessed == isNotAssessed;

  @override
  int get hashCode => Object.hash(level, isNotAssessed);
}

class _ResultsWorkspaceData {
  final List<Section> allSections;
  final List<School> schools;
  final List<String> years;
  final String? activeYear;
  final List<Section> yearSections;
  final Map<int, int> learnerCounts;

  const _ResultsWorkspaceData({
    required this.allSections,
    required this.schools,
    required this.years,
    required this.activeYear,
    required this.yearSections,
    required this.learnerCounts,
  });
}

class _OutcomeRow {
  final Student student;
  final String displayName;
  final PhilIriLearnerResults results;
  final PhilIriGstResult? gst;
  final PhilIriRoundView? endView;
  final PhilIriLevel? endProfile;
  final int assessedRounds;
  final int totalRounds;
  final List<bool> roundAssessedFlags;

  const _OutcomeRow({
    required this.student,
    required this.displayName,
    required this.results,
    required this.gst,
    required this.endView,
    required this.endProfile,
    required this.assessedRounds,
    required this.totalRounds,
    required this.roundAssessedFlags,
  });

  bool get isAssessed => endProfile != null;
}

class _ResultsSectionData {
  final List<Student> learners;
  final List<_OutcomeRow> rows;
  final PhilIriValues? values;
  final bool showValues;

  const _ResultsSectionData({
    required this.learners,
    required this.rows,
    required this.values,
    required this.showValues,
  });
}

class _LearnerResultsPickScreenState extends State<LearnerResultsPickScreen> {
  static const List<int> _pageSizes = [12, 20, 50];

  // Remembered during the session so navigating back avoids re-picking.
  static String? _rememberedYear;
  static int? _rememberedSectionId;

  String? _year;
  int? _superadminSchoolId;
  int? _selectedSectionId;
  bool _browsingSections = false;

  String _search = '';
  _EndResultFilter _filter = _EndResultFilter.all;
  _ResultsSort _sort = _ResultsSort.name;
  bool _sortAscending = true;
  int _rowsPerPage = 20;
  int _page = 0;

  int _workspaceReload = 0;
  int _sectionReload = 0;
  int _sectionSelectionSeq = 0;
  bool _exporting = false;

  final TextEditingController _searchController = TextEditingController();

  @override
  void initState() {
    super.initState();
    _year = _rememberedYear;
    _selectedSectionId = _rememberedSectionId;
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  void _clearSearch() {
    _searchController.clear();
    _search = '';
    _page = 0;
  }

  void _selectSection(Section section) {
    _rememberedSectionId = section.id;
    setState(() {
      _selectedSectionId = section.id;
      _sectionSelectionSeq++;
      _browsingSections = false;
      _filter = _EndResultFilter.all;
      _page = 0;
      _clearSearch();
    });
  }

  void _selectSort(_ResultsSort sort) {
    setState(() {
      if (_sort == sort) {
        _sortAscending = !_sortAscending;
      } else {
        _sort = sort;
        _sortAscending = sort == _ResultsSort.name;
      }
      _page = 0;
    });
  }

  Future<void> _openReportCard(Student student, Section section) async {
    await Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => LearnerResultsScreen(student: student, section: section)),
    );
    if (mounted) setState(() => _sectionReload++);
  }

  Future<void> _exportExcel({
    required Section section,
    required String? schoolName,
    required List<_OutcomeRow> rowsToExport,
  }) async {
    if (_exporting) return;
    if (rowsToExport.isEmpty) {
      showNote(context, 'Nothing to export for the current filters.');
      return;
    }
    final tableExport = vmsOf(context).tableExport;
    final filters = <String>[
      'Grade ${section.gradeLevel} · ${section.sectionName}',
      if (_filter != _EndResultFilter.all) 'End Result: ${_filter.label}',
      if (_search.trim().isNotEmpty) 'Search: ${_search.trim()}',
      'Sort: ${_sort.label} (${_sortAscending ? 'ascending' : 'descending'})',
    ];
    final table = ExportTable(
      'Learner Results - Grade ${section.gradeLevel} ${section.sectionName}',
      school: schoolName,
      schoolYear: section.schoolYear,
      filters: filters,
      columns: const [
        ExportColumn('LRN'),
        ExportColumn('Learner Name'),
        ExportColumn('GST Score'),
        ExportColumn('GST %', kind: ExportColumnKind.number),
        ExportColumn('Assessed Rounds'),
        ExportColumn('End Result'),
        ExportColumn('Reading Grade Level'),
      ],
      rows: [
        for (final r in rowsToExport)
          [
            r.student.lrn,
            r.displayName,
            r.gst == null ? 'Not taken' : '${r.gst!.totalScore}/${r.gst!.maxScore}',
            r.gst?.wholePercent,
            '${r.assessedRounds}/${r.totalRounds}',
            r.endProfile?.label ?? 'Not Assessed',
            r.endProfile != null ? (r.endView?.adjustedLevelLabel ?? '') : '',
          ],
      ],
    );

    setState(() => _exporting = true);
    final path = await runAction(
      context,
      () async {
        final bytes = await tableExport.xlsx(table);
        final fileName = tableExport.fileName(table, 'xlsx');
        return saveBytesExport(fileName, bytes);
      },
      where: 'LearnerResultsPickScreen.exportExcel',
    );
    if (!mounted) return;
    setState(() => _exporting = false);
    if (path != null) await showSaved(context, path);
  }

  bool _matchesFilter(_OutcomeRow r) {
    if (_filter == _EndResultFilter.all) return true;
    if (_filter.isNotAssessed) return !r.isAssessed;
    return r.endProfile == _filter.level;
  }

  List<_OutcomeRow> _applyFilterAndSort(List<_OutcomeRow> allRows) {
    final filtered = [
      for (final r in allRows)
        if (_matchesFilter(r) &&
            matchesSearch(_search, [
              r.displayName,
              r.student.lrn,
              '${r.student.firstName} ${r.student.lastName}',
              r.endProfile?.label,
              r.endView?.adjustedLevelLabel,
            ]))
          r,
    ];
    filtered.sort(_compareRows);
    return filtered;
  }

  int _compareRows(_OutcomeRow a, _OutcomeRow b) {
    final nameCmp = a.displayName.toLowerCase().compareTo(b.displayName.toLowerCase());
    final int primary;
    switch (_sort) {
      case _ResultsSort.name:
        primary = nameCmp;
      case _ResultsSort.endResult:
        primary = _levelRank(a.endProfile).compareTo(_levelRank(b.endProfile));
      case _ResultsSort.gstScore:
        final aPct = a.gst?.wholePercent;
        final bPct = b.gst?.wholePercent;
        if (aPct == null && bPct == null) {
          primary = 0;
        } else if (aPct == null) {
          return 1; // Always keep "Not taken" at bottom
        } else if (bPct == null) {
          return -1;
        } else {
          final pctCmp = aPct.compareTo(bPct);
          primary = pctCmp != 0 ? pctCmp : a.gst!.totalScore.compareTo(b.gst!.totalScore);
        }
    }
    if (primary != 0) return _sortAscending ? primary : -primary;
    return nameCmp;
  }

  static int _levelRank(PhilIriLevel? level) => switch (level) {
        PhilIriLevel.nonReader => 0,
        PhilIriLevel.struggling => 1,
        PhilIriLevel.frustration => 2,
        PhilIriLevel.instructional => 3,
        PhilIriLevel.independent => 4,
        null => 5,
      };

  static int _compareSections(Section a, Section b) {
    final ga = int.tryParse(a.gradeLevel) ?? 99;
    final gb = int.tryParse(b.gradeLevel) ?? 99;
    if (ga != gb) return ga.compareTo(gb);
    return a.sectionName.toLowerCase().compareTo(b.sectionName.toLowerCase());
  }

  static String _learnerFullName(Student s) {
    final middle = s.middleName?.trim();
    final middlePart = (middle == null || middle.isEmpty) ? '' : ' $middle';
    return '${s.lastName}, ${s.firstName}$middlePart';
  }

  static String _schoolEyebrow(School school) {
    final path = schoolHierarchyPath(school);
    final parts = [
      if (path.isNotEmpty) path,
      if (school.schoolName.trim().isNotEmpty) school.schoolName.trim(),
    ];
    return parts.join(' › ').toUpperCase();
  }

  @override
  Widget build(BuildContext context) {
    final me = vmsOf(context).auth.currentUser;
    final superadmin = me != null && isSuperadmin(me);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Learner results'),
        actions: [
          IconButton(
            tooltip: 'Refresh',
            icon: const Icon(Icons.refresh_rounded),
            onPressed: () => setState(() {
              _workspaceReload++;
              _sectionReload++;
            }),
          ),
        ],
      ),
      body: PageBody(
        maxWidth: 1240,
        children: [
          LoadView<_ResultsWorkspaceData>(
            where: 'LearnerResultsPick',
            reloadKey: '$_year-$_workspaceReload',
            loadingLabel: 'Loading Grade 4–10 sections…',
            load: (vms) async {
              final allSections = (await vms.section.localSections()).where(philIriGrade).toList();
              List<School> schools = const [];
              try {
                schools = await vms.school.localSchools();
              } catch (_) {}

              final years = allSections.map((s) => s.schoolYear).toSet().toList()
                ..sort((a, b) => b.compareTo(a));
              final activeYear = (_year != null && years.contains(_year))
                  ? _year
                  : (years.isEmpty ? null : years.first);

              final yearSections = [
                for (final s in allSections)
                  if (activeYear == null || s.schoolYear == activeYear) s,
              ]..sort(_compareSections);

              final learnerCounts = <int, int>{};
              for (final s in yearSections) {
                final sid = s.id;
                if (sid == null) continue;
                final students = await vms.student.localStudents(sid);
                learnerCounts[sid] = students.length;
              }

              return _ResultsWorkspaceData(
                allSections: allSections,
                schools: schools,
                years: years,
                activeYear: activeYear,
                yearSections: yearSections,
                learnerCounts: learnerCounts,
              );
            },
            builder: (context, data, _) {
              final schoolById = {
                for (final s in data.schools)
                  if (s.id != null) s.id!: s,
              };

              final scopedSections = [
                for (final s in data.yearSections)
                  if (!superadmin || _superadminSchoolId == null || s.schoolId == _superadminSchoolId) s,
              ];

              // Smart default: auto-select remembered or first Grade 4–10 section.
              Section? selectedSection;
              if (_selectedSectionId != null) {
                selectedSection = scopedSections.where((s) => s.id == _selectedSectionId).firstOrNull;
              }
              if (selectedSection == null && scopedSections.isNotEmpty && !_browsingSections) {
                selectedSection = scopedSections.first;
              }

              final activeSchoolId = selectedSection?.schoolId ??
                  me?.schoolId ??
                  _superadminSchoolId ??
                  (scopedSections.map((s) => s.schoolId).toSet().length == 1
                      ? scopedSections.first.schoolId
                      : null);
              final activeSchool = activeSchoolId == null ? null : schoolById[activeSchoolId];
              final hierarchy = activeSchool != null
                  ? _schoolEyebrow(activeSchool)
                  : data.schools.isEmpty
                      ? 'PHIL-IRI ENGLISH · GRADES 4–10'
                      : '${data.schools.length} ${data.schools.length == 1 ? 'SCHOOL' : 'SCHOOLS'} ON THIS DEVICE';

              final multiSchool = data.yearSections.map((s) => s.schoolId).toSet().length > 1;
              final schoolNames = multiSchool
                  ? {
                      for (final s in data.schools)
                        if (s.id != null) s.id!: s.schoolName,
                    }
                  : null;

              if (data.allSections.isEmpty) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _ResultsHeader(
                      eyebrow: hierarchy,
                      years: const [],
                      activeYear: null,
                      onYearChanged: null,
                      superadmin: false,
                      schools: const [],
                      selectedSchoolId: null,
                      onSchoolChanged: null,
                      exporting: false,
                      onExportExcel: null,
                    ),
                    const SizedBox(height: 16),
                    const EmptyNote(
                      'No Grade 4–10 sections are on this device yet. Download the latest data or enroll a section first.',
                      icon: Icons.class_outlined,
                    ),
                  ],
                );
              }

              if (selectedSection == null) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _ResultsHeader(
                      eyebrow: hierarchy,
                      years: data.years,
                      activeYear: data.activeYear,
                      onYearChanged: (y) {
                        _rememberedYear = y;
                        setState(() {
                          _year = y;
                          _selectedSectionId = null;
                          _browsingSections = false;
                          _page = 0;
                        });
                      },
                      superadmin: superadmin && data.schools.length > 1,
                      schools: data.schools,
                      selectedSchoolId: _superadminSchoolId,
                      onSchoolChanged: (id) => setState(() {
                        _superadminSchoolId = id;
                        _selectedSectionId = null;
                        _browsingSections = false;
                        _page = 0;
                      }),
                      exporting: false,
                      onExportExcel: null,
                    ),
                    const SizedBox(height: 16),
                    _ResultsQuickPickGrid(
                      sections: scopedSections,
                      schoolNames: schoolNames,
                      learnerCounts: data.learnerCounts,
                      onPick: _selectSection,
                    ),
                  ],
                );
              }

              final currentSection = selectedSection;

              return LoadView<_ResultsSectionData>(
                where: 'LearnerResultsSection',
                reloadKey: '${currentSection.id}-${currentSection.schoolYear}-$_sectionSelectionSeq-$_sectionReload',
                loadingLabel: 'Loading outcome matrix…',
                load: (vms) async {
                  final learners = await vms.student.localStudents(currentSection.id!);
                  final rows = <_OutcomeRow>[];
                  PhilIriValues? values;
                  bool showValues = false;
                  for (final s in learners) {
                    final r = await vms.philIri.learnerResults(
                      studentId: s.id!,
                      sectionId: currentSection.id!,
                      schoolYear: currentSection.schoolYear,
                    );
                    values ??= r.values;
                    if (r.showValues) showValues = true;
                    final end = r.endView();
                    final endProfile = (end == null || end.notAssessed || end.notAssessedThisRound)
                        ? null
                        : end.profile;
                    final roundFlags = [
                      for (final x in r.rounds)
                        () {
                          final v = r.view(x.round);
                          return !v.notAssessed && !v.notAssessedThisRound;
                        }(),
                    ];
                    rows.add(_OutcomeRow(
                      student: s,
                      displayName: _learnerFullName(s),
                      results: r,
                      gst: r.gst,
                      endView: end,
                      endProfile: endProfile,
                      assessedRounds: roundFlags.where((f) => f).length,
                      totalRounds: r.rounds.length,
                      roundAssessedFlags: roundFlags,
                    ));
                  }
                  return _ResultsSectionData(
                    learners: learners,
                    rows: rows,
                    values: values,
                    showValues: showValues,
                  );
                },
                builder: (context, sectionData, _) {
                  final filtered = _applyFilterAndSort(sectionData.rows);
                  final totalFiltered = filtered.length;
                  final totalPages = totalFiltered == 0 ? 1 : ((totalFiltered - 1) ~/ _rowsPerPage) + 1;
                  final safePage = _page.clamp(0, totalPages - 1);
                  final startIndex = safePage * _rowsPerPage;
                  final endIndex = (startIndex + _rowsPerPage).clamp(0, totalFiltered);
                  final pageRows = totalFiltered == 0
                      ? const <_OutcomeRow>[]
                      : filtered.sublist(startIndex, endIndex);

                  // Dynamic counts keyed by _EndResultFilter (uses PhilIriLevel.values).
                  final filterCounts = <_EndResultFilter, int>{
                    _EndResultFilter.all: sectionData.rows.length,
                    for (final level in PhilIriLevel.values)
                      _EndResultFilter.ofLevel(level):
                          sectionData.rows.where((r) => r.endProfile == level).length,
                    _EndResultFilter.notAssessed:
                        sectionData.rows.where((r) => !r.isAssessed).length,
                  };

                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _ResultsHeader(
                        eyebrow: hierarchy,
                        valuesLabel: sectionData.showValues && sectionData.values != null
                            ? philIriValuesLabel(sectionData.values!)
                            : null,
                        years: data.years,
                        activeYear: data.activeYear,
                        onYearChanged: (y) {
                          _rememberedYear = y;
                          setState(() {
                            _year = y;
                            _selectedSectionId = null;
                            _browsingSections = false;
                            _filter = _EndResultFilter.all;
                            _page = 0;
                            _clearSearch();
                          });
                        },
                        superadmin: superadmin && data.schools.length > 1,
                        schools: data.schools,
                        selectedSchoolId: _superadminSchoolId,
                        onSchoolChanged: (id) => setState(() {
                          _superadminSchoolId = id;
                          _selectedSectionId = null;
                          _browsingSections = false;
                          _filter = _EndResultFilter.all;
                          _page = 0;
                          _clearSearch();
                        }),
                        exporting: _exporting,
                        onExportExcel: sectionData.rows.isEmpty
                            ? null
                            : () => _exportExcel(
                                  section: currentSection,
                                  schoolName: activeSchool?.schoolName,
                                  rowsToExport: filtered,
                                ),
                      ),
                      const SizedBox(height: 16),
                      () {
                        final colors = Theme.of(context).colorScheme;
                        final total = sectionData.rows.length;
                        final assessed = sectionData.rows.where((r) => r.isAssessed).length;
                        final gstTaken = sectionData.rows.where((r) => r.gst != null).length;
                        final indCount = filterCounts[_EndResultFilter.ofLevel(PhilIriLevel.independent)] ?? 0;
                        final instCount = filterCounts[_EndResultFilter.ofLevel(PhilIriLevel.instructional)] ?? 0;
                        final frustCount = filterCounts[_EndResultFilter.ofLevel(PhilIriLevel.frustration)] ?? 0;
                        final struggCount = filterCounts[_EndResultFilter.ofLevel(PhilIriLevel.struggling)] ?? 0;
                        final nonReaderCount = filterCounts[_EndResultFilter.ofLevel(PhilIriLevel.nonReader)] ?? 0;
                        final needsSupport = frustCount + struggCount + nonReaderCount;
                        final notAssessed = filterCounts[_EndResultFilter.notAssessed] ?? 0;
                        final pct = total == 0 ? 0 : ((assessed / total) * 100).round();

                        return BasaDistributionSummaryCard(
                          heroValue: '$assessed/$total',
                          badgeLabel: '$pct% assessed',
                          badgeTone: pct == 100 && total > 0 ? StatusTone.good : StatusTone.neutral,
                          badgeIcon: pct == 100 && total > 0
                              ? Icons.check_circle_outline_rounded
                              : Icons.how_to_reg_outlined,
                          stats: [
                            BasaDistributionStat(value: '$total', label: 'Total Learners'),
                            BasaDistributionStat(value: '$gstTaken', label: 'GST Taken'),
                          ],
                          footnote: '$indCount independent · $instCount instructional · $needsSupport need support',
                          distributionTitle: 'SECTION END RESULT DISTRIBUTION',
                          calloutText: needsSupport > 0 ? '$needsSupport need support' : null,
                          calloutColor: colors.error,
                          totalCount: total,
                          segments: [
                            BasaDistributionSegment(
                              label: 'Independent',
                              count: indCount,
                              color: colors.tertiary,
                              selected: _filter == _EndResultFilter.ofLevel(PhilIriLevel.independent),
                              onTap: () => setState(() {
                                _filter = _EndResultFilter.ofLevel(PhilIriLevel.independent);
                                _page = 0;
                              }),
                            ),
                            BasaDistributionSegment(
                              label: 'Instructional',
                              count: instCount,
                              color: colors.secondary,
                              selected: _filter == _EndResultFilter.ofLevel(PhilIriLevel.instructional),
                              onTap: () => setState(() {
                                _filter = _EndResultFilter.ofLevel(PhilIriLevel.instructional);
                                _page = 0;
                              }),
                            ),
                            BasaDistributionSegment(
                              label: 'Frustration',
                              count: frustCount,
                              color: colors.error,
                              emphasisColor: frustCount > 0 ? colors.error : null,
                              selected: _filter == _EndResultFilter.ofLevel(PhilIriLevel.frustration),
                              onTap: () => setState(() {
                                _filter = _EndResultFilter.ofLevel(PhilIriLevel.frustration);
                                _page = 0;
                              }),
                              showZero: false,
                            ),
                            BasaDistributionSegment(
                              label: 'Struggling',
                              count: struggCount,
                              color: colors.error,
                              emphasisColor: struggCount > 0 ? colors.error : null,
                              selected: _filter == _EndResultFilter.ofLevel(PhilIriLevel.struggling),
                              onTap: () => setState(() {
                                _filter = _EndResultFilter.ofLevel(PhilIriLevel.struggling);
                                _page = 0;
                              }),
                              showZero: false,
                            ),
                            BasaDistributionSegment(
                              label: 'Non-Reader',
                              count: nonReaderCount,
                              color: colors.error,
                              emphasisColor: nonReaderCount > 0 ? colors.error : null,
                              selected: _filter == _EndResultFilter.ofLevel(PhilIriLevel.nonReader),
                              onTap: () => setState(() {
                                _filter = _EndResultFilter.ofLevel(PhilIriLevel.nonReader);
                                _page = 0;
                              }),
                              showZero: false,
                            ),
                            BasaDistributionSegment(
                              label: 'Not Assessed',
                              count: notAssessed,
                              color: colors.outline,
                              barColor: colors.surfaceContainerHighest,
                              selected: _filter == _EndResultFilter.notAssessed,
                              onTap: () => setState(() {
                                _filter = _EndResultFilter.notAssessed;
                                _page = 0;
                              }),
                              showZero: false,
                            ),
                          ],
                        );
                      }(),
                      const SizedBox(height: 16),
                      _OutcomeToolbar(
                        sections: scopedSections,
                        selectedSection: currentSection,
                        schoolNames: schoolNames,
                        learnerCounts: data.learnerCounts,
                        onSectionSelected: _selectSection,
                        onBrowseAll: scopedSections.length > 1
                            ? () => setState(() => _browsingSections = true)
                            : null,
                        searchController: _searchController,
                        searchQuery: _search,
                        onSearchChanged: (v) => setState(() {
                          _search = v;
                          _page = 0;
                        }),
                        onClearSearch: () => setState(_clearSearch),
                        sort: _sort,
                        sortAscending: _sortAscending,
                        onSortSelected: _selectSort,
                        onToggleDirection: () => setState(() {
                          _sortAscending = !_sortAscending;
                          _page = 0;
                        }),
                        activeFilter: _filter,
                        filterCounts: filterCounts,
                        onFilterChanged: (f) => setState(() {
                          _filter = f;
                          _page = 0;
                        }),
                      ),
                      const SizedBox(height: 16),
                      AnimatedSwitcher(
                        duration: const Duration(milliseconds: 220),
                        switchInCurve: Curves.easeOutCubic,
                        switchOutCurve: Curves.easeInCubic,
                        child: sectionData.learners.isEmpty
                            ? const EmptyNote(
                                'No learners in this section on this device.',
                                key: ValueKey('no-learners'),
                                icon: Icons.person_search_outlined,
                              )
                            : pageRows.isEmpty
                                ? _ResultsEmptyFilterState(
                                    key: const ValueKey('no-match'),
                                    onReset: () => setState(() {
                                      _filter = _EndResultFilter.all;
                                      _clearSearch();
                                    }),
                                  )
                                : _OutcomeMatrixSurface(
                                    key: ValueKey(
                                      'matrix-${currentSection.id}-${_filter.label}-${_sort.name}-$_sortAscending-$safePage-$_rowsPerPage',
                                    ),
                                    rows: pageRows,
                                    sort: _sort,
                                    sortAscending: _sortAscending,
                                    onSortHeader: _selectSort,
                                    onOpenRow: (r) => _openReportCard(r.student, currentSection),
                                    totalFiltered: totalFiltered,
                                    totalInSection: sectionData.rows.length,
                                    startIndex: startIndex,
                                    endIndex: endIndex,
                                    page: safePage,
                                    totalPages: totalPages,
                                    rowsPerPage: _rowsPerPage,
                                    pageSizes: _pageSizes,
                                    onRowsPerPageChanged: (n) => setState(() {
                                      _rowsPerPage = n;
                                      _page = 0;
                                    }),
                                    onPrevious: safePage > 0 ? () => setState(() => _page = safePage - 1) : null,
                                    onNext: safePage + 1 < totalPages ? () => setState(() => _page = safePage + 1) : null,
                                  ),
                      ),
                    ],
                  );
                },
              );
            },
          ),
        ],
      ),
    );
  }
}

class _ResultsHeader extends StatelessWidget {
  final String eyebrow;
  final String? valuesLabel;
  final List<String> years;
  final String? activeYear;
  final ValueChanged<String>? onYearChanged;
  final bool superadmin;
  final List<School> schools;
  final int? selectedSchoolId;
  final ValueChanged<int?>? onSchoolChanged;
  final bool exporting;
  final VoidCallback? onExportExcel;

  const _ResultsHeader({
    required this.eyebrow,
    this.valuesLabel,
    required this.years,
    required this.activeYear,
    required this.onYearChanged,
    required this.superadmin,
    required this.schools,
    required this.selectedSchoolId,
    required this.onSchoolChanged,
    required this.exporting,
    required this.onExportExcel,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;

    return LayoutBuilder(builder: (context, constraints) {
      final compact = constraints.maxWidth < 760;

      final titleBlock = Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            eyebrow,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: tt.labelSmall?.copyWith(
              color: cs.primary,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.7,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            'Learner results',
            style: (compact ? tt.headlineSmall : tt.headlineMedium)?.copyWith(
              fontWeight: FontWeight.w800,
              letterSpacing: -0.4,
            ),
          ),
          const SizedBox(height: 4),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                'Class-wide Phil-IRI standing across Grades 4–10',
                style: tt.bodyMedium?.copyWith(color: cs.onSurfaceVariant),
              ),
              if (valuesLabel != null)
                StatusChip(
                  valuesLabel!,
                  icon: Icons.tune_rounded,
                  shrink: true,
                ),
            ],
          ),
        ],
      );

      final controls = Wrap(
        spacing: 8,
        runSpacing: 8,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          if (superadmin && schools.length > 1 && onSchoolChanged != null)
            _CompactHeaderDropdown<int?>(
              icon: Icons.school_outlined,
              label: selectedSchoolId == null
                  ? 'All schools'
                  : (schools.where((s) => s.id == selectedSchoolId).firstOrNull?.schoolName ?? 'School'),
              items: [
                const _MenuChoice<int?>(value: null, label: 'All schools'),
                for (final s in schools)
                  if (s.id != null) _MenuChoice<int?>(value: s.id, label: s.schoolName),
              ],
              onSelected: onSchoolChanged!,
            ),
          if (years.isNotEmpty && activeYear != null && onYearChanged != null)
            _CompactHeaderDropdown<String>(
              icon: Icons.calendar_today_outlined,
              label: 'SY $activeYear',
              items: [for (final y in years) _MenuChoice<String>(value: y, label: 'SY $y')],
              onSelected: onYearChanged!,
            ),
          FilledButton.icon(
            onPressed: exporting ? null : onExportExcel,
            icon: exporting
                ? SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2, color: cs.onPrimary),
                  )
                : const Icon(Icons.table_view_outlined, size: 18),
            label: Text(exporting ? 'Exporting…' : 'Export to Excel'),
          ),
        ],
      );

      if (compact) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            titleBlock,
            const SizedBox(height: 12),
            controls,
          ],
        );
      }

      return Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Expanded(child: titleBlock),
          const SizedBox(width: 16),
          controls,
        ],
      );
    });
  }
}

class _MenuChoice<T> {
  final T value;
  final String label;
  const _MenuChoice({required this.value, required this.label});
}

class _CompactHeaderDropdown<T> extends StatelessWidget {
  final IconData icon;
  final String label;
  final List<_MenuChoice<T>> items;
  final ValueChanged<T> onSelected;

  const _CompactHeaderDropdown({
    required this.icon,
    required this.label,
    required this.items,
    required this.onSelected,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    return MenuAnchor(
      menuChildren: [
        for (final item in items)
          MenuItemButton(
            onPressed: () => onSelected(item.value),
            child: Text(item.label),
          ),
      ],
      builder: (context, controller, _) => OutlinedButton(
        onPressed: () => controller.isOpen ? controller.close() : controller.open(),
        style: OutlinedButton.styleFrom(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          minimumSize: const Size(0, 40),
          side: BorderSide(color: cs.outlineVariant),
          backgroundColor: cs.surfaceContainerLow,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 16, color: cs.primary),
            const SizedBox(width: 8),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 180),
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: tt.labelLarge?.copyWith(color: cs.onSurface),
              ),
            ),
            const SizedBox(width: 4),
            Icon(Icons.keyboard_arrow_down_rounded, size: 18, color: cs.onSurfaceVariant),
          ],
        ),
      ),
    );
  }
}

class _ResultsQuickPickGrid extends StatelessWidget {
  final List<Section> sections;
  final Map<int, String>? schoolNames;
  final Map<int, int> learnerCounts;
  final ValueChanged<Section> onPick;

  const _ResultsQuickPickGrid({
    required this.sections,
    required this.schoolNames,
    required this.learnerCounts,
    required this.onPick,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;

    if (sections.isEmpty) {
      return const EmptyNote(
        'No Grade 4–10 sections match the selected school year.',
        icon: Icons.class_outlined,
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Icon(Icons.class_outlined, size: 18, color: cs.primary),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                'Choose a Grade 4–10 section',
                style: tt.titleMedium?.copyWith(fontWeight: FontWeight.w700),
              ),
            ),
            StatusChip('${sections.length} ${sections.length == 1 ? 'section' : 'sections'}', shrink: true),
          ],
        ),
        const SizedBox(height: 12),
        LayoutBuilder(builder: (context, c) {
          final columns = c.maxWidth >= 960
              ? 3
              : c.maxWidth >= 600
                  ? 2
                  : 1;
          const gap = 12.0;
          final tileWidth = (c.maxWidth - gap * (columns - 1)) / columns;
          return Wrap(
            spacing: gap,
            runSpacing: gap,
            children: [
              for (final s in sections)
                SizedBox(
                  width: tileWidth,
                  child: Material(
                    color: cs.surfaceContainerLow,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                      side: BorderSide(color: cs.outlineVariant.withValues(alpha: 0.7)),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(
                      onTap: () => onPick(s),
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Row(
                          children: [
                            Container(
                              width: 42,
                              height: 42,
                              decoration: BoxDecoration(
                                color: cs.primaryContainer,
                                borderRadius: BorderRadius.circular(10),
                              ),
                              alignment: Alignment.center,
                              child: Text(
                                'G${s.gradeLevel}',
                                style: tt.titleSmall?.copyWith(
                                  color: cs.onPrimaryContainer,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'Grade ${s.gradeLevel} · ${s.sectionName}',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: tt.titleSmall?.copyWith(fontWeight: FontWeight.w700),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    [
                                      '${learnerCounts[s.id] ?? 0} learners',
                                      s.schoolYear,
                                      if (schoolNames != null && schoolNames![s.schoolId] != null)
                                        schoolNames![s.schoolId]!,
                                    ].join(' · '),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
                                  ),
                                ],
                              ),
                            ),
                            Icon(Icons.arrow_forward_rounded, size: 18, color: cs.primary),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          );
        }),
      ],
    );
  }
}

class _OutcomeToolbar extends StatelessWidget {
  final List<Section> sections;
  final Section selectedSection;
  final Map<int, String>? schoolNames;
  final Map<int, int> learnerCounts;
  final ValueChanged<Section> onSectionSelected;
  final VoidCallback? onBrowseAll;
  final TextEditingController searchController;
  final String searchQuery;
  final ValueChanged<String> onSearchChanged;
  final VoidCallback onClearSearch;
  final _ResultsSort sort;
  final bool sortAscending;
  final ValueChanged<_ResultsSort> onSortSelected;
  final VoidCallback onToggleDirection;
  final _EndResultFilter activeFilter;
  final Map<_EndResultFilter, int> filterCounts;
  final ValueChanged<_EndResultFilter> onFilterChanged;

  const _OutcomeToolbar({
    required this.sections,
    required this.selectedSection,
    required this.schoolNames,
    required this.learnerCounts,
    required this.onSectionSelected,
    required this.onBrowseAll,
    required this.searchController,
    required this.searchQuery,
    required this.onSearchChanged,
    required this.onClearSearch,
    required this.sort,
    required this.sortAscending,
    required this.onSortSelected,
    required this.onToggleDirection,
    required this.activeFilter,
    required this.filterCounts,
    required this.onFilterChanged,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;

    final sectionSelector = MenuAnchor(
      menuChildren: [
        for (final s in sections)
          MenuItemButton(
            leadingIcon: Icon(
              s.id == selectedSection.id ? Icons.check_rounded : Icons.class_outlined,
              size: 18,
              color: s.id == selectedSection.id ? cs.primary : cs.onSurfaceVariant,
            ),
            trailingIcon: Text(
              '${learnerCounts[s.id] ?? 0}',
              style: tt.labelSmall?.copyWith(color: cs.onSurfaceVariant),
            ),
            onPressed: () => onSectionSelected(s),
            child: Text(sectionLabel(s, schoolNames)),
          ),
        if (onBrowseAll != null) ...[
          const Divider(height: 8),
          MenuItemButton(
            leadingIcon: Icon(Icons.grid_view_rounded, size: 18, color: cs.primary),
            onPressed: onBrowseAll,
            child: const Text('Browse all sections…'),
          ),
        ],
      ],
      builder: (context, controller, _) => InkWell(
        onTap: () => controller.isOpen ? controller.close() : controller.open(),
        borderRadius: BorderRadius.circular(12),
        child: InputDecorator(
          decoration: InputDecoration(
            labelText: 'Section',
            prefixIcon: Icon(Icons.class_outlined, color: cs.primary, size: 20),
            suffixIcon: Icon(Icons.keyboard_arrow_down_rounded, color: cs.onSurfaceVariant),
            isDense: true,
            filled: true,
            fillColor: cs.surface,
            contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: BorderSide(color: cs.outlineVariant),
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: BorderSide(color: cs.outlineVariant),
            ),
          ),
          child: Text(
            sectionLabel(selectedSection, schoolNames),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: tt.bodyMedium?.copyWith(fontWeight: FontWeight.w600),
          ),
        ),
      ),
    );

    final searchBox = TextField(
      controller: searchController,
      onChanged: onSearchChanged,
      decoration: InputDecoration(
        hintText: 'Search name or LRN',
        prefixIcon: const Icon(Icons.search_rounded, size: 20),
        suffixIcon: searchQuery.isEmpty
            ? null
            : IconButton(
                tooltip: 'Clear search',
                icon: const Icon(Icons.close_rounded, size: 18),
                onPressed: onClearSearch,
              ),
        isDense: true,
        filled: true,
        fillColor: cs.surface,
        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: cs.outlineVariant),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: cs.outlineVariant),
        ),
      ),
    );

    final sortControl = Wrap(
      spacing: 6,
      runSpacing: 6,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        MenuAnchor(
          menuChildren: [
            for (final option in _ResultsSort.values)
              MenuItemButton(
                leadingIcon: Icon(
                  sort == option ? Icons.check_rounded : Icons.sort_rounded,
                  size: 18,
                  color: sort == option ? cs.primary : cs.onSurfaceVariant,
                ),
                onPressed: () => onSortSelected(option),
                child: Text(option.label),
              ),
          ],
          builder: (context, controller, _) => OutlinedButton.icon(
            onPressed: () => controller.isOpen ? controller.close() : controller.open(),
            style: OutlinedButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
              minimumSize: const Size(0, 44),
              side: BorderSide(color: cs.outlineVariant),
              backgroundColor: cs.surface,
            ),
            icon: Icon(Icons.swap_vert_rounded, size: 18, color: cs.primary),
            label: Text('Sort: ${sort.label}'),
          ),
        ),
        const SizedBox(width: 6),
        IconButton.outlined(
          tooltip: sortAscending ? 'Ascending order (tap to reverse)' : 'Descending order (tap to reverse)',
          onPressed: onToggleDirection,
          style: IconButton.styleFrom(
            minimumSize: const Size(42, 42),
            side: BorderSide(color: cs.outlineVariant),
            backgroundColor: cs.surface,
          ),
          icon: Icon(
            sortAscending ? Icons.arrow_upward_rounded : Icons.arrow_downward_rounded,
            size: 18,
          ),
        ),
      ],
    );

    final allFilters = <_EndResultFilter>[
      _EndResultFilter.all,
      for (final level in PhilIriLevel.values) _EndResultFilter.ofLevel(level),
      _EndResultFilter.notAssessed,
    ];

    return Material(
      color: cs.surfaceContainerLow,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: cs.outlineVariant.withValues(alpha: 0.7)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            LayoutBuilder(builder: (context, c) {
              if (c.maxWidth < 760) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    sectionSelector,
                    const SizedBox(height: 10),
                    searchBox,
                    const SizedBox(height: 10),
                    Align(alignment: Alignment.centerLeft, child: sortControl),
                  ],
                );
              }
              return Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Expanded(flex: 4, child: sectionSelector),
                  const SizedBox(width: 12),
                  Expanded(flex: 4, child: searchBox),
                  const SizedBox(width: 12),
                  sortControl,
                ],
              );
            }),
            const SizedBox(height: 12),
            Divider(height: 1, color: cs.outlineVariant.withValues(alpha: 0.5)),
            const SizedBox(height: 10),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  for (final f in allFilters) ...[
                    _EndResultFilterChip(
                      filter: f,
                      count: filterCounts[f] ?? 0,
                      selected: activeFilter == f,
                      onTap: () => onFilterChanged(f),
                    ),
                    const SizedBox(width: 8),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _EndResultFilterChip extends StatelessWidget {
  final _EndResultFilter filter;
  final int count;
  final bool selected;
  final VoidCallback onTap;

  const _EndResultFilterChip({
    required this.filter,
    required this.count,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final tone = filter.level != null ? philIriLevelTone(filter.level) : null;
    final dotColor = switch (tone) {
      StatusTone.good => cs.primary,
      StatusTone.warn => cs.tertiary,
      StatusTone.bad => cs.error,
      StatusTone.neutral || null => cs.onSurfaceVariant,
    };

    return FilterChip(
      selected: selected,
      showCheckmark: false,
      onSelected: (_) => onTap(),
      labelPadding: const EdgeInsets.symmetric(horizontal: 4),
      avatar: filter == _EndResultFilter.all
          ? null
          : Container(
              width: 8,
              height: 8,
              decoration: BoxDecoration(
                color: selected ? cs.onSecondaryContainer : dotColor,
                shape: BoxShape.circle,
              ),
            ),
      label: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            filter.label,
            style: tt.labelMedium?.copyWith(
              fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
              color: selected ? cs.onSecondaryContainer : cs.onSurface,
            ),
          ),
          const SizedBox(width: 6),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
            decoration: BoxDecoration(
              color: selected
                  ? cs.onSecondaryContainer.withValues(alpha: 0.14)
                  : cs.surfaceContainerHighest,
              borderRadius: BorderRadius.circular(999),
            ),
            child: Text(
              '$count',
              style: tt.labelSmall?.copyWith(
                fontWeight: FontWeight.w700,
                color: selected ? cs.onSecondaryContainer : cs.onSurfaceVariant,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _OutcomeMatrixSurface extends StatelessWidget {
  final List<_OutcomeRow> rows;
  final _ResultsSort sort;
  final bool sortAscending;
  final ValueChanged<_ResultsSort> onSortHeader;
  final ValueChanged<_OutcomeRow> onOpenRow;
  final int totalFiltered;
  final int totalInSection;
  final int startIndex;
  final int endIndex;
  final int page;
  final int totalPages;
  final int rowsPerPage;
  final List<int> pageSizes;
  final ValueChanged<int> onRowsPerPageChanged;
  final VoidCallback? onPrevious;
  final VoidCallback? onNext;

  const _OutcomeMatrixSurface({
    super.key,
    required this.rows,
    required this.sort,
    required this.sortAscending,
    required this.onSortHeader,
    required this.onOpenRow,
    required this.totalFiltered,
    required this.totalInSection,
    required this.startIndex,
    required this.endIndex,
    required this.page,
    required this.totalPages,
    required this.rowsPerPage,
    required this.pageSizes,
    required this.onRowsPerPageChanged,
    required this.onPrevious,
    required this.onNext,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;

    return Material(
      color: cs.surfaceContainerLow,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: cs.outlineVariant.withValues(alpha: 0.7)),
      ),
      clipBehavior: Clip.antiAlias,
      child: LayoutBuilder(builder: (context, c) {
        final wide = c.maxWidth >= 820;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (wide)
              _MatrixHeaderRow(
                sort: sort,
                sortAscending: sortAscending,
                onSort: onSortHeader,
              )
            else
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                decoration: BoxDecoration(
                  color: cs.surfaceContainer,
                  border: Border(bottom: BorderSide(color: cs.outlineVariant.withValues(alpha: 0.6))),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Class outcome matrix',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: tt.titleSmall?.copyWith(fontWeight: FontWeight.w700),
                      ),
                    ),
                    const SizedBox(width: 8),
                    StatusChip(
                      totalFiltered == totalInSection
                          ? '$totalInSection learners'
                          : '$totalFiltered of $totalInSection',
                      shrink: true,
                    ),
                  ],
                ),
              ),
            for (int i = 0; i < rows.length; i++) ...[
              if (i > 0) Divider(height: 1, color: cs.outlineVariant.withValues(alpha: 0.45)),
              if (wide)
                _DesktopOutcomeRow(
                  row: rows[i],
                  striped: i.isOdd,
                  onTap: () => onOpenRow(rows[i]),
                )
              else
                _PhoneOutcomeTile(
                  row: rows[i],
                  onTap: () => onOpenRow(rows[i]),
                ),
            ],
            Divider(height: 1, color: cs.outlineVariant.withValues(alpha: 0.65)),
            _MatrixPaginationBar(
              startIndex: startIndex,
              endIndex: endIndex,
              totalFiltered: totalFiltered,
              page: page,
              totalPages: totalPages,
              rowsPerPage: rowsPerPage,
              pageSizes: pageSizes,
              onRowsPerPageChanged: onRowsPerPageChanged,
              onPrevious: onPrevious,
              onNext: onNext,
            ),
          ],
        );
      }),
    );
  }
}

class _MatrixHeaderRow extends StatelessWidget {
  final _ResultsSort sort;
  final bool sortAscending;
  final ValueChanged<_ResultsSort> onSort;

  const _MatrixHeaderRow({
    required this.sort,
    required this.sortAscending,
    required this.onSort,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final labelStyle = tt.labelSmall?.copyWith(
      color: cs.onSurfaceVariant,
      fontWeight: FontWeight.w700,
      letterSpacing: 0.6,
    );

    Widget sortableHeader(String title, _ResultsSort column) {
      final active = sort == column;
      return InkWell(
        onTap: () => onSort(column),
        borderRadius: BorderRadius.circular(6),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 2),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: labelStyle?.copyWith(color: active ? cs.primary : cs.onSurfaceVariant),
                ),
              ),
              const SizedBox(width: 4),
              Icon(
                active
                    ? (sortAscending ? Icons.arrow_upward_rounded : Icons.arrow_downward_rounded)
                    : Icons.unfold_more_rounded,
                size: 14,
                color: active ? cs.primary : cs.onSurfaceVariant.withValues(alpha: 0.7),
              ),
            ],
          ),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      decoration: BoxDecoration(
        color: cs.surfaceContainer,
        border: Border(bottom: BorderSide(color: cs.outlineVariant.withValues(alpha: 0.65))),
      ),
      child: Row(
        children: [
          Expanded(flex: 4, child: sortableHeader('LEARNER & LRN', _ResultsSort.name)),
          const SizedBox(width: 12),
          Expanded(flex: 2, child: sortableHeader('GST SCORE', _ResultsSort.gstScore)),
          const SizedBox(width: 12),
          Expanded(flex: 2, child: Text('ASSESSED ROUNDS', style: labelStyle)),
          const SizedBox(width: 12),
          Expanded(flex: 3, child: sortableHeader('END RESULT', _ResultsSort.endResult)),
          const SizedBox(width: 12),
          Expanded(
            flex: 2,
            child: Align(
              alignment: Alignment.centerRight,
              child: Text(
                'REPORT CARD',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: labelStyle,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _DesktopOutcomeRow extends StatelessWidget {
  final _OutcomeRow row;
  final bool striped;
  final VoidCallback onTap;

  const _DesktopOutcomeRow({
    required this.row,
    required this.striped,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;

    return Material(
      color: striped ? cs.surfaceContainer.withValues(alpha: 0.35) : Colors.transparent,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          child: Row(
            children: [
              // Learner Name & LRN
              Expanded(
                flex: 4,
                child: Row(
                  children: [
                    LetterBadge(initialOf(row.displayName)),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            row.displayName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: tt.bodyMedium?.copyWith(fontWeight: FontWeight.w700),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            'LRN ${row.student.lrn}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: tt.bodySmall?.copyWith(
                              color: cs.onSurfaceVariant,
                              fontFeatures: const [FontFeature.tabularFigures()],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              // GST Score
              Expanded(
                flex: 2,
                child: row.gst == null
                    ? Text(
                        'Not taken',
                        style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
                      )
                    : Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '${row.gst!.totalScore}/${row.gst!.maxScore}',
                            style: tt.bodyMedium?.copyWith(
                              fontWeight: FontWeight.w700,
                              fontFeatures: const [FontFeature.tabularFigures()],
                            ),
                          ),
                          Text(
                            '${row.gst!.wholePercent}%',
                            style: tt.labelSmall?.copyWith(
                              color: cs.onSurfaceVariant,
                              fontFeatures: const [FontFeature.tabularFigures()],
                            ),
                          ),
                        ],
                      ),
              ),
              const SizedBox(width: 12),
              // Assessed Rounds (with 5-round mini indicator)
              Expanded(
                flex: 2,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${row.assessedRounds} / ${row.totalRounds} rounds',
                      style: tt.bodySmall?.copyWith(
                        fontWeight: FontWeight.w600,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                    const SizedBox(height: 5),
                    _MiniRoundDots(flags: row.roundAssessedFlags),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              // End Result badge + adjusted reading grade level
              Expanded(
                flex: 3,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _EndResultBadge(profile: row.endProfile),
                    if (row.endProfile != null && row.endView?.adjustedLevelLabel != null) ...[
                      const SizedBox(height: 4),
                      Text(
                        row.endView!.adjustedLevelLabel!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: tt.labelSmall?.copyWith(color: cs.onSurfaceVariant),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 12),
              // Single clean click cue
              Expanded(
                flex: 2,
                child: Align(
                  alignment: Alignment.centerRight,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Flexible(
                        child: Text(
                          'View report card',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: tt.labelMedium?.copyWith(
                            color: cs.primary,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      const SizedBox(width: 4),
                      Icon(Icons.arrow_forward_rounded, size: 16, color: cs.primary),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PhoneOutcomeTile extends StatelessWidget {
  final _OutcomeRow row;
  final VoidCallback onTap;

  const _PhoneOutcomeTile({
    required this.row,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  LetterBadge(initialOf(row.displayName)),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          row.displayName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: tt.bodyMedium?.copyWith(fontWeight: FontWeight.w700),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'LRN ${row.student.lrn}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: tt.bodySmall?.copyWith(
                            color: cs.onSurfaceVariant,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 10,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  _EndResultBadge(profile: row.endProfile),
                  Text(
                    row.gst == null
                        ? 'GST: Not taken'
                        : 'GST: ${row.gst!.totalScore}/${row.gst!.maxScore} (${row.gst!.wholePercent}%)',
                    style: tt.bodySmall?.copyWith(
                      color: cs.onSurfaceVariant,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        '${row.assessedRounds}/${row.totalRounds} rounds',
                        style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
                      ),
                      const SizedBox(width: 6),
                      _MiniRoundDots(flags: row.roundAssessedFlags),
                    ],
                  ),
                  if (row.endProfile != null && row.endView?.adjustedLevelLabel != null)
                    Text(
                      row.endView!.adjustedLevelLabel!,
                      style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
                    ),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  Text(
                    'View report card',
                    style: tt.labelMedium?.copyWith(
                      color: cs.primary,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(width: 4),
                  Icon(Icons.arrow_forward_rounded, size: 15, color: cs.primary),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _MiniRoundDots extends StatelessWidget {
  final List<bool> flags;
  const _MiniRoundDots({required this.flags});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (int i = 0; i < flags.length; i++) ...[
          if (i > 0) const SizedBox(width: 4),
          Container(
            width: 8,
            height: 8,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: flags[i] ? cs.primary : cs.outlineVariant.withValues(alpha: 0.45),
            ),
          ),
        ],
      ],
    );
  }
}

class _EndResultBadge extends StatelessWidget {
  final PhilIriLevel? profile;
  const _EndResultBadge({required this.profile});

  @override
  Widget build(BuildContext context) {
    if (profile == null) {
      return const StatusChip(
        'Not Assessed',
        icon: Icons.remove_circle_outline,
        shrink: true,
      );
    }
    return StatusChip(
      profile!.label,
      tone: philIriLevelTone(profile),
      icon: switch (philIriLevelTone(profile)) {
        StatusTone.good => Icons.check_circle_outline,
        StatusTone.warn => Icons.trending_up_rounded,
        StatusTone.bad => Icons.priority_high_rounded,
        StatusTone.neutral => Icons.remove_circle_outline,
      },
      shrink: true,
    );
  }
}

class _MatrixPaginationBar extends StatelessWidget {
  final int startIndex;
  final int endIndex;
  final int totalFiltered;
  final int page;
  final int totalPages;
  final int rowsPerPage;
  final List<int> pageSizes;
  final ValueChanged<int> onRowsPerPageChanged;
  final VoidCallback? onPrevious;
  final VoidCallback? onNext;

  const _MatrixPaginationBar({
    required this.startIndex,
    required this.endIndex,
    required this.totalFiltered,
    required this.page,
    required this.totalPages,
    required this.rowsPerPage,
    required this.pageSizes,
    required this.onRowsPerPageChanged,
    required this.onPrevious,
    required this.onNext,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      child: Wrap(
        spacing: 12,
        runSpacing: 8,
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Text(
            'Showing ${startIndex + 1}–$endIndex of $totalFiltered',
            style: tt.bodySmall?.copyWith(
              color: cs.onSurfaceVariant,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text('Rows:', style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant)),
                  const SizedBox(width: 6),
                  MenuAnchor(
                    menuChildren: [
                      for (final size in pageSizes)
                        MenuItemButton(
                          onPressed: () => onRowsPerPageChanged(size),
                          child: Text('$size per page'),
                        ),
                    ],
                    builder: (context, controller, _) => OutlinedButton(
                      onPressed: () => controller.isOpen ? controller.close() : controller.open(),
                      style: OutlinedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                        minimumSize: const Size(0, 34),
                        side: BorderSide(color: cs.outlineVariant),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text('$rowsPerPage', style: tt.labelMedium),
                          const SizedBox(width: 2),
                          const Icon(Icons.keyboard_arrow_down_rounded, size: 16),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
              OutlinedButton.icon(
                onPressed: onPrevious,
                style: OutlinedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  minimumSize: const Size(0, 34),
                  side: BorderSide(color: cs.outlineVariant),
                ),
                icon: const Icon(Icons.chevron_left_rounded, size: 18),
                label: const Text('Prev'),
              ),
              Text(
                '${page + 1} / $totalPages',
                style: tt.labelMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
              OutlinedButton(
                onPressed: onNext,
                style: OutlinedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  minimumSize: const Size(0, 34),
                  side: BorderSide(color: cs.outlineVariant),
                ),
                child: const Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text('Next'),
                    SizedBox(width: 2),
                    Icon(Icons.chevron_right_rounded, size: 18),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _ResultsEmptyFilterState extends StatelessWidget {
  final VoidCallback onReset;
  const _ResultsEmptyFilterState({super.key, required this.onReset});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    return Material(
      color: cs.surfaceContainerLow,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: cs.outlineVariant.withValues(alpha: 0.7)),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 28),
        child: Column(
          children: [
            Icon(Icons.filter_list_off_rounded, size: 32, color: cs.onSurfaceVariant),
            const SizedBox(height: 10),
            Text(
              'No learners match the current filters.',
              style: tt.titleSmall?.copyWith(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 6),
            Text(
              'Try clearing your search or switching back to All end results.',
              textAlign: TextAlign.center,
              style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
            ),
            const SizedBox(height: 14),
            OutlinedButton.icon(
              onPressed: onReset,
              icon: const Icon(Icons.restart_alt_rounded, size: 18),
              label: const Text('Reset filters'),
            ),
          ],
        ),
      ),
    );
  }
}

// [showValues] false = a tutor (PhilIriLearnerResults.showValues, owner/ma
// 2026-11-15): never say which values the page shows. A round without a
// reading is "No reading this round" under both values, and no carried note.
const _noReading = 'No reading this round';

bool _noReadingFor(PhilIriRoundView v) => v.notAssessedThisRound || v.notAssessed;

/// One line for a round as the learner pages show it (carried or actual,
/// [PhilIriLearnerResults.values]); also used by the learner history.
String roundViewText(PhilIriRoundView v, {bool showValues = true}) {
  if (!showValues && _noReadingFor(v)) return _noReading;
  if (v.notAssessedThisRound) return 'not assessed this round · ${v.adjustedLevelLabel} (${v.levelsDownLabel})';
  if (v.notAssessed) return 'not assessed';
  return [v.profile?.label ?? 'no profile', ?v.adjustedLevelLabel].join(' · ');
}

/// Shrink-safe variant of [roundViewChip] for bounded cells and narrow screens.
StatusChip _compactRoundChip(PhilIriRoundView v, {bool showValues = true}) =>
    !showValues && _noReadingFor(v)
        ? const StatusChip(_noReading, icon: Icons.remove_circle_outline, shrink: true)
        : v.notAssessedThisRound
            ? const StatusChip(
                'not assessed this round',
                icon: Icons.remove_circle_outline,
                tone: StatusTone.warn,
                shrink: true,
              )
            : v.notAssessed
                ? const StatusChip('not assessed', icon: Icons.remove_circle_outline, shrink: true)
                : StatusChip(
                    v.profile?.label ?? 'no profile',
                    tone: philIriLevelTone(v.profile),
                    shrink: true,
                  );

/// A round's profile as a chip ("not assessed" when it wasn't).
StatusChip roundViewChip(PhilIriRoundView v, {bool showValues = true}) => !showValues && _noReadingFor(v)
    ? const StatusChip(_noReading, icon: Icons.remove_circle_outline)
    : v.notAssessedThisRound
        ? const StatusChip('not assessed this round', icon: Icons.remove_circle_outline, tone: StatusTone.warn)
        : v.notAssessed
            ? const StatusChip('not assessed', icon: Icons.remove_circle_outline)
            : StatusChip(v.profile?.label ?? 'no profile', tone: philIriLevelTone(v.profile));

List<Widget> roundViewRows(PhilIriRoundView v, {bool showValues = true}) {
  if (!showValues && _noReadingFor(v)) return const [EmptyNote('$_noReading.', icon: Icons.event_busy_outlined)];
  if (v.notAssessedThisRound) {
    return [
      const EmptyNote('No reading of their own this round: counted as Struggling.', icon: Icons.event_busy_outlined),
      if (v.adjustedLevelLabel != null) InfoRow('Level', '${v.adjustedLevelLabel} (${v.levelsDownLabel ?? ''})'),
    ];
  }
  if (v.notAssessed) return const [EmptyNote('Not assessed.', icon: Icons.event_busy_outlined)];
  final wordReading = v.wordReadingAssumed
      ? 'not assessed (${v.wordReadingLevel?.label ?? 'Struggling'})'
      : v.wordReadingPercent == null
          ? '—'
          : '${v.wordReadingPercent}%${v.silentOnly ? ' (silent, not measured)' : ''} (${v.wordReadingLevel?.label ?? '—'})';
  return [
    InfoRow('Profile', v.profile?.label ?? '—'),
    InfoRow('Word reading', wordReading),
    InfoRow('Speed', v.wordsPerMinute == null ? '—' : '${v.wordsPerMinute!.toStringAsFixed(0)} wpm (${v.speed?.label ?? '—'})'),
    InfoRow('Comprehension', v.comprehensionPercent == null ? 'blank' : '${v.comprehensionPercent}% (${v.comprehensionLevel?.label ?? '—'})'),
    if (v.adjustedLevelLabel != null) InfoRow('Level', '${v.adjustedLevelLabel} (${v.levelsDownLabel ?? ''})'),
    // Monitoring status shows under carried only (as the console prints it), never to a tutor.
    if (showValues && v.values == PhilIriValues.carried && v.status == PhilIriRoundStatus.carriedOver)
      const InfoRow('Note', 'Carried from an earlier round'),
  ];
}
