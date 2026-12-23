// lib/ui/aral/roster_screen.dart
// ARAL roster (docs/handoff/screens/aral.md, Roster):
// Full-width, paginated Enrollment Registry & Placement Table for Grades 1-10.
// Defaults to School scope (or My classes for tutors) so there is zero
// dead-end blank screen on open, with 1-click Program Breakdown filter pills,
// Section / Class / Basis / Status filters, sortable columns, pagination,
// static desktop viewport (header + toolbar + footer pinned; only table rows
// scroll), Excel export via TableExportViewModel.xlsx, and admin roster
// actions via [AralRosterEditor] (injected by lib/ui/admin/, keeping tutor
// builds free of admin imports).
import 'package:flutter/material.dart';

import '../../core/models/aral_enrollment.dart';
import '../../core/models/export_table.dart';
import '../../core/models/region.dart';
import '../../core/models/school.dart';
import '../../core/models/section.dart';
import '../common/pickers.dart';
import '../common/screen_kit.dart';
import '../common/signed_in_user.dart';
import '../theme/basa_theme.dart';
import 'aral_common.dart';
import 'learner_aral_screen.dart';

/// The admin build's roster changes. Each returns true when something changed.
abstract class AralRosterEditor {
  const AralRosterEditor();
  bool canEdit(BuildContext context);

  /// Propose, enroll or refer learners of [section].
  Future<bool> sectionActions(BuildContext context, Section section);

  /// Apply the newest CRLA / Phil-IRI results to [section]'s roster.
  Future<bool> updateFromResults(BuildContext context, Section section);

  /// Apply the newest CRLA / Phil-IRI results across the whole school.
  Future<bool> updateSchoolFromResults(BuildContext context, int schoolId, String schoolYear) async => false;

  /// Placement, move, exit, reactivate, notes, remove.
  Future<bool> enrollmentActions(BuildContext context, AralEnrollment e);
}

Color _rosterAmber(BuildContext context) {
  final dark = Theme.of(context).brightness == Brightness.dark;
  return HSLColor.fromAHSL(1, 42, dark ? 0.88 : 0.84, dark ? 0.62 : 0.40).toColor();
}

enum _RosterScope { school, mine }

enum _RosterStatusFilter {
  all('All'),
  active('Active'),
  waiting('Waiting'),
  referred('Referred'),
  exited('Exited');

  final String label;
  const _RosterStatusFilter(this.label);
}

enum _RosterSortCol { learner, program, aralClass, status }

class _RosterEntry {
  final AralEnrollment enrollment;
  final String learnerName;
  final Section? section;
  final String? className;

  const _RosterEntry({
    required this.enrollment,
    required this.learnerName,
    required this.section,
    required this.className,
  });

  bool get isActive => enrollment.status == AralStatus.active;
  bool get isWaiting => isActive && enrollment.classId == null;
  bool get isReferred =>
      enrollment.basisSource == AralBasisSource.referral ||
      (enrollment.referredBy != null && enrollment.referredBy!.trim().isNotEmpty);

  String get programLabel => aralProgramLabel(enrollment);

  String get basisLabel => switch (enrollment.basisSource) {
        AralBasisSource.crla => 'CRLA',
        AralBasisSource.philIri => 'Phil-IRI',
        AralBasisSource.referral => 'Referral',
        AralBasisSource.manual => isReferred ? 'Referral' : 'Manual',
      };

  String get basisDetail {
    if (isReferred) {
      final by = enrollment.referredBy?.trim();
      final why = enrollment.referralReason?.trim();
      if (by != null && by.isNotEmpty && why != null && why.isNotEmpty) return '$by · $why';
      if (by != null && by.isNotEmpty) return 'By $by';
      if (why != null && why.isNotEmpty) return why;
      return 'Teacher referral';
    }
    final parts = <String>[
      if (enrollment.basisRound != null && enrollment.basisRound!.trim().isNotEmpty)
        enrollment.basisRound!.trim().toUpperCase(),
      if (enrollment.basisLevel != null && enrollment.basisLevel!.trim().isNotEmpty)
        _formatLevel(enrollment.basisLevel!.trim()),
    ];
    if (parts.isNotEmpty) return parts.join(' · ');
    return 'Entered ${enrollment.enteredOn}';
  }

  String? get suggestedDifference {
    final sk = enrollment.suggestedKeyStage;
    if (sk == null) return null;
    if (sk == enrollment.keyStage && enrollment.suggestedTrack == enrollment.track) return null;
    return enrollment.suggestedTrack == null ? sk.label : '${sk.label} ${enrollment.suggestedTrack!.label}';
  }

  String get exitReasonLabel {
    final r = enrollment.exitReason;
    if (r == null) return 'Exited';
    return switch (r) {
      AralExitReason.gradeLevelReady => 'Grade-level ready',
      AralExitReason.transferredOut => 'Transferred out',
      AralExitReason.droppedOut => 'Dropped out',
      AralExitReason.classroomSupport => 'Classroom support',
      AralExitReason.other => 'Other reason',
    };
  }

  static String _formatLevel(String raw) {
    final spaced = raw.replaceAll('_', ' ').replaceAllMapped(RegExp(r'([a-z])([A-Z])'), (m) => '${m[1]} ${m[2]}');
    if (spaced.isEmpty) return spaced;
    return spaced[0].toUpperCase() + spaced.substring(1);
  }
}

class _RosterPayload {
  final List<_RosterEntry> entries;
  final List<Section> sections;
  final School? school;

  const _RosterPayload({
    required this.entries,
    required this.sections,
    required this.school,
  });
}

class AralRosterScreen extends StatefulWidget {
  final AralRosterEditor? editor;
  const AralRosterScreen({super.key, this.editor});

  @override
  State<AralRosterScreen> createState() => _AralRosterScreenState();
}

class _AralRosterScreenState extends State<AralRosterScreen> {
  _RosterScope? _scope;
  String? _year;
  int? _selectedSectionId; // null = All sections in current scope
  int _reload = 0;

  String _search = '';
  String _programFilter = 'all';
  String _classFilter = 'all';
  String _basisFilter = 'all';
  _RosterStatusFilter _statusFilter = _RosterStatusFilter.all;

  _RosterSortCol _sortCol = _RosterSortCol.learner;
  bool _sortAsc = true;
  int _page = 0;
  int _rowsPerPage = 15;
  bool _exporting = false;

  final ScrollController _tableScroll = ScrollController();

  @override
  void dispose() {
    _tableScroll.dispose();
    super.dispose();
  }

  void _refresh() => setState(() => _reload++);

  Future<void> _after(Future<bool> change) async {
    if (await change && mounted) _refresh();
  }

  void _toggleSort(_RosterSortCol col) {
    setState(() {
      if (_sortCol == col) {
        _sortAsc = !_sortAsc;
      } else {
        _sortCol = col;
        _sortAsc = true;
      }
      _page = 0;
    });
  }

  Future<void> _exportExcel(_RosterPayload payload, List<_RosterEntry> rows, Section? activeSection) async {
    if (_exporting) return;
    final tableExport = vmsOf(context).tableExport;
    final filters = <String>[
      if (activeSection != null) 'Section: ${sectionLabel(activeSection)}',
      if (_programFilter != 'all') 'Program: $_programFilter',
      if (_classFilter != 'all') 'ARAL Class: ${_classFilter == 'waiting' ? 'Waiting for class' : _classFilter}',
      if (_basisFilter != 'all') 'Basis: $_basisFilter',
      if (_statusFilter != _RosterStatusFilter.all) 'Status: ${_statusFilter.label}',
      if (_search.trim().isNotEmpty) 'Search: ${_search.trim()}',
    ];

    final table = ExportTable(
      'ARAL Roster',
      school: payload.school?.schoolName,
      schoolYear: _year,
      filters: filters,
      columns: const [
        ExportColumn('Learner'),
        ExportColumn('Section'),
        ExportColumn('Program'),
        ExportColumn('ARAL Class'),
        ExportColumn('Status'),
        ExportColumn('Basis'),
        ExportColumn('Basis Details'),
        ExportColumn('Entered On'),
        ExportColumn('Exit Reason'),
        ExportColumn('Notes'),
      ],
      rows: [
        for (final r in rows)
          [
            r.learnerName,
            r.section == null ? '—' : 'Grade ${r.section!.gradeLevel} · ${r.section!.sectionName}',
            r.programLabel,
            r.className ?? (r.isActive ? 'Waiting for class' : '—'),
            r.isWaiting ? 'Waiting' : (r.isActive ? 'Active' : 'Exited'),
            r.basisLabel,
            r.basisDetail,
            r.enrollment.enteredOn,
            r.isActive ? '' : r.exitReasonLabel,
            r.enrollment.notes ?? '',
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
      where: 'AralRoster.exportExcel',
    );
    if (!mounted) return;
    setState(() => _exporting = false);
    if (path != null) await showSaved(context, path);
  }

  String _buildEyebrow(School? school) {
    if (school == null) return 'ARAL-READING · ENROLLMENT REGISTRY';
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
    final tutor = me != null && !isAdminOrCoordinator(me);
    final schoolId = me?.schoolId;
    final editor = widget.editor;
    final canEdit = editor != null && editor.canEdit(context);

    final effectiveScope = _scope ?? (tutor ? _RosterScope.mine : (schoolId != null ? _RosterScope.school : _RosterScope.mine));

    return Scaffold(
      appBar: AppBar(
        title: const Text('ARAL roster'),
        actions: [
          IconButton(
            tooltip: 'Refresh roster',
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
              maxWidth: 1180,
              children: [
                _InitialRosterYearCard(
                  yearPicker: SchoolYearPicker(
                    value: _year,
                    onChanged: (y) => setState(() {
                      _year = y;
                      _selectedSectionId = null;
                      _page = 0;
                    }),
                  ),
                ),
              ],
            );
          }

          final loadView = LoadView<_RosterPayload>(
            where: 'AralRoster',
            reloadKey: '$effectiveScope-$_year-$_selectedSectionId-$_reload',
            loadingLabel: 'Loading ARAL roster…',
            load: (vms) async {
              final allSections = await vms.section.localSections();
              final yearSections = allSections
                  .where((s) =>
                      s.schoolYear == _year && (schoolId == null || s.schoolId == schoolId))
                  .toList()
                ..sort((a, b) {
                  final ga = int.tryParse(a.gradeLevel) ?? 99;
                  final gb = int.tryParse(b.gradeLevel) ?? 99;
                  final cmp = ga.compareTo(gb);
                  return cmp != 0 ? cmp : a.sectionName.toLowerCase().compareTo(b.sectionName.toLowerCase());
                });
              final sectionById = {for (final s in allSections) if (s.id != null) s.id!: s};

              final activeSection = _selectedSectionId == null ? null : sectionById[_selectedSectionId!];
              final List<AralEnrollment> list;
              if (activeSection != null) {
                list = await vms.aral.roster(sectionId: activeSection.id!, schoolYear: activeSection.schoolYear);
              } else if (effectiveScope == _RosterScope.school && schoolId != null) {
                list = await vms.aral.schoolRoster(schoolId: schoolId, schoolYear: _year);
              } else {
                list = await vms.aral.tutorRoster(tutorId: me?.id, schoolYear: _year);
              }

              final names = await vms.aralSession.learnerNames(list);
              final classNames = schoolId == null ? const <int, String>{} : await vms.aral.classNames(schoolId);

              School? school;
              if (schoolId != null) {
                try {
                  school = (await vms.school.localSchools()).where((s) => s.id == schoolId).firstOrNull;
                } catch (_) {}
              }

              final entries = [
                for (final e in list)
                  _RosterEntry(
                    enrollment: e,
                    learnerName: names[e.studentId] ?? 'Learner ${e.studentId}',
                    section: sectionById[e.sectionId],
                    className: e.classId == null ? null : classNames[e.classId!],
                  ),
              ];

              return _RosterPayload(entries: entries, sections: yearSections, school: school);
            },
            builder: (context, payload, _) {
              final allEntries = payload.entries;
              final activeSection = _selectedSectionId == null
                  ? null
                  : payload.sections.where((s) => s.id == _selectedSectionId).firstOrNull;

              // Program counts across the currently loaded scope (before program filter)
              final programCounts = <String, int>{};
              for (final r in allEntries) {
                programCounts[r.programLabel] = (programCounts[r.programLabel] ?? 0) + 1;
              }
              const orderedPrograms = ['Foundational', 'KS1', 'KS2 Basic', 'KS2 Plus', 'KS3 Basic', 'KS3 Plus'];
              final presentPrograms = [
                for (final p in orderedPrograms)
                  if ((programCounts[p] ?? 0) > 0) p,
                for (final p in programCounts.keys)
                  if (!orderedPrograms.contains(p)) p,
              ];

              final classOptions = allEntries.map((r) => r.className).whereType<String>().toSet().toList()..sort();
              final hasWaiting = allEntries.any((r) => r.isWaiting);
              final basisOptions = allEntries.map((r) => r.basisLabel).toSet().toList()..sort();

              final effProgram = (_programFilter == 'all' || presentPrograms.contains(_programFilter))
                  ? _programFilter
                  : 'all';
              final effClass = (_classFilter == 'all' ||
                      (_classFilter == 'waiting' && hasWaiting) ||
                      classOptions.contains(_classFilter))
                  ? _classFilter
                  : 'all';
              final effBasis =
                  (_basisFilter == 'all' || basisOptions.contains(_basisFilter)) ? _basisFilter : 'all';

              final q = _search.trim().toLowerCase();
              final filtered = allEntries.where((r) {
                if (effProgram != 'all' && r.programLabel != effProgram) return false;
                if (effClass == 'waiting' && !r.isWaiting) return false;
                if (effClass != 'all' && effClass != 'waiting' && r.className != effClass) return false;
                if (effBasis != 'all' && r.basisLabel != effBasis) return false;
                switch (_statusFilter) {
                  case _RosterStatusFilter.all:
                    break;
                  case _RosterStatusFilter.active:
                    if (!r.isActive) return false;
                  case _RosterStatusFilter.waiting:
                    if (!r.isWaiting) return false;
                  case _RosterStatusFilter.referred:
                    if (!r.isReferred) return false;
                  case _RosterStatusFilter.exited:
                    if (r.isActive) return false;
                }
                if (q.isNotEmpty) {
                  final secText = r.section == null ? '' : 'grade ${r.section!.gradeLevel} ${r.section!.sectionName}';
                  final hit = r.learnerName.toLowerCase().contains(q) ||
                      (r.className?.toLowerCase().contains(q) ?? false) ||
                      r.programLabel.toLowerCase().contains(q) ||
                      secText.toLowerCase().contains(q) ||
                      r.basisDetail.toLowerCase().contains(q);
                  if (!hit) return false;
                }
                return true;
              }).toList();

              // Sort
              int compareRows(_RosterEntry a, _RosterEntry b) {
                int c;
                switch (_sortCol) {
                  case _RosterSortCol.learner:
                    c = a.learnerName.toLowerCase().compareTo(b.learnerName.toLowerCase());
                  case _RosterSortCol.program:
                    c = a.programLabel.compareTo(b.programLabel);
                  case _RosterSortCol.aralClass:
                    c = (a.className ?? 'zzz').toLowerCase().compareTo((b.className ?? 'zzz').toLowerCase());
                  case _RosterSortCol.status:
                    int rank(_RosterEntry r) => r.isWaiting ? 1 : (r.isActive ? 0 : 2);
                    c = rank(a).compareTo(rank(b));
                }
                if (c == 0) c = a.learnerName.toLowerCase().compareTo(b.learnerName.toLowerCase());
                return _sortAsc ? c : -c;
              }

              filtered.sort(compareRows);

              final totalPages = filtered.isEmpty ? 1 : ((filtered.length - 1) ~/ _rowsPerPage) + 1;
              final currentPage = _page.clamp(0, totalPages - 1);
              final startIdx = currentPage * _rowsPerPage;
              final endIdx = (startIdx + _rowsPerPage).clamp(0, filtered.length);
              final pageRows = filtered.isEmpty ? const <_RosterEntry>[] : filtered.sublist(startIdx, endIdx);

              final activeCount = allEntries.where((r) => r.isActive).length;
              final exitedCount = allEntries.length - activeCount;
              final waitingCount = allEntries.where((r) => r.isWaiting).length;
              final referredCount = allEntries.where((r) => r.isReferred).length;

              final scopeBadge = activeSection != null
                  ? 'Grade ${activeSection.gradeLevel} · ${activeSection.sectionName}'
                  : (effectiveScope == _RosterScope.school ? 'School-wide' : 'My classes');

              final header = _RosterHeader(
                eyebrow: _buildEyebrow(payload.school),
                scopeBadge: scopeBadge,
                activeCount: activeCount,
                exitedCount: exitedCount,
                waitingCount: waitingCount,
                referredCount: referredCount,
                yearPicker: SchoolYearPicker(
                  value: _year,
                  onChanged: (y) => setState(() {
                    _year = y;
                    _selectedSectionId = null;
                    _page = 0;
                  }),
                ),
                exporting: _exporting,
                onExport: filtered.isEmpty ? null : () => _exportExcel(payload, filtered, activeSection),
                onUpdateResults: !canEdit
                    ? null
                    : activeSection != null
                        ? () => _after(editor.updateFromResults(context, activeSection))
                        : (schoolId != null && _year != null
                            ? () => _after(editor.updateSchoolFromResults(context, schoolId, _year!))
                            : null),
                updateLabel: activeSection != null ? 'Update section' : 'Update from results',
                onEnroll: canEdit && activeSection != null
                    ? () => _after(editor.sectionActions(context, activeSection))
                    : null,
              );

              final colors = Theme.of(context).colorScheme;
              final placedActiveCount = (activeCount - waitingCount).clamp(0, activeCount);
              final activePct = allEntries.isEmpty ? 0 : ((activeCount / allEntries.length) * 100).round();

              final summaryCard = allEntries.isEmpty
                  ? null
                  : BasaDistributionSummaryCard(
                      heroValue: '$activeCount/${allEntries.length}',
                      badgeLabel: '$activePct% active',
                      badgeTone: waitingCount == 0 && activeCount > 0 ? StatusTone.good : StatusTone.neutral,
                      badgeIcon: waitingCount == 0 && activeCount > 0
                          ? Icons.check_circle_outline_rounded
                          : Icons.how_to_reg_outlined,
                      stats: [
                        BasaDistributionStat(value: '${allEntries.length}', label: 'Total Enrolled'),
                        BasaDistributionStat(value: '$referredCount', label: 'Referred'),
                      ],
                      footnote: '$placedActiveCount placed in classes · $waitingCount waiting · $exitedCount exited',
                      distributionTitle: 'ARAL ENROLLMENT STATUS DISTRIBUTION',
                      calloutText: waitingCount > 0 ? '$waitingCount waiting for class' : null,
                      calloutColor: _rosterAmber(context),
                      totalCount: allEntries.length,
                      segments: [
                        BasaDistributionSegment(
                          label: 'Placed Active',
                          count: placedActiveCount,
                          color: colors.tertiary,
                          selected: _statusFilter == _RosterStatusFilter.active,
                          onTap: () => setState(() {
                            _statusFilter = _statusFilter == _RosterStatusFilter.active
                                ? _RosterStatusFilter.all
                                : _RosterStatusFilter.active;
                            _page = 0;
                          }),
                        ),
                        BasaDistributionSegment(
                          label: 'Waiting',
                          count: waitingCount,
                          color: _rosterAmber(context),
                          emphasisColor: waitingCount > 0 ? _rosterAmber(context) : null,
                          selected: _statusFilter == _RosterStatusFilter.waiting,
                          onTap: () => setState(() {
                            _statusFilter = _statusFilter == _RosterStatusFilter.waiting
                                ? _RosterStatusFilter.all
                                : _RosterStatusFilter.waiting;
                            _page = 0;
                          }),
                        ),
                        BasaDistributionSegment(
                          label: 'Exited',
                          count: exitedCount,
                          color: colors.outline,
                          barColor: colors.surfaceContainerHighest,
                          selected: _statusFilter == _RosterStatusFilter.exited,
                          onTap: () => setState(() {
                            _statusFilter = _statusFilter == _RosterStatusFilter.exited
                                ? _RosterStatusFilter.all
                                : _RosterStatusFilter.exited;
                            _page = 0;
                          }),
                          showZero: false,
                        ),
                      ],
                    );

              final programBar = allEntries.isEmpty
                  ? null
                  : _ProgramBreakdownBar(
                      totalCount: allEntries.length,
                      programs: presentPrograms,
                      counts: programCounts,
                      selectedProgram: effProgram,
                      onSelect: (p) => setState(() {
                        _programFilter = p;
                        _page = 0;
                      }),
                    );

              final toolbar = _RosterToolbar(
                tutor: tutor,
                hasSchool: schoolId != null,
                scope: effectiveScope,
                onScopeChanged: (sc) => setState(() {
                  _scope = sc;
                  _selectedSectionId = null;
                  _page = 0;
                }),
                sections: payload.sections,
                selectedSectionId: activeSection?.id,
                onSectionChanged: (secId) => setState(() {
                  _selectedSectionId = secId;
                  _page = 0;
                }),
                search: _search,
                onSearchChanged: (v) => setState(() {
                  _search = v;
                  _page = 0;
                }),
                classFilter: effClass,
                classOptions: classOptions,
                hasWaiting: hasWaiting,
                onClassChanged: (v) => setState(() {
                  _classFilter = v;
                  _page = 0;
                }),
                basisFilter: effBasis,
                basisOptions: basisOptions,
                onBasisChanged: (v) => setState(() {
                  _basisFilter = v;
                  _page = 0;
                }),
                statusFilter: _statusFilter,
                onStatusChanged: (v) => setState(() {
                  _statusFilter = v;
                  _page = 0;
                }),
              );

              Future<void> openLearner(_RosterEntry r) async {
                await Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => LearnerAralScreen(
                      enrollmentId: r.enrollment.id!,
                      name: r.learnerName,
                    ),
                  ),
                );
                if (mounted) _refresh();
              }

              if (lockViewport) {
                return Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 1200),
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
                          if (programBar != null) ...[
                            const SizedBox(height: 10),
                            programBar,
                          ],
                          const SizedBox(height: 10),
                          toolbar,
                          const SizedBox(height: 12),
                          Expanded(
                            child: allEntries.isEmpty
                                ? Center(
                                    child: EmptyNote(
                                      'No ARAL learners here yet.${canEdit && activeSection != null ? ' Add learners using Enroll learners above.' : ''}',
                                      icon: Icons.groups_outlined,
                                    ),
                                  )
                                : filtered.isEmpty
                                    ? const Center(
                                        child: EmptyNote(
                                          'No learners match the current filters.',
                                          icon: Icons.filter_list_off_rounded,
                                        ),
                                      )
                                    : _DesktopRosterTableCard(
                                        rows: pageRows,
                                        totalFiltered: filtered.length,
                                        startIdx: startIdx,
                                        endIdx: endIdx,
                                        currentPage: currentPage,
                                        totalPages: totalPages,
                                        rowsPerPage: _rowsPerPage,
                                        sortCol: _sortCol,
                                        sortAsc: _sortAsc,
                                        canEdit: canEdit,
                                        showSectionSubtitle: activeSection == null,
                                        scrollController: _tableScroll,
                                        onToggleSort: _toggleSort,
                                        onOpenLearner: openLearner,
                                        onEditEnrollment: canEdit
                                            ? (r) => _after(editor.enrollmentActions(context, r.enrollment))
                                            : null,
                                        onRowsPerPageChanged: (n) => setState(() {
                                          _rowsPerPage = n;
                                          _page = 0;
                                        }),
                                        onPageChanged: (p) {
                                          setState(() => _page = p);
                                          if (_tableScroll.hasClients) _tableScroll.jumpTo(0);
                                        },
                                      ),
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              }

              // Phone / narrow viewport: vertical scroll with aligned learner cards + pagination
              return PageBody(
                maxWidth: 900,
                children: [
                  header,
                  ?summaryCard,
                  ?programBar,
                  toolbar,
                  if (allEntries.isEmpty)
                    EmptyNote(
                      'No ARAL learners here yet.${canEdit && activeSection != null ? ' Use Enroll learners above.' : ''}',
                      icon: Icons.groups_outlined,
                    )
                  else if (filtered.isEmpty)
                    const EmptyNote('No learners match the current filters.', icon: Icons.filter_list_off_rounded)
                  else ...[
                    for (final r in pageRows)
                      _MobileRosterCard(
                        entry: r,
                        showSection: activeSection == null,
                        canEdit: canEdit,
                        onOpen: () => openLearner(r),
                        onEdit: canEdit ? () => _after(editor.enrollmentActions(context, r.enrollment)) : null,
                      ),
                    _PaginationFooterBar(
                      totalFiltered: filtered.length,
                      startIdx: startIdx,
                      endIdx: endIdx,
                      currentPage: currentPage,
                      totalPages: totalPages,
                      rowsPerPage: _rowsPerPage,
                      onRowsPerPageChanged: (n) => setState(() {
                        _rowsPerPage = n;
                        _page = 0;
                      }),
                      onPageChanged: (p) => setState(() => _page = p),
                      standalone: true,
                    ),
                  ],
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

class _InitialRosterYearCard extends StatelessWidget {
  final Widget yearPicker;
  const _InitialRosterYearCard({required this.yearPicker});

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
            Text('ARAL Roster', style: theme.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w900)),
            const SizedBox(height: 6),
            Text(
              'Select a school year to view ARAL enrollments, programs, and class placements.',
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

class _RosterHeader extends StatelessWidget {
  final String eyebrow;
  final String scopeBadge;
  final int activeCount;
  final int exitedCount;
  final int waitingCount;
  final int referredCount;
  final Widget yearPicker;
  final bool exporting;
  final VoidCallback? onExport;
  final VoidCallback? onUpdateResults;
  final String updateLabel;
  final VoidCallback? onEnroll;

  const _RosterHeader({
    required this.eyebrow,
    required this.scopeBadge,
    required this.activeCount,
    required this.exitedCount,
    required this.waitingCount,
    required this.referredCount,
    required this.yearPicker,
    required this.exporting,
    required this.onExport,
    required this.onUpdateResults,
    required this.updateLabel,
    required this.onEnroll,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return LayoutBuilder(
      builder: (context, box) {
        final compact = box.maxWidth < 760;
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
                  'ARAL Roster',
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
                    scopeBadge,
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: colors.onSurfaceVariant,
                      fontWeight: FontWeight.w700,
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
                _HeaderMetric(value: '$activeCount', label: 'Active'),
                _HeaderMetric(value: '$exitedCount', label: 'Exited'),
                _HeaderMetric(
                  value: '$waitingCount',
                  label: 'Waiting',
                  tint: waitingCount > 0 ? _rosterAmber(context) : null,
                ),
                _HeaderMetric(value: '$referredCount', label: 'Referred'),
              ],
            ),
          ],
        );

        final controls = Wrap(
          spacing: 8,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            SizedBox(width: 168, child: yearPicker),
            OutlinedButton.icon(
              onPressed: exporting ? null : onExport,
              icon: exporting
                  ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.table_view_outlined, size: 17),
              label: const Text('Export to Excel'),
            ),
            if (onUpdateResults != null)
              OutlinedButton.icon(
                onPressed: onUpdateResults,
                icon: const Icon(Icons.update_rounded, size: 17),
                label: Text(updateLabel),
              ),
            if (onEnroll != null)
              FilledButton.icon(
                onPressed: onEnroll,
                icon: const Icon(Icons.group_add_outlined, size: 17),
                label: const Text('Enroll learners'),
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
            Flexible(
              flex: 0,
              child: controls,
            ),
          ],
        );
      },
    );
  }
}

class _HeaderMetric extends StatelessWidget {
  final String value;
  final String label;
  final Color? tint;

  const _HeaderMetric({required this.value, required this.label, this.tint});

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

/// Interactive 1-click Program Distribution bar (distinct from a KPI bento grid).
class _ProgramBreakdownBar extends StatelessWidget {
  final int totalCount;
  final List<String> programs;
  final Map<String, int> counts;
  final String selectedProgram;
  final ValueChanged<String> onSelect;

  const _ProgramBreakdownBar({
    required this.totalCount,
    required this.programs,
    required this.counts,
    required this.selectedProgram,
    required this.onSelect,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Wrap(
      spacing: 7,
      runSpacing: 6,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Text(
          'PROGRAMS',
          style: theme.textTheme.labelSmall?.copyWith(
            color: colors.onSurfaceVariant,
            fontWeight: FontWeight.w800,
            letterSpacing: 0.7,
          ),
        ),
        const SizedBox(width: 2),
        _ProgramChip(
          label: 'All',
          count: totalCount,
          selected: selectedProgram == 'all',
          onTap: () => onSelect('all'),
        ),
        for (final p in programs)
          _ProgramChip(
            label: p,
            count: counts[p] ?? 0,
            selected: selectedProgram == p,
            onTap: () => onSelect(p),
          ),
      ],
    );
  }
}

class _ProgramChip extends StatelessWidget {
  final String label;
  final int count;
  final bool selected;
  final VoidCallback onTap;

  const _ProgramChip({
    required this.label,
    required this.count,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return InkWell(
      borderRadius: BorderRadius.circular(999),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          color: selected ? colors.primaryContainer.withValues(alpha: 0.55) : colors.surfaceContainerLow,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(
            color: selected ? colors.primary.withValues(alpha: 0.65) : colors.outlineVariant.withValues(alpha: 0.65),
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              label,
              style: theme.textTheme.labelSmall?.copyWith(
                color: selected ? colors.primary : colors.onSurface,
                fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
              ),
            ),
            const SizedBox(width: 6),
            Text(
              '$count',
              style: theme.textTheme.labelSmall?.copyWith(
                color: selected ? colors.primary : colors.onSurfaceVariant,
                fontWeight: FontWeight.w800,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _RosterToolbar extends StatelessWidget {
  final bool tutor;
  final bool hasSchool;
  final _RosterScope scope;
  final ValueChanged<_RosterScope> onScopeChanged;
  final List<Section> sections;
  final int? selectedSectionId;
  final ValueChanged<int?> onSectionChanged;
  final String search;
  final ValueChanged<String> onSearchChanged;
  final String classFilter;
  final List<String> classOptions;
  final bool hasWaiting;
  final ValueChanged<String> onClassChanged;
  final String basisFilter;
  final List<String> basisOptions;
  final ValueChanged<String> onBasisChanged;
  final _RosterStatusFilter statusFilter;
  final ValueChanged<_RosterStatusFilter> onStatusChanged;

  const _RosterToolbar({
    required this.tutor,
    required this.hasSchool,
    required this.scope,
    required this.onScopeChanged,
    required this.sections,
    required this.selectedSectionId,
    required this.onSectionChanged,
    required this.search,
    required this.onSearchChanged,
    required this.classFilter,
    required this.classOptions,
    required this.hasWaiting,
    required this.onClassChanged,
    required this.basisFilter,
    required this.basisOptions,
    required this.onBasisChanged,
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
                if (tutor && hasSchool)
                  Container(
                    padding: const EdgeInsets.all(2),
                    decoration: BoxDecoration(
                      color: colors.surfaceContainer,
                      borderRadius: BorderRadius.circular(BasaRadius.medium),
                      border: Border.all(color: colors.outlineVariant.withValues(alpha: 0.65)),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        _ScopeTab(
                          label: 'My classes',
                          selected: scope == _RosterScope.mine && selectedSectionId == null,
                          onTap: () => onScopeChanged(_RosterScope.mine),
                        ),
                        _ScopeTab(
                          label: 'School',
                          selected: scope == _RosterScope.school && selectedSectionId == null,
                          onTap: () => onScopeChanged(_RosterScope.school),
                        ),
                      ],
                    ),
                  ),
                ConstrainedBox(
                  constraints: const BoxConstraints(minWidth: 210, maxWidth: 280),
                  child: DropdownButtonFormField<int?>(
                    key: ValueKey<Object?>('sec-$selectedSectionId-${sections.length}'),
                    initialValue: sections.any((s) => s.id == selectedSectionId) ? selectedSectionId : null,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      labelText: 'Section',
                      prefixIcon: Icon(Icons.class_outlined, size: 18),
                      isDense: true,
                    ),
                    items: [
                      DropdownMenuItem<int?>(
                        value: null,
                        child: Text(
                          scope == _RosterScope.mine ? 'All my classes' : 'All sections',
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      for (final s in sections)
                        DropdownMenuItem<int?>(
                          value: s.id,
                          child: Text(sectionLabel(s), overflow: TextOverflow.ellipsis),
                        ),
                    ],
                    onChanged: onSectionChanged,
                  ),
                ),
                ConstrainedBox(
                  constraints: const BoxConstraints(minWidth: 190, maxWidth: 250),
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
                  icon: Icons.co_present_outlined,
                  label: classFilter == 'all'
                      ? 'All ARAL classes'
                      : (classFilter == 'waiting' ? 'Waiting for class' : classFilter),
                  items: [
                    const PopupMenuItem(value: 'all', child: Text('All ARAL classes')),
                    if (hasWaiting) const PopupMenuItem(value: 'waiting', child: Text('Waiting for class')),
                    for (final c in classOptions) PopupMenuItem(value: c, child: Text(c)),
                  ],
                  onSelected: onClassChanged,
                ),
                if (basisOptions.length > 1)
                  _CompactMenuFilter(
                    icon: Icons.fact_check_outlined,
                    label: basisFilter == 'all' ? 'All bases' : basisFilter,
                    items: [
                      const PopupMenuItem(value: 'all', child: Text('All bases')),
                      for (final b in basisOptions) PopupMenuItem(value: b, child: Text(b)),
                    ],
                    onSelected: onBasisChanged,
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
                for (final f in _RosterStatusFilter.values)
                  _StatusPillChip(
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

class _ScopeTab extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _ScopeTab({required this.label, required this.selected, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return InkWell(
      borderRadius: BorderRadius.circular(BasaRadius.small),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
        decoration: BoxDecoration(
          color: selected ? colors.primaryContainer.withValues(alpha: 0.6) : Colors.transparent,
          borderRadius: BorderRadius.circular(BasaRadius.small),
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

class _StatusPillChip extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _StatusPillChip({required this.label, required this.selected, required this.onTap});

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

class _DesktopRosterTableCard extends StatelessWidget {
  final List<_RosterEntry> rows;
  final int totalFiltered;
  final int startIdx;
  final int endIdx;
  final int currentPage;
  final int totalPages;
  final int rowsPerPage;
  final _RosterSortCol sortCol;
  final bool sortAsc;
  final bool canEdit;
  final bool showSectionSubtitle;
  final ScrollController scrollController;
  final ValueChanged<_RosterSortCol> onToggleSort;
  final ValueChanged<_RosterEntry> onOpenLearner;
  final ValueChanged<_RosterEntry>? onEditEnrollment;
  final ValueChanged<int> onRowsPerPageChanged;
  final ValueChanged<int> onPageChanged;

  const _DesktopRosterTableCard({
    required this.rows,
    required this.totalFiltered,
    required this.startIdx,
    required this.endIdx,
    required this.currentPage,
    required this.totalPages,
    required this.rowsPerPage,
    required this.sortCol,
    required this.sortAsc,
    required this.canEdit,
    required this.showSectionSubtitle,
    required this.scrollController,
    required this.onToggleSort,
    required this.onOpenLearner,
    required this.onEditEnrollment,
    required this.onRowsPerPageChanged,
    required this.onPageChanged,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    Widget sortHeader(String label, _RosterSortCol col) {
      final active = sortCol == col;
      return InkWell(
        borderRadius: BorderRadius.circular(6),
        onTap: () => onToggleSort(col),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 2, horizontal: 2),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: active ? colors.primary : colors.onSurfaceVariant,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.7,
                  ),
                ),
              ),
              const SizedBox(width: 3),
              Icon(
                active
                    ? (sortAsc ? Icons.arrow_upward_rounded : Icons.arrow_downward_rounded)
                    : Icons.unfold_more_rounded,
                size: 13,
                color: active ? colors.primary : colors.onSurfaceVariant.withValues(alpha: 0.65),
              ),
            ],
          ),
        ),
      );
    }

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
          // Pinned Table Column Header
          Container(
            color: colors.surfaceContainer,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            child: Row(
              children: [
                Expanded(flex: 26, child: sortHeader('LEARNER ($totalFiltered)', _RosterSortCol.learner)),
                const SizedBox(width: 10),
                Expanded(flex: 14, child: sortHeader('PROGRAM', _RosterSortCol.program)),
                const SizedBox(width: 10),
                Expanded(flex: 16, child: sortHeader('ARAL CLASS', _RosterSortCol.aralClass)),
                const SizedBox(width: 10),
                Expanded(
                  flex: 23,
                  child: Text(
                    'PLACEMENT BASIS',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: colors.onSurfaceVariant,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 0.7,
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(flex: 14, child: sortHeader('STATUS', _RosterSortCol.status)),
                const SizedBox(width: 8),
                SizedBox(
                  width: canEdit ? 64 : 26,
                  child: Text(
                    canEdit ? 'ACTIONS' : '',
                    textAlign: TextAlign.right,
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

          // Independently Scrollable Table Body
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
                  final sugDiff = r.suggestedDifference;
                  return InkWell(
                    onTap: () => onOpenLearner(r),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                      child: Row(
                        children: [
                          // LEARNER
                          Expanded(
                            flex: 26,
                            child: Row(
                              children: [
                                LetterBadge(initialOf(r.learnerName), size: 32),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        r.learnerName,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: theme.textTheme.bodySmall?.copyWith(fontWeight: FontWeight.w800),
                                      ),
                                      if (showSectionSubtitle && r.section != null)
                                        Text(
                                          'Grade ${r.section!.gradeLevel} · ${r.section!.sectionName}',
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
                              ],
                            ),
                          ),
                          const SizedBox(width: 10),

                          // PROGRAM
                          Expanded(
                            flex: 14,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  r.programLabel,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: theme.textTheme.bodySmall?.copyWith(fontWeight: FontWeight.w700),
                                ),
                                if (sugDiff != null)
                                  Text(
                                    'Suggested: $sugDiff',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: theme.textTheme.labelSmall?.copyWith(
                                      color: _rosterAmber(context),
                                      fontSize: 10.5,
                                    ),
                                  ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 10),

                          // ARAL CLASS
                          Expanded(
                            flex: 16,
                            child: Text(
                              r.className ?? (r.isActive ? 'Waiting for class' : '—'),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: r.className == null
                                    ? (r.isActive ? _rosterAmber(context) : colors.onSurfaceVariant)
                                    : colors.onSurface,
                                fontWeight: r.className == null ? FontWeight.w700 : FontWeight.w600,
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),

                          // PLACEMENT BASIS
                          Expanded(
                            flex: 23,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    _BasisTag(label: r.basisLabel, isReferral: r.isReferred),
                                    const SizedBox(width: 6),
                                    Expanded(
                                      child: Text(
                                        r.basisDetail,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: theme.textTheme.labelSmall?.copyWith(
                                          color: colors.onSurfaceVariant,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 10),

                          // STATUS
                          Expanded(
                            flex: 14,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                _RosterStatusBadge(entry: r),
                                if (!r.isActive)
                                  Padding(
                                    padding: const EdgeInsets.only(top: 2),
                                    child: Text(
                                      r.exitReasonLabel,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: theme.textTheme.labelSmall?.copyWith(
                                        color: colors.onSurfaceVariant,
                                        fontSize: 10.5,
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),

                          // ACTIONS
                          SizedBox(
                            width: canEdit ? 64 : 26,
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.end,
                              children: [
                                if (canEdit && onEditEnrollment != null)
                                  IconButton(
                                    tooltip: 'Manage enrollment',
                                    icon: const Icon(Icons.more_vert_rounded, size: 18),
                                    visualDensity: VisualDensity.compact,
                                    onPressed: () => onEditEnrollment!(r),
                                  ),
                                Icon(Icons.chevron_right_rounded, size: 18, color: colors.onSurfaceVariant),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
          ),

          // Pinned Pagination Footer
          Divider(height: 1, color: colors.outlineVariant.withValues(alpha: 0.5)),
          _PaginationFooterBar(
            totalFiltered: totalFiltered,
            startIdx: startIdx,
            endIdx: endIdx,
            currentPage: currentPage,
            totalPages: totalPages,
            rowsPerPage: rowsPerPage,
            onRowsPerPageChanged: onRowsPerPageChanged,
            onPageChanged: onPageChanged,
          ),
        ],
      ),
    );
  }
}

class _BasisTag extends StatelessWidget {
  final String label;
  final bool isReferral;
  const _BasisTag({required this.label, required this.isReferral});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
      decoration: BoxDecoration(
        color: colors.surfaceContainer.withValues(alpha: 0.85),
        borderRadius: BorderRadius.circular(5),
        border: Border.all(
          color: isReferral
              ? _rosterAmber(context).withValues(alpha: 0.45)
              : colors.outlineVariant.withValues(alpha: 0.55),
        ),
      ),
      child: Text(
        label,
        style: theme.textTheme.labelSmall?.copyWith(
          fontSize: 10,
          fontWeight: FontWeight.w800,
          color: isReferral ? _rosterAmber(context) : colors.onSurfaceVariant,
        ),
      ),
    );
  }
}

class _RosterStatusBadge extends StatelessWidget {
  final _RosterEntry entry;
  const _RosterStatusBadge({required this.entry});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    final Color tint;
    final String label;
    if (entry.isWaiting) {
      tint = _rosterAmber(context);
      label = 'Waiting';
    } else if (entry.isActive) {
      tint = colors.tertiary;
      label = 'Active';
    } else {
      tint = colors.onSurfaceVariant;
      label = 'Exited';
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2.5),
      decoration: BoxDecoration(
        color: entry.isActive ? tint.withValues(alpha: 0.10) : colors.surfaceContainer.withValues(alpha: 0.8),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(
          color: entry.isActive ? tint.withValues(alpha: 0.35) : colors.outlineVariant.withValues(alpha: 0.55),
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 5.5,
            height: 5.5,
            decoration: BoxDecoration(color: tint, shape: BoxShape.circle),
          ),
          const SizedBox(width: 5),
          Text(
            label,
            style: theme.textTheme.labelSmall?.copyWith(
              color: tint,
              fontWeight: FontWeight.w800,
              fontSize: 10.5,
            ),
          ),
        ],
      ),
    );
  }
}

class _MobileRosterCard extends StatelessWidget {
  final _RosterEntry entry;
  final bool showSection;
  final bool canEdit;
  final VoidCallback onOpen;
  final VoidCallback? onEdit;

  const _MobileRosterCard({
    required this.entry,
    required this.showSection,
    required this.canEdit,
    required this.onOpen,
    required this.onEdit,
  });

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
        onTap: onOpen,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 11, 8, 11),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  LetterBadge(initialOf(entry.learnerName), size: 34),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          entry.learnerName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w800),
                        ),
                        Text(
                          [
                            entry.programLabel,
                            entry.className ?? (entry.isActive ? 'Waiting for class' : 'Exited'),
                            if (showSection && entry.section != null)
                              'G${entry.section!.gradeLevel} ${entry.section!.sectionName}',
                          ].join(' · '),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.labelSmall?.copyWith(color: colors.onSurfaceVariant),
                        ),
                      ],
                    ),
                  ),
                  if (canEdit && onEdit != null)
                    IconButton(
                      tooltip: 'Manage enrollment',
                      icon: const Icon(Icons.more_vert_rounded, size: 19),
                      visualDensity: VisualDensity.compact,
                      onPressed: onEdit,
                    )
                  else
                    Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: Icon(Icons.chevron_right_rounded, size: 18, color: colors.onSurfaceVariant),
                    ),
                ],
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 6,
                runSpacing: 5,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  _RosterStatusBadge(entry: entry),
                  _BasisTag(label: entry.basisLabel, isReferral: entry.isReferred),
                  Text(
                    entry.basisDetail,
                    style: theme.textTheme.labelSmall?.copyWith(color: colors.onSurfaceVariant),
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

class _PaginationFooterBar extends StatelessWidget {
  final int totalFiltered;
  final int startIdx;
  final int endIdx;
  final int currentPage;
  final int totalPages;
  final int rowsPerPage;
  final ValueChanged<int> onRowsPerPageChanged;
  final ValueChanged<int> onPageChanged;
  final bool standalone;

  const _PaginationFooterBar({
    required this.totalFiltered,
    required this.startIdx,
    required this.endIdx,
    required this.currentPage,
    required this.totalPages,
    required this.rowsPerPage,
    required this.onRowsPerPageChanged,
    required this.onPageChanged,
    this.standalone = false,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    final content = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
      child: Wrap(
        spacing: 12,
        runSpacing: 8,
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Text(
            totalFiltered == 0
                ? 'Showing 0 learners'
                : 'Showing ${startIdx + 1}–$endIdx of $totalFiltered ${totalFiltered == 1 ? 'learner' : 'learners'}',
            style: theme.textTheme.labelSmall?.copyWith(
              color: colors.onSurfaceVariant,
              fontWeight: FontWeight.w600,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
          Wrap(
            spacing: 10,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text('Rows:', style: theme.textTheme.labelSmall?.copyWith(color: colors.onSurfaceVariant)),
                  const SizedBox(width: 6),
                  PopupMenuButton<int>(
                    onSelected: onRowsPerPageChanged,
                    itemBuilder: (_) => const [
                      PopupMenuItem(value: 15, child: Text('15 per page')),
                      PopupMenuItem(value: 25, child: Text('25 per page')),
                      PopupMenuItem(value: 50, child: Text('50 per page')),
                    ],
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                      decoration: BoxDecoration(
                        color: colors.surfaceContainer,
                        borderRadius: BorderRadius.circular(BasaRadius.small),
                        border: Border.all(color: colors.outlineVariant.withValues(alpha: 0.65)),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            '$rowsPerPage',
                            style: theme.textTheme.labelSmall?.copyWith(
                              fontWeight: FontWeight.w800,
                              fontFeatures: const [FontFeature.tabularFigures()],
                            ),
                          ),
                          const SizedBox(width: 2),
                          Icon(Icons.arrow_drop_down_rounded, size: 16, color: colors.onSurfaceVariant),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  OutlinedButton(
                    onPressed: currentPage > 0 ? () => onPageChanged(currentPage - 1) : null,
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size(0, 30),
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      visualDensity: VisualDensity.compact,
                    ),
                    child: const Text('Prev'),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    child: Text(
                      'Page ${currentPage + 1} / $totalPages',
                      style: theme.textTheme.labelSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                  OutlinedButton(
                    onPressed: currentPage < totalPages - 1 ? () => onPageChanged(currentPage + 1) : null,
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size(0, 30),
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      visualDensity: VisualDensity.compact,
                    ),
                    child: const Text('Next'),
                  ),
                ],
              ),
            ],
          ),
        ],
      ),
    );

    if (standalone) {
      return Material(
        color: colors.surfaceContainerLow,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(BasaRadius.medium),
          side: BorderSide(color: colors.outlineVariant.withValues(alpha: 0.7)),
        ),
        child: content,
      );
    }
    return Container(color: colors.surfaceContainer.withValues(alpha: 0.5), child: content);
  }
}
