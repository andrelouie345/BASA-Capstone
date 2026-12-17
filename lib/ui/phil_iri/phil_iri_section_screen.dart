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
import 'package:flutter/services.dart';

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
    final student = await showDialog<Student>(
      context: context,
      builder: (_) => _StartSessionPickerDialog(
        round: _round,
        section: section,
        learners: ordered,
        rowByStudent: rowByStudent,
      ),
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

                    final assessedInRound = hasAssessedProfile;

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
                        primaryAction: FilledButton.icon(
                          onPressed: sectionData.learners.isEmpty
                              ? null
                              : () => _startPicker(
                                  section: currentSection,
                                  learners: sectionData.learners,
                                  rows: allRows,
                                ),
                          icon: const Icon(Icons.play_arrow_rounded, size: 19),
                          label: Text('Start a ${_round.label} session'),
                          style: FilledButton.styleFrom(
                            minimumSize: const Size(0, 42),
                            padding: const EdgeInsets.symmetric(horizontal: 16),
                          ),
                        ),
                      ),
                      const SizedBox(height: 14),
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
                      _PhilIriOperationalStrip(
                        round: _round,
                        totalLearners: totalLearners,
                        assessedCount: assessedCount,
                        independentCount: independentCount,
                        instructionalCount: instructionalCount,
                        needsSupportCount: needsSupportCount,
                        sessionsHeld: sectionData.sessions.length,
                        finalizedSessions: finalizedSessions,
                        completedSessions: completedSessions,
                        inProgressSessions: inProgressSessions,
                        onSelectFilter: (f) => setState(() {
                          _filter = f;
                          _page = 0;
                        }),
                      ),
                      const SizedBox(height: 14),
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
                                : Column(
                                    crossAxisAlignment: CrossAxisAlignment.stretch,
                                    children: [
                                      for (var i = 0; i < pageRows.length; i++) ...[
                                        if (i > 0)
                                          Divider(
                                            height: 1,
                                            thickness: 1,
                                            color: Theme.of(context)
                                                .colorScheme
                                                .outlineVariant
                                                .withValues(alpha: 0.45),
                                          ),
                                        _LearnerRosterRow(
                                          row: pageRows[i],
                                          round: _round,
                                          striped: i.isOdd,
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
  final Widget? primaryAction;

  const _PhilIriHeader({
    required this.hierarchy,
    required this.years,
    required this.activeYear,
    required this.onYearChanged,
    required this.schools,
    required this.selectedSchoolId,
    required this.onSchoolChanged,
    required this.exportButton,
    this.primaryAction,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final text = theme.textTheme;

    return LayoutBuilder(
      builder: (context, constraints) {
        final compact = constraints.maxWidth < 780;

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
              style: (compact ? text.headlineSmall : text.headlineMedium)?.copyWith(
                fontWeight: FontWeight.w800,
                color: colors.onSurface,
                letterSpacing: -0.4,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              'Grades 4–10 · Oral Reading & Comprehension Sessions',
              style: text.bodyMedium?.copyWith(color: colors.onSurfaceVariant),
            ),
          ],
        );

        final controls = Wrap(
          spacing: 8,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            if (schools.isNotEmpty)
              _PillMenuButton<int?>(
                icon: Icons.account_balance_outlined,
                label: selectedSchoolId == null
                    ? 'All schools'
                    : (schools.where((s) => s.id == selectedSchoolId).firstOrNull?.schoolName ?? 'School'),
                items: [
                  const _PillChoice<int?>(value: null, label: 'All schools'),
                  for (final s in schools)
                    if (s.id != null) _PillChoice<int?>(value: s.id, label: s.schoolName),
                ],
                selectedValue: selectedSchoolId,
                onSelected: onSchoolChanged == null ? null : (v) => onSchoolChanged!(v),
              ),
            if (years.isNotEmpty && activeYear != null)
              _PillMenuButton<String>(
                icon: Icons.calendar_today_outlined,
                label: 'SY $activeYear',
                items: [for (final y in years) _PillChoice<String>(value: y, label: 'SY $y')],
                selectedValue: activeYear,
                onSelected: onYearChanged == null ? null : (y) => onYearChanged!(y),
              ),
            ?exportButton,
            ?primaryAction,
          ],
        );

        return Padding(
          padding: const EdgeInsets.only(top: 2, bottom: 2),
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
                  crossAxisAlignment: CrossAxisAlignment.end,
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

class _PillChoice<T> {
  final T value;
  final String label;
  const _PillChoice({required this.value, required this.label});
}

class _PillMenuButton<T> extends StatelessWidget {
  final IconData icon;
  final String label;
  final List<_PillChoice<T>> items;
  final T? selectedValue;
  final ValueChanged<T>? onSelected;

  const _PillMenuButton({
    required this.icon,
    required this.label,
    required this.items,
    required this.selectedValue,
    required this.onSelected,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return MenuAnchor(
      menuChildren: [
        for (final item in items)
          MenuItemButton(
            leadingIcon: Icon(
              item.value == selectedValue ? Icons.check_rounded : icon,
              size: 16,
              color: item.value == selectedValue ? colors.primary : colors.onSurfaceVariant,
            ),
            onPressed: onSelected == null ? null : () => onSelected!(item.value),
            child: Text(
              item.label,
              style: item.value == selectedValue
                  ? theme.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w700, color: colors.primary)
                  : theme.textTheme.bodyMedium,
            ),
          ),
      ],
      builder: (context, controller, _) => OutlinedButton(
        onPressed: onSelected == null ? null : () => controller.isOpen ? controller.close() : controller.open(),
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(0, 42),
          padding: const EdgeInsets.symmetric(horizontal: 12),
          backgroundColor: colors.surfaceContainerLow,
          side: BorderSide(color: controller.isOpen ? colors.primary : colors.outlineVariant),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(BasaRadius.medium)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 16, color: colors.primary),
            const SizedBox(width: 8),
            Text(
              label,
              maxLines: 1,
              softWrap: false,
              style: theme.textTheme.labelLarge?.copyWith(
                color: colors.onSurface,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(width: 4),
            Icon(
              controller.isOpen ? Icons.keyboard_arrow_up_rounded : Icons.keyboard_arrow_down_rounded,
              size: 18,
              color: colors.onSurfaceVariant,
            ),
          ],
        ),
      ),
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

    final sectionMenu = ConstrainedBox(
      constraints: const BoxConstraints(minWidth: 220, maxWidth: 380),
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
        builder: (context, controller, _) => Material(
          color: colors.surfaceContainerLow,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(BasaRadius.medium),
            side: BorderSide(
              color: controller.isOpen ? colors.primary : colors.outlineVariant,
              width: controller.isOpen ? 1.5 : 1,
            ),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: () => controller.isOpen ? controller.close() : controller.open(),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.class_outlined, size: 17, color: colors.primary),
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
                      selected == null ? 'Choose a section' : sectionLabel(selected!, schoolNames),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                        color: colors.onSurface,
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Icon(
                    controller.isOpen
                        ? Icons.keyboard_arrow_up_rounded
                        : Icons.keyboard_arrow_down_rounded,
                    size: 19,
                    color: colors.onSurfaceVariant,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );

    final roundRail = SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Container(
        padding: const EdgeInsets.all(4),
        decoration: BoxDecoration(
          color: colors.surfaceContainerLow,
          borderRadius: BorderRadius.circular(BasaRadius.medium),
          border: Border.all(color: colors.outlineVariant.withValues(alpha: 0.7)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final r in PhilIriRound.values) ...[
              () {
                final active = r == round;
                return Material(
                  color: active ? colors.primaryContainer : Colors.transparent,
                  borderRadius: BorderRadius.circular(BasaRadius.small),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: () => onRoundChanged(r),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                      child: Text(
                        r.label,
                        style: theme.textTheme.labelMedium?.copyWith(
                          fontWeight: active ? FontWeight.w800 : FontWeight.w600,
                          color: active ? colors.onPrimaryContainer : colors.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ),
                );
              }(),
            ],
          ],
        ),
      ),
    );

    return Wrap(
      spacing: 12,
      runSpacing: 10,
      crossAxisAlignment: WrapCrossAlignment.center,
      alignment: WrapAlignment.spaceBetween,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            sectionMenu,
            if (onToggleBrowse != null)
              TextButton.icon(
                onPressed: onToggleBrowse,
                icon: Icon(
                  browsingSections ? Icons.people_outline_rounded : Icons.grid_view_rounded,
                  size: 17,
                ),
                label: Text(browsingSections ? 'Back to learners' : 'All Grade 4–10 sections (${sections.length})'),
              ),
          ],
        ),
        roundRail,
      ],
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

// ---- Balanced 2-Zone Operational Progress Bar (Completion + Profile Distribution) ----

class _PhilIriOperationalStrip extends StatelessWidget {
  final PhilIriRound round;
  final int totalLearners;
  final int assessedCount;
  final int independentCount;
  final int instructionalCount;
  final int needsSupportCount;
  final int sessionsHeld;
  final int finalizedSessions;
  final int completedSessions;
  final int inProgressSessions;
  final ValueChanged<_PhilIriFilter> onSelectFilter;

  const _PhilIriOperationalStrip({
    required this.round,
    required this.totalLearners,
    required this.assessedCount,
    required this.independentCount,
    required this.instructionalCount,
    required this.needsSupportCount,
    required this.sessionsHeld,
    required this.finalizedSessions,
    required this.completedSessions,
    required this.inProgressSessions,
    required this.onSelectFilter,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final pct = totalLearners == 0 ? 0 : ((assessedCount / totalLearners) * 100).round();
    final pendingCount = (totalLearners - assessedCount).clamp(0, totalLearners);

    final sessionBreakdown = sessionsHeld == 0
        ? 'No sessions yet'
        : [
            if (finalizedSessions > 0) '$finalizedSessions finalized',
            if (completedSessions > 0) '$completedSessions completed',
            if (inProgressSessions > 0) '$inProgressSessions in progress',
          ].join(' · ');

    int shareOf(int n) => totalLearners == 0 ? 0 : ((n / totalLearners) * 100).round();

    Widget legendChip({
      required Color dot,
      required String label,
      required int count,
      required _PhilIriFilter targetFilter,
      Color? emphasisColor,
    }) {
      return InkWell(
        onTap: () => onSelectFilter(targetFilter),
        borderRadius: BorderRadius.circular(8),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 9,
                height: 9,
                decoration: BoxDecoration(color: dot, shape: BoxShape.circle),
              ),
              const SizedBox(width: 6),
              Text(
                '$count',
                style: theme.textTheme.labelLarge?.copyWith(
                  fontWeight: FontWeight.w800,
                  color: emphasisColor ?? colors.onSurface,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
              const SizedBox(width: 4),
              Text(
                label,
                style: theme.textTheme.labelMedium?.copyWith(
                  color: colors.onSurfaceVariant,
                  fontWeight: FontWeight.w600,
                ),
              ),
              if (totalLearners > 0) ...[
                const SizedBox(width: 4),
                Text(
                  '(${shareOf(count)}%)',
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: colors.onSurfaceVariant.withValues(alpha: 0.8),
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ],
          ),
        ),
      );
    }

    final leftZone = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Wrap(
          spacing: 10,
          runSpacing: 6,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(
              '$assessedCount/$totalLearners',
              style: theme.textTheme.headlineMedium?.copyWith(
                fontWeight: FontWeight.w800,
                color: colors.onSurface,
                letterSpacing: -0.5,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
            StatusChip(
              '$pct% assessed',
              tone: pct == 100 ? StatusTone.good : StatusTone.neutral,
              icon: pct == 100 ? Icons.check_circle_outline_rounded : Icons.how_to_reg_outlined,
              shrink: true,
            ),
          ],
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 18,
          runSpacing: 6,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  '$totalLearners',
                  style: theme.textTheme.labelLarge?.copyWith(
                    fontWeight: FontWeight.w800,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
                const SizedBox(width: 5),
                Text(
                  'Total Learners',
                  style: theme.textTheme.labelSmall?.copyWith(color: colors.onSurfaceVariant),
                ),
              ],
            ),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  '$sessionsHeld',
                  style: theme.textTheme.labelLarge?.copyWith(
                    fontWeight: FontWeight.w800,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
                const SizedBox(width: 5),
                Text(
                  'Sessions Held',
                  style: theme.textTheme.labelSmall?.copyWith(color: colors.onSurfaceVariant),
                ),
              ],
            ),
          ],
        ),
        const SizedBox(height: 3),
        Text(
          sessionBreakdown,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: theme.textTheme.labelSmall?.copyWith(color: colors.onSurfaceVariant),
        ),
      ],
    );

    final rightZone = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 4,
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(
              '${round.label.toUpperCase()} READING PROFILE DISTRIBUTION',
              style: theme.textTheme.labelSmall?.copyWith(
                color: colors.onSurfaceVariant,
                fontWeight: FontWeight.w800,
                letterSpacing: 0.7,
              ),
            ),
            if (needsSupportCount > 0)
              Text(
                '$needsSupportCount need support',
                style: theme.textTheme.labelSmall?.copyWith(
                  color: colors.error,
                  fontWeight: FontWeight.w700,
                ),
              ),
          ],
        ),
        const SizedBox(height: 10),
        ClipRRect(
          borderRadius: BorderRadius.circular(999),
          child: SizedBox(
            height: 12,
            child: totalLearners == 0
                ? ColoredBox(color: colors.surfaceContainerHighest)
                : Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (independentCount > 0)
                        Expanded(
                          flex: independentCount,
                          child: ColoredBox(color: colors.tertiary),
                        ),
                      if (instructionalCount > 0)
                        Expanded(
                          flex: instructionalCount,
                          child: ColoredBox(color: colors.secondary),
                        ),
                      if (needsSupportCount > 0)
                        Expanded(
                          flex: needsSupportCount,
                          child: ColoredBox(color: colors.error),
                        ),
                      if (pendingCount > 0)
                        Expanded(
                          flex: pendingCount,
                          child: ColoredBox(color: colors.surfaceContainerHighest),
                        ),
                    ],
                  ),
          ),
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 10,
          runSpacing: 4,
          children: [
            legendChip(
              dot: colors.tertiary,
              label: 'Independent',
              count: independentCount,
              targetFilter: _PhilIriFilter.independent,
            ),
            legendChip(
              dot: colors.secondary,
              label: 'Instructional',
              count: instructionalCount,
              targetFilter: _PhilIriFilter.instructional,
            ),
            legendChip(
              dot: colors.error,
              label: 'Needs Support',
              count: needsSupportCount,
              targetFilter: _PhilIriFilter.needsSupport,
              emphasisColor: needsSupportCount > 0 ? colors.error : null,
            ),
            if (pendingCount > 0)
              legendChip(
                dot: colors.outline,
                label: 'Pending',
                count: pendingCount,
                targetFilter: _PhilIriFilter.notAssessed,
              ),
          ],
        ),
      ],
    );

    return Material(
      color: colors.surfaceContainerLow,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(BasaRadius.large),
        side: BorderSide(color: colors.outlineVariant.withValues(alpha: 0.75)),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
        child: LayoutBuilder(
          builder: (context, constraints) {
            if (constraints.maxWidth >= 780) {
              return Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  SizedBox(width: 290, child: leftZone),
                  Container(
                    width: 1,
                    height: 68,
                    margin: const EdgeInsets.symmetric(horizontal: 20),
                    color: colors.outlineVariant.withValues(alpha: 0.6),
                  ),
                  Expanded(child: rightZone),
                ],
              );
            }
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                leftZone,
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  child: Divider(height: 1, color: colors.outlineVariant.withValues(alpha: 0.6)),
                ),
                rightZone,
              ],
            );
          },
        ),
      ),
    );
  }
}

// ---- Unified Roster Surface (Toolbar + Hairline-Separated Learner Rows + Pagination) ----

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
    required this.body,
    required this.footer,
  });

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;

    return Material(
      color: colors.surfaceContainerLowest,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(BasaRadius.large),
        side: BorderSide(color: colors.outlineVariant.withValues(alpha: 0.7)),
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
                    maxWidth: narrow ? constraints.maxWidth : 340,
                  ),
                  child: TextField(
                    controller: searchController,
                    onChanged: onSearchChanged,
                    decoration: InputDecoration(
                      isDense: true,
                      filled: true,
                      fillColor: colors.surfaceContainerLow,
                      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
                      prefixIcon: const Icon(Icons.search_rounded, size: 18),
                      hintText: 'Search name or LRN',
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

                final sortControl = Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    _PillMenuButton<_PhilIriSort>(
                      icon: Icons.swap_vert_rounded,
                      label: 'Sort: ${sort.label}',
                      items: [for (final s in _PhilIriSort.values) _PillChoice<_PhilIriSort>(value: s, label: s.label)],
                      selectedValue: sort,
                      onSelected: onSortChanged,
                    ),
                    IconButton.outlined(
                      tooltip: sortAscending ? 'Ascending' : 'Descending',
                      onPressed: onToggleDirection,
                      style: IconButton.styleFrom(
                        minimumSize: const Size(42, 42),
                        backgroundColor: colors.surfaceContainerLow,
                        side: BorderSide(color: colors.outlineVariant),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(BasaRadius.medium)),
                      ),
                      icon: Icon(
                        sortAscending ? Icons.arrow_upward_rounded : Icons.arrow_downward_rounded,
                        size: 18,
                      ),
                    ),
                  ],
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
                        selectedColor: colors.primaryContainer,
                        checkmarkColor: colors.onPrimaryContainer,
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
                      sortControl,
                      const SizedBox(height: 10),
                      chips,
                    ] else ...[
                      Row(
                        children: [
                          searchField,
                          const Spacer(),
                          sortControl,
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

// ---- Clean Hairline-Separated Roster Row (replaces box-inside-box tiles) ----

class _LearnerRosterRow extends StatefulWidget {
  final _LearnerRow row;
  final PhilIriRound round;
  final bool striped;
  final VoidCallback onOpenPrimary;
  final ValueChanged<int> onOpenSession;
  final VoidCallback onOpenResults;
  final VoidCallback onStartNew;

  const _LearnerRosterRow({
    required this.row,
    required this.round,
    required this.striped,
    required this.onOpenPrimary,
    required this.onOpenSession,
    required this.onOpenResults,
    required this.onStartNew,
  });

  @override
  State<_LearnerRosterRow> createState() => _LearnerRosterRowState();
}

class _LearnerRosterRowState extends State<_LearnerRosterRow> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final r = widget.row;
    final latest = r.latestSession;
    final inProgressWithoutScore = r.profile == null && latest?.status == PhilIriStatus.inProgress;

    final Color railColor = switch (r.profile) {
      PhilIriLevel.independent => colors.tertiary,
      PhilIriLevel.instructional => colors.secondary,
      PhilIriLevel.frustration || PhilIriLevel.struggling || PhilIriLevel.nonReader => colors.error,
      null => inProgressWithoutScore ? colors.secondary.withValues(alpha: 0.6) : colors.outlineVariant.withValues(alpha: 0.4),
    };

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
        : inProgressWithoutScore
        ? null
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

    final pills = Wrap(
      spacing: 6,
      runSpacing: 6,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        ?levelChip,
        if (latest != null) philIriStatusChip(latest.status),
      ],
    );

    final menuButton = PopupMenuButton<String>(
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
    );

    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: Material(
        color: _hovered
            ? colors.primaryContainer.withValues(alpha: 0.22)
            : widget.striped
            ? colors.surfaceContainerLow.withValues(alpha: 0.45)
            : Colors.transparent,
        child: InkWell(
          onTap: widget.onOpenPrimary,
          child: DecoratedBox(
            decoration: BoxDecoration(
              border: Border(left: BorderSide(color: railColor, width: 3.5)),
            ),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final wide = constraints.maxWidth >= 660;
                  final identity = Row(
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
                          ],
                        ),
                      ),
                    ],
                  );

                  if (wide) {
                    return Row(
                      children: [
                        Expanded(flex: 5, child: identity),
                        const SizedBox(width: 12),
                        Expanded(
                          flex: 4,
                          child: Align(alignment: Alignment.centerRight, child: pills),
                        ),
                        const SizedBox(width: 6),
                        menuButton,
                        Icon(
                          Icons.arrow_forward_rounded,
                          size: 18,
                          color: _hovered ? colors.primary : colors.onSurfaceVariant,
                        ),
                        const SizedBox(width: 4),
                      ],
                    );
                  }

                  return Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            identity,
                            const SizedBox(height: 8),
                            Padding(
                              padding: const EdgeInsets.only(left: 52),
                              child: pills,
                            ),
                          ],
                        ),
                      ),
                      menuButton,
                      Icon(
                        Icons.arrow_forward_rounded,
                        size: 18,
                        color: _hovered ? colors.primary : colors.onSurfaceVariant,
                      ),
                    ],
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// ---- Polished Learner Session Picker Dialog (replaces plain pickOne) ----

class _StartSessionPickerDialog extends StatefulWidget {
  final PhilIriRound round;
  final Section section;
  final List<Student> learners;
  final Map<int?, _LearnerRow> rowByStudent;

  const _StartSessionPickerDialog({
    required this.round,
    required this.section,
    required this.learners,
    required this.rowByStudent,
  });

  @override
  State<_StartSessionPickerDialog> createState() => _StartSessionPickerDialogState();
}

class _StartSessionPickerDialogState extends State<_StartSessionPickerDialog> {
  final _highlightKey = GlobalKey();
  String _query = '';
  int _highlight = 0;

  List<Student> get _shown => [
    for (final s in widget.learners)
      if (matchesSearch(_query, [_learnerFullName(s), s.lrn, '${s.firstName} ${s.lastName}'])) s,
  ];

  void _move(int delta) {
    final n = _shown.length;
    if (n == 0) return;
    setState(() => _highlight = (_highlight + delta).clamp(0, n - 1));
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final c = _highlightKey.currentContext;
      if (c == null) return;
      Scrollable.ensureVisible(
        c,
        alignmentPolicy: delta > 0
            ? ScrollPositionAlignmentPolicy.keepVisibleAtEnd
            : ScrollPositionAlignmentPolicy.keepVisibleAtStart,
      );
    });
  }

  void _pickHighlighted() {
    final shown = _shown;
    if (shown.isNotEmpty) {
      Navigator.of(context).pop(shown[_highlight.clamp(0, shown.length - 1)]);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final shown = _shown;
    final desktop = switch (theme.platform) {
      TargetPlatform.windows || TargetPlatform.linux || TargetPlatform.macOS => true,
      _ => false,
    };

    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(color: colors.outlineVariant.withValues(alpha: 0.7)),
      ),
      backgroundColor: colors.surfaceContainerLowest,
      clipBehavior: Clip.antiAlias,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 520, maxHeight: 580),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 18, 12, 12),
              child: Row(
                children: [
                  IconBadge(
                    Icons.play_arrow_rounded,
                    size: 38,
                    background: colors.primaryContainer,
                    foreground: colors.onPrimaryContainer,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Start a ${widget.round.label} session for',
                          style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'Grade ${widget.section.gradeLevel} · ${widget.section.sectionName} · ${widget.learners.length} learners',
                          style: theme.textTheme.bodySmall?.copyWith(color: colors.onSurfaceVariant),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'Close',
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close_rounded, size: 20),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
              child: CallbackShortcuts(
                bindings: {
                  const SingleActivator(LogicalKeyboardKey.arrowDown): () => _move(1),
                  const SingleActivator(LogicalKeyboardKey.arrowUp): () => _move(-1),
                },
                child: TextField(
                  autofocus: desktop,
                  decoration: InputDecoration(
                    isDense: true,
                    filled: true,
                    fillColor: colors.surfaceContainerLow,
                    prefixIcon: const Icon(Icons.search_rounded, size: 19),
                    hintText: 'Search learner name or LRN',
                  ),
                  textInputAction: TextInputAction.done,
                  onChanged: (v) => setState(() {
                    _query = v;
                    _highlight = 0;
                  }),
                  onSubmitted: (_) => _pickHighlighted(),
                ),
              ),
            ),
            Divider(height: 1, color: colors.outlineVariant.withValues(alpha: 0.6)),
            Flexible(
              child: shown.isEmpty
                  ? Padding(
                      padding: const EdgeInsets.all(28),
                      child: Center(
                        child: Text(
                          'No matching learners.',
                          style: theme.textTheme.bodyMedium?.copyWith(color: colors.onSurfaceVariant),
                        ),
                      ),
                    )
                  : ListView.builder(
                      shrinkWrap: true,
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                      itemCount: shown.length,
                      itemBuilder: (context, i) {
                        final s = shown[i];
                        final row = widget.rowByStudent[s.id];
                        final selected = i == _highlight;
                        final name = _learnerFullName(s);
                        final Widget statusChip = row?.profile != null
                            ? StatusChip(
                                row!.profile!.label,
                                tone: philIriLevelTone(row.profile),
                                shrink: true,
                              )
                            : row?.latestSession != null
                            ? philIriStatusChip(row!.latestSession!.status)
                            : const StatusChip('Not assessed', tone: StatusTone.neutral, shrink: true);

                        return Padding(
                          padding: const EdgeInsets.symmetric(vertical: 2),
                          child: Material(
                            key: selected ? _highlightKey : null,
                            color: selected
                                ? colors.primaryContainer.withValues(alpha: 0.65)
                                : Colors.transparent,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                              side: BorderSide(
                                color: selected ? colors.primary.withValues(alpha: 0.5) : Colors.transparent,
                              ),
                            ),
                            clipBehavior: Clip.antiAlias,
                            child: InkWell(
                              onHover: (hovering) {
                                if (hovering && _highlight != i) setState(() => _highlight = i);
                              },
                              onTap: () => Navigator.of(context).pop(s),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                                child: Row(
                                  children: [
                                    LetterBadge(initialOf(name), size: 34),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            name,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: theme.textTheme.bodyMedium?.copyWith(
                                              fontWeight: FontWeight.w700,
                                              color: selected ? colors.onPrimaryContainer : colors.onSurface,
                                            ),
                                          ),
                                          Text(
                                            'LRN ${s.lrn}',
                                            style: theme.textTheme.labelSmall?.copyWith(
                                              color: selected
                                                  ? colors.onPrimaryContainer.withValues(alpha: 0.8)
                                                  : colors.onSurfaceVariant,
                                              fontFeatures: const [FontFeature.tabularFigures()],
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    statusChip,
                                  ],
                                ),
                              ),
                            ),
                          ),
                        );
                      },
                    ),
            ),
            Divider(height: 1, color: colors.outlineVariant.withValues(alpha: 0.6)),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 10, 16, 12),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  TextButton(
                    onPressed: () => Navigator.of(context).pop(),
                    child: const Text('Cancel'),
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
