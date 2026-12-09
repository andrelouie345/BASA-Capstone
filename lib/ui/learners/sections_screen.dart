// lib/ui/learners/sections_screen.dart
// Sections (docs/handoff/screens/admin.md, Sections): the sections on this
// device by school year and grade, with school context, Bento KPI summary,
// year/grade/adviser filters, learner counts, and adviser account status.
// Adding, editing and deleting are admin-only: the admin build passes a
// [SectionsEditor] (lib/ui/admin/).
import 'package:flutter/material.dart';

import '../../core/models/school.dart';
import '../../core/models/section.dart';
import '../../core/models/student.dart';
import '../common/screen_kit.dart';
import '../common/signed_in_user.dart';
import '../dashboard/dashboard_bento.dart';
import '../theme/basa_theme.dart';

/// The admin build's section changes. Each returns true when something changed.
abstract class SectionsEditor {
  const SectionsEditor();
  bool canEdit(BuildContext context);
  Future<bool> add(BuildContext context);
  Future<bool> edit(BuildContext context, Section section);
  Future<bool> delete(BuildContext context, Section section);

  /// The section's adviser (ARAL Form 1; the adviser rule): a name and/or
  /// their BASA account.
  Future<bool> adviser(BuildContext context, Section section);
}

class SectionsScreen extends StatefulWidget {
  final SectionsEditor? editor;
  const SectionsScreen({super.key, this.editor});

  @override
  State<SectionsScreen> createState() => _SectionsScreenState();
}

class _SectionsScreenState extends State<SectionsScreen> {
  int _reload = 0;
  int? _superadminSchoolId;
  String? _yearFilter; // null = all school years
  String? _gradeFilter; // null = all grades
  bool _missingAdviserOnly = false;
  String _search = '';

  final TextEditingController _searchController = TextEditingController();

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _after(Future<bool> change) async {
    if (await change && mounted) setState(() => _reload++);
  }

  void _clearSearch() {
    _searchController.clear();
    _search = '';
  }

  void _resetFilters() {
    setState(() {
      _yearFilter = null;
      _gradeFilter = null;
      _missingAdviserOnly = false;
      _clearSearch();
    });
  }

  @override
  Widget build(BuildContext context) {
    final editor = widget.editor;
    final canEdit = editor != null && editor.canEdit(context);
    final wide = isWideScreen(context);
    final me = vmsOf(context).auth.currentUser;
    final superadmin = me != null && isSuperadmin(me);
    void add() => _after(editor!.add(context));

    return Scaffold(
      appBar: AppBar(
        title: const Text('Sections'),
        actions: [
          IconButton(
            tooltip: 'Refresh sections',
            icon: const Icon(Icons.refresh_rounded),
            onPressed: () => setState(() => _reload++),
          ),
          if (canEdit && wide) ...[
            const SizedBox(width: 4),
            mainActionButton(onPressed: add, icon: Icons.add, label: 'Add section'),
            const SizedBox(width: 8),
          ],
        ],
      ),
      floatingActionButton: canEdit && !wide ? mainActionFab(onPressed: add, icon: Icons.add, label: 'Add section') : null,
      body: PageBody(
        maxWidth: 1180,
        children: [
          LoadView<_SectionsDeviceData>(
            where: 'SectionsScreen',
            reloadKey: _reload,
            loadingLabel: 'Loading sections and enrolment counts…',
            load: (vms) async {
              final allSections = await vms.section.localSections();
              List<School> schools = const [];
              try {
                schools = await vms.school.localSchools();
              } catch (_) {}

              final counts = <int, _RosterCounts>{};
              for (final s in allSections) {
                final id = s.id;
                if (id == null) continue;
                try {
                  final students = await vms.student.localStudents(id);
                  counts[id] = _RosterCounts.fromStudents(students);
                } catch (_) {
                  counts[id] = const _RosterCounts.empty();
                }
              }

              return _SectionsDeviceData(
                sections: allSections,
                schools: schools,
                rosterCounts: counts,
              );
            },
            builder: (context, data, _) {
              if (data.sections.isEmpty) {
                return const EmptyNote(
                  'No sections on this device yet. Download the latest data first.',
                  icon: Icons.cloud_download_outlined,
                );
              }

              final schoolById = {
                for (final s in data.schools)
                  if (s.id != null) s.id!: s,
              };
              final validSchoolScope =
                  superadmin && _superadminSchoolId != null && schoolById.containsKey(_superadminSchoolId)
                  ? _superadminSchoolId
                  : null;

              final scopedSections = [
                for (final s in data.sections)
                  if (validSchoolScope == null || s.schoolId == validSchoolScope) s,
              ];

              final distinctSchoolIds = scopedSections.map((s) => s.schoolId).toSet();
              final multiSchool = distinctSchoolIds.length > 1;
              final activeSchoolId = me?.schoolId ??
                  validSchoolScope ??
                  (distinctSchoolIds.length == 1 ? distinctSchoolIds.first : null);
              final activeSchool = activeSchoolId == null ? null : schoolById[activeSchoolId];

              final years = scopedSections.map((s) => s.schoolYear).toSet().toList()
                ..sort((a, b) => b.compareTo(a));
              final activeYear = years.contains(_yearFilter) ? _yearFilter : null;

              final grades = scopedSections.map((s) => s.gradeLevel).toSet().toList()
                ..sort((a, b) => _gradeNum(a).compareTo(_gradeNum(b)));
              final activeGrade = grades.contains(_gradeFilter) ? _gradeFilter : null;

              final filtered = [
                for (final s in scopedSections)
                  if ((activeYear == null || s.schoolYear == activeYear) &&
                      (activeGrade == null || s.gradeLevel == activeGrade) &&
                      (!_missingAdviserOnly || !_hasAdviserName(s)) &&
                      matchesSearch(_search, [
                        s.sectionName,
                        s.gradeLevel,
                        'Grade ${s.gradeLevel}',
                        s.schoolYear,
                        s.adviserName,
                        schoolById[s.schoolId]?.schoolName,
                      ]))
                    s,
              ];

              final byYear = <String, List<Section>>{};
              for (final s in filtered) {
                byYear.putIfAbsent(s.schoolYear, () => []).add(s);
              }
              final visibleYears = byYear.keys.toList()..sort((a, b) => b.compareTo(a));

              // Summary metrics reflect the scoped school(s).
              final totalLearners = scopedSections.fold<int>(
                0,
                (sum, s) => sum + (s.id == null ? 0 : (data.rosterCounts[s.id!]?.total ?? 0)),
              );
              final totalFemale = scopedSections.fold<int>(
                0,
                (sum, s) => sum + (s.id == null ? 0 : (data.rosterCounts[s.id!]?.female ?? 0)),
              );
              final totalMale = scopedSections.fold<int>(
                0,
                (sum, s) => sum + (s.id == null ? 0 : (data.rosterCounts[s.id!]?.male ?? 0)),
              );
              final emptySections = scopedSections.where((s) {
                final c = s.id == null ? null : data.rosterCounts[s.id!];
                return (c?.total ?? 0) == 0;
              }).length;
              final withAdviser = scopedSections.where(_hasAdviserName).length;
              final linkedAccounts = scopedSections.where((s) => s.adviserUserId != null).length;
              final unassignedAdvisers = scopedSections.length - withAdviser;
              final hasActiveFilters = activeYear != null ||
                  activeGrade != null ||
                  _missingAdviserOnly ||
                  _search.trim().isNotEmpty;

              final hierarchy = activeSchool != null
                  ? schoolHierarchyPath(activeSchool)
                  : '${data.schools.length} ${_plural(data.schools.length, 'school')} on this device';
              final bannerTitle = activeSchool?.schoolName ?? 'School Sections Directory';
              final bannerSubtitle =
                  '${scopedSections.length} ${_plural(scopedSections.length, 'section')} · '
                  '$totalLearners ${_plural(totalLearners, 'learner')} · '
                  '${years.length} ${_plural(years.length, 'school year')}';

              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _SectionsIdentityBanner(
                    title: bannerTitle,
                    hierarchy: hierarchy,
                    subtitle: bannerSubtitle,
                    trailing: superadmin && data.schools.length > 1
                        ? SizedBox(
                            width: 250,
                            child: DropdownButtonFormField<int?>(
                              key: ValueKey<int?>(validSchoolScope),
                              initialValue: validSchoolScope,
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
                                for (final school in data.schools)
                                  DropdownMenuItem<int?>(
                                    value: school.id,
                                    child: Text(school.schoolName, overflow: TextOverflow.ellipsis),
                                  ),
                              ],
                              onChanged: (id) => setState(() {
                                _superadminSchoolId = id;
                                _yearFilter = null;
                                _gradeFilter = null;
                              }),
                            ),
                          )
                        : null,
                  ),
                  const SizedBox(height: 12),
                  BentoGrid(
                    desktopColumns: 3,
                    tabletColumns: 3,
                    phoneColumns: 1,
                    children: [
                      BentoKpiTile(
                        eyebrow: 'Sections',
                        value: '${scopedSections.length}',
                        subtitle: 'Across ${years.length} ${_plural(years.length, 'school year')}',
                        icon: Icons.class_outlined,
                      ),
                      BentoKpiTile(
                        eyebrow: 'Enrolled learners',
                        value: '$totalLearners',
                        subtitle: totalLearners > 0
                            ? '$totalFemale F · $totalMale M'
                                '${emptySections > 0 ? ' · $emptySections empty' : ''}'
                            : 'No learners synced yet',
                        icon: Icons.groups_2_outlined,
                      ),
                      BentoKpiTile(
                        eyebrow: 'Adviser coverage',
                        value: '$withAdviser / ${scopedSections.length}',
                        subtitle: unassignedAdvisers == 0
                            ? '$linkedAccounts with BASA account'
                            : '$linkedAccounts linked · $unassignedAdvisers unassigned',
                        icon: Icons.person_pin_outlined,
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  _SectionsToolbarCard(
                    searchController: _searchController,
                    searchText: _search,
                    onSearchChanged: (v) => setState(() => _search = v),
                    onClearSearch: () => setState(_clearSearch),
                    years: years,
                    activeYear: activeYear,
                    onYearSelected: (y) => setState(() => _yearFilter = y),
                    grades: grades,
                    activeGrade: activeGrade,
                    onGradeSelected: (g) => setState(() => _gradeFilter = g),
                    missingAdviserOnly: _missingAdviserOnly,
                    unassignedCount: unassignedAdvisers,
                    onToggleMissingAdviser: () => setState(() => _missingAdviserOnly = !_missingAdviserOnly),
                    hasActiveFilters: hasActiveFilters,
                    onResetFilters: _resetFilters,
                  ),
                  const SizedBox(height: 12),
                  if (filtered.isEmpty)
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 32),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const EmptyNote('No sections match your current filters.', icon: Icons.search_off_rounded),
                            if (hasActiveFilters) ...[
                              const SizedBox(height: 12),
                              OutlinedButton.icon(
                                onPressed: _resetFilters,
                                icon: const Icon(Icons.filter_alt_off_outlined, size: 18),
                                label: const Text('Reset filters'),
                              ),
                            ],
                          ],
                        ),
                      ),
                    )
                  else
                    for (var i = 0; i < visibleYears.length; i++) ...[
                      if (i > 0) const SizedBox(height: 12),
                      _SectionYearCard(
                        schoolYear: visibleYears[i],
                        sections: byYear[visibleYears[i]]!
                          ..sort((a, b) {
                            final g = _gradeNum(a.gradeLevel).compareTo(_gradeNum(b.gradeLevel));
                            if (g != 0) return g;
                            return a.sectionName.toLowerCase().compareTo(b.sectionName.toLowerCase());
                          }),
                        schoolById: schoolById,
                        showSchoolName: multiSchool,
                        rosterCounts: data.rosterCounts,
                        canEdit: canEdit,
                        onOpenDetails: (s) => _showSectionDetails(
                          context,
                          section: s,
                          schoolName: schoolById[s.schoolId]?.schoolName,
                          counts: s.id == null ? const _RosterCounts.empty() : (data.rosterCounts[s.id!] ?? const _RosterCounts.empty()),
                          canEdit: canEdit,
                          editor: editor,
                        ),
                        onEdit: canEdit ? (s) => _after(editor.edit(context, s)) : null,
                        onAdviser: canEdit ? (s) => _after(editor.adviser(context, s)) : null,
                        onDelete: canEdit ? (s) => _after(editor.delete(context, s)) : null,
                      ),
                    ],
                  if (canEdit && !wide) const SizedBox(height: 72),
                ],
              );
            },
          ),
        ],
      ),
    );
  }

  Future<void> _showSectionDetails(
    BuildContext context, {
    required Section section,
    required String? schoolName,
    required _RosterCounts counts,
    required bool canEdit,
    required SectionsEditor? editor,
  }) async {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final adviser = section.adviserName?.trim();
    final hasAdviser = adviser != null && adviser.isNotEmpty;
    final hasAccount = section.adviserUserId != null;

    await showDialog<void>(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        titlePadding: const EdgeInsets.fromLTRB(24, 22, 24, 8),
        title: Row(
          children: [
            LetterBadge('G${section.gradeLevel}', size: 42),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(section.sectionName, style: theme.textTheme.titleLarge),
                  Text(
                    'Grade ${section.gradeLevel} · School year ${section.schoolYear}',
                    style: theme.textTheme.bodySmall?.copyWith(color: colors.onSurfaceVariant),
                  ),
                ],
              ),
            ),
          ],
        ),
        content: SizedBox(
          width: 460,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              BentoCard(
                surface: BentoSurface.subtle,
                eyebrow: 'SECTION DETAILS',
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (schoolName != null) InfoRow('School', schoolName),
                    InfoRow('School year', section.schoolYear),
                    InfoRow('Grade level', 'Grade ${section.gradeLevel}'),
                    InfoRow(
                      'Learners',
                      counts.total == 0
                          ? '0 learners on this device'
                          : '${counts.total} (${counts.female} F · ${counts.male} M)',
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 10),
              BentoCard(
                surface: BentoSurface.subtle,
                eyebrow: 'ADVISER & ARAL RULE',
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    InfoRow('Adviser name', hasAdviser ? adviser : 'Not assigned'),
                    InfoRow(
                      'BASA account',
                      hasAccount ? 'Linked to BASA user account' : 'No BASA account linked',
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        actions: [
          if (canEdit && editor != null) ...[
            TextButton.icon(
              onPressed: () {
                Navigator.of(dialogCtx).pop();
                _after(editor.adviser(context, section));
              },
              icon: const Icon(Icons.person_outline_rounded, size: 18),
              label: const Text('Adviser'),
            ),
            TextButton.icon(
              onPressed: () {
                Navigator.of(dialogCtx).pop();
                _after(editor.edit(context, section));
              },
              icon: const Icon(Icons.edit_outlined, size: 18),
              label: const Text('Edit'),
            ),
          ],
          FilledButton(
            onPressed: () => Navigator.of(dialogCtx).pop(),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }
}

class _SectionsDeviceData {
  final List<Section> sections;
  final List<School> schools;
  final Map<int, _RosterCounts> rosterCounts;

  const _SectionsDeviceData({
    required this.sections,
    required this.schools,
    required this.rosterCounts,
  });
}

class _RosterCounts {
  final int total;
  final int female;
  final int male;

  const _RosterCounts({required this.total, required this.female, required this.male});
  const _RosterCounts.empty() : total = 0, female = 0, male = 0;

  factory _RosterCounts.fromStudents(List<Student> students) {
    var f = 0;
    var m = 0;
    for (final s in students) {
      final sx = (s.sex ?? '').trim().toUpperCase();
      if (sx == 'F' || sx == 'FEMALE') {
        f++;
      } else if (sx == 'M' || sx == 'MALE') {
        m++;
      }
    }
    return _RosterCounts(total: students.length, female: f, male: m);
  }
}

class _SectionsIdentityBanner extends StatelessWidget {
  final String title;
  final String hierarchy;
  final String subtitle;
  final Widget? trailing;

  const _SectionsIdentityBanner({
    required this.title,
    required this.hierarchy,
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
          final stackTrailing = trailing != null && c.maxWidth < 660;
          final headerRow = Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              const IconBadge(Icons.class_outlined, size: 42),
              const SizedBox(width: 14),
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

class _SectionsToolbarCard extends StatelessWidget {
  final TextEditingController searchController;
  final String searchText;
  final ValueChanged<String> onSearchChanged;
  final VoidCallback onClearSearch;
  final List<String> years;
  final String? activeYear;
  final ValueChanged<String?> onYearSelected;
  final List<String> grades;
  final String? activeGrade;
  final ValueChanged<String?> onGradeSelected;
  final bool missingAdviserOnly;
  final int unassignedCount;
  final VoidCallback onToggleMissingAdviser;
  final bool hasActiveFilters;
  final VoidCallback onResetFilters;

  const _SectionsToolbarCard({
    required this.searchController,
    required this.searchText,
    required this.onSearchChanged,
    required this.onClearSearch,
    required this.years,
    required this.activeYear,
    required this.onYearSelected,
    required this.grades,
    required this.activeGrade,
    required this.onGradeSelected,
    required this.missingAdviserOnly,
    required this.unassignedCount,
    required this.onToggleMissingAdviser,
    required this.hasActiveFilters,
    required this.onResetFilters,
  });

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final showChips = years.length > 1 || grades.length > 1 || unassignedCount > 0;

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
              final narrow = c.maxWidth < 560;
              final searchField = TextField(
                controller: searchController,
                decoration: InputDecoration(
                  prefixIcon: const Icon(Icons.search_rounded, size: 18),
                  labelText: 'Search section, grade, or adviser',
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

              if (narrow) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    searchField,
                    if (years.length > 1) ...[
                      const SizedBox(height: 10),
                      _yearChips(),
                    ],
                  ],
                );
              }

              return Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  SizedBox(width: 340, child: searchField),
                  if (years.length > 1) ...[
                    const SizedBox(width: 14),
                    Expanded(
                      child: Align(
                        alignment: Alignment.centerRight,
                        child: _yearChips(),
                      ),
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
          if (showChips && (grades.length > 1 || unassignedCount > 0)) ...[
            const SizedBox(height: 10),
            Divider(height: 1, color: colors.outlineVariant.withValues(alpha: 0.45)),
            const SizedBox(height: 10),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (grades.length > 1) ...[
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
                if (unassignedCount > 0)
                  FilterChip(
                    label: Text('Needs adviser ($unassignedCount)'),
                    selected: missingAdviserOnly,
                    visualDensity: VisualDensity.compact,
                    onSelected: (_) => onToggleMissingAdviser(),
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
      ChoiceChip(
        label: const Text('All years'),
        selected: activeYear == null,
        visualDensity: VisualDensity.compact,
        onSelected: (_) => onYearSelected(null),
      ),
      for (final y in years)
        ChoiceChip(
          label: Text(y),
          selected: activeYear == y,
          visualDensity: VisualDensity.compact,
          onSelected: (_) => onYearSelected(activeYear == y ? null : y),
        ),
    ],
  );
}

class _SectionYearCard extends StatelessWidget {
  final String schoolYear;
  final List<Section> sections;
  final Map<int, School> schoolById;
  final bool showSchoolName;
  final Map<int, _RosterCounts> rosterCounts;
  final bool canEdit;
  final ValueChanged<Section> onOpenDetails;
  final ValueChanged<Section>? onEdit;
  final ValueChanged<Section>? onAdviser;
  final ValueChanged<Section>? onDelete;

  const _SectionYearCard({
    required this.schoolYear,
    required this.sections,
    required this.schoolById,
    required this.showSchoolName,
    required this.rosterCounts,
    required this.canEdit,
    required this.onOpenDetails,
    required this.onEdit,
    required this.onAdviser,
    required this.onDelete,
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

    final yearLearners = sections.fold<int>(
      0,
      (sum, s) => sum + (s.id == null ? 0 : (rosterCounts[s.id!]?.total ?? 0)),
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
          final wide = c.maxWidth >= 740;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                color: colors.surfaceContainerLowest,
                padding: const EdgeInsets.fromLTRB(18, 14, 16, 12),
                child: Row(
                  children: [
                    IconBadge(Icons.calendar_month_outlined, size: 32),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('School year $schoolYear', style: theme.textTheme.titleMedium),
                          if (yearLearners > 0)
                            Text(
                              '$yearLearners enrolled ${_plural(yearLearners, 'learner')}',
                              style: theme.textTheme.bodySmall?.copyWith(color: colors.onSurfaceVariant),
                            ),
                        ],
                      ),
                    ),
                    StatusChip('${sections.length} ${_plural(sections.length, 'section')}'),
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
                      Expanded(flex: 3, child: Text('SECTION', style: headerStyle)),
                      Expanded(flex: 4, child: Text('ADVISER', style: headerStyle)),
                      SizedBox(
                        width: 112,
                        child: Text('LEARNERS', textAlign: TextAlign.right, style: headerStyle),
                      ),
                      if (canEdit)
                        SizedBox(
                          width: 132,
                          child: Text('ACTIONS', textAlign: TextAlign.right, style: headerStyle),
                        ),
                    ],
                  ),
                ),
                Divider(height: 1, color: colors.outlineVariant.withValues(alpha: 0.45)),
              ],
              for (var i = 0; i < sections.length; i++) ...[
                if (i > 0) Divider(height: 1, color: colors.outlineVariant.withValues(alpha: 0.35)),
                _SectionRow(
                  section: sections[i],
                  schoolName: showSchoolName ? schoolById[sections[i].schoolId]?.schoolName : null,
                  counts: sections[i].id == null
                      ? const _RosterCounts.empty()
                      : (rosterCounts[sections[i].id!] ?? const _RosterCounts.empty()),
                  wide: wide,
                  canEdit: canEdit,
                  onTap: () => onOpenDetails(sections[i]),
                  onEdit: onEdit == null ? null : () => onEdit!(sections[i]),
                  onAdviser: onAdviser == null ? null : () => onAdviser!(sections[i]),
                  onDelete: onDelete == null ? null : () => onDelete!(sections[i]),
                ),
              ],
            ],
          );
        },
      ),
    );
  }
}

class _SectionRow extends StatelessWidget {
  final Section section;
  final String? schoolName;
  final _RosterCounts counts;
  final bool wide;
  final bool canEdit;
  final VoidCallback onTap;
  final VoidCallback? onEdit;
  final VoidCallback? onAdviser;
  final VoidCallback? onDelete;

  const _SectionRow({
    required this.section,
    required this.schoolName,
    required this.counts,
    required this.wide,
    required this.canEdit,
    required this.onTap,
    required this.onEdit,
    required this.onAdviser,
    required this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final adviser = section.adviserName?.trim();
    final hasAdviser = adviser != null && adviser.isNotEmpty;
    final hasAccount = section.adviserUserId != null;

    final sectionSubtitle = [
      'Grade ${section.gradeLevel}',
      if (schoolName != null && schoolName!.trim().isNotEmpty) schoolName!.trim(),
    ].join(' · ');

    final adviserText = hasAdviser ? 'Adviser: $adviser' : 'No adviser assigned';
    final accountChip = hasAccount
        ? const StatusChip('Account linked', tone: StatusTone.good, icon: Icons.verified_user_outlined)
        : hasAdviser
        ? const StatusChip('Name only', tone: StatusTone.neutral)
        : const StatusChip('Unassigned', tone: StatusTone.warn);

    final learnerText = counts.total == 0 ? 'Empty' : '${counts.total}';
    final sexText = counts.total == 0 ? 'No learners' : '${counts.female}F · ${counts.male}M';

    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: EdgeInsets.fromLTRB(18, 11, canEdit ? 12 : 18, 11),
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
                          sectionSubtitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall?.copyWith(color: colors.onSurfaceVariant),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    flex: 4,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          adviserText,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: hasAdviser
                              ? theme.textTheme.bodyMedium
                              : theme.textTheme.bodySmall?.copyWith(
                                  color: colors.onSurfaceVariant.withValues(alpha: 0.75),
                                  fontStyle: FontStyle.italic,
                                ),
                        ),
                        const SizedBox(height: 4),
                        accountChip,
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  SizedBox(
                    width: 112,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          learnerText,
                          style: theme.textTheme.titleSmall?.copyWith(
                            color: counts.total == 0 ? colors.onSurfaceVariant : colors.onSurface,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        Text(
                          sexText,
                          style: theme.textTheme.labelSmall?.copyWith(color: colors.onSurfaceVariant),
                        ),
                      ],
                    ),
                  ),
                  if (canEdit)
                    SizedBox(
                      width: 132,
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: [
                          IconButton(
                            tooltip: 'Assign adviser',
                            visualDensity: VisualDensity.compact,
                            icon: const Icon(Icons.person_outline_rounded, size: 20),
                            onPressed: onAdviser,
                          ),
                          IconButton(
                            tooltip: 'Edit section',
                            visualDensity: VisualDensity.compact,
                            icon: const Icon(Icons.edit_outlined, size: 20),
                            onPressed: onEdit,
                          ),
                          IconButton(
                            tooltip: 'Delete section',
                            visualDensity: VisualDensity.compact,
                            icon: Icon(Icons.delete_outline_rounded, size: 20, color: colors.error),
                            onPressed: onDelete,
                          ),
                        ],
                      ),
                    ),
                ],
              )
            : Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  LetterBadge('G${section.gradeLevel}', size: 36),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                section.sectionName,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Text(
                              counts.total == 0 ? '0 learners' : '${counts.total} ${_plural(counts.total, 'learner')}',
                              style: theme.textTheme.labelSmall?.copyWith(color: colors.onSurfaceVariant),
                            ),
                          ],
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '$sectionSubtitle · $adviserText',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall?.copyWith(color: colors.onSurfaceVariant),
                        ),
                        const SizedBox(height: 6),
                        accountChip,
                      ],
                    ),
                  ),
                  if (canEdit)
                    PopupMenuButton<String>(
                      onSelected: (v) => switch (v) {
                        'edit' => onEdit?.call(),
                        'adviser' => onAdviser?.call(),
                        _ => onDelete?.call(),
                      },
                      itemBuilder: (_) => const [
                        PopupMenuItem(value: 'adviser', child: Text('Assign adviser')),
                        PopupMenuItem(value: 'edit', child: Text('Edit')),
                        PopupMenuItem(value: 'delete', child: Text('Delete')),
                      ],
                    ),
                ],
              ),
      ),
    );
  }
}

bool _hasAdviserName(Section s) => s.adviserName != null && s.adviserName!.trim().isNotEmpty;

int _gradeNum(String g) => int.tryParse(g.trim()) ?? 999;

String _plural(int count, String singular) => count == 1 ? singular : '${singular}s';
