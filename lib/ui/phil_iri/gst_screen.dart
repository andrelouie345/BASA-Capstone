// lib/ui/phil_iri/gst_screen.dart
// Group Screening Test (GST, Phil-IRI Form 1B — docs/handoff/screens/phil-iri.md):
// Screening Data Workspace for Grades 4–10 sections:
// - Standardized header with school hierarchy, compact school year selector,
//   and Excel-only export (TableExportViewModel.xlsx).
// - Smart default section selection + Grade 4–10 Quick-Pick section browser
//   (no empty dead-end state).
// - Compact 4-metric screening summary strip derived strictly from loaded
//   learners and latest GST results.
// - Offline-first searchable, status-filterable, sortable, paginated table
//   with 1-click inline Record / Retake / Remove (unsent latest only) actions
//   and responsive phone learner tiles.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/models/export_table.dart';
import '../../core/models/phil_iri_gst_result.dart';
import '../../core/models/school.dart';
import '../../core/models/section.dart';
import '../../core/models/student.dart';
import '../common/pickers.dart';
import '../common/screen_kit.dart';
import '../common/signed_in_user.dart';
import '../dashboard/dashboard_bento.dart' show schoolHierarchyPath;
import '../theme/basa_theme.dart';

/// Grades 4 to 10 (Phil-IRI English).
bool philIriGrade(Section s) => (int.tryParse(s.gradeLevel) ?? 0) >= 4;

enum _GstStatusFilter {
  all('All'),
  passed('Passed'),
  needsOral('Needs Oral Reading'),
  notScreened('Not Screened');

  final String label;
  const _GstStatusFilter(this.label);
}

enum _GstSortColumn {
  name('Learner Name'),
  lrn('LRN'),
  score('GST Score'),
  status('Screening Status');

  final String label;
  const _GstSortColumn(this.label);
}

enum _LearnerGstState {
  passed('Passed'),
  needsOral('Needs Oral Reading'),
  notScreened('Not Screened');

  final String label;
  const _LearnerGstState(this.label);
}

class _GstRow {
  final int studentId;
  final Student? student;
  final String displayName;
  final String lrn;
  final PhilIriGstResult? latest;
  final int attemptCount;
  final _LearnerGstState state;

  const _GstRow({
    required this.studentId,
    required this.student,
    required this.displayName,
    required this.lrn,
    required this.latest,
    required this.attemptCount,
    required this.state,
  });

  bool get canRemoveLatest => (latest?.id ?? 0) < 0;
}

class _GstWorkspaceData {
  final List<Section> allGstSections;
  final List<School> schools;
  final List<String> years;
  final String? activeYear;
  final List<Section> yearSections;
  final Map<int, int> learnerCountsBySectionId;

  const _GstWorkspaceData({
    required this.allGstSections,
    required this.schools,
    required this.years,
    required this.activeYear,
    required this.yearSections,
    required this.learnerCountsBySectionId,
  });
}

class _GstSectionData {
  final List<Student> learners;
  final List<_GstRow> rows;

  const _GstSectionData({
    required this.learners,
    required this.rows,
  });
}

class GstScreen extends StatefulWidget {
  const GstScreen({super.key});

  @override
  State<GstScreen> createState() => _GstScreenState();
}

class _GstScreenState extends State<GstScreen> {
  static const List<int> _pageSizes = [10, 20, 50];

  // Remembered during the session so returning to GST avoids re-picking.
  static String? _rememberedYear;
  static int? _rememberedSectionId;

  String? _year;
  int? _superadminSchoolId;
  int? _selectedSectionId;
  bool _browsingSections = false;

  String _search = '';
  _GstStatusFilter _statusFilter = _GstStatusFilter.all;
  _GstSortColumn _sortColumn = _GstSortColumn.name;
  bool _sortAscending = true;
  int _rowsPerPage = 10;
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
      _statusFilter = _GstStatusFilter.all;
      _page = 0;
      _clearSearch();
    });
  }

  void _toggleSort(_GstSortColumn column) {
    setState(() {
      if (_sortColumn == column) {
        _sortAscending = !_sortAscending;
      } else {
        _sortColumn = column;
        _sortAscending = column == _GstSortColumn.name || column == _GstSortColumn.lrn;
      }
      _page = 0;
    });
  }

  Future<void> _recordForLearner({
    required Section section,
    required Student student,
    PhilIriGstResult? previous,
    int attemptCount = 0,
  }) async {
    final grade = int.tryParse(section.gradeLevel) ?? 4;
    final maxItems = grade >= 7 ? 40 : 20;
    final entry = await showDialog<_GstEntryInput>(
      context: context,
      builder: (context) => _GstScoreDialog(
        learnerName: _learnerFullName(student),
        lrn: student.lrn,
        grade: grade,
        maxItems: maxItems,
        previous: previous,
        attemptCount: attemptCount,
      ),
    );
    if (entry == null || !mounted) return;
    final vm = vmsOf(context).philIri;
    final saved = await runAction(
      context,
      () => vm.recordGst(
        studentId: student.id!,
        sectionId: section.id!,
        schoolYear: section.schoolYear,
        totalScore: entry.total,
        literalCorrect: entry.literal,
        inferentialCorrect: entry.inferential,
        criticalCorrect: entry.critical,
      ),
      done: previous == null ? 'GST score saved.' : 'GST retake saved.',
      where: 'GstScreen',
    );
    if (saved != null && mounted) {
      setState(() => _sectionReload++);
    }
  }

  Future<void> _recordPicker({
    required Section section,
    required List<Student> learners,
    required List<_GstRow> rows,
  }) async {
    if (learners.isEmpty) {
      showNote(context, 'No learners in this section on this device.');
      return;
    }
    final rowByStudent = {for (final r in rows) r.studentId: r};
    // Unscreened learners first so recording a class takes fewer scrolls.
    final ordered = [...learners]..sort((a, b) {
      final aScreened = rowByStudent[a.id]?.latest != null ? 1 : 0;
      final bScreened = rowByStudent[b.id]?.latest != null ? 1 : 0;
      if (aScreened != bScreened) return aScreened.compareTo(bScreened);
      return studentLabel(a).toLowerCase().compareTo(studentLabel(b).toLowerCase());
    });
    final student = await pickOne<Student>(
      context,
      title: 'Choose a learner',
      options: ordered,
      label: (s) {
        final r = rowByStudent[s.id];
        if (r?.latest == null) return '${studentLabel(s)} · Not screened';
        return '${studentLabel(s)} · ${r!.latest!.totalScore}/${r.latest!.maxScore} (${r.state.label})';
      },
    );
    if (student == null || !mounted) return;
    final existing = rowByStudent[student.id];
    await _recordForLearner(
      section: section,
      student: student,
      previous: existing?.latest,
      attemptCount: existing?.attemptCount ?? 0,
    );
  }

  Future<void> _removeLatest(PhilIriGstResult g, String name) async {
    final ok = await confirm(
      context,
      title: 'Remove this GST score?',
      body: '$name: ${g.totalScore}/${g.maxScore} (${g.wholePercent}%) on ${g.takenAt}.\n\n$removeUnsentWarning',
      action: 'Remove',
      destructive: true,
    );
    if (!ok || !mounted) return;
    final vm = vmsOf(context).philIri;
    if (await runStep(
          context,
          () => vm.removeGst(g.id!),
          done: 'GST score removed.',
          where: 'GstScreen',
        ) &&
        mounted) {
      setState(() => _sectionReload++);
    }
  }

  Future<void> _exportExcel({
    required Section section,
    required String? schoolName,
    required List<_GstRow> filteredRows,
  }) async {
    if (_exporting) return;
    if (filteredRows.isEmpty) {
      showNote(context, 'Nothing to export for the current filters.');
      return;
    }
    final tableExport = vmsOf(context).tableExport;
    final filters = <String>[
      'Grade ${section.gradeLevel} · ${section.sectionName}',
      if (_statusFilter != _GstStatusFilter.all) 'Status: ${_statusFilter.label}',
      if (_search.trim().isNotEmpty) 'Search: ${_search.trim()}',
      'Sort: ${_sortColumn.label} (${_sortAscending ? 'ascending' : 'descending'})',
    ];
    final table = ExportTable(
      'GST - Grade ${section.gradeLevel} ${section.sectionName}',
      school: schoolName,
      schoolYear: section.schoolYear,
      filters: filters,
      columns: const [
        ExportColumn('LRN'),
        ExportColumn('Learner Name'),
        ExportColumn('GST Score', kind: ExportColumnKind.number),
        ExportColumn('Max Score', kind: ExportColumnKind.number),
        ExportColumn('Percent', kind: ExportColumnKind.number),
        ExportColumn('Literal', kind: ExportColumnKind.number),
        ExportColumn('Inferential', kind: ExportColumnKind.number),
        ExportColumn('Critical', kind: ExportColumnKind.number),
        ExportColumn('Attempt', kind: ExportColumnKind.number),
        ExportColumn('Date Taken'),
        ExportColumn('Screening Status'),
      ],
      rows: [
        for (final r in filteredRows)
          [
            r.lrn,
            r.displayName,
            r.latest?.totalScore,
            r.latest?.maxScore,
            r.latest?.wholePercent,
            r.latest?.literalCorrect,
            r.latest?.inferentialCorrect,
            r.latest?.criticalCorrect,
            r.latest?.attemptNo,
            r.latest?.takenAt ?? '',
            r.state.label,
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
      where: 'GstScreen.exportExcel',
    );
    if (!mounted) return;
    setState(() => _exporting = false);
    if (path != null) await showSaved(context, path);
  }

  List<_GstRow> _applyFilterAndSort(List<_GstRow> allRows) {
    final filtered = [
      for (final r in allRows)
        if (_matchesStatus(r) &&
            matchesSearch(_search, [
              r.displayName,
              r.lrn,
              if (r.student != null) '${r.student!.firstName} ${r.student!.lastName}',
            ]))
          r,
    ];
    filtered.sort(_compareRows);
    return filtered;
  }

  bool _matchesStatus(_GstRow r) => switch (_statusFilter) {
    _GstStatusFilter.all => true,
    _GstStatusFilter.passed => r.state == _LearnerGstState.passed,
    _GstStatusFilter.needsOral => r.state == _LearnerGstState.needsOral,
    _GstStatusFilter.notScreened => r.state == _LearnerGstState.notScreened,
  };

  int _compareRows(_GstRow a, _GstRow b) {
    int cmp;
    switch (_sortColumn) {
      case _GstSortColumn.name:
        cmp = a.displayName.toLowerCase().compareTo(b.displayName.toLowerCase());
      case _GstSortColumn.lrn:
        cmp = a.lrn.compareTo(b.lrn);
      case _GstSortColumn.score:
        // Unscreened rows stay at the bottom regardless of sort direction.
        if (a.latest == null && b.latest == null) {
          cmp = a.displayName.toLowerCase().compareTo(b.displayName.toLowerCase());
          return cmp;
        }
        if (a.latest == null) return 1;
        if (b.latest == null) return -1;
        cmp = a.latest!.percent.compareTo(b.latest!.percent);
        if (cmp == 0) cmp = a.latest!.totalScore.compareTo(b.latest!.totalScore);
      case _GstSortColumn.status:
        int rank(_LearnerGstState s) => switch (s) {
          _LearnerGstState.passed => 0,
          _LearnerGstState.needsOral => 1,
          _LearnerGstState.notScreened => 2,
        };
        cmp = rank(a.state).compareTo(rank(b.state));
    }
    if (cmp == 0) {
      cmp = a.displayName.toLowerCase().compareTo(b.displayName.toLowerCase());
    }
    return _sortAscending ? cmp : -cmp;
  }

  @override
  Widget build(BuildContext context) {
    final me = vmsOf(context).auth.currentUser;
    final superadmin = me != null && isSuperadmin(me);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Group Screening Test'),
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
        maxWidth: 1220,
        children: [
          LoadView<_GstWorkspaceData>(
            where: 'GstScreen',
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

              final counts = <int, int>{};
              for (final s in yearSections) {
                if (s.id != null) {
                  counts[s.id!] = (await vms.student.localStudents(s.id!)).length;
                }
              }

              return _GstWorkspaceData(
                allGstSections: allSections,
                schools: schools,
                years: years,
                activeYear: activeYear,
                yearSections: yearSections,
                learnerCountsBySectionId: counts,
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

              // Smart default: auto-select first available Grade 4–10 section when none matches.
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
              final schoolNameById = {for (final e in schoolById.entries) e.key: e.value.schoolName};

              if (data.allGstSections.isEmpty) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _GstWorkspaceHeader(
                      hierarchy: hierarchy,
                      years: data.years,
                      activeYear: data.activeYear,
                      onYearChanged: null,
                      schools: superadmin && data.schools.length > 1 ? data.schools : const [],
                      selectedSchoolId: _superadminSchoolId,
                      onSchoolChanged: null,
                      exportButton: null,
                    ),
                    const SizedBox(height: 16),
                    const EmptyNote(
                      'No Grade 4–10 sections on this device yet. Download the latest data first.',
                      icon: Icons.class_outlined,
                    ),
                  ],
                );
              }

              // When no section is selected or user toggled "Browse sections", show Quick-Pick Grid.
              if (selectedSection == null || _browsingSections) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _GstWorkspaceHeader(
                      hierarchy: hierarchy,
                      years: data.years,
                      activeYear: data.activeYear,
                      onYearChanged: (y) {
                        _rememberedYear = y;
                        _rememberedSectionId = null;
                        setState(() {
                          _year = y;
                          _selectedSectionId = null;
                          _browsingSections = false;
                          _page = 0;
                          _clearSearch();
                        });
                      },
                      schools: superadmin && data.schools.length > 1 ? data.schools : const [],
                      selectedSchoolId: _superadminSchoolId,
                      onSchoolChanged: (id) => setState(() {
                        _superadminSchoolId = id;
                        _selectedSectionId = null;
                        _page = 0;
                      }),
                      exportButton: null,
                    ),
                    const SizedBox(height: 12),
                    _GstSectionControlBar(
                      sections: scopedSections,
                      selected: selectedSection,
                      schoolNames: multiSchool ? schoolNameById : null,
                      browsingSections: true,
                      onSectionChanged: (s) {
                        if (s != null) _selectSection(s);
                      },
                      onToggleBrowse: selectedSection == null
                          ? null
                          : () => setState(() => _browsingSections = false),
                    ),
                    const SizedBox(height: 14),
                    _GstSectionQuickPickGrid(
                      sections: scopedSections,
                      selectedId: selectedSection?.id,
                      learnerCounts: data.learnerCountsBySectionId,
                      schoolNames: multiSchool ? schoolNameById : null,
                      onPick: _selectSection,
                    ),
                  ],
                );
              }

              final currentSection = selectedSection;
              final currentSchoolName = schoolById[currentSection.schoolId]?.schoolName;

              return LoadView<_GstSectionData>(
                key: ValueKey<String>('gst-sec-${currentSection.id}-$_sectionSelectionSeq'),
                where: 'GstScreen.section',
                reloadKey: '${currentSection.id}-${currentSection.schoolYear}-$_sectionReload',
                loadingLabel: 'Loading GST scores for ${currentSection.sectionName}…',
                load: (vms) async {
                  final results = await vms.philIri.gstForSection(
                    currentSection.id!,
                    schoolYear: currentSection.schoolYear,
                  );
                  final learners = await vms.student.localStudents(currentSection.id!);

                  final attemptsByStudent = <int, List<PhilIriGstResult>>{};
                  for (final g in results) {
                    (attemptsByStudent[g.studentId] ??= []).add(g);
                  }
                  final latestByStudent = <int, PhilIriGstResult>{};
                  for (final e in attemptsByStudent.entries) {
                    e.value.sort((a, b) {
                      final byAttempt = (a.attemptNo ?? 0).compareTo(b.attemptNo ?? 0);
                      if (byAttempt != 0) return byAttempt;
                      return a.takenAt.compareTo(b.takenAt);
                    });
                    latestByStudent[e.key] = e.value.last;
                  }

                  final passedByStudent = <int, bool>{};
                  for (final e in latestByStudent.entries) {
                    passedByStudent[e.key] = await vms.philIri.gstPassed(e.value);
                  }

                  final learnerIds = <int>{};
                  final rows = <_GstRow>[];
                  for (final student in learners) {
                    final sid = student.id;
                    if (sid == null) continue;
                    learnerIds.add(sid);
                    final latest = latestByStudent[sid];
                    final state = latest == null
                        ? _LearnerGstState.notScreened
                        : (passedByStudent[sid] == true
                            ? _LearnerGstState.passed
                            : _LearnerGstState.needsOral);
                    rows.add(_GstRow(
                      studentId: sid,
                      student: student,
                      displayName: _learnerFullName(student),
                      lrn: student.lrn,
                      latest: latest,
                      attemptCount: attemptsByStudent[sid]?.length ?? 0,
                      state: state,
                    ));
                  }

                  // Keep any GST result whose learner is not in the active roster visible.
                  for (final e in latestByStudent.entries) {
                    if (learnerIds.contains(e.key)) continue;
                    final passed = passedByStudent[e.key] == true;
                    rows.add(_GstRow(
                      studentId: e.key,
                      student: null,
                      displayName: 'Learner #${e.key} (not in local roster)',
                      lrn: '—',
                      latest: e.value,
                      attemptCount: attemptsByStudent[e.key]?.length ?? 1,
                      state: passed ? _LearnerGstState.passed : _LearnerGstState.needsOral,
                    ));
                  }

                  return _GstSectionData(learners: learners, rows: rows);
                },
                builder: (context, sectionData, _) {
                  final allRows = sectionData.rows;
                  final totalLearners = allRows.length;
                  final passedCount = allRows.where((r) => r.state == _LearnerGstState.passed).length;
                  final needsOralCount = allRows.where((r) => r.state == _LearnerGstState.needsOral).length;
                  final notScreenedCount = allRows.where((r) => r.state == _LearnerGstState.notScreened).length;
                  final screenedCount = passedCount + needsOralCount;

                  final filteredRows = _applyFilterAndSort(allRows);
                  final totalPages = filteredRows.isEmpty ? 1 : ((filteredRows.length - 1) ~/ _rowsPerPage) + 1;
                  final safePage = _page.clamp(0, totalPages - 1);
                  final startIndex = safePage * _rowsPerPage;
                  final endIndex = (startIndex + _rowsPerPage).clamp(0, filteredRows.length);
                  final pageRows = filteredRows.isEmpty
                      ? const <_GstRow>[]
                      : filteredRows.sublist(startIndex, endIndex);

                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _GstWorkspaceHeader(
                        hierarchy: hierarchy,
                        years: data.years,
                        activeYear: data.activeYear,
                        onYearChanged: (y) {
                          _rememberedYear = y;
                          _rememberedSectionId = null;
                          setState(() {
                            _year = y;
                            _selectedSectionId = null;
                            _browsingSections = false;
                            _page = 0;
                            _clearSearch();
                          });
                        },
                        schools: superadmin && data.schools.length > 1 ? data.schools : const [],
                        selectedSchoolId: _superadminSchoolId,
                        onSchoolChanged: (id) => setState(() {
                          _superadminSchoolId = id;
                          _selectedSectionId = null;
                          _page = 0;
                        }),
                        exportButton: _GstExportButton(
                          exporting: _exporting,
                          enabled: filteredRows.isNotEmpty,
                          onPressed: () => _exportExcel(
                            section: currentSection,
                            schoolName: currentSchoolName,
                            filteredRows: filteredRows,
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                      _GstSectionControlBar(
                        sections: scopedSections,
                        selected: currentSection,
                        schoolNames: multiSchool ? schoolNameById : null,
                        browsingSections: false,
                        onSectionChanged: (s) {
                          if (s != null) _selectSection(s);
                        },
                        onToggleBrowse: scopedSections.length > 1
                            ? () => setState(() => _browsingSections = true)
                            : null,
                      ),
                      const SizedBox(height: 12),
                      _GstSummaryStrip(
                        totalLearners: totalLearners,
                        screenedCount: screenedCount,
                        passedCount: passedCount,
                        needsOralCount: needsOralCount,
                        notScreenedCount: notScreenedCount,
                      ),
                      const SizedBox(height: 12),
                      _GstWorkspaceCard(
                        searchController: _searchController,
                        search: _search,
                        onSearchChanged: (v) => setState(() {
                          _search = v;
                          _page = 0;
                        }),
                        onClearSearch: () => setState(_clearSearch),
                        statusFilter: _statusFilter,
                        onStatusChanged: (f) => setState(() {
                          _statusFilter = f;
                          _page = 0;
                        }),
                        allCount: totalLearners,
                        passedCount: passedCount,
                        needsOralCount: needsOralCount,
                        notScreenedCount: notScreenedCount,
                        sortColumn: _sortColumn,
                        sortAscending: _sortAscending,
                        onSortColumn: _toggleSort,
                        onToggleDirection: () => setState(() {
                          _sortAscending = !_sortAscending;
                          _page = 0;
                        }),
                        onRecordScore: sectionData.learners.isEmpty
                            ? null
                            : () => _recordPicker(
                                section: currentSection,
                                learners: sectionData.learners,
                                rows: allRows,
                              ),
                        tableChild: AnimatedSwitcher(
                          duration: const Duration(milliseconds: 180),
                          child: KeyedSubtree(
                            key: ValueKey<String>(
                              'gst-${currentSection.id}-${_statusFilter.name}-${_sortColumn.name}-$_sortAscending-$safePage-$_rowsPerPage-${_search.trim()}',
                            ),
                            child: allRows.isEmpty
                                ? const Padding(
                                    padding: EdgeInsets.all(20),
                                    child: EmptyNote(
                                      'No learners enrolled in this section on this device yet.',
                                      icon: Icons.people_outline_rounded,
                                    ),
                                  )
                                : filteredRows.isEmpty
                                ? Padding(
                                    padding: const EdgeInsets.all(20),
                                    child: Column(
                                      children: [
                                        const EmptyNote(
                                          'No learners match the current search or status filter.',
                                          icon: Icons.search_off_rounded,
                                        ),
                                        const SizedBox(height: 8),
                                        TextButton.icon(
                                          onPressed: () => setState(() {
                                            _statusFilter = _GstStatusFilter.all;
                                            _clearSearch();
                                          }),
                                          icon: const Icon(Icons.filter_alt_off_outlined, size: 18),
                                          label: const Text('Reset filters'),
                                        ),
                                      ],
                                    ),
                                  )
                                : LayoutBuilder(
                                    builder: (context, constraints) {
                                      final isDesktop = constraints.maxWidth >= 780;
                                      if (isDesktop) {
                                        return _GstDesktopTable(
                                          rows: pageRows,
                                          sortColumn: _sortColumn,
                                          sortAscending: _sortAscending,
                                          onSort: _toggleSort,
                                          onRecord: (r) => _recordForLearner(
                                            section: currentSection,
                                            student: r.student!,
                                            previous: r.latest,
                                            attemptCount: r.attemptCount,
                                          ),
                                          onRemove: (r) => _removeLatest(r.latest!, r.displayName),
                                        );
                                      }
                                      return _GstMobileList(
                                        rows: pageRows,
                                        onRecord: (r) => _recordForLearner(
                                          section: currentSection,
                                          student: r.student!,
                                          previous: r.latest,
                                          attemptCount: r.attemptCount,
                                        ),
                                        onRemove: (r) => _removeLatest(r.latest!, r.displayName),
                                      );
                                    },
                                  ),
                          ),
                        ),
                        footer: filteredRows.isEmpty
                            ? null
                            : _GstPaginationBar(
                                rowsPerPage: _rowsPerPage,
                                pageSizes: _pageSizes,
                                startIndex: startIndex,
                                endIndex: endIndex,
                                totalCount: filteredRows.length,
                                page: safePage,
                                totalPages: totalPages,
                                onRowsPerPageChanged: (n) => setState(() {
                                  _rowsPerPage = n;
                                  _page = 0;
                                }),
                                onPrev: safePage > 0 ? () => setState(() => _page = safePage - 1) : null,
                                onNext: safePage + 1 < totalPages
                                    ? () => setState(() => _page = safePage + 1)
                                    : null,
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

int _compareSections(Section a, Section b) {
  final ga = int.tryParse(a.gradeLevel) ?? 99;
  final gb = int.tryParse(b.gradeLevel) ?? 99;
  if (ga != gb) return ga.compareTo(gb);
  return a.sectionName.toLowerCase().compareTo(b.sectionName.toLowerCase());
}

String _learnerFullName(Student s) {
  final last = s.lastName.trim();
  final first = s.firstName.trim();
  final mid = (s.middleName ?? '').trim();
  final given = mid.isEmpty ? first : '$first ${mid[0]}.';
  if (last.isEmpty) return given.isEmpty ? s.lrn : given;
  if (given.isEmpty) return last;
  return '$last, $given';
}

String _schoolEyebrow(School school) {
  final path = schoolHierarchyPath(school);
  if (path.isEmpty) return school.schoolName;
  return '$path › ${school.schoolName}';
}

// ---- Header ----

class _GstWorkspaceHeader extends StatelessWidget {
  final String hierarchy;
  final List<String> years;
  final String? activeYear;
  final ValueChanged<String>? onYearChanged;
  final List<School> schools;
  final int? selectedSchoolId;
  final ValueChanged<int?>? onSchoolChanged;
  final Widget? exportButton;

  const _GstWorkspaceHeader({
    required this.hierarchy,
    required this.years,
    required this.activeYear,
    required this.onYearChanged,
    required this.schools,
    required this.selectedSchoolId,
    required this.onSchoolChanged,
    required this.exportButton,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final text = theme.textTheme;

    return LayoutBuilder(
      builder: (context, constraints) {
        final compact = constraints.maxWidth < 720;

        final heading = Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              hierarchy.toUpperCase(),
              style: text.labelSmall?.copyWith(
                color: colors.primary,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.7,
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            const SizedBox(height: 4),
            Text(
              'Group Screening Test',
              style: text.headlineSmall?.copyWith(
                fontWeight: FontWeight.w800,
                color: colors.onSurface,
                letterSpacing: -0.3,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              'Grades 4–10 · Phil-IRI Form 1B Class Screening Record',
              style: text.bodySmall?.copyWith(color: colors.onSurfaceVariant),
            ),
          ],
        );

        final controls = Wrap(
          spacing: 10,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            if (schools.isNotEmpty)
              SizedBox(
                width: compact ? 220 : 210,
                child: DropdownButtonFormField<int?>(
                  key: ValueKey<int?>(selectedSchoolId),
                  initialValue: selectedSchoolId,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: 'School',
                    isDense: true,
                    contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                    prefixIcon: Icon(Icons.account_balance_outlined, size: 18),
                  ),
                  items: [
                    const DropdownMenuItem<int?>(
                      value: null,
                      child: Text('All schools', overflow: TextOverflow.ellipsis),
                    ),
                    for (final s in schools)
                      DropdownMenuItem<int?>(
                        value: s.id,
                        child: Text(s.schoolName, overflow: TextOverflow.ellipsis),
                      ),
                  ],
                  onChanged: onSchoolChanged,
                ),
              ),
            if (years.isNotEmpty)
              SizedBox(
                width: 156,
                child: DropdownButtonFormField<String>(
                  key: ValueKey<String?>(activeYear),
                  initialValue: activeYear,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: 'School year',
                    isDense: true,
                    contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                    prefixIcon: Icon(Icons.calendar_today_outlined, size: 16),
                  ),
                  items: [
                    for (final y in years)
                      DropdownMenuItem<String>(
                        value: y,
                        child: Text(y, overflow: TextOverflow.ellipsis),
                      ),
                  ],
                  onChanged: (v) {
                    if (v != null) onYearChanged?.call(v);
                  },
                ),
              ),
            ?exportButton,
          ],
        );

        return Container(
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
          decoration: BoxDecoration(
            color: colors.surfaceContainerLowest,
            borderRadius: BorderRadius.circular(BasaRadius.large),
            border: Border.all(color: colors.outlineVariant.withValues(alpha: 0.7)),
          ),
          child: compact
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    heading,
                    const SizedBox(height: 12),
                    controls,
                  ],
                )
              : Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Expanded(child: heading),
                    const SizedBox(width: 16),
                    controls,
                  ],
                ),
        );
      },
    );
  }
}

class _GstExportButton extends StatelessWidget {
  final bool exporting;
  final bool enabled;
  final VoidCallback onPressed;

  const _GstExportButton({
    required this.exporting,
    required this.enabled,
    required this.onPressed,
  });

  @override
  Widget build(BuildContext context) {
    return OutlinedButton.icon(
      onPressed: enabled && !exporting ? onPressed : null,
      icon: exporting
          ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
          : const Icon(Icons.table_view_outlined, size: 18),
      label: Text(exporting ? 'Exporting…' : 'Export to Excel'),
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(0, 44),
        padding: const EdgeInsets.symmetric(horizontal: 14),
      ),
    );
  }
}

// ---- Section Control Bar & Quick-Pick Grid ----

class _GstSectionControlBar extends StatelessWidget {
  final List<Section> sections;
  final Section? selected;
  final Map<int, String>? schoolNames;
  final bool browsingSections;
  final ValueChanged<Section?> onSectionChanged;
  final VoidCallback? onToggleBrowse;

  const _GstSectionControlBar({
    required this.sections,
    required this.selected,
    required this.schoolNames,
    required this.browsingSections,
    required this.onSectionChanged,
    required this.onToggleBrowse,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final grade = selected == null ? null : int.tryParse(selected!.gradeLevel);
    final scaleLabel = grade == null
        ? null
        : grade >= 7
        ? '40-item scale (Grades 7–10)'
        : '20-item scale (Grades 4–6)';

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: colors.surfaceContainerLow,
        borderRadius: BorderRadius.circular(BasaRadius.medium),
        border: Border.all(color: colors.outlineVariant.withValues(alpha: 0.65)),
      ),
      child: Wrap(
        spacing: 12,
        runSpacing: 10,
        crossAxisAlignment: WrapCrossAlignment.center,
        alignment: WrapAlignment.spaceBetween,
        children: [
          Wrap(
            spacing: 10,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              ConstrainedBox(
                constraints: const BoxConstraints(minWidth: 240, maxWidth: 380),
                child: MenuAnchor(
                  key: ValueKey<String>('gst-section-${selected?.id}-${sections.length}'),
                  menuChildren: [
                    for (final s in sections)
                      MenuItemButton(
                        leadingIcon: Icon(
                          s.id == selected?.id ? Icons.check_rounded : Icons.class_outlined,
                          size: 18,
                          color: s.id == selected?.id ? colors.primary : colors.onSurfaceVariant,
                        ),
                        onPressed: () => onSectionChanged(s),
                        child: Text(
                          sectionLabel(s, schoolNames),
                          overflow: TextOverflow.ellipsis,
                          style: s.id == selected?.id
                              ? theme.textTheme.bodyMedium?.copyWith(
                                  fontWeight: FontWeight.w700,
                                  color: colors.primary,
                                )
                              : theme.textTheme.bodyMedium,
                        ),
                      ),
                  ],
                  builder: (context, controller, _) => InkWell(
                    borderRadius: BorderRadius.circular(BasaRadius.medium),
                    onTap: () => controller.isOpen ? controller.close() : controller.open(),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                      decoration: BoxDecoration(
                        color: colors.surfaceContainerLowest,
                        borderRadius: BorderRadius.circular(BasaRadius.medium),
                        border: Border.all(
                          color: controller.isOpen ? colors.primary : colors.outlineVariant,
                          width: controller.isOpen ? 1.5 : 1,
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.class_outlined, size: 18, color: colors.primary),
                          const SizedBox(width: 8),
                          Text(
                            'Section',
                            style: theme.textTheme.labelMedium?.copyWith(
                              color: colors.onSurfaceVariant,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(width: 8),
                          Container(
                            width: 1,
                            height: 16,
                            color: colors.outlineVariant.withValues(alpha: 0.7),
                          ),
                          const SizedBox(width: 8),
                          Flexible(
                            child: Text(
                              selected == null
                                  ? 'Choose a section'
                                  : sectionLabel(selected!, schoolNames),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.bodyMedium?.copyWith(
                                fontWeight: FontWeight.w600,
                                color: colors.onSurface,
                              ),
                            ),
                          ),
                          const SizedBox(width: 6),
                          Icon(
                            controller.isOpen
                                ? Icons.keyboard_arrow_up_rounded
                                : Icons.keyboard_arrow_down_rounded,
                            size: 20,
                            color: colors.onSurfaceVariant,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              if (scaleLabel != null)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  decoration: BoxDecoration(
                    color: colors.surfaceContainerLowest,
                    borderRadius: BorderRadius.circular(BasaRadius.small),
                    border: Border.all(color: colors.outlineVariant.withValues(alpha: 0.6)),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.fact_check_outlined, size: 15, color: colors.primary),
                      const SizedBox(width: 6),
                      Flexible(
                        child: Text(
                          scaleLabel,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.labelMedium?.copyWith(
                            color: colors.onSurfaceVariant,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
          if (onToggleBrowse != null)
            TextButton.icon(
              onPressed: onToggleBrowse,
              icon: Icon(
                browsingSections ? Icons.table_rows_outlined : Icons.grid_view_rounded,
                size: 18,
              ),
              label: Text(browsingSections ? 'Back to scores' : 'All Grade 4–10 sections (${sections.length})'),
            ),
        ],
      ),
    );
  }
}

class _GstSectionQuickPickGrid extends StatelessWidget {
  final List<Section> sections;
  final int? selectedId;
  final Map<int, int> learnerCounts;
  final Map<int, String>? schoolNames;
  final ValueChanged<Section> onPick;

  const _GstSectionQuickPickGrid({
    required this.sections,
    required this.selectedId,
    required this.learnerCounts,
    required this.schoolNames,
    required this.onPick,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    if (sections.isEmpty) {
      return const EmptyNote(
        'No Grade 4–10 sections match this school year.',
        icon: Icons.class_outlined,
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(left: 2, bottom: 10),
          child: Text(
            'Choose a Grade 4–10 section to view or record GST scores',
            style: theme.textTheme.titleSmall?.copyWith(
              color: colors.onSurfaceVariant,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
        LayoutBuilder(
          builder: (context, constraints) {
            final columns = constraints.maxWidth >= 960
                ? 3
                : constraints.maxWidth >= 600
                ? 2
                : 1;
            const gap = 12.0;
            final tileWidth = (constraints.maxWidth - gap * (columns - 1)) / columns;

            return Wrap(
              spacing: gap,
              runSpacing: gap,
              children: [
                for (final s in sections)
                  SizedBox(
                    width: tileWidth,
                    child: _QuickPickSectionTile(
                      section: s,
                      selected: s.id == selectedId,
                      learnerCount: learnerCounts[s.id] ?? 0,
                      schoolName: schoolNames?[s.schoolId],
                      onTap: () => onPick(s),
                    ),
                  ),
              ],
            );
          },
        ),
      ],
    );
  }
}

class _QuickPickSectionTile extends StatelessWidget {
  final Section section;
  final bool selected;
  final int learnerCount;
  final String? schoolName;
  final VoidCallback onTap;

  const _QuickPickSectionTile({
    required this.section,
    required this.selected,
    required this.learnerCount,
    required this.schoolName,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final grade = int.tryParse(section.gradeLevel) ?? 4;
    final maxItems = grade >= 7 ? 40 : 20;

    return Material(
      color: selected ? colors.primaryContainer.withValues(alpha: 0.35) : colors.surfaceContainerLowest,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(BasaRadius.medium),
        side: BorderSide(
          color: selected ? colors.primary : colors.outlineVariant.withValues(alpha: 0.7),
          width: selected ? 1.5 : 1,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            children: [
              Container(
                width: 44,
                height: 44,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: colors.primaryContainer,
                  borderRadius: BorderRadius.circular(BasaRadius.small),
                ),
                child: Text(
                  'G${section.gradeLevel}',
                  style: theme.textTheme.titleSmall?.copyWith(
                    color: colors.onPrimaryContainer,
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
                      section.sectionName,
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                        color: colors.onSurface,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      [
                        '$learnerCount ${learnerCount == 1 ? 'learner' : 'learners'}',
                        '$maxItems-item GST',
                        ?schoolName,
                      ].join(' · '),
                      style: theme.textTheme.bodySmall?.copyWith(color: colors.onSurfaceVariant),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
              Icon(Icons.chevron_right_rounded, color: colors.onSurfaceVariant),
            ],
          ),
        ),
      ),
    );
  }
}

// ---- Slim 4-Metric Screening Summary Strip ----

class _GstSummaryStrip extends StatelessWidget {
  final int totalLearners;
  final int screenedCount;
  final int passedCount;
  final int needsOralCount;
  final int notScreenedCount;

  const _GstSummaryStrip({
    required this.totalLearners,
    required this.screenedCount,
    required this.passedCount,
    required this.needsOralCount,
    required this.notScreenedCount,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final ratio = totalLearners == 0 ? 0.0 : screenedCount / totalLearners;
    final pct = (ratio * 100).round();

    final items = [
      _SummarySegment(
        icon: Icons.groups_outlined,
        iconColor: colors.primary,
        label: 'Total Learners',
        value: '$totalLearners',
        detail: totalLearners == 1 ? 'Enrolled in section' : 'Enrolled in section',
      ),
      _SummarySegment(
        icon: Icons.fact_check_outlined,
        iconColor: colors.primary,
        label: 'Screened',
        value: '$screenedCount / $totalLearners',
        detail: '$pct% complete',
        progress: ratio,
      ),
      _SummarySegment(
        icon: Icons.check_circle_outline_rounded,
        iconColor: colors.tertiary,
        label: 'Passed (Exempt)',
        value: '$passedCount',
        valueColor: colors.tertiary,
        detail: screenedCount == 0
            ? 'No scores yet'
            : '${((passedCount / screenedCount) * 100).round()}% of screened',
      ),
      _SummarySegment(
        icon: Icons.record_voice_over_outlined,
        iconColor: colors.secondary,
        label: 'Needs Oral Reading',
        value: '$needsOralCount',
        valueColor: colors.secondary,
        detail: '$notScreenedCount not yet screened',
      ),
    ];

    return Container(
      decoration: BoxDecoration(
        color: colors.surfaceContainerLowest,
        borderRadius: BorderRadius.circular(BasaRadius.medium),
        border: Border.all(color: colors.outlineVariant.withValues(alpha: 0.7)),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          if (constraints.maxWidth >= 780) {
            return IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (var i = 0; i < items.length; i++) ...[
                    if (i > 0) VerticalDivider(width: 1, thickness: 1, color: colors.outlineVariant.withValues(alpha: 0.55)),
                    Expanded(child: items[i]),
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
                    Expanded(child: items[0]),
                    VerticalDivider(width: 1, thickness: 1, color: colors.outlineVariant.withValues(alpha: 0.55)),
                    Expanded(child: items[1]),
                  ],
                ),
              ),
              Divider(height: 1, thickness: 1, color: colors.outlineVariant.withValues(alpha: 0.55)),
              IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(child: items[2]),
                    VerticalDivider(width: 1, thickness: 1, color: colors.outlineVariant.withValues(alpha: 0.55)),
                    Expanded(child: items[3]),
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

class _SummarySegment extends StatelessWidget {
  final IconData icon;
  final Color iconColor;
  final String label;
  final String value;
  final Color? valueColor;
  final String detail;
  final double? progress;

  const _SummarySegment({
    required this.icon,
    required this.iconColor,
    required this.label,
    required this.value,
    this.valueColor,
    required this.detail,
    this.progress,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.center,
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
          const SizedBox(height: 6),
          Text(
            value,
            style: theme.textTheme.titleLarge?.copyWith(
              fontWeight: FontWeight.w800,
              color: valueColor ?? colors.onSurface,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          const SizedBox(height: 4),
          if (progress != null) ...[
            ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(
                value: progress!.clamp(0.0, 1.0),
                minHeight: 4,
                backgroundColor: colors.surfaceContainerHighest,
                color: colors.primary,
              ),
            ),
            const SizedBox(height: 4),
          ],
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

// ---- Main Workspace Card (Toolbar + Table/List + Pagination) ----

class _GstWorkspaceCard extends StatelessWidget {
  final TextEditingController searchController;
  final String search;
  final ValueChanged<String> onSearchChanged;
  final VoidCallback onClearSearch;
  final _GstStatusFilter statusFilter;
  final ValueChanged<_GstStatusFilter> onStatusChanged;
  final int allCount;
  final int passedCount;
  final int needsOralCount;
  final int notScreenedCount;
  final _GstSortColumn sortColumn;
  final bool sortAscending;
  final ValueChanged<_GstSortColumn> onSortColumn;
  final VoidCallback onToggleDirection;
  final VoidCallback? onRecordScore;
  final Widget tableChild;
  final Widget? footer;

  const _GstWorkspaceCard({
    required this.searchController,
    required this.search,
    required this.onSearchChanged,
    required this.onClearSearch,
    required this.statusFilter,
    required this.onStatusChanged,
    required this.allCount,
    required this.passedCount,
    required this.needsOralCount,
    required this.notScreenedCount,
    required this.sortColumn,
    required this.sortAscending,
    required this.onSortColumn,
    required this.onToggleDirection,
    required this.onRecordScore,
    required this.tableChild,
    required this.footer,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    int countFor(_GstStatusFilter f) => switch (f) {
      _GstStatusFilter.all => allCount,
      _GstStatusFilter.passed => passedCount,
      _GstStatusFilter.needsOral => needsOralCount,
      _GstStatusFilter.notScreened => notScreenedCount,
    };

    return Container(
      decoration: BoxDecoration(
        color: colors.surfaceContainerLowest,
        borderRadius: BorderRadius.circular(BasaRadius.large),
        border: Border.all(color: colors.outlineVariant.withValues(alpha: 0.7)),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
            child: LayoutBuilder(
              builder: (context, constraints) {
                final narrow = constraints.maxWidth < 740;
                final searchField = ConstrainedBox(
                  constraints: BoxConstraints(
                    minWidth: narrow ? constraints.maxWidth : 240,
                    maxWidth: narrow ? constraints.maxWidth : 320,
                  ),
                  child: TextField(
                    controller: searchController,
                    onChanged: onSearchChanged,
                    decoration: InputDecoration(
                      isDense: true,
                      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
                      prefixIcon: const Icon(Icons.search_rounded, size: 18),
                      labelText: 'Search name or LRN',
                      suffixIcon: search.isEmpty
                          ? null
                          : IconButton(
                              tooltip: 'Clear search',
                              icon: const Icon(Icons.close_rounded, size: 18),
                              onPressed: onClearSearch,
                            ),
                    ),
                  ),
                );

                final recordButton = FilledButton.icon(
                  onPressed: onRecordScore,
                  icon: const Icon(Icons.add_rounded, size: 18),
                  label: const Text('Record a score'),
                  style: FilledButton.styleFrom(
                    minimumSize: const Size(0, 42),
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                  ),
                );

                final chips = Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final f in _GstStatusFilter.values)
                      ChoiceChip(
                        key: ValueKey<String>('gst-filter-${f.name}'),
                        label: Text('${f.label} (${countFor(f)})'),
                        selected: statusFilter == f,
                        visualDensity: VisualDensity.compact,
                        onSelected: (_) => onStatusChanged(f),
                      ),
                  ],
                );

                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (narrow) ...[
                      searchField,
                      const SizedBox(height: 10),
                      chips,
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Expanded(
                            child: DropdownButtonFormField<_GstSortColumn>(
                              key: ValueKey<_GstSortColumn>(sortColumn),
                              initialValue: sortColumn,
                              isExpanded: true,
                              decoration: const InputDecoration(
                                labelText: 'Sort by',
                                isDense: true,
                                contentPadding: EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                              ),
                              items: [
                                for (final c in _GstSortColumn.values)
                                  DropdownMenuItem<_GstSortColumn>(
                                    value: c,
                                    child: Text(c.label, overflow: TextOverflow.ellipsis),
                                  ),
                              ],
                              onChanged: (c) {
                                if (c != null) onSortColumn(c);
                              },
                            ),
                          ),
                          const SizedBox(width: 6),
                          IconButton.outlined(
                            tooltip: sortAscending ? 'Ascending' : 'Descending',
                            onPressed: onToggleDirection,
                            icon: Icon(
                              sortAscending ? Icons.arrow_upward_rounded : Icons.arrow_downward_rounded,
                              size: 18,
                            ),
                          ),
                          const SizedBox(width: 8),
                          recordButton,
                        ],
                      ),
                    ] else ...[
                      Row(
                        children: [
                          searchField,
                          const Spacer(),
                          recordButton,
                        ],
                      ),
                      const SizedBox(height: 10),
                      chips,
                    ],
                  ],
                );
              },
            ),
          ),
          Divider(height: 1, thickness: 1, color: colors.outlineVariant.withValues(alpha: 0.6)),
          tableChild,
          if (footer != null) ...[
            Divider(height: 1, thickness: 1, color: colors.outlineVariant.withValues(alpha: 0.6)),
            footer!,
          ],
        ],
      ),
    );
  }
}

// ---- Desktop Sortable Table ----

class _GstDesktopTable extends StatelessWidget {
  final List<_GstRow> rows;
  final _GstSortColumn sortColumn;
  final bool sortAscending;
  final ValueChanged<_GstSortColumn> onSort;
  final ValueChanged<_GstRow> onRecord;
  final ValueChanged<_GstRow> onRemove;

  const _GstDesktopTable({
    required this.rows,
    required this.sortColumn,
    required this.sortAscending,
    required this.onSort,
    required this.onRecord,
    required this.onRemove,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          color: colors.surfaceContainerLow,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          child: Row(
            children: [
              Expanded(
                flex: 3,
                child: _SortableHeaderCell(
                  label: 'Learner Name',
                  active: sortColumn == _GstSortColumn.name,
                  ascending: sortAscending,
                  onTap: () => onSort(_GstSortColumn.name),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                flex: 2,
                child: _SortableHeaderCell(
                  label: 'LRN',
                  active: sortColumn == _GstSortColumn.lrn,
                  ascending: sortAscending,
                  onTap: () => onSort(_GstSortColumn.lrn),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                flex: 3,
                child: _SortableHeaderCell(
                  label: 'GST Score',
                  active: sortColumn == _GstSortColumn.score,
                  ascending: sortAscending,
                  onTap: () => onSort(_GstSortColumn.score),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                flex: 3,
                child: _SortableHeaderCell(
                  label: 'Screening Status',
                  active: sortColumn == _GstSortColumn.status,
                  ascending: sortAscending,
                  onTap: () => onSort(_GstSortColumn.status),
                ),
              ),
              const SizedBox(width: 12),
              SizedBox(
                width: 148,
                child: Text(
                  'Action',
                  textAlign: TextAlign.right,
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: colors.onSurfaceVariant,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
        ),
        for (var i = 0; i < rows.length; i++) ...[
          if (i > 0) Divider(height: 1, thickness: 1, color: colors.outlineVariant.withValues(alpha: 0.45)),
          _GstDesktopRow(
            row: rows[i],
            onRecord: rows[i].student == null ? null : () => onRecord(rows[i]),
            onRemove: rows[i].canRemoveLatest ? () => onRemove(rows[i]) : null,
          ),
        ],
      ],
    );
  }
}

class _SortableHeaderCell extends StatelessWidget {
  final String label;
  final bool active;
  final bool ascending;
  final VoidCallback onTap;

  const _SortableHeaderCell({
    required this.label,
    required this.active,
    required this.ascending,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final fg = active ? colors.primary : colors.onSurfaceVariant;

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(6),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 2),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(
              child: Text(
                label,
                style: theme.textTheme.labelMedium?.copyWith(
                  color: fg,
                  fontWeight: FontWeight.w700,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            const SizedBox(width: 4),
            Icon(
              active
                  ? (ascending ? Icons.arrow_upward_rounded : Icons.arrow_downward_rounded)
                  : Icons.unfold_more_rounded,
              size: 15,
              color: active ? colors.primary : colors.onSurfaceVariant.withValues(alpha: 0.55),
            ),
          ],
        ),
      ),
    );
  }
}

class _GstDesktopRow extends StatefulWidget {
  final _GstRow row;
  final VoidCallback? onRecord;
  final VoidCallback? onRemove;

  const _GstDesktopRow({
    required this.row,
    required this.onRecord,
    required this.onRemove,
  });

  @override
  State<_GstDesktopRow> createState() => _GstDesktopRowState();
}

class _GstDesktopRowState extends State<_GstDesktopRow> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final r = widget.row;
    final g = r.latest;

    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 120),
        color: _hovered ? colors.surfaceContainerHigh.withValues(alpha: 0.45) : colors.surfaceContainerLowest,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
        child: Row(
          children: [
            Expanded(
              flex: 3,
              child: Row(
                children: [
                  LetterBadge(initialOf(r.displayName)),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      r.displayName,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                        color: colors.onSurface,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              flex: 2,
              child: Text(
                r.lrn,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colors.onSurfaceVariant,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              flex: 3,
              child: _ScoreCell(gst: g, attemptCount: r.attemptCount),
            ),
            const SizedBox(width: 12),
            Expanded(
              flex: 3,
              child: Align(
                alignment: Alignment.centerLeft,
                child: _GstStatusPill(state: r.state),
              ),
            ),
            const SizedBox(width: 12),
            SizedBox(
              width: 148,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  if (widget.onRecord != null)
                    g == null
                        ? FilledButton.tonalIcon(
                            onPressed: widget.onRecord,
                            icon: const Icon(Icons.edit_note_rounded, size: 17),
                            label: const Text('Record'),
                            style: FilledButton.styleFrom(
                              minimumSize: const Size(0, 34),
                              padding: const EdgeInsets.symmetric(horizontal: 12),
                              textStyle: theme.textTheme.labelMedium?.copyWith(fontWeight: FontWeight.w700),
                            ),
                          )
                        : OutlinedButton(
                            onPressed: widget.onRecord,
                            style: OutlinedButton.styleFrom(
                              minimumSize: const Size(0, 34),
                              padding: const EdgeInsets.symmetric(horizontal: 12),
                              textStyle: theme.textTheme.labelMedium?.copyWith(fontWeight: FontWeight.w600),
                            ),
                            child: const Text('Retake'),
                          ),
                  if (widget.onRemove != null) ...[
                    const SizedBox(width: 4),
                    IconButton(
                      tooltip: 'Remove unsent score',
                      onPressed: widget.onRemove,
                      icon: Icon(Icons.delete_outline, size: 19, color: colors.error),
                      visualDensity: VisualDensity.compact,
                    ),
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

// ---- Responsive Mobile List ----

class _GstMobileList extends StatelessWidget {
  final List<_GstRow> rows;
  final ValueChanged<_GstRow> onRecord;
  final ValueChanged<_GstRow> onRemove;

  const _GstMobileList({
    required this.rows,
    required this.onRecord,
    required this.onRemove,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < rows.length; i++) ...[
          if (i > 0) Divider(height: 1, thickness: 1, color: colors.outlineVariant.withValues(alpha: 0.45)),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    LetterBadge(initialOf(rows[i].displayName)),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            rows[i].displayName,
                            style: theme.textTheme.bodyMedium?.copyWith(
                              fontWeight: FontWeight.w700,
                              color: colors.onSurface,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            'LRN ${rows[i].lrn}',
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: colors.onSurfaceVariant,
                              fontFeatures: const [FontFeature.tabularFigures()],
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    _GstStatusPill(state: rows[i].state),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Expanded(
                      child: _ScoreCell(gst: rows[i].latest, attemptCount: rows[i].attemptCount),
                    ),
                    const SizedBox(width: 8),
                    if (rows[i].student != null)
                      rows[i].latest == null
                          ? FilledButton.tonalIcon(
                              onPressed: () => onRecord(rows[i]),
                              icon: const Icon(Icons.edit_note_rounded, size: 17),
                              label: const Text('Record'),
                              style: FilledButton.styleFrom(
                                minimumSize: const Size(0, 34),
                                padding: const EdgeInsets.symmetric(horizontal: 12),
                              ),
                            )
                          : OutlinedButton(
                              onPressed: () => onRecord(rows[i]),
                              style: OutlinedButton.styleFrom(
                                minimumSize: const Size(0, 34),
                                padding: const EdgeInsets.symmetric(horizontal: 12),
                              ),
                              child: const Text('Retake'),
                            ),
                    if (rows[i].canRemoveLatest) ...[
                      const SizedBox(width: 4),
                      IconButton(
                        tooltip: 'Remove unsent score',
                        onPressed: () => onRemove(rows[i]),
                        icon: Icon(Icons.delete_outline, size: 19, color: colors.error),
                        visualDensity: VisualDensity.compact,
                      ),
                    ],
                  ],
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}

class _ScoreCell extends StatelessWidget {
  final PhilIriGstResult? gst;
  final int attemptCount;

  const _ScoreCell({required this.gst, required this.attemptCount});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final g = gst;

    if (g == null) {
      return Text(
        'Not yet screened',
        style: theme.textTheme.bodySmall?.copyWith(color: colors.onSurfaceVariant),
      );
    }

    final hasBreakdown =
        g.literalCorrect != null || g.inferentialCorrect != null || g.criticalCorrect != null;
    final subParts = <String>[
      if (hasBreakdown)
        'L ${g.literalCorrect ?? '-'} · I ${g.inferentialCorrect ?? '-'} · C ${g.criticalCorrect ?? '-'}',
      formatHumanDate(g.takenAt),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 6,
          runSpacing: 2,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(
              '${g.totalScore}/${g.maxScore} · ${g.wholePercent}%',
              style: theme.textTheme.bodyMedium?.copyWith(
                fontWeight: FontWeight.w700,
                color: colors.onSurface,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
            if (attemptCount > 1)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                decoration: BoxDecoration(
                  color: colors.surfaceContainerHigh,
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  'Attempt #${g.attemptNo ?? attemptCount}',
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: colors.onSurfaceVariant,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 2),
        Text(
          subParts.join(' · '),
          style: theme.textTheme.labelSmall?.copyWith(color: colors.onSurfaceVariant),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
      ],
    );
  }
}

class _GstStatusPill extends StatelessWidget {
  final _LearnerGstState state;

  const _GstStatusPill({required this.state});

  @override
  Widget build(BuildContext context) {
    return switch (state) {
      _LearnerGstState.passed => const StatusChip(
        'Passed',
        tone: StatusTone.good,
        icon: Icons.check_circle_outline_rounded,
        shrink: true,
      ),
      _LearnerGstState.needsOral => const StatusChip(
        'Needs Oral Reading',
        tone: StatusTone.warn,
        icon: Icons.record_voice_over_outlined,
        shrink: true,
      ),
      _LearnerGstState.notScreened => const StatusChip(
        'Not Screened',
        tone: StatusTone.neutral,
        icon: Icons.schedule_rounded,
        shrink: true,
      ),
    };
  }
}

// ---- Pagination Bar ----

class _GstPaginationBar extends StatelessWidget {
  final int rowsPerPage;
  final List<int> pageSizes;
  final int startIndex;
  final int endIndex;
  final int totalCount;
  final int page;
  final int totalPages;
  final ValueChanged<int> onRowsPerPageChanged;
  final VoidCallback? onPrev;
  final VoidCallback? onNext;

  const _GstPaginationBar({
    required this.rowsPerPage,
    required this.pageSizes,
    required this.startIndex,
    required this.endIndex,
    required this.totalCount,
    required this.page,
    required this.totalPages,
    required this.onRowsPerPageChanged,
    required this.onPrev,
    required this.onNext,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      child: Wrap(
        spacing: 12,
        runSpacing: 8,
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'Rows per page:',
                style: theme.textTheme.bodySmall?.copyWith(color: colors.onSurfaceVariant),
              ),
              const SizedBox(width: 8),
              DropdownButton<int>(
                key: const ValueKey<String>('gst-rows-per-page'),
                value: rowsPerPage,
                underline: const SizedBox.shrink(),
                isDense: true,
                borderRadius: BorderRadius.circular(BasaRadius.small),
                items: [
                  for (final n in pageSizes) DropdownMenuItem<int>(value: n, child: Text('$n')),
                ],
                onChanged: (n) {
                  if (n != null) onRowsPerPageChanged(n);
                },
              ),
            ],
          ),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                'Showing ${startIndex + 1}–$endIndex of $totalCount',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colors.onSurfaceVariant,
                  fontWeight: FontWeight.w600,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
              OutlinedButton.icon(
                onPressed: onPrev,
                icon: const Icon(Icons.chevron_left_rounded, size: 18),
                label: const Text('Prev'),
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(0, 34),
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                ),
              ),
              OutlinedButton.icon(
                onPressed: onNext,
                iconAlignment: IconAlignment.end,
                icon: const Icon(Icons.chevron_right_rounded, size: 18),
                label: const Text('Next'),
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(0, 34),
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

// ---- Score Entry Modal ----

class _GstEntryInput {
  final int total;
  final int? literal;
  final int? inferential;
  final int? critical;

  const _GstEntryInput({
    required this.total,
    this.literal,
    this.inferential,
    this.critical,
  });
}

class _GstScoreDialog extends StatefulWidget {
  final String learnerName;
  final String lrn;
  final int grade;
  final int maxItems;
  final PhilIriGstResult? previous;
  final int attemptCount;

  const _GstScoreDialog({
    required this.learnerName,
    required this.lrn,
    required this.grade,
    required this.maxItems,
    required this.previous,
    required this.attemptCount,
  });

  @override
  State<_GstScoreDialog> createState() => _GstScoreDialogState();
}

class _GstScoreDialogState extends State<_GstScoreDialog> {
  final _totalCtrl = TextEditingController();
  final _literalCtrl = TextEditingController();
  final _inferentialCtrl = TextEditingController();
  final _criticalCtrl = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _totalCtrl.dispose();
    _literalCtrl.dispose();
    _inferentialCtrl.dispose();
    _criticalCtrl.dispose();
    super.dispose();
  }

  void _submit() {
    final total = int.tryParse(_totalCtrl.text.trim());
    if (total == null) {
      setState(() => _error = 'Enter a whole number for the total score.');
      return;
    }
    int? parseOpt(TextEditingController c, String label) {
      final raw = c.text.trim();
      if (raw.isEmpty) return null;
      final v = int.tryParse(raw);
      if (v == null) {
        setState(() => _error = '$label must be a whole number.');
      }
      return v;
    }

    _error = null;
    final l = parseOpt(_literalCtrl, 'Literal');
    if (_error != null) return;
    final i = parseOpt(_inferentialCtrl, 'Inferential');
    if (_error != null) return;
    final c = parseOpt(_criticalCtrl, 'Critical');
    if (_error != null) return;

    Navigator.of(context).pop(
      _GstEntryInput(total: total, literal: l, inferential: i, critical: c),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final prev = widget.previous;
    final isRetake = prev != null;

    return AlertDialog(
      title: Text(isRetake ? 'Record GST retake' : 'Record GST score'),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 440),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: colors.surfaceContainerLow,
                  borderRadius: BorderRadius.circular(BasaRadius.medium),
                  border: Border.all(color: colors.outlineVariant.withValues(alpha: 0.6)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      widget.learnerName,
                      style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'LRN ${widget.lrn} · Grade ${widget.grade} (out of ${widget.maxItems})',
                      style: theme.textTheme.bodySmall?.copyWith(color: colors.onSurfaceVariant),
                    ),
                    if (isRetake) ...[
                      const SizedBox(height: 6),
                      Text(
                        'Previous score: ${prev.totalScore}/${prev.maxScore} (${prev.wholePercent}%) on ${formatHumanDate(prev.takenAt)}. Recording Attempt #${widget.attemptCount + 1} (newest score counts).',
                        style: theme.textTheme.labelSmall?.copyWith(color: colors.primary),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 14),
              TextField(
                key: const ValueKey<String>('gst-total-field'),
                controller: _totalCtrl,
                autofocus: true,
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                decoration: InputDecoration(
                  labelText: 'Total score (0–${widget.maxItems})',
                  suffixText: '/ ${widget.maxItems}',
                ),
                onSubmitted: (_) => _submit(),
              ),
              const SizedBox(height: 14),
              Text(
                'Question-type breakdown (optional)',
                style: theme.textTheme.labelMedium?.copyWith(
                  color: colors.onSurfaceVariant,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      key: const ValueKey<String>('gst-literal-field'),
                      controller: _literalCtrl,
                      keyboardType: TextInputType.number,
                      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                      decoration: const InputDecoration(
                        labelText: 'Literal',
                        isDense: true,
                        contentPadding: EdgeInsets.symmetric(horizontal: 10, vertical: 12),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextField(
                      key: const ValueKey<String>('gst-inferential-field'),
                      controller: _inferentialCtrl,
                      keyboardType: TextInputType.number,
                      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                      decoration: const InputDecoration(
                        labelText: 'Inferential',
                        isDense: true,
                        contentPadding: EdgeInsets.symmetric(horizontal: 10, vertical: 12),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextField(
                      key: const ValueKey<String>('gst-critical-field'),
                      controller: _criticalCtrl,
                      keyboardType: TextInputType.number,
                      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                      decoration: const InputDecoration(
                        labelText: 'Critical',
                        isDense: true,
                        contentPadding: EdgeInsets.symmetric(horizontal: 10, vertical: 12),
                      ),
                    ),
                  ),
                ],
              ),
              if (_error != null) ...[
                const SizedBox(height: 10),
                Text(
                  _error!,
                  style: theme.textTheme.bodySmall?.copyWith(color: colors.error, fontWeight: FontWeight.w600),
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _submit,
          child: Text(isRetake ? 'Save retake' : 'Save score'),
        ),
      ],
    );
  }
}
