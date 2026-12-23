// lib/ui/aral/irip_view.dart
// IRIP (docs/handoff/screens/aral.md):
// - [IripHubScreen]: dedicated Weekly Intervention Roadmap & Coaching Planner
//   opened from the Home screen. Defaults to IRIP-eligible KS2-KS3 learners
//   alphabetized A-Z with a 1-click toggle for KS1/Foundational learners,
//   a slim 31% learner strip on the left with micro-cycle progress dots, and
//   a live 69% 8-week strand roadmap & 1-tap inline coaching canvas on the
//   right (static desktop viewport; Excel export via TableExportViewModel.xlsx).
// - [IripView]: the shared visual 8-week roadmap & inline coaching workspace
//   embedded inside LearnerAralScreen.
import 'package:flutter/material.dart';

import '../../core/models/aral_enrollment.dart';
import '../../core/models/aral_irip.dart';
import '../../core/models/export_table.dart';
import '../../core/models/region.dart';
import '../../core/models/school.dart';
import '../../viewmodels/aral_irip_viewmodel.dart';
import '../common/pickers.dart';
import '../common/screen_kit.dart';
import '../common/signed_in_user.dart';
import '../theme/basa_theme.dart';
import 'aral_common.dart';
import 'learner_aral_screen.dart';

Color _iripAmber(BuildContext context) {
  final dark = Theme.of(context).brightness == Brightness.dark;
  return HSLColor.fromAHSL(1, 42, dark ? 0.88 : 0.84, dark ? 0.62 : 0.40).toColor();
}

Color _statusColor(BuildContext context, AralIripStatus? status) {
  final colors = Theme.of(context).colorScheme;
  return switch (status) {
    AralIripStatus.observed => colors.tertiary,
    AralIripStatus.partial => _iripAmber(context),
    AralIripStatus.notObserved => colors.error,
    null => colors.onSurfaceVariant,
  };
}

String _statusShortLabel(AralIripStatus status) => switch (status) {
      AralIripStatus.observed => 'Observed',
      AralIripStatus.partial => 'Partial',
      AralIripStatus.notObserved => 'Not observed',
    };

String _strandLabel(AralIripStrand s) => s.label.isEmpty ? 'Target Skills' : s.label;

enum _IripStatusFilter {
  all('All'),
  needsRating('Needs rating'),
  active('Active'),
  cycleDone('Cycle done'),
  notStarted('Not started');

  final String label;
  const _IripStatusFilter(this.label);
}

class _LearnerIripRow {
  final AralEnrollment enrollment;
  final String name;
  final String? className;
  final AralIripPlan? plan;

  const _LearnerIripRow({
    required this.enrollment,
    required this.name,
    required this.className,
    required this.plan,
  });

  bool get hasIrip => AralIripProgram.of(enrollment.keyStage, enrollment.track) != null;

  bool get started => plan?.started == true;
  bool get awaitingRating => plan != null && plan!.started && plan!.strands.any((s) => s.awaitingRating);
  bool get cycleDone => plan != null && plan!.cycleDone;

  int get latestWeekNo {
    final p = plan;
    if (p == null || !p.started) return 0;
    var maxW = 0;
    for (final s in p.strands) {
      final w = s.latest?.weekNo ?? 0;
      if (w > maxW) maxW = w;
    }
    return maxW;
  }

  int get cycleLength {
    final p = plan;
    if (p == null || p.strands.isEmpty) return 8;
    return p.strands.map((s) => s.cycleLength).reduce((a, b) => a > b ? a : b);
  }

  bool matchesStatus(_IripStatusFilter filter) {
    if (filter == _IripStatusFilter.all) return true;
    if (!hasIrip) return false;
    return switch (filter) {
      _IripStatusFilter.all => true,
      _IripStatusFilter.needsRating => awaitingRating,
      _IripStatusFilter.active => started && !cycleDone && !awaitingRating,
      _IripStatusFilter.cycleDone => cycleDone,
      _IripStatusFilter.notStarted => !started,
    };
  }
}

class _IripHubPayload {
  final List<_LearnerIripRow> rows;
  final int iripWeeks;
  final School? school;

  const _IripHubPayload({
    required this.rows,
    required this.iripWeeks,
    required this.school,
  });
}

/// Dedicated IRIP Planner Hub opened from the Home screen.
class IripHubScreen extends StatefulWidget {
  const IripHubScreen({super.key});

  @override
  State<IripHubScreen> createState() => _IripHubScreenState();
}

class _IripHubScreenState extends State<IripHubScreen> {
  String? _year;
  int _reload = 0;
  int? _selectedEnrollmentId;

  String _search = '';
  String _classFilter = 'all';
  String _programFilter = 'all';
  _IripStatusFilter _statusFilter = _IripStatusFilter.all;
  bool _showNoIripLearners = false;
  bool _exporting = false;

  final ScrollController _rosterScroll = ScrollController();
  final ScrollController _canvasScroll = ScrollController();

  @override
  void dispose() {
    _rosterScroll.dispose();
    _canvasScroll.dispose();
    super.dispose();
  }

  void _refresh() => setState(() => _reload++);

  Future<void> _exportExcel(_IripHubPayload payload, List<_LearnerIripRow> rows) async {
    if (_exporting) return;
    final tableExport = vmsOf(context).tableExport;
    final filters = <String>[
      if (_classFilter != 'all') 'Class: ${_classFilter == 'waiting' ? 'Waiting for class' : _classFilter}',
      if (_programFilter != 'all') 'Program: $_programFilter',
      if (_statusFilter != _IripStatusFilter.all) 'Status: ${_statusFilter.label}',
      if (_search.trim().isNotEmpty) 'Search: ${_search.trim()}',
    ];

    final exportRows = <List<Object?>>[];
    for (final r in rows) {
      final p = r.plan;
      if (!r.hasIrip || p == null || !p.started) {
        exportRows.add([
          r.name,
          r.className ?? 'Waiting for class',
          aralProgramLabel(r.enrollment),
          !r.hasIrip ? 'No IRIP' : 'Not started',
          '—',
          '—',
          '—',
          '—',
          '—',
          '—',
        ]);
        continue;
      }
      for (final s in p.strands) {
        exportRows.add([
          r.name,
          r.className ?? 'Waiting for class',
          p.program?.label ?? aralProgramLabel(r.enrollment),
          'Cycle ${p.currentCycle}',
          _strandLabel(s.strand),
          s.latest == null ? '—' : 'W${s.latest!.weekNo}/${s.cycleLength}',
          s.latestTarget?.label ?? '—',
          s.latest?.status == null ? 'Unrated' : _statusShortLabel(s.latest!.status!),
          s.latest?.ratedOn ?? '—',
          s.suggestion?.label ?? (s.listDone ? 'List done (pick review)' : '—'),
        ]);
      }
    }

    final table = ExportTable(
      'ARAL IRIP Plans',
      school: payload.school?.schoolName,
      schoolYear: _year,
      filters: filters,
      columns: const [
        ExportColumn('Learner'),
        ExportColumn('ARAL Class'),
        ExportColumn('Program'),
        ExportColumn('Cycle'),
        ExportColumn('Strand'),
        ExportColumn('Latest Week'),
        ExportColumn('Current Target'),
        ExportColumn('Rating'),
        ExportColumn('Rated On'),
        ExportColumn('Next Suggested Target'),
      ],
      rows: exportRows,
    );

    setState(() => _exporting = true);
    final path = await runAction(
      context,
      () async {
        final bytes = await tableExport.xlsx(table);
        final fileName = tableExport.fileName(table, 'xlsx');
        return saveBytesExport(fileName, bytes);
      },
      where: 'IripHub.exportExcel',
    );
    if (!mounted) return;
    setState(() => _exporting = false);
    if (path != null) await showSaved(context, path);
  }

  String _buildEyebrow(School? school) {
    if (school == null) return 'ARAL-READING · INTERVENTION PLANNER';
    final region = school.regionId == null ? null : Region.byId(school.regionId!);
    final parts = <String>[
      if (region != null) region.code,
      if (school.division != null && school.division!.trim().isNotEmpty) school.division!.trim(),
      school.schoolName,
    ];
    return parts.join(' › ').toUpperCase();
  }

  @override
  Widget build(BuildContext context) {
    final me = vmsOf(context).auth.currentUser;
    final admin = me != null && isAdminOrCoordinator(me);
    final schoolId = me?.schoolId;

    return Scaffold(
      appBar: AppBar(
        title: const Text('IRIP'),
        actions: [
          IconButton(
            tooltip: 'Refresh IRIP plans',
            icon: const Icon(Icons.refresh_rounded),
            onPressed: _refresh,
          ),
        ],
      ),
      body: LayoutBuilder(
        builder: (context, viewport) {
          final lockViewport = viewport.maxWidth >= 860 && viewport.maxHeight >= 520;
          if (_year == null) {
            return PageBody(
              maxWidth: 1160,
              children: [
                _InitialIripYearCard(
                  yearPicker: SchoolYearPicker(
                    value: _year,
                    onChanged: (y) => setState(() {
                      _year = y;
                      _selectedEnrollmentId = null;
                    }),
                  ),
                ),
              ],
            );
          }

          final loadView = LoadView<_IripHubPayload>(
            where: 'IripHub',
            reloadKey: '$_year-$_reload',
            loadingLabel: 'Loading intervention plans…',
            load: (vms) async {
              final list = admin && schoolId != null
                  ? await vms.aral.schoolRoster(schoolId: schoolId, schoolYear: _year)
                  : await vms.aral.tutorRoster(tutorId: me?.id, schoolYear: _year);
              final active = list.where((e) => e.status == AralStatus.active).toList();
              final names = await vms.aralSession.learnerNames(active);
              final classNames = schoolId == null ? const <int, String>{} : await vms.aral.classNames(schoolId);

              var iripWeeks = 8;
              if (schoolId != null) {
                try {
                  iripWeeks = (await vms.aralCheckin.localRuleSettings(schoolId)).iripWeeks;
                } catch (_) {}
              }

              final rows = <_LearnerIripRow>[];
              for (final e in active) {
                AralIripPlan? plan;
                if (AralIripProgram.of(e.keyStage, e.track) != null && e.id != null) {
                  try {
                    plan = await vms.aralIrip.plan(e.id!);
                  } catch (_) {}
                }
                rows.add(_LearnerIripRow(
                  enrollment: e,
                  name: names[e.studentId] ?? 'Learner ${e.studentId}',
                  className: e.classId == null ? null : classNames[e.classId!],
                  plan: plan,
                ));
              }
              rows.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));

              School? school;
              if (schoolId != null) {
                try {
                  school = (await vms.school.localSchools()).where((s) => s.id == schoolId).firstOrNull;
                } catch (_) {}
              }

              return _IripHubPayload(rows: rows, iripWeeks: iripWeeks, school: school);
            },
            builder: (context, payload, _) {
              final allRows = payload.rows;
              final eligibleRows = allRows.where((r) => r.hasIrip).toList();
              final noIripCount = allRows.length - eligibleRows.length;

              final effectiveShowAll = _showNoIripLearners || eligibleRows.isEmpty;
              final basePool = effectiveShowAll ? allRows : eligibleRows;

              final classOptions = basePool
                  .map((r) => r.className)
                  .whereType<String>()
                  .toSet()
                  .toList()
                ..sort();
              final hasWaiting = basePool.any((r) => r.className == null);
              final programOptions = basePool.map((r) => aralProgramLabel(r.enrollment)).toSet().toList()..sort();

              final effClass = (_classFilter == 'all' ||
                      (_classFilter == 'waiting' && hasWaiting) ||
                      classOptions.contains(_classFilter))
                  ? _classFilter
                  : 'all';
              final effProgram = (_programFilter == 'all' || programOptions.contains(_programFilter))
                  ? _programFilter
                  : 'all';

              final q = _search.trim().toLowerCase();
              final filtered = basePool.where((r) {
                if (effClass == 'waiting' && r.className != null) return false;
                if (effClass != 'all' && effClass != 'waiting' && r.className != effClass) return false;
                if (effProgram != 'all' && aralProgramLabel(r.enrollment) != effProgram) return false;
                if (!r.matchesStatus(_statusFilter)) return false;
                if (q.isNotEmpty) {
                  final hit = r.name.toLowerCase().contains(q) ||
                      (r.className?.toLowerCase().contains(q) ?? false) ||
                      aralProgramLabel(r.enrollment).toLowerCase().contains(q);
                  if (!hit) return false;
                }
                return true;
              }).toList();

              _LearnerIripRow? selectedRow;
              if (filtered.isNotEmpty) {
                selectedRow = filtered.where((r) => r.enrollment.id == _selectedEnrollmentId).firstOrNull ??
                    filtered.first;
              }

              final activeCycles = eligibleRows.where((r) => r.started && !r.cycleDone && !r.awaitingRating).length;
              final awaitingRating = eligibleRows.where((r) => r.awaitingRating).length;
              final cycleDoneCount = eligibleRows.where((r) => r.cycleDone).length;
              final notStarted = eligibleRows.where((r) => !r.started).length;
              final startedCount = eligibleRows.length - notStarted;
              final startedPct = eligibleRows.isEmpty ? 0 : ((startedCount / eligibleRows.length) * 100).round();

              final colors = Theme.of(context).colorScheme;
              final summaryCard = eligibleRows.isEmpty
                  ? null
                  : BasaDistributionSummaryCard(
                      heroValue: '$startedCount/${eligibleRows.length}',
                      badgeLabel: '$startedPct% started',
                      badgeTone: startedPct == 100 ? StatusTone.good : StatusTone.neutral,
                      badgeIcon: startedPct == 100 ? Icons.check_circle_outline_rounded : Icons.flag_outlined,
                      stats: [
                        BasaDistributionStat(value: '${eligibleRows.length}', label: 'Eligible (KS2–3)'),
                        BasaDistributionStat(value: '${payload.iripWeeks}w', label: 'Cycle Length'),
                      ],
                      footnote: '$activeCycles on track · $awaitingRating awaiting rating · $cycleDoneCount cycle done',
                      distributionTitle: 'IRIP CYCLE STATUS DISTRIBUTION',
                      calloutText: awaitingRating > 0 ? '$awaitingRating need rating' : null,
                      calloutColor: _iripAmber(context),
                      totalCount: eligibleRows.length,
                      segments: [
                        BasaDistributionSegment(
                          label: 'Cycle done',
                          count: cycleDoneCount,
                          color: colors.tertiary,
                          selected: _statusFilter == _IripStatusFilter.cycleDone,
                          onTap: () => setState(() => _statusFilter =
                              _statusFilter == _IripStatusFilter.cycleDone ? _IripStatusFilter.all : _IripStatusFilter.cycleDone),
                          showZero: false,
                        ),
                        BasaDistributionSegment(
                          label: 'Active',
                          count: activeCycles,
                          color: colors.primary,
                          selected: _statusFilter == _IripStatusFilter.active,
                          onTap: () => setState(() => _statusFilter =
                              _statusFilter == _IripStatusFilter.active ? _IripStatusFilter.all : _IripStatusFilter.active),
                        ),
                        BasaDistributionSegment(
                          label: 'Needs rating',
                          count: awaitingRating,
                          color: _iripAmber(context),
                          emphasisColor: awaitingRating > 0 ? _iripAmber(context) : null,
                          selected: _statusFilter == _IripStatusFilter.needsRating,
                          onTap: () => setState(() => _statusFilter = _statusFilter == _IripStatusFilter.needsRating
                              ? _IripStatusFilter.all
                              : _IripStatusFilter.needsRating),
                        ),
                        BasaDistributionSegment(
                          label: 'Not started',
                          count: notStarted,
                          color: colors.outline,
                          barColor: colors.surfaceContainerHighest,
                          selected: _statusFilter == _IripStatusFilter.notStarted,
                          onTap: () => setState(() => _statusFilter = _statusFilter == _IripStatusFilter.notStarted
                              ? _IripStatusFilter.all
                              : _IripStatusFilter.notStarted),
                          showZero: false,
                        ),
                      ],
                    );

              final header = _IripHubHeader(
                eyebrow: _buildEyebrow(payload.school),
                iripWeeks: payload.iripWeeks,
                eligibleCount: eligibleRows.length,
                activeCycles: activeCycles,
                awaitingRating: awaitingRating,
                notStarted: notStarted,
                noIripCount: noIripCount,
                showingAll: effectiveShowAll,
                onToggleShowAll: noIripCount > 0 && eligibleRows.isNotEmpty
                    ? () => setState(() => _showNoIripLearners = !_showNoIripLearners)
                    : null,
                yearPicker: SchoolYearPicker(
                  value: _year,
                  onChanged: (y) => setState(() {
                    _year = y;
                    _selectedEnrollmentId = null;
                  }),
                ),
                exporting: _exporting,
                onExport: filtered.isEmpty ? null : () => _exportExcel(payload, filtered),
              );

              final toolbar = _IripToolbar(
                search: _search,
                onSearchChanged: (v) => setState(() => _search = v),
                classFilter: effClass,
                classOptions: classOptions,
                hasWaiting: hasWaiting,
                onClassChanged: (v) => setState(() => _classFilter = v),
                programFilter: effProgram,
                programOptions: programOptions,
                onProgramChanged: (v) => setState(() => _programFilter = v),
                statusFilter: _statusFilter,
                onStatusChanged: (v) => setState(() => _statusFilter = v),
              );

              if (allRows.isEmpty) {
                return PageBody(
                  maxWidth: 1160,
                  children: [
                    header,
                    const EmptyNote(
                      'No active ARAL learners for this school year.',
                      icon: Icons.groups_outlined,
                    ),
                  ],
                );
              }

              if (lockViewport) {
                return Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 1180),
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(20, 14, 20, 16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          header,
                          if (summaryCard != null) ...[
                            const SizedBox(height: 10),
                            summaryCard,
                          ],
                          const SizedBox(height: 10),
                          toolbar,
                          const SizedBox(height: 12),
                          Expanded(
                            child: filtered.isEmpty
                                ? Center(
                                    child: EmptyNote(
                                      eligibleRows.isEmpty
                                          ? 'No KS2–KS3 learners have an IRIP this school year.'
                                          : 'No learners match the current filters.',
                                      icon: Icons.filter_list_off_rounded,
                                    ),
                                  )
                                : Row(
                                    crossAxisAlignment: CrossAxisAlignment.stretch,
                                    children: [
                                      Expanded(
                                        flex: 31,
                                        child: _IripLearnerRosterPane(
                                          rows: filtered,
                                          selectedEnrollmentId: selectedRow?.enrollment.id,
                                          scrollController: _rosterScroll,
                                          onSelect: (r) {
                                            setState(() => _selectedEnrollmentId = r.enrollment.id);
                                            if (_canvasScroll.hasClients) _canvasScroll.jumpTo(0);
                                          },
                                        ),
                                      ),
                                      const SizedBox(width: 14),
                                      Expanded(
                                        flex: 69,
                                        child: selectedRow == null
                                            ? const SizedBox.shrink()
                                            : _IripLearnerCanvasPane(
                                                key: ValueKey('irip-canvas-${selectedRow.enrollment.id}'),
                                                row: selectedRow,
                                                iripWeeks: payload.iripWeeks,
                                                scrollController: _canvasScroll,
                                                onPlanChanged: _refresh,
                                                onOpenFullProfile: () async {
                                                  await Navigator.of(context).push(
                                                    MaterialPageRoute(
                                                      builder: (_) => LearnerAralScreen(
                                                        enrollmentId: selectedRow!.enrollment.id!,
                                                        name: selectedRow.name,
                                                        initial: LearnerAralTab.irip,
                                                      ),
                                                    ),
                                                  );
                                                  if (mounted) _refresh();
                                                },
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

              // Phone / narrow viewport: clean vertical scroll; tap learner opens full IripView
              return PageBody(
                maxWidth: 900,
                children: [
                  header,
                  ?summaryCard,
                  toolbar,
                  if (filtered.isEmpty)
                    const EmptyNote('No learners match the current filters.', icon: Icons.filter_list_off_rounded)
                  else
                    for (final r in filtered)
                      _MobileIripLearnerTile(
                        row: r,
                        onTap: () async {
                          await Navigator.of(context).push(
                            MaterialPageRoute(
                              builder: (_) => LearnerAralScreen(
                                enrollmentId: r.enrollment.id!,
                                name: r.name,
                                initial: LearnerAralTab.irip,
                              ),
                            ),
                          );
                          if (mounted) _refresh();
                        },
                      ),
                ],
              );
            },
          );

          return lockViewport ? SizedBox.expand(child: loadView) : loadView;
        },
      ),
    );
  }
}

class _InitialIripYearCard extends StatelessWidget {
  final Widget yearPicker;
  const _InitialIripYearCard({required this.yearPicker});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Material(
      color: colors.surfaceContainerLow,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(BasaRadius.large),
        side: BorderSide(color: colors.outlineVariant.withValues(alpha: 0.7)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('IRIP', style: theme.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w900)),
            const SizedBox(height: 6),
            Text(
              'Select a school year to load learner intervention plans and weekly targets.',
              style: theme.textTheme.bodyMedium?.copyWith(color: colors.onSurfaceVariant),
            ),
            const SizedBox(height: 14),
            ConstrainedBox(constraints: const BoxConstraints(maxWidth: 260), child: yearPicker),
          ],
        ),
      ),
    );
  }
}

class _IripHubHeader extends StatelessWidget {
  final String eyebrow;
  final int iripWeeks;
  final int eligibleCount;
  final int activeCycles;
  final int awaitingRating;
  final int notStarted;
  final int noIripCount;
  final bool showingAll;
  final VoidCallback? onToggleShowAll;
  final Widget yearPicker;
  final bool exporting;
  final VoidCallback? onExport;

  const _IripHubHeader({
    required this.eyebrow,
    required this.iripWeeks,
    required this.eligibleCount,
    required this.activeCycles,
    required this.awaitingRating,
    required this.notStarted,
    required this.noIripCount,
    required this.showingAll,
    required this.onToggleShowAll,
    required this.yearPicker,
    required this.exporting,
    required this.onExport,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return LayoutBuilder(
      builder: (context, box) {
        final compact = box.maxWidth < 720;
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
              spacing: 8,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  'IRIP',
                  style: theme.textTheme.headlineMedium?.copyWith(
                    fontWeight: FontWeight.w900,
                    letterSpacing: -0.4,
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                  decoration: BoxDecoration(
                    color: colors.surfaceContainerHighest.withValues(alpha: 0.7),
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(color: colors.outlineVariant.withValues(alpha: 0.65)),
                  ),
                  child: Text(
                    '$iripWeeks-week cycle · KS2–3',
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: colors.onSurfaceVariant,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                if (noIripCount > 0 && onToggleShowAll != null)
                  InkWell(
                    borderRadius: BorderRadius.circular(999),
                    onTap: onToggleShowAll,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                      decoration: BoxDecoration(
                        color: showingAll
                            ? colors.primaryContainer.withValues(alpha: 0.45)
                            : colors.surfaceContainer.withValues(alpha: 0.7),
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(
                          color: showingAll
                              ? colors.primary.withValues(alpha: 0.5)
                              : colors.outlineVariant.withValues(alpha: 0.65),
                        ),
                      ),
                      child: Text(
                        showingAll
                            ? 'Showing +$noIripCount KS1 / Foundational'
                            : '$noIripCount KS1 / Foundational hidden',
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: showingAll ? colors.primary : colors.onSurfaceVariant,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 14,
              runSpacing: 4,
              children: [
                _HeaderStat(value: '$eligibleCount', label: 'Eligible'),
                _HeaderStat(value: '$activeCycles', label: 'Active cycles'),
                _HeaderStat(
                  value: '$awaitingRating',
                  label: 'Awaiting rating',
                  tint: awaitingRating > 0 ? _iripAmber(context) : null,
                ),
                _HeaderStat(value: '$notStarted', label: 'Not started'),
              ],
            ),
          ],
        );

        final controls = Wrap(
          spacing: 10,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            SizedBox(width: 175, child: yearPicker),
            OutlinedButton.icon(
              onPressed: exporting ? null : onExport,
              icon: exporting
                  ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.table_view_outlined, size: 17),
              label: const Text('Export to Excel'),
            ),
          ],
        );

        if (compact) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [titleBlock, const SizedBox(height: 10), controls],
          );
        }
        return Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Expanded(child: titleBlock),
            const SizedBox(width: 12),
            controls,
          ],
        );
      },
    );
  }
}

class _HeaderStat extends StatelessWidget {
  final String value;
  final String label;
  final Color? tint;

  const _HeaderStat({required this.value, required this.label, this.tint});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          value,
          style: theme.textTheme.bodySmall?.copyWith(
            fontWeight: FontWeight.w900,
            color: tint ?? colors.onSurface,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
        const SizedBox(width: 4),
        Text(label, style: theme.textTheme.bodySmall?.copyWith(color: colors.onSurfaceVariant)),
      ],
    );
  }
}

class _IripToolbar extends StatelessWidget {
  final String search;
  final ValueChanged<String> onSearchChanged;
  final String classFilter;
  final List<String> classOptions;
  final bool hasWaiting;
  final ValueChanged<String> onClassChanged;
  final String programFilter;
  final List<String> programOptions;
  final ValueChanged<String> onProgramChanged;
  final _IripStatusFilter statusFilter;
  final ValueChanged<_IripStatusFilter> onStatusChanged;

  const _IripToolbar({
    required this.search,
    required this.onSearchChanged,
    required this.classFilter,
    required this.classOptions,
    required this.hasWaiting,
    required this.onClassChanged,
    required this.programFilter,
    required this.programOptions,
    required this.onProgramChanged,
    required this.statusFilter,
    required this.onStatusChanged,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return Material(
      color: colors.surfaceContainerLow,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(BasaRadius.large),
        side: BorderSide(color: colors.outlineVariant.withValues(alpha: 0.7)),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              spacing: 10,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                ConstrainedBox(
                  constraints: const BoxConstraints(minWidth: 190, maxWidth: 260),
                  child: TextFormField(
                    initialValue: search,
                    onChanged: onSearchChanged,
                    decoration: const InputDecoration(
                      prefixIcon: Icon(Icons.search_rounded, size: 18),
                      hintText: 'Search learner or class…',
                      isDense: true,
                    ),
                  ),
                ),
                _CompactMenuFilter(
                  icon: Icons.class_outlined,
                  label: classFilter == 'all'
                      ? 'All classes'
                      : (classFilter == 'waiting' ? 'Waiting for class' : classFilter),
                  items: [
                    const PopupMenuItem(value: 'all', child: Text('All classes')),
                    if (hasWaiting) const PopupMenuItem(value: 'waiting', child: Text('Waiting for class')),
                    for (final c in classOptions) PopupMenuItem(value: c, child: Text(c)),
                  ],
                  onSelected: onClassChanged,
                ),
                _CompactMenuFilter(
                  icon: Icons.menu_book_outlined,
                  label: programFilter == 'all' ? 'All programs' : programFilter,
                  items: [
                    const PopupMenuItem(value: 'all', child: Text('All programs')),
                    for (final p in programOptions) PopupMenuItem(value: p, child: Text(p)),
                  ],
                  onSelected: onProgramChanged,
                ),
              ],
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  'STATUS',
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: colors.onSurfaceVariant,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.7,
                  ),
                ),
                const SizedBox(width: 2),
                for (final f in _IripStatusFilter.values)
                  _PillFilter(
                    label: f.label,
                    selected: statusFilter == f,
                    onTap: () => onStatusChanged(f),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _CompactMenuFilter extends StatelessWidget {
  final IconData icon;
  final String label;
  final List<PopupMenuEntry<String>> items;
  final ValueChanged<String> onSelected;

  const _CompactMenuFilter({
    required this.icon,
    required this.label,
    required this.items,
    required this.onSelected,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return PopupMenuButton<String>(
      onSelected: onSelected,
      itemBuilder: (_) => items,
      child: Container(
        height: 40,
        padding: const EdgeInsets.symmetric(horizontal: 11),
        decoration: BoxDecoration(
          color: colors.surfaceContainer,
          borderRadius: BorderRadius.circular(BasaRadius.medium),
          border: Border.all(color: colors.outlineVariant.withValues(alpha: 0.7)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 15, color: colors.onSurfaceVariant),
            const SizedBox(width: 7),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 165),
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodySmall?.copyWith(fontWeight: FontWeight.w700),
              ),
            ),
            const SizedBox(width: 4),
            Icon(Icons.arrow_drop_down_rounded, size: 18, color: colors.onSurfaceVariant),
          ],
        ),
      ),
    );
  }
}

class _PillFilter extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _PillFilter({required this.label, required this.selected, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return InkWell(
      borderRadius: BorderRadius.circular(999),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 4),
        decoration: BoxDecoration(
          color: selected ? colors.primaryContainer.withValues(alpha: 0.55) : colors.surfaceContainer,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(
            color: selected ? colors.primary.withValues(alpha: 0.65) : colors.outlineVariant.withValues(alpha: 0.55),
          ),
        ),
        child: Text(
          label,
          style: theme.textTheme.labelSmall?.copyWith(
            color: selected ? colors.primary : colors.onSurfaceVariant,
            fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
          ),
        ),
      ),
    );
  }
}

/// Left 31% Slim Learner Strip with micro 8-dot cycle progress.
class _IripLearnerRosterPane extends StatelessWidget {
  final List<_LearnerIripRow> rows;
  final int? selectedEnrollmentId;
  final ScrollController scrollController;
  final ValueChanged<_LearnerIripRow> onSelect;

  const _IripLearnerRosterPane({
    required this.rows,
    required this.selectedEnrollmentId,
    required this.scrollController,
    required this.onSelect,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final dark = theme.brightness == Brightness.dark;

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
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    'LEARNERS (${rows.length})',
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: colors.onSurfaceVariant,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 0.7,
                    ),
                  ),
                ),
                Text(
                  'Select to plan',
                  style: theme.textTheme.labelSmall?.copyWith(color: colors.onSurfaceVariant),
                ),
              ],
            ),
          ),
          Divider(height: 1, color: colors.outlineVariant.withValues(alpha: 0.5)),
          Expanded(
            child: Scrollbar(
              controller: scrollController,
              thumbVisibility: true,
              child: ListView.separated(
                controller: scrollController,
                itemCount: rows.length,
                separatorBuilder: (_, _) => Divider(height: 1, color: colors.outlineVariant.withValues(alpha: 0.35)),
                itemBuilder: (context, i) {
                  final r = rows[i];
                  final selected = r.enrollment.id == selectedEnrollmentId;
                  return InkWell(
                    onTap: () => onSelect(r),
                    child: Container(
                      decoration: BoxDecoration(
                        color: selected
                            ? colors.primaryContainer.withValues(alpha: dark ? 0.24 : 0.34)
                            : Colors.transparent,
                        border: Border(
                          left: BorderSide(
                            color: selected ? colors.primary : Colors.transparent,
                            width: 3,
                          ),
                        ),
                      ),
                      padding: const EdgeInsets.fromLTRB(12, 11, 12, 11),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              LetterBadge(initialOf(r.name), size: 32),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      r.name,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: theme.textTheme.bodySmall?.copyWith(
                                        fontWeight: FontWeight.w800,
                                        color: selected ? colors.primary : colors.onSurface,
                                      ),
                                    ),
                                    Text(
                                      '${aralProgramLabel(r.enrollment)} · ${r.className ?? 'Waiting'}',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: theme.textTheme.labelSmall?.copyWith(
                                        color: colors.onSurfaceVariant,
                                        fontSize: 11,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 6),
                              _RosterStatusPill(row: r),
                            ],
                          ),
                          if (r.hasIrip) ...[
                            const SizedBox(height: 8),
                            _MicroCycleDots(row: r),
                          ],
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _RosterStatusPill extends StatelessWidget {
  final _LearnerIripRow row;
  const _RosterStatusPill({required this.row});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    if (!row.hasIrip) {
      return Text(
        'No IRIP',
        style: theme.textTheme.labelSmall?.copyWith(color: colors.onSurfaceVariant, fontSize: 10.5),
      );
    }
    if (!row.started) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
        decoration: BoxDecoration(
          color: colors.surfaceContainerHighest.withValues(alpha: 0.7),
          borderRadius: BorderRadius.circular(999),
        ),
        child: Text(
          'Not started',
          style: theme.textTheme.labelSmall?.copyWith(
            color: colors.onSurfaceVariant,
            fontWeight: FontWeight.w700,
            fontSize: 10.5,
          ),
        ),
      );
    }

    final label = row.cycleDone
        ? 'C${row.plan!.currentCycle} done'
        : 'C${row.plan!.currentCycle} · W${row.latestWeekNo}/${row.cycleLength}';

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2.5),
      decoration: BoxDecoration(
        color: colors.surfaceContainer.withValues(alpha: 0.85),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: colors.outlineVariant.withValues(alpha: 0.6)),
      ),
      child: Text(
        label,
        style: theme.textTheme.labelSmall?.copyWith(
          color: colors.onSurface,
          fontWeight: FontWeight.w700,
          fontSize: 10.5,
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
      ),
    );
  }
}

class _MicroCycleDots extends StatelessWidget {
  final _LearnerIripRow row;
  const _MicroCycleDots({required this.row});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final plan = row.plan;
    final total = row.cycleLength.clamp(1, 12);
    final cycleWeeks = plan == null || !plan.started
        ? const <AralIripWeek>[]
        : plan.weeks.where((w) => w.cycleNo == plan.currentCycle).toList();

    Color barColorForWeek(int wNo) {
      final atWeek = cycleWeeks.where((w) => w.weekNo == wNo).toList();
      if (atWeek.isEmpty) return colors.outlineVariant.withValues(alpha: 0.28);
      if (atWeek.any((w) => !w.isRated)) return colors.outline.withValues(alpha: 0.55);
      if (atWeek.any((w) => w.status == AralIripStatus.notObserved)) {
        return colors.error.withValues(alpha: 0.72);
      }
      if (atWeek.any((w) => w.status == AralIripStatus.partial)) {
        return _iripAmber(context).withValues(alpha: 0.75);
      }
      return colors.tertiary.withValues(alpha: 0.72);
    }

    final statusCaption = !row.started
        ? 'Not started'
        : row.awaitingRating
            ? 'Needs rating'
            : row.cycleDone
                ? 'Cycle complete'
                : 'In progress';

    final Color? dotColor = row.awaitingRating
        ? _iripAmber(context)
        : row.cycleDone
            ? colors.tertiary
            : null;

    return Row(
      children: [
        for (var w = 1; w <= total; w++) ...[
          Container(
            width: 11,
            height: 4,
            decoration: BoxDecoration(
              color: barColorForWeek(w),
              borderRadius: BorderRadius.circular(999),
            ),
          ),
          if (w < total) const SizedBox(width: 3),
        ],
        const SizedBox(width: 10),
        Expanded(
          child: Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              if (dotColor != null) ...[
                Container(
                  width: 5.5,
                  height: 5.5,
                  decoration: BoxDecoration(color: dotColor, shape: BoxShape.circle),
                ),
                const SizedBox(width: 5),
              ],
              Flexible(
                child: Text(
                  statusCaption,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelSmall?.copyWith(
                    fontSize: 10.5,
                    color: colors.onSurfaceVariant,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _MobileIripLearnerTile extends StatelessWidget {
  final _LearnerIripRow row;
  final VoidCallback onTap;

  const _MobileIripLearnerTile({required this.row, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Material(
      color: colors.surfaceContainerLow,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(BasaRadius.medium),
        side: BorderSide(color: colors.outlineVariant.withValues(alpha: 0.7)),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  LetterBadge(initialOf(row.name), size: 34),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          row.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w800),
                        ),
                        Text(
                          '${aralProgramLabel(row.enrollment)} · ${row.className ?? 'Waiting for class'}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.labelSmall?.copyWith(color: colors.onSurfaceVariant),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  _RosterStatusPill(row: row),
                  const SizedBox(width: 2),
                  Icon(Icons.chevron_right_rounded, size: 18, color: colors.onSurfaceVariant),
                ],
              ),
              if (row.hasIrip) ...[
                const SizedBox(height: 8),
                _MicroCycleDots(row: row),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Right 69% Intervention Plan Canvas inside [IripHubScreen].
class _IripLearnerCanvasPane extends StatelessWidget {
  final _LearnerIripRow row;
  final int iripWeeks;
  final ScrollController scrollController;
  final VoidCallback onPlanChanged;
  final VoidCallback onOpenFullProfile;

  const _IripLearnerCanvasPane({
    super.key,
    required this.row,
    required this.iripWeeks,
    required this.scrollController,
    required this.onPlanChanged,
    required this.onOpenFullProfile,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final plan = row.plan;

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
                LetterBadge(initialOf(row.name)),
                const SizedBox(width: 11),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        row.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w900),
                      ),
                      Text(
                        '${plan?.program?.label ?? aralProgramLabel(row.enrollment)} · ${row.className ?? 'Waiting for class'}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.labelSmall?.copyWith(color: colors.onSurfaceVariant),
                      ),
                    ],
                  ),
                ),
                TextButton.icon(
                  onPressed: onOpenFullProfile,
                  icon: const Icon(Icons.arrow_forward_rounded, size: 15),
                  iconAlignment: IconAlignment.end,
                  label: const Text('Profile'),
                  style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
                ),
              ],
            ),
          ),
          Divider(height: 1, color: colors.outlineVariant.withValues(alpha: 0.5)),
          Expanded(
            child: Scrollbar(
              controller: scrollController,
              thumbVisibility: true,
              child: SingleChildScrollView(
                controller: scrollController,
                padding: const EdgeInsets.all(16),
                child: !row.hasIrip || plan == null
                    ? _NoIripNoticeCard(
                        learnerName: row.name,
                        programLabel: aralProgramLabel(row.enrollment),
                        iripWeeks: iripWeeks,
                      )
                    : _IripPlanWorkspace(
                        enrollmentId: row.enrollment.id!,
                        plan: plan,
                        onMutated: onPlanChanged,
                      ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _NoIripNoticeCard extends StatelessWidget {
  final String learnerName;
  final String programLabel;
  final int iripWeeks;

  const _NoIripNoticeCard({
    required this.learnerName,
    required this.programLabel,
    required this.iripWeeks,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: colors.surfaceContainer.withValues(alpha: 0.45),
        borderRadius: BorderRadius.circular(BasaRadius.medium),
        border: Border.all(color: colors.outlineVariant.withValues(alpha: 0.5)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.info_outline_rounded, size: 18, color: colors.primary),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'No IRIP for $programLabel',
                  style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w800),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            'DepEd ARAL $iripWeeks-week IRIP target lists apply to KS2–3 Basic, KS2 Plus, and KS3 Plus learners. Track $learnerName through Attendance, CRLA, and Readability.',
            style: theme.textTheme.bodySmall?.copyWith(color: colors.onSurfaceVariant),
          ),
        ],
      ),
    );
  }
}

/// Embedded IRIP tab inside [LearnerAralScreen] — shares the exact same
/// 8-week roadmap & inline coaching workspace as [IripHubScreen].
class IripView extends StatefulWidget {
  final int enrollmentId;
  const IripView({super.key, required this.enrollmentId});

  @override
  State<IripView> createState() => _IripViewState();
}

class _IripViewState extends State<IripView> {
  int _reload = 0;
  void _again() => setState(() => _reload++);

  @override
  Widget build(BuildContext context) {
    return LoadView<AralIripPlan>(
      where: 'Irip',
      reloadKey: _reload,
      loadingLabel: 'Loading intervention plan…',
      load: (vms) => vms.aralIrip.plan(widget.enrollmentId),
      builder: (context, plan, _) {
        if (plan.program == null) {
          return const PageBody(
            children: [
              EmptyNote("No IRIP for this learner's program.", icon: Icons.flag_outlined),
            ],
          );
        }
        return PageBody(
          maxWidth: 920,
          children: [
            _IripPlanWorkspace(
              enrollmentId: widget.enrollmentId,
              plan: plan,
              onMutated: _again,
            ),
          ],
        );
      },
    );
  }
}

/// Shared visual 8-week Strand Roadmap + 1-Tap Inline Coaching Card.
class _IripPlanWorkspace extends StatefulWidget {
  final int enrollmentId;
  final AralIripPlan plan;
  final VoidCallback onMutated;

  const _IripPlanWorkspace({
    required this.enrollmentId,
    required this.plan,
    required this.onMutated,
  });

  @override
  State<_IripPlanWorkspace> createState() => _IripPlanWorkspaceState();
}

class _IripPlanWorkspaceState extends State<_IripPlanWorkspace> {
  int? _viewedCycle;
  int? _selectedWeekId;

  AralIripPlan get plan => widget.plan;

  int get _effectiveCycle {
    final cycles = _allCycles;
    if (cycles.isEmpty) return 0;
    if (_viewedCycle != null && cycles.contains(_viewedCycle)) return _viewedCycle!;
    return plan.currentCycle;
  }

  List<int> get _allCycles {
    final set = plan.weeks.map((w) => w.cycleNo).toSet().toList()..sort();
    return set;
  }

  bool _isLatestInStrand(AralIripWeek w) {
    return !plan.weeks.any(
      (x) => x.strand == w.strand && (x.cycleNo > w.cycleNo || (x.cycleNo == w.cycleNo && x.weekNo > w.weekNo)),
    );
  }

  AralIripWeek? _resolveSelectedWeek(List<AralIripWeek> cycleWeeks) {
    if (cycleWeeks.isEmpty) return null;
    if (_selectedWeekId != null) {
      final hit = cycleWeeks.where((w) => w.id == _selectedWeekId).firstOrNull;
      if (hit != null) return hit;
    }
    // Prefer an unrated week in the current cycle, otherwise the latest week overall
    final unrated = cycleWeeks.where((w) => !w.isRated).toList()..sort((a, b) => a.weekNo.compareTo(b.weekNo));
    if (unrated.isNotEmpty) return unrated.last;
    final sorted = [...cycleWeeks]..sort((a, b) => a.weekNo.compareTo(b.weekNo));
    return sorted.last;
  }

  Future<void> _startCycle() async {
    final vm = vmsOf(context).aralIrip;
    final created = await runAction(
      context,
      () => vm.startCycle(widget.enrollmentId),
      done: plan.started ? 'New cycle started.' : 'Cycle 1 started.',
      where: 'Irip',
    );
    if (created != null && created.isNotEmpty && mounted) {
      setState(() {
        _viewedCycle = created.first.cycleNo;
        _selectedWeekId = created.first.id;
      });
      widget.onMutated();
    }
  }

  Future<void> _addNextWeek(AralIripStrandState s, {bool forcePicker = false}) async {
    final vm = vmsOf(context).aralIrip;
    int? targetId = forcePicker ? null : s.suggestion?.id;
    if (targetId == null || s.listDone || forcePicker) {
      final options = plan.targets.where((t) => t.strand == s.strand).toList();
      final picked = await pickOne<AralIripTarget>(
        context,
        title: s.listDone ? 'Pick a target to review' : 'Target for Week ${(s.latest?.weekNo ?? 0) + 1}',
        options: options,
        label: (t) => t.label,
      );
      if (picked == null || !mounted) return;
      targetId = picked.id;
    }
    final created = await runAction(
      context,
      () => vm.nextWeek(widget.enrollmentId, strand: s.strand, targetId: targetId),
      done: 'Week added.',
      where: 'Irip',
    );
    if (created != null && created.isNotEmpty && mounted) {
      setState(() {
        _viewedCycle = created.first.cycleNo;
        _selectedWeekId = created.first.id;
      });
      widget.onMutated();
    }
  }

  Future<void> _rateWeek(AralIripWeek w, AralIripStatus status) async {
    final vm = vmsOf(context).aralIrip;
    final updated = await runAction(
      context,
      () => vm.rate(w.id!, status),
      done: 'Rated ${_statusShortLabel(status).toLowerCase()}.',
      where: 'Irip',
    );
    if (updated != null && mounted) {
      setState(() => _selectedWeekId = updated.id);
      widget.onMutated();
    }
  }

  Future<void> _clearRating(AralIripWeek w) async {
    final vm = vmsOf(context).aralIrip;
    final updated = await runAction(
      context,
      () => vm.clearRating(w.id!),
      done: 'Rating cleared.',
      where: 'Irip',
    );
    if (updated != null && mounted) {
      widget.onMutated();
    }
  }

  Future<void> _editNotes(AralIripWeek w) async {
    final vm = vmsOf(context).aralIrip;
    final f = await askFields(
      context,
      title: 'Coaching notes · Cycle ${w.cycleNo}, Week ${w.weekNo}',
      fields: [
        FieldSpec('n', 'Notes', initial: w.notes ?? '', optional: true, multiline: true),
      ],
    );
    if (f == null || !mounted) return;
    final updated = await runAction(
      context,
      () => vm.setNotes(w.id!, f['n']!.isEmpty ? null : f['n']),
      done: 'Notes saved.',
      where: 'Irip',
    );
    if (updated != null && mounted) {
      widget.onMutated();
    }
  }

  Future<void> _changeTarget(AralIripWeek w) async {
    final vm = vmsOf(context).aralIrip;
    final options = plan.targets.where((t) => t.strand == w.strand).toList();
    final picked = await pickOne<AralIripTarget>(
      context,
      title: 'Change target · Week ${w.weekNo}',
      options: options,
      label: (t) => t.label,
    );
    if (picked == null || !mounted) return;
    final updated = await runAction(
      context,
      () => vm.changeTarget(w.id!, picked.id),
      done: 'Target updated.',
      where: 'Irip',
    );
    if (updated != null && mounted) {
      widget.onMutated();
    }
  }

  Future<void> _deleteWeek(AralIripWeek w) async {
    if (!await confirm(
          context,
          title: 'Delete Cycle ${w.cycleNo}, Week ${w.weekNo}?',
          action: 'Delete',
          destructive: true,
        ) ||
        !mounted) {
      return;
    }
    final vm = vmsOf(context).aralIrip;
    if (await runStep(context, () => vm.deleteWeek(w.id!), done: 'Week deleted.', where: 'Irip') && mounted) {
      setState(() => _selectedWeekId = null);
      widget.onMutated();
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    if (!plan.started) {
      return _NotStartedIripCard(
        plan: plan,
        onStartCycle: _startCycle,
      );
    }

    final cycles = _allCycles;
    final cycleNo = _effectiveCycle;
    final isCurrentCycle = cycleNo == plan.currentCycle;
    final cycleWeeks = plan.weeks.where((w) => w.cycleNo == cycleNo).toList();
    final selectedWeek = _resolveSelectedWeek(cycleWeeks);

    // Determine strands for the viewed cycle
    final viewedProgram = cycleWeeks.isEmpty ? plan.program : (plan.targetById[cycleWeeks.first.targetId]?.program ?? plan.program);
    final cycleStrands = viewedProgram?.strands ?? plan.strands.map((s) => s.strand).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Program changed banner (only if learner switched ARAL program mid-plan)
        if (plan.programChanged) ...[
          Container(
            padding: const EdgeInsets.fromLTRB(14, 10, 12, 10),
            decoration: BoxDecoration(
              color: _iripAmber(context).withValues(alpha: 0.10),
              borderRadius: BorderRadius.circular(BasaRadius.medium),
              border: Border.all(color: _iripAmber(context).withValues(alpha: 0.40)),
            ),
            child: Row(
              children: [
                Icon(Icons.swap_horiz_rounded, size: 18, color: _iripAmber(context)),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'Program changed to ${plan.program!.label}. Start Cycle ${plan.currentCycle + 1} to switch to the new target list.',
                    style: theme.textTheme.bodySmall?.copyWith(fontWeight: FontWeight.w600),
                  ),
                ),
                const SizedBox(width: 8),
                FilledButton(
                  onPressed: _startCycle,
                  style: FilledButton.styleFrom(minimumSize: const Size(0, 32), padding: const EdgeInsets.symmetric(horizontal: 12)),
                  child: Text('Start Cycle ${plan.currentCycle + 1}'),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
        ],

        // Cycle switcher & Next Cycle CTA bar
        Wrap(
          spacing: 8,
          runSpacing: 8,
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Wrap(
              spacing: 6,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                for (final c in cycles)
                  _PillFilter(
                    label: 'Cycle $c',
                    selected: c == cycleNo,
                    onTap: () => setState(() {
                      _viewedCycle = c;
                      _selectedWeekId = null;
                    }),
                  ),
                if (viewedProgram != null)
                  Padding(
                    padding: const EdgeInsets.only(left: 4),
                    child: Text(
                      viewedProgram.label,
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: colors.onSurfaceVariant,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
              ],
            ),
            if (plan.canStartCycle)
              FilledButton.icon(
                onPressed: _startCycle,
                icon: const Icon(Icons.play_arrow_rounded, size: 17),
                label: Text('Start Cycle ${plan.currentCycle + 1}'),
                style: FilledButton.styleFrom(
                  minimumSize: const Size(0, 34),
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                ),
              ),
          ],
        ),
        const SizedBox(height: 14),

        // Strand Roadmap Tracks (W1..W8)
        for (var idx = 0; idx < cycleStrands.length; idx++) ...[
          if (idx > 0) const SizedBox(height: 10),
          () {
            final strand = cycleStrands[idx];
            final strandState = isCurrentCycle
                ? plan.strands.where((s) => s.strand == strand).firstOrNull
                : null;
            final strandWeeks = cycleWeeks.where((w) => w.strand == strand).toList()
              ..sort((a, b) => a.weekNo.compareTo(b.weekNo));
            final totalSlots = strandState?.cycleLength ??
                (strandWeeks.isEmpty ? 8 : (strandWeeks.last.weekNo > 8 ? strandWeeks.last.weekNo : 8));

            return _StrandRoadmapCard(
              strand: strand,
              strandState: strandState,
              weeks: strandWeeks,
              totalSlots: totalSlots,
              isCurrentCycle: isCurrentCycle,
              programChanged: plan.programChanged,
              selectedWeekId: selectedWeek?.id,
              onSelectWeek: (w) => setState(() => _selectedWeekId = w.id),
              onAddNextWeek: strandState == null ? null : () => _addNextWeek(strandState),
            );
          }(),
        ],

        // Active Week Coaching Card
        if (selectedWeek != null) ...[
          const SizedBox(height: 14),
          _ActiveWeekCoachingCard(
            week: selectedWeek,
            target: plan.targetById[selectedWeek.targetId],
            strandState: isCurrentCycle
                ? plan.strands.where((s) => s.strand == selectedWeek.strand).firstOrNull
                : null,
            isLatestInStrand: _isLatestInStrand(selectedWeek),
            isCurrentCycle: isCurrentCycle,
            programChanged: plan.programChanged,
            onRate: (status) => _rateWeek(selectedWeek, status),
            onClearRating: () => _clearRating(selectedWeek),
            onEditNotes: () => _editNotes(selectedWeek),
            onChangeTarget: () => _changeTarget(selectedWeek),
            onDeleteWeek: () => _deleteWeek(selectedWeek),
            onAddSuggestedNext: (s) => _addNextWeek(s),
            onPickDifferentNext: (s) => _addNextWeek(s, forcePicker: true),
          ),
        ],

        // Compact single-line Rating Legend footer
        const SizedBox(height: 12),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            color: colors.surfaceContainer.withValues(alpha: 0.45),
            borderRadius: BorderRadius.circular(BasaRadius.small),
            border: Border.all(color: colors.outlineVariant.withValues(alpha: 0.4)),
          ),
          child: Wrap(
            spacing: 14,
            runSpacing: 4,
            children: [
              for (final st in AralIripStatus.values)
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      st.symbol,
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: _statusColor(context, st),
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                    const SizedBox(width: 5),
                    Text(
                      switch (st) {
                        AralIripStatus.observed => 'Observed (advance)',
                        AralIripStatus.partial => 'Partial (practice)',
                        AralIripStatus.notObserved => 'Not observed (reteach)',
                      },
                      style: theme.textTheme.labelSmall?.copyWith(color: colors.onSurfaceVariant),
                    ),
                  ],
                ),
            ],
          ),
        ),
      ],
    );
  }
}

class _NotStartedIripCard extends StatelessWidget {
  final AralIripPlan plan;
  final VoidCallback onStartCycle;

  const _NotStartedIripCard({required this.plan, required this.onStartCycle});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final program = plan.program!;
    final cycleLen = plan.strands.isEmpty ? 8 : plan.strands.first.cycleLength;

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: colors.surfaceContainer.withValues(alpha: 0.5),
        borderRadius: BorderRadius.circular(BasaRadius.medium),
        border: Border.all(color: colors.outlineVariant.withValues(alpha: 0.6)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 36,
                height: 36,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: colors.primaryContainer.withValues(alpha: 0.5),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(Icons.flag_outlined, size: 19, color: colors.primary),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Ready to begin Cycle 1',
                      style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w900),
                    ),
                    Text(
                      '${program.label} · $cycleLen-week intervention cycle',
                      style: theme.textTheme.labelSmall?.copyWith(color: colors.onSurfaceVariant),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            'Starting Cycle 1 pre-assigns Week 1 with the first reading target for each strand. Rate each week to unlock BASA\'s suggested next target.',
            style: theme.textTheme.bodySmall?.copyWith(color: colors.onSurfaceVariant),
          ),
          if (plan.targets.isNotEmpty) ...[
            const SizedBox(height: 12),
            for (final strand in program.strands)
              () {
                final first = plan.targets.where((t) => t.strand == strand).firstOrNull;
                if (first == null) return const SizedBox.shrink();
                return Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
                    decoration: BoxDecoration(
                      color: colors.surfaceContainerLow,
                      borderRadius: BorderRadius.circular(BasaRadius.small),
                      border: Border.all(color: colors.outlineVariant.withValues(alpha: 0.55)),
                    ),
                    child: Row(
                      children: [
                        Text(
                          'WEEK 1 · ${_strandLabel(strand).toUpperCase()}',
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: colors.primary,
                            fontWeight: FontWeight.w800,
                            fontSize: 10,
                            letterSpacing: 0.6,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            first.label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodySmall?.copyWith(fontWeight: FontWeight.w700),
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              }(),
          ],
          const SizedBox(height: 14),
          FilledButton.icon(
            onPressed: onStartCycle,
            icon: const Icon(Icons.play_arrow_rounded, size: 18),
            label: const Text('Start Cycle 1'),
          ),
        ],
      ),
    );
  }
}

class _StrandRoadmapCard extends StatelessWidget {
  final AralIripStrand strand;
  final AralIripStrandState? strandState;
  final List<AralIripWeek> weeks;
  final int totalSlots;
  final bool isCurrentCycle;
  final bool programChanged;
  final int? selectedWeekId;
  final ValueChanged<AralIripWeek> onSelectWeek;
  final VoidCallback? onAddNextWeek;

  const _StrandRoadmapCard({
    required this.strand,
    required this.strandState,
    required this.weeks,
    required this.totalSlots,
    required this.isCurrentCycle,
    required this.programChanged,
    required this.selectedWeekId,
    required this.onSelectWeek,
    required this.onAddNextWeek,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final weekByNo = {for (final w in weeks) w.weekNo: w};
    final latestNo = weeks.isEmpty ? 0 : weeks.last.weekNo;
    final canAddNext = isCurrentCycle &&
        !programChanged &&
        strandState != null &&
        !strandState!.awaitingRating &&
        !strandState!.cycleDone &&
        onAddNextWeek != null;

    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      decoration: BoxDecoration(
        color: colors.surfaceContainer.withValues(alpha: 0.45),
        borderRadius: BorderRadius.circular(BasaRadius.medium),
        border: Border.all(color: colors.outlineVariant.withValues(alpha: 0.6)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      _strandLabel(strand).toUpperCase(),
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: colors.primary,
                        fontWeight: FontWeight.w900,
                        letterSpacing: 0.8,
                      ),
                    ),
                    Text(
                      'Week $latestNo of $totalSlots',
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: colors.onSurfaceVariant,
                        fontWeight: FontWeight.w700,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                ),
              ),
              if (canAddNext)
                OutlinedButton.icon(
                  onPressed: onAddNextWeek,
                  icon: const Icon(Icons.add_rounded, size: 15),
                  label: Text('Add W${latestNo + 1}'),
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(0, 28),
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    visualDensity: VisualDensity.compact,
                    textStyle: theme.textTheme.labelSmall?.copyWith(fontWeight: FontWeight.w800),
                  ),
                )
              else if (isCurrentCycle && strandState?.awaitingRating == true)
                Text(
                  'Rate W$latestNo first',
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: _iripAmber(context),
                    fontWeight: FontWeight.w700,
                  ),
                )
              else if (isCurrentCycle && strandState?.cycleDone == true)
                Text(
                  'Cycle complete',
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: colors.tertiary,
                    fontWeight: FontWeight.w800,
                  ),
                ),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 7,
            runSpacing: 7,
            children: [
              for (var wNo = 1; wNo <= totalSlots; wNo++)
                () {
                  final w = weekByNo[wNo];
                  final isSelected = w != null && w.id == selectedWeekId;
                  if (w == null) {
                    return Container(
                      width: 54,
                      height: 44,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: colors.surfaceContainerLow.withValues(alpha: 0.45),
                        borderRadius: BorderRadius.circular(BasaRadius.small),
                        border: Border.all(color: colors.outlineVariant.withValues(alpha: 0.32)),
                      ),
                      child: Text(
                        'W$wNo',
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: colors.onSurfaceVariant.withValues(alpha: 0.55),
                          fontWeight: FontWeight.w600,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    );
                  }

                  final tint = w.isRated ? _statusColor(context, w.status) : _iripAmber(context);
                  final symbol = w.isRated ? w.status!.symbol : '•';
                  return Material(
                    color: isSelected
                        ? colors.primaryContainer.withValues(alpha: 0.42)
                        : (w.isRated ? tint.withValues(alpha: 0.09) : colors.surfaceContainerLow),
                    borderRadius: BorderRadius.circular(BasaRadius.small),
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(
                      onTap: () => onSelectWeek(w),
                      child: Container(
                        width: 54,
                        height: 44,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(BasaRadius.small),
                          border: Border.all(
                            color: isSelected
                                ? colors.primary
                                : (w.isRated ? tint.withValues(alpha: 0.40) : colors.outlineVariant.withValues(alpha: 0.7)),
                            width: isSelected ? 1.6 : 1,
                          ),
                        ),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Text(
                              'W$wNo',
                              style: theme.textTheme.labelSmall?.copyWith(
                                fontSize: 10,
                                color: isSelected ? colors.primary : colors.onSurfaceVariant,
                                fontWeight: FontWeight.w800,
                                fontFeatures: const [FontFeature.tabularFigures()],
                              ),
                            ),
                            Text(
                              symbol,
                              style: theme.textTheme.labelMedium?.copyWith(
                                height: 1.15,
                                color: tint,
                                fontWeight: FontWeight.w900,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  );
                }(),
            ],
          ),
        ],
      ),
    );
  }
}

class _ActiveWeekCoachingCard extends StatelessWidget {
  final AralIripWeek week;
  final AralIripTarget? target;
  final AralIripStrandState? strandState;
  final bool isLatestInStrand;
  final bool isCurrentCycle;
  final bool programChanged;
  final ValueChanged<AralIripStatus> onRate;
  final VoidCallback onClearRating;
  final VoidCallback onEditNotes;
  final VoidCallback onChangeTarget;
  final VoidCallback onDeleteWeek;
  final ValueChanged<AralIripStrandState> onAddSuggestedNext;
  final ValueChanged<AralIripStrandState> onPickDifferentNext;

  const _ActiveWeekCoachingCard({
    required this.week,
    required this.target,
    required this.strandState,
    required this.isLatestInStrand,
    required this.isCurrentCycle,
    required this.programChanged,
    required this.onRate,
    required this.onClearRating,
    required this.onEditNotes,
    required this.onChangeTarget,
    required this.onDeleteWeek,
    required this.onAddSuggestedNext,
    required this.onPickDifferentNext,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final t = target;
    final showNextStep = isCurrentCycle &&
        !programChanged &&
        isLatestInStrand &&
        week.isRated &&
        strandState != null &&
        !strandState!.cycleDone;

    return Container(
      decoration: BoxDecoration(
        color: colors.surfaceContainerLow,
        borderRadius: BorderRadius.circular(BasaRadius.medium),
        border: Border.all(color: colors.outlineVariant.withValues(alpha: 0.75)),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Top strip: Week identity + management actions
          Container(
            color: colors.surfaceContainer,
            padding: const EdgeInsets.fromLTRB(14, 10, 10, 10),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'CYCLE ${week.cycleNo} · WEEK ${week.weekNo} · ${_strandLabel(week.strand).toUpperCase()}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: colors.primary,
                          fontWeight: FontWeight.w900,
                          letterSpacing: 0.7,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        week.ratedOn != null ? 'Rated on ${week.ratedOn}' : 'Awaiting weekly rating',
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: week.isRated ? colors.onSurfaceVariant : _iripAmber(context),
                          fontWeight: week.isRated ? FontWeight.w500 : FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ),
                if (!week.isRated)
                  TextButton.icon(
                    onPressed: onChangeTarget,
                    icon: const Icon(Icons.swap_vert_rounded, size: 16),
                    label: const Text('Change target'),
                    style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
                  ),
                if (isLatestInStrand)
                  IconButton(
                    tooltip: 'Delete week ${week.weekNo}',
                    onPressed: onDeleteWeek,
                    icon: Icon(Icons.delete_outline_rounded, size: 18, color: colors.onSurfaceVariant),
                    visualDensity: VisualDensity.compact,
                  ),
              ],
            ),
          ),
          Divider(height: 1, color: colors.outlineVariant.withValues(alpha: 0.45)),

          // Curriculum Target Details
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  t?.label ?? 'Target #${week.targetId} (not on this device)',
                  style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w900),
                ),
                if (t != null && t.program == AralIripProgram.basicKs23) ...[
                  if ((t.letterFocus ?? '').trim().isNotEmpty || (t.sightWords ?? '').trim().isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      children: [
                        if ((t.letterFocus ?? '').trim().isNotEmpty)
                          _CurriculumChip(label: 'Letter focus', value: t.letterFocus!.trim()),
                        if ((t.sightWords ?? '').trim().isNotEmpty)
                          _CurriculumChip(label: 'Sight words', value: t.sightWords!.trim()),
                      ],
                    ),
                  ],
                ] else if (t != null && t.skillList.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  for (final sk in t.skillList)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 3),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('•  ', style: theme.textTheme.bodySmall?.copyWith(color: colors.primary, fontWeight: FontWeight.w900)),
                          Expanded(
                            child: Text(
                              sk,
                              style: theme.textTheme.bodySmall?.copyWith(color: colors.onSurfaceVariant),
                            ),
                          ),
                        ],
                      ),
                    ),
                ],

                const SizedBox(height: 14),
                Text(
                  'WEEKLY RATING',
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: colors.onSurfaceVariant,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.7,
                  ),
                ),
                const SizedBox(height: 7),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    for (final st in AralIripStatus.values)
                      () {
                        final selected = week.status == st;
                        final accent = _statusColor(context, st);
                        return Material(
                          color: selected ? accent.withValues(alpha: 0.12) : colors.surfaceContainer,
                          borderRadius: BorderRadius.circular(BasaRadius.small),
                          clipBehavior: Clip.antiAlias,
                          child: InkWell(
                            onTap: () => onRate(st),
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(BasaRadius.small),
                                border: Border.all(
                                  color: selected
                                      ? accent.withValues(alpha: 0.55)
                                      : colors.outlineVariant.withValues(alpha: 0.65),
                                  width: selected ? 1.4 : 1,
                                ),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    st.symbol,
                                    style: theme.textTheme.labelMedium?.copyWith(
                                      color: selected ? accent : colors.onSurfaceVariant,
                                      fontWeight: FontWeight.w900,
                                    ),
                                  ),
                                  const SizedBox(width: 6),
                                  Text(
                                    _statusShortLabel(st),
                                    style: theme.textTheme.labelMedium?.copyWith(
                                      color: selected ? accent : colors.onSurface,
                                      fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        );
                      }(),
                    if (week.isRated && isLatestInStrand)
                      TextButton(
                        onPressed: onClearRating,
                        style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
                        child: const Text('Clear'),
                      ),
                  ],
                ),

                // Coaching notes
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.fromLTRB(12, 9, 8, 9),
                  decoration: BoxDecoration(
                    color: colors.surfaceContainer.withValues(alpha: 0.5),
                    borderRadius: BorderRadius.circular(BasaRadius.small),
                    border: Border.all(color: colors.outlineVariant.withValues(alpha: 0.45)),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child: Icon(Icons.sticky_note_2_outlined, size: 16, color: colors.onSurfaceVariant),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          (week.notes ?? '').trim().isNotEmpty
                              ? week.notes!.trim()
                              : 'No coaching notes for Week ${week.weekNo} yet.',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: (week.notes ?? '').trim().isNotEmpty
                                ? colors.onSurface
                                : colors.onSurfaceVariant,
                            fontStyle: (week.notes ?? '').trim().isNotEmpty ? FontStyle.normal : FontStyle.italic,
                          ),
                        ),
                      ),
                      TextButton(
                        onPressed: onEditNotes,
                        style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
                        child: Text((week.notes ?? '').trim().isNotEmpty ? 'Edit notes' : 'Add note'),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),

          // Suggested Next Week Action Strip
          if (showNextStep) ...[
            Divider(height: 1, color: colors.outlineVariant.withValues(alpha: 0.45)),
            Container(
              color: colors.surfaceContainer.withValues(alpha: 0.55),
              padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
              child: Wrap(
                spacing: 10,
                runSpacing: 8,
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 420),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          strandState!.listDone ? 'ALL TARGETS OBSERVED' : 'SUGGESTED NEXT TARGET',
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: colors.primary,
                            fontWeight: FontWeight.w800,
                            fontSize: 10,
                            letterSpacing: 0.6,
                          ),
                        ),
                        Text(
                          strandState!.listDone
                              ? 'Every target on the list is observed — pick one to review.'
                              : (strandState!.suggestion?.label ?? 'Pick next target'),
                          style: theme.textTheme.bodySmall?.copyWith(fontWeight: FontWeight.w700),
                        ),
                      ],
                    ),
                  ),
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      if (!strandState!.listDone && strandState!.suggestion != null) ...[
                        OutlinedButton(
                          onPressed: () => onPickDifferentNext(strandState!),
                          style: OutlinedButton.styleFrom(
                            minimumSize: const Size(0, 32),
                            padding: const EdgeInsets.symmetric(horizontal: 11),
                          ),
                          child: const Text('Pick another'),
                        ),
                        FilledButton.icon(
                          onPressed: () => onAddSuggestedNext(strandState!),
                          icon: const Icon(Icons.add_rounded, size: 16),
                          label: Text('Add Week ${week.weekNo + 1}'),
                          style: FilledButton.styleFrom(
                            minimumSize: const Size(0, 32),
                            padding: const EdgeInsets.symmetric(horizontal: 12),
                          ),
                        ),
                      ] else
                        FilledButton.icon(
                          onPressed: () => onPickDifferentNext(strandState!),
                          icon: const Icon(Icons.playlist_add_rounded, size: 16),
                          label: Text('Pick target for W${week.weekNo + 1}'),
                          style: FilledButton.styleFrom(
                            minimumSize: const Size(0, 32),
                            padding: const EdgeInsets.symmetric(horizontal: 12),
                          ),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _CurriculumChip extends StatelessWidget {
  final String label;
  final String value;

  const _CurriculumChip({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: colors.surfaceContainer.withValues(alpha: 0.75),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: colors.outlineVariant.withValues(alpha: 0.55)),
      ),
      child: RichText(
        text: TextSpan(
          style: theme.textTheme.labelSmall?.copyWith(color: colors.onSurfaceVariant),
          children: [
            TextSpan(text: '$label: ', style: const TextStyle(fontWeight: FontWeight.w800)),
            TextSpan(text: value, style: TextStyle(color: colors.onSurface, fontWeight: FontWeight.w600)),
          ],
        ),
      ),
    );
  }
}
