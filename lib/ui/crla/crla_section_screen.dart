// lib/ui/crla/crla_section_screen.dart
// Section CRLA Scoreboard and Start a CRLA attempt (docs/handoff/screens/crla.md):
// - Auto-selects the first Grade 1-3 section of the latest school year on open
//   (zero dead-end landing screen), with a 1-click Grade 1-3 section switcher
//   strip + Section dropdown (Icons.class_outlined) and school-year switcher.
// - Compact Literacy Snapshot Ribbon (assessed progress + SegmentedBar +
//   clickable reading-profile filter legend) instead of giant repetitive KPI boxes.
// - Tight, zero-whitespace 3-language learner scoreboard (Mother Tongue /
//   Filipino / English) with compact single-line horizontal attempt pills,
//   non-wrapping "+ Assess" action column, static desktop viewport, pagination
//   (15/25/50), Excel export via TableExportViewModel.xlsx, and _StartDialog.
import 'package:flutter/material.dart';

import '../../core/models/crla_assessment.dart';
import '../../core/models/crla_result.dart';
import '../../core/models/crla_variant.dart';
import '../../core/models/export_table.dart';
import '../../core/models/region.dart';
import '../../core/models/school.dart';
import '../../core/models/section.dart';
import '../../core/models/student.dart';
import '../../viewmodels/viewmodel_exception.dart';
import '../common/pickers.dart';
import '../common/screen_kit.dart';
import '../dashboard/dashboard_bento.dart';
import '../theme/basa_theme.dart';
import 'crla_entry_screen.dart';

/// "Mother tongue", "Filipino", "English".
String crlaVariantLabel(String v) => switch (v) {
      'mt' => 'Mother tongue',
      'fil' => 'Filipino',
      'eng' => 'English',
      _ => v,
    };

String _variantShortLabel(String v) => switch (v) {
      'mt' => 'MT',
      'fil' => 'FIL',
      'eng' => 'ENG',
      _ => v.toUpperCase(),
    };

String _roundFullName(CrlaRound r) => switch (r) {
      CrlaRound.bosy => 'Beginning of School Year',
      CrlaRound.mosy => 'Middle of School Year',
      CrlaRound.eosy => 'End of School Year',
    };

/// Short display label for compact single-line attempt pills.
String _shortProfileLabel(String profile) {
  final p = profile.trim();
  final lower = p.toLowerCase();
  if (lower.contains('grade level')) return 'At Grade Level';
  if (lower.contains('transitioning')) return 'Transitioning';
  if (lower.contains('developing')) return 'Developing';
  if (lower.contains('high emerging')) return 'High Emerging';
  if (lower.contains('low emerging')) return 'Low Emerging';
  return p;
}

/// Canonical profile bucket key for snapshot bar & profile filtering.
String? _profileBucket(String? profile) {
  if (profile == null) return null;
  final lower = profile.toLowerCase();
  if (lower.contains('low emerging')) return 'low_emerging';
  if (lower.contains('high emerging')) return 'high_emerging';
  if (lower.contains('developing')) return 'developing';
  if (lower.contains('transitioning')) return 'transitioning';
  if (lower.contains('grade level')) return 'at_grade';
  return null;
}

/// How a CRLA reading profile reads at a glance: Low Emerging = bad,
/// High Emerging / Developing = warn, at grade level = good, else neutral.
StatusTone crlaProfileTone(String? profile) {
  final p = (profile ?? '').toLowerCase();
  if (p.contains('low emerging')) return StatusTone.bad;
  if (p.contains('high emerging') || p.contains('developing')) return StatusTone.warn;
  if (p.contains('grade level')) return StatusTone.good;
  return StatusTone.neutral;
}

bool _isCrlaGrade(Section s) => const {'1', '2', '3'}.contains(s.gradeLevel.trim());

int _gradeNum(String g) => int.tryParse(g.trim()) ?? 999;

enum _CoverageFilter {
  all('All'),
  needsAssessment('Needs assessment'),
  assessed('Assessed'),
  emerging('Emerging');

  final String label;
  const _CoverageFilter(this.label);
}

class _CrlaBootstrapData {
  final List<Section> sections;
  final Map<int, School> schoolById;
  final Map<int, int> learnerCounts;

  const _CrlaBootstrapData({
    required this.sections,
    required this.schoolById,
    required this.learnerCounts,
  });
}

class _SectionCrlaData {
  final List<CrlaAssessment> assessments;
  final List<CrlaResult> results;
  final List<Student> learners;

  const _SectionCrlaData({
    required this.assessments,
    required this.results,
    required this.learners,
  });
}

class _LearnerCrlaEntry {
  final int studentId;
  final Student? student;
  final String label;
  final List<CrlaAssessment> attempts;
  final String? worstBucket;

  const _LearnerCrlaEntry({
    required this.studentId,
    required this.student,
    required this.label,
    required this.attempts,
    required this.worstBucket,
  });
}

class CrlaSectionScreen extends StatefulWidget {
  const CrlaSectionScreen({super.key});

  @override
  State<CrlaSectionScreen> createState() => _CrlaSectionScreenState();
}

class _CrlaSectionScreenState extends State<CrlaSectionScreen> {
  int _reload = 0;
  String? _selectedYear;
  int? _selectedSectionId;

  // Section filters + pagination
  String _search = '';
  CrlaRound? _roundFilter;
  _CoverageFilter _coverageFilter = _CoverageFilter.all;
  String? _profileFilter; // null or bucket key ('at_grade', 'transitioning', 'developing', 'high_emerging', 'low_emerging')
  int _page = 0;
  int _rowsPerPage = 15;
  bool _exporting = false;

  final TextEditingController _searchController = TextEditingController();
  final ScrollController _tableScroll = ScrollController();

  @override
  void dispose() {
    _searchController.dispose();
    _tableScroll.dispose();
    super.dispose();
  }

  void _selectSection(Section s) {
    setState(() {
      _selectedYear = s.schoolYear;
      _selectedSectionId = s.id;
      _searchController.clear();
      _search = '';
      _roundFilter = null;
      _coverageFilter = _CoverageFilter.all;
      _profileFilter = null;
      _page = 0;
    });
    if (_tableScroll.hasClients) _tableScroll.jumpTo(0);
  }

  void _selectYear(String year) {
    setState(() {
      _selectedYear = year;
      _selectedSectionId = null;
      _page = 0;
    });
  }

  void _resetFilters() {
    setState(() {
      _searchController.clear();
      _search = '';
      _roundFilter = null;
      _coverageFilter = _CoverageFilter.all;
      _profileFilter = null;
      _page = 0;
    });
  }

  Future<void> _open(int assessmentId) async {
    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => CrlaEntryScreen(assessmentId: assessmentId)));
    if (mounted) setState(() => _reload++);
  }

  Future<void> _start(
    Section section,
    List<Student> learners, {
    Student? initialStudent,
    String? initialVariant,
    CrlaRound? initialRound,
  }) async {
    final languages = await _storyLanguages(section);
    if (!mounted) return;
    final r = await showDialog<_Start>(
      context: context,
      builder: (_) => _StartDialog(
        section: section,
        learners: learners,
        mtLanguages: languages,
        initialStudent: initialStudent,
        initialVariant: initialVariant ?? 'mt',
        initialRound: initialRound ?? _roundFilter ?? CrlaRound.values.first,
      ),
    );
    if (r == null || !mounted) return;
    final crla = vmsOf(context).crla;
    final me = vmsOf(context).auth.currentUser;
    final a = await runAction(
      context,
      () => crla.startAssessment(
        studentId: r.student.id!,
        sectionId: section.id!,
        schoolYear: section.schoolYear,
        subjectVariant: r.variant,
        language: r.language,
        round: r.round,
        administeredBy: me?.fullName,
      ),
      where: 'CrlaSection',
    );
    if (a?.id != null && mounted) await _open(a!.id!);
  }

  /// The languages the section's region has CRLA stories in for its grade,
  /// spelled as the story list spells them (a typed "Cebuano" never matches
  /// "Sinugbuanong Binisaya"). Empty when unknown: the language is typed.
  Future<List<String>> _storyLanguages(Section section) async {
    final vms = vmsOf(context);
    try {
      final school = (await vms.school.localSchools()).where((x) => x.id == section.schoolId).firstOrNull;
      final grade = int.tryParse(section.gradeLevel);
      if (school?.regionId == null || grade == null) return const [];
      await vms.crla.loadStories(school!.regionId!, grade: grade);
      return {for (final st in vms.crla.stories) st.language}.toList()..sort();
    } on ViewModelException catch (e) {
      debugPrint('CrlaSection: no story languages: ${e.message}');
      return const [];
    }
  }

  Future<void> _exportExcel({
    required Section section,
    required School? school,
    required List<_LearnerCrlaEntry> entries,
    required String? Function(CrlaAssessment) profileOf,
  }) async {
    if (_exporting) return;
    final tableExport = vmsOf(context).tableExport;

    String formatVariant(List<CrlaAssessment> attempts, String variant) {
      final list = attempts.where((a) => a.subjectVariant == variant).toList();
      if (list.isEmpty) return '—';
      return list.map((a) => '${a.round.label}: ${profileOf(a) ?? 'In progress'}').join(' | ');
    }

    final filters = <String>[
      'Section: ${sectionLabel(section)}',
      if (_roundFilter != null) 'Round: ${_roundFilter!.label}',
      if (_coverageFilter != _CoverageFilter.all) 'Coverage: ${_coverageFilter.label}',
      if (_profileFilter != null) 'Profile: $_profileFilter',
      if (_search.trim().isNotEmpty) 'Search: ${_search.trim()}',
    ];

    final table = ExportTable(
      'CRLA · Grade ${section.gradeLevel} ${section.sectionName}',
      school: school?.schoolName,
      schoolYear: section.schoolYear,
      filters: filters,
      columns: const [
        ExportColumn('Learner'),
        ExportColumn('LRN'),
        ExportColumn('Mother Tongue'),
        ExportColumn('Filipino'),
        ExportColumn('English'),
      ],
      rows: [
        for (final e in entries)
          [
            e.student == null
                ? e.label
                : [e.student!.lastName, e.student!.firstName].where((p) => p.isNotEmpty).join(', '),
            e.student?.lrn ?? '',
            formatVariant(e.attempts, 'mt'),
            formatVariant(e.attempts, 'fil'),
            formatVariant(e.attempts, 'eng'),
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
      where: 'CrlaSection.exportExcel',
    );
    if (!mounted) return;
    setState(() => _exporting = false);
    if (path != null) await showSaved(context, path);
  }

  String _buildEyebrow(School? school, Section section) {
    if (school == null) return 'CRLA · GRADE ${section.gradeLevel} · SY ${section.schoolYear}';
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
    return Scaffold(
      appBar: AppBar(
        title: const Text('CRLA by section'),
        actions: [
          IconButton(
            tooltip: 'Refresh CRLA',
            icon: const Icon(Icons.refresh_rounded),
            onPressed: () => setState(() => _reload++),
          ),
        ],
      ),
      body: LayoutBuilder(
        builder: (context, viewport) {
          final lockViewport = viewport.maxWidth >= 860 && viewport.maxHeight >= 520;
          final bootstrap = LoadView<_CrlaBootstrapData>(
            where: 'CrlaSection',
            reloadKey: _reload,
            loadingLabel: 'Loading Grade 1–3 sections…',
            load: (vms) async {
              final allSections = await vms.section.localSections();
              final crlaSections = allSections.where(_isCrlaGrade).toList()
                ..sort((a, b) {
                  final y = b.schoolYear.compareTo(a.schoolYear);
                  if (y != 0) return y;
                  final g = _gradeNum(a.gradeLevel).compareTo(_gradeNum(b.gradeLevel));
                  if (g != 0) return g;
                  return a.sectionName.toLowerCase().compareTo(b.sectionName.toLowerCase());
                });

              final schoolById = <int, School>{};
              try {
                for (final sc in await vms.school.localSchools()) {
                  if (sc.id != null) schoolById[sc.id!] = sc;
                }
              } catch (_) {}

              final counts = <int, int>{};
              for (final s in crlaSections) {
                final id = s.id;
                if (id == null) continue;
                try {
                  counts[id] = (await vms.student.localStudents(id)).length;
                } catch (_) {
                  counts[id] = 0;
                }
              }

              return _CrlaBootstrapData(
                sections: crlaSections,
                schoolById: schoolById,
                learnerCounts: counts,
              );
            },
            builder: (context, boot, _) {
              if (boot.sections.isEmpty) {
                return const PageBody(
                  maxWidth: 1180,
                  children: [
                    EmptyNote(
                      'No Grade 1–3 sections on this device yet. Download the latest data first.',
                      icon: Icons.class_outlined,
                    ),
                  ],
                );
              }

              final years = boot.sections.map((s) => s.schoolYear).toSet().toList()..sort((a, b) => b.compareTo(a));
              final activeYear = (_selectedYear != null && years.contains(_selectedYear)) ? _selectedYear! : years.first;
              final yearSections = boot.sections.where((s) => s.schoolYear == activeYear).toList();

              final activeSection = (_selectedSectionId != null
                      ? boot.sections.where((s) => s.id == _selectedSectionId).firstOrNull
                      : null) ??
                  yearSections.firstOrNull ??
                  boot.sections.first;

              final activeSchool = boot.schoolById[activeSection.schoolId];

              return LoadView<_SectionCrlaData>(
                where: 'CrlaSection',
                reloadKey: '${activeSection.id}-$_reload',
                loadingLabel: 'Loading CRLA assessments…',
                load: (vms) async {
                  await vms.crla.loadForSection(activeSection.id!, schoolYear: activeSection.schoolYear);
                  final assessments = List.of(vms.crla.assessments);
                  await vms.crla.loadResultsForSection(activeSection.id!, schoolYear: activeSection.schoolYear);
                  final results = List.of(vms.crla.results);
                  final learners = await vms.student.localStudents(activeSection.id!);
                  return _SectionCrlaData(assessments: assessments, results: results, learners: learners);
                },
                builder: (context, data, _) {
                  final resultsById = {for (final r in data.results) r.assessmentId: r};
                  String? profileOf(CrlaAssessment a) => resultsById[a.id]?.readingProfile ?? a.readingProfile;

                  final sortedLearners = List.of(data.learners)
                    ..sort((a, b) {
                      final l = a.lastName.toLowerCase().compareTo(b.lastName.toLowerCase());
                      if (l != 0) return l;
                      return a.firstName.toLowerCase().compareTo(b.firstName.toLowerCase());
                    });
                  final learnerById = {
                    for (final st in sortedLearners)
                      if (st.id != null) st.id!: st,
                  };

                  // Detect dominant Mother Tongue language once for the column header
                  final mtLangCounts = <String, int>{};
                  for (final a in data.assessments) {
                    if (a.subjectVariant == 'mt' && a.language.trim().isNotEmpty) {
                      mtLangCounts[a.language.trim()] = (mtLangCounts[a.language.trim()] ?? 0) + 1;
                    }
                  }
                  String? dominantMtLanguage;
                  if (mtLangCounts.isNotEmpty) {
                    dominantMtLanguage = (mtLangCounts.entries.toList()..sort((a, b) => b.value.compareTo(a.value)))
                        .first
                        .key;
                  }

                  final scopedAssessments = [
                    for (final a in data.assessments)
                      if (_roundFilter == null || a.round == _roundFilter) a,
                  ];

                  final byStudent = <int, List<CrlaAssessment>>{};
                  for (final a in scopedAssessments) {
                    byStudent.putIfAbsent(a.studentId, () => []).add(a);
                  }
                  for (final list in byStudent.values) {
                    list.sort((a, b) {
                      final r = b.round.index.compareTo(a.round.index);
                      if (r != 0) return r;
                      return (b.attemptNo ?? 0).compareTo(a.attemptNo ?? 0);
                    });
                  }

                  final orderedIds = <int>[
                    for (final st in sortedLearners)
                      if (st.id != null) st.id!,
                    for (final id in byStudent.keys)
                      if (!learnerById.containsKey(id)) id,
                  ];

                  // Profile counts across the section for the active round
                  final assessedCount = orderedIds.where((id) => (byStudent[id]?.isNotEmpty ?? false)).length;
                  var atGradeCount = 0;
                  var transitioningCount = 0;
                  var developingCount = 0;
                  var highEmergingCount = 0;
                  var lowEmergingCount = 0;

                  final bucketByStudent = <int, String?>{};
                  for (final id in orderedIds) {
                    final list = byStudent[id] ?? const <CrlaAssessment>[];
                    final buckets = [
                      for (final a in list)
                        if (_profileBucket(profileOf(a)) != null) _profileBucket(profileOf(a))!,
                    ];
                    String? worst;
                    if (buckets.contains('low_emerging')) {
                      worst = 'low_emerging';
                      lowEmergingCount++;
                    } else if (buckets.contains('high_emerging')) {
                      worst = 'high_emerging';
                      highEmergingCount++;
                    } else if (buckets.contains('developing')) {
                      worst = 'developing';
                      developingCount++;
                    } else if (buckets.contains('transitioning')) {
                      worst = 'transitioning';
                      transitioningCount++;
                    } else if (buckets.contains('at_grade')) {
                      worst = 'at_grade';
                      atGradeCount++;
                    }
                    bucketByStudent[id] = worst;
                  }

                  final visibleEntries = <_LearnerCrlaEntry>[];
                  for (final id in orderedIds) {
                    final st = learnerById[id];
                    final name = st == null ? 'Learner #$id (not on this device)' : studentLabel(st);
                    final attempts = byStudent[id] ?? const <CrlaAssessment>[];
                    final hasAny = attempts.isNotEmpty;
                    final worst = bucketByStudent[id];
                    final hasEmerging = worst == 'low_emerging' || worst == 'high_emerging';

                    final matchesCoverage = switch (_coverageFilter) {
                      _CoverageFilter.all => true,
                      _CoverageFilter.needsAssessment => !hasAny,
                      _CoverageFilter.assessed => hasAny,
                      _CoverageFilter.emerging => hasEmerging,
                    };
                    if (!matchesCoverage) continue;

                    if (_profileFilter != null && worst != _profileFilter) continue;

                    final matchesText = matchesSearch(_search, [
                      if (st != null) ...[st.lastName, st.firstName, st.lrn],
                      name,
                    ]);
                    if (!matchesText) continue;

                    visibleEntries.add(_LearnerCrlaEntry(
                      studentId: id,
                      student: st,
                      label: name,
                      attempts: attempts,
                      worstBucket: worst,
                    ));
                  }

                  final totalPages = visibleEntries.isEmpty ? 1 : ((visibleEntries.length - 1) ~/ _rowsPerPage) + 1;
                  final safePage = _page.clamp(0, totalPages - 1);
                  final startIdx = safePage * _rowsPerPage;
                  final endIdx = (startIdx + _rowsPerPage).clamp(0, visibleEntries.length);
                  final pageItems = visibleEntries.isEmpty
                      ? const <_LearnerCrlaEntry>[]
                      : visibleEntries.sublist(startIdx, endIdx);

                  final hasActiveFilters = _search.trim().isNotEmpty ||
                      _roundFilter != null ||
                      _coverageFilter != _CoverageFilter.all ||
                      _profileFilter != null;

                  final header = _CrlaHeader(
                    eyebrow: _buildEyebrow(activeSchool, activeSection),
                    activeSection: activeSection,
                    allSections: boot.sections,
                    yearSections: yearSections,
                    years: years,
                    activeYear: activeYear,
                    learnerCounts: boot.learnerCounts,
                    onSelectSection: _selectSection,
                    onSelectYear: _selectYear,
                    exporting: _exporting,
                    onExport: visibleEntries.isEmpty
                        ? null
                        : () => _exportExcel(
                              section: activeSection,
                              school: activeSchool,
                              entries: visibleEntries,
                              profileOf: profileOf,
                            ),
                    onStartAttempt: sortedLearners.isEmpty ? null : () => _start(activeSection, sortedLearners),
                  );

                  final snapshot = _LiteracySnapshotRibbon(
                    totalLearners: sortedLearners.length,
                    assessedCount: assessedCount,
                    attemptCount: scopedAssessments.length,
                    roundLabel: _roundFilter?.label ?? 'All rounds',
                    atGrade: atGradeCount,
                    transitioning: transitioningCount,
                    developing: developingCount,
                    highEmerging: highEmergingCount,
                    lowEmerging: lowEmergingCount,
                    selectedBucket: _profileFilter,
                    onToggleBucket: (b) => setState(() {
                      _profileFilter = _profileFilter == b ? null : b;
                      _page = 0;
                    }),
                  );

                  final filterBar = _CrlaFilterBar(
                    searchController: _searchController,
                    searchText: _search,
                    onSearchChanged: (v) => setState(() {
                      _search = v;
                      _page = 0;
                    }),
                    onClearSearch: () => setState(() {
                      _searchController.clear();
                      _search = '';
                      _page = 0;
                    }),
                    roundFilter: _roundFilter,
                    onRoundChanged: (r) => setState(() {
                      _roundFilter = r;
                      _page = 0;
                    }),
                    coverageFilter: _coverageFilter,
                    onCoverageChanged: (c) => setState(() {
                      _coverageFilter = c;
                      _page = 0;
                    }),
                    hasActiveFilters: hasActiveFilters,
                    onReset: _resetFilters,
                  );

                  final noAttemptsNotice = data.assessments.isEmpty
                      ? _NoAttemptsNoticeBar(
                          onStart: sortedLearners.isEmpty ? null : () => _start(activeSection, sortedLearners),
                        )
                      : null;

                  if (lockViewport) {
                    return Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 1320),
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(22, 14, 22, 16),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              header,
                              const SizedBox(height: 12),
                              snapshot,
                              const SizedBox(height: 12),
                              filterBar,
                              if (noAttemptsNotice != null) ...[
                                const SizedBox(height: 12),
                                noAttemptsNotice,
                              ],
                              const SizedBox(height: 12),
                              Expanded(
                                child: visibleEntries.isEmpty
                                    ? Center(
                                        child: Column(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            EmptyNote(
                                              sortedLearners.isEmpty
                                                  ? 'No learners in this section on this device yet.'
                                                  : 'No learners match your current filters.',
                                              icon: sortedLearners.isEmpty
                                                  ? Icons.people_outline
                                                  : Icons.filter_list_off_rounded,
                                            ),
                                            if (hasActiveFilters) ...[
                                              const SizedBox(height: 10),
                                              OutlinedButton.icon(
                                                onPressed: _resetFilters,
                                                icon: const Icon(Icons.filter_alt_off_outlined, size: 16),
                                                label: const Text('Reset filters'),
                                              ),
                                            ],
                                          ],
                                        ),
                                      )
                                    : _CrlaDesktopTableCard(
                                        entries: pageItems,
                                        totalFiltered: visibleEntries.length,
                                        startIdx: startIdx,
                                        endIdx: endIdx,
                                        currentPage: safePage,
                                        totalPages: totalPages,
                                        rowsPerPage: _rowsPerPage,
                                        roundFilter: _roundFilter,
                                        mtHeaderLanguage: dominantMtLanguage,
                                        profileOf: profileOf,
                                        scrollController: _tableScroll,
                                        onOpenAttempt: (a) => _open(a.id!),
                                        onAssessLearner: (st, variant, {round}) => _start(
                                          activeSection,
                                          sortedLearners,
                                          initialStudent: st,
                                          initialVariant: variant,
                                          initialRound: round,
                                        ),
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

                  // Phone / narrow viewport: clean vertical scroll
                  return PageBody(
                    maxWidth: 900,
                    children: [
                      header,
                      snapshot,
                      filterBar,
                      ?noAttemptsNotice,
                      if (visibleEntries.isEmpty)
                        EmptyNote(
                          sortedLearners.isEmpty
                              ? 'No learners in this section on this device yet.'
                              : 'No learners match your current filters.',
                          icon: sortedLearners.isEmpty ? Icons.people_outline : Icons.filter_list_off_rounded,
                        )
                      else ...[
                        for (final entry in pageItems)
                          _MobileCrlaLearnerCard(
                            entry: entry,
                            profileOf: profileOf,
                            onOpenAttempt: (a) => _open(a.id!),
                            onAssessLearner: (st, variant) => _start(
                              activeSection,
                              sortedLearners,
                              initialStudent: st,
                              initialVariant: variant,
                            ),
                          ),
                        _CrlaPaginationFooter(
                          totalFiltered: visibleEntries.length,
                          startIdx: startIdx,
                          endIdx: endIdx,
                          currentPage: safePage,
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
            },
          );

          return lockViewport ? SizedBox.expand(child: bootstrap) : bootstrap;
        },
      ),
    );
  }
}

class _CrlaHeader extends StatelessWidget {
  final String eyebrow;
  final Section activeSection;
  final List<Section> allSections;
  final List<Section> yearSections;
  final List<String> years;
  final String activeYear;
  final Map<int, int> learnerCounts;
  final ValueChanged<Section> onSelectSection;
  final ValueChanged<String> onSelectYear;
  final bool exporting;
  final VoidCallback? onExport;
  final VoidCallback? onStartAttempt;

  const _CrlaHeader({
    required this.eyebrow,
    required this.activeSection,
    required this.allSections,
    required this.yearSections,
    required this.years,
    required this.activeYear,
    required this.learnerCounts,
    required this.onSelectSection,
    required this.onSelectYear,
    required this.exporting,
    required this.onExport,
    required this.onStartAttempt,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final adviser = activeSection.adviserName?.trim();

    return LayoutBuilder(
      builder: (context, box) {
        final compact = box.maxWidth < 780;

        final sectionDropdown = SizedBox(
          width: compact ? double.infinity : 255,
          child: DropdownButtonFormField<int>(
            key: ValueKey('crla-sec-${activeSection.id}-${allSections.length}'),
            initialValue: activeSection.id,
            isExpanded: true,
            decoration: const InputDecoration(
              labelText: 'Section',
              prefixIcon: Icon(Icons.class_outlined, size: 18),
              isDense: true,
            ),
            items: [
              for (final s in allSections)
                DropdownMenuItem<int>(
                  value: s.id,
                  child: Text(sectionLabel(s), overflow: TextOverflow.ellipsis),
                ),
            ],
            onChanged: (id) {
              if (id == null) return;
              final found = allSections.where((s) => s.id == id).firstOrNull;
              if (found != null) onSelectSection(found);
            },
          ),
        );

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
            const SizedBox(height: 3),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  'Grade ${activeSection.gradeLevel} · ${activeSection.sectionName}',
                  style: theme.textTheme.headlineSmall?.copyWith(
                    fontWeight: FontWeight.w900,
                    letterSpacing: -0.3,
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
                    'SY ${activeSection.schoolYear}',
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: colors.onSurfaceVariant,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                if (adviser != null && adviser.isNotEmpty)
                  Text(
                    'Adviser: $adviser',
                    style: theme.textTheme.bodySmall?.copyWith(color: colors.onSurfaceVariant),
                  ),
              ],
            ),
          ],
        );

        final actions = Wrap(
          spacing: 8,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            if (!compact) sectionDropdown,
            OutlinedButton.icon(
              onPressed: exporting ? null : onExport,
              icon: exporting
                  ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.table_view_outlined, size: 17),
              label: const Text('Export to Excel'),
            ),
            FilledButton.icon(
              onPressed: onStartAttempt,
              icon: const Icon(Icons.play_arrow_rounded, size: 18),
              label: const Text('Start an attempt'),
            ),
          ],
        );

        final switcherStrip = Wrap(
          spacing: 6,
          runSpacing: 6,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(
              'SECTIONS',
              style: theme.textTheme.labelSmall?.copyWith(
                color: colors.onSurfaceVariant,
                fontWeight: FontWeight.w800,
                letterSpacing: 0.7,
              ),
            ),
            const SizedBox(width: 2),
            for (final s in yearSections)
              () {
                final selected = s.id == activeSection.id;
                final count = s.id == null ? 0 : (learnerCounts[s.id!] ?? 0);
                return InkWell(
                  borderRadius: BorderRadius.circular(999),
                  onTap: () => onSelectSection(s),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4.5),
                    decoration: BoxDecoration(
                      color: selected
                          ? colors.primaryContainer.withValues(alpha: 0.55)
                          : colors.surfaceContainerLow,
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(
                        color: selected
                            ? colors.primary.withValues(alpha: 0.65)
                            : colors.outlineVariant.withValues(alpha: 0.6),
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          'G${s.gradeLevel} ${s.sectionName}',
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: selected ? colors.primary : colors.onSurface,
                            fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
                          ),
                        ),
                        const SizedBox(width: 5),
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
              }(),
            if (years.length > 1) ...[
              const SizedBox(width: 6),
              PopupMenuButton<String>(
                onSelected: onSelectYear,
                itemBuilder: (_) => [
                  for (final y in years) PopupMenuItem(value: y, child: Text('SY $y')),
                ],
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                  decoration: BoxDecoration(
                    color: colors.surfaceContainer,
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(color: colors.outlineVariant.withValues(alpha: 0.65)),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.calendar_today_outlined, size: 12, color: colors.onSurfaceVariant),
                      const SizedBox(width: 5),
                      Text(
                        'SY $activeYear',
                        style: theme.textTheme.labelSmall?.copyWith(fontWeight: FontWeight.w700),
                      ),
                      const SizedBox(width: 2),
                      Icon(Icons.arrow_drop_down_rounded, size: 15, color: colors.onSurfaceVariant),
                    ],
                  ),
                ),
              ),
            ],
          ],
        );

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (compact) ...[
              titleBlock,
              const SizedBox(height: 8),
              sectionDropdown,
              const SizedBox(height: 8),
              actions,
            ] else
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Expanded(child: titleBlock),
                  const SizedBox(width: 12),
                  actions,
                ],
              ),
            if (yearSections.length > 1 || years.length > 1) ...[
              const SizedBox(height: 8),
              switcherStrip,
            ],
          ],
        );
      },
    );
  }
}

/// Unified Split Summary & Distribution Dashboard Card matching Phil-IRI.
class _LiteracySnapshotRibbon extends StatelessWidget {
  final int totalLearners;
  final int assessedCount;
  final int attemptCount;
  final String roundLabel;
  final int atGrade;
  final int transitioning;
  final int developing;
  final int highEmerging;
  final int lowEmerging;
  final String? selectedBucket;
  final ValueChanged<String> onToggleBucket;

  const _LiteracySnapshotRibbon({
    required this.totalLearners,
    required this.assessedCount,
    required this.attemptCount,
    required this.roundLabel,
    required this.atGrade,
    required this.transitioning,
    required this.developing,
    required this.highEmerging,
    required this.lowEmerging,
    required this.selectedBucket,
    required this.onToggleBucket,
  });

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final pct = totalLearners == 0 ? 0 : ((assessedCount * 100) / totalLearners).round();
    final profiled = atGrade + transitioning + developing + highEmerging + lowEmerging;
    final pending = (totalLearners - profiled).clamp(0, totalLearners);
    final emerging = highEmerging + lowEmerging;

    return BasaDistributionSummaryCard(
      heroValue: '$assessedCount/$totalLearners',
      badgeLabel: '$pct% assessed',
      badgeTone: pct == 100 && totalLearners > 0 ? StatusTone.good : StatusTone.neutral,
      badgeIcon: pct == 100 && totalLearners > 0
          ? Icons.check_circle_outline_rounded
          : Icons.how_to_reg_outlined,
      stats: [
        BasaDistributionStat(value: '$totalLearners', label: 'Total Learners'),
        BasaDistributionStat(value: '$attemptCount', label: attemptCount == 1 ? 'Attempt' : 'Attempts'),
      ],
      footnote: '$roundLabel · $profiled profiled · $pending pending',
      distributionTitle: '${roundLabel.toUpperCase()} READING PROFILE DISTRIBUTION',
      calloutText: emerging > 0 ? '$emerging emerging' : null,
      calloutColor: colors.error,
      totalCount: totalLearners,
      segments: [
        BasaDistributionSegment(
          label: 'At Grade',
          count: atGrade,
          color: seriesColorFor(colors, 'reading at grade level'),
          selected: selectedBucket == 'at_grade',
          onTap: () => onToggleBucket('at_grade'),
          showZero: false,
        ),
        BasaDistributionSegment(
          label: 'Transitioning',
          count: transitioning,
          color: seriesColorFor(colors, 'transitioning'),
          selected: selectedBucket == 'transitioning',
          onTap: () => onToggleBucket('transitioning'),
          showZero: false,
        ),
        BasaDistributionSegment(
          label: 'Developing',
          count: developing,
          color: seriesColorFor(colors, 'developing'),
          selected: selectedBucket == 'developing',
          onTap: () => onToggleBucket('developing'),
          showZero: false,
        ),
        BasaDistributionSegment(
          label: 'High Emerging',
          count: highEmerging,
          color: seriesColorFor(colors, 'high emerging'),
          emphasisColor: highEmerging > 0 ? seriesColorFor(colors, 'high emerging') : null,
          selected: selectedBucket == 'high_emerging',
          onTap: () => onToggleBucket('high_emerging'),
          showZero: false,
        ),
        BasaDistributionSegment(
          label: 'Low Emerging',
          count: lowEmerging,
          color: seriesColorFor(colors, 'low emerging'),
          emphasisColor: lowEmerging > 0 ? colors.error : null,
          selected: selectedBucket == 'low_emerging',
          onTap: () => onToggleBucket('low_emerging'),
          showZero: false,
        ),
        BasaDistributionSegment(
          label: 'Pending',
          count: pending,
          color: colors.outline,
          barColor: colors.surfaceContainerHighest,
          showZero: false,
        ),
      ],
    );
  }
}

class _CrlaFilterBar extends StatelessWidget {
  final TextEditingController searchController;
  final String searchText;
  final ValueChanged<String> onSearchChanged;
  final VoidCallback onClearSearch;
  final CrlaRound? roundFilter;
  final ValueChanged<CrlaRound?> onRoundChanged;
  final _CoverageFilter coverageFilter;
  final ValueChanged<_CoverageFilter> onCoverageChanged;
  final bool hasActiveFilters;
  final VoidCallback onReset;

  const _CrlaFilterBar({
    required this.searchController,
    required this.searchText,
    required this.onSearchChanged,
    required this.onClearSearch,
    required this.roundFilter,
    required this.onRoundChanged,
    required this.coverageFilter,
    required this.onCoverageChanged,
    required this.hasActiveFilters,
    required this.onReset,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    final searchBox = TextField(
      controller: searchController,
      onChanged: onSearchChanged,
      decoration: InputDecoration(
        prefixIcon: const Icon(Icons.search_rounded, size: 18),
        hintText: 'Search learner name or LRN…',
        isDense: true,
        suffixIcon: searchText.isEmpty
            ? null
            : IconButton(
                tooltip: 'Clear search',
                icon: const Icon(Icons.close_rounded, size: 16),
                onPressed: onClearSearch,
              ),
      ),
    );

    final roundPills = Wrap(
      spacing: 5,
      runSpacing: 5,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Text(
          'ROUND',
          style: theme.textTheme.labelSmall?.copyWith(
            color: colors.onSurfaceVariant,
            fontWeight: FontWeight.w800,
            letterSpacing: 0.7,
          ),
        ),
        _SmallFilterPill(label: 'All', selected: roundFilter == null, onTap: () => onRoundChanged(null)),
        for (final r in CrlaRound.values)
          _SmallFilterPill(label: r.label, selected: roundFilter == r, onTap: () => onRoundChanged(r)),
      ],
    );

    final coveragePills = Wrap(
      spacing: 5,
      runSpacing: 5,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Text(
          'SHOW',
          style: theme.textTheme.labelSmall?.copyWith(
            color: colors.onSurfaceVariant,
            fontWeight: FontWeight.w800,
            letterSpacing: 0.7,
          ),
        ),
        for (final c in _CoverageFilter.values)
          _SmallFilterPill(label: c.label, selected: coverageFilter == c, onTap: () => onCoverageChanged(c)),
        if (hasActiveFilters)
          TextButton(
            onPressed: onReset,
            style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
            child: const Text('Reset'),
          ),
      ],
    );

    return Material(
      color: colors.surfaceContainerLow,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(BasaRadius.medium),
        side: BorderSide(color: colors.outlineVariant.withValues(alpha: 0.7)),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 9, 12, 9),
        child: LayoutBuilder(
          builder: (context, box) {
            if (box.maxWidth >= 900) {
              return Row(
                children: [
                  Expanded(child: searchBox),
                  const SizedBox(width: 14),
                  roundPills,
                  const SizedBox(width: 14),
                  coveragePills,
                ],
              );
            }
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                searchBox,
                const SizedBox(height: 8),
                Wrap(
                  spacing: 14,
                  runSpacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [roundPills, coveragePills],
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _SmallFilterPill extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _SmallFilterPill({required this.label, required this.selected, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return InkWell(
      borderRadius: BorderRadius.circular(999),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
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

class _NoAttemptsNoticeBar extends StatelessWidget {
  final VoidCallback? onStart;
  const _NoAttemptsNoticeBar({required this.onStart});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Material(
      color: colors.surfaceContainerLow,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(BasaRadius.medium),
        side: BorderSide(color: colors.outlineVariant.withValues(alpha: 0.65)),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        child: Row(
          children: [
            Icon(Icons.record_voice_over_outlined, size: 18, color: colors.primary),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                'No CRLA attempts in this section yet.',
                style: theme.textTheme.bodySmall?.copyWith(fontWeight: FontWeight.w700),
              ),
            ),
            if (onStart != null)
              TextButton(
                onPressed: onStart,
                style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
                child: const Text('Begin first attempt'),
              ),
          ],
        ),
      ),
    );
  }
}

class _CrlaDesktopTableCard extends StatelessWidget {
  final List<_LearnerCrlaEntry> entries;
  final int totalFiltered;
  final int startIdx;
  final int endIdx;
  final int currentPage;
  final int totalPages;
  final int rowsPerPage;
  final CrlaRound? roundFilter;
  final String? mtHeaderLanguage;
  final String? Function(CrlaAssessment) profileOf;
  final ScrollController scrollController;
  final ValueChanged<CrlaAssessment> onOpenAttempt;
  final void Function(Student, String variant, {CrlaRound? round}) onAssessLearner;
  final ValueChanged<int> onRowsPerPageChanged;
  final ValueChanged<int> onPageChanged;

  const _CrlaDesktopTableCard({
    required this.entries,
    required this.totalFiltered,
    required this.startIdx,
    required this.endIdx,
    required this.currentPage,
    required this.totalPages,
    required this.rowsPerPage,
    required this.roundFilter,
    required this.mtHeaderLanguage,
    required this.profileOf,
    required this.scrollController,
    required this.onOpenAttempt,
    required this.onAssessLearner,
    required this.onRowsPerPageChanged,
    required this.onPageChanged,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final headerStyle = theme.textTheme.labelSmall?.copyWith(
      color: colors.onSurfaceVariant,
      fontWeight: FontWeight.w800,
      letterSpacing: 0.7,
    );
    final subHeaderStyle = theme.textTheme.labelSmall?.copyWith(
      color: colors.onSurfaceVariant.withValues(alpha: 0.75),
      fontWeight: FontWeight.w700,
      fontSize: 10,
      letterSpacing: 0.6,
    );

    final mtHeaderText = mtHeaderLanguage == null
        ? 'MOTHER TONGUE'
        : 'MOTHER TONGUE · ${mtHeaderLanguage!.toUpperCase()}';
    final visibleRounds = roundFilter == null ? CrlaRound.values : [roundFilter!];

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
          // Pinned Table Column Header with BOSY / MOSY / EOSY legend under Mother Tongue
          Container(
            color: colors.surfaceContainer,
            padding: const EdgeInsets.fromLTRB(20, 10, 24, 10),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Expanded(flex: 23, child: Text('LEARNER ($totalFiltered)', style: headerStyle)),
                const SizedBox(width: 16),
                Expanded(
                  flex: 37,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(mtHeaderText, maxLines: 1, overflow: TextOverflow.ellipsis, style: headerStyle),
                      const SizedBox(height: 5),
                      Row(
                        children: [
                          for (var rIdx = 0; rIdx < visibleRounds.length; rIdx++) ...[
                            if (rIdx > 0) const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                visibleRounds[rIdx].label,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: subHeaderStyle,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 16),
                Expanded(flex: 16, child: Text('FILIPINO', style: headerStyle)),
                const SizedBox(width: 16),
                Expanded(flex: 16, child: Text('ENGLISH', style: headerStyle)),
                const SizedBox(width: 16),
                SizedBox(
                  width: 118,
                  child: Text('ACTION', textAlign: TextAlign.right, style: headerStyle),
                ),
              ],
            ),
          ),
          Divider(height: 1, color: colors.outlineVariant.withValues(alpha: 0.5)),

          // Independently Scrollable Learner Rows
          Expanded(
            child: Scrollbar(
              controller: scrollController,
              thumbVisibility: true,
              child: ListView.separated(
                controller: scrollController,
                itemCount: entries.length,
                separatorBuilder: (_, _) => Divider(height: 1, color: colors.outlineVariant.withValues(alpha: 0.35)),
                itemBuilder: (context, i) {
                  final entry = entries[i];
                  final st = entry.student;
                  final name = st == null
                      ? entry.label
                      : [st.lastName, st.firstName].where((p) => p.isNotEmpty).join(', ');
                  final lrn = st?.lrn ?? '';
                  final mtAttempts = entry.attempts.where((a) => a.subjectVariant == 'mt').toList();

                  return Padding(
                    padding: const EdgeInsets.fromLTRB(20, 11, 24, 11),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        // LEARNER
                        Expanded(
                          flex: 23,
                          child: Row(
                            children: [
                              LetterBadge(initialOf(name), size: 34),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Text(
                                      name,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: theme.textTheme.bodyMedium?.copyWith(
                                        fontSize: 13.5,
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                    if (lrn.isNotEmpty)
                                      Padding(
                                        padding: const EdgeInsets.only(top: 1),
                                        child: Text(
                                          'LRN $lrn',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: theme.textTheme.labelSmall?.copyWith(
                                            color: colors.onSurfaceVariant,
                                            fontSize: 11,
                                            fontFeatures: const [FontFeature.tabularFigures()],
                                          ),
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 16),

                        // MOTHER TONGUE — 3 aligned BOSY / MOSY / EOSY slots with subtle placeholders
                        Expanded(
                          flex: 37,
                          child: _MotherTongueRoundSlots(
                            rounds: visibleRounds,
                            student: st,
                            attempts: mtAttempts,
                            profileOf: profileOf,
                            onOpenAttempt: onOpenAttempt,
                            onAssessRound: (student, round) => onAssessLearner(student, 'mt', round: round),
                          ),
                        ),
                        const SizedBox(width: 16),

                        // FILIPINO
                        Expanded(
                          flex: 16,
                          child: _VariantCompactCell(
                            variant: 'fil',
                            student: st,
                            attempts: entry.attempts.where((a) => a.subjectVariant == 'fil').toList(),
                            profileOf: profileOf,
                            onOpenAttempt: onOpenAttempt,
                            onAssess: (student, v) => onAssessLearner(student, v),
                          ),
                        ),
                        const SizedBox(width: 16),

                        // ENGLISH
                        Expanded(
                          flex: 16,
                          child: _VariantCompactCell(
                            variant: 'eng',
                            student: st,
                            attempts: entry.attempts.where((a) => a.subjectVariant == 'eng').toList(),
                            profileOf: profileOf,
                            onOpenAttempt: onOpenAttempt,
                            onAssess: (student, v) => onAssessLearner(student, v),
                          ),
                        ),
                        const SizedBox(width: 16),

                        // ACTION (Fixed 118px width with comfortable right gutter away from scrollbar)
                        SizedBox(
                          width: 118,
                          child: Align(
                            alignment: Alignment.centerRight,
                            child: st == null
                                ? const SizedBox.shrink()
                                : OutlinedButton.icon(
                                    onPressed: () => onAssessLearner(st, 'mt'),
                                    style: OutlinedButton.styleFrom(
                                      minimumSize: const Size(0, 34),
                                      padding: const EdgeInsets.symmetric(horizontal: 13),
                                      visualDensity: VisualDensity.compact,
                                    ),
                                    icon: const Icon(Icons.add_rounded, size: 15),
                                    label: const Text('Assess', maxLines: 1, softWrap: false),
                                  ),
                          ),
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
          ),

          // Pinned Pagination Footer
          Divider(height: 1, color: colors.outlineVariant.withValues(alpha: 0.5)),
          _CrlaPaginationFooter(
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

/// Fixed aligned BOSY / MOSY / EOSY slot grid for Mother Tongue so every row
/// lines up cleanly under the top round legend with subtle placeholders for
/// unassessed rounds.
class _MotherTongueRoundSlots extends StatelessWidget {
  final List<CrlaRound> rounds;
  final Student? student;
  final List<CrlaAssessment> attempts;
  final String? Function(CrlaAssessment) profileOf;
  final ValueChanged<CrlaAssessment> onOpenAttempt;
  final void Function(Student, CrlaRound) onAssessRound;

  const _MotherTongueRoundSlots({
    required this.rounds,
    required this.student,
    required this.attempts,
    required this.profileOf,
    required this.onOpenAttempt,
    required this.onAssessRound,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return Row(
      children: [
        for (var idx = 0; idx < rounds.length; idx++) ...[
          if (idx > 0) const SizedBox(width: 8),
          Expanded(
            child: () {
              final round = rounds[idx];
              final a = attempts.where((x) => x.round == round).firstOrNull;
              if (a == null) {
                return Tooltip(
                  message: student == null ? '${round.label} · Not assessed' : 'Start ${round.label} Mother Tongue',
                  child: Material(
                    color: colors.surfaceContainer.withValues(alpha: 0.30),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(BasaRadius.small),
                      side: BorderSide(color: colors.outlineVariant.withValues(alpha: 0.32)),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(
                      onTap: student == null ? null : () => onAssessRound(student!, round),
                      child: Container(
                        height: 30,
                        alignment: Alignment.center,
                        child: Text(
                          '—',
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: colors.onSurfaceVariant.withValues(alpha: 0.45),
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ),
                  ),
                );
              }

              final profile = profileOf(a);
              final hasProfile = profile != null && profile.trim().isNotEmpty;
              final accent = hasProfile ? seriesColorFor(colors, profile) : colors.onSurfaceVariant;
              final shortProfile = hasProfile ? _shortProfileLabel(profile) : 'In progress';
              final subtleText = hasProfile
                  ? (Color.lerp(colors.onSurface, accent, 0.35) ?? colors.onSurface)
                  : colors.onSurfaceVariant;

              return Tooltip(
                message: '${round.label} · ${a.language} · ${profile ?? 'No profile yet'}',
                child: Material(
                  color: colors.surfaceContainer.withValues(alpha: 0.72),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(BasaRadius.small),
                    side: BorderSide(color: colors.outlineVariant.withValues(alpha: 0.55)),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: () => onOpenAttempt(a),
                    child: Container(
                      height: 30,
                      padding: const EdgeInsets.symmetric(horizontal: 9),
                      child: Row(
                        children: [
                          Container(
                            width: 6,
                            height: 6,
                            decoration: BoxDecoration(
                              color: hasProfile ? accent.withValues(alpha: 0.88) : colors.outline,
                              shape: BoxShape.circle,
                            ),
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              shortProfile,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.labelSmall?.copyWith(
                                color: subtleText,
                                fontWeight: FontWeight.w700,
                                fontSize: 11,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              );
            }(),
          ),
        ],
      ],
    );
  }
}

class _VariantCompactCell extends StatelessWidget {
  final String variant;
  final Student? student;
  final List<CrlaAssessment> attempts;
  final String? Function(CrlaAssessment) profileOf;
  final ValueChanged<CrlaAssessment> onOpenAttempt;
  final void Function(Student, String variant) onAssess;

  const _VariantCompactCell({
    required this.variant,
    required this.student,
    required this.attempts,
    required this.profileOf,
    required this.onOpenAttempt,
    required this.onAssess,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    if (attempts.isEmpty) {
      if (student == null) {
        return Text('—', style: theme.textTheme.bodySmall?.copyWith(color: colors.onSurfaceVariant));
      }
      return Align(
        alignment: Alignment.centerLeft,
        child: InkWell(
          borderRadius: BorderRadius.circular(999),
          onTap: () => onAssess(student!, variant),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 6),
            decoration: BoxDecoration(
              color: colors.surfaceContainer.withValues(alpha: 0.55),
              borderRadius: BorderRadius.circular(999),
              border: Border.all(color: colors.outlineVariant.withValues(alpha: 0.55)),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.add_rounded, size: 14, color: colors.onSurfaceVariant),
                const SizedBox(width: 5),
                Text(
                  _variantShortLabel(variant),
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: colors.onSurfaceVariant,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return Wrap(
      spacing: 8,
      runSpacing: 6,
      children: [
        for (final a in attempts)
          _CompactAttemptPill(
            assessment: a,
            profile: profileOf(a),
            onTap: () => onOpenAttempt(a),
          ),
      ],
    );
  }
}

class _CompactAttemptPill extends StatelessWidget {
  final CrlaAssessment assessment;
  final String? profile;
  final VoidCallback onTap;

  const _CompactAttemptPill({
    required this.assessment,
    required this.profile,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final hasProfile = profile != null && profile!.trim().isNotEmpty;
    final accent = hasProfile ? seriesColorFor(colors, profile!) : colors.onSurfaceVariant;
    final shortProfile = hasProfile ? _shortProfileLabel(profile!) : 'In progress';
    final subtleText = hasProfile
        ? (Color.lerp(colors.onSurface, accent, 0.35) ?? colors.onSurface)
        : colors.onSurfaceVariant;

    return Tooltip(
      message: '${assessment.round.label} · ${assessment.language} · ${profile ?? 'No profile yet'}',
      child: Material(
        color: colors.surfaceContainer.withValues(alpha: 0.72),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(BasaRadius.small),
          side: BorderSide(
            color: colors.outlineVariant.withValues(alpha: 0.55),
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 5.5,
                  height: 5.5,
                  decoration: BoxDecoration(
                    color: hasProfile ? accent.withValues(alpha: 0.85) : colors.outline,
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 7),
                Text(
                  assessment.round.label,
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: colors.onSurfaceVariant,
                    fontWeight: FontWeight.w700,
                    fontSize: 11,
                  ),
                ),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    shortProfile,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: subtleText,
                      fontWeight: FontWeight.w700,
                      fontSize: 11.5,
                    ),
                  ),
                ),
                const SizedBox(width: 3),
                Icon(Icons.chevron_right_rounded, size: 14, color: colors.onSurfaceVariant.withValues(alpha: 0.75)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _MobileCrlaLearnerCard extends StatelessWidget {
  final _LearnerCrlaEntry entry;
  final String? Function(CrlaAssessment) profileOf;
  final ValueChanged<CrlaAssessment> onOpenAttempt;
  final void Function(Student, String variant) onAssessLearner;

  const _MobileCrlaLearnerCard({
    required this.entry,
    required this.profileOf,
    required this.onOpenAttempt,
    required this.onAssessLearner,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final st = entry.student;
    final name = st == null ? entry.label : [st.lastName, st.firstName].where((p) => p.isNotEmpty).join(', ');
    final lrn = st?.lrn ?? '';

    return Material(
      color: colors.surfaceContainerLow,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(BasaRadius.medium),
        side: BorderSide(color: colors.outlineVariant.withValues(alpha: 0.7)),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 11, 12, 11),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                LetterBadge(initialOf(name), size: 34),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w800),
                      ),
                      if (lrn.isNotEmpty)
                        Text(
                          'LRN $lrn',
                          style: theme.textTheme.labelSmall?.copyWith(color: colors.onSurfaceVariant),
                        ),
                    ],
                  ),
                ),
                if (st != null)
                  OutlinedButton.icon(
                    onPressed: () => onAssessLearner(st, 'mt'),
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size(0, 30),
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      visualDensity: VisualDensity.compact,
                    ),
                    icon: const Icon(Icons.add_rounded, size: 15),
                    label: const Text('Assess', maxLines: 1, softWrap: false),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            for (final v in crlaSubjectVariants)
              Padding(
                padding: const EdgeInsets.only(top: 5),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    SizedBox(
                      width: 34,
                      child: Text(
                        _variantShortLabel(v),
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: colors.onSurfaceVariant,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                    Expanded(
                      child: _VariantCompactCell(
                        variant: v,
                        student: st,
                        attempts: entry.attempts.where((a) => a.subjectVariant == v).toList(),
                        profileOf: profileOf,
                        onOpenAttempt: onOpenAttempt,
                        onAssess: onAssessLearner,
                      ),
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

class _CrlaPaginationFooter extends StatelessWidget {
  final int totalFiltered;
  final int startIdx;
  final int endIdx;
  final int currentPage;
  final int totalPages;
  final int rowsPerPage;
  final ValueChanged<int> onRowsPerPageChanged;
  final ValueChanged<int> onPageChanged;
  final bool standalone;

  const _CrlaPaginationFooter({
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

class _Start {
  final Student student;
  final String variant;
  final String? language;
  final CrlaRound round;
  const _Start(this.student, this.variant, this.language, this.round);
}

/// Other names the language search also finds a story language by (the
/// story list uses DepEd's names).
const _languageAliases = {'Sinugbuanong Binisaya': 'Cebuano Bisaya Binisaya Visayan'};

class _StartDialog extends StatefulWidget {
  final Section section;
  final List<Student> learners;
  final List<String> mtLanguages;
  final Student? initialStudent;
  final String initialVariant;
  final CrlaRound initialRound;

  const _StartDialog({
    required this.section,
    required this.learners,
    this.mtLanguages = const [],
    this.initialStudent,
    this.initialVariant = 'mt',
    this.initialRound = CrlaRound.bosy,
  });

  @override
  State<_StartDialog> createState() => _StartDialogState();
}

class _StartDialogState extends State<_StartDialog> {
  late Student? _student = widget.initialStudent;
  late String _variant = widget.initialVariant;
  late CrlaRound _round = widget.initialRound;
  final _language = TextEditingController();
  static const _other = 'Other (type it)';
  late String? _mtChoice = widget.mtLanguages.length == 1 ? widget.mtLanguages.first : null;

  /// Mother tongue with a story list: picked from it ("Other" = typed).
  bool get _picking => _variant == 'mt' && widget.mtLanguages.isNotEmpty;

  String? get _chosenLanguage {
    if (_picking && _mtChoice != _other) return _mtChoice;
    final typed = _language.text.trim();
    return typed.isEmpty ? null : typed;
  }

  @override
  void dispose() {
    _language.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final defaultLanguage = crlaDefaultLanguage(_variant);

    return AlertDialog(
      titlePadding: const EdgeInsets.fromLTRB(24, 22, 24, 10),
      contentPadding: const EdgeInsets.fromLTRB(24, 8, 24, 16),
      actionsPadding: const EdgeInsets.fromLTRB(24, 8, 24, 20),
      title: Row(
        children: [
          const IconBadge(Icons.play_circle_outline_rounded, size: 42),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Start a CRLA attempt', style: theme.textTheme.titleLarge),
                Text(
                  'Grade ${widget.section.gradeLevel} · ${widget.section.sectionName} · SY ${widget.section.schoolYear}',
                  style: theme.textTheme.bodySmall?.copyWith(color: colors.onSurfaceVariant),
                ),
              ],
            ),
          ),
        ],
      ),
      content: SizedBox(
        width: 500,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              BentoCard(
                surface: BentoSurface.subtle,
                eyebrow: 'LEARNER',
                padding: const EdgeInsets.all(14),
                child: BasaDropdown<Student>(
                  label: 'Learner',
                  items: widget.learners,
                  value: _student,
                  itemLabel: studentLabel,
                  onChanged: (s) => setState(() => _student = s),
                ),
              ),
              const SizedBox(height: 10),
              BentoCard(
                surface: BentoSurface.subtle,
                eyebrow: 'TEST & LANGUAGE',
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        for (final v in crlaSubjectVariants)
                          ChoiceChip(
                            label: Text(crlaVariantLabel(v)),
                            selected: _variant == v,
                            visualDensity: VisualDensity.compact,
                            onSelected: (_) => setState(() => _variant = v),
                          ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    if (_picking)
                      BasaDropdown<String>(
                        label: 'Language',
                        items: [...widget.mtLanguages, _other],
                        value: _mtChoice,
                        itemLabel: (l) => l,
                        searchable: true,
                        searchAlso: (l) => _languageAliases[l] ?? '',
                        onChanged: (l) => setState(() => _mtChoice = l),
                      ),
                    if (!_picking || _mtChoice == _other) ...[
                      if (_picking) const SizedBox(height: 12),
                      TextField(
                        controller: _language,
                        decoration: InputDecoration(
                          labelText: _picking ? 'Other language' : 'Language',
                          hintText: defaultLanguage,
                          helperText: defaultLanguage != null
                              ? 'Empty = $defaultLanguage'
                              : 'Needed for the mother tongue test. A language not on the story list has no '
                                  'story list in Part 2 (words read is typed).',
                          helperMaxLines: 3,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 10),
              BentoCard(
                surface: BentoSurface.subtle,
                eyebrow: 'ADMINISTRATION ROUND',
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        for (final r in CrlaRound.values)
                          ChoiceChip(
                            label: Text(r.label),
                            selected: _round == r,
                            visualDensity: VisualDensity.compact,
                            onSelected: (_) => setState(() => _round = r),
                          ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(
                      _roundFullName(_round),
                      style: theme.textTheme.bodySmall?.copyWith(color: colors.onSurfaceVariant),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
      actions: [
        OutlinedButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel')),
        FilledButton.icon(
          onPressed: _student == null
              ? null
              : () => Navigator.of(context).pop(_Start(_student!, _variant, _chosenLanguage, _round)),
          icon: const Icon(Icons.play_arrow_rounded, size: 18),
          label: const Text('Start'),
        ),
      ],
    );
  }
}
