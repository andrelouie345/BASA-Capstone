// lib/ui/learners/learners_screen.dart
// Learners and section roster (docs/handoff/screens/admin.md & common.md):
// - Standardized top header with school hierarchy & compact School year picker.
// - Browsable Section Directory grid (eliminating the blank cold-start void)
//   plus instant section switcher dropdown.
// - 4 equal-height Bento KPI cards, search, sex filter, SF1/name/LRN sort,
//   clean pagination, structured Learner Profile modal, and Excel-only (.xlsx)
//   table export via TableExportViewModel.xlsx (keeping 12-digit LRNs as text).
import 'package:flutter/material.dart';

import '../../core/models/export_table.dart';
import '../../core/models/school.dart';
import '../../core/models/section.dart';
import '../../core/models/student.dart';
import '../common/pickers.dart';
import '../common/screen_kit.dart';
import '../common/signed_in_user.dart';
import '../dashboard/dashboard_bento.dart';
import '../theme/basa_theme.dart';

enum _SexFilter {
  all('All'),
  female('Female'),
  male('Male');

  final String label;
  const _SexFilter(this.label);
}

enum _LearnerSort {
  nameAz('Name (A–Z)'),
  sf1Sex('SF1 (M / F)'),
  lrn('LRN');

  final String label;
  const _LearnerSort(this.label);
}

class LearnersScreen extends StatefulWidget {
  /// Opens a learner's page in the admin build (Learner history); null in the tutor build.
  final void Function(BuildContext context, Student student)? onOpenLearner;
  const LearnersScreen({super.key, this.onOpenLearner});

  @override
  State<LearnersScreen> createState() => _LearnersScreenState();
}

class _LearnersScreenState extends State<LearnersScreen> {
  static const int _pageSize = 12;

  String? _year;
  int? _superadminSchoolId;
  int? _selectedSectionId;
  String? _gradeFilter; // null = All grades in directory view
  String _search = '';
  _SexFilter _sexFilter = _SexFilter.all;
  _LearnerSort _sort = _LearnerSort.nameAz;
  int _page = 0;
  int _reload = 0;
  bool _exporting = false;

  final TextEditingController _searchController = TextEditingController();

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  void _clearSearch() {
    _searchController.clear();
    _search = '';
  }

  Future<void> _exportExcel({
    required Section section,
    required String? schoolName,
    required List<Student> rowsToExport,
  }) async {
    if (_exporting) return;
    final tableExport = vmsOf(context).tableExport;
    final filters = <String>[
      'Grade ${section.gradeLevel}, ${section.sectionName}',
      if (_sexFilter != _SexFilter.all) 'Sex: ${_sexFilter.label}',
      if (_search.trim().isNotEmpty) 'Search: ${_search.trim()}',
      'Sort: ${_sort.label}',
    ];

    final table = ExportTable(
      'Learners - Grade ${section.gradeLevel} ${section.sectionName}',
      school: schoolName,
      schoolYear: section.schoolYear,
      filters: filters,
      columns: const [
        ExportColumn('LRN'),
        ExportColumn('Last Name'),
        ExportColumn('First Name'),
        ExportColumn('Middle Name'),
        ExportColumn('Sex'),
        ExportColumn('Birth Date'),
        ExportColumn('Mother Tongue'),
        ExportColumn('Learning Modality'),
        ExportColumn('Guardian'),
        ExportColumn('Contact Number'),
        ExportColumn('Address'),
        ExportColumn('Remarks'),
      ],
      rows: [
        for (final s in rowsToExport)
          [
            s.lrn,
            s.lastName,
            s.firstName,
            s.middleName,
            _normalizedSexLabel(s.sex),
            s.birthDate,
            s.motherTongue,
            s.learningModality,
            _guardianSummary(s),
            s.contactNumber,
            _addressSummary(s),
            s.remarks,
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
      where: 'LearnersScreen.exportExcel',
    );
    if (!mounted) return;
    setState(() => _exporting = false);
    if (path != null) await showSaved(context, path);
  }

  @override
  Widget build(BuildContext context) {
    final me = vmsOf(context).auth.currentUser;
    final admin = me != null && isAdminOrCoordinator(me);
    final superadmin = me != null && isSuperadmin(me);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Learners'),
        actions: [
          IconButton(
            tooltip: 'Refresh learners',
            icon: const Icon(Icons.refresh_rounded),
            onPressed: () => setState(() => _reload++),
          ),
        ],
      ),
      body: PageBody(
        maxWidth: 1220,
        children: [
          _LearnersTopHeader(
            userName: me?.fullName,
            roleSubtitle: admin ? 'Class Rosters & Learner Profiles' : 'Assigned Section Rosters',
            year: _year,
            onYearChanged: (y) => setState(() {
              _year = y;
              _selectedSectionId = null;
              _gradeFilter = null;
              _page = 0;
              _clearSearch();
            }),
          ),
          LoadView<_LearnersDeviceData>(
            where: 'LearnersScreen',
            reloadKey: '$_year-$_reload',
            loadingLabel: 'Loading sections and learner rosters…',
            load: (vms) async {
              final allSections = await vms.section.localSections();
              List<School> schools = const [];
              try {
                schools = await vms.school.localSchools();
              } catch (_) {}

              final years = allSections.map((s) => s.schoolYear).toSet().toList()
                ..sort((a, b) => b.compareTo(a));
              final activeYear = (_year != null && (years.isEmpty || years.contains(_year)))
                  ? _year
                  : (years.isEmpty ? null : years.first);

              final yearSections = [
                for (final s in allSections)
                  if (activeYear == null || s.schoolYear == activeYear) s,
              ]..sort(_compareSections);

              final rosters = <int, List<Student>>{};
              for (final s in yearSections) {
                if (s.id != null) {
                  rosters[s.id!] = await vms.student.localStudents(s.id!);
                }
              }

              return _LearnersDeviceData(
                allSections: allSections,
                yearSections: yearSections,
                rostersBySectionId: rosters,
                schools: schools,
                activeYear: activeYear,
              );
            },
            builder: (context, data, _) {
              if (data.allSections.isEmpty) {
                return const EmptyNote(
                  'No sections on this device yet. Download the latest data first.',
                  icon: Icons.cloud_download_outlined,
                );
              }

              final schoolById = {
                for (final s in data.schools)
                  if (s.id != null) s.id!: s,
              };
              final multiSchool = data.yearSections.map((s) => s.schoolId).toSet().length > 1;
              final multiSchoolNames = multiSchool
                  ? {for (final e in schoolById.entries) e.key: e.value.schoolName}
                  : null;

              // Scope sections for superadmin when a specific school filter is chosen.
              final scopedSections = [
                for (final s in data.yearSections)
                  if (!superadmin || _superadminSchoolId == null || s.schoolId == _superadminSchoolId) s,
              ];

              final activeSchoolId = me?.schoolId ??
                  _superadminSchoolId ??
                  (scopedSections.map((s) => s.schoolId).toSet().length == 1
                      ? scopedSections.first.schoolId
                      : null);
              final activeSchool = activeSchoolId == null ? null : schoolById[activeSchoolId];

              final selectedSection = _selectedSectionId == null
                  ? null
                  : scopedSections.where((s) => s.id == _selectedSectionId).firstOrNull;

              final hierarchy = activeSchool != null
                  ? schoolHierarchyPath(activeSchool)
                  : '${data.schools.length} ${data.schools.length == 1 ? 'school' : 'schools'} on this device';
              final bannerTitle = activeSchool?.schoolName ?? 'Regional Learner Rosters';
              final yearText = data.activeYear ?? _year ?? '';
              // Compact inline summary replaces the old 4-card KPI strip (this is a working
              // directory, not an analytics dashboard).
              final summaryStudents = selectedSection != null
                  ? (data.rostersBySectionId[selectedSection.id!] ?? const <Student>[])
                  : [
                      for (final s in scopedSections)
                        if (s.id != null) ...?data.rostersBySectionId[s.id!],
                    ];
              final summaryFemale = summaryStudents.where((s) => _isSex(s.sex, 'F')).length;
              final summaryMale = summaryStudents.where((s) => _isSex(s.sex, 'M')).length;
              final learnersText =
                  '${summaryStudents.length} ${summaryStudents.length == 1 ? 'learner' : 'learners'}'
                  ' ($summaryFemale F / $summaryMale M)';
              final bannerSubtitle = selectedSection != null
                  ? 'Grade ${selectedSection.gradeLevel} · ${selectedSection.sectionName} · $learnersText'
                        '${yearText.isEmpty ? '' : ' · $yearText'}'
                  : '$learnersText · ${scopedSections.length} '
                        '${scopedSections.length == 1 ? 'section' : 'sections'}'
                        '${yearText.isEmpty ? '' : ' · $yearText'}';

              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _LearnersIdentityBanner(
                    key: const ValueKey<String>('learners-banner'),
                    title: bannerTitle,
                    hierarchy: hierarchy,
                    subtitle: bannerSubtitle,
                    trailing: superadmin && data.schools.length > 1
                        ? SizedBox(
                            width: 250,
                            child: DropdownButtonFormField<int?>(
                              key: ValueKey<int?>(_superadminSchoolId),
                              initialValue: _superadminSchoolId,
                              isExpanded: true,
                              decoration: const InputDecoration(
                                labelText: 'School scope',
                                prefixIcon: Icon(Icons.account_balance_outlined, size: 18),
                              ),
                              items: [
                                const DropdownMenuItem<int?>(
                                  value: null,
                                  child: Text('All schools', overflow: TextOverflow.ellipsis),
                                ),
                                for (final s in data.schools)
                                  DropdownMenuItem<int?>(
                                    value: s.id,
                                    child: Text(s.schoolName, overflow: TextOverflow.ellipsis),
                                  ),
                              ],
                              onChanged: (id) => setState(() {
                                _superadminSchoolId = id;
                                _selectedSectionId = null;
                                _gradeFilter = null;
                                _page = 0;
                              }),
                            ),
                          )
                        : null,
                  ),
                  const SizedBox(height: 12),
                  if (selectedSection == null)
                    _buildDirectoryView(
                      context,
                      sections: scopedSections,
                      rosters: data.rostersBySectionId,
                      multiSchoolNames: multiSchoolNames,
                    )
                  else
                    _buildSectionRosterView(
                      context,
                      section: selectedSection,
                      allSectionsInScope: scopedSections,
                      students: data.rostersBySectionId[selectedSection.id!] ?? const [],
                      schoolName: schoolById[selectedSection.schoolId]?.schoolName,
                      multiSchoolNames: multiSchoolNames,
                    ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }

  // ---- Directory View (when no section is selected yet) ----

  Widget _buildDirectoryView(
    BuildContext context, {
    required List<Section> sections,
    required Map<int, List<Student>> rosters,
    required Map<int, String>? multiSchoolNames,
  }) {
    final grades = sections.map((s) => s.gradeLevel).toSet().toList()
      ..sort((a, b) => (_gradeNum(a)).compareTo(_gradeNum(b)));

    final activeGrade = grades.contains(_gradeFilter) ? _gradeFilter : null;
    final filteredSections = [
      for (final s in sections)
        if ((activeGrade == null || s.gradeLevel == activeGrade) &&
            matchesSearch(_search, [
              s.sectionName,
              'Grade ${s.gradeLevel}',
              s.gradeLevel,
              s.adviserName,
              multiSchoolNames?[s.schoolId],
            ]))
          s,
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Search + grade filter (the rows below are the section picker, so no extra dropdown here).
        _LearnersToolbarCard(
          topRow: Wrap(
            spacing: 10,
            runSpacing: 10,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              SizedBox(
                width: 320,
                child: TextField(
                  controller: _searchController,
                  decoration: InputDecoration(
                    prefixIcon: const Icon(Icons.search_rounded, size: 18),
                    labelText: 'Search section or adviser',
                    suffixIcon: _search.isEmpty
                        ? null
                        : IconButton(
                            tooltip: 'Clear search',
                            icon: const Icon(Icons.close_rounded, size: 18),
                            onPressed: () => setState(_clearSearch),
                          ),
                  ),
                  onChanged: (v) => setState(() => _search = v),
                ),
              ),
            ],
          ),
          bottomRow: grades.length > 1
              ? Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    ChoiceChip(
                      label: Text('All grades (${sections.length})'),
                      selected: activeGrade == null,
                      visualDensity: VisualDensity.compact,
                      onSelected: (_) => setState(() => _gradeFilter = null),
                    ),
                    for (final g in grades)
                      ChoiceChip(
                        key: ValueKey<String>('grade-chip-$g'),
                        label: Text('Grade $g'),
                        selected: activeGrade == g,
                        visualDensity: VisualDensity.compact,
                        onSelected: (_) => setState(() => _gradeFilter = activeGrade == g ? null : g),
                      ),
                  ],
                )
              : null,
        ),
        const SizedBox(height: 14),

        if (filteredSections.isEmpty)
          const EmptyNote('No sections match your filter.', icon: Icons.search_off_rounded)
        else
          _SectionDirectoryList(
            sections: filteredSections,
            totalSections: sections.length,
            rosters: rosters,
            multiSchoolNames: multiSchoolNames,
            onOpen: (s) => setState(() {
              _selectedSectionId = s.id;
              _page = 0;
              _clearSearch();
            }),
          ),
      ],
    );
  }

  // ---- Selected Section Roster View ----

  Widget _buildSectionRosterView(
    BuildContext context, {
    required Section section,
    required List<Section> allSectionsInScope,
    required List<Student> students,
    required String? schoolName,
    required Map<int, String>? multiSchoolNames,
  }) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    final femaleCount = students.where((s) => _isSex(s.sex, 'F')).length;
    final maleCount = students.where((s) => _isSex(s.sex, 'M')).length;

    final filtered = [
      for (final s in students)
        if (_matchesSexFilter(s, _sexFilter) &&
            matchesSearch(_search, [
              s.lastName,
              s.firstName,
              s.middleName,
              '${s.lastName}, ${s.firstName}',
              s.lrn,
              s.motherTongue,
              s.guardianName,
              s.barangay,
              s.municipality,
            ]))
          s,
    ]..sort((a, b) => _compareStudents(a, b, _sort));

    final totalPages = filtered.isEmpty ? 1 : ((filtered.length - 1) ~/ _pageSize) + 1;
    final safePage = _page.clamp(0, totalPages - 1);
    final startIdx = safePage * _pageSize;
    final endIdx = (startIdx + _pageSize).clamp(0, filtered.length);
    final pageItems = filtered.sublist(startIdx, endIdx);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Roster Toolbar first: All Sections back pill + Section dropdown + Search + Sex filter + Sort + Export to Excel
        _LearnersToolbarCard(
          topRow: Wrap(
            spacing: 10,
            runSpacing: 10,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Wrap(
                spacing: 10,
                runSpacing: 10,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  OutlinedButton.icon(
                    key: const ValueKey<String>('all-sections-btn'),
                    onPressed: () => setState(() {
                      _selectedSectionId = null;
                      _page = 0;
                      _clearSearch();
                    }),
                    icon: const Icon(Icons.grid_view_rounded, size: 16),
                    label: const Text('All sections'),
                  ),
                  _SectionDropdownBox(
                    sections: allSectionsInScope,
                    selectedId: section.id,
                    multiSchoolNames: multiSchoolNames,
                    onChanged: (id) => setState(() {
                      _selectedSectionId = id;
                      _page = 0;
                    }),
                  ),
                  SizedBox(
                    width: 260,
                    child: TextField(
                      controller: _searchController,
                      decoration: InputDecoration(
                        prefixIcon: const Icon(Icons.search_rounded, size: 18),
                        labelText: 'Search name, LRN or guardian',
                        suffixIcon: _search.isEmpty
                            ? null
                            : IconButton(
                                tooltip: 'Clear search',
                                icon: const Icon(Icons.close_rounded, size: 18),
                                onPressed: () => setState(() {
                                  _clearSearch();
                                  _page = 0;
                                }),
                              ),
                      ),
                      onChanged: (v) => setState(() {
                        _search = v;
                        _page = 0;
                      }),
                    ),
                  ),
                ],
              ),
              FilledButton.tonalIcon(
                key: const ValueKey<String>('export-learners-xlsx'),
                onPressed: students.isEmpty || _exporting
                    ? null
                    : () => _exportExcel(
                        section: section,
                        schoolName: schoolName,
                        rowsToExport: filtered,
                      ),
                icon: _exporting
                    ? const SizedBox.square(
                        dimension: 15,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.table_view_rounded, size: 18),
                label: const Text('Export to Excel'),
              ),
            ],
          ),
          bottomRow: students.isEmpty
              ? null
              : Wrap(
                  spacing: 16,
                  runSpacing: 8,
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          'Filter:',
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: colors.onSurfaceVariant,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        for (final f in _SexFilter.values)
                          ChoiceChip(
                            key: ValueKey<_SexFilter>(f),
                            label: Text(switch (f) {
                              _SexFilter.all => 'All (${students.length})',
                              _SexFilter.female => 'Female ($femaleCount)',
                              _SexFilter.male => 'Male ($maleCount)',
                            }),
                            selected: _sexFilter == f,
                            visualDensity: VisualDensity.compact,
                            onSelected: (_) => setState(() {
                              _sexFilter = f;
                              _page = 0;
                            }),
                          ),
                      ],
                    ),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          'Sort:',
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: colors.onSurfaceVariant,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        for (final s in _LearnerSort.values)
                          ChoiceChip(
                            key: ValueKey<_LearnerSort>(s),
                            label: Text(s.label),
                            selected: _sort == s,
                            visualDensity: VisualDensity.compact,
                            onSelected: (_) => setState(() {
                              _sort = s;
                              _page = 0;
                            }),
                          ),
                      ],
                    ),
                  ],
                ),
        ),
        const SizedBox(height: 14),

        if (students.isEmpty)
          const EmptyNote('No learners in this section on this device.', icon: Icons.person_off_outlined)
        else if (filtered.isEmpty)
          const EmptyNote('No learners match your search or filter.', icon: Icons.search_off_rounded)
        else
          BentoCard(
            eyebrow: 'CLASS ROSTER · GRADE ${section.gradeLevel}',
            title: section.sectionName,
            icon: Icons.badge_outlined,
            trailing: StatusChip(
              filtered.length == students.length
                  ? '${students.length} ${students.length == 1 ? 'learner' : 'learners'}'
                  : '${filtered.length} of ${students.length}',
              tone: StatusTone.neutral,
            ),
            padding: const EdgeInsets.fromLTRB(18, 16, 18, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Divider(height: 1, color: colors.outlineVariant.withValues(alpha: 0.6)),
                for (var i = 0; i < pageItems.length; i++) ...[
                  if (i > 0) Divider(height: 1, color: colors.outlineVariant.withValues(alpha: 0.4)),
                  _LearnerRosterRow(
                    indexNumber: startIdx + i + 1,
                    student: pageItems[i],
                    hasHistoryAction: widget.onOpenLearner != null,
                    onOpenProfile: () => _showLearnerProfileDialog(
                      context,
                      pageItems[i],
                      section: section,
                      onOpenHistory: widget.onOpenLearner == null
                          ? null
                          : () => widget.onOpenLearner!(context, pageItems[i]),
                    ),
                    onOpenHistory: widget.onOpenLearner == null
                        ? null
                        : () => widget.onOpenLearner!(context, pageItems[i]),
                  ),
                ],
                if (totalPages > 1) ...[
                  Divider(height: 1, color: colors.outlineVariant.withValues(alpha: 0.6)),
                  Padding(
                    padding: const EdgeInsets.only(top: 10),
                    child: Wrap(
                      spacing: 12,
                      runSpacing: 8,
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          'Showing ${startIdx + 1}–$endIdx of ${filtered.length} learners · Page ${safePage + 1} of $totalPages',
                          style: theme.textTheme.labelMedium?.copyWith(color: colors.onSurfaceVariant),
                        ),
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            OutlinedButton.icon(
                              onPressed: safePage > 0 ? () => setState(() => _page = safePage - 1) : null,
                              icon: const Icon(Icons.chevron_left_rounded, size: 18),
                              label: const Text('Prev'),
                            ),
                            const SizedBox(width: 8),
                            OutlinedButton.icon(
                              onPressed: safePage + 1 < totalPages
                                  ? () => setState(() => _page = safePage + 1)
                                  : null,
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
            ),
          ),
      ],
    );
  }
}

// ---- Data Holder & Pure Helpers ----

class _LearnersDeviceData {
  final List<Section> allSections;
  final List<Section> yearSections;
  final Map<int, List<Student>> rostersBySectionId;
  final List<School> schools;
  final String? activeYear;

  const _LearnersDeviceData({
    required this.allSections,
    required this.yearSections,
    required this.rostersBySectionId,
    required this.schools,
    required this.activeYear,
  });
}

int _gradeNum(String g) => int.tryParse(g.trim()) ?? 999;

int _compareSections(Section a, Section b) {
  final g = _gradeNum(a.gradeLevel).compareTo(_gradeNum(b.gradeLevel));
  if (g != 0) return g;
  return a.sectionName.toLowerCase().compareTo(b.sectionName.toLowerCase());
}

bool _isSex(String? sex, String letter) => (sex ?? '').trim().toUpperCase().startsWith(letter);

String? _normalizedSexLabel(String? sex) {
  if (_isSex(sex, 'F')) return 'Female';
  if (_isSex(sex, 'M')) return 'Male';
  return sex?.trim().isEmpty == true ? null : sex;
}

bool _matchesSexFilter(Student s, _SexFilter filter) => switch (filter) {
  _SexFilter.all => true,
  _SexFilter.female => _isSex(s.sex, 'F'),
  _SexFilter.male => _isSex(s.sex, 'M'),
};

int _compareStudents(Student a, Student b, _LearnerSort sort) {
  int byName() {
    final l = a.lastName.toLowerCase().compareTo(b.lastName.toLowerCase());
    if (l != 0) return l;
    final f = a.firstName.toLowerCase().compareTo(b.firstName.toLowerCase());
    if (f != 0) return f;
    return a.lrn.compareTo(b.lrn);
  }

  return switch (sort) {
    _LearnerSort.nameAz => byName(),
    _LearnerSort.lrn => a.lrn.compareTo(b.lrn),
    _LearnerSort.sf1Sex => () {
      // DepEd SF1 standard grouping: Male learners A–Z first, then Female learners A–Z.
      int rank(String? sx) => _isSex(sx, 'M')
          ? 0
          : _isSex(sx, 'F')
          ? 1
          : 2;
      final r = rank(a.sex).compareTo(rank(b.sex));
      return r != 0 ? r : byName();
    }(),
  };
}


String _formattedLearnerName(Student s) {
  if (s.isAnonymized && s.lastName.trim().isEmpty && s.firstName.trim().isEmpty) {
    return 'Anonymized learner';
  }
  final given = [s.firstName, s.middleName]
      .whereType<String>()
      .map((p) => p.trim())
      .where((p) => p.isNotEmpty)
      .join(' ');
  return [s.lastName.trim(), given].where((p) => p.isNotEmpty).join(', ');
}

String? _guardianSummary(Student s) {
  final g = s.guardianName?.trim();
  if (g == null || g.isEmpty) return null;
  final rel = s.guardianRelationship?.trim();
  return (rel == null || rel.isEmpty) ? g : '$g ($rel)';
}

String? _addressSummary(Student s) {
  final parts = [s.addressStreet, s.barangay, s.municipality, s.province]
      .whereType<String>()
      .map((p) => p.trim())
      .where((p) => p.isNotEmpty)
      .toList();
  return parts.isEmpty ? null : parts.join(', ');
}

// ---- Header, Toolbar & Section Dropdown Widgets ----

class _LearnersTopHeader extends StatelessWidget {
  final String? userName;
  final String roleSubtitle;
  final String? year;
  final ValueChanged<String?> onYearChanged;

  const _LearnersTopHeader({
    required this.userName,
    required this.roleSubtitle,
    required this.year,
    required this.onYearChanged,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final subtitle = userName != null && userName!.trim().isNotEmpty ? '$userName · $roleSubtitle' : roleSubtitle;

    return LayoutBuilder(
      builder: (context, c) {
        final compact = c.maxWidth < 520;
        final picker = SizedBox(
          width: compact ? c.maxWidth : 176,
          child: SchoolYearPicker(value: year, onChanged: onYearChanged),
        );
        if (compact) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(subtitle, style: theme.textTheme.titleSmall?.copyWith(color: colors.onSurfaceVariant)),
              const SizedBox(height: 8),
              picker,
            ],
          );
        }
        return Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Expanded(
              child: Text(
                subtitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.titleMedium?.copyWith(color: colors.onSurfaceVariant),
              ),
            ),
            const SizedBox(width: 12),
            picker,
          ],
        );
      },
    );
  }
}

class _LearnersIdentityBanner extends StatelessWidget {
  final String title;
  final String hierarchy;
  final String subtitle;
  final Widget? trailing;

  const _LearnersIdentityBanner({
    super.key,
    required this.title,
    required this.hierarchy,
    required this.subtitle,
    this.trailing,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return LayoutBuilder(
      builder: (context, c) {
        final stackTrailing = trailing != null && c.maxWidth < 640;
        final headerRow = Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            const IconBadge(Icons.groups_2_outlined, size: 38),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (hierarchy.isNotEmpty)
                    Text(
                      hierarchy.toUpperCase(),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: colors.primary,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.7,
                      ),
                    ),
                  Text(title, style: theme.textTheme.titleLarge, maxLines: 2, overflow: TextOverflow.ellipsis),
                  Text(subtitle, style: theme.textTheme.bodySmall?.copyWith(color: colors.onSurfaceVariant)),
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
          children: [headerRow, const SizedBox(height: 10), trailing!],
        );
      },
    );
  }
}

class _LearnersToolbarCard extends StatelessWidget {
  final Widget topRow;
  final Widget? bottomRow;

  const _LearnersToolbarCard({required this.topRow, this.bottomRow});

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
        mainAxisSize: MainAxisSize.min,
        children: [
          topRow,
          if (bottomRow != null) ...[
            const SizedBox(height: 10),
            Divider(height: 1, color: colors.outlineVariant.withValues(alpha: 0.45)),
            const SizedBox(height: 10),
            bottomRow!,
          ],
        ],
      ),
    );
  }
}

class _SectionDropdownBox extends StatelessWidget {
  final List<Section> sections;
  final int? selectedId;
  final Map<int, String>? multiSchoolNames;
  final ValueChanged<int?> onChanged;

  const _SectionDropdownBox({
    required this.sections,
    required this.selectedId,
    required this.multiSchoolNames,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final validId = sections.any((s) => s.id == selectedId) ? selectedId : null;
    return ConstrainedBox(
      constraints: const BoxConstraints(minWidth: 220, maxWidth: 310),
      child: DropdownButtonFormField<int?>(
        key: ValueKey<int?>(validId),
        initialValue: validId,
        isExpanded: true,
        decoration: const InputDecoration(
          labelText: 'Section',
          prefixIcon: Icon(Icons.class_outlined, size: 18),
        ),
        items: [
          for (final s in sections)
            if (s.id != null)
              DropdownMenuItem<int?>(
                value: s.id,
                child: Text(
                  sectionLabel(s, multiSchoolNames),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
        ],
        onChanged: onChanged,
      ),
    );
  }
}

// ---- Compact Section Directory (one slim row per class) ----

class _SectionDirectoryList extends StatelessWidget {
  final List<Section> sections;
  final int totalSections;
  final Map<int, List<Student>> rosters;
  final Map<int, String>? multiSchoolNames;
  final ValueChanged<Section> onOpen;

  const _SectionDirectoryList({
    required this.sections,
    required this.totalSections,
    required this.rosters,
    required this.multiSchoolNames,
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

    return Container(
      decoration: BoxDecoration(
        color: colors.surfaceContainerLow,
        borderRadius: BorderRadius.circular(BasaRadius.large),
        border: Border.all(color: colors.outlineVariant.withValues(alpha: 0.7)),
      ),
      clipBehavior: Clip.antiAlias,
      child: LayoutBuilder(
        builder: (context, c) {
          final wide = c.maxWidth >= 720;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 10),
                child: wide
                    ? Row(
                        children: [
                          const SizedBox(width: 46),
                          Expanded(flex: 4, child: Text('CLASS SECTIONS', style: headerStyle)),
                          Expanded(flex: 4, child: Text('ADVISER', style: headerStyle)),
                          Expanded(flex: 2, child: Text('FEMALE · MALE', style: headerStyle)),
                          SizedBox(
                            width: 110,
                            child: Text('LEARNERS', textAlign: TextAlign.right, style: headerStyle),
                          ),
                          const SizedBox(width: 36),
                        ],
                      )
                    : Text(
                        sections.length == totalSections
                            ? 'CLASS SECTIONS (${sections.length})'
                            : 'CLASS SECTIONS (${sections.length} of $totalSections)',
                        style: headerStyle,
                      ),
              ),
              Divider(height: 1, color: colors.outlineVariant.withValues(alpha: 0.6)),
              for (var i = 0; i < sections.length; i++) ...[
                if (i > 0) Divider(height: 1, color: colors.outlineVariant.withValues(alpha: 0.35)),
                _SectionDirectoryRow(
                  section: sections[i],
                  schoolLabel: multiSchoolNames?[sections[i].schoolId],
                  students: (sections[i].id == null ? null : rosters[sections[i].id!]) ?? const [],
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

class _SectionDirectoryRow extends StatelessWidget {
  final Section section;
  final String? schoolLabel;
  final List<Student> students;
  final bool wide;
  final VoidCallback onTap;

  const _SectionDirectoryRow({
    required this.section,
    required this.schoolLabel,
    required this.students,
    required this.wide,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final female = students.where((s) => _isSex(s.sex, 'F')).length;
    final male = students.where((s) => _isSex(s.sex, 'M')).length;
    final adviser = section.adviserName?.trim();
    final hasAdviser = adviser != null && adviser.isNotEmpty;
    final mutedStyle = theme.textTheme.bodySmall?.copyWith(color: colors.onSurfaceVariant);
    final emptyStyle = theme.textTheme.bodySmall?.copyWith(
      color: colors.onSurfaceVariant.withValues(alpha: 0.6),
      fontStyle: FontStyle.italic,
    );

    final nameBlock = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          section.sectionName,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
        ),
        if (schoolLabel != null)
          Text(schoolLabel!, maxLines: 1, overflow: TextOverflow.ellipsis, style: mutedStyle),
        if (!wide)
          Text(
            [
              hasAdviser ? adviser : 'No adviser recorded',
              if (students.isNotEmpty) '${female}F · ${male}M',
            ].join(' · '),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: mutedStyle,
          ),
      ],
    );

    return InkWell(
      key: ValueKey<String>('section-row-${section.id}'),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        child: Row(
          children: [
            LetterBadge('G${section.gradeLevel}', size: 34),
            const SizedBox(width: 12),
            if (wide) ...[
              Expanded(flex: 4, child: nameBlock),
              Expanded(
                flex: 4,
                child: Text(
                  hasAdviser ? adviser : 'No adviser recorded',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: hasAdviser ? theme.textTheme.bodyMedium : emptyStyle,
                ),
              ),
              Expanded(
                flex: 2,
                child: Text(students.isEmpty ? '—' : '${female}F · ${male}M', style: mutedStyle),
              ),
              SizedBox(
                width: 110,
                child: Text(
                  '${students.length} ${students.length == 1 ? 'learner' : 'learners'}',
                  textAlign: TextAlign.right,
                  style: theme.textTheme.labelLarge?.copyWith(fontWeight: FontWeight.w700),
                ),
              ),
            ] else ...[
              Expanded(child: nameBlock),
              const SizedBox(width: 8),
              Text(
                '${students.length}',
                style: theme.textTheme.labelLarge?.copyWith(fontWeight: FontWeight.w700),
              ),
            ],
            const SizedBox(width: 8),
            Icon(Icons.chevron_right_rounded, size: 22, color: colors.onSurfaceVariant),
          ],
        ),
      ),
    );
  }
}

// ---- Learner Roster Row ----

class _LearnerRosterRow extends StatelessWidget {
  final int indexNumber;
  final Student student;
  final bool hasHistoryAction;
  final VoidCallback onOpenProfile;
  final VoidCallback? onOpenHistory;

  const _LearnerRosterRow({
    required this.indexNumber,
    required this.student,
    required this.hasHistoryAction,
    required this.onOpenProfile,
    this.onOpenHistory,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final isFemale = _isSex(student.sex, 'F');
    final isMale = _isSex(student.sex, 'M');
    final sexLabel = _normalizedSexLabel(student.sex);

    final metaParts = <String>[
      'LRN ${student.lrn}',
      if (student.birthDate != null && student.birthDate!.trim().isNotEmpty)
        'Born ${formatHumanDate(student.birthDate!.trim())}',
      if (student.motherTongue != null && student.motherTongue!.trim().isNotEmpty)
        student.motherTongue!.trim(),
      if (student.learningModality != null && student.learningModality!.trim().isNotEmpty)
        student.learningModality!.trim(),
    ];

    return InkWell(
      borderRadius: BorderRadius.circular(BasaRadius.small),
      onTap: onOpenHistory ?? onOpenProfile,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 4),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            SizedBox(
              width: 26,
              child: Text(
                '$indexNumber',
                textAlign: TextAlign.right,
                style: theme.textTheme.labelSmall?.copyWith(
                  color: colors.onSurfaceVariant,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            const SizedBox(width: 10),
            LetterBadge(
              initialOf(student.lastName.isNotEmpty ? student.lastName : student.firstName),
              size: 36,
              background: isFemale ? colors.secondaryContainer : colors.primaryContainer,
              foreground: isFemale ? colors.onSecondaryContainer : colors.onPrimaryContainer,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: 8,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        _formattedLearnerName(student),
                        style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
                      ),
                      if (student.isAnonymized)
                        const StatusChip('Anonymized', tone: StatusTone.warn),
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text(
                    metaParts.join(' · '),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall?.copyWith(color: colors.onSurfaceVariant),
                  ),
                ],
              ),
            ),
            if (sexLabel != null) ...[
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: isFemale
                      ? colors.secondaryContainer.withValues(alpha: 0.7)
                      : isMale
                      ? colors.primaryContainer.withValues(alpha: 0.7)
                      : colors.surfaceContainerHigh,
                  borderRadius: BorderRadius.circular(BasaRadius.small),
                ),
                child: Text(
                  sexLabel,
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: isFemale
                        ? colors.onSecondaryContainer
                        : isMale
                        ? colors.onPrimaryContainer
                        : colors.onSurfaceVariant,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
            const SizedBox(width: 4),
            IconButton(
              tooltip: 'Learner profile',
              icon: const Icon(Icons.contact_page_outlined, size: 20),
              visualDensity: VisualDensity.compact,
              onPressed: onOpenProfile,
            ),
            if (hasHistoryAction)
              IconButton(
                tooltip: 'Learner history',
                icon: const Icon(Icons.timeline_rounded, size: 20),
                visualDensity: VisualDensity.compact,
                onPressed: onOpenHistory,
              ),
          ],
        ),
      ),
    );
  }
}

// ---- Structured Learner Profile Modal ----

Future<void> _showLearnerProfileDialog(
  BuildContext context,
  Student s, {
  required Section section,
  VoidCallback? onOpenHistory,
}) {
  final name = _formattedLearnerName(s);
  final sexLabel = _normalizedSexLabel(s.sex);
  final guardian = _guardianSummary(s);
  final address = _addressSummary(s);

  return showDialog<void>(
    context: context,
    builder: (dialogCtx) {
      final theme = Theme.of(dialogCtx);
      final colors = theme.colorScheme;
      return AlertDialog(
        titlePadding: const EdgeInsets.fromLTRB(22, 20, 22, 10),
        contentPadding: const EdgeInsets.fromLTRB(22, 6, 22, 16),
        title: Row(
          children: [
            LetterBadge(
              initialOf(s.lastName.isNotEmpty ? s.lastName : s.firstName),
              size: 42,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(name, style: theme.textTheme.titleLarge),
                  const SizedBox(height: 2),
                  Text(
                    'Grade ${section.gradeLevel} · ${section.sectionName} (${section.schoolYear})',
                    style: theme.textTheme.bodySmall?.copyWith(color: colors.onSurfaceVariant),
                  ),
                ],
              ),
            ),
          ],
        ),
        content: SizedBox(
          width: 540,
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                BentoCard(
                  surface: BentoSurface.subtle,
                  eyebrow: 'IDENTITY & ENROLMENT',
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      InfoRow('LRN', s.lrn),
                      if (sexLabel != null) InfoRow('Sex', sexLabel),
                      if (s.birthDate != null && s.birthDate!.trim().isNotEmpty)
                        InfoRow('Birth date', formatHumanDate(s.birthDate!.trim())),
                      if (s.motherTongue != null && s.motherTongue!.trim().isNotEmpty)
                        InfoRow('Mother tongue', s.motherTongue!.trim()),
                      if (s.learningModality != null && s.learningModality!.trim().isNotEmpty)
                        InfoRow('Learning modality', s.learningModality!.trim()),
                      if (s.ipGroup != null && s.ipGroup!.trim().isNotEmpty)
                        InfoRow('IP group', s.ipGroup!.trim()),
                      if (s.religion != null && s.religion!.trim().isNotEmpty)
                        InfoRow('Religion', s.religion!.trim()),
                    ],
                  ),
                ),
                const SizedBox(height: 10),
                BentoCard(
                  surface: BentoSurface.subtle,
                  eyebrow: 'PARENTS, GUARDIAN & CONTACT',
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      InfoRow('Guardian', guardian ?? 'Not recorded'),
                      InfoRow(
                        'Contact number',
                        (s.contactNumber != null && s.contactNumber!.trim().isNotEmpty)
                            ? s.contactNumber!.trim()
                            : 'Not recorded',
                      ),
                      if (s.fatherName != null && s.fatherName!.trim().isNotEmpty)
                        InfoRow("Father's name", s.fatherName!.trim()),
                      if (s.motherMaidenName != null && s.motherMaidenName!.trim().isNotEmpty)
                        InfoRow("Mother's maiden name", s.motherMaidenName!.trim()),
                    ],
                  ),
                ),
                if (address != null || (s.remarks != null && s.remarks!.trim().isNotEmpty)) ...[
                  const SizedBox(height: 10),
                  BentoCard(
                    surface: BentoSurface.subtle,
                    eyebrow: 'ADDRESS & REMARKS',
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (address != null) InfoRow('Address', address),
                        if (s.remarks != null && s.remarks!.trim().isNotEmpty)
                          InfoRow('SF1 remarks', s.remarks!.trim()),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogCtx).pop(),
            child: const Text('Close'),
          ),
          if (onOpenHistory != null)
            FilledButton.icon(
              onPressed: () {
                Navigator.of(dialogCtx).pop();
                onOpenHistory();
              },
              icon: const Icon(Icons.timeline_rounded, size: 18),
              label: const Text('View academic history'),
            ),
        ],
      );
    },
  );
}
