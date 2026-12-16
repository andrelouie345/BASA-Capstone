// lib/ui/phil_iri/phil_iri_section_screen.dart
// Section Phil-IRI sessions (docs/handoff/screens/phil-iri.md):
// Cohesive Phil-IRI Section Roster & Overview workspace for Grades 4–10:
// - Standardized header with school hierarchy, compact school year selector,
//   and Excel-only export (TableExportViewModel.xlsx).
// - Smart default section selection + Grade 4–10 Quick-Pick section cards
//   (eliminating the dead-end empty state).
// - Full-width, equal-height 4-KPI summary strip derived strictly from the
//   loaded learners, round sessions, and Phil-IRI reading profiles.
// - Offline-first search (name/LRN), status & reading-level filter chips,
//   sort selector, single-target clickable learner cards with semantic
//   reading-level pills and pagination.
import 'package:flutter/material.dart';

import '../../core/models/export_table.dart';
import '../../core/models/phil_iri_assessment.dart';
import '../../core/models/phil_iri_types.dart';
import '../../core/models/school.dart';
import '../../core/models/section.dart';
import '../../core/models/student.dart';
import '../common/pickers.dart';
import '../common/screen_kit.dart';
import '../common/signed_in_user.dart';
import '../dashboard/dashboard_bento.dart' show schoolHierarchyPath;
import '../theme/basa_theme.dart';
import 'gst_screen.dart';
import 'learner_results_screen.dart';
import 'session_screen.dart';

/// "in progress", "completed", "finalized".
String philIriStatusLabel(PhilIriStatus s) => switch (s) {
  PhilIriStatus.inProgress => 'In progress',
  PhilIriStatus.completed => 'Completed',
  PhilIriStatus.finalized => 'Finalized',
};

/// A session's status as a chip: in progress = warn, completed = good, finalized = locked.
StatusChip philIriStatusChip(PhilIriStatus s) => switch (s) {
  PhilIriStatus.inProgress => StatusChip(
    philIriStatusLabel(s),
    tone: StatusTone.warn,
    icon: Icons.pending_outlined,
    shrink: true,
  ),
  PhilIriStatus.completed => StatusChip(
    philIriStatusLabel(s),
    tone: StatusTone.good,
    icon: Icons.check_circle_outline,
    shrink: true,
  ),
  PhilIriStatus.finalized => StatusChip(
    philIriStatusLabel(s),
    icon: Icons.lock_outline,
    shrink: true,
  ),
};

enum _PhilIriFilter {
  all('All'),
  assessed('Assessed'),
  notAssessed('Not assessed'),
  independent('Independent'),
  instructional('Instructional'),
  needsSupport('Needs Support');

  final String label;
  const _PhilIriFilter(this.label);
}

enum _PhilIriSort {
  name('Name (A–Z)'),
  level('Reading Level'),
  latestSession('Latest Session');

  final String label;
  const _PhilIriSort(this.label);
}

class _LearnerRow {
  final Student student;
  final String displayName;
  final List<PhilIriAssessment> sessions;
  final PhilIriAssessment? latestSession;
  final PhilIriLevel? profile;
  final bool assessedInRound;
  final bool showValues;

  const _LearnerRow({
    required this.student,
    required this.displayName,
    required this.sessions,
    required this.latestSession,
    required this.profile,
    required this.assessedInRound,
    required this.showValues,
  });

  bool get needsSupport =>
      profile == PhilIriLevel.frustration ||
      profile == PhilIriLevel.struggling ||
      profile == PhilIriLevel.nonReader;

  bool get isFinalized => latestSession?.isFinalized == true;
}

class _PhilIriWorkspaceData {
  final List<Section> allSections;
  final List<School> schools;
  final List<String> years;
  final String? activeYear;
  final List<Section> yearSections;
  final Map<int, int> learnerCounts;
  final Map<int, int> assessedCounts;

  const _PhilIriWorkspaceData({
    required this.allSections,
    required this.schools,
    required this.years,
    required this.activeYear,
    required this.yearSections,
    required this.learnerCounts,
    required this.assessedCounts,
  });
}

class _PhilIriSectionData {
  final List<Student> learners;
  final List<PhilIriAssessment> sessions;
  final List<_LearnerRow> rows;

  const _PhilIriSectionData({
    required this.learners,
    required this.sessions,
    required this.rows,
  });
}

class PhilIriSectionScreen extends StatefulWidget {
  const PhilIriSectionScreen({super.key});

  @override
  State<PhilIriSectionScreen> createState() => _PhilIriSectionScreenState();
}

class _PhilIriSectionScreenState extends State<PhilIriSectionScreen> {
  static const List<int> _pageSizes = [12, 20, 50];

  // Remembered during the session so returning skips re-picking.
  static String? _rememberedYear;
  static int? _rememberedSectionId;
  static PhilIriRound _rememberedRound = PhilIriRound.bosy;

  String? _year;
  int? _superadminSchoolId;
  int? _selectedSectionId;
  PhilIriRound _round = _rememberedRound;
  bool _browsingSections = false;

  String _search = '';
  _PhilIriFilter _filter = _PhilIriFilter.all;
  _PhilIriSort _sort = _PhilIriSort.name;
  bool _sortAscending = true;
  int _rowsPerPage = 12;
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
    _round = _rememberedRound;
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
      _filter = _PhilIriFilter.all;
      _page = 0;
      _clearSearch();
    });
  }

  void _selectRound(PhilIriRound round) {
    _rememberedRound = round;
    setState(() {
      _round = round;
      _filter = _PhilIriFilter.all;
      _page = 0;
    });
  }

  Future<void> _openSession(int id) async {
    await Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => PhilIriSessionScreen(assessmentId: id)),
    );
    if (mounted) {
      setState(() {
        _sectionReload++;
        _workspaceReload++;
      });
    }
  }

  Future<void> _openResults(Student student, Section section) async {
    await Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => LearnerResultsScreen(student: student, section: section)),
    );
    if (mounted) setState(() => _sectionReload++);
  }

  Future<void> _startForStudent(Section section, Student student, {required bool askFirst}) async {
    if (askFirst) {
      final ok = await confirm(
        context,
        title: 'Start a ${_round.label} session?',
        body: 'Begin a new Phil-IRI ${_round.label} assessment session for ${_learnerFullName(student)} (LRN ${student.lrn}).',
        action: 'Start session',
      );
      if (!ok || !mounted) return;
    }
    final vm = vmsOf(context).philIri;
    final a = await runAction(
      context,
      () => vm.startSession(
        studentId: student.id!,
        sectionId: section.id!,
        schoolYear: section.schoolYear,
        round: _round,
      ),
      where: 'PhilIriSection',
    );
    if (a?.id != null && mounted) await _openSession(a!.id!);
  }

  Future<void> _startPicker({
    required Section section,
    required List<Student> learners,
    required List<_LearnerRow> rows,
  }) async {
    if (learners.isEmpty) {
      showNote(context, 'No learners in this section on this device.');
      return;
    }
    final rowByStudent = {for (final r in rows) r.student.id: r};
    final ordered = [...learners]..sort((a, b) {
      final aHas = (rowByStudent[a.id]?.sessions.isNotEmpty ?? false) ? 1 : 0;
      final bHas = (rowByStudent[b.id]?.sessions.isNotEmpty ?? false) ? 1 : 0;
      if (aHas != bHas) return aHas.compareTo(bHas);
      return _learnerFullName(a).toLowerCase().compareTo(_learnerFullName(b).toLowerCase());
    });
    final student = await pickOne<Student>(
      context,
      title: 'Start a ${_round.label} session for',
      options: ordered,
      label: (s) {
        final r = rowByStudent[s.id];
        if (r == null || r.sessions.isEmpty) return '${studentLabel(s)} · Not assessed';
        final label = r.profile?.label ?? philIriStatusLabel(r.latestSession!.status);
        return '${studentLabel(s)} · $label';
      },
    );
    if (student == null || !mounted) return;
    await _startForStudent(section, student, askFirst: false);
  }

  Future<void> _exportExcel({
    required Section section,
    required String? schoolName,
    required List<_LearnerRow> rowsToExport,
  }) async {
    if (_exporting) return;
    if (rowsToExport.isEmpty) {
      showNote(context, 'Nothing to export for the current filters.');
      return;
    }
    final tableExport = vmsOf(context).tableExport;
    final filters = <String>[
      'Grade ${section.gradeLevel} · ${section.sectionName}',
      'Round: ${_round.label}',
      if (_filter != _PhilIriFilter.all) 'Filter: ${_filter.label}',
      if (_search.trim().isNotEmpty) 'Search: ${_search.trim()}',
      'Sort: ${_sort.label} (${_sortAscending ? 'ascending' : 'descending'})',
    ];
    final table = ExportTable(
      'Phil-IRI ${_round.label} - Grade ${section.gradeLevel} ${section.sectionName}',
      school: schoolName,
      schoolYear: section.schoolYear,
      filters: filters,
      columns: const [
        ExportColumn('LRN'),
        ExportColumn('Learner Name'),
        ExportColumn('Reading Level'),
        ExportColumn('Session Status'),
        ExportColumn('Sessions', kind: ExportColumnKind.number),
        ExportColumn('Latest Session Date'),
      ],
      rows: [
        for (final r in rowsToExport)
          [
            r.student.lrn,
            r.displayName,
            r.profile?.label ?? 'Not assessed',
            r.latestSession == null ? 'No session' : philIriStatusLabel(r.latestSession!.status),
            r.sessions.length,
            r.latestSession?.assessedAt ?? '',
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
      where: 'PhilIriSectionScreen.exportExcel',
    );
    if (!mounted) return;
    setState(() => _exporting = false);
    if (path != null) await showSaved(context, path);
  }

  List<_LearnerRow> _applyFilterAndSort(List<_LearnerRow> allRows) {
    final filtered = [
      for (final r in allRows)
        if (_matchesFilter(r) &&
            matchesSearch(_search, [
              r.displayName,
              r.student.lrn,
              '${r.student.firstName} ${r.student.lastName}',
              r.profile?.label,
            ]))
          r,
    ];
    filtered.sort(_compareRows);
    return filtered;
  }

  bool _matchesFilter(_LearnerRow r) => switch (_filter) {
    _PhilIriFilter.all => true,
    _PhilIriFilter.assessed => r.assessedInRound,
    _PhilIriFilter.notAssessed => !r.assessedInRound,
    _PhilIriFilter.independent => r.profile == PhilIriLevel.independent,
    _PhilIriFilter.instructional => r.profile == PhilIriLevel.instructional,
    _PhilIriFilter.needsSupport => r.needsSupport,
  };

  int _compareRows(_LearnerRow a, _LearnerRow b) {
    int cmp;
    switch (_sort) {
      case _PhilIriSort.name:
        cmp = a.displayName.toLowerCase().compareTo(b.displayName.toLowerCase());
      case _PhilIriSort.level:
        int rank(PhilIriLevel? l) => switch (l) {
          PhilIriLevel.independent => 0,
          PhilIriLevel.instructional => 1,
          PhilIriLevel.frustration => 2,
          PhilIriLevel.struggling => 3,
          PhilIriLevel.nonReader => 4,
          null => 5,
        };
        if (a.profile == null && b.profile == null) {
          return a.displayName.toLowerCase().compareTo(b.displayName.toLowerCase());
        }
        if (a.profile == null) return 1;
        if (b.profile == null) return -1;
        cmp = rank(a.profile).compareTo(rank(b.profile));
      case _PhilIriSort.latestSession:
        final ad = a.latestSession?.assessedAt;
        final bd = b.latestSession?.assessedAt;
        if (ad == null && bd == null) {
          return a.displayName.toLowerCase().compareTo(b.displayName.toLowerCase());
        }
        if (ad == null) return 1;
        if (bd == null) return -1;
        cmp = ad.compareTo(bd);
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
        title: const Text('Phil-IRI by section'),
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
          LoadView<_PhilIriWorkspaceData>(
            where: 'PhilIriSection',
            reloadKey: '$_year-${_round.name}-$_workspaceReload',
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
              final assessedCounts = <int, int>{};
              for (final s in yearSections) {
                final sid = s.id;
                if (sid == null) continue;
                final students = await vms.student.localStudents(sid);
                learnerCounts[sid] = students.length;
                await vms.philIri.loadForSection(sid, schoolYear: s.schoolYear, round: _round);
                final studentIdsWithDone = {
                  for (final a in vms.philIri.assessments)
                    if (a.status != PhilIriStatus.inProgress) a.studentId,
                };
                assessedCounts[sid] = studentIdsWithDone.length;
              }

              return _PhilIriWorkspaceData(
                allSections: allSections,
                schools: schools,
                years: years,
                activeYear: activeYear,
                yearSections: yearSections,
                learnerCounts: learnerCounts,
                assessedCounts: assessedCounts,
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

              // Smart default: auto-select remembered or first available Grade 4–10 section.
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

              if (data.allSections.isEmpty) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _PhilIriHeader(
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

              if (selectedSection == null || _browsingSections) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _PhilIriHeader(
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
                    _PhilIriControlBar(
                      sections: scopedSections,
                      selected: selectedSection,
                      schoolNames: multiSchool ? schoolNameById : null,
                      round: _round,
                      browsingSections: true,
                      onSectionChanged: (s) {
                        if (s != null) _selectSection(s);
                      },
                      onRoundChanged: _selectRound,
                      onToggleBrowse: selectedSection == null
                          ? null
                          : () => setState(() => _browsingSections = false),
                    ),
                    const SizedBox(height: 14),
                    _PhilIriSectionQuickPickGrid(
                      sections: scopedSections,
                      selectedId: selectedSection?.id,
                      round: _round,
                      learnerCounts: data.learnerCounts,
                      assessedCounts: data.assessedCounts,
                      schoolNames: multiSchool ? schoolNameById : null,
                      onPick: _selectSection,
                    ),
                  ],
                );
              }

              final currentSection = selectedSection;
              final currentSchoolName = schoolById[currentSection.schoolId]?.schoolName;

              return LoadView<_PhilIriSectionData>(
                key: ValueKey<String>('phil-iri-sec-${currentSection.id}-${_round.name}-$_sectionSelectionSeq'),
                where: 'PhilIriSection.section',
                reloadKey: '${currentSection.id}-${_round.name}-$_sectionReload',
                loadingLabel: 'Loading ${_round.label} sessions for ${currentSection.sectionName}…',
                load: (vms) async {
                  await vms.philIri.loadForSection(
                    currentSection.id!,
                    schoolYear: currentSection.schoolYear,
                    round: _round,
                  );
                  final sessions = List<PhilIriAssessment>.of(vms.philIri.assessments);
                  final learners = await vms.student.localStudents(currentSection.id!);

                  final byStudent = <int, List<PhilIriAssessment>>{};
                  for (final a in sessions) {
                    (byStudent[a.studentId] ??= []).add(a);
                  }
                  for (final list in byStudent.values) {
                    list.sort((a, b) {
                      final byAttempt = (a.attemptNo ?? 0).compareTo(b.attemptNo ?? 0);
                      if (byAttempt != 0) return byAttempt;
                      return a.assessedAt.compareTo(b.assessedAt);
                    });
                  }

                  final rows = <_LearnerRow>[];
                  for (final s in learners) {
                    final sid = s.id;
                    if (sid == null) continue;
                    final learnerSessions = byStudent[sid] ?? const <PhilIriAssessment>[];
                    final latest = learnerSessions.isEmpty ? null : learnerSessions.last;

                    PhilIriLevel? profile;
                    var showValues = true;
                    var hasAssessedProfile = false;
                    try {
                      final res = await vms.philIri.learnerResults(
                        studentId: sid,
                        sectionId: currentSection.id!,
                        schoolYear: currentSection.schoolYear,
                      );
                      showValues = res.showValues;
                      final view = res.view(_round);
                      if (!view.notAssessed && !view.notAssessedThisRound && view.profile != null) {
                        profile = view.profile;
                        hasAssessedProfile = true;
                      }
                    } catch (e) {
                      debugPrint('PhilIriSectionScreen: learnerResults($sid): $e');
                    }

                    final assessedInRound =
                        hasAssessedProfile ||
                        learnerSessions.any((a) => a.status != PhilIriStatus.inProgress);

                    rows.add(_LearnerRow(
                      student: s,
                      displayName: _learnerFullName(s),
                      sessions: learnerSessions,
                      latestSession: latest,
                      profile: profile,
                      assessedInRound: assessedInRound,
                      showValues: showValues,
                    ));
                  }

                  return _PhilIriSectionData(learners: learners, sessions: sessions, rows: rows);
                },
                builder: (context, sectionData, _) {
                  final allRows = sectionData.rows;
                  final totalLearners = allRows.length;
                  final assessedCount = allRows.where((r) => r.assessedInRound).length;
                  final notAssessedCount = totalLearners - assessedCount;
                  final independentCount = allRows.where((r) => r.profile == PhilIriLevel.independent).length;
                  final instructionalCount = allRows.where((r) => r.profile == PhilIriLevel.instructional).length;
                  final needsSupportCount = allRows.where((r) => r.needsSupport).length;
                  final finalizedSessions = sectionData.sessions.where((a) => a.isFinalized).length;
                  final completedSessions =
                      sectionData.sessions.where((a) => a.status == PhilIriStatus.completed).length;
                  final inProgressSessions =
                      sectionData.sessions.where((a) => a.status == PhilIriStatus.inProgress).length;

                  final filteredRows = _applyFilterAndSort(allRows);
                  final totalPages = filteredRows.isEmpty ? 1 : ((filteredRows.length - 1) ~/ _rowsPerPage) + 1;
                  final safePage = _page.clamp(0, totalPages - 1);
                  final startIndex = safePage * _rowsPerPage;
                  final endIndex = (startIndex + _rowsPerPage).clamp(0, filteredRows.length);
                  final pageRows = filteredRows.isEmpty
                      ? const <_LearnerRow>[]
                      : filteredRows.sublist(startIndex, endIndex);

                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _PhilIriHeader(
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
                        exportButton: _PhilIriExportButton(
                          exporting: _exporting,
                          enabled: filteredRows.isNotEmpty,
                          onPressed: () => _exportExcel(
                            section: currentSection,
                            schoolName: currentSchoolName,
                            rowsToExport: filteredRows,
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                      _PhilIriControlBar(
                        sections: scopedSections,
                        selected: currentSection,
                        schoolNames: multiSchool ? schoolNameById : null,
                        round: _round,
                        browsingSections: false,
                        onSectionChanged: (s) {
                          if (s != null) _selectSection(s);
                        },
                        onRoundChanged: _selectRound,
                        onToggleBrowse: scopedSections.length > 1
                            ? () => setState(() => _browsingSections = true)
                            : null,
                      ),
                      const SizedBox(height: 12),
                      _PhilIriKpiStrip(
                        totalLearners: totalLearners,
                        assessedCount: assessedCount,
                        sessionsHeld: sectionData.sessions.length,
                        finalizedSessions: finalizedSessions,
                        completedSessions: completedSessions,
                        inProgressSessions: inProgressSessions,
                        needsSupportCount: needsSupportCount,
                      ),
                      const SizedBox(height: 12),
                      _PhilIriRosterWorkspace(
                        round: _round,
                        searchController: _searchController,
                        search: _search,
                        onSearchChanged: (v) => setState(() {
                          _search = v;
                          _page = 0;
                        }),
                        onClearSearch: () => setState(_clearSearch),
                        filter: _filter,
                        onFilterChanged: (f) => setState(() {
                          _filter = f;
                          _page = 0;
                        }),
                        counts: {
                          _PhilIriFilter.all: totalLearners,
                          _PhilIriFilter.assessed: assessedCount,
                          _PhilIriFilter.notAssessed: notAssessedCount,
                          _PhilIriFilter.independent: independentCount,
                          _PhilIriFilter.instructional: instructionalCount,
                          _PhilIriFilter.needsSupport: needsSupportCount,
                        },
                        sort: _sort,
                        sortAscending: _sortAscending,
                        onSortChanged: (s) => setState(() {
                          _sort = s;
                          _sortAscending = s != _PhilIriSort.latestSession;
                          _page = 0;
                        }),
                        onToggleDirection: () => setState(() {
                          _sortAscending = !_sortAscending;
                          _page = 0;
                        }),
                        onStartSession: sectionData.learners.isEmpty
                            ? null
                            : () => _startPicker(
                                section: currentSection,
                                learners: sectionData.learners,
                                rows: allRows,
                              ),
                        body: AnimatedSwitcher(
                          duration: const Duration(milliseconds: 180),
                          child: KeyedSubtree(
                            key: ValueKey<String>(
                              'piri-${currentSection.id}-${_round.name}-${_filter.name}-${_sort.name}-$_sortAscending-$safePage-$_rowsPerPage-${_search.trim()}',
                            ),
                            child: allRows.isEmpty
                                ? const Padding(
                                    padding: EdgeInsets.all(20),
                                    child: EmptyNote(
                                      'No learners enrolled in this section on this device yet.',
                                      icon: Icons.person_search_outlined,
                                    ),
                                  )
                                : filteredRows.isEmpty
                                ? Padding(
                                    padding: const EdgeInsets.all(20),
                                    child: Column(
                                      children: [
                                        const EmptyNote(
                                          'No learners match the current search or filter.',
                                          icon: Icons.search_off_rounded,
                                        ),
                                        const SizedBox(height: 8),
                                        TextButton.icon(
                                          onPressed: () => setState(() {
                                            _filter = _PhilIriFilter.all;
                                            _clearSearch();
                                          }),
                                          icon: const Icon(Icons.filter_alt_off_outlined, size: 18),
                                          label: const Text('Reset filters'),
                                        ),
                                      ],
                                    ),
                                  )
                                : Padding(
                                    padding: const EdgeInsets.all(14),
                                    child: LayoutBuilder(
                                      builder: (context, constraints) {
                                        final twoCol = constraints.maxWidth >= 820;
                                        const gap = 12.0;
                                        if (!twoCol) {
                                          return Column(
                                            crossAxisAlignment: CrossAxisAlignment.stretch,
                                            children: [
                                              for (var i = 0; i < pageRows.length; i++) ...[
                                                if (i > 0) const SizedBox(height: 10),
                                                _LearnerSessionTile(
                                                  row: pageRows[i],
                                                  round: _round,
                                                  onOpenPrimary: () {
                                                    final latest = pageRows[i].latestSession;
                                                    if (latest?.id != null) {
                                                      _openSession(latest!.id!);
                                                    } else {
                                                      _startForStudent(
                                                        currentSection,
                                                        pageRows[i].student,
                                                        askFirst: true,
                                                      );
                                                    }
                                                  },
                                                  onOpenSession: _openSession,
                                                  onOpenResults: () =>
                                                      _openResults(pageRows[i].student, currentSection),
                                                  onStartNew: () => _startForStudent(
                                                    currentSection,
                                                    pageRows[i].student,
                                                    askFirst: true,
                                                  ),
                                                ),
                                              ],
                                            ],
                                          );
                                        }
                                        final tileW = (constraints.maxWidth - gap) / 2;
                                        return Wrap(
                                          spacing: gap,
                                          runSpacing: gap,
                                          children: [
                                            for (final r in pageRows)
                                              SizedBox(
                                                width: tileW,
                                                child: _LearnerSessionTile(
                                                  row: r,
                                                  round: _round,
                                                  onOpenPrimary: () {
                                                    final latest = r.latestSession;
                                                    if (latest?.id != null) {
                                                      _openSession(latest!.id!);
                                                    } else {
                                                      _startForStudent(
                                                        currentSection,
                                                        r.student,
                                                        askFirst: true,
                                                      );
                                                    }
                                                  },
                                                  onOpenSession: _openSession,
                                                  onOpenResults: () =>
                                                      _openResults(r.student, currentSection),
                                                  onStartNew: () => _startForStudent(
                                                    currentSection,
                                                    r.student,
                                                    askFirst: true,
                                                  ),
                                                ),
                                              ),
                                          ],
                                        );
                                      },
                                    ),
                                  ),
                          ),
                        ),
                        footer: filteredRows.isEmpty
                            ? null
                            : _PhilIriPaginationBar(
                                rowsPerPage: _rowsPerPage,
                                pageSizes: _pageSizes,
                                startIndex: startIndex,
                                endIndex: endIndex,
                                totalCount: filteredRows.length,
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

class _PhilIriHeader extends StatelessWidget {
  final String hierarchy;
  final List<String> years;
  final String? activeYear;
  final ValueChanged<String>? onYearChanged;
  final List<School> schools;
  final int? selectedSchoolId;
  final ValueChanged<int?>? onSchoolChanged;
  final Widget? exportButton;

  const _PhilIriHeader({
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
              'Phil-IRI by section',
              style: text.headlineSmall?.copyWith(
                fontWeight: FontWeight.w800,
                color: colors.onSurface,
                letterSpacing: -0.3,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              'Grades 4–10 · Oral Reading & Comprehension Sessions',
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

class _PhilIriExportButton extends StatelessWidget {
  final bool exporting;
  final bool enabled;
  final VoidCallback onPressed;

  const _PhilIriExportButton({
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

// ---- Section & Round Control Bar + Quick-Pick Section Grid ----

class _PhilIriControlBar extends StatelessWidget {
  final List<Section> sections;
  final Section? selected;
  final Map<int, String>? schoolNames;
  final PhilIriRound round;
  final bool browsingSections;
  final ValueChanged<Section?> onSectionChanged;
  final ValueChanged<PhilIriRound> onRoundChanged;
  final VoidCallback? onToggleBrowse;

  const _PhilIriControlBar({
    required this.sections,
    required this.selected,
    required this.schoolNames,
    required this.round,
    required this.browsingSections,
    required this.onSectionChanged,
    required this.onRoundChanged,
    required this.onToggleBrowse,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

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
                  key: ValueKey<String>('phil-iri-section-${selected?.id}-${sections.length}'),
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
              SizedBox(
                width: 168,
                child: DropdownButtonFormField<PhilIriRound>(
                  key: ValueKey<PhilIriRound>(round),
                  initialValue: round,
                  isExpanded: true,
                  decoration: InputDecoration(
                    labelText: 'Round',
                    isDense: true,
                    filled: true,
                    fillColor: colors.surfaceContainerLowest,
                    contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                    prefixIcon: const Icon(Icons.event_repeat_outlined, size: 17),
                  ),
                  items: [
                    for (final r in PhilIriRound.values)
                      DropdownMenuItem<PhilIriRound>(
                        value: r,
                        child: Text(r.label, overflow: TextOverflow.ellipsis),
                      ),
                  ],
                  onChanged: (r) {
                    if (r != null) onRoundChanged(r);
                  },
                ),
              ),
            ],
          ),
          if (onToggleBrowse != null)
            TextButton.icon(
              onPressed: onToggleBrowse,
              icon: Icon(
                browsingSections ? Icons.people_outline_rounded : Icons.grid_view_rounded,
                size: 18,
              ),
              label: Text(browsingSections ? 'Back to learners' : 'All Grade 4–10 sections (${sections.length})'),
            ),
        ],
      ),
    );
  }
}

class _PhilIriSectionQuickPickGrid extends StatelessWidget {
  final List<Section> sections;
  final int? selectedId;
  final PhilIriRound round;
  final Map<int, int> learnerCounts;
  final Map<int, int> assessedCounts;
  final Map<int, String>? schoolNames;
  final ValueChanged<Section> onPick;

  const _PhilIriSectionQuickPickGrid({
    required this.sections,
    required this.selectedId,
    required this.round,
    required this.learnerCounts,
    required this.assessedCounts,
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
            'Choose a Grade 4–10 section for ${round.label}',
            style: theme.textTheme.titleSmall?.copyWith(
              color: colors.onSurfaceVariant,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
        LayoutBuilder(
          builder: (context, constraints) {
            final cols = constraints.maxWidth >= 960
                ? 3
                : constraints.maxWidth >= 600
                ? 2
                : 1;
            const gap = 12.0;
            final tileW = (constraints.maxWidth - gap * (cols - 1)) / cols;

            return Wrap(
              spacing: gap,
              runSpacing: gap,
              children: [
                for (final s in sections)
                  SizedBox(
                    width: tileW,
                    child: _QuickPickCard(
                      section: s,
                      selected: s.id == selectedId,
                      learnerCount: learnerCounts[s.id] ?? 0,
                      assessedCount: assessedCounts[s.id] ?? 0,
                      roundLabel: round.label,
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

class _QuickPickCard extends StatelessWidget {
  final Section section;
  final bool selected;
  final int learnerCount;
  final int assessedCount;
  final String roundLabel;
  final String? schoolName;
  final VoidCallback onTap;

  const _QuickPickCard({
    required this.section,
    required this.selected,
    required this.learnerCount,
    required this.assessedCount,
    required this.roundLabel,
    required this.schoolName,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final ratio = learnerCount == 0 ? 0.0 : (assessedCount / learnerCount).clamp(0.0, 1.0);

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
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 42,
                    height: 42,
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
                            '$assessedCount done ($roundLabel)',
                            ?schoolName,
                          ].join(' · '),
                          style: theme.textTheme.bodySmall?.copyWith(color: colors.onSurfaceVariant),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ),
                  ),
                  Icon(Icons.arrow_forward_rounded, size: 18, color: colors.onSurfaceVariant),
                ],
              ),
              const SizedBox(height: 10),
              ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: LinearProgressIndicator(
                  value: ratio,
                  minHeight: 4,
                  backgroundColor: colors.surfaceContainerHighest,
                  color: colors.primary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ---- Full-Width Equal-Height 4-KPI Summary Strip ----

class _PhilIriKpiStrip extends StatelessWidget {
  final int totalLearners;
  final int assessedCount;
  final int sessionsHeld;
  final int finalizedSessions;
  final int completedSessions;
  final int inProgressSessions;
  final int needsSupportCount;

  const _PhilIriKpiStrip({
    required this.totalLearners,
    required this.assessedCount,
    required this.sessionsHeld,
    required this.finalizedSessions,
    required this.completedSessions,
    required this.inProgressSessions,
    required this.needsSupportCount,
  });

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final ratio = totalLearners == 0 ? 0.0 : (assessedCount / totalLearners).clamp(0.0, 1.0);
    final pct = (ratio * 100).round();

    final sessionSubline = sessionsHeld == 0
        ? 'No sessions started yet'
        : [
            if (finalizedSessions > 0) '$finalizedSessions finalized',
            if (completedSessions > 0) '$completedSessions completed',
            if (inProgressSessions > 0) '$inProgressSessions in progress',
          ].join(' · ');

    final cards = [
      _KpiCard(
        icon: Icons.groups_outlined,
        iconColor: colors.primary,
        label: 'Total Learners',
        value: '$totalLearners',
        detail: 'Enrolled in section',
      ),
      _KpiCard(
        icon: Icons.how_to_reg_outlined,
        iconColor: colors.tertiary,
        label: 'Assessed',
        value: '$assessedCount/$totalLearners',
        detail: '$pct% complete',
        progress: ratio,
      ),
      _KpiCard(
        icon: Icons.menu_book_outlined,
        iconColor: colors.primary,
        label: 'Sessions Held',
        value: '$sessionsHeld',
        detail: sessionSubline,
      ),
      _KpiCard(
        icon: Icons.support_outlined,
        iconColor: needsSupportCount > 0 ? colors.error : colors.onSurfaceVariant,
        label: 'Needs Support',
        value: '$needsSupportCount',
        valueColor: needsSupportCount > 0 ? colors.error : colors.onSurface,
        detail: 'Frustration · Struggling · Non-Reader',
      ),
    ];

    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth >= 780) {
          return IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var i = 0; i < cards.length; i++) ...[
                  if (i > 0) const SizedBox(width: 12),
                  Expanded(child: cards[i]),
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
                  Expanded(child: cards[0]),
                  const SizedBox(width: 10),
                  Expanded(child: cards[1]),
                ],
              ),
            ),
            const SizedBox(height: 10),
            IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(child: cards[2]),
                  const SizedBox(width: 10),
                  Expanded(child: cards[3]),
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}

class _KpiCard extends StatelessWidget {
  final IconData icon;
  final Color iconColor;
  final String label;
  final String value;
  final Color? valueColor;
  final String detail;
  final double? progress;

  const _KpiCard({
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
              Icon(icon, size: 16, color: iconColor),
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
          Text(
            value,
            style: theme.textTheme.headlineSmall?.copyWith(
              fontWeight: FontWeight.w800,
              color: valueColor ?? colors.onSurface,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          const SizedBox(height: 6),
          if (progress != null) ...[
            ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(
                value: progress!,
                minHeight: 4,
                backgroundColor: colors.surfaceContainerHighest,
                color: colors.tertiary,
              ),
            ),
            const SizedBox(height: 5),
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

// ---- Roster Workspace Card (Toolbar + Learner Cards + Pagination) ----

class _PhilIriRosterWorkspace extends StatelessWidget {
  final PhilIriRound round;
  final TextEditingController searchController;
  final String search;
  final ValueChanged<String> onSearchChanged;
  final VoidCallback onClearSearch;
  final _PhilIriFilter filter;
  final ValueChanged<_PhilIriFilter> onFilterChanged;
  final Map<_PhilIriFilter, int> counts;
  final _PhilIriSort sort;
  final bool sortAscending;
  final ValueChanged<_PhilIriSort> onSortChanged;
  final VoidCallback onToggleDirection;
  final VoidCallback? onStartSession;
  final Widget body;
  final Widget? footer;

  const _PhilIriRosterWorkspace({
    required this.round,
    required this.searchController,
    required this.search,
    required this.onSearchChanged,
    required this.onClearSearch,
    required this.filter,
    required this.onFilterChanged,
    required this.counts,
    required this.sort,
    required this.sortAscending,
    required this.onSortChanged,
    required this.onToggleDirection,
    required this.onStartSession,
    required this.body,
    required this.footer,
  });

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;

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
                final narrow = constraints.maxWidth < 780;

                final searchField = ConstrainedBox(
                  constraints: BoxConstraints(
                    minWidth: narrow ? constraints.maxWidth : 230,
                    maxWidth: narrow ? constraints.maxWidth : 300,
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

                final sortControl = Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    SizedBox(
                      width: narrow ? 156 : 168,
                      child: DropdownButtonFormField<_PhilIriSort>(
                        key: ValueKey<_PhilIriSort>(sort),
                        initialValue: sort,
                        isExpanded: true,
                        decoration: const InputDecoration(
                          labelText: 'Sort by',
                          isDense: true,
                          contentPadding: EdgeInsets.symmetric(horizontal: 10, vertical: 9),
                        ),
                        items: [
                          for (final s in _PhilIriSort.values)
                            DropdownMenuItem<_PhilIriSort>(
                              value: s,
                              child: Text(s.label, overflow: TextOverflow.ellipsis),
                            ),
                        ],
                        onChanged: (s) {
                          if (s != null) onSortChanged(s);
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
                  ],
                );

                final startButton = FilledButton.icon(
                  onPressed: onStartSession,
                  icon: const Icon(Icons.play_arrow_rounded, size: 19),
                  label: Text('Start a ${round.label} session'),
                  style: FilledButton.styleFrom(
                    minimumSize: const Size(0, 42),
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                  ),
                );

                final chips = Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final f in _PhilIriFilter.values)
                      ChoiceChip(
                        key: ValueKey<String>('phil-iri-filter-${f.name}'),
                        label: Text('${f.label} (${counts[f] ?? 0})'),
                        selected: filter == f,
                        visualDensity: VisualDensity.compact,
                        onSelected: (_) => onFilterChanged(f),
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
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        alignment: WrapAlignment.spaceBetween,
                        children: [sortControl, startButton],
                      ),
                    ] else ...[
                      Row(
                        children: [
                          searchField,
                          const SizedBox(width: 12),
                          sortControl,
                          const Spacer(),
                          startButton,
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
          body,
          if (footer != null) ...[
            Divider(height: 1, thickness: 1, color: colors.outlineVariant.withValues(alpha: 0.6)),
            footer!,
          ],
        ],
      ),
    );
  }
}

// ---- Single Clean Clickable Learner Card ----

class _LearnerSessionTile extends StatefulWidget {
  final _LearnerRow row;
  final PhilIriRound round;
  final VoidCallback onOpenPrimary;
  final ValueChanged<int> onOpenSession;
  final VoidCallback onOpenResults;
  final VoidCallback onStartNew;

  const _LearnerSessionTile({
    required this.row,
    required this.round,
    required this.onOpenPrimary,
    required this.onOpenSession,
    required this.onOpenResults,
    required this.onStartNew,
  });

  @override
  State<_LearnerSessionTile> createState() => _LearnerSessionTileState();
}

class _LearnerSessionTileState extends State<_LearnerSessionTile> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final r = widget.row;
    final latest = r.latestSession;

    final levelChip = r.profile != null
        ? StatusChip(
            r.profile!.label,
            tone: philIriLevelTone(r.profile),
            icon: switch (r.profile!) {
              PhilIriLevel.independent => Icons.check_circle_outline_rounded,
              PhilIriLevel.instructional => Icons.trending_up_rounded,
              PhilIriLevel.frustration ||
              PhilIriLevel.struggling ||
              PhilIriLevel.nonReader =>
                Icons.priority_high_rounded,
            },
            shrink: true,
          )
        : const StatusChip(
            'Not assessed',
            tone: StatusTone.neutral,
            icon: Icons.schedule_rounded,
            shrink: true,
          );

    final metaParts = <String>[
      'LRN ${r.student.lrn}',
      if (latest != null) formatHumanDate(latest.assessedAt),
      if (r.sessions.length > 1) '${r.sessions.length} attempts',
    ];

    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 140),
        decoration: BoxDecoration(
          color: _hovered
              ? colors.surfaceContainerHigh.withValues(alpha: 0.5)
              : colors.surfaceContainerLow.withValues(alpha: 0.45),
          borderRadius: BorderRadius.circular(BasaRadius.medium),
          border: Border.all(
            color: _hovered ? colors.primary.withValues(alpha: 0.55) : colors.outlineVariant.withValues(alpha: 0.65),
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: widget.onOpenPrimary,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 8, 12),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                LetterBadge(initialOf(r.displayName)),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        r.displayName,
                        style: theme.textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w700,
                          color: colors.onSurface,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: 2),
                      Text(
                        metaParts.join(' · '),
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: colors.onSurfaceVariant,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          levelChip,
                          if (latest != null) philIriStatusChip(latest.status),
                        ],
                      ),
                    ],
                  ),
                ),
                PopupMenuButton<String>(
                  tooltip: 'More options',
                  icon: Icon(Icons.more_vert_rounded, size: 19, color: colors.onSurfaceVariant),
                  onSelected: (value) {
                    if (value == 'results') {
                      widget.onOpenResults();
                    } else if (value == 'new') {
                      widget.onStartNew();
                    } else if (value.startsWith('session:')) {
                      final id = int.tryParse(value.substring('session:'.length));
                      if (id != null) widget.onOpenSession(id);
                    }
                  },
                  itemBuilder: (context) => [
                    const PopupMenuItem<String>(
                      value: 'results',
                      child: ListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        leading: Icon(Icons.assessment_outlined, size: 18),
                        title: Text('View all round results'),
                      ),
                    ),
                    PopupMenuItem<String>(
                      value: 'new',
                      child: ListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        leading: const Icon(Icons.add_circle_outline_rounded, size: 18),
                        title: Text(
                          latest == null
                              ? 'Start ${widget.round.label} session'
                              : 'Start new ${widget.round.label} retake',
                        ),
                      ),
                    ),
                    if (r.sessions.length > 1) ...[
                      const PopupMenuDivider(),
                      for (final a in r.sessions.reversed)
                        if (a.id != null)
                          PopupMenuItem<String>(
                            value: 'session:${a.id}',
                            child: ListTile(
                              dense: true,
                              contentPadding: EdgeInsets.zero,
                              leading: const Icon(Icons.history_rounded, size: 18),
                              title: Text('Session #${a.attemptNo ?? ''} · ${formatHumanDate(a.assessedAt)}'),
                              subtitle: Text(philIriStatusLabel(a.status)),
                            ),
                          ),
                    ],
                  ],
                ),
                Icon(
                  Icons.arrow_forward_rounded,
                  size: 18,
                  color: _hovered ? colors.primary : colors.onSurfaceVariant,
                ),
                const SizedBox(width: 4),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// ---- Pagination Bar ----

class _PhilIriPaginationBar extends StatelessWidget {
  final int rowsPerPage;
  final List<int> pageSizes;
  final int startIndex;
  final int endIndex;
  final int totalCount;
  final ValueChanged<int> onRowsPerPageChanged;
  final VoidCallback? onPrev;
  final VoidCallback? onNext;

  const _PhilIriPaginationBar({
    required this.rowsPerPage,
    required this.pageSizes,
    required this.startIndex,
    required this.endIndex,
    required this.totalCount,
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
                key: const ValueKey<String>('phil-iri-rows-per-page'),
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
