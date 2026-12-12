// lib/ui/crla/crla_section_screen.dart
// Section CRLA list and Start a CRLA attempt (docs/handoff/screens/crla.md):
// - School-year-scoped Grade 1-3 Section Directory on open (defaults to the
//   latest school year so sections never look duplicated), plus SectionPicker.
// - Bento KPI summary with reading-profile SegmentedBar distribution.
// - Round (BOSY/MOSY/EOSY), test variant (MT/Filipino/English), coverage status,
//   and learner search filters.
// - Paginated learner roster with aligned Mother Tongue / Filipino / English
//   columns, clickable attempt pills, and structured Bento "Start attempt" modal.
import 'package:flutter/material.dart';

import '../../core/models/crla_assessment.dart';
import '../../core/models/crla_result.dart';
import '../../core/models/crla_variant.dart';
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

enum _CoverageFilter {
  all('All learners'),
  needsAssessment('Needs assessment'),
  assessed('Assessed'),
  emerging('Emerging readers');

  final String label;
  const _CoverageFilter(this.label);
}

class CrlaSectionScreen extends StatefulWidget {
  const CrlaSectionScreen({super.key});

  @override
  State<CrlaSectionScreen> createState() => _CrlaSectionScreenState();
}

class _CrlaSectionScreenState extends State<CrlaSectionScreen> {
  static const int _pageSize = 12;
  static const String _allYearsSentinel = '__all_years__';

  Section? _section;
  int _reload = 0;

  // Directory filters (when _section == null)
  String _dirSearch = '';
  String? _dirYearFilter; // null = auto-pick latest year; _allYearsSentinel = show all years
  String? _dirGradeFilter;
  final TextEditingController _dirSearchController = TextEditingController();

  // Section filters + pagination (when _section != null)
  String _search = '';
  CrlaRound? _roundFilter;
  String? _variantFilter;
  _CoverageFilter _coverageFilter = _CoverageFilter.all;
  int _page = 0;
  final TextEditingController _searchController = TextEditingController();

  @override
  void dispose() {
    _dirSearchController.dispose();
    _searchController.dispose();
    super.dispose();
  }

  void _pickSection(Section? s) {
    setState(() {
      _section = s;
      _searchController.clear();
      _search = '';
      _roundFilter = null;
      _variantFilter = null;
      _coverageFilter = _CoverageFilter.all;
      _page = 0;
    });
  }

  void _clearDirSearch() {
    _dirSearchController.clear();
    _dirSearch = '';
  }

  void _clearSearch() {
    _searchController.clear();
    _search = '';
    _page = 0;
  }

  void _resetSectionFilters() {
    setState(() {
      _clearSearch();
      _roundFilter = null;
      _variantFilter = null;
      _coverageFilter = _CoverageFilter.all;
      _page = 0;
    });
  }

  Future<void> _open(int assessmentId) async {
    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => CrlaEntryScreen(assessmentId: assessmentId)));
    if (mounted) setState(() => _reload++);
  }

  Future<void> _start(
    List<Student> learners, {
    Student? initialStudent,
    String? initialVariant,
    CrlaRound? initialRound,
  }) async {
    final section = _section!;
    final languages = await _storyLanguages(section);
    if (!mounted) return;
    final r = await showDialog<_Start>(
      context: context,
      builder: (_) => _StartDialog(
        section: section,
        learners: learners,
        mtLanguages: languages,
        initialStudent: initialStudent,
        initialVariant: initialVariant ?? _variantFilter ?? 'mt',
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

  @override
  Widget build(BuildContext context) {
    final section = _section;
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
      body: PageBody(
        maxWidth: 1180,
        children: [
          if (section == null) _buildDirectoryStage() else _buildSectionStage(section),
        ],
      ),
    );
  }

  Widget _buildDirectoryStage() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _CrlaBanner(
          eyebrow: 'CRLA · GRADES 1–3',
          title: 'CRLA Assessments by Section',
          subtitle: 'Pick a Grade 1–3 section below or from the quick selector to view and record CRLA attempts.',
          trailing: SizedBox(
            width: 290,
            child: SectionPicker(
              value: _section,
              reloadKey: _reload,
              onChanged: _pickSection,
              where: _isCrlaGrade,
            ),
          ),
        ),
        const SizedBox(height: 12),
        LoadView<_CrlaDirectoryData>(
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

            List<School> schools = const [];
            try {
              schools = await vms.school.localSchools();
            } catch (_) {}

            final rosters = <int, List<Student>>{};
            for (final s in crlaSections) {
              final id = s.id;
              if (id == null) continue;
              try {
                rosters[id] = await vms.student.localStudents(id);
              } catch (_) {
                rosters[id] = const [];
              }
            }

            return _CrlaDirectoryData(
              sections: crlaSections,
              schools: schools,
              rosters: rosters,
            );
          },
          builder: (context, data, _) {
            if (data.sections.isEmpty) {
              return const Card(
                child: Padding(
                  padding: EdgeInsets.symmetric(horizontal: 24, vertical: 32),
                  child: EmptyNote(
                    'No Grade 1–3 sections on this device yet. Download the latest data first.',
                    icon: Icons.class_outlined,
                  ),
                ),
              );
            }

            final schoolById = {
              for (final s in data.schools)
                if (s.id != null) s.id!: s.schoolName,
            };
            final years = data.sections.map((s) => s.schoolYear).toSet().toList()..sort((a, b) => b.compareTo(a));

            // Default to the latest school year when multiple years exist so sections
            // from older years don't look like duplicates in the directory.
            final String? activeYear;
            if (_dirYearFilter == _allYearsSentinel) {
              activeYear = null;
            } else if (_dirYearFilter != null && years.contains(_dirYearFilter)) {
              activeYear = _dirYearFilter;
            } else {
              activeYear = years.isNotEmpty ? years.first : null;
            }

            final yearScopedSections = [
              for (final s in data.sections)
                if (activeYear == null || s.schoolYear == activeYear) s,
            ];

            final multiSchool = yearScopedSections.map((s) => s.schoolId).toSet().length > 1;
            final grades = yearScopedSections.map((s) => s.gradeLevel.trim()).toSet().toList()
              ..sort((a, b) => _gradeNum(a).compareTo(_gradeNum(b)));
            final activeGrade = grades.contains(_dirGradeFilter) ? _dirGradeFilter : null;

            var totalLearners = 0;
            var totalFemale = 0;
            var totalMale = 0;
            for (final s in yearScopedSections) {
              final list = s.id == null ? const <Student>[] : (data.rosters[s.id!] ?? const <Student>[]);
              totalLearners += list.length;
              for (final st in list) {
                final sx = (st.sex ?? '').trim().toUpperCase();
                if (sx == 'F' || sx == 'FEMALE') {
                  totalFemale++;
                } else if (sx == 'M' || sx == 'MALE') {
                  totalMale++;
                }
              }
            }

            final filtered = [
              for (final s in yearScopedSections)
                if ((activeGrade == null || s.gradeLevel.trim() == activeGrade) &&
                    matchesSearch(_dirSearch, [
                      s.sectionName,
                      'Grade ${s.gradeLevel}',
                      s.schoolYear,
                      s.adviserName,
                      schoolById[s.schoolId],
                    ]))
                  s,
            ];

            final hasFilters = activeGrade != null ||
                _dirSearch.trim().isNotEmpty ||
                (years.length > 1 && activeYear != years.first);

            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                BentoGrid(
                  desktopColumns: 3,
                  tabletColumns: 3,
                  phoneColumns: 1,
                  children: [
                    BentoKpiTile(
                      eyebrow: 'Grade 1–3 sections',
                      value: '${yearScopedSections.length}',
                      subtitle: activeYear != null
                          ? 'In school year $activeYear'
                          : 'Across ${years.length} ${_plural(years.length, 'school year')}',
                      icon: Icons.class_outlined,
                    ),
                    BentoKpiTile(
                      eyebrow: 'Enrolled learners',
                      value: '$totalLearners',
                      subtitle: totalLearners == 0 ? 'No local learners synced yet' : '$totalFemale F · $totalMale M',
                      icon: Icons.groups_2_outlined,
                    ),
                    BentoKpiTile(
                      eyebrow: 'School year',
                      value: activeYear ?? 'All (${years.length})',
                      subtitle: grades.map((g) => 'Grade $g').join(' · '),
                      icon: Icons.calendar_month_outlined,
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                _DirectoryToolbarCard(
                  searchController: _dirSearchController,
                  searchText: _dirSearch,
                  onSearchChanged: (v) => setState(() => _dirSearch = v),
                  onClearSearch: () => setState(_clearDirSearch),
                  years: years,
                  activeYear: activeYear,
                  showAllYearsSelected: _dirYearFilter == _allYearsSentinel,
                  onYearSelected: (y) => setState(() => _dirYearFilter = y),
                  grades: grades,
                  activeGrade: activeGrade,
                  onGradeSelected: (g) => setState(() => _dirGradeFilter = g),
                  hasActiveFilters: hasFilters,
                  onResetFilters: () => setState(() {
                    _dirYearFilter = null;
                    _dirGradeFilter = null;
                    _clearDirSearch();
                  }),
                ),
                const SizedBox(height: 12),
                if (filtered.isEmpty)
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 32),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const EmptyNote('No Grade 1–3 sections match your filter.', icon: Icons.search_off_rounded),
                          if (hasFilters) ...[
                            const SizedBox(height: 12),
                            OutlinedButton.icon(
                              onPressed: () => setState(() {
                                _dirYearFilter = null;
                                _dirGradeFilter = null;
                                _clearDirSearch();
                              }),
                              icon: const Icon(Icons.filter_alt_off_outlined, size: 18),
                              label: const Text('Reset filters'),
                            ),
                          ],
                        ],
                      ),
                    ),
                  )
                else
                  _CrlaSectionDirectoryCard(
                    sections: filtered,
                    totalCount: yearScopedSections.length,
                    activeYear: activeYear,
                    rosters: data.rosters,
                    schoolNames: multiSchool ? schoolById : null,
                    onOpen: _pickSection,
                  ),
              ],
            );
          },
        ),
      ],
    );
  }

  Widget _buildSectionStage(Section section) {
    final adviser = section.adviserName?.trim();
    final hasAdviser = adviser != null && adviser.isNotEmpty;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _CrlaBanner(
          eyebrow: 'GRADE ${section.gradeLevel} · SY ${section.schoolYear}',
          title: section.sectionName,
          subtitle: hasAdviser ? 'Adviser: $adviser' : 'No adviser assigned',
          trailing: Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              OutlinedButton.icon(
                onPressed: () => _pickSection(null),
                icon: const Icon(Icons.grid_view_rounded, size: 18),
                label: const Text('All sections'),
              ),
              SizedBox(
                width: 290,
                child: SectionPicker(
                  value: _section,
                  reloadKey: _reload,
                  onChanged: _pickSection,
                  where: _isCrlaGrade,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        LoadView<_SectionCrlaData>(
          where: 'CrlaSection',
          reloadKey: '${section.id}-$_reload',
          loadingLabel: 'Loading CRLA assessments…',
          load: (vms) async {
            await vms.crla.loadForSection(section.id!, schoolYear: section.schoolYear);
            final assessments = List.of(vms.crla.assessments);
            await vms.crla.loadResultsForSection(section.id!, schoolYear: section.schoolYear);
            final results = List.of(vms.crla.results);
            final learners = await vms.student.localStudents(section.id!);
            return _SectionCrlaData(assessments: assessments, results: results, learners: learners);
          },
          builder: (context, data, _) {
            final theme = Theme.of(context);
            final colors = theme.colorScheme;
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

            final scopedAssessments = [
              for (final a in data.assessments)
                if ((_roundFilter == null || a.round == _roundFilter) &&
                    (_variantFilter == null || a.subjectVariant == _variantFilter))
                  a,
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

            var femaleCount = 0;
            var maleCount = 0;
            for (final st in sortedLearners) {
              final sx = (st.sex ?? '').trim().toUpperCase();
              if (sx == 'F' || sx == 'FEMALE') {
                femaleCount++;
              } else if (sx == 'M' || sx == 'MALE') {
                maleCount++;
              }
            }

            final assessedCount = orderedIds.where((id) => (byStudent[id]?.isNotEmpty ?? false)).length;
            final unassessedCount = (sortedLearners.length - assessedCount).clamp(0, sortedLearners.length);

            var atGradeCount = 0;
            var transitioningCount = 0;
            var developingCount = 0;
            var highEmergingCount = 0;
            var lowEmergingCount = 0;
            var profiledLearners = 0;

            for (final id in orderedIds) {
              final list = byStudent[id] ?? const <CrlaAssessment>[];
              final profiles = [
                for (final a in list)
                  if (profileOf(a) != null) profileOf(a)!,
              ];
              if (profiles.isEmpty) continue;
              profiledLearners++;
              final lower = profiles.map((p) => p.toLowerCase()).toList();
              if (lower.any((p) => p.contains('low emerging'))) {
                lowEmergingCount++;
              } else if (lower.any((p) => p.contains('high emerging'))) {
                highEmergingCount++;
              } else if (lower.any((p) => p.contains('developing'))) {
                developingCount++;
              } else if (lower.any((p) => p.contains('transitioning'))) {
                transitioningCount++;
              } else if (lower.any((p) => p.contains('grade level'))) {
                atGradeCount++;
              }
            }

            final visibleEntries = <_LearnerCrlaEntry>[];
            for (final id in orderedIds) {
              final st = learnerById[id];
              final name = st == null ? 'Learner #$id (not on this device)' : studentLabel(st);
              final attempts = byStudent[id] ?? const <CrlaAssessment>[];
              final hasAny = attempts.isNotEmpty;
              final hasEmerging = attempts.any((a) {
                final p = (profileOf(a) ?? '').toLowerCase();
                return p.contains('low emerging') || p.contains('high emerging');
              });

              final matchesCoverage = switch (_coverageFilter) {
                _CoverageFilter.all => true,
                _CoverageFilter.needsAssessment => !hasAny,
                _CoverageFilter.assessed => hasAny,
                _CoverageFilter.emerging => hasEmerging,
              };
              if (!matchesCoverage) continue;

              final matchesText = matchesSearch(_search, [
                if (st != null) ...[st.lastName, st.firstName, st.lrn],
                name,
              ]);
              if (!matchesText) continue;

              visibleEntries.add(_LearnerCrlaEntry(studentId: id, student: st, label: name, attempts: attempts));
            }

            final totalPages = visibleEntries.isEmpty ? 1 : (visibleEntries.length / _pageSize).ceil();
            final safePage = _page.clamp(0, totalPages - 1);
            final startIdx = safePage * _pageSize;
            final endIdx = (startIdx + _pageSize).clamp(0, visibleEntries.length);
            final pageItems = visibleEntries.isEmpty
                ? const <_LearnerCrlaEntry>[]
                : visibleEntries.sublist(startIdx, endIdx);

            final hasActiveFilters = _search.trim().isNotEmpty ||
                _roundFilter != null ||
                _variantFilter != null ||
                _coverageFilter != _CoverageFilter.all;
            final roundLabel = _roundFilter?.label ?? 'All rounds';

            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                BentoGrid(
                  desktopColumns: 3,
                  tabletColumns: 3,
                  phoneColumns: 1,
                  children: [
                    BentoKpiTile(
                      eyebrow: 'Section roster',
                      value: '${sortedLearners.length}',
                      subtitle: sortedLearners.isEmpty
                          ? 'No learners synced yet'
                          : '$femaleCount F · $maleCount M',
                      icon: Icons.groups_2_outlined,
                    ),
                    BentoKpiTile(
                      eyebrow: 'Assessed ($roundLabel)',
                      value: '$assessedCount / ${sortedLearners.length}',
                      subtitle: sortedLearners.isEmpty
                          ? 'Sync section roster first'
                          : unassessedCount == 0
                          ? '${scopedAssessments.length} ${_plural(scopedAssessments.length, 'attempt')} · All assessed'
                          : '$unassessedCount not yet assessed · ${scopedAssessments.length} ${_plural(scopedAssessments.length, 'attempt')}',
                      icon: Icons.fact_check_outlined,
                    ),
                    BentoKpiTile(
                      eyebrow: 'Reading profiles',
                      value: '$profiledLearners',
                      subtitle: profiledLearners == 0
                          ? 'Complete an attempt to see profiles'
                          : '$atGradeCount grade level · ${lowEmergingCount + highEmergingCount} emerging',
                      icon: Icons.auto_graph_rounded,
                      footer: profiledLearners == 0
                          ? null
                          : SegmentedBar(
                              height: 10,
                              slices: [
                                BarSlice(
                                  label: 'At Grade Level',
                                  value: atGradeCount.toDouble(),
                                  color: seriesColorFor(colors, 'reading at grade level'),
                                ),
                                BarSlice(
                                  label: 'Transitioning',
                                  value: transitioningCount.toDouble(),
                                  color: seriesColorFor(colors, 'transitioning'),
                                ),
                                BarSlice(
                                  label: 'Developing',
                                  value: developingCount.toDouble(),
                                  color: seriesColorFor(colors, 'developing'),
                                ),
                                BarSlice(
                                  label: 'High Emerging',
                                  value: highEmergingCount.toDouble(),
                                  color: seriesColorFor(colors, 'high emerging'),
                                ),
                                BarSlice(
                                  label: 'Low Emerging',
                                  value: lowEmergingCount.toDouble(),
                                  color: seriesColorFor(colors, 'low emerging'),
                                ),
                              ],
                            ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                _CrlaToolbarCard(
                  searchController: _searchController,
                  searchText: _search,
                  onSearchChanged: (v) => setState(() {
                    _search = v;
                    _page = 0;
                  }),
                  onClearSearch: () => setState(_clearSearch),
                  roundFilter: _roundFilter,
                  onRoundSelected: (r) => setState(() {
                    _roundFilter = r;
                    _page = 0;
                  }),
                  variantFilter: _variantFilter,
                  onVariantSelected: (v) => setState(() {
                    _variantFilter = v;
                    _page = 0;
                  }),
                  coverageFilter: _coverageFilter,
                  onCoverageSelected: (c) => setState(() {
                    _coverageFilter = c;
                    _page = 0;
                  }),
                  hasActiveFilters: hasActiveFilters,
                  onResetFilters: _resetSectionFilters,
                  onStartAttempt: sortedLearners.isEmpty ? null : () => _start(sortedLearners),
                ),
                if (data.assessments.isEmpty) ...[
                  const SizedBox(height: 12),
                  BentoCard(
                    surface: BentoSurface.subtle,
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                    child: Row(
                      children: [
                        const IconBadge(Icons.record_voice_over_outlined, size: 36),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('No CRLA attempts in this section yet.', style: theme.textTheme.titleSmall),
                              const SizedBox(height: 2),
                              Text(
                                'Pick a test chip on any learner below or click Start an attempt to begin.',
                                style: theme.textTheme.bodySmall?.copyWith(color: colors.onSurfaceVariant),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
                const SizedBox(height: 12),
                if (visibleEntries.isEmpty)
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 32),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          EmptyNote(
                            sortedLearners.isEmpty
                                ? 'No learners in this section on this device yet.'
                                : 'No learners match your current filters.',
                            icon: sortedLearners.isEmpty ? Icons.people_outline : Icons.search_off_rounded,
                          ),
                          if (hasActiveFilters) ...[
                            const SizedBox(height: 12),
                            OutlinedButton.icon(
                              onPressed: _resetSectionFilters,
                              icon: const Icon(Icons.filter_alt_off_outlined, size: 18),
                              label: const Text('Reset filters'),
                            ),
                          ],
                        ],
                      ),
                    ),
                  )
                else
                  _CrlaLearnersCard(
                    entries: pageItems,
                    filteredCount: visibleEntries.length,
                    totalLearners: orderedIds.length,
                    startIdx: startIdx,
                    endIdx: endIdx,
                    page: safePage,
                    totalPages: totalPages,
                    activeVariant: _variantFilter,
                    profileOf: profileOf,
                    onPageChanged: (p) => setState(() => _page = p),
                    onOpenAttempt: (a) {
                      if (a.id != null) _open(a.id!);
                    },
                    onAssessLearner: (st, variant) => _start(
                      sortedLearners,
                      initialStudent: st,
                      initialVariant: variant,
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

class _CrlaDirectoryData {
  final List<Section> sections;
  final List<School> schools;
  final Map<int, List<Student>> rosters;

  const _CrlaDirectoryData({
    required this.sections,
    required this.schools,
    required this.rosters,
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

  const _LearnerCrlaEntry({
    required this.studentId,
    required this.student,
    required this.label,
    required this.attempts,
  });
}

class _CrlaBanner extends StatelessWidget {
  final String eyebrow;
  final String title;
  final String subtitle;
  final Widget? trailing;

  const _CrlaBanner({
    required this.eyebrow,
    required this.title,
    required this.subtitle,
    this.trailing,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return BentoCard(
      surface: BentoSurface.subtle,
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
      child: LayoutBuilder(
        builder: (context, c) {
          final stackTrailing = trailing != null && c.maxWidth < 760;
          final headerRow = Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              const IconBadge(Icons.record_voice_over_outlined, size: 42),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      eyebrow.toUpperCase(),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: colors.primary,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.7,
                      ),
                    ),
                    Text(
                      title,
                      style: theme.textTheme.titleLarge,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      style: theme.textTheme.bodySmall?.copyWith(color: colors.onSurfaceVariant),
                    ),
                  ],
                ),
              ),
              if (trailing != null && !stackTrailing) ...[
                const SizedBox(width: 12),
                trailing!,
              ],
            ],
          );

          if (!stackTrailing) return headerRow;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [headerRow, const SizedBox(height: 12), trailing!],
          );
        },
      ),
    );
  }
}

class _DirectoryToolbarCard extends StatelessWidget {
  final TextEditingController searchController;
  final String searchText;
  final ValueChanged<String> onSearchChanged;
  final VoidCallback onClearSearch;
  final List<String> years;
  final String? activeYear;
  final bool showAllYearsSelected;
  final ValueChanged<String?> onYearSelected;
  final List<String> grades;
  final String? activeGrade;
  final ValueChanged<String?> onGradeSelected;
  final bool hasActiveFilters;
  final VoidCallback onResetFilters;

  const _DirectoryToolbarCard({
    required this.searchController,
    required this.searchText,
    required this.onSearchChanged,
    required this.onClearSearch,
    required this.years,
    required this.activeYear,
    required this.showAllYearsSelected,
    required this.onYearSelected,
    required this.grades,
    required this.activeGrade,
    required this.onGradeSelected,
    required this.hasActiveFilters,
    required this.onResetFilters,
  });

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final showYearChips = years.length > 1;
    final showGradeChips = grades.length > 1;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: colors.surfaceContainerLowest,
        borderRadius: BorderRadius.circular(BasaRadius.large),
        border: Border.all(color: colors.outlineVariant.withValues(alpha: 0.75)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          LayoutBuilder(
            builder: (context, c) {
              final narrow = c.maxWidth < 640;
              final field = TextField(
                controller: searchController,
                decoration: InputDecoration(
                  prefixIcon: const Icon(Icons.search_rounded, size: 18),
                  labelText: 'Search section or adviser',
                  suffixIcon: searchText.isEmpty
                      ? null
                      : IconButton(
                          tooltip: 'Clear search',
                          icon: const Icon(Icons.close_rounded, size: 18),
                          onPressed: onClearSearch,
                        ),
                ),
                onChanged: onSearchChanged,
              );

              final yearChips = _yearChips();

              if (narrow) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    field,
                    if (showYearChips) ...[const SizedBox(height: 10), yearChips],
                  ],
                );
              }

              return Row(
                children: [
                  SizedBox(width: 320, child: field),
                  if (showYearChips) ...[
                    const SizedBox(width: 12),
                    Expanded(
                      child: Align(alignment: Alignment.centerRight, child: yearChips),
                    ),
                  ] else
                    const Spacer(),
                  if (hasActiveFilters) ...[
                    const SizedBox(width: 8),
                    TextButton.icon(
                      onPressed: onResetFilters,
                      icon: const Icon(Icons.filter_alt_off_outlined, size: 18),
                      label: const Text('Reset'),
                    ),
                  ],
                ],
              );
            },
          ),
          if (showGradeChips) ...[
            const SizedBox(height: 10),
            Divider(height: 1, color: colors.outlineVariant.withValues(alpha: 0.45)),
            const SizedBox(height: 10),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                ChoiceChip(
                  label: const Text('All grades'),
                  selected: activeGrade == null,
                  visualDensity: VisualDensity.compact,
                  onSelected: (_) => onGradeSelected(null),
                ),
                for (final g in grades)
                  ChoiceChip(
                    label: Text('Grade $g'),
                    selected: activeGrade == g,
                    visualDensity: VisualDensity.compact,
                    onSelected: (_) => onGradeSelected(activeGrade == g ? null : g),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _yearChips() => Wrap(
    spacing: 6,
    runSpacing: 6,
    children: [
      for (final y in years)
        ChoiceChip(
          label: Text('SY $y'),
          selected: !showAllYearsSelected && activeYear == y,
          visualDensity: VisualDensity.compact,
          onSelected: (_) => onYearSelected(y),
        ),
      ChoiceChip(
        label: const Text('All years'),
        selected: showAllYearsSelected,
        visualDensity: VisualDensity.compact,
        onSelected: (_) => onYearSelected(_CrlaSectionScreenState._allYearsSentinel),
      ),
    ],
  );
}

class _CrlaSectionDirectoryCard extends StatelessWidget {
  final List<Section> sections;
  final int totalCount;
  final String? activeYear;
  final Map<int, List<Student>> rosters;
  final Map<int, String>? schoolNames;
  final ValueChanged<Section> onOpen;

  const _CrlaSectionDirectoryCard({
    required this.sections,
    required this.totalCount,
    required this.activeYear,
    required this.rosters,
    required this.schoolNames,
    required this.onOpen,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final headerStyle = theme.textTheme.labelSmall?.copyWith(
      color: colors.onSurfaceVariant,
      fontWeight: FontWeight.w700,
      letterSpacing: 0.6,
    );
    final showing = sections.length == totalCount
        ? '$totalCount ${_plural(totalCount, 'section')}'
        : '${sections.length} of $totalCount';
    final title = activeYear == null ? 'Grade 1–3 Sections (All years)' : 'Grade 1–3 Sections · SY $activeYear';

    return Container(
      decoration: BoxDecoration(
        color: colors.surfaceContainerLow,
        borderRadius: BorderRadius.circular(BasaRadius.large),
        border: Border.all(color: colors.outlineVariant.withValues(alpha: 0.7)),
      ),
      clipBehavior: Clip.antiAlias,
      child: LayoutBuilder(
        builder: (context, c) {
          final wide = c.maxWidth >= 700;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                color: colors.surfaceContainerLowest,
                padding: const EdgeInsets.fromLTRB(18, 14, 16, 12),
                child: Row(
                  children: [
                    const IconBadge(Icons.class_outlined, size: 32),
                    const SizedBox(width: 10),
                    Expanded(child: Text(title, style: theme.textTheme.titleMedium)),
                    StatusChip(showing),
                  ],
                ),
              ),
              Divider(height: 1, color: colors.outlineVariant.withValues(alpha: 0.65)),
              if (wide) ...[
                Padding(
                  padding: const EdgeInsets.fromLTRB(18, 9, 18, 9),
                  child: Row(
                    children: [
                      const SizedBox(width: 48),
                      Expanded(flex: 3, child: Text('SECTION', style: headerStyle)),
                      Expanded(flex: 3, child: Text('ADVISER', style: headerStyle)),
                      SizedBox(width: 110, child: Text('LEARNERS', textAlign: TextAlign.right, style: headerStyle)),
                      const SizedBox(width: 96),
                    ],
                  ),
                ),
                Divider(height: 1, color: colors.outlineVariant.withValues(alpha: 0.45)),
              ],
              for (var i = 0; i < sections.length; i++) ...[
                if (i > 0) Divider(height: 1, color: colors.outlineVariant.withValues(alpha: 0.35)),
                _CrlaDirectoryRow(
                  section: sections[i],
                  learnerCount: sections[i].id == null ? 0 : (rosters[sections[i].id!]?.length ?? 0),
                  schoolName: schoolNames?[sections[i].schoolId],
                  wide: wide,
                  onTap: () => onOpen(sections[i]),
                ),
              ],
            ],
          );
        },
      ),
    );
  }
}

class _CrlaDirectoryRow extends StatelessWidget {
  final Section section;
  final int learnerCount;
  final String? schoolName;
  final bool wide;
  final VoidCallback onTap;

  const _CrlaDirectoryRow({
    required this.section,
    required this.learnerCount,
    required this.schoolName,
    required this.wide,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final adviser = section.adviserName?.trim();
    final hasAdviser = adviser != null && adviser.isNotEmpty;
    final subtitle = [
      'Grade ${section.gradeLevel}',
      'SY ${section.schoolYear}',
      if (schoolName != null && schoolName!.trim().isNotEmpty) schoolName!.trim(),
    ].join(' · ');

    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
        child: wide
            ? Row(
                children: [
                  LetterBadge('G${section.gradeLevel}', size: 36),
                  const SizedBox(width: 12),
                  Expanded(
                    flex: 3,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          section.sectionName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          subtitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall?.copyWith(color: colors.onSurfaceVariant),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    flex: 3,
                    child: Text(
                      hasAdviser ? adviser : 'No adviser assigned',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: hasAdviser
                          ? theme.textTheme.bodyMedium
                          : theme.textTheme.bodySmall?.copyWith(
                              color: colors.onSurfaceVariant.withValues(alpha: 0.75),
                              fontStyle: FontStyle.italic,
                            ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  SizedBox(
                    width: 110,
                    child: Text(
                      '$learnerCount ${_plural(learnerCount, 'learner')}',
                      textAlign: TextAlign.right,
                      style: theme.textTheme.titleSmall?.copyWith(
                        color: learnerCount == 0 ? colors.onSurfaceVariant : colors.onSurface,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  SizedBox(
                    width: 84,
                    child: Align(
                      alignment: Alignment.centerRight,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            'Open',
                            style: theme.textTheme.labelMedium?.copyWith(
                              color: colors.primary,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(width: 2),
                          Icon(Icons.chevron_right_rounded, size: 18, color: colors.primary),
                        ],
                      ),
                    ),
                  ),
                ],
              )
            : Row(
                children: [
                  LetterBadge('G${section.gradeLevel}', size: 36),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          section.sectionName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '$subtitle · $learnerCount ${_plural(learnerCount, 'learner')}',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall?.copyWith(color: colors.onSurfaceVariant),
                        ),
                      ],
                    ),
                  ),
                  Icon(Icons.chevron_right_rounded, color: colors.primary),
                ],
              ),
      ),
    );
  }
}

class _CrlaToolbarCard extends StatelessWidget {
  final TextEditingController searchController;
  final String searchText;
  final ValueChanged<String> onSearchChanged;
  final VoidCallback onClearSearch;
  final CrlaRound? roundFilter;
  final ValueChanged<CrlaRound?> onRoundSelected;
  final String? variantFilter;
  final ValueChanged<String?> onVariantSelected;
  final _CoverageFilter coverageFilter;
  final ValueChanged<_CoverageFilter> onCoverageSelected;
  final bool hasActiveFilters;
  final VoidCallback onResetFilters;
  final VoidCallback? onStartAttempt;

  const _CrlaToolbarCard({
    required this.searchController,
    required this.searchText,
    required this.onSearchChanged,
    required this.onClearSearch,
    required this.roundFilter,
    required this.onRoundSelected,
    required this.variantFilter,
    required this.onVariantSelected,
    required this.coverageFilter,
    required this.onCoverageSelected,
    required this.hasActiveFilters,
    required this.onResetFilters,
    required this.onStartAttempt,
  });

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: colors.surfaceContainerLowest,
        borderRadius: BorderRadius.circular(BasaRadius.large),
        border: Border.all(color: colors.outlineVariant.withValues(alpha: 0.75)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          LayoutBuilder(
            builder: (context, c) {
              final narrow = c.maxWidth < 580;
              final field = TextField(
                controller: searchController,
                decoration: InputDecoration(
                  prefixIcon: const Icon(Icons.search_rounded, size: 18),
                  labelText: 'Search learner or LRN',
                  suffixIcon: searchText.isEmpty
                      ? null
                      : IconButton(
                          tooltip: 'Clear search',
                          icon: const Icon(Icons.close_rounded, size: 18),
                          onPressed: onClearSearch,
                        ),
                ),
                onChanged: onSearchChanged,
              );
              final startBtn = FilledButton.icon(
                onPressed: onStartAttempt,
                icon: const Icon(Icons.play_arrow_rounded),
                label: const Text('Start an attempt'),
              );

              if (narrow) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [field, const SizedBox(height: 10), startBtn],
                );
              }

              return Row(
                children: [
                  Expanded(child: field),
                  if (hasActiveFilters) ...[
                    const SizedBox(width: 8),
                    TextButton.icon(
                      onPressed: onResetFilters,
                      icon: const Icon(Icons.filter_alt_off_outlined, size: 18),
                      label: const Text('Reset'),
                    ),
                  ],
                  const SizedBox(width: 10),
                  startBtn,
                ],
              );
            },
          ),
          const SizedBox(height: 10),
          Divider(height: 1, color: colors.outlineVariant.withValues(alpha: 0.45)),
          const SizedBox(height: 10),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              ChoiceChip(
                label: const Text('All rounds'),
                selected: roundFilter == null,
                visualDensity: VisualDensity.compact,
                onSelected: (_) => onRoundSelected(null),
              ),
              for (final r in CrlaRound.values)
                ChoiceChip(
                  label: Text(r.label),
                  selected: roundFilter == r,
                  visualDensity: VisualDensity.compact,
                  onSelected: (_) => onRoundSelected(roundFilter == r ? null : r),
                ),
              const SizedBox(width: 6),
              ChoiceChip(
                label: const Text('All tests'),
                selected: variantFilter == null,
                visualDensity: VisualDensity.compact,
                onSelected: (_) => onVariantSelected(null),
              ),
              for (final v in crlaSubjectVariants)
                ChoiceChip(
                  label: Text(crlaVariantLabel(v)),
                  selected: variantFilter == v,
                  visualDensity: VisualDensity.compact,
                  onSelected: (_) => onVariantSelected(variantFilter == v ? null : v),
                ),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final f in _CoverageFilter.values)
                ChoiceChip(
                  label: Text(f.label),
                  selected: coverageFilter == f,
                  visualDensity: VisualDensity.compact,
                  onSelected: (_) => onCoverageSelected(f),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _CrlaLearnersCard extends StatelessWidget {
  final List<_LearnerCrlaEntry> entries;
  final int filteredCount;
  final int totalLearners;
  final int startIdx;
  final int endIdx;
  final int page;
  final int totalPages;
  final String? activeVariant;
  final String? Function(CrlaAssessment a) profileOf;
  final ValueChanged<int> onPageChanged;
  final ValueChanged<CrlaAssessment> onOpenAttempt;
  final void Function(Student? student, String variant) onAssessLearner;

  const _CrlaLearnersCard({
    required this.entries,
    required this.filteredCount,
    required this.totalLearners,
    required this.startIdx,
    required this.endIdx,
    required this.page,
    required this.totalPages,
    required this.activeVariant,
    required this.profileOf,
    required this.onPageChanged,
    required this.onOpenAttempt,
    required this.onAssessLearner,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final headerStyle = theme.textTheme.labelSmall?.copyWith(
      color: colors.onSurfaceVariant,
      fontWeight: FontWeight.w700,
      letterSpacing: 0.6,
    );
    final showing = filteredCount == totalLearners
        ? '$totalLearners ${_plural(totalLearners, 'learner')}'
        : '$filteredCount of $totalLearners';
    final variants = activeVariant == null ? crlaSubjectVariants : [activeVariant!];

    return Container(
      decoration: BoxDecoration(
        color: colors.surfaceContainerLow,
        borderRadius: BorderRadius.circular(BasaRadius.large),
        border: Border.all(color: colors.outlineVariant.withValues(alpha: 0.7)),
      ),
      clipBehavior: Clip.antiAlias,
      child: LayoutBuilder(
        builder: (context, c) {
          final wide = c.maxWidth >= 860;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                color: colors.surfaceContainerLowest,
                padding: const EdgeInsets.fromLTRB(18, 14, 16, 12),
                child: Row(
                  children: [
                    const IconBadge(Icons.fact_check_outlined, size: 32),
                    const SizedBox(width: 10),
                    Expanded(child: Text('Learners & Attempts', style: theme.textTheme.titleMedium)),
                    StatusChip(showing),
                  ],
                ),
              ),
              Divider(height: 1, color: colors.outlineVariant.withValues(alpha: 0.65)),
              if (wide) ...[
                Padding(
                  padding: const EdgeInsets.fromLTRB(18, 9, 16, 9),
                  child: Row(
                    children: [
                      const SizedBox(width: 48),
                      Expanded(flex: 3, child: Text('LEARNER', style: headerStyle)),
                      for (final v in variants) ...[
                        const SizedBox(width: 10),
                        Expanded(
                          flex: activeVariant == null ? 2 : 5,
                          child: Text(crlaVariantLabel(v).toUpperCase(), style: headerStyle),
                        ),
                      ],
                      const SizedBox(width: 8),
                      SizedBox(width: 92, child: Text('ACTION', textAlign: TextAlign.right, style: headerStyle)),
                    ],
                  ),
                ),
                Divider(height: 1, color: colors.outlineVariant.withValues(alpha: 0.45)),
              ],
              for (var i = 0; i < entries.length; i++) ...[
                if (i > 0) Divider(height: 1, color: colors.outlineVariant.withValues(alpha: 0.35)),
                _LearnerCrlaRow(
                  entry: entries[i],
                  wide: wide,
                  variants: variants,
                  activeVariant: activeVariant,
                  profileOf: profileOf,
                  onOpenAttempt: onOpenAttempt,
                  onAssessLearner: onAssessLearner,
                ),
              ],
              if (totalPages > 1) ...[
                Divider(height: 1, color: colors.outlineVariant.withValues(alpha: 0.65)),
                Container(
                  color: colors.surfaceContainerLowest,
                  padding: const EdgeInsets.fromLTRB(18, 12, 16, 12),
                  child: Wrap(
                    spacing: 12,
                    runSpacing: 8,
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        'Showing ${startIdx + 1}–$endIdx of $filteredCount learners · Page ${page + 1} of $totalPages',
                        style: theme.textTheme.labelMedium?.copyWith(color: colors.onSurfaceVariant),
                      ),
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          OutlinedButton.icon(
                            onPressed: page > 0 ? () => onPageChanged(page - 1) : null,
                            icon: const Icon(Icons.chevron_left_rounded, size: 18),
                            label: const Text('Prev'),
                          ),
                          const SizedBox(width: 8),
                          OutlinedButton.icon(
                            onPressed: page + 1 < totalPages ? () => onPageChanged(page + 1) : null,
                            icon: const Icon(Icons.chevron_right_rounded, size: 18),
                            label: const Text('Next'),
                          ),
                        ],
                      ),
                    ],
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

class _LearnerCrlaRow extends StatelessWidget {
  final _LearnerCrlaEntry entry;
  final bool wide;
  final List<String> variants;
  final String? activeVariant;
  final String? Function(CrlaAssessment a) profileOf;
  final ValueChanged<CrlaAssessment> onOpenAttempt;
  final void Function(Student? student, String variant) onAssessLearner;

  const _LearnerCrlaRow({
    required this.entry,
    required this.wide,
    required this.variants,
    required this.activeVariant,
    required this.profileOf,
    required this.onOpenAttempt,
    required this.onAssessLearner,
  });

  Widget _variantSlot(BuildContext context, String variant) {
    final theme = Theme.of(context);
    final st = entry.student;
    final matches = entry.attempts.where((a) => a.subjectVariant == variant).toList();
    if (matches.isEmpty) {
      if (st == null) return StatusChip('${_variantShortLabel(variant)}: None', shrink: true);
      return Align(
        alignment: Alignment.centerLeft,
        child: OutlinedButton.icon(
          onPressed: () => onAssessLearner(st, variant),
          style: OutlinedButton.styleFrom(
            minimumSize: const Size(0, 32),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            visualDensity: VisualDensity.compact,
          ),
          icon: const Icon(Icons.add_rounded, size: 15),
          label: Text(_variantShortLabel(variant), style: theme.textTheme.labelSmall),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 0; i < matches.length; i++) ...[
          if (i > 0) const SizedBox(height: 6),
          _AttemptTile(
            assessment: matches[i],
            profile: profileOf(matches[i]),
            showVariantPrefix: false,
            onTap: () => onOpenAttempt(matches[i]),
          ),
        ],
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final st = entry.student;
    final name = st == null
        ? entry.label
        : [st.lastName, st.firstName].where((p) => p.isNotEmpty).join(', ');
    final lrn = st?.lrn ?? '';

    final assessBtn = st == null
        ? const SizedBox.shrink()
        : TextButton.icon(
            onPressed: () => onAssessLearner(st, activeVariant ?? 'mt'),
            icon: const Icon(Icons.add_circle_outline_rounded, size: 18),
            label: const Text('Assess'),
          );

    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 12, 16, 12),
      child: wide
          ? Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                LetterBadge(initialOf(name), size: 36),
                const SizedBox(width: 12),
                Expanded(
                  flex: 3,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
                      ),
                      if (lrn.isNotEmpty) ...[
                        const SizedBox(height: 2),
                        Text(
                          'LRN $lrn',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall?.copyWith(color: colors.onSurfaceVariant),
                        ),
                      ],
                    ],
                  ),
                ),
                for (final v in variants) ...[
                  const SizedBox(width: 10),
                  Expanded(
                    flex: activeVariant == null ? 2 : 5,
                    child: _variantSlot(context, v),
                  ),
                ],
                const SizedBox(width: 8),
                SizedBox(
                  width: 92,
                  child: Align(alignment: Alignment.centerRight, child: assessBtn),
                ),
              ],
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    LetterBadge(initialOf(name), size: 36),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
                          ),
                          if (lrn.isNotEmpty)
                            Text(
                              'LRN $lrn',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.bodySmall?.copyWith(color: colors.onSurfaceVariant),
                            ),
                        ],
                      ),
                    ),
                    assessBtn,
                  ],
                ),
                const SizedBox(height: 10),
                for (final v in variants) ...[
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          crlaVariantLabel(v).toUpperCase(),
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: colors.onSurfaceVariant,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 0.6,
                          ),
                        ),
                        const SizedBox(height: 4),
                        _variantSlot(context, v),
                      ],
                    ),
                  ),
                ],
              ],
            ),
    );
  }
}

class _AttemptTile extends StatelessWidget {
  final CrlaAssessment assessment;
  final String? profile;
  final bool showVariantPrefix;
  final VoidCallback onTap;

  const _AttemptTile({
    required this.assessment,
    required this.profile,
    required this.showVariantPrefix,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final hasProfile = profile != null && profile!.trim().isNotEmpty;
    final accent = hasProfile ? seriesColorFor(colors, profile!) : colors.onSurfaceVariant;
    final bg = hasProfile ? accent.withValues(alpha: 0.11) : colors.surfaceContainerHigh;
    final border = hasProfile ? accent.withValues(alpha: 0.36) : colors.outlineVariant.withValues(alpha: 0.7);
    final header = showVariantPrefix
        ? '${assessment.round.label} · ${_variantShortLabel(assessment.subjectVariant)} (${assessment.language})'
        : '${assessment.round.label} · ${assessment.language}';

    return Material(
      color: bg,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(BasaRadius.small),
        side: BorderSide(color: border),
      ),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(BasaRadius.small),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      header,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: colors.onSurfaceVariant,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      hasProfile ? profile! : 'No profile yet',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.labelMedium?.copyWith(
                        color: accent,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 4),
              Icon(Icons.chevron_right_rounded, size: 16, color: colors.onSurfaceVariant),
            ],
          ),
        ),
      ),
    );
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

int _gradeNum(String g) => int.tryParse(g.trim()) ?? 999;

String _plural(int count, String singular) => count == 1 ? singular : '${singular}s';
