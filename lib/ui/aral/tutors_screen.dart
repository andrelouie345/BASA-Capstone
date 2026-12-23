// lib/ui/aral/tutors_screen.dart
// ARAL Tutors — Tutor Workload & Class-Assignment Directory (docs/handoff/screens/aral.md):
// - Standardized school hierarchy header, school-year switcher, and Excel-only
//   export (TableExportViewModel.xlsx).
// - Consistent horizontal split BasaDistributionSummaryCard matching Phil-IRI,
//   CRLA, GST, and ARAL Roster dashboards.
// - Static sticky desktop viewport (>= 860x520) with Master-Detail split:
//   searchable/filterable/sortable Tutor Directory on the left (paginated 10/page)
//   and live Selected Tutor Workload Dossier on the right (real session metrics
//   from AralSessionViewModel.tutorSummary + assigned ARAL classes with seat
//   utilization and 1-click Open class navigation).
// - Clean vertical scroll + bottom-sheet dossier on phones, full light & dark
//   colorScheme support, and strict tutor-build safety (no admin imports).
import 'package:flutter/material.dart';

import '../../core/models/aral_class.dart';
import '../../core/models/export_table.dart';
import '../../core/models/school.dart';
import '../../core/models/user.dart';
import '../../core/models/user_role.dart';
import '../../viewmodels/aral_session_viewmodel.dart' show AralTutorSummary;
import '../common/screen_kit.dart';
import '../common/signed_in_user.dart';
import '../dashboard/dashboard_bento.dart' show schoolHierarchyPath;
import '../theme/basa_theme.dart';
import 'aral_common.dart';
import 'classes_screen.dart' show AralClassScreen;

enum _TutorStatusFilter {
  all('All'),
  teaching('Teaching'),
  noClass('No class');

  final String label;
  const _TutorStatusFilter(this.label);
}

enum _TutorSort {
  name('Name (A–Z)'),
  learners('Most learners'),
  classes('Most classes');

  final String label;
  const _TutorSort(this.label);
}

class _TutorClassLoad {
  final AralClass aralClass;
  final int activeLearners;

  const _TutorClassLoad({
    required this.aralClass,
    required this.activeLearners,
  });
}

class _TutorWorkloadEntry {
  final User tutor;
  final int classCount;
  final int activeLearners;
  final List<_TutorClassLoad> classes;
  final AralTutorSummary? summary;
  final bool detailsRestricted;

  const _TutorWorkloadEntry({
    required this.tutor,
    required this.classCount,
    required this.activeLearners,
    required this.classes,
    required this.summary,
    required this.detailsRestricted,
  });

  String get displayName => tutor.fullName.trim().isEmpty ? tutor.email : tutor.fullName.trim();
  bool get isTeaching => classCount > 0;

  String? get tutorTypeLabel => switch (tutor.tutorType) {
    TutorType.internal => 'Internal',
    TutorType.external => 'External',
    null => null,
  };
}

class _TutorsPayload {
  final List<String> years;
  final String? activeYear;
  final School? school;
  final int classMax;
  final List<_TutorWorkloadEntry> entries;

  const _TutorsPayload({
    required this.years,
    required this.activeYear,
    required this.school,
    required this.classMax,
    required this.entries,
  });
}

/// Tutors (docs/handoff/screens/aral.md): the school's tutors with their
/// classes, active learners, session activity, and class-capacity breakdown.
class AralTutorsScreen extends StatefulWidget {
  const AralTutorsScreen({super.key});

  @override
  State<AralTutorsScreen> createState() => _AralTutorsScreenState();
}

class _AralTutorsScreenState extends State<AralTutorsScreen> {
  static const int _pageSize = 10;

  String? _selectedYear;
  String? _selectedTutorId;
  String _search = '';
  _TutorStatusFilter _statusFilter = _TutorStatusFilter.all;
  _TutorSort _sort = _TutorSort.name;
  int _page = 0;
  int _reload = 0;
  bool _exporting = false;

  final TextEditingController _searchController = TextEditingController();
  final ScrollController _dirScroll = ScrollController();
  final ScrollController _detailScroll = ScrollController();

  @override
  void dispose() {
    _searchController.dispose();
    _dirScroll.dispose();
    _detailScroll.dispose();
    super.dispose();
  }

  void _scrollDirTop() {
    if (_dirScroll.hasClients) _dirScroll.jumpTo(0);
  }

  void _scrollDetailTop() {
    if (_detailScroll.hasClients) _detailScroll.jumpTo(0);
  }

  void _clearSearch() {
    _searchController.clear();
    _search = '';
    _page = 0;
  }

  List<_TutorWorkloadEntry> _applyFilterAndSort(List<_TutorWorkloadEntry> all) {
    final filtered = [
      for (final e in all)
        if (_matchesStatus(e) &&
            matchesSearch(_search, [
              e.displayName,
              e.tutor.email,
              e.tutorTypeLabel,
              for (final c in e.classes) c.aralClass.className,
            ]))
          e,
    ];
    filtered.sort((a, b) {
      int cmp;
      switch (_sort) {
        case _TutorSort.name:
          cmp = a.displayName.toLowerCase().compareTo(b.displayName.toLowerCase());
        case _TutorSort.learners:
          cmp = b.activeLearners.compareTo(a.activeLearners);
        case _TutorSort.classes:
          cmp = b.classCount.compareTo(a.classCount);
      }
      if (cmp == 0) {
        cmp = a.displayName.toLowerCase().compareTo(b.displayName.toLowerCase());
      }
      return cmp;
    });
    return filtered;
  }

  bool _matchesStatus(_TutorWorkloadEntry e) => switch (_statusFilter) {
    _TutorStatusFilter.all => true,
    _TutorStatusFilter.teaching => e.isTeaching,
    _TutorStatusFilter.noClass => !e.isTeaching,
  };

  Future<void> _openClass(int classId) async {
    await Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => AralClassScreen(classId: classId)),
    );
    if (mounted) setState(() => _reload++);
  }

  Future<void> _exportExcel({
    required _TutorsPayload payload,
    required List<_TutorWorkloadEntry> rows,
  }) async {
    if (_exporting) return;
    if (rows.isEmpty) {
      showNote(context, 'Nothing to export for the current filters.');
      return;
    }
    final tableExport = vmsOf(context).tableExport;
    final filters = <String>[
      if (_statusFilter != _TutorStatusFilter.all) 'Status: ${_statusFilter.label}',
      if (_search.trim().isNotEmpty) 'Search: ${_search.trim()}',
      'Sort: ${_sort.label}',
    ];
    final table = ExportTable(
      'ARAL Tutors',
      school: payload.school?.schoolName,
      schoolYear: payload.activeYear,
      filters: filters,
      columns: const [
        ExportColumn('Tutor Name'),
        ExportColumn('Email'),
        ExportColumn('Tutor Type'),
        ExportColumn('Status'),
        ExportColumn('Classes', kind: ExportColumnKind.number),
        ExportColumn('Active Learners', kind: ExportColumnKind.number),
        ExportColumn('Sessions Held', kind: ExportColumnKind.number),
        ExportColumn('Minutes Logged', kind: ExportColumnKind.number),
        ExportColumn('Attendance %', kind: ExportColumnKind.number),
      ],
      rows: [
        for (final e in rows)
          [
            e.displayName,
            e.tutor.email,
            e.tutorTypeLabel ?? '',
            e.isTeaching ? 'Teaching' : 'No class',
            e.classCount,
            e.activeLearners,
            e.summary?.sessions,
            e.summary?.totalMinutes,
            e.summary?.attendance.rate == null ? null : (e.summary!.attendance.rate! * 100).round(),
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
      where: 'AralTutorsScreen.exportExcel',
    );
    if (!mounted) return;
    setState(() => _exporting = false);
    if (path != null) await showSaved(context, path);
  }

  void _showMobileDossier(
    BuildContext context, {
    required _TutorWorkloadEntry entry,
    required int classMax,
    required String schoolYear,
  }) {
    final colors = Theme.of(context).colorScheme;
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: colors.surfaceContainerLowest,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (sheetCtx) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.78,
        minChildSize: 0.45,
        maxChildSize: 0.94,
        builder: (context, controller) => Column(
          children: [
            const SizedBox(height: 10),
            Container(
              width: 38,
              height: 4,
              decoration: BoxDecoration(
                color: colors.outlineVariant,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            const SizedBox(height: 6),
            Expanded(
              child: SingleChildScrollView(
                controller: controller,
                padding: const EdgeInsets.fromLTRB(18, 10, 18, 24),
                child: _TutorDossierContent(
                  entry: entry,
                  classMax: classMax,
                  schoolYear: schoolYear,
                  onOpenClass: (classId) {
                    Navigator.of(sheetCtx).pop();
                    _openClass(classId);
                  },
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final schoolId = mySchoolId(context);
    final me = vmsOf(context).auth.currentUser;

    return Scaffold(
      appBar: AppBar(
        title: const Text('ARAL tutors'),
        actions: [
          IconButton(
            tooltip: 'Refresh',
            icon: const Icon(Icons.refresh_rounded),
            onPressed: () => setState(() => _reload++),
          ),
        ],
      ),
      body: schoolId == null
          ? const PageBody(children: [NeedsSchoolNote()])
          : LayoutBuilder(
              builder: (context, viewport) {
                final lockViewport = viewport.maxWidth >= 860 && viewport.maxHeight >= 520;

                return LoadView<_TutorsPayload>(
                  where: 'AralTutors',
                  reloadKey: '$schoolId-$_selectedYear-$_reload',
                  loadingLabel: 'Loading ARAL tutors…',
                  load: (vms) async {
                    var years = await vms.dashboard.schoolYears();
                    if (years.isEmpty) {
                      final secs = await vms.section.localSections();
                      years = secs.map((s) => s.schoolYear).toSet().toList()..sort((a, b) => b.compareTo(a));
                    }

                    School? school;
                    try {
                      final schools = await vms.school.localSchools();
                      school = schools.where((s) => s.id == schoolId).firstOrNull;
                    } catch (_) {}

                    final activeYear = (_selectedYear != null && years.contains(_selectedYear))
                        ? _selectedYear
                        : (years.isEmpty ? null : years.first);

                    int classMax = 15;
                    try {
                      classMax = await vms.aralClass.classMax(schoolId);
                    } catch (_) {}

                    if (activeYear == null) {
                      return _TutorsPayload(
                        years: years,
                        activeYear: null,
                        school: school,
                        classMax: classMax,
                        entries: const [],
                      );
                    }

                    final rawTutors = await vms.aral.tutors(schoolId: schoolId, schoolYear: activeYear);

                    List<AralClass> visibleClasses = const [];
                    try {
                      visibleClasses = await vms.aralClass.classes(schoolId: schoolId, schoolYear: activeYear);
                    } catch (_) {}

                    final classesByTutor = <String, List<_TutorClassLoad>>{};
                    for (final c in visibleClasses) {
                      final tid = c.tutorId;
                      if (tid == null || c.id == null) continue;
                      var count = 0;
                      try {
                        count = await vms.aralClass.activeCount(c.id!);
                      } catch (_) {}
                      (classesByTutor[tid] ??= []).add(_TutorClassLoad(aralClass: c, activeLearners: count));
                    }
                    for (final list in classesByTutor.values) {
                      list.sort((a, b) {
                        final g = a.aralClass.gradeLevel.compareTo(b.aralClass.gradeLevel);
                        if (g != 0) return g;
                        return a.aralClass.className.toLowerCase().compareTo(b.aralClass.className.toLowerCase());
                      });
                    }

                    final entries = <_TutorWorkloadEntry>[];
                    for (final t in rawTutors) {
                      final restricted = me?.role == UserRole.tutor && me?.id != t.tutor.id;
                      AralTutorSummary? summary;
                      if (!restricted) {
                        try {
                          summary = await vms.aralSession.tutorSummary(
                            tutorId: t.tutor.id,
                            schoolYear: activeYear,
                          );
                        } catch (_) {}
                      }
                      entries.add(_TutorWorkloadEntry(
                        tutor: t.tutor,
                        classCount: t.classes,
                        activeLearners: t.activeLearners,
                        classes: classesByTutor[t.tutor.id] ?? const [],
                        summary: summary,
                        detailsRestricted: restricted,
                      ));
                    }

                    return _TutorsPayload(
                      years: years,
                      activeYear: activeYear,
                      school: school,
                      classMax: classMax,
                      entries: entries,
                    );
                  },
                  builder: (context, payload, _) {
                    final hierarchy = payload.school != null
                        ? _schoolEyebrow(payload.school!)
                        : 'ARAL READING · TUTOR WORKLOAD DIRECTORY';

                    if (payload.activeYear == null) {
                      return PageBody(
                        maxWidth: 1220,
                        children: [
                          _TutorsHeader(
                            hierarchy: hierarchy,
                            years: payload.years,
                            activeYear: null,
                            onYearChanged: null,
                            exportButton: null,
                          ),
                          const SizedBox(height: 16),
                          const EmptyNote(
                            'No school years on this device yet. Download the latest data first.',
                            icon: Icons.calendar_today_outlined,
                          ),
                        ],
                      );
                    }

                    final allEntries = payload.entries;
                    final totalTutors = allEntries.length;
                    final teachingCount = allEntries.where((e) => e.isTeaching).length;
                    final noClassCount = totalTutors - teachingCount;
                    final totalClasses = allEntries.fold<int>(0, (n, e) => n + e.classCount);
                    final totalLearners = allEntries.fold<int>(0, (n, e) => n + e.activeLearners);
                    final hasSummary = allEntries.any((e) => e.summary != null);
                    final totalSessions = allEntries.fold<int>(0, (n, e) => n + (e.summary?.sessions ?? 0));
                    final overCapCount = allEntries.fold<int>(
                      0,
                      (n, e) => n + e.classes.where((c) => c.activeLearners > payload.classMax).length,
                    );

                    final filtered = _applyFilterAndSort(allEntries);
                    final totalPages = filtered.isEmpty ? 1 : ((filtered.length - 1) ~/ _pageSize) + 1;
                    final safePage = _page.clamp(0, totalPages - 1);
                    final startIdx = safePage * _pageSize;
                    final endIdx = (startIdx + _pageSize).clamp(0, filtered.length);
                    final pageItems = filtered.isEmpty
                        ? const <_TutorWorkloadEntry>[]
                        : filtered.sublist(startIdx, endIdx);

                    _TutorWorkloadEntry? selectedEntry;
                    if (_selectedTutorId != null) {
                      selectedEntry = filtered.where((e) => e.tutor.id == _selectedTutorId).firstOrNull;
                    }
                    selectedEntry ??= pageItems.firstOrNull ?? filtered.firstOrNull;

                    final header = _TutorsHeader(
                      hierarchy: hierarchy,
                      years: payload.years,
                      activeYear: payload.activeYear,
                      onYearChanged: (y) {
                        setState(() {
                          _selectedYear = y;
                          _selectedTutorId = null;
                          _page = 0;
                          _clearSearch();
                        });
                        _scrollDirTop();
                        _scrollDetailTop();
                      },
                      exportButton: _TutorsExportButton(
                        exporting: _exporting,
                        enabled: filtered.isNotEmpty,
                        onPressed: () => _exportExcel(payload: payload, rows: filtered),
                      ),
                    );

                    final summaryCard = _TutorsSummaryCard(
                      totalTutors: totalTutors,
                      teachingCount: teachingCount,
                      noClassCount: noClassCount,
                      totalClasses: totalClasses,
                      totalLearners: totalLearners,
                      totalSessions: hasSummary ? totalSessions : null,
                      classMax: payload.classMax,
                      overCapCount: overCapCount,
                      onSelectFilter: (f) {
                        setState(() {
                          _statusFilter = f;
                          _page = 0;
                        });
                        _scrollDirTop();
                      },
                    );

                    if (allEntries.isEmpty) {
                      return PageBody(
                        maxWidth: 1220,
                        children: [
                          header,
                          const SizedBox(height: 12),
                          summaryCard,
                          const SizedBox(height: 16),
                          const EmptyNote('No tutors at this school.', icon: Icons.badge_outlined),
                        ],
                      );
                    }

                    final directory = _TutorDirectoryPane(
                      fillHeight: lockViewport,
                      scrollController: lockViewport ? _dirScroll : null,
                      searchController: _searchController,
                      search: _search,
                      onSearchChanged: (v) {
                        setState(() {
                          _search = v;
                          _page = 0;
                        });
                        _scrollDirTop();
                      },
                      onClearSearch: () {
                        setState(_clearSearch);
                        _scrollDirTop();
                      },
                      statusFilter: _statusFilter,
                      onStatusChanged: (f) {
                        setState(() {
                          _statusFilter = f;
                          _page = 0;
                        });
                        _scrollDirTop();
                      },
                      allCount: totalTutors,
                      teachingCount: teachingCount,
                      noClassCount: noClassCount,
                      sort: _sort,
                      onSortChanged: (s) {
                        setState(() {
                          _sort = s;
                          _page = 0;
                        });
                        _scrollDirTop();
                      },
                      items: pageItems,
                      totalFiltered: filtered.length,
                      startIdx: startIdx,
                      endIdx: endIdx,
                      page: safePage,
                      totalPages: totalPages,
                      classMax: payload.classMax,
                      selectedTutorId: lockViewport ? selectedEntry?.tutor.id : null,
                      onSelectTutor: (entry) {
                        if (lockViewport) {
                          setState(() => _selectedTutorId = entry.tutor.id);
                          _scrollDetailTop();
                        } else {
                          _showMobileDossier(
                            context,
                            entry: entry,
                            classMax: payload.classMax,
                            schoolYear: payload.activeYear!,
                          );
                        }
                      },
                      onResetFilters: () {
                        setState(() {
                          _statusFilter = _TutorStatusFilter.all;
                          _clearSearch();
                        });
                        _scrollDirTop();
                      },
                      onPrevPage: safePage > 0
                          ? () {
                              setState(() => _page = safePage - 1);
                              _scrollDirTop();
                            }
                          : null,
                      onNextPage: safePage + 1 < totalPages
                          ? () {
                              setState(() => _page = safePage + 1);
                              _scrollDirTop();
                            }
                          : null,
                    );

                    if (lockViewport) {
                      return Center(
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 1260),
                          child: Padding(
                            padding: const EdgeInsets.fromLTRB(22, 12, 22, 14),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                header,
                                const SizedBox(height: 10),
                                summaryCard,
                                const SizedBox(height: 12),
                                Expanded(
                                  child: Row(
                                    crossAxisAlignment: CrossAxisAlignment.stretch,
                                    children: [
                                      Expanded(flex: 43, child: directory),
                                      const SizedBox(width: 14),
                                      Expanded(
                                        flex: 57,
                                        child: _TutorDossierPane(
                                          entry: selectedEntry,
                                          classMax: payload.classMax,
                                          schoolYear: payload.activeYear!,
                                          scrollController: _detailScroll,
                                          onOpenClass: _openClass,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      );
                    }

                    // Phone / narrow layout: single smooth vertical scroll; tapping a tutor opens dossier sheet.
                    return PageBody(
                      maxWidth: 900,
                      children: [
                        header,
                        const SizedBox(height: 12),
                        summaryCard,
                        const SizedBox(height: 12),
                        directory,
                      ],
                    );
                  },
                );
              },
            ),
    );
  }
}

String _schoolEyebrow(School school) {
  final path = schoolHierarchyPath(school);
  if (path.isEmpty) return school.schoolName;
  return '$path › ${school.schoolName}';
}

String _formatMinutes(int totalMinutes) {
  if (totalMinutes <= 0) return '0m';
  final hours = totalMinutes ~/ 60;
  final mins = totalMinutes % 60;
  if (hours == 0) return '${mins}m';
  if (mins == 0) return '${hours}h';
  return '${hours}h ${mins}m';
}

// ---- Header ----

class _TutorsHeader extends StatelessWidget {
  final String hierarchy;
  final List<String> years;
  final String? activeYear;
  final ValueChanged<String>? onYearChanged;
  final Widget? exportButton;

  const _TutorsHeader({
    required this.hierarchy,
    required this.years,
    required this.activeYear,
    required this.onYearChanged,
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
            const SizedBox(height: 3),
            Text(
              'ARAL Tutors',
              style: text.headlineSmall?.copyWith(
                fontWeight: FontWeight.w800,
                color: colors.onSurface,
                letterSpacing: -0.3,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              'School-year teaching load, assigned ARAL classes, and session activity',
              style: text.bodySmall?.copyWith(color: colors.onSurfaceVariant),
            ),
          ],
        );

        final controls = Wrap(
          spacing: 10,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            if (years.isNotEmpty)
              SizedBox(
                width: 174,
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
                  onChanged: onYearChanged == null
                      ? null
                      : (v) {
                          if (v != null) onYearChanged!(v);
                        },
                ),
              ),
            ?exportButton,
          ],
        );

        return Container(
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 13),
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

class _TutorsExportButton extends StatelessWidget {
  final bool exporting;
  final bool enabled;
  final VoidCallback onPressed;

  const _TutorsExportButton({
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

// ---- Consistent Split Distribution Summary Card ----

class _TutorsSummaryCard extends StatelessWidget {
  final int totalTutors;
  final int teachingCount;
  final int noClassCount;
  final int totalClasses;
  final int totalLearners;
  final int? totalSessions;
  final int classMax;
  final int overCapCount;
  final ValueChanged<_TutorStatusFilter> onSelectFilter;

  const _TutorsSummaryCard({
    required this.totalTutors,
    required this.teachingCount,
    required this.noClassCount,
    required this.totalClasses,
    required this.totalLearners,
    required this.totalSessions,
    required this.classMax,
    required this.overCapCount,
    required this.onSelectFilter,
  });

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final pct = totalTutors == 0 ? 0 : ((teachingCount / totalTutors) * 100).round();

    final footnote = teachingCount > 0
        ? 'Avg ${(totalClasses / teachingCount).toStringAsFixed(1)} classes · '
            '${(totalLearners / teachingCount).toStringAsFixed(1)} learners per active tutor · Cap $classMax/class'
        : 'No classes assigned yet · Cap $classMax/class';

    final String? callout = overCapCount > 0
        ? '$overCapCount ${overCapCount == 1 ? 'class' : 'classes'} over cap'
        : noClassCount > 0
        ? '$noClassCount available'
        : null;

    return BasaDistributionSummaryCard(
      heroValue: '$teachingCount/$totalTutors',
      badgeLabel: '$pct% teaching',
      badgeTone: pct == 100 && totalTutors > 0 ? StatusTone.good : StatusTone.neutral,
      badgeIcon: pct == 100 && totalTutors > 0 ? Icons.check_circle_outline_rounded : Icons.badge_outlined,
      stats: [
        BasaDistributionStat(value: '$totalClasses', label: 'Classes'),
        BasaDistributionStat(value: '$totalLearners', label: 'Active Learners'),
        if (totalSessions != null) BasaDistributionStat(value: '$totalSessions', label: 'Sessions'),
      ],
      footnote: footnote,
      distributionTitle: 'TUTOR ASSIGNMENT DISTRIBUTION',
      calloutText: callout,
      calloutColor: overCapCount > 0 ? colors.error : colors.secondary,
      totalCount: totalTutors,
      segments: [
        BasaDistributionSegment(
          label: 'Teaching',
          count: teachingCount,
          color: colors.tertiary,
          onTap: () => onSelectFilter(_TutorStatusFilter.teaching),
        ),
        BasaDistributionSegment(
          label: 'No class',
          count: noClassCount,
          color: colors.outline,
          barColor: colors.surfaceContainerHighest,
          onTap: () => onSelectFilter(_TutorStatusFilter.noClass),
        ),
      ],
    );
  }
}

// ---- Left Pane: Searchable, Filterable, Sortable Tutor Directory ----

class _TutorDirectoryPane extends StatelessWidget {
  final bool fillHeight;
  final ScrollController? scrollController;
  final TextEditingController searchController;
  final String search;
  final ValueChanged<String> onSearchChanged;
  final VoidCallback onClearSearch;
  final _TutorStatusFilter statusFilter;
  final ValueChanged<_TutorStatusFilter> onStatusChanged;
  final int allCount;
  final int teachingCount;
  final int noClassCount;
  final _TutorSort sort;
  final ValueChanged<_TutorSort> onSortChanged;
  final List<_TutorWorkloadEntry> items;
  final int totalFiltered;
  final int startIdx;
  final int endIdx;
  final int page;
  final int totalPages;
  final int classMax;
  final String? selectedTutorId;
  final ValueChanged<_TutorWorkloadEntry> onSelectTutor;
  final VoidCallback onResetFilters;
  final VoidCallback? onPrevPage;
  final VoidCallback? onNextPage;

  const _TutorDirectoryPane({
    required this.fillHeight,
    required this.scrollController,
    required this.searchController,
    required this.search,
    required this.onSearchChanged,
    required this.onClearSearch,
    required this.statusFilter,
    required this.onStatusChanged,
    required this.allCount,
    required this.teachingCount,
    required this.noClassCount,
    required this.sort,
    required this.onSortChanged,
    required this.items,
    required this.totalFiltered,
    required this.startIdx,
    required this.endIdx,
    required this.page,
    required this.totalPages,
    required this.classMax,
    required this.selectedTutorId,
    required this.onSelectTutor,
    required this.onResetFilters,
    required this.onPrevPage,
    required this.onNextPage,
  });

  int _countFor(_TutorStatusFilter f) => switch (f) {
    _TutorStatusFilter.all => allCount,
    _TutorStatusFilter.teaching => teachingCount,
    _TutorStatusFilter.noClass => noClassCount,
  };

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final dividerColor = colors.outlineVariant.withValues(alpha: 0.45);

    Widget listBody;
    if (items.isEmpty) {
      listBody = Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const EmptyNote('No tutors match the current filter.', icon: Icons.search_off_rounded),
              const SizedBox(height: 8),
              TextButton.icon(
                onPressed: onResetFilters,
                icon: const Icon(Icons.filter_alt_off_outlined, size: 17),
                label: const Text('Reset filters'),
              ),
            ],
          ),
        ),
      );
    } else if (fillHeight) {
      listBody = Scrollbar(
        controller: scrollController,
        thumbVisibility: true,
        child: ListView.separated(
          controller: scrollController,
          itemCount: items.length,
          separatorBuilder: (context, index) => Divider(height: 1, thickness: 1, color: dividerColor),
          itemBuilder: (context, i) => _TutorDirectoryRow(
            entry: items[i],
            classMax: classMax,
            selected: items[i].tutor.id == selectedTutorId,
            showChevron: false,
            onTap: () => onSelectTutor(items[i]),
          ),
        ),
      );
    } else {
      listBody = Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var i = 0; i < items.length; i++) ...[
            if (i > 0) Divider(height: 1, thickness: 1, color: dividerColor),
            _TutorDirectoryRow(
              entry: items[i],
              classMax: classMax,
              selected: false,
              showChevron: true,
              onTap: () => onSelectTutor(items[i]),
            ),
          ],
        ],
      );
    }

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
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: searchController,
                        onChanged: onSearchChanged,
                        decoration: InputDecoration(
                          isDense: true,
                          filled: true,
                          fillColor: colors.surfaceContainerLow,
                          contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                          prefixIcon: const Icon(Icons.search_rounded, size: 18),
                          hintText: 'Search name or email',
                          suffixIcon: search.isEmpty
                              ? null
                              : IconButton(
                                  tooltip: 'Clear search',
                                  icon: const Icon(Icons.close_rounded, size: 17),
                                  onPressed: onClearSearch,
                                ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    MenuAnchor(
                      menuChildren: [
                        for (final s in _TutorSort.values)
                          MenuItemButton(
                            leadingIcon: Icon(
                              s == sort ? Icons.check_rounded : Icons.swap_vert_rounded,
                              size: 16,
                              color: s == sort ? colors.primary : colors.onSurfaceVariant,
                            ),
                            onPressed: () => onSortChanged(s),
                            child: Text(
                              s.label,
                              style: s == sort
                                  ? theme.textTheme.bodyMedium?.copyWith(
                                      fontWeight: FontWeight.w700,
                                      color: colors.primary,
                                    )
                                  : theme.textTheme.bodyMedium,
                            ),
                          ),
                      ],
                      builder: (context, controller, _) => Tooltip(
                        message: 'Sort: ${sort.label}',
                        child: OutlinedButton.icon(
                          onPressed: () => controller.isOpen ? controller.close() : controller.open(),
                          icon: const Icon(Icons.swap_vert_rounded, size: 17),
                          label: Text(
                            switch (sort) {
                              _TutorSort.name => 'A–Z',
                              _TutorSort.learners => 'Learners',
                              _TutorSort.classes => 'Classes',
                            },
                          ),
                          style: OutlinedButton.styleFrom(
                            minimumSize: const Size(0, 40),
                            padding: const EdgeInsets.symmetric(horizontal: 10),
                            backgroundColor: colors.surfaceContainerLow,
                            side: BorderSide(color: controller.isOpen ? colors.primary : colors.outlineVariant),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(BasaRadius.medium)),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final f in _TutorStatusFilter.values)
                      _StatusFilterPill(
                        key: ValueKey<String>('tutor-filter-${f.name}'),
                        label: '${f.label} (${_countFor(f)})',
                        selected: statusFilter == f,
                        onTap: () => onStatusChanged(f),
                      ),
                  ],
                ),
              ],
            ),
          ),
          Divider(height: 1, thickness: 1, color: colors.outlineVariant.withValues(alpha: 0.6)),
          if (fillHeight) Expanded(child: listBody) else listBody,
          if (totalFiltered > 0) ...[
            Divider(height: 1, thickness: 1, color: colors.outlineVariant.withValues(alpha: 0.6)),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      'Showing ${startIdx + 1}–$endIdx of $totalFiltered ${totalFiltered == 1 ? 'tutor' : 'tutors'}',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colors.onSurfaceVariant,
                        fontWeight: FontWeight.w600,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                  if (totalPages > 1) ...[
                    OutlinedButton(
                      onPressed: onPrevPage,
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size(0, 32),
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                      ),
                      child: const Text('Prev'),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      '${page + 1} / $totalPages',
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: colors.onSurfaceVariant,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(width: 6),
                    OutlinedButton(
                      onPressed: onNextPage,
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size(0, 32),
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                      ),
                      child: const Text('Next'),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _StatusFilterPill extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _StatusFilterPill({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Material(
      color: selected ? colors.primaryContainer : colors.surfaceContainerLow,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(
          color: selected ? colors.primary : colors.outlineVariant.withValues(alpha: 0.7),
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 5),
          child: Text(
            label,
            style: theme.textTheme.labelSmall?.copyWith(
              color: selected ? colors.onPrimaryContainer : colors.onSurfaceVariant,
              fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
            ),
          ),
        ),
      ),
    );
  }
}

class _TutorDirectoryRow extends StatefulWidget {
  final _TutorWorkloadEntry entry;
  final int classMax;
  final bool selected;
  final bool showChevron;
  final VoidCallback onTap;

  const _TutorDirectoryRow({
    required this.entry,
    required this.classMax,
    required this.selected,
    required this.showChevron,
    required this.onTap,
  });

  @override
  State<_TutorDirectoryRow> createState() => _TutorDirectoryRowState();
}

class _TutorDirectoryRowState extends State<_TutorDirectoryRow> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final e = widget.entry;
    final seatCap = e.classCount * widget.classMax;
    final ratio = seatCap <= 0 ? 0.0 : (e.activeLearners / seatCap).clamp(0.0, 1.0);
    final overCap = seatCap > 0 && e.activeLearners > seatCap;

    final bg = widget.selected
        ? colors.primaryContainer.withValues(alpha: 0.24)
        : _hovered
        ? colors.surfaceContainerHigh.withValues(alpha: 0.45)
        : colors.surfaceContainerLowest;

    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: Material(
        color: bg,
        child: InkWell(
          onTap: widget.onTap,
          child: Container(
            decoration: BoxDecoration(
              border: Border(
                left: BorderSide(
                  color: widget.selected ? colors.primary : Colors.transparent,
                  width: 3,
                ),
              ),
            ),
            padding: const EdgeInsets.fromLTRB(13, 12, 14, 12),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                UserAvatar(user: e.tutor),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Flexible(
                            child: Text(
                              e.displayName,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.bodyMedium?.copyWith(
                                fontWeight: FontWeight.w700,
                                color: widget.selected ? colors.primary : colors.onSurface,
                              ),
                            ),
                          ),
                          if (e.tutorTypeLabel != null) ...[
                            const SizedBox(width: 6),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
                              decoration: BoxDecoration(
                                color: colors.surfaceContainerHigh,
                                borderRadius: BorderRadius.circular(5),
                              ),
                              child: Text(
                                e.tutorTypeLabel!,
                                style: theme.textTheme.labelSmall?.copyWith(
                                  fontSize: 10.5,
                                  color: colors.onSurfaceVariant,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${e.classCount} ${e.classCount == 1 ? 'class' : 'classes'} · '
                        '${e.activeLearners} active ${e.activeLearners == 1 ? 'learner' : 'learners'}'
                        '${seatCap > 0 ? ' ($seatCap cap)' : ''}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: colors.onSurfaceVariant,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                      if (seatCap > 0) ...[
                        const SizedBox(height: 6),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(3),
                          child: LinearProgressIndicator(
                            value: ratio,
                            minHeight: 3.5,
                            backgroundColor: colors.surfaceContainerHighest,
                            color: overCap ? colors.error : colors.primary.withValues(alpha: 0.78),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(width: 10),
                _CalmStatusDotPill(
                  label: e.isTeaching ? 'Teaching' : 'No class',
                  dotColor: e.isTeaching ? colors.tertiary : colors.outline,
                ),
                if (widget.showChevron) ...[
                  const SizedBox(width: 4),
                  Icon(Icons.chevron_right_rounded, size: 18, color: colors.onSurfaceVariant),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _CalmStatusDotPill extends StatelessWidget {
  final String label;
  final Color dotColor;

  const _CalmStatusDotPill({required this.label, required this.dotColor});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: colors.surfaceContainerLow,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: colors.outlineVariant.withValues(alpha: 0.65)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 7,
            height: 7,
            decoration: BoxDecoration(color: dotColor, shape: BoxShape.circle),
          ),
          const SizedBox(width: 6),
          Text(
            label,
            maxLines: 1,
            softWrap: false,
            style: theme.textTheme.labelSmall?.copyWith(
              color: colors.onSurface,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

// ---- Right Pane: Selected Tutor Workload Dossier ----

class _TutorDossierPane extends StatelessWidget {
  final _TutorWorkloadEntry? entry;
  final int classMax;
  final String schoolYear;
  final ScrollController scrollController;
  final ValueChanged<int> onOpenClass;

  const _TutorDossierPane({
    required this.entry,
    required this.classMax,
    required this.schoolYear,
    required this.scrollController,
    required this.onOpenClass,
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
      child: entry == null
          ? const Center(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: EmptyNote(
                  'Select a tutor on the left to inspect their classes and session activity.',
                  icon: Icons.badge_outlined,
                ),
              ),
            )
          : Scrollbar(
              controller: scrollController,
              thumbVisibility: true,
              child: SingleChildScrollView(
                controller: scrollController,
                padding: const EdgeInsets.fromLTRB(20, 18, 20, 20),
                child: _TutorDossierContent(
                  entry: entry!,
                  classMax: classMax,
                  schoolYear: schoolYear,
                  onOpenClass: onOpenClass,
                ),
              ),
            ),
    );
  }
}

class _TutorDossierContent extends StatelessWidget {
  final _TutorWorkloadEntry entry;
  final int classMax;
  final String schoolYear;
  final ValueChanged<int> onOpenClass;

  const _TutorDossierContent({
    required this.entry,
    required this.classMax,
    required this.schoolYear,
    required this.onOpenClass,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final summary = entry.summary;
    final seatCap = entry.classCount * classMax;

    final attendancePct = summary?.attendance.rate == null ? '—' : '${(summary!.attendance.rate! * 100).round()}%';
    final attendanceSub = summary == null || summary.attendance.marked == 0
        ? 'No marks yet'
        : '${summary.attendance.present}P · ${summary.attendance.absent}A · ${summary.attendance.excused}E';

    final String checkInVal;
    final String checkInSub;
    if (summary == null || entry.classCount == 0) {
      checkInVal = '—';
      checkInSub = 'No active class';
    } else if (summary.sessionsToNextCheckIn == null) {
      checkInVal = 'Complete';
      checkInSub = 'All check-in points reached';
    } else if (summary.sessionsToNextCheckIn == 0) {
      checkInVal = 'Due now';
      checkInSub = 'After session ${summary.nextCheckInAfter}';
    } else {
      final n = summary.sessionsToNextCheckIn!;
      checkInVal = 'In $n ${n == 1 ? 'sess.' : 'sess.'}';
      checkInSub = 'Check-in #${summary.nextCheckInAfter}';
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Identity Banner
        Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            UserAvatar(user: entry.tutor, radius: 24),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          entry.displayName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.titleLarge?.copyWith(
                            fontWeight: FontWeight.w800,
                            color: colors.onSurface,
                            letterSpacing: -0.2,
                          ),
                        ),
                      ),
                      if (entry.tutorTypeLabel != null) ...[
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                          decoration: BoxDecoration(
                            color: colors.surfaceContainerHigh,
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            entry.tutorTypeLabel!,
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: colors.onSurfaceVariant,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text(
                    [
                      if (entry.tutor.email.trim().isNotEmpty) entry.tutor.email.trim(),
                      'SY $schoolYear',
                      if (seatCap > 0) '${entry.activeLearners}/$seatCap seats',
                    ].join(' · '),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall?.copyWith(color: colors.onSurfaceVariant),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 10),
            _CalmStatusDotPill(
              label: entry.isTeaching ? 'Teaching' : 'No class',
              dotColor: entry.isTeaching ? colors.tertiary : colors.outline,
            ),
          ],
        ),
        const SizedBox(height: 16),

        // Role-restricted calm note (when a tutor views a colleague's row)
        if (entry.detailsRestricted) ...[
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: colors.surfaceContainerLow,
              borderRadius: BorderRadius.circular(BasaRadius.medium),
              border: Border.all(color: colors.outlineVariant.withValues(alpha: 0.6)),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Icons.lock_outline_rounded, size: 18, color: colors.onSurfaceVariant),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'This tutor currently handles ${entry.classCount} '
                    '${entry.classCount == 1 ? 'class' : 'classes'} with ${entry.activeLearners} active '
                    '${entry.activeLearners == 1 ? 'learner' : 'learners'}. '
                    'Detailed class rosters and session logs are only visible for your own classes or to school coordinators.',
                    style: theme.textTheme.bodySmall?.copyWith(color: colors.onSurfaceVariant, height: 1.4),
                  ),
                ),
              ],
            ),
          ),
        ] else ...[
          // 4 Compact Activity Metric Tiles
          LayoutBuilder(
            builder: (context, constraints) {
              final fourUp = constraints.maxWidth >= 520;
              final tiles = [
                _DossierMetricTile(
                  icon: Icons.event_note_outlined,
                  label: 'Sessions held',
                  value: '${summary?.sessions ?? 0}',
                  caption: summary?.lastSessionNo == null
                      ? 'No sessions logged'
                      : 'Latest: Session #${summary!.lastSessionNo}',
                ),
                _DossierMetricTile(
                  icon: Icons.schedule_rounded,
                  label: 'Instructional time',
                  value: _formatMinutes(summary?.totalMinutes ?? 0),
                  caption: 'Logged in SY $schoolYear',
                ),
                _DossierMetricTile(
                  icon: Icons.how_to_reg_outlined,
                  label: 'Attendance rate',
                  value: attendancePct,
                  caption: attendanceSub,
                  accent: summary?.attendance.rate != null && summary!.attendance.rate! < 0.75
                      ? colors.secondary
                      : null,
                ),
                _DossierMetricTile(
                  icon: Icons.flag_outlined,
                  label: 'Next check-in',
                  value: checkInVal,
                  caption: checkInSub,
                  accent: summary?.sessionsToNextCheckIn == 0 ? colors.secondary : null,
                ),
              ];

              if (fourUp) {
                return IntrinsicHeight(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (var i = 0; i < tiles.length; i++) ...[
                        if (i > 0) const SizedBox(width: 10),
                        Expanded(child: tiles[i]),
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
                        Expanded(child: tiles[0]),
                        const SizedBox(width: 10),
                        Expanded(child: tiles[1]),
                      ],
                    ),
                  ),
                  const SizedBox(height: 10),
                  IntrinsicHeight(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Expanded(child: tiles[2]),
                        const SizedBox(width: 10),
                        Expanded(child: tiles[3]),
                      ],
                    ),
                  ),
                ],
              );
            },
          ),
          const SizedBox(height: 18),

          // Assigned Classes Section
          Row(
            children: [
              Expanded(
                child: Text(
                  'ASSIGNED ARAL CLASSES (${entry.classes.length})',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: colors.onSurfaceVariant,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.65,
                  ),
                ),
              ),
              if (seatCap > 0) ...[
                const SizedBox(width: 8),
                Text(
                  '${entry.activeLearners} / $seatCap seats',
                  maxLines: 1,
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: colors.onSurfaceVariant,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 10),
          if (entry.classes.isEmpty)
            Container(
              padding: const EdgeInsets.symmetric(vertical: 20, horizontal: 16),
              decoration: BoxDecoration(
                color: colors.surfaceContainerLow,
                borderRadius: BorderRadius.circular(BasaRadius.medium),
                border: Border.all(color: colors.outlineVariant.withValues(alpha: 0.55)),
              ),
              child: EmptyNote(
                'No ARAL classes assigned for SY $schoolYear yet.',
                icon: Icons.class_outlined,
              ),
            )
          else
            Column(
              children: [
                for (var i = 0; i < entry.classes.length; i++) ...[
                  if (i > 0) const SizedBox(height: 10),
                  _AssignedClassCard(
                    load: entry.classes[i],
                    classMax: classMax,
                    onOpen: entry.classes[i].aralClass.id == null
                        ? null
                        : () => onOpenClass(entry.classes[i].aralClass.id!),
                  ),
                ],
              ],
            ),
        ],
      ],
    );
  }
}

class _DossierMetricTile extends StatelessWidget {
  final IconData icon;
  final String label;
  final String value;
  final String caption;
  final Color? accent;

  const _DossierMetricTile({
    required this.icon,
    required this.label,
    required this.value,
    required this.caption,
    this.accent,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: colors.surfaceContainerLow,
        borderRadius: BorderRadius.circular(BasaRadius.medium),
        border: Border.all(color: colors.outlineVariant.withValues(alpha: 0.55)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 15, color: accent ?? colors.primary),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: colors.onSurfaceVariant,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.titleLarge?.copyWith(
              fontWeight: FontWeight.w800,
              color: accent ?? colors.onSurface,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
          const SizedBox(height: 2),
          Text(
            caption,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.labelSmall?.copyWith(
              color: colors.onSurfaceVariant,
              fontSize: 11,
            ),
          ),
        ],
      ),
    );
  }
}

class _AssignedClassCard extends StatelessWidget {
  final _TutorClassLoad load;
  final int classMax;
  final VoidCallback? onOpen;

  const _AssignedClassCard({
    required this.load,
    required this.classMax,
    required this.onOpen,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final c = load.aralClass;
    final ratio = classMax <= 0 ? 0.0 : (load.activeLearners / classMax).clamp(0.0, 1.0);
    final overCap = classMax > 0 && load.activeLearners > classMax;
    final metaParts = <String>[
      'Grade ${c.gradeLevel}',
      c.program?.label ?? 'Mixed programs',
      if (c.sessionType != null) c.sessionType!.label,
      if (c.schedule != null && c.schedule!.trim().isNotEmpty) c.schedule!.trim(),
      if (c.room != null && c.room!.trim().isNotEmpty) 'Room ${c.room!.trim()}',
    ];

    return Material(
      color: colors.surfaceContainerLow,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(BasaRadius.medium),
        side: BorderSide(
          color: overCap ? colors.error.withValues(alpha: 0.6) : colors.outlineVariant.withValues(alpha: 0.6),
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onOpen,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
          child: LayoutBuilder(
            builder: (context, constraints) {
              final narrow = constraints.maxWidth < 400;
              final openButton = onOpen == null
                  ? null
                  : OutlinedButton.icon(
                      onPressed: onOpen,
                      iconAlignment: IconAlignment.end,
                      icon: const Icon(Icons.arrow_forward_rounded, size: 15),
                      label: const Text('Open'),
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size(0, 34),
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                      ),
                    );

              final progressRow = Row(
                children: [
                  Expanded(
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(3),
                      child: LinearProgressIndicator(
                        value: ratio,
                        minHeight: 4.5,
                        backgroundColor: colors.surfaceContainerHighest,
                        color: overCap ? colors.error : colors.tertiary,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Text(
                    '${load.activeLearners}/$classMax',
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: overCap ? colors.error : colors.onSurfaceVariant,
                      fontWeight: FontWeight.w700,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              );

              final details = Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          c.className,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.w700,
                            color: colors.onSurface,
                          ),
                        ),
                      ),
                      if (overCap) ...[
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                          decoration: BoxDecoration(
                            color: colors.errorContainer,
                            borderRadius: BorderRadius.circular(5),
                          ),
                          child: Text(
                            'Over cap',
                            style: theme.textTheme.labelSmall?.copyWith(
                              fontSize: 10.5,
                              color: colors.onErrorContainer,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text(
                    metaParts.join(' · '),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall?.copyWith(color: colors.onSurfaceVariant),
                  ),
                  const SizedBox(height: 8),
                  progressRow,
                ],
              );

              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Container(
                        width: 40,
                        height: 40,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: colors.primaryContainer.withValues(alpha: 0.65),
                          borderRadius: BorderRadius.circular(BasaRadius.small),
                        ),
                        child: Text(
                          'G${c.gradeLevel}',
                          style: theme.textTheme.labelLarge?.copyWith(
                            color: colors.onPrimaryContainer,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(child: details),
                      if (!narrow && openButton != null) ...[
                        const SizedBox(width: 10),
                        openButton,
                      ],
                    ],
                  ),
                  if (narrow && openButton != null) ...[
                    const SizedBox(height: 10),
                    Align(alignment: Alignment.centerRight, child: openButton),
                  ],
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}
