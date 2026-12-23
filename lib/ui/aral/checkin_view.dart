// lib/ui/aral/checkin_view.dart
// Check-ins (docs/handoff/screens/aral.md):
// - [CheckinsHubScreen]: dedicated ARAL Checkpoint Tracker & Scoring Workbench
//   (defaults to eligible KS2-KS3 learners alphabetized A-Z, S16 & S32
//   milestone matrix on left, live Checkpoint Journey inspector on right,
//   static desktop frame where only inner containers scroll, Excel export via
//   TableExportViewModel.xlsx).
// - [CheckinView]: 2-step checkpoint journey embedded inside LearnerAralScreen.
// - [CheckinScreen]: calm Assessor Scoring Console with pinned live score
//   header, per-part pass breakdown, completion progress bar, and structured
//   item cards.
import 'package:flutter/material.dart';

import '../../core/models/aral_checkin.dart';
import '../../core/models/aral_enrollment.dart';
import '../../core/models/export_table.dart';
import '../../core/models/region.dart';
import '../../core/models/school.dart';
import '../../viewmodels/aral_checkin_viewmodel.dart';
import '../common/pickers.dart';
import '../common/screen_kit.dart';
import '../common/signed_in_user.dart';
import '../theme/basa_theme.dart';
import 'aral_common.dart';
import 'learner_aral_screen.dart';

Color _amberAccent(BuildContext context) {
  final dark = Theme.of(context).brightness == Brightness.dark;
  return HSLColor.fromAHSL(1, 42, dark ? 0.88 : 0.84, dark ? 0.62 : 0.40).toColor();
}

enum _CheckinStatusFilter {
  all('All'),
  notTaken('Not taken'),
  inProgress('In progress'),
  notMet('Not met'),
  met('Met');

  final String label;
  const _CheckinStatusFilter(this.label);
}

class _LearnerCheckinRow {
  final AralEnrollment enrollment;
  final String name;
  final String? className;
  final AralLearnerCheckins? checkins;

  const _LearnerCheckinRow({
    required this.enrollment,
    required this.name,
    required this.className,
    required this.checkins,
  });

  bool get hasTools => enrollment.track != null;
  AralCheckinResult? get after16 => checkins?.latestAt(16);
  AralCheckinResult? get after32 => checkins?.latestAt(32);

  AralCheckinResult? get latestResult => after32 ?? after16;

  bool matchesStatus(_CheckinStatusFilter filter) {
    if (filter == _CheckinStatusFilter.all) return true;
    if (!hasTools) return false;
    final r16 = after16;
    final r32 = after32;
    return switch (filter) {
      _CheckinStatusFilter.all => true,
      _CheckinStatusFilter.notTaken => r16 == null && r32 == null,
      _CheckinStatusFilter.inProgress => (r16 != null && !r16.complete) || (r32 != null && !r32.complete),
      _CheckinStatusFilter.notMet =>
        (r16 != null && r16.complete && !r16.passed) || (r32 != null && r32.complete && !r32.passed),
      _CheckinStatusFilter.met => (r32 != null && r32.complete && r32.passed) ||
          (r32 == null && r16 != null && r16.complete && r16.passed),
    };
  }
}

class _CheckinsHubPayload {
  final List<_LearnerCheckinRow> rows;
  final int passPct;
  final int cp1Session;
  final int cp2Session;
  final School? school;

  const _CheckinsHubPayload({
    required this.rows,
    required this.passPct,
    required this.cp1Session,
    required this.cp2Session,
    required this.school,
  });
}

/// Dedicated Check-ins Hub screen opened from the Home screen.
class CheckinsHubScreen extends StatefulWidget {
  const CheckinsHubScreen({super.key});

  @override
  State<CheckinsHubScreen> createState() => _CheckinsHubScreenState();
}

class _CheckinsHubScreenState extends State<CheckinsHubScreen> {
  String? _year;
  int _reload = 0;
  int? _selectedEnrollmentId;

  String _search = '';
  String _classFilter = 'all'; // 'all', 'waiting', or className
  String _programFilter = 'all'; // 'all' or programLabel
  _CheckinStatusFilter _statusFilter = _CheckinStatusFilter.all;
  bool _showNoToolLearners = false;
  bool _exporting = false;

  final ScrollController _tableScroll = ScrollController();
  final ScrollController _inspectorScroll = ScrollController();

  @override
  void dispose() {
    _tableScroll.dispose();
    _inspectorScroll.dispose();
    super.dispose();
  }

  bool get _hasActiveFilters =>
      _search.trim().isNotEmpty ||
      _classFilter != 'all' ||
      _programFilter != 'all' ||
      _statusFilter != _CheckinStatusFilter.all;

  void _resetFilters() => setState(() {
        _search = '';
        _classFilter = 'all';
        _programFilter = 'all';
        _statusFilter = _CheckinStatusFilter.all;
      });

  Future<void> _startCheckin(int enrollmentId, int checkpoint) async {
    final vm = vmsOf(context).aralCheckin;
    final c = await runAction(context, () => vm.startCheckin(enrollmentId, checkpoint), where: 'Checkin');
    if (c?.id != null && mounted) await _openCheckin(c!.id!);
  }

  Future<void> _openCheckin(int checkinId) async {
    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => CheckinScreen(checkinId: checkinId)));
    if (mounted) setState(() => _reload++);
  }

  Future<void> _exportExcel(_CheckinsHubPayload payload, List<_LearnerCheckinRow> rows) async {
    if (_exporting) return;
    if (rows.isEmpty) {
      showNote(context, 'No learners to export for the current filters.');
      return;
    }
    final tableExport = vmsOf(context).tableExport;
    final filters = <String>[
      'Pass cut-off: ${payload.passPct}%',
      if (_classFilter != 'all') 'Class: ${_classFilter == 'waiting' ? 'Waiting for class' : _classFilter}',
      if (_programFilter != 'all') 'Program: $_programFilter',
      if (_statusFilter != _CheckinStatusFilter.all) 'Status: ${_statusFilter.label}',
      if (_search.trim().isNotEmpty) 'Search: ${_search.trim()}',
    ];

    String statusStr(AralCheckinResult? r, bool hasTools) {
      if (!hasTools) return 'No check-in form';
      if (r == null) return 'Not taken';
      if (!r.complete) return 'In progress (${r.score.answered}/${r.score.total})';
      return r.passed ? 'Met (${r.score.wholePercent}%)' : 'Not met (${r.score.wholePercent}%)';
    }

    final table = ExportTable(
      'ARAL Check-ins',
      school: payload.school?.schoolName,
      schoolYear: _year,
      filters: filters,
      columns: [
        const ExportColumn('Learner'),
        const ExportColumn('ARAL Class'),
        const ExportColumn('Program'),
        ExportColumn('Session ${payload.cp1Session} Status'),
        ExportColumn('Session ${payload.cp1Session} %', kind: ExportColumnKind.number),
        ExportColumn('Session ${payload.cp2Session} Status'),
        ExportColumn('Session ${payload.cp2Session} %', kind: ExportColumnKind.number),
        const ExportColumn('Cut-off %', kind: ExportColumnKind.number),
      ],
      rows: [
        for (final r in rows)
          [
            r.name,
            r.className ?? 'Waiting for class',
            aralProgramLabel(r.enrollment),
            statusStr(r.after16, r.hasTools),
            r.after16?.score.wholePercent,
            statusStr(r.after32, r.hasTools),
            r.after32?.score.wholePercent,
            payload.passPct,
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
      where: 'CheckinsHub.exportExcel',
    );
    if (!mounted) return;
    setState(() => _exporting = false);
    if (path != null) await showSaved(context, path);
  }

  String _buildEyebrow(School? school) {
    if (school == null) return 'ARAL-READING · CHECKPOINT TRACKER';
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
        title: const Text('Check-ins'),
        actions: [
          IconButton(
            tooltip: 'Refresh check-ins',
            icon: const Icon(Icons.refresh_rounded),
            onPressed: () => setState(() => _reload++),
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
                _InitialCheckinsYearCard(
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

          final loadView = LoadView<_CheckinsHubPayload>(
            where: 'CheckinsHub',
            reloadKey: '$_year-$_reload',
            loadingLabel: 'Loading check-in progress…',
            load: (vms) async {
              final list = admin && schoolId != null
                  ? await vms.aral.schoolRoster(schoolId: schoolId, schoolYear: _year)
                  : await vms.aral.tutorRoster(tutorId: me?.id, schoolYear: _year);
              final active = list.where((e) => e.status == AralStatus.active).toList();
              final names = await vms.aralSession.learnerNames(active);
              final classNames = schoolId == null ? const <int, String>{} : await vms.aral.classNames(schoolId);

              var passPct = 75;
              var cp1 = 16;
              var cp2 = 32;
              if (schoolId != null) {
                try {
                  passPct = (await vms.aralCheckin.localSettings(schoolId)).passPct;
                } catch (_) {}
                try {
                  final after = (await vms.aralCheckin.localRuleSettings(schoolId)).checkinAfterSessions;
                  if (after.isNotEmpty) cp1 = after.first;
                  if (after.length > 1) cp2 = after[1];
                } catch (_) {}
              }

              final rows = <_LearnerCheckinRow>[];
              for (final e in active) {
                AralLearnerCheckins? lc;
                if (e.track != null && e.id != null) {
                  try {
                    lc = await vms.aralCheckin.learnerCheckins(e.id!);
                  } catch (_) {}
                }
                rows.add(_LearnerCheckinRow(
                  enrollment: e,
                  name: names[e.studentId] ?? 'Learner ${e.studentId}',
                  className: e.classId == null ? null : classNames[e.classId!],
                  checkins: lc,
                ));
              }
              rows.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));

              School? school;
              if (schoolId != null) {
                try {
                  school = (await vms.school.localSchools()).where((s) => s.id == schoolId).firstOrNull;
                } catch (_) {}
              }
              return _CheckinsHubPayload(
                rows: rows,
                passPct: passPct,
                cp1Session: cp1,
                cp2Session: cp2,
                school: school,
              );
            },
            builder: (context, payload, _) {
              final theme = Theme.of(context);
              final colors = theme.colorScheme;

              final allRows = payload.rows;
              final eligibleRows = allRows.where((r) => r.hasTools).toList();
              final noToolCount = allRows.length - eligibleRows.length;

              // Auto-show all rows only if there are 0 KS2-3 learners, or when toggled on.
              final showNoTools = _showNoToolLearners || eligibleRows.isEmpty;
              final scopeRows = showNoTools ? allRows : eligibleRows;

              final classOptions = ({
                for (final r in scopeRows)
                  if (r.className != null) r.className!,
              }).toList()
                ..sort();
              final hasWaiting = scopeRows.any((r) => r.className == null);
              final programOptions = ({for (final r in scopeRows) aralProgramLabel(r.enrollment)}).toList()..sort();

              final filtered = scopeRows.where((r) {
                if (_classFilter == 'waiting' && r.className != null) return false;
                if (_classFilter != 'all' && _classFilter != 'waiting' && r.className != _classFilter) return false;
                if (_programFilter != 'all' && aralProgramLabel(r.enrollment) != _programFilter) return false;
                if (!r.matchesStatus(_statusFilter)) return false;
                return matchesSearch(_search, [r.name, r.className, aralProgramLabel(r.enrollment)]);
              }).toList();

              final selectedRow = filtered.isEmpty
                  ? null
                  : filtered.where((r) => r.enrollment.id == _selectedEnrollmentId).firstOrNull ?? filtered.first;

              // Funnel stats over eligible KS2-3 learners
              final s16Taken = eligibleRows.where((r) => r.after16 != null).length;
              final s16Met = eligibleRows.where((r) => r.after16 != null && r.after16!.complete && r.after16!.passed).length;
              final s32Taken = eligibleRows.where((r) => r.after32 != null).length;
              final s32Met = eligibleRows.where((r) => r.after32 != null && r.after32!.complete && r.after32!.passed).length;

              final metCount = eligibleRows.where((r) => r.matchesStatus(_CheckinStatusFilter.met)).length;
              final notMetCount = eligibleRows.where((r) => r.matchesStatus(_CheckinStatusFilter.notMet)).length;
              final inProgCount = eligibleRows.where((r) => r.matchesStatus(_CheckinStatusFilter.inProgress)).length;
              final notTakenCount = eligibleRows.where((r) => r.matchesStatus(_CheckinStatusFilter.notTaken)).length;
              final assessedCount = eligibleRows.length - notTakenCount;
              final assessedPct = eligibleRows.isEmpty ? 0 : ((assessedCount / eligibleRows.length) * 100).round();

              final summaryCard = eligibleRows.isEmpty
                  ? null
                  : BasaDistributionSummaryCard(
                      heroValue: '$assessedCount/${eligibleRows.length}',
                      badgeLabel: '$assessedPct% taken',
                      badgeTone: assessedPct == 100 ? StatusTone.good : StatusTone.neutral,
                      badgeIcon: assessedPct == 100
                          ? Icons.check_circle_outline_rounded
                          : Icons.checklist_outlined,
                      stats: [
                        BasaDistributionStat(value: '${eligibleRows.length}', label: 'Eligible (KS2–3)'),
                        BasaDistributionStat(value: '${payload.passPct}%', label: 'Pass Cut-off'),
                      ],
                      footnote: 'S${payload.cp1Session}: $s16Taken taken ($s16Met met) · S${payload.cp2Session}: $s32Taken taken ($s32Met met)',
                      distributionTitle: 'CHECKPOINT OUTCOME DISTRIBUTION',
                      calloutText: notMetCount > 0 ? '$notMetCount not met' : null,
                      calloutColor: colors.error,
                      totalCount: eligibleRows.length,
                      segments: [
                        BasaDistributionSegment(
                          label: 'Met',
                          count: metCount,
                          color: colors.tertiary,
                          selected: _statusFilter == _CheckinStatusFilter.met,
                          onTap: () => setState(() => _statusFilter =
                              _statusFilter == _CheckinStatusFilter.met ? _CheckinStatusFilter.all : _CheckinStatusFilter.met),
                        ),
                        BasaDistributionSegment(
                          label: 'In progress',
                          count: inProgCount,
                          color: _amberAccent(context),
                          selected: _statusFilter == _CheckinStatusFilter.inProgress,
                          onTap: () => setState(() => _statusFilter = _statusFilter == _CheckinStatusFilter.inProgress
                              ? _CheckinStatusFilter.all
                              : _CheckinStatusFilter.inProgress),
                          showZero: false,
                        ),
                        BasaDistributionSegment(
                          label: 'Not met',
                          count: notMetCount,
                          color: colors.error,
                          emphasisColor: notMetCount > 0 ? colors.error : null,
                          selected: _statusFilter == _CheckinStatusFilter.notMet,
                          onTap: () => setState(() => _statusFilter = _statusFilter == _CheckinStatusFilter.notMet
                              ? _CheckinStatusFilter.all
                              : _CheckinStatusFilter.notMet),
                        ),
                        BasaDistributionSegment(
                          label: 'Not taken',
                          count: notTakenCount,
                          color: colors.outline,
                          barColor: colors.surfaceContainerHighest,
                          selected: _statusFilter == _CheckinStatusFilter.notTaken,
                          onTap: () => setState(() => _statusFilter = _statusFilter == _CheckinStatusFilter.notTaken
                              ? _CheckinStatusFilter.all
                              : _CheckinStatusFilter.notTaken),
                          showZero: false,
                        ),
                      ],
                    );

              // 1. Borderless Header + Funnel Summary
              final header = LayoutBuilder(
                builder: (context, box) {
                  final compact = box.maxWidth < 800;
                  final heading = Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _buildEyebrow(payload.school),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: colors.primary,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 0.9,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Wrap(
                        spacing: 10,
                        runSpacing: 6,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            'Check-ins',
                            style: (compact ? theme.textTheme.headlineSmall : theme.textTheme.headlineMedium)
                                ?.copyWith(fontWeight: FontWeight.w800, letterSpacing: -0.3),
                          ),
                          StatusChip(
                            'Pass cut-off ${payload.passPct}% · S${payload.cp1Session} & S${payload.cp2Session}',
                            tone: StatusTone.neutral,
                            shrink: true,
                          ),
                          if (noToolCount > 0 && eligibleRows.isNotEmpty)
                            InkWell(
                              borderRadius: BorderRadius.circular(999),
                              onTap: () => setState(() => _showNoToolLearners = !_showNoToolLearners),
                              child: Container(
                                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                                decoration: BoxDecoration(
                                  color: _showNoToolLearners
                                      ? colors.primaryContainer.withValues(alpha: 0.65)
                                      : colors.surfaceContainer,
                                  borderRadius: BorderRadius.circular(999),
                                  border: Border.all(
                                    color: _showNoToolLearners
                                        ? colors.primary.withValues(alpha: 0.6)
                                        : colors.outlineVariant.withValues(alpha: 0.7),
                                  ),
                                ),
                                child: Text(
                                  _showNoToolLearners
                                      ? 'Showing $noToolCount KS1 / Foundational'
                                      : '$noToolCount KS1 / Foundational hidden',
                                  style: theme.textTheme.labelSmall?.copyWith(
                                    color: _showNoToolLearners ? colors.onPrimaryContainer : colors.onSurfaceVariant,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 5),
                      Wrap(
                        spacing: 12,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          _FunnelPair('${eligibleRows.length}', 'Eligible (KS2–3)'),
                          _SepDot(),
                          _FunnelPair('$s16Taken/${eligibleRows.length}', 'S${payload.cp1Session} taken ($s16Met Met)'),
                          _SepDot(),
                          _FunnelPair('$s32Taken/${eligibleRows.length}', 'S${payload.cp2Session} taken ($s32Met Met)'),
                        ],
                      ),
                    ],
                  );

                  final controls = Wrap(
                    spacing: 10,
                    runSpacing: 10,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      SizedBox(
                        width: compact ? 156 : 168,
                        child: SchoolYearPicker(
                          value: _year,
                          onChanged: (y) => setState(() {
                            _year = y;
                            _selectedEnrollmentId = null;
                            _classFilter = 'all';
                            _programFilter = 'all';
                          }),
                        ),
                      ),
                      OutlinedButton.icon(
                        onPressed: _exporting || filtered.isEmpty ? null : () => _exportExcel(payload, filtered),
                        icon: _exporting
                            ? const SizedBox(width: 15, height: 15, child: CircularProgressIndicator(strokeWidth: 2))
                            : const Icon(Icons.table_view_outlined, size: 18),
                        label: Text(_exporting ? 'Exporting…' : 'Export to Excel'),
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size(0, 42),
                          padding: const EdgeInsets.symmetric(horizontal: 13),
                        ),
                      ),
                    ],
                  );

                  if (compact) {
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [heading, const SizedBox(height: 12), controls],
                    );
                  }
                  return Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Expanded(child: heading),
                      const SizedBox(width: 16),
                      controls,
                    ],
                  );
                },
              );

              // 2. Filter Bar (Search + Class + Program + Status Chips)
              final filterBar = Material(
                color: colors.surfaceContainerLow,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(BasaRadius.medium),
                  side: BorderSide(color: colors.outlineVariant.withValues(alpha: 0.65)),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  child: LayoutBuilder(
                    builder: (context, box) {
                      final narrow = box.maxWidth < 680;
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              SizedBox(
                                width: narrow ? box.maxWidth : 240,
                                child: SearchField(
                                  label: 'Search learner or class…',
                                  onChanged: (v) => setState(() => _search = v),
                                ),
                              ),
                              _CheckinDropdownPill<String>(
                                icon: Icons.class_outlined,
                                label: _classFilter == 'all'
                                    ? 'All classes'
                                    : _classFilter == 'waiting'
                                        ? 'Waiting for class'
                                        : _classFilter,
                                active: _classFilter != 'all',
                                items: [
                                  const PopupMenuItem<String>(value: 'all', child: Text('All classes')),
                                  if (hasWaiting)
                                    const PopupMenuItem<String>(value: 'waiting', child: Text('Waiting for class')),
                                  for (final cn in classOptions) PopupMenuItem<String>(value: cn, child: Text(cn)),
                                ],
                                onSelected: (v) => setState(() => _classFilter = v),
                              ),
                              _CheckinDropdownPill<String>(
                                icon: Icons.auto_stories_outlined,
                                label: _programFilter == 'all' ? 'All programs' : _programFilter,
                                active: _programFilter != 'all',
                                items: [
                                  const PopupMenuItem<String>(value: 'all', child: Text('All programs')),
                                  for (final p in programOptions) PopupMenuItem<String>(value: p, child: Text(p)),
                                ],
                                onSelected: (v) => setState(() => _programFilter = v),
                              ),
                              if (_hasActiveFilters)
                                TextButton.icon(
                                  onPressed: _resetFilters,
                                  icon: const Icon(Icons.close_rounded, size: 15),
                                  label: const Text('Reset'),
                                  style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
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
                              for (final st in _CheckinStatusFilter.values)
                                _StatusFilterChip(
                                  label: st.label,
                                  selected: _statusFilter == st,
                                  onTap: () => setState(() => _statusFilter = st),
                                ),
                            ],
                          ),
                        ],
                      );
                    },
                  ),
                ),
              );

              // 3. Body Content (Milestone Matrix + Checkpoint Journey Inspector)
              Widget bodyContent() {
                if (allRows.isEmpty) {
                  return const Center(
                    child: EmptyNote('No active ARAL learners for you this school year.', icon: Icons.groups_outlined),
                  );
                }
                if (filtered.isEmpty) {
                  return const Center(
                    child: EmptyNote('No learners match the active filters.', icon: Icons.search_off_rounded),
                  );
                }

                if (!lockViewport) {
                  return Material(
                    color: colors.surfaceContainerLow,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(BasaRadius.large),
                      side: BorderSide(color: colors.outlineVariant.withValues(alpha: 0.7)),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: Column(
                      children: [
                        for (var i = 0; i < filtered.length; i++) ...[
                          if (i > 0) Divider(height: 1, color: colors.outlineVariant.withValues(alpha: 0.35)),
                          _MobileCheckinTile(
                            row: filtered[i],
                            cp1: payload.cp1Session,
                            cp2: payload.cp2Session,
                            onTap: () async {
                              await Navigator.of(context).push(MaterialPageRoute(
                                builder: (_) => LearnerAralScreen(
                                  enrollmentId: filtered[i].enrollment.id!,
                                  name: filtered[i].name,
                                  initial: LearnerAralTab.checkins,
                                ),
                              ));
                              if (mounted) setState(() => _reload++);
                            },
                          ),
                        ],
                      ],
                    ),
                  );
                }

                return Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // Left Container (58%): 2-Checkpoint Milestone Table
                    Expanded(
                      flex: 58,
                      child: Material(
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
                              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
                              child: Row(
                                children: [
                                  Expanded(
                                    flex: 38,
                                    child: Text(
                                      'LEARNER (${filtered.length})',
                                      style: theme.textTheme.labelSmall?.copyWith(
                                        color: colors.onSurfaceVariant,
                                        fontWeight: FontWeight.w800,
                                        letterSpacing: 0.7,
                                      ),
                                    ),
                                  ),
                                  Expanded(
                                    flex: 18,
                                    child: Text(
                                      'PROGRAM',
                                      style: theme.textTheme.labelSmall?.copyWith(
                                        color: colors.onSurfaceVariant,
                                        fontWeight: FontWeight.w800,
                                        letterSpacing: 0.7,
                                      ),
                                    ),
                                  ),
                                  Expanded(
                                    flex: 22,
                                    child: Text(
                                      'SESSION ${payload.cp1Session}',
                                      textAlign: TextAlign.center,
                                      style: theme.textTheme.labelSmall?.copyWith(
                                        color: colors.onSurfaceVariant,
                                        fontWeight: FontWeight.w800,
                                        letterSpacing: 0.7,
                                      ),
                                    ),
                                  ),
                                  Expanded(
                                    flex: 22,
                                    child: Text(
                                      'SESSION ${payload.cp2Session}',
                                      textAlign: TextAlign.center,
                                      style: theme.textTheme.labelSmall?.copyWith(
                                        color: colors.onSurfaceVariant,
                                        fontWeight: FontWeight.w800,
                                        letterSpacing: 0.7,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            Divider(height: 1, color: colors.outlineVariant.withValues(alpha: 0.5)),
                            Expanded(
                              child: Scrollbar(
                                controller: _tableScroll,
                                thumbVisibility: filtered.length > 7,
                                child: SingleChildScrollView(
                                  controller: _tableScroll,
                                  child: Column(
                                    children: [
                                      for (var i = 0; i < filtered.length; i++) ...[
                                        if (i > 0)
                                          Divider(height: 1, color: colors.outlineVariant.withValues(alpha: 0.3)),
                                        _DesktopMilestoneRow(
                                          row: filtered[i],
                                          selected: filtered[i].enrollment.id == selectedRow?.enrollment.id,
                                          onTap: () => setState(() => _selectedEnrollmentId = filtered[i].enrollment.id),
                                        ),
                                      ],
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(width: 16),
                    // Right Container (42%): Selected Learner's Checkpoint Journey
                    Expanded(
                      flex: 42,
                      child: _LearnerCheckpointInspector(
                        row: selectedRow!,
                        passPct: payload.passPct,
                        cp1Session: payload.cp1Session,
                        cp2Session: payload.cp2Session,
                        scrollController: _inspectorScroll,
                        onStart: (cp) => _startCheckin(selectedRow.enrollment.id!, cp),
                        onOpenCheckin: _openCheckin,
                        onOpenFullProfile: () async {
                          await Navigator.of(context).push(MaterialPageRoute(
                            builder: (_) => LearnerAralScreen(
                              enrollmentId: selectedRow.enrollment.id!,
                              name: selectedRow.name,
                              initial: LearnerAralTab.checkins,
                            ),
                          ));
                          if (mounted) setState(() => _reload++);
                        },
                      ),
                    ),
                  ],
                );
              }

              if (lockViewport) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    header,
                    if (summaryCard != null) ...[
                      const SizedBox(height: 12),
                      summaryCard,
                    ],
                    const SizedBox(height: 12),
                    if (allRows.isNotEmpty) ...[
                      filterBar,
                      const SizedBox(height: 12),
                    ],
                    Expanded(child: bodyContent()),
                  ],
                );
              }

              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  header,
                  if (summaryCard != null) ...[
                    const SizedBox(height: 12),
                    summaryCard,
                  ],
                  const SizedBox(height: 12),
                  if (allRows.isNotEmpty) ...[
                    filterBar,
                    const SizedBox(height: 12),
                  ],
                  bodyContent(),
                ],
              );
            },
          );

          if (lockViewport) {
            return Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 1180),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(20, 14, 20, 14),
                  child: loadView,
                ),
              ),
            );
          }
          return PageBody(maxWidth: 1160, children: [loadView]);
        },
      ),
    );
  }
}

class _InitialCheckinsYearCard extends StatelessWidget {
  final Widget yearPicker;
  const _InitialCheckinsYearCard({required this.yearPicker});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Material(
      color: colors.surfaceContainerLow,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(BasaRadius.large),
        side: BorderSide(color: colors.outlineVariant.withValues(alpha: 0.65)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'ARAL-READING · CHECKPOINT TRACKER',
              style: theme.textTheme.labelSmall?.copyWith(
                color: colors.primary,
                fontWeight: FontWeight.w800,
                letterSpacing: 0.9,
              ),
            ),
            const SizedBox(height: 4),
            Text('Check-ins', style: theme.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w800)),
            const SizedBox(height: 12),
            ConstrainedBox(constraints: const BoxConstraints(maxWidth: 260), child: yearPicker),
          ],
        ),
      ),
    );
  }
}

class _FunnelPair extends StatelessWidget {
  final String value;
  final String label;
  const _FunnelPair(this.value, this.label);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          value,
          style: theme.textTheme.titleSmall?.copyWith(
            fontWeight: FontWeight.w800,
            color: colors.onSurface,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
        const SizedBox(width: 5),
        Text(label, style: theme.textTheme.bodySmall?.copyWith(color: colors.onSurfaceVariant)),
      ],
    );
  }
}

class _SepDot extends StatelessWidget {
  @override
  Widget build(BuildContext context) =>
      Text('·', style: TextStyle(color: Theme.of(context).colorScheme.outline, fontWeight: FontWeight.w700));
}

class _CheckinDropdownPill<T> extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool active;
  final List<PopupMenuEntry<T>> items;
  final ValueChanged<T> onSelected;

  const _CheckinDropdownPill({
    required this.icon,
    required this.label,
    required this.active,
    required this.items,
    required this.onSelected,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return PopupMenuButton<T>(
      onSelected: onSelected,
      itemBuilder: (_) => items,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(BasaRadius.medium)),
      child: Container(
        height: 40,
        padding: const EdgeInsets.symmetric(horizontal: 11),
        decoration: BoxDecoration(
          color: active ? colors.primaryContainer.withValues(alpha: 0.65) : colors.surfaceContainer,
          borderRadius: BorderRadius.circular(BasaRadius.small),
          border: Border.all(
            color: active ? colors.primary.withValues(alpha: 0.6) : colors.outlineVariant.withValues(alpha: 0.7),
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 16, color: active ? colors.onPrimaryContainer : colors.onSurfaceVariant),
            const SizedBox(width: 6),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 160),
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.labelMedium?.copyWith(
                  color: active ? colors.onPrimaryContainer : colors.onSurface,
                  fontWeight: active ? FontWeight.w800 : FontWeight.w600,
                ),
              ),
            ),
            const SizedBox(width: 2),
            Icon(Icons.arrow_drop_down_rounded, size: 18, color: active ? colors.onPrimaryContainer : colors.onSurfaceVariant),
          ],
        ),
      ),
    );
  }
}

class _StatusFilterChip extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;
  const _StatusFilterChip({required this.label, required this.selected, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Material(
      color: selected ? colors.primaryContainer : colors.surfaceContainer,
      borderRadius: BorderRadius.circular(999),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(999),
            border: Border.all(
              color: selected ? colors.primary.withValues(alpha: 0.65) : colors.outlineVariant.withValues(alpha: 0.6),
            ),
          ),
          child: Text(
            label,
            style: theme.textTheme.labelSmall?.copyWith(
              color: selected ? colors.onPrimaryContainer : colors.onSurfaceVariant,
              fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
            ),
          ),
        ),
      ),
    );
  }
}

class _MilestoneBadge extends StatelessWidget {
  final AralCheckinResult? result;
  final bool hasTools;

  const _MilestoneBadge({required this.result, required this.hasTools});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    if (!hasTools) {
      return Text(
        'No form',
        style: theme.textTheme.labelSmall?.copyWith(
          color: colors.onSurfaceVariant.withValues(alpha: 0.6),
          fontStyle: FontStyle.italic,
        ),
      );
    }
    final r = result;
    if (r == null) {
      return Text(
        'Not taken',
        style: theme.textTheme.labelSmall?.copyWith(
          color: colors.onSurfaceVariant.withValues(alpha: 0.7),
          fontWeight: FontWeight.w500,
        ),
      );
    }

    final Color tint;
    final IconData icon;
    final String text;
    if (!r.complete) {
      tint = _amberAccent(context);
      icon = Icons.timelapse_rounded;
      text = '${r.score.answered}/${r.score.total}';
    } else if (r.passed) {
      tint = colors.tertiary;
      icon = Icons.check_circle_outline_rounded;
      text = '${r.score.wholePercent}% Met';
    } else {
      tint = colors.error;
      icon = Icons.highlight_off_rounded;
      text = '${r.score.wholePercent}% Not met';
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: tint.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: tint.withValues(alpha: 0.30)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 13, color: tint),
          const SizedBox(width: 4),
          Text(
            text,
            style: theme.textTheme.labelSmall?.copyWith(
              color: tint,
              fontWeight: FontWeight.w700,
              fontSize: 10.5,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }
}

class _DesktopMilestoneRow extends StatelessWidget {
  final _LearnerCheckinRow row;
  final bool selected;
  final VoidCallback onTap;

  const _DesktopMilestoneRow({required this.row, required this.selected, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final dark = theme.brightness == Brightness.dark;

    return InkWell(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 120),
        color: selected ? colors.primaryContainer.withValues(alpha: dark ? 0.25 : 0.34) : Colors.transparent,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        child: Row(
          children: [
            AnimatedContainer(
              duration: const Duration(milliseconds: 120),
              width: 3.5,
              height: 34,
              margin: const EdgeInsets.only(right: 10),
              decoration: BoxDecoration(
                color: selected ? colors.primary : Colors.transparent,
                borderRadius: BorderRadius.circular(99),
              ),
            ),
            Expanded(
              flex: 38,
              child: Row(
                children: [
                  SizedBox(width: 30, height: 30, child: FittedBox(child: LetterBadge(initialOf(row.name)))),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          row.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            fontWeight: selected ? FontWeight.w900 : FontWeight.w700,
                            color: selected ? colors.primary : colors.onSurface,
                          ),
                        ),
                        Text(
                          row.className ?? 'Waiting for class',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: colors.onSurfaceVariant,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              flex: 18,
              child: Text(
                aralProgramLabel(row.enrollment),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.labelMedium?.copyWith(
                  color: colors.onSurfaceVariant,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            Expanded(
              flex: 22,
              child: Center(child: _MilestoneBadge(result: row.after16, hasTools: row.hasTools)),
            ),
            Expanded(
              flex: 22,
              child: Center(child: _MilestoneBadge(result: row.after32, hasTools: row.hasTools)),
            ),
          ],
        ),
      ),
    );
  }
}

class _MobileCheckinTile extends StatelessWidget {
  final _LearnerCheckinRow row;
  final int cp1;
  final int cp2;
  final VoidCallback onTap;

  const _MobileCheckinTile({
    required this.row,
    required this.cp1,
    required this.cp2,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                SizedBox(width: 32, height: 32, child: FittedBox(child: LetterBadge(initialOf(row.name)))),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(row.name, style: theme.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w800)),
                      Text(
                        '${aralProgramLabel(row.enrollment)} · ${row.className ?? 'Waiting for class'}',
                        style: theme.textTheme.labelSmall?.copyWith(color: colors.onSurfaceVariant),
                      ),
                    ],
                  ),
                ),
                Icon(Icons.chevron_right_rounded, color: colors.onSurfaceVariant),
              ],
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 10,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text('S$cp1: ', style: theme.textTheme.labelSmall?.copyWith(color: colors.onSurfaceVariant)),
                    _MilestoneBadge(result: row.after16, hasTools: row.hasTools),
                  ],
                ),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text('S$cp2: ', style: theme.textTheme.labelSmall?.copyWith(color: colors.onSurfaceVariant)),
                    _MilestoneBadge(result: row.after32, hasTools: row.hasTools),
                  ],
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _LearnerCheckpointInspector extends StatelessWidget {
  final _LearnerCheckinRow row;
  final int passPct;
  final int cp1Session;
  final int cp2Session;
  final ScrollController scrollController;
  final ValueChanged<int> onStart;
  final ValueChanged<int> onOpenCheckin;
  final VoidCallback onOpenFullProfile;

  const _LearnerCheckpointInspector({
    required this.row,
    required this.passPct,
    required this.cp1Session,
    required this.cp2Session,
    required this.scrollController,
    required this.onStart,
    required this.onOpenCheckin,
    required this.onOpenFullProfile,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final lc = row.checkins;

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
            padding: const EdgeInsets.fromLTRB(16, 13, 12, 13),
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
                        '${aralProgramLabel(row.enrollment)} · ${row.className ?? 'Waiting for class'}',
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
                child: !row.hasTools || lc == null || lc.toolsByCheckpoint.isEmpty
                    ? Container(
                        padding: const EdgeInsets.all(16),
                        decoration: BoxDecoration(
                          color: colors.surfaceContainer.withValues(alpha: 0.45),
                          borderRadius: BorderRadius.circular(BasaRadius.medium),
                          border: Border.all(color: colors.outlineVariant.withValues(alpha: 0.45)),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Icon(Icons.info_outline_rounded, size: 18, color: colors.primary),
                                const SizedBox(width: 8),
                                Text(
                                  'No check-in form for ${aralProgramLabel(row.enrollment)}',
                                  style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w800),
                                ),
                              ],
                            ),
                            const SizedBox(height: 6),
                            Text(
                              'DepEd ARAL check-in forms (after Session $cp1Session and $cp2Session) apply to KS2 and KS3 programs. Track ${row.name} via Attendance, IRIP, and CRLA.',
                              style: theme.textTheme.bodySmall?.copyWith(color: colors.onSurfaceVariant),
                            ),
                          ],
                        ),
                      )
                    : _CheckpointJourneyBody(
                        checkins: lc,
                        cp1Session: cp1Session,
                        cp2Session: cp2Session,
                        onStart: onStart,
                        onOpenCheckin: onOpenCheckin,
                      ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _CheckpointJourneyBody extends StatelessWidget {
  final AralLearnerCheckins checkins;
  final int cp1Session;
  final int cp2Session;
  final ValueChanged<int> onStart;
  final ValueChanged<int> onOpenCheckin;

  const _CheckpointJourneyBody({
    required this.checkins,
    required this.cp1Session,
    required this.cp2Session,
    required this.onStart,
    required this.onOpenCheckin,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final entries = checkins.toolsByCheckpoint.entries.toList()..sort((a, b) => a.key.compareTo(b.key));

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var idx = 0; idx < entries.length; idx++) ...[
          if (idx > 0)
            Padding(
              padding: const EdgeInsets.only(left: 18, top: 4, bottom: 4),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Container(width: 2, height: 14, color: colors.outlineVariant.withValues(alpha: 0.7)),
              ),
            ),
          () {
            final cp = entries[idx].key;
            final tool = entries[idx].value;
            final displaySession = cp == 16 ? cp1Session : (cp == 32 ? cp2Session : cp);
            final attempts = checkins.results.where((r) => r.tool.id == tool.id).toList();
            final latest = attempts.isEmpty ? null : attempts.last;

            final bool isMet = latest != null && latest.complete && latest.passed;
            final bool isIncomplete = latest != null && !latest.complete;
            final Color dotColor = latest == null
                ? colors.outlineVariant
                : isIncomplete
                    ? _amberAccent(context)
                    : isMet
                        ? colors.tertiary
                        : colors.error;

            return Container(
              decoration: BoxDecoration(
                color: colors.surfaceContainer.withValues(alpha: 0.5),
                borderRadius: BorderRadius.circular(BasaRadius.medium),
                border: Border.all(color: colors.outlineVariant.withValues(alpha: 0.6)),
              ),
              clipBehavior: Clip.antiAlias,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
                    child: Row(
                      children: [
                        Container(
                          width: 28,
                          height: 28,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: latest == null
                                ? colors.surfaceContainerHighest.withValues(alpha: 0.7)
                                : dotColor.withValues(alpha: 0.12),
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: latest == null ? colors.outlineVariant : dotColor.withValues(alpha: 0.45),
                            ),
                          ),
                          child: Text(
                            '${idx + 1}',
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: latest == null ? colors.onSurfaceVariant : dotColor,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'CHECKPOINT ${idx + 1} · AFTER SESSION $displaySession',
                                style: theme.textTheme.labelSmall?.copyWith(
                                  color: colors.primary.withValues(alpha: 0.9),
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: 0.6,
                                  fontSize: 10,
                                ),
                              ),
                              Text(
                                tool.title,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w800),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        if (isIncomplete)
                          FilledButton(
                            onPressed: () => onOpenCheckin(latest.checkin.id!),
                            style: FilledButton.styleFrom(
                              minimumSize: const Size(0, 32),
                              padding: const EdgeInsets.symmetric(horizontal: 12),
                            ),
                            child: const Text('Continue'),
                          )
                        else if (attempts.isEmpty)
                          FilledButton(
                            onPressed: () => onStart(cp),
                            style: FilledButton.styleFrom(
                              minimumSize: const Size(0, 32),
                              padding: const EdgeInsets.symmetric(horizontal: 12),
                            ),
                            child: const Text('Start'),
                          )
                        else
                          OutlinedButton(
                            onPressed: () => onStart(cp),
                            style: OutlinedButton.styleFrom(
                              minimumSize: const Size(0, 32),
                              padding: const EdgeInsets.symmetric(horizontal: 11),
                            ),
                            child: const Text('Retake'),
                          ),
                      ],
                    ),
                  ),
                  if (attempts.isEmpty)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(14, 0, 14, 12),
                      child: Text(
                        'No attempts recorded yet.',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: colors.onSurfaceVariant,
                          fontStyle: FontStyle.italic,
                        ),
                      ),
                    )
                  else
                    for (final r in attempts.reversed) ...[
                      Divider(height: 1, color: colors.outlineVariant.withValues(alpha: 0.35)),
                      InkWell(
                        onTap: () => onOpenCheckin(r.checkin.id!),
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(14, 10, 12, 10),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      'Attempt ${r.checkin.attemptNo} · ${r.checkin.takenOn}',
                                      style: theme.textTheme.bodySmall?.copyWith(fontWeight: FontWeight.w800),
                                    ),
                                  ),
                                  _MilestoneBadge(result: r, hasTools: true),
                                  const SizedBox(width: 4),
                                  Icon(Icons.chevron_right_rounded, size: 17, color: colors.onSurfaceVariant),
                                ],
                              ),
                              const SizedBox(height: 4),
                              Text(
                                '${r.score.correct}/${r.score.total} correct (${r.score.wholePercent}%) · cut-off ${r.passPct}%'
                                '${r.complete ? '' : ' · ${r.score.total - r.score.answered} left'}',
                                style: theme.textTheme.labelSmall?.copyWith(
                                  color: colors.onSurfaceVariant,
                                  fontFeatures: const [FontFeature.tabularFigures()],
                                ),
                              ),
                              if (r.scoring.sections.isNotEmpty) ...[
                                const SizedBox(height: 6),
                                Wrap(
                                  spacing: 6,
                                  runSpacing: 4,
                                  children: [
                                    for (final sec in r.scoring.sections.entries)
                                      _PartScorePill(
                                        name: sec.key,
                                        score: sec.value,
                                        passPct: r.passPct,
                                      ),
                                  ],
                                ),
                              ],
                            ],
                          ),
                        ),
                      ),
                    ],
                ],
              ),
            );
          }(),
        ],
      ],
    );
  }
}

class _PartScorePill extends StatelessWidget {
  final String name;
  final dynamic score; // AralCheckinScore
  final int passPct;

  const _PartScorePill({required this.name, required this.score, required this.passPct});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final passed = score.passes(passPct) as bool;
    final dot = passed ? colors.tertiary : colors.error;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: colors.surfaceContainer.withValues(alpha: 0.75),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: colors.outlineVariant.withValues(alpha: 0.55)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(width: 5.5, height: 5.5, decoration: BoxDecoration(color: dot, shape: BoxShape.circle)),
          const SizedBox(width: 5),
          Text(
            '$name  ${score.correct}/${score.total}',
            style: theme.textTheme.labelSmall?.copyWith(
              color: colors.onSurfaceVariant,
              fontWeight: FontWeight.w600,
              fontSize: 10.5,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }
}

/// Embedded Check-ins tab inside [LearnerAralScreen].
class CheckinView extends StatefulWidget {
  final int enrollmentId;
  const CheckinView({super.key, required this.enrollmentId});

  @override
  State<CheckinView> createState() => _CheckinViewState();
}

class _CheckinViewState extends State<CheckinView> {
  int _reload = 0;

  Future<void> _start(int checkpoint) async {
    final vm = vmsOf(context).aralCheckin;
    final c = await runAction(context, () => vm.startCheckin(widget.enrollmentId, checkpoint), where: 'Checkin');
    if (c?.id != null && mounted) await _open(c!.id!);
  }

  Future<void> _open(int checkinId) async {
    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => CheckinScreen(checkinId: checkinId)));
    if (mounted) setState(() => _reload++);
  }

  @override
  Widget build(BuildContext context) {
    return LoadView<(AralLearnerCheckins, int, int)>(
      where: 'Checkin',
      reloadKey: _reload,
      loadingLabel: 'Loading learner check-ins…',
      load: (vms) async {
        final lc = await vms.aralCheckin.learnerCheckins(widget.enrollmentId);
        var cp1 = 16;
        var cp2 = 32;
        try {
          final after = (await vms.aralCheckin.localRuleSettings(lc.enrollment.schoolId)).checkinAfterSessions;
          if (after.isNotEmpty) cp1 = after.first;
          if (after.length > 1) cp2 = after[1];
        } catch (_) {}
        return (lc, cp1, cp2);
      },
      builder: (context, data, _) {
        final (lc, cp1, cp2) = data;
        if (lc.toolsByCheckpoint.isEmpty) {
          return const PageBody(
            children: [
              EmptyNote("No check-ins for this learner's program.", icon: Icons.assignment_outlined),
            ],
          );
        }
        return PageBody(
          maxWidth: 860,
          children: [
            _CheckpointJourneyBody(
              checkins: lc,
              cp1Session: cp1,
              cp2Session: cp2,
              onStart: _start,
              onOpenCheckin: _open,
            ),
          ],
        );
      },
    );
  }
}

/// Upgraded 2-Pane Assessor Scoring Console for taking or reviewing one check-in.
class CheckinScreen extends StatefulWidget {
  final int checkinId;
  const CheckinScreen({super.key, required this.checkinId});

  @override
  State<CheckinScreen> createState() => _CheckinScreenState();
}

class _CheckinScreenState extends State<CheckinScreen> {
  int _reload = 0;
  String? _selectedSection; // null = All items
  final ScrollController _railScroll = ScrollController();
  final ScrollController _itemsScroll = ScrollController();

  @override
  void dispose() {
    _railScroll.dispose();
    _itemsScroll.dispose();
    super.dispose();
  }

  void _again() => setState(() => _reload++);

  Future<void> _choice(AralCheckinItem i, String? letter) async {
    final vm = vmsOf(context).aralCheckin;
    await runAction(context, () => vm.answerChoices(widget.checkinId, i.itemNo, [letter]), where: 'Checkin');
    _again();
  }

  Future<void> _open(AralCheckinItem i, bool correct) async {
    final vm = vmsOf(context).aralCheckin;
    await runAction(context, () => vm.markOpen(widget.checkinId, i.itemNo, correct), where: 'Checkin');
    _again();
  }

  Future<void> _clear(AralCheckinItem i) async {
    final vm = vmsOf(context).aralCheckin;
    await runStep(context, () => vm.clearAnswer(widget.checkinId, i.itemNo), where: 'Checkin');
    _again();
  }

  Future<void> _delete() async {
    if (!await confirm(context, title: 'Delete this check-in?', action: 'Delete', destructive: true) || !mounted) {
      return;
    }
    final vm = vmsOf(context).aralCheckin;
    final nav = Navigator.of(context);
    if (await runStep(context, () => vm.deleteCheckin(widget.checkinId), done: 'Check-in deleted.', where: 'Checkin')) {
      nav.pop();
    }
  }

  void _selectSection(String? section) {
    setState(() => _selectedSection = section);
    if (_itemsScroll.hasClients) {
      _itemsScroll.jumpTo(0);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Check-in scoring'),
        actions: [
          IconButton(tooltip: 'Delete check-in', onPressed: _delete, icon: const Icon(Icons.delete_outline_rounded)),
        ],
      ),
      body: LoadView<AralCheckinResult>(
        where: 'Checkin',
        reloadKey: _reload,
        loadingLabel: 'Loading check-in items…',
        load: (vms) => vms.aralCheckin.result(widget.checkinId),
        builder: (context, r, _) {
          final theme = Theme.of(context);
          final colors = theme.colorScheme;
          final dark = theme.brightness == Brightness.dark;
          final Color statusTint = !r.complete
              ? _amberAccent(context)
              : r.passed
                  ? colors.tertiary
                  : colors.error;
          final String statusText = !r.complete ? 'In progress' : (r.passed ? 'Met' : 'Not met');
          final double progress = r.score.total == 0 ? 0 : r.score.answered / r.score.total;

          final sectionKeys = r.scoring.sections.keys.toList();
          final activeSection =
              _selectedSection != null && sectionKeys.contains(_selectedSection) ? _selectedSection : null;
          final visibleItems = activeSection == null
              ? r.items
              : r.items.where((i) => i.section == activeSection).toList();

          final activeSecIdx = activeSection == null ? -1 : sectionKeys.indexOf(activeSection);

          Widget buildScoreSummaryCard() => Material(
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
                      padding: const EdgeInsets.fromLTRB(16, 13, 16, 13),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'ATTEMPT ${r.checkin.attemptNo} · ${r.checkin.takenOn}',
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: colors.onSurfaceVariant,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 0.7,
                            ),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            r.tool.title,
                            style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w900),
                          ),
                          Text(
                            r.tool.label,
                            style: theme.textTheme.labelSmall?.copyWith(color: colors.onSurfaceVariant),
                          ),
                        ],
                      ),
                    ),
                    Divider(height: 1, color: colors.outlineVariant.withValues(alpha: 0.5)),
                    Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.center,
                            children: [
                              Expanded(
                                child: Align(
                                  alignment: Alignment.centerLeft,
                                  child: FittedBox(
                                    fit: BoxFit.scaleDown,
                                    alignment: Alignment.centerLeft,
                                    child: Text(
                                      '${r.score.correct}/${r.score.total} (${r.score.wholePercent}%)',
                                      style: theme.textTheme.titleLarge?.copyWith(
                                        fontWeight: FontWeight.w900,
                                        color: statusTint,
                                        fontFeatures: const [FontFeature.tabularFigures()],
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                                decoration: BoxDecoration(
                                  color: statusTint.withValues(alpha: 0.10),
                                  borderRadius: BorderRadius.circular(999),
                                  border: Border.all(color: statusTint.withValues(alpha: 0.32)),
                                ),
                                child: Text(
                                  statusText,
                                  style: theme.textTheme.labelSmall?.copyWith(
                                    color: statusTint,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 6),
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  '${r.score.answered} of ${r.score.total} answered',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: theme.textTheme.labelSmall?.copyWith(
                                    color: colors.onSurfaceVariant,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Text(
                                'Cut-off ${r.passPct}%',
                                style: theme.textTheme.labelSmall?.copyWith(
                                  color: colors.onSurfaceVariant,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          ClipRRect(
                            borderRadius: BorderRadius.circular(999),
                            child: LinearProgressIndicator(
                              value: progress.clamp(0.0, 1.0),
                              minHeight: 6,
                              backgroundColor: colors.surfaceContainerHighest.withValues(alpha: 0.75),
                              valueColor: AlwaysStoppedAnimation<Color>(statusTint),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              );

          Widget buildSectionNav() {
            if (sectionKeys.isEmpty) return const SizedBox.shrink();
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
                    child: Text(
                      'SECTIONS',
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: colors.onSurfaceVariant,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.7,
                      ),
                    ),
                  ),
                  Divider(height: 1, color: colors.outlineVariant.withValues(alpha: 0.45)),
                  InkWell(
                    onTap: () => _selectSection(null),
                    child: Container(
                      color: activeSection == null
                          ? colors.primaryContainer.withValues(alpha: dark ? 0.25 : 0.35)
                          : Colors.transparent,
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              'All items',
                              style: theme.textTheme.bodySmall?.copyWith(
                                fontWeight: activeSection == null ? FontWeight.w800 : FontWeight.w600,
                                color: activeSection == null ? colors.primary : colors.onSurface,
                              ),
                            ),
                          ),
                          Text(
                            '${r.score.answered}/${r.score.total}',
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: colors.onSurfaceVariant,
                              fontWeight: FontWeight.w700,
                              fontFeatures: const [FontFeature.tabularFigures()],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  for (final sec in sectionKeys) ...[
                    Divider(height: 1, color: colors.outlineVariant.withValues(alpha: 0.3)),
                    () {
                      final sc = r.scoring.sections[sec]!;
                      final isSel = activeSection == sec;
                      final secDone = sc.answered == sc.total;
                      final dotColor = !secDone
                          ? (sc.answered == 0 ? colors.outlineVariant : _amberAccent(context))
                          : (sc.passes(r.passPct) ? colors.tertiary : colors.error);
                      return InkWell(
                        onTap: () => _selectSection(sec),
                        child: Container(
                          color: isSel
                              ? colors.primaryContainer.withValues(alpha: dark ? 0.25 : 0.35)
                              : Colors.transparent,
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                          child: Row(
                            children: [
                              Container(
                                width: 6.5,
                                height: 6.5,
                                decoration: BoxDecoration(color: dotColor, shape: BoxShape.circle),
                              ),
                              const SizedBox(width: 9),
                              Expanded(
                                child: Text(
                                  sec,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: theme.textTheme.bodySmall?.copyWith(
                                    fontWeight: isSel ? FontWeight.w800 : FontWeight.w600,
                                    color: isSel ? colors.primary : colors.onSurface,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Text(
                                '${sc.correct}/${sc.total}',
                                style: theme.textTheme.labelSmall?.copyWith(
                                  color: colors.onSurfaceVariant,
                                  fontWeight: FontWeight.w700,
                                  fontFeatures: const [FontFeature.tabularFigures()],
                                ),
                              ),
                            ],
                          ),
                        ),
                      );
                    }(),
                  ],
                ],
              ),
            );
          }

          Widget buildItemMap() => Material(
                color: colors.surfaceContainerLow,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(BasaRadius.large),
                  side: BorderSide(color: colors.outlineVariant.withValues(alpha: 0.7)),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'ITEM MAP',
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: colors.onSurfaceVariant,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 0.7,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: [
                          for (final item in r.items)
                            () {
                              final a = r.answerByItem[item.id];
                              final tint = a == null
                                  ? null
                                  : (a.isCorrect ? colors.tertiary : colors.error);
                              return InkWell(
                                borderRadius: BorderRadius.circular(7),
                                onTap: item.section != null ? () => _selectSection(item.section) : null,
                                child: Container(
                                  width: 28,
                                  height: 26,
                                  alignment: Alignment.center,
                                  decoration: BoxDecoration(
                                    color: tint == null ? colors.surfaceContainer : tint.withValues(alpha: 0.14),
                                    borderRadius: BorderRadius.circular(7),
                                    border: Border.all(
                                      color: tint == null
                                          ? colors.outlineVariant.withValues(alpha: 0.55)
                                          : tint.withValues(alpha: 0.45),
                                    ),
                                  ),
                                  child: Text(
                                    item.displayNo,
                                    style: theme.textTheme.labelSmall?.copyWith(
                                      fontSize: 10.5,
                                      fontWeight: FontWeight.w800,
                                      color: tint ?? colors.onSurfaceVariant,
                                      fontFeatures: const [FontFeature.tabularFigures()],
                                    ),
                                  ),
                                ),
                              );
                            }(),
                        ],
                      ),
                    ],
                  ),
                ),
              );

          List<Widget> buildQuestionCards() {
            String? lastSection;
            final list = <Widget>[];
            for (final item in visibleItems) {
              if (activeSection == null && item.section != null && item.section != lastSection) {
                lastSection = item.section;
                list.add(
                  Padding(
                    padding: EdgeInsets.only(top: list.isEmpty ? 0 : 14, bottom: 8),
                    child: Text(
                      lastSection!.toUpperCase(),
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: colors.onSurfaceVariant,
                        fontWeight: FontWeight.w900,
                        letterSpacing: 0.8,
                      ),
                    ),
                  ),
                );
              }
              list.add(
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: _ScoringItemCard(
                    item: item,
                    answer: r.answerByItem[item.id],
                    onChoice: (l) => _choice(item, l),
                    onOpenMark: (ok) => _open(item, ok),
                    onClear: () => _clear(item),
                  ),
                ),
              );
            }
            return list;
          }

          return LayoutBuilder(
            builder: (context, box) {
              final split = box.maxWidth >= 860 && box.maxHeight >= 500;
              if (!split) {
                return Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 760),
                    child: Scrollbar(
                      controller: _itemsScroll,
                      child: SingleChildScrollView(
                        controller: _itemsScroll,
                        padding: const EdgeInsets.fromLTRB(16, 14, 16, 24),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            buildScoreSummaryCard(),
                            if (sectionKeys.isNotEmpty) ...[
                              const SizedBox(height: 12),
                              Wrap(
                                spacing: 6,
                                runSpacing: 6,
                                children: [
                                  _StatusFilterChip(
                                    label: 'All (${r.items.length})',
                                    selected: activeSection == null,
                                    onTap: () => _selectSection(null),
                                  ),
                                  for (final sec in sectionKeys)
                                    _StatusFilterChip(
                                      label: sec,
                                      selected: activeSection == sec,
                                      onTap: () => _selectSection(sec),
                                    ),
                                ],
                              ),
                            ],
                            const SizedBox(height: 14),
                            ...buildQuestionCards(),
                          ],
                        ),
                      ),
                    ),
                  ),
                );
              }

              // Desktop Static 2-Pane Scoring Console (only inner containers scroll)
              return Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 1160),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(20, 14, 20, 16),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        // Left Rail (34%): Scoreboard + Section Nav + Item Map
                        Expanded(
                          flex: 34,
                          child: Scrollbar(
                            controller: _railScroll,
                            child: SingleChildScrollView(
                              controller: _railScroll,
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  buildScoreSummaryCard(),
                                  if (sectionKeys.isNotEmpty) ...[
                                    const SizedBox(height: 12),
                                    buildSectionNav(),
                                  ],
                                  const SizedBox(height: 12),
                                  buildItemMap(),
                                ],
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 16),
                        // Right Deck (66%): Focused Scrollable Question Sheet
                        Expanded(
                          flex: 66,
                          child: Material(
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
                                  padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
                                  child: Row(
                                    children: [
                                      Expanded(
                                        child: Text(
                                          activeSection ?? 'All items',
                                          style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w800),
                                        ),
                                      ),
                                      Text(
                                        '${visibleItems.length} ${visibleItems.length == 1 ? 'item' : 'items'}',
                                        style: theme.textTheme.labelSmall?.copyWith(
                                          color: colors.onSurfaceVariant,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                Divider(height: 1, color: colors.outlineVariant.withValues(alpha: 0.5)),
                                Expanded(
                                  child: Scrollbar(
                                    controller: _itemsScroll,
                                    thumbVisibility: true,
                                    child: SingleChildScrollView(
                                      controller: _itemsScroll,
                                      padding: const EdgeInsets.fromLTRB(18, 14, 18, 18),
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.stretch,
                                        children: buildQuestionCards(),
                                      ),
                                    ),
                                  ),
                                ),
                                if (sectionKeys.length > 1) ...[
                                  Divider(height: 1, color: colors.outlineVariant.withValues(alpha: 0.5)),
                                  Container(
                                    color: colors.surfaceContainer.withValues(alpha: 0.6),
                                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                                    child: Row(
                                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                      children: [
                                        OutlinedButton.icon(
                                          onPressed: activeSecIdx > 0
                                              ? () => _selectSection(sectionKeys[activeSecIdx - 1])
                                              : null,
                                          icon: const Icon(Icons.chevron_left_rounded, size: 17),
                                          label: const Text('Previous part'),
                                          style: OutlinedButton.styleFrom(minimumSize: const Size(0, 34)),
                                        ),
                                        OutlinedButton.icon(
                                          onPressed: activeSecIdx < sectionKeys.length - 1
                                              ? () => _selectSection(
                                                    activeSecIdx < 0 ? sectionKeys.first : sectionKeys[activeSecIdx + 1],
                                                  )
                                              : null,
                                          icon: const Icon(Icons.chevron_right_rounded, size: 17),
                                          iconAlignment: IconAlignment.end,
                                          label: Text(activeSecIdx < 0 ? 'Focus by part' : 'Next part'),
                                          style: OutlinedButton.styleFrom(minimumSize: const Size(0, 34)),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            },
          );
        },
      ),
    );
  }
}

class _ScoringItemCard extends StatelessWidget {
  final AralCheckinItem item;
  final AralCheckinAnswer? answer;
  final ValueChanged<String> onChoice;
  final ValueChanged<bool> onOpenMark;
  final VoidCallback onClear;

  const _ScoringItemCard({
    required this.item,
    required this.answer,
    required this.onChoice,
    required this.onOpenMark,
    required this.onClear,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final a = answer;
    final borderColor = colors.outlineVariant.withValues(alpha: 0.65);

    Widget letterTile(String l) {
      final selected = a?.response?.toUpperCase() == l;
      final accent = selected ? (a!.isCorrect ? colors.tertiary : colors.error) : colors.onSurface;
      return Material(
        color: selected ? accent.withValues(alpha: 0.12) : colors.surfaceContainer,
        borderRadius: BorderRadius.circular(BasaRadius.small),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => onChoice(l),
          child: Container(
            width: 40,
            height: 36,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(BasaRadius.small),
              border: Border.all(
                color: selected ? accent.withValues(alpha: 0.55) : colors.outlineVariant.withValues(alpha: 0.65),
                width: selected ? 1.4 : 1,
              ),
            ),
            child: Text(
              l,
              style: theme.textTheme.labelLarge?.copyWith(
                color: selected ? accent : colors.onSurface,
                fontWeight: selected ? FontWeight.w900 : FontWeight.w700,
              ),
            ),
          ),
        ),
      );
    }

    Widget openBtn(String label, bool val, IconData icon) {
      final selected = a != null && a.isCorrect == val;
      final accent = val ? colors.tertiary : colors.error;
      return Material(
        color: selected ? accent.withValues(alpha: 0.12) : colors.surfaceContainer,
        borderRadius: BorderRadius.circular(BasaRadius.small),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => onOpenMark(val),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(BasaRadius.small),
              border: Border.all(
                color: selected ? accent.withValues(alpha: 0.55) : colors.outlineVariant.withValues(alpha: 0.65),
                width: selected ? 1.4 : 1,
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: 15, color: selected ? accent : colors.onSurfaceVariant),
                const SizedBox(width: 6),
                Text(
                  label,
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
    }

    return Material(
      color: colors.surfaceContainerLow,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(BasaRadius.medium),
        side: BorderSide(color: borderColor),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                  decoration: BoxDecoration(
                    color: colors.surfaceContainerHighest.withValues(alpha: 0.8),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    item.displayNo,
                    style: theme.textTheme.labelSmall?.copyWith(
                      fontWeight: FontWeight.w900,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    item.prompt,
                    style: theme.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600),
                  ),
                ),
                if (a != null) ...[
                  const SizedBox(width: 8),
                  Icon(
                    a.isCorrect ? Icons.check_circle_rounded : Icons.cancel_rounded,
                    size: 19,
                    color: a.isCorrect ? colors.tertiary : colors.error,
                  ),
                ],
              ],
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (item.kind == AralCheckinItemKind.choice)
                  for (final l in const ['A', 'B', 'C', 'D', 'E']) letterTile(l)
                else ...[
                  openBtn('Correct', true, Icons.check_rounded),
                  openBtn('Wrong', false, Icons.close_rounded),
                ],
                if (a != null)
                  TextButton(
                    onPressed: onClear,
                    style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
                    child: const Text('Clear'),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
