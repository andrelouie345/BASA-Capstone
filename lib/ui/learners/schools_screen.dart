// lib/ui/learners/schools_screen.dart
// Schools (docs/handoff/screens/admin.md, Schools): the schools this user may
// see, presented with a Bento summary, single-school profile or multi-school
// searchable directory with region filters, device roster stats, and a detail
// modal. Adding, editing and deleting are admin-only: the admin build passes a
// [SchoolsEditor] (lib/ui/admin/), so the tutor build never contains them.
import 'package:flutter/material.dart';

import '../../core/models/region.dart';
import '../../core/models/school.dart';
import '../../core/models/section.dart';
import '../common/screen_kit.dart';
import '../dashboard/dashboard_bento.dart';
import '../theme/basa_theme.dart';

/// The admin build's school changes. Each returns true when something changed.
abstract class SchoolsEditor {
  const SchoolsEditor();

  /// Whether the signed-in user may change schools (superadmin).
  bool canEdit(BuildContext context);
  Future<bool> add(BuildContext context);
  Future<bool> edit(BuildContext context, School school);
  Future<bool> delete(BuildContext context, School school);
}

class SchoolsScreen extends StatefulWidget {
  final SchoolsEditor? editor;
  const SchoolsScreen({super.key, this.editor});

  @override
  State<SchoolsScreen> createState() => _SchoolsScreenState();
}

class _SchoolsScreenState extends State<SchoolsScreen> {
  int _reload = 0;
  String _search = '';
  int? _regionFilter;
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

  void _resetFilters() {
    setState(() {
      _regionFilter = null;
      _clearSearch();
    });
  }

  Future<void> _after(Future<bool> change) async {
    if (await change && mounted) setState(() => _reload++);
  }

  List<School> _matching(List<School> items, int? activeRegionId) => items.where((s) {
    if (activeRegionId != null && s.regionId != activeRegionId) return false;
    final region = s.regionId == null ? null : Region.byId(s.regionId!);
    return matchesSearch(_search, [
      s.schoolName,
      s.schoolId,
      s.division,
      region?.code,
      region?.name,
    ]);
  }).toList();

  @override
  Widget build(BuildContext context) {
    final editor = widget.editor;
    final canEdit = editor != null && editor.canEdit(context);
    final wide = isWideScreen(context);
    void add() => _after(editor!.add(context));

    return Scaffold(
      appBar: AppBar(
        title: const Text('Schools'),
        actions: [
          IconButton(
            tooltip: 'Refresh schools',
            icon: const Icon(Icons.refresh_rounded),
            onPressed: () => setState(() => _reload++),
          ),
          if (canEdit && wide) ...[
            const SizedBox(width: 4),
            mainActionButton(onPressed: add, icon: Icons.add, label: 'Add school'),
            const SizedBox(width: 8),
          ],
        ],
      ),
      floatingActionButton: canEdit && !wide ? mainActionFab(onPressed: add, icon: Icons.add, label: 'Add school') : null,
      body: PageBody(
        maxWidth: 1180,
        children: [
          LoadView<_SchoolsViewData>(
            where: 'SchoolsScreen',
            reloadKey: _reload,
            loadingLabel: 'Loading schools…',
            load: (vms) async {
              final offline = vms.auth.isOffline;
              final List<School> schools;
              if (offline) {
                schools = await vms.school.localSchools();
              } else {
                await vms.school.loadAll();
                schools = List.of(vms.school.items);
              }
              schools.sort((a, b) => a.schoolName.toLowerCase().compareTo(b.schoolName.toLowerCase()));

              final statsBySchoolId = <int, _SchoolDeviceStats>{};
              try {
                final sections = await vms.section.localSections();
                final bySchool = <int, List<Section>>{};
                for (final sec in sections) {
                  bySchool.putIfAbsent(sec.schoolId, () => []).add(sec);
                }
                for (final entry in bySchool.entries) {
                  final years = <String>{};
                  final studentIds = <int>{};
                  var unkeyedStudents = 0;
                  for (final sec in entry.value) {
                    years.add(sec.schoolYear);
                    final secId = sec.id;
                    if (secId == null) continue;
                    try {
                      final students = await vms.student.localStudents(secId);
                      for (final st in students) {
                        if (st.id != null) {
                          studentIds.add(st.id!);
                        } else {
                          unkeyedStudents++;
                        }
                      }
                    } catch (_) {}
                  }
                  statsBySchoolId[entry.key] = _SchoolDeviceStats(
                    sectionCount: entry.value.length,
                    learnerCount: studentIds.length + unkeyedStudents,
                    yearCount: years.length,
                  );
                }
              } catch (_) {}

              return _SchoolsViewData(
                schools: schools,
                statsBySchoolId: statsBySchoolId,
                offline: offline,
              );
            },
            builder: (context, data, _) {
              final items = data.schools;
              if (items.isEmpty) {
                return Card(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 32),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        EmptyNote(
                          data.offline
                              ? 'No schools on this device yet. Connect and download data first.'
                              : 'No schools to show.',
                          icon: data.offline ? Icons.cloud_download_outlined : Icons.school_outlined,
                        ),
                        if (canEdit && !data.offline) ...[
                          const SizedBox(height: 12),
                          FilledButton.icon(
                            onPressed: add,
                            icon: const Icon(Icons.add),
                            label: const Text('Add school'),
                          ),
                        ],
                      ],
                    ),
                  ),
                );
              }

              if (items.length == 1) {
                final single = items.first;
                final stats = single.id == null
                    ? const _SchoolDeviceStats.empty()
                    : (data.statsBySchoolId[single.id!] ?? const _SchoolDeviceStats.empty());
                return _SingleSchoolView(
                  school: single,
                  stats: stats,
                  offline: data.offline,
                  canEdit: canEdit,
                  onEdit: canEdit ? () => _after(editor.edit(context, single)) : null,
                  onDelete: canEdit ? () => _after(editor.delete(context, single)) : null,
                );
              }

              final regionIds = items.map((s) => s.regionId).whereType<int>().toSet().toList()..sort();
              final regions = [
                for (final id in regionIds) ?Region.byId(id),
              ];
              final activeRegionId = regionIds.contains(_regionFilter) ? _regionFilter : null;
              final divisions = items
                  .map((s) => s.division?.trim())
                  .whereType<String>()
                  .where((d) => d.isNotEmpty)
                  .toSet();
              final missingRegion = items.where((s) => s.regionId == null).length;

              final totalSections = data.statsBySchoolId.values.fold<int>(0, (sum, st) => sum + st.sectionCount);
              final totalLearners = data.statsBySchoolId.values.fold<int>(0, (sum, st) => sum + st.learnerCount);

              final filtered = _matching(items, activeRegionId);
              final hasActiveFilters = activeRegionId != null || _search.trim().isNotEmpty;

              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _SchoolsIdentityBanner(
                    eyebrow: 'SCHOOL DIRECTORY',
                    title: 'Registered Schools',
                    subtitle: [
                      '${items.length} ${_plural(items.length, 'school')}',
                      '${regionIds.length} ${_plural(regionIds.length, 'region')}',
                      '${divisions.length} ${_plural(divisions.length, 'division')}',
                    ].join(' · '),
                    trailing: data.offline
                        ? const StatusChip('Offline copy', tone: StatusTone.warn, icon: Icons.cloud_off_outlined)
                        : null,
                  ),
                  const SizedBox(height: 12),
                  BentoGrid(
                    desktopColumns: 3,
                    tabletColumns: 3,
                    phoneColumns: 1,
                    children: [
                      BentoKpiTile(
                        eyebrow: 'Schools',
                        value: '${items.length}',
                        subtitle: regionIds.isEmpty
                            ? 'No regions assigned yet'
                            : 'Across ${regionIds.length} ${_plural(regionIds.length, 'region')}',
                        icon: Icons.school_outlined,
                      ),
                      BentoKpiTile(
                        eyebrow: 'Divisions',
                        value: '${divisions.length}',
                        subtitle: missingRegion > 0
                            ? '$missingRegion ${_plural(missingRegion, 'school')} missing region'
                            : 'All schools assigned to a region',
                        icon: Icons.map_outlined,
                      ),
                      BentoKpiTile(
                        eyebrow: 'On this device',
                        value: '$totalSections ${_plural(totalSections, 'section')}',
                        subtitle: totalLearners == 0
                            ? 'No local learners synced yet'
                            : '$totalLearners ${_plural(totalLearners, 'learner')} in local roster',
                        icon: Icons.devices_outlined,
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  _SchoolsToolbarCard(
                    searchController: _searchController,
                    searchText: _search,
                    onSearchChanged: (v) => setState(() => _search = v),
                    onClearSearch: () => setState(_clearSearch),
                    regions: regions,
                    activeRegionId: activeRegionId,
                    onRegionSelected: (id) => setState(() => _regionFilter = id),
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
                            const EmptyNote('No schools match your current filters.', icon: Icons.search_off_rounded),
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
                    _SchoolsDirectoryCard(
                      schools: filtered,
                      totalCount: items.length,
                      statsBySchoolId: data.statsBySchoolId,
                      canEdit: canEdit,
                      onOpenDetails: (s) => _showSchoolDetails(
                        context,
                        school: s,
                        stats: s.id == null
                            ? const _SchoolDeviceStats.empty()
                            : (data.statsBySchoolId[s.id!] ?? const _SchoolDeviceStats.empty()),
                        canEdit: canEdit,
                        editor: editor,
                      ),
                      onEdit: canEdit ? (s) => _after(editor.edit(context, s)) : null,
                      onDelete: canEdit ? (s) => _after(editor.delete(context, s)) : null,
                    ),
                  if (canEdit && !wide) const SizedBox(height: 72),
                ],
              );
            },
          ),
        ],
      ),
    );
  }

  Future<void> _showSchoolDetails(
    BuildContext context, {
    required School school,
    required _SchoolDeviceStats stats,
    required bool canEdit,
    required SchoolsEditor? editor,
  }) async {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final region = school.regionId == null ? null : Region.byId(school.regionId!);
    final division = school.division?.trim();
    final hasDivision = division != null && division.isNotEmpty;

    await showDialog<void>(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        titlePadding: const EdgeInsets.fromLTRB(24, 22, 24, 8),
        title: Row(
          children: [
            const IconBadge(Icons.school_outlined, size: 42),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(school.schoolName, style: theme.textTheme.titleLarge),
                  Text(
                    'DepEd School ID ${school.schoolId}',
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
                eyebrow: 'SCHOOL DETAILS',
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    InfoRow('School name', school.schoolName),
                    InfoRow('DepEd School ID', school.schoolId),
                    InfoRow('Region', region == null ? 'Not assigned' : '${region.code} — ${region.name}'),
                    InfoRow('Division', hasDivision ? division : 'Not set'),
                  ],
                ),
              ),
              const SizedBox(height: 10),
              BentoCard(
                surface: BentoSurface.subtle,
                eyebrow: 'ON THIS DEVICE',
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    InfoRow(
                      'Sections synced',
                      stats.sectionCount == 0
                          ? '0 sections on this device'
                          : '${stats.sectionCount} ${_plural(stats.sectionCount, 'section')}'
                              '${stats.yearCount > 0 ? ' (${stats.yearCount} ${_plural(stats.yearCount, 'school year')})' : ''}',
                    ),
                    InfoRow(
                      'Learners synced',
                      stats.learnerCount == 0
                          ? '0 learners on this device'
                          : '${stats.learnerCount} ${_plural(stats.learnerCount, 'learner')}',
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
                _after(editor.delete(context, school));
              },
              icon: Icon(Icons.delete_outline_rounded, size: 18, color: colors.error),
              label: Text('Delete', style: TextStyle(color: colors.error)),
            ),
            TextButton.icon(
              onPressed: () {
                Navigator.of(dialogCtx).pop();
                _after(editor.edit(context, school));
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

class _SchoolsViewData {
  final List<School> schools;
  final Map<int, _SchoolDeviceStats> statsBySchoolId;
  final bool offline;

  const _SchoolsViewData({
    required this.schools,
    required this.statsBySchoolId,
    required this.offline,
  });
}

class _SchoolDeviceStats {
  final int sectionCount;
  final int learnerCount;
  final int yearCount;

  const _SchoolDeviceStats({
    required this.sectionCount,
    required this.learnerCount,
    required this.yearCount,
  });

  const _SchoolDeviceStats.empty() : sectionCount = 0, learnerCount = 0, yearCount = 0;
}

class _SingleSchoolView extends StatelessWidget {
  final School school;
  final _SchoolDeviceStats stats;
  final bool offline;
  final bool canEdit;
  final VoidCallback? onEdit;
  final VoidCallback? onDelete;

  const _SingleSchoolView({
    required this.school,
    required this.stats,
    required this.offline,
    required this.canEdit,
    this.onEdit,
    this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final region = school.regionId == null ? null : Region.byId(school.regionId!);
    final division = school.division?.trim();
    final hasDivision = division != null && division.isNotEmpty;
    final hierarchy = schoolHierarchyPath(school);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _SchoolsIdentityBanner(
          eyebrow: hierarchy.isNotEmpty ? hierarchy : 'ASSIGNED SCHOOL',
          title: school.schoolName,
          subtitle: [
            'DepEd School ID ${school.schoolId}',
            if (region != null) region.name,
          ].join(' · '),
          trailing: offline
              ? const StatusChip('Offline copy', tone: StatusTone.warn, icon: Icons.cloud_off_outlined)
              : StatusChip('ID ${school.schoolId}', icon: Icons.badge_outlined, shrink: true),
        ),
        const SizedBox(height: 12),
        BentoGrid(
          desktopColumns: 3,
          tabletColumns: 3,
          phoneColumns: 1,
          children: [
            BentoKpiTile(
              eyebrow: 'DepEd School ID',
              value: school.schoolId,
              subtitle: region != null ? '${region.code} · ${region.name}' : 'Region not assigned',
              icon: Icons.badge_outlined,
            ),
            BentoKpiTile(
              eyebrow: 'Synced sections',
              value: '${stats.sectionCount}',
              subtitle: stats.yearCount == 0
                  ? 'No sections on this device yet'
                  : 'Across ${stats.yearCount} ${_plural(stats.yearCount, 'school year')}',
              icon: Icons.class_outlined,
            ),
            BentoKpiTile(
              eyebrow: 'Synced learners',
              value: '${stats.learnerCount}',
              subtitle: stats.learnerCount == 0 ? 'No learners on this device yet' : 'Active in local copy',
              icon: Icons.groups_2_outlined,
            ),
          ],
        ),
        const SizedBox(height: 12),
        BentoCard(
          eyebrow: 'SCHOOL PROFILE',
          title: 'Registration & Location',
          icon: Icons.account_balance_outlined,
          trailing: canEdit
              ? Wrap(
                  spacing: 6,
                  children: [
                    OutlinedButton.icon(
                      onPressed: onEdit,
                      icon: const Icon(Icons.edit_outlined, size: 18),
                      label: const Text('Edit'),
                    ),
                    IconButton(
                      tooltip: 'Delete school',
                      icon: Icon(Icons.delete_outline_rounded, color: colors.error),
                      onPressed: onDelete,
                    ),
                  ],
                )
              : null,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Divider(height: 1, color: colors.outlineVariant.withValues(alpha: 0.45)),
              const SizedBox(height: 10),
              InfoRow('School name', school.schoolName),
              InfoRow('DepEd School ID', school.schoolId),
              InfoRow('Region', region == null ? 'Not assigned' : '${region.code} — ${region.name}'),
              InfoRow('Division', hasDivision ? division : 'Not set'),
              InfoRow(
                'Device data',
                stats.sectionCount == 0 && stats.learnerCount == 0
                    ? 'Nothing synced to this device yet'
                    : '${stats.sectionCount} ${_plural(stats.sectionCount, 'section')} · '
                        '${stats.learnerCount} ${_plural(stats.learnerCount, 'learner')}',
              ),
              if (!canEdit) ...[
                const SizedBox(height: 10),
                Text(
                  'School ID, region, and registration changes are managed by the regional superadmin.',
                  style: theme.textTheme.bodySmall?.copyWith(color: colors.onSurfaceVariant),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

class _SchoolsIdentityBanner extends StatelessWidget {
  final String eyebrow;
  final String title;
  final String subtitle;
  final Widget? trailing;

  const _SchoolsIdentityBanner({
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
          final stackTrailing = trailing != null && c.maxWidth < 600;
          final headerRow = Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              const IconBadge(Icons.school_outlined, size: 42),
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
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [headerRow, const SizedBox(height: 10), trailing!],
          );
        },
      ),
    );
  }
}

class _SchoolsToolbarCard extends StatelessWidget {
  final TextEditingController searchController;
  final String searchText;
  final ValueChanged<String> onSearchChanged;
  final VoidCallback onClearSearch;
  final List<Region> regions;
  final int? activeRegionId;
  final ValueChanged<int?> onRegionSelected;
  final bool hasActiveFilters;
  final VoidCallback onResetFilters;

  const _SchoolsToolbarCard({
    required this.searchController,
    required this.searchText,
    required this.onSearchChanged,
    required this.onClearSearch,
    required this.regions,
    required this.activeRegionId,
    required this.onRegionSelected,
    required this.hasActiveFilters,
    required this.onResetFilters,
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
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: searchController,
                  decoration: InputDecoration(
                    prefixIcon: const Icon(Icons.search_rounded, size: 18),
                    labelText: 'Search name, ID, or division',
                    suffixIcon: searchText.isEmpty
                        ? null
                        : IconButton(
                            tooltip: 'Clear search',
                            icon: const Icon(Icons.close_rounded, size: 18),
                            onPressed: onClearSearch,
                          ),
                  ),
                  onChanged: onSearchChanged,
                ),
              ),
              if (hasActiveFilters) ...[
                const SizedBox(width: 8),
                TextButton.icon(
                  onPressed: onResetFilters,
                  icon: const Icon(Icons.filter_alt_off_outlined, size: 18),
                  label: const Text('Reset'),
                ),
              ],
            ],
          ),
          if (regions.length > 1) ...[
            const SizedBox(height: 10),
            Divider(height: 1, color: colors.outlineVariant.withValues(alpha: 0.45)),
            const SizedBox(height: 10),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                ChoiceChip(
                  label: const Text('All regions'),
                  selected: activeRegionId == null,
                  visualDensity: VisualDensity.compact,
                  onSelected: (_) => onRegionSelected(null),
                ),
                for (final r in regions)
                  ChoiceChip(
                    label: Text(r.code),
                    tooltip: r.name,
                    selected: activeRegionId == r.id,
                    visualDensity: VisualDensity.compact,
                    onSelected: (_) => onRegionSelected(activeRegionId == r.id ? null : r.id),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _SchoolsDirectoryCard extends StatelessWidget {
  final List<School> schools;
  final int totalCount;
  final Map<int, _SchoolDeviceStats> statsBySchoolId;
  final bool canEdit;
  final ValueChanged<School> onOpenDetails;
  final ValueChanged<School>? onEdit;
  final ValueChanged<School>? onDelete;

  const _SchoolsDirectoryCard({
    required this.schools,
    required this.totalCount,
    required this.statsBySchoolId,
    required this.canEdit,
    required this.onOpenDetails,
    required this.onEdit,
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
    final showingLabel = schools.length == totalCount
        ? '$totalCount ${_plural(totalCount, 'school')}'
        : '${schools.length} of $totalCount';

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
                    const IconBadge(Icons.account_balance_outlined, size: 32),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text('Schools Directory', style: theme.textTheme.titleMedium),
                    ),
                    StatusChip(showingLabel),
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
                      Expanded(flex: 4, child: Text('SCHOOL', style: headerStyle)),
                      Expanded(flex: 3, child: Text('REGION & DIVISION', style: headerStyle)),
                      SizedBox(
                        width: 120,
                        child: Text('ON DEVICE', textAlign: TextAlign.right, style: headerStyle),
                      ),
                      if (canEdit)
                        SizedBox(
                          width: 96,
                          child: Text('ACTIONS', textAlign: TextAlign.right, style: headerStyle),
                        ),
                    ],
                  ),
                ),
                Divider(height: 1, color: colors.outlineVariant.withValues(alpha: 0.45)),
              ],
              for (var i = 0; i < schools.length; i++) ...[
                if (i > 0) Divider(height: 1, color: colors.outlineVariant.withValues(alpha: 0.35)),
                _SchoolRow(
                  school: schools[i],
                  stats: schools[i].id == null
                      ? const _SchoolDeviceStats.empty()
                      : (statsBySchoolId[schools[i].id!] ?? const _SchoolDeviceStats.empty()),
                  wide: wide,
                  canEdit: canEdit,
                  onTap: () => onOpenDetails(schools[i]),
                  onEdit: onEdit == null ? null : () => onEdit!(schools[i]),
                  onDelete: onDelete == null ? null : () => onDelete!(schools[i]),
                ),
              ],
            ],
          );
        },
      ),
    );
  }
}

class _SchoolRow extends StatelessWidget {
  final School school;
  final _SchoolDeviceStats stats;
  final bool wide;
  final bool canEdit;
  final VoidCallback onTap;
  final VoidCallback? onEdit;
  final VoidCallback? onDelete;

  const _SchoolRow({
    required this.school,
    required this.stats,
    required this.wide,
    required this.canEdit,
    required this.onTap,
    required this.onEdit,
    required this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final region = school.regionId == null ? null : Region.byId(school.regionId!);
    final division = school.division?.trim();
    final hasDivision = division != null && division.isNotEmpty;

    final regionLabel = region == null ? 'Region not set' : '${region.code} · ${region.name}';
    final divisionLabel = hasDivision ? division : 'Division not set';

    final sectionText = stats.sectionCount == 0
        ? 'No local data'
        : '${stats.sectionCount} ${_plural(stats.sectionCount, 'section')}';
    final learnerText = stats.learnerCount == 0
        ? '0 learners'
        : '${stats.learnerCount} ${_plural(stats.learnerCount, 'learner')}';

    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: EdgeInsets.fromLTRB(18, 12, canEdit ? 12 : 18, 12),
        child: wide
            ? Row(
                children: [
                  LetterBadge(initialOf(school.schoolName), size: 36),
                  const SizedBox(width: 12),
                  Expanded(
                    flex: 4,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          school.schoolName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
                        ),
                        const SizedBox(height: 4),
                        StatusChip('ID ${school.schoolId}', shrink: true),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    flex: 3,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          regionLabel,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: region != null
                              ? theme.textTheme.bodyMedium
                              : theme.textTheme.bodySmall?.copyWith(
                                  color: colors.onSurfaceVariant.withValues(alpha: 0.75),
                                  fontStyle: FontStyle.italic,
                                ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          divisionLabel,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: hasDivision ? colors.onSurfaceVariant : colors.onSurfaceVariant.withValues(alpha: 0.7),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  SizedBox(
                    width: 120,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          sectionText,
                          style: theme.textTheme.titleSmall?.copyWith(
                            color: stats.sectionCount == 0 ? colors.onSurfaceVariant : colors.onSurface,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        Text(
                          learnerText,
                          style: theme.textTheme.labelSmall?.copyWith(color: colors.onSurfaceVariant),
                        ),
                      ],
                    ),
                  ),
                  if (canEdit)
                    SizedBox(
                      width: 96,
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: [
                          IconButton(
                            tooltip: 'Edit school',
                            visualDensity: VisualDensity.compact,
                            icon: const Icon(Icons.edit_outlined, size: 20),
                            onPressed: onEdit,
                          ),
                          IconButton(
                            tooltip: 'Delete school',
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
                  LetterBadge(initialOf(school.schoolName), size: 36),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          school.schoolName,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          [
                            region?.code ?? 'No region',
                            if (hasDivision) division,
                          ].join(' · '),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall?.copyWith(color: colors.onSurfaceVariant),
                        ),
                        const SizedBox(height: 6),
                        Wrap(
                          spacing: 6,
                          runSpacing: 4,
                          children: [
                            StatusChip('ID ${school.schoolId}', shrink: true),
                            if (stats.sectionCount > 0) ...[
                              StatusChip(
                                '${stats.sectionCount} ${_plural(stats.sectionCount, 'section')}',
                                tone: StatusTone.good,
                                shrink: true,
                              ),
                              StatusChip(learnerText, shrink: true),
                            ],
                          ],
                        ),
                      ],
                    ),
                  ),
                  if (canEdit)
                    PopupMenuButton<String>(
                      onSelected: (v) => v == 'edit' ? onEdit?.call() : onDelete?.call(),
                      itemBuilder: (_) => const [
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

String _plural(int count, String singular) => count == 1 ? singular : '${singular}s';
