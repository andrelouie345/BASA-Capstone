// lib/ui/aral/classes_screen.dart
// ARAL classes (docs/handoff/screens/aral.md, Classes / Class progress / No
// improvement) and Tutors: an operational Class Roster & Schedule Board with
// tutor visibility, seat capacity meters, grade/program/status filters,
// Cards/Table views, pagination, Excel export (TableExportViewModel.xlsx), and
// a 3-tab class detail workspace (Roster | Progress | Needs Attention).
// Creating, editing, deleting classes and placing learners are admin-only via
// [AralClassEditor] (lib/ui/admin/).
import 'package:flutter/material.dart';

import '../../core/models/aral_class.dart';
import '../../core/models/aral_enrollment.dart';
import '../../core/models/aral_progress.dart';
import '../../core/models/export_table.dart';
import '../../core/models/region.dart';
import '../../core/models/school.dart';
import '../../core/models/user.dart';
import '../../viewmodels/aral_session_viewmodel.dart';
import '../common/pickers.dart';
import '../common/screen_kit.dart';
import '../common/signed_in_user.dart';
import '../theme/basa_theme.dart';
import 'aral_common.dart';
import 'learner_aral_screen.dart';

/// The admin build's class changes. Each returns true when something changed.
abstract class AralClassEditor {
  const AralClassEditor();
  bool canEdit(BuildContext context);
  Future<bool> addClass(BuildContext context, int schoolId, String schoolYear);

  /// Opens the unified edit dialog for [c]. Returns true when saved or deleted.
  Future<bool> editClass(BuildContext context, AralClass c, {bool hasLearners = false});

  /// Deletes [c] after confirmation. Returns true when deleted.
  Future<bool> deleteClass(BuildContext context, AralClass c);

  /// Legacy overflow menu entry kept for compatibility; returns true when deleted.
  Future<bool> classActions(BuildContext context, AralClass c);

  /// Place a waiting learner in [c].
  Future<bool> place(BuildContext context, AralClass c);
  Future<bool> unplace(BuildContext context, AralEnrollment e);
}

enum _ClassStatusFilter {
  all('All statuses'),
  openSeats('Open seats'),
  fullOrOver('Full / over max'),
  belowMin('Below minimum'),
  needsTutor('Needs tutor'),
  checkinDue('Check-in due');

  final String label;
  const _ClassStatusFilter(this.label);
}

enum _ClassSort {
  nameAsc('Class code (A–Z)'),
  attendanceDesc('Attendance % (high–low)'),
  seatsDesc('Seats filled (high–low)'),
  sessionsDesc('Sessions held (high–low)');

  final String label;
  const _ClassSort(this.label);
}

enum _ClassesViewMode { workspace, table }

class _ClassesPayload {
  final List<AralClassSummary> summaries;
  final int cap;
  final int minLearners;
  final Map<String, User> tutorsById;
  final School? school;

  const _ClassesPayload({
    required this.summaries,
    required this.cap,
    required this.minLearners,
    required this.tutorsById,
    required this.school,
  });
}

class AralClassesScreen extends StatefulWidget {
  final AralClassEditor? editor;
  const AralClassesScreen({super.key, this.editor});

  @override
  State<AralClassesScreen> createState() => _AralClassesScreenState();
}

class _AralClassesScreenState extends State<AralClassesScreen> {
  String? _year;
  int _reload = 0;
  String _search = '';
  int? _gradeFilter; // null = All grades
  String _programFilter = 'all'; // 'all', 'mixed', or AralClassProgram.value
  _ClassStatusFilter _statusFilter = _ClassStatusFilter.all;
  _ClassSort _sort = _ClassSort.nameAsc;
  _ClassesViewMode _viewMode = _ClassesViewMode.workspace;
  int? _selectedClassId;
  int _page = 0;
  int _rowsPerPage = 10; // 10, 20, or 0 (= All) for Table view
  bool _exporting = false;

  final ScrollController _navScrollController = ScrollController();
  final ScrollController _spotlightScrollController = ScrollController();
  final ScrollController _tableHScroll = ScrollController();
  final ScrollController _tableVScroll = ScrollController();

  @override
  void dispose() {
    _navScrollController.dispose();
    _spotlightScrollController.dispose();
    _tableHScroll.dispose();
    _tableVScroll.dispose();
    super.dispose();
  }

  Future<void> _after(Future<bool> change) async {
    if (await change && mounted) setState(() => _reload++);
  }

  bool get _hasActiveFilters =>
      _search.trim().isNotEmpty ||
      _gradeFilter != null ||
      _programFilter != 'all' ||
      _statusFilter != _ClassStatusFilter.all;

  void _resetFilters() => setState(() {
        _search = '';
        _gradeFilter = null;
        _programFilter = 'all';
        _statusFilter = _ClassStatusFilter.all;
        _page = 0;
      });

  List<AralClassSummary> _filterAndSort(_ClassesPayload payload) {
    final list = payload.summaries.where((s) {
      final c = s.aralClass;
      if (_gradeFilter != null && c.gradeLevel != _gradeFilter) return false;
      if (_programFilter == 'mixed' && c.program != null) return false;
      if (_programFilter != 'all' && _programFilter != 'mixed' && c.program?.value != _programFilter) {
        return false;
      }
      final okStatus = switch (_statusFilter) {
        _ClassStatusFilter.all => true,
        _ClassStatusFilter.openSeats => s.activeLearners < payload.cap,
        _ClassStatusFilter.fullOrOver => s.activeLearners >= payload.cap,
        _ClassStatusFilter.belowMin => payload.minLearners > 0 && s.activeLearners < payload.minLearners,
        _ClassStatusFilter.needsTutor => c.tutorId == null || c.tutorId!.trim().isEmpty,
        _ClassStatusFilter.checkinDue => s.nextCheckInAfter != null,
      };
      if (!okStatus) return false;

      final tutor = c.tutorId == null ? null : payload.tutorsById[c.tutorId!];
      return matchesSearch(_search, [
        c.className,
        'Grade ${c.gradeLevel}',
        c.program?.label ?? 'Mixed programs',
        c.room,
        c.schedule,
        c.sessionType?.label,
        tutor?.fullName,
        tutor?.email,
      ]);
    }).toList();

    list.sort((a, b) => switch (_sort) {
          _ClassSort.nameAsc => a.aralClass.className.toLowerCase().compareTo(b.aralClass.className.toLowerCase()),
          _ClassSort.attendanceDesc => (b.attendance.rate ?? -1).compareTo(a.attendance.rate ?? -1),
          _ClassSort.seatsDesc => b.activeLearners.compareTo(a.activeLearners),
          _ClassSort.sessionsDesc => b.sessions.compareTo(a.sessions),
        });
    return list;
  }

  Future<void> _exportExcel(_ClassesPayload payload, List<AralClassSummary> rows) async {
    if (_exporting) return;
    if (rows.isEmpty) {
      showNote(context, 'No ARAL classes to export for the current filters.');
      return;
    }
    final tableExport = vmsOf(context).tableExport;
    final filters = <String>[
      if (_gradeFilter != null) 'Grade $_gradeFilter',
      if (_programFilter != 'all')
        'Program: ${_programFilter == 'mixed' ? 'Mixed programs' : AralClassProgram.fromString(_programFilter).label}',
      if (_statusFilter != _ClassStatusFilter.all) 'Status: ${_statusFilter.label}',
      if (_search.trim().isNotEmpty) 'Search: ${_search.trim()}',
    ];
    final table = ExportTable(
      'ARAL Classes',
      school: payload.school?.schoolName,
      schoolYear: _year,
      filters: filters,
      columns: const [
        ExportColumn('Class Code'),
        ExportColumn('Grade', kind: ExportColumnKind.number),
        ExportColumn('Program'),
        ExportColumn('Tutor'),
        ExportColumn('Session Type'),
        ExportColumn('Room'),
        ExportColumn('Schedule'),
        ExportColumn('Active Learners', kind: ExportColumnKind.number),
        ExportColumn('Class Max', kind: ExportColumnKind.number),
        ExportColumn('Sessions', kind: ExportColumnKind.number),
        ExportColumn('Attendance %', kind: ExportColumnKind.number),
        ExportColumn('Next Check-in'),
      ],
      rows: [
        for (final s in rows)
          () {
            final c = s.aralClass;
            final tutor = c.tutorId == null ? null : payload.tutorsById[c.tutorId!];
            final tutorName = tutor == null
                ? 'Unassigned'
                : (tutor.fullName.trim().isEmpty ? tutor.email : tutor.fullName);
            final ratePct = s.attendance.rate == null ? null : (s.attendance.rate! * 100).round();
            return [
              c.className,
              c.gradeLevel,
              c.program?.label ?? 'Mixed programs',
              tutorName,
              c.sessionType?.label ?? '',
              c.room ?? '',
              c.schedule ?? '',
              s.activeLearners,
              payload.cap,
              s.sessions,
              ratePct,
              s.nextCheckInAfter == null ? '' : 'After session ${s.nextCheckInAfter}',
            ];
          }(),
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
      where: 'AralClasses.exportExcel',
    );
    if (!mounted) return;
    setState(() => _exporting = false);
    if (path != null) await showSaved(context, path);
  }

  String _buildEyebrow(School? school) {
    if (school == null) return 'ARAL-READING · CLASS DIRECTORY';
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
    final schoolId = mySchoolId(context);
    final editor = widget.editor;
    final canEdit = editor != null && editor.canEdit(context);
    final canAdd = canEdit && schoolId != null && _year != null;
    final wide = isWideScreen(context);
    void add() => _after(editor!.addClass(context, schoolId!, _year!));

    return Scaffold(
      appBar: AppBar(
        title: const Text('ARAL classes'),
        actions: [
          IconButton(
            tooltip: 'Refresh classes',
            icon: const Icon(Icons.refresh_rounded),
            onPressed: () => setState(() => _reload++),
          ),
        ],
      ),
      floatingActionButton: canAdd && !wide ? mainActionFab(onPressed: add, icon: Icons.add, label: 'New class') : null,
      body: schoolId == null
          ? const NeedsSchoolNote()
          : LayoutBuilder(
              builder: (context, viewport) {
                final lockViewport = viewport.maxWidth >= 860 && viewport.maxHeight >= 520;
                if (_year == null) {
                  return PageBody(
                    maxWidth: 1160,
                    children: [
                      _InitialYearHeader(
                        yearPicker: SchoolYearPicker(
                          value: _year,
                          onChanged: (y) => setState(() {
                            _year = y;
                            _page = 0;
                          }),
                        ),
                      ),
                    ],
                  );
                }

                Widget buildLoaded(BuildContext context, _ClassesPayload payload) {
                  final theme = Theme.of(context);
                  final colors = theme.colorScheme;
                  final all = payload.summaries;
                  final filtered = _filterAndSort(payload);

                  final totalSeats = all.length * payload.cap;
                  final activeLearners = all.fold<int>(0, (n, s) => n + s.activeLearners);
                  final totalSessions = all.fold<int>(0, (n, s) => n + s.sessions);
                  final present = all.fold<int>(0, (n, s) => n + s.attendance.present);
                  final counted = all.fold<int>(0, (n, s) => n + s.attendance.present + s.attendance.absent);
                  final avgAtt = counted == 0 ? null : (present * 100 / counted).round();
                  final unassignedCount =
                      all.where((s) => s.aralClass.tutorId == null || s.aralClass.tutorId!.trim().isEmpty).length;

                  final grades = ({for (final s in all) s.aralClass.gradeLevel}).toList()..sort();
                  final hasMixed = all.any((s) => s.aralClass.program == null);
                  final programs = ({
                    for (final s in all)
                      if (s.aralClass.program != null) s.aralClass.program!,
                  }).toList()
                    ..sort((a, b) => a.index.compareTo(b.index));

                  final selectedSummary = filtered.isEmpty
                      ? null
                      : filtered.where((s) => s.aralClass.id == _selectedClassId).firstOrNull ?? filtered.first;

                  final perPage = _rowsPerPage == 0 ? (filtered.isEmpty ? 1 : filtered.length) : _rowsPerPage;
                  final totalPages = filtered.isEmpty ? 1 : ((filtered.length - 1) ~/ perPage) + 1;
                  final safePage = _page.clamp(0, totalPages - 1);
                  final startIdx = filtered.isEmpty ? 0 : safePage * perPage;
                  final endIdx = (startIdx + perPage).clamp(0, filtered.length);
                  final pageItems = filtered.sublist(startIdx, endIdx);

                  // 1. Borderless Masthead + Inline Operational Strip
                  final header = LayoutBuilder(
                    builder: (context, box) {
                      final compact = box.maxWidth < 820;
                      final heading = Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            _buildEyebrow(payload.school),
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
                            spacing: 10,
                            runSpacing: 6,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              Text(
                                'ARAL Classes',
                                style: (compact ? theme.textTheme.headlineSmall : theme.textTheme.headlineMedium)
                                    ?.copyWith(fontWeight: FontWeight.w800, letterSpacing: -0.3),
                              ),
                              StatusChip(
                                'Max ${payload.cap}/class${payload.minLearners > 0 ? ' · Min ${payload.minLearners}' : ''}',
                                tone: StatusTone.neutral,
                                shrink: true,
                              ),
                              if (unassignedCount > 0)
                                StatusChip(
                                  '$unassignedCount need${unassignedCount == 1 ? 's' : ''} tutor',
                                  tone: StatusTone.warn,
                                  icon: Icons.person_off_outlined,
                                  shrink: true,
                                ),
                            ],
                          ),
                          const SizedBox(height: 5),
                          Wrap(
                            spacing: 12,
                            runSpacing: 4,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              _InlineStat(label: 'Classes', value: '${all.length}'),
                              _DotSep(),
                              _InlineStat(
                                label: 'Seats filled',
                                value: totalSeats == 0 ? '$activeLearners' : '$activeLearners / $totalSeats',
                              ),
                              _DotSep(),
                              _InlineStat(label: 'Sessions', value: '$totalSessions'),
                              _DotSep(),
                              _InlineStat(
                                label: 'Avg attendance',
                                value: avgAtt == null ? '—' : '$avgAtt%',
                                highlight: avgAtt != null && avgAtt >= 85,
                              ),
                            ],
                          ),
                        ],
                      );

                      final controls = Wrap(
                        spacing: 10,
                        runSpacing: 10,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          SizedBox(
                            width: compact ? 164 : 172,
                            child: SchoolYearPicker(
                              value: _year,
                              onChanged: (y) => setState(() {
                                _year = y;
                                _gradeFilter = null;
                                _programFilter = 'all';
                                _page = 0;
                              }),
                            ),
                          ),
                          OutlinedButton.icon(
                            onPressed: _exporting || filtered.isEmpty ? null : () => _exportExcel(payload, filtered),
                            icon: _exporting
                                ? const SizedBox(
                                    width: 15,
                                    height: 15,
                                    child: CircularProgressIndicator(strokeWidth: 2),
                                  )
                                : const Icon(Icons.table_view_outlined, size: 18),
                            label: Text(_exporting ? 'Exporting…' : 'Export to Excel'),
                            style: OutlinedButton.styleFrom(
                              minimumSize: const Size(0, 42),
                              padding: const EdgeInsets.symmetric(horizontal: 14),
                            ),
                          ),
                          if (canAdd && wide)
                            FilledButton.icon(
                              onPressed: add,
                              icon: const Icon(Icons.add_rounded, size: 18),
                              label: const Text('New class'),
                              style: FilledButton.styleFrom(
                                minimumSize: const Size(0, 42),
                                padding: const EdgeInsets.symmetric(horizontal: 16),
                              ),
                            ),
                        ],
                      );

                      if (compact) {
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [heading, const SizedBox(height: 12), controls],
                        );
                      }
                      return Row(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Expanded(child: heading),
                          const SizedBox(width: 16),
                          controls,
                        ],
                      );
                    },
                  );

                  // 2. Sleek Filter, 1-Click Grade Jump & View Toolbar
                  final toolbar = Material(
                    color: colors.surfaceContainerLow,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(BasaRadius.medium),
                      side: BorderSide(color: colors.outlineVariant.withValues(alpha: 0.65)),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                      child: LayoutBuilder(
                        builder: (context, box) {
                          final narrow = box.maxWidth < 740;
                          final searchBox = SizedBox(
                            width: narrow ? box.maxWidth : 230,
                            child: SearchField(
                              label: 'Search class, tutor, room…',
                              onChanged: (v) => setState(() {
                                _search = v;
                                _page = 0;
                              }),
                            ),
                          );

                          final programMenu = _CompactMenuPill<String>(
                            icon: Icons.auto_stories_outlined,
                            label: _programFilter == 'all'
                                ? 'All programs'
                                : _programFilter == 'mixed'
                                    ? 'Mixed'
                                    : AralClassProgram.fromString(_programFilter).label,
                            active: _programFilter != 'all',
                            items: [
                              const PopupMenuItem<String>(value: 'all', child: Text('All programs')),
                              if (hasMixed)
                                const PopupMenuItem<String>(value: 'mixed', child: Text('Mixed programs')),
                              for (final p in programs)
                                PopupMenuItem<String>(value: p.value, child: Text(p.label)),
                            ],
                            onSelected: (p) => setState(() {
                              _programFilter = p;
                              _page = 0;
                            }),
                          );

                          final statusMenu = _CompactMenuPill<_ClassStatusFilter>(
                            icon: Icons.filter_list_rounded,
                            label: _statusFilter.label,
                            active: _statusFilter != _ClassStatusFilter.all,
                            items: [
                              for (final st in _ClassStatusFilter.values)
                                PopupMenuItem<_ClassStatusFilter>(value: st, child: Text(st.label)),
                            ],
                            onSelected: (st) => setState(() {
                              _statusFilter = st;
                              _page = 0;
                            }),
                          );

                          final sortMenu = _CompactMenuPill<_ClassSort>(
                            icon: Icons.swap_vert_rounded,
                            label: _sort.label,
                            active: _sort != _ClassSort.nameAsc,
                            items: [
                              for (final srt in _ClassSort.values)
                                PopupMenuItem<_ClassSort>(value: srt, child: Text(srt.label)),
                            ],
                            onSelected: (srt) => setState(() {
                              _sort = srt;
                              _page = 0;
                            }),
                          );

                          final viewToggle = _ViewModeSwitch(
                            mode: _viewMode,
                            onChanged: (m) => setState(() => _viewMode = m),
                          );

                          return Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Wrap(
                                spacing: 8,
                                runSpacing: 8,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                children: [
                                  searchBox,
                                  programMenu,
                                  statusMenu,
                                  sortMenu,
                                  if (_hasActiveFilters)
                                    TextButton.icon(
                                      onPressed: _resetFilters,
                                      icon: const Icon(Icons.close_rounded, size: 16),
                                      label: const Text('Reset'),
                                      style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
                                    ),
                                  viewToggle,
                                ],
                              ),
                              if (grades.length > 1) ...[
                                const SizedBox(height: 8),
                                Wrap(
                                  spacing: 6,
                                  runSpacing: 6,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  children: [
                                    Text(
                                      'GRADE',
                                      style: theme.textTheme.labelSmall?.copyWith(
                                        color: colors.onSurfaceVariant,
                                        fontWeight: FontWeight.w800,
                                        letterSpacing: 0.7,
                                      ),
                                    ),
                                    const SizedBox(width: 2),
                                    _GradeJumpChip(
                                      label: 'All (${all.length})',
                                      selected: _gradeFilter == null,
                                      onTap: () => setState(() {
                                        _gradeFilter = null;
                                        _page = 0;
                                      }),
                                    ),
                                    for (final g in grades)
                                      _GradeJumpChip(
                                        label: 'G$g (${all.where((s) => s.aralClass.gradeLevel == g).length})',
                                        selected: _gradeFilter == g,
                                        onTap: () => setState(() {
                                          _gradeFilter = _gradeFilter == g ? null : g;
                                          _page = 0;
                                        }),
                                      ),
                                  ],
                                ),
                              ],
                            ],
                          );
                        },
                      ),
                    ),
                  );

                  // 3. Main Content (Split Workspace or Table)
                  final mainArea = filtered.isEmpty
                      ? const Center(
                          child: EmptyNote(
                            'No ARAL classes match the active filters.',
                            icon: Icons.search_off_rounded,
                          ),
                        )
                      : AnimatedSwitcher(
                          duration: const Duration(milliseconds: 170),
                          child: KeyedSubtree(
                            key: ValueKey(_viewMode == _ClassesViewMode.workspace
                                ? 'workspace'
                                : 'table-$safePage-$_rowsPerPage'),
                            child: _viewMode == _ClassesViewMode.workspace
                                ? _ClassesSplitWorkspace(
                                    items: filtered,
                                    selected: selectedSummary!,
                                    cap: payload.cap,
                                    minLearners: payload.minLearners,
                                    tutorsById: payload.tutorsById,
                                    reloadKey: _reload,
                                    fillAvailableHeight: lockViewport,
                                    navScrollController: _navScrollController,
                                    spotlightScrollController: _spotlightScrollController,
                                    onSelect: (s) => setState(() => _selectedClassId = s.aralClass.id),
                                    onOpenFull: (s) async {
                                      await Navigator.of(context).push(MaterialPageRoute(
                                        builder: (_) => AralClassScreen(
                                          classId: s.aralClass.id!,
                                          editor: canEdit ? editor : null,
                                        ),
                                      ));
                                      if (mounted) setState(() => _reload++);
                                    },
                                    onQuickEdit: canEdit
                                        ? (s) => _after(editor.editClass(
                                              context,
                                              s.aralClass,
                                              hasLearners: s.activeLearners > 0,
                                            ))
                                        : null,
                                    onPlaceLearner: canEdit
                                        ? (s) => _after(editor.place(context, s.aralClass))
                                        : null,
                                  )
                                : _ClassesScheduleTable(
                                    items: pageItems,
                                    cap: payload.cap,
                                    minLearners: payload.minLearners,
                                    tutorsById: payload.tutorsById,
                                    fillAvailableHeight: lockViewport,
                                    scrollController: _tableHScroll,
                                    verticalScrollController: _tableVScroll,
                                    onOpen: (s) async {
                                      await Navigator.of(context).push(MaterialPageRoute(
                                        builder: (_) => AralClassScreen(
                                          classId: s.aralClass.id!,
                                          editor: canEdit ? editor : null,
                                        ),
                                      ));
                                      if (mounted) setState(() => _reload++);
                                    },
                                    onQuickEdit: canEdit
                                        ? (s) => _after(editor.editClass(
                                              context,
                                              s.aralClass,
                                              hasLearners: s.activeLearners > 0,
                                            ))
                                        : null,
                                  ),
                          ),
                        );

                  final pagination = (filtered.isNotEmpty && _viewMode == _ClassesViewMode.table)
                      ? _PaginationFooter(
                          start: startIdx + 1,
                          end: endIdx,
                          total: filtered.length,
                          page: safePage,
                          totalPages: totalPages,
                          rowsPerPage: _rowsPerPage,
                          options: const [10, 20, 0],
                          onRowsPerPageChanged: (n) => setState(() {
                            _rowsPerPage = n;
                            _page = 0;
                          }),
                          onPageChanged: (p) => setState(() => _page = p),
                        )
                      : null;

                  // Desktop Static Viewport: header + toolbar pinned, ONLY inner containers scroll!
                  if (lockViewport) {
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        header,
                        const SizedBox(height: 14),
                        if (all.isEmpty)
                          Expanded(
                            child: Center(
                              child: EmptyNote(
                                'No ARAL classes for $_year yet.${canEdit ? ' Create one with New class.' : ''}',
                                icon: Icons.class_outlined,
                              ),
                            ),
                          )
                        else ...[
                          toolbar,
                          const SizedBox(height: 14),
                          Expanded(child: mainArea),
                          if (pagination != null) ...[const SizedBox(height: 10), pagination],
                        ],
                      ],
                    );
                  }

                  // Phone / compact viewport: natural vertical scroll
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      header,
                      const SizedBox(height: 16),
                      if (all.isEmpty)
                        EmptyNote(
                          'No ARAL classes for $_year yet.${canEdit ? ' Create one with New class.' : ''}',
                          icon: Icons.class_outlined,
                        )
                      else ...[
                        toolbar,
                        const SizedBox(height: 16),
                        mainArea,
                        if (pagination != null) ...[const SizedBox(height: 14), pagination],
                      ],
                      if (canAdd && !wide) const SizedBox(height: 72),
                    ],
                  );
                }

                final loadView = LoadView<_ClassesPayload>(
                  where: 'AralClasses',
                  reloadKey: '$_year-$_reload',
                  loadingLabel: 'Loading ARAL classes…',
                  load: (vms) async {
                    final classes = await vms.aralClass.classes(schoolId: schoolId, schoolYear: _year);
                    final cap = await vms.aralClass.classMax(schoolId);
                    final minLearners = await vms.aralClass.classMin(schoolId);
                    final summaries = [for (final c in classes) await vms.aralSession.classSummary(c.id!)];
                    Map<String, User> tutorsById = {};
                    try {
                      final tutors = await vms.aral.tutors(schoolId: schoolId, schoolYear: _year!);
                      tutorsById = {for (final t in tutors) t.tutor.id: t.tutor};
                    } catch (_) {}
                    School? school;
                    try {
                      school = (await vms.school.localSchools()).where((s) => s.id == schoolId).firstOrNull;
                    } catch (_) {}
                    return _ClassesPayload(
                      summaries: summaries,
                      cap: cap,
                      minLearners: minLearners,
                      tutorsById: tutorsById,
                      school: school,
                    );
                  },
                  builder: (context, payload, _) => buildLoaded(context, payload),
                );

                if (lockViewport) {
                  return Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 1160),
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(20, 14, 20, 14),
                        child: loadView,
                      ),
                    ),
                  );
                }

                return PageBody(maxWidth: 1160, children: [loadView]);
              },
            ),
    );
  }
}

class _InitialYearHeader extends StatelessWidget {
  final Widget yearPicker;

  const _InitialYearHeader({required this.yearPicker});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Material(
      color: colors.surfaceContainerLow,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(BasaRadius.large),
        side: BorderSide(color: colors.outlineVariant.withValues(alpha: 0.65)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'ARAL-READING · CLASS DIRECTORY',
              style: theme.textTheme.labelSmall?.copyWith(
                color: colors.primary,
                fontWeight: FontWeight.w800,
                letterSpacing: 0.9,
              ),
            ),
            const SizedBox(height: 4),
            Text('ARAL Classes', style: theme.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w800)),
            const SizedBox(height: 12),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 260),
              child: yearPicker,
            ),
          ],
        ),
      ),
    );
  }
}

class _InlineStat extends StatelessWidget {
  final String label;
  final String value;
  final bool highlight;

  const _InlineStat({required this.label, required this.value, this.highlight = false});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          value,
          style: theme.textTheme.titleSmall?.copyWith(
            fontWeight: FontWeight.w800,
            color: highlight ? colors.tertiary : colors.onSurface,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
        const SizedBox(width: 5),
        Text(
          label,
          style: theme.textTheme.bodySmall?.copyWith(color: colors.onSurfaceVariant),
        ),
      ],
    );
  }
}

class _DotSep extends StatelessWidget {
  @override
  Widget build(BuildContext context) => Text(
        '·',
        style: TextStyle(color: Theme.of(context).colorScheme.outline, fontWeight: FontWeight.w700),
      );
}

class _CompactMenuPill<T> extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool active;
  final List<PopupMenuEntry<T>> items;
  final ValueChanged<T> onSelected;

  const _CompactMenuPill({
    required this.icon,
    required this.label,
    required this.active,
    required this.items,
    required this.onSelected,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return PopupMenuButton<T>(
      onSelected: onSelected,
      itemBuilder: (_) => items,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(BasaRadius.medium)),
      child: Container(
        height: 40,
        padding: const EdgeInsets.symmetric(horizontal: 11),
        decoration: BoxDecoration(
          color: active ? colors.primaryContainer.withValues(alpha: 0.65) : colors.surfaceContainer,
          borderRadius: BorderRadius.circular(BasaRadius.small),
          border: Border.all(
            color: active ? colors.primary.withValues(alpha: 0.6) : colors.outlineVariant.withValues(alpha: 0.7),
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 16, color: active ? colors.onPrimaryContainer : colors.onSurfaceVariant),
            const SizedBox(width: 6),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 160),
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.labelMedium?.copyWith(
                  color: active ? colors.onPrimaryContainer : colors.onSurface,
                  fontWeight: active ? FontWeight.w800 : FontWeight.w600,
                ),
              ),
            ),
            const SizedBox(width: 2),
            Icon(Icons.arrow_drop_down_rounded, size: 18, color: active ? colors.onPrimaryContainer : colors.onSurfaceVariant),
          ],
        ),
      ),
    );
  }
}

class _ViewModeSwitch extends StatelessWidget {
  final _ClassesViewMode mode;
  final ValueChanged<_ClassesViewMode> onChanged;

  const _ViewModeSwitch({required this.mode, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    Widget item(_ClassesViewMode target, IconData icon, String label) {
      final active = mode == target;
      return Material(
        color: active ? colors.primaryContainer : Colors.transparent,
        borderRadius: BorderRadius.circular(BasaRadius.small),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => onChanged(target),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: 15, color: active ? colors.onPrimaryContainer : colors.onSurfaceVariant),
                const SizedBox(width: 5),
                Text(
                  label,
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: active ? colors.onPrimaryContainer : colors.onSurfaceVariant,
                    fontWeight: active ? FontWeight.w800 : FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: colors.surfaceContainer,
        borderRadius: BorderRadius.circular(BasaRadius.small + 2),
        border: Border.all(color: colors.outlineVariant.withValues(alpha: 0.7)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          item(_ClassesViewMode.workspace, Icons.vertical_split_rounded, 'Workspace'),
          const SizedBox(width: 2),
          item(_ClassesViewMode.table, Icons.view_list_rounded, 'Table'),
        ],
      ),
    );
  }
}

class _GradeJumpChip extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _GradeJumpChip({required this.label, required this.selected, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Material(
      color: selected ? colors.primaryContainer : colors.surfaceContainer,
      borderRadius: BorderRadius.circular(999),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(999),
            border: Border.all(
              color: selected ? colors.primary.withValues(alpha: 0.65) : colors.outlineVariant.withValues(alpha: 0.6),
            ),
          ),
          child: Text(
            label,
            style: theme.textTheme.labelSmall?.copyWith(
              color: selected ? colors.onPrimaryContainer : colors.onSurfaceVariant,
              fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ),
      ),
    );
  }
}

/// Dynamic Master-Detail Split Workspace on desktop (38% Grade-Grouped Class
/// Navigator + 62% Live Class Spotlight with equal 560px locked height),
/// collapsing into a clean Grade-Grouped Navigator feed on narrow phones.
class _ClassesSplitWorkspace extends StatelessWidget {
  static const double _kFallbackHeight = 540;

  final List<AralClassSummary> items;
  final AralClassSummary selected;
  final int cap;
  final int minLearners;
  final Map<String, User> tutorsById;
  final int reloadKey;
  final bool fillAvailableHeight;
  final ScrollController navScrollController;
  final ScrollController spotlightScrollController;
  final ValueChanged<AralClassSummary> onSelect;
  final ValueChanged<AralClassSummary> onOpenFull;
  final ValueChanged<AralClassSummary>? onQuickEdit;
  final ValueChanged<AralClassSummary>? onPlaceLearner;

  const _ClassesSplitWorkspace({
    required this.items,
    required this.selected,
    required this.cap,
    required this.minLearners,
    required this.tutorsById,
    required this.reloadKey,
    required this.fillAvailableHeight,
    required this.navScrollController,
    required this.spotlightScrollController,
    required this.onSelect,
    required this.onOpenFull,
    this.onQuickEdit,
    this.onPlaceLearner,
  });

  List<(int, List<AralClassSummary>)> _groupByGrade() {
    final map = <int, List<AralClassSummary>>{};
    for (final s in items) {
      map.putIfAbsent(s.aralClass.gradeLevel, () => []).add(s);
    }
    final grades = map.keys.toList()..sort();
    return [for (final g in grades) (g, map[g]!)];
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final groups = _groupByGrade();

    Widget buildNavContent({required bool isDesktopSplit}) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (var gi = 0; gi < groups.length; gi++) ...[
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
                decoration: BoxDecoration(
                  color: colors.surfaceContainer.withValues(alpha: 0.85),
                  border: Border(
                    top: gi == 0 ? BorderSide.none : BorderSide(color: colors.outlineVariant.withValues(alpha: 0.45)),
                    bottom: BorderSide(color: colors.outlineVariant.withValues(alpha: 0.4)),
                  ),
                ),
                child: Row(
                  children: [
                    Text(
                      'GRADE ${groups[gi].$1}',
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: colors.primary,
                        fontWeight: FontWeight.w900,
                        letterSpacing: 0.8,
                      ),
                    ),
                    const Spacer(),
                    Text(
                      '${groups[gi].$2.length} ${groups[gi].$2.length == 1 ? 'class' : 'classes'}',
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: colors.onSurfaceVariant,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
              for (var i = 0; i < groups[gi].$2.length; i++) ...[
                if (i > 0) Divider(height: 1, color: colors.outlineVariant.withValues(alpha: 0.3)),
                () {
                  final s = groups[gi].$2[i];
                  final isSelected = isDesktopSplit && s.aralClass.id == selected.aralClass.id;
                  return _ClassNavigatorRow(
                    summary: s,
                    cap: cap,
                    minLearners: minLearners,
                    tutor: s.aralClass.tutorId == null ? null : tutorsById[s.aralClass.tutorId!],
                    selected: isSelected,
                    onTap: () => isDesktopSplit ? onSelect(s) : onOpenFull(s),
                  );
                }(),
              ],
            ],
          ],
        );

    return LayoutBuilder(
      builder: (context, box) {
        final split = box.maxWidth >= 860;
        if (!split) {
          return Material(
            color: colors.surfaceContainerLow,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(BasaRadius.large),
              side: BorderSide(color: colors.outlineVariant.withValues(alpha: 0.7)),
            ),
            clipBehavior: Clip.antiAlias,
            child: buildNavContent(isDesktopSplit: false),
          );
        }

        // Desktop Split Master-Detail Workspace (equal 560px panels)
        final navPanel = Material(
          color: colors.surfaceContainerLow,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(BasaRadius.large),
            side: BorderSide(color: colors.outlineVariant.withValues(alpha: 0.7)),
          ),
          clipBehavior: Clip.antiAlias,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                color: colors.surfaceContainer,
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                child: Row(
                  children: [
                    Icon(Icons.class_outlined, size: 17, color: colors.primary),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Classes (${items.length})',
                        style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w800),
                      ),
                    ),
                    Text(
                      'Select to inspect',
                      style: theme.textTheme.labelSmall?.copyWith(color: colors.onSurfaceVariant),
                    ),
                  ],
                ),
              ),
              Divider(height: 1, color: colors.outlineVariant.withValues(alpha: 0.5)),
              Expanded(
                child: Scrollbar(
                  controller: navScrollController,
                  thumbVisibility: items.length > 6,
                  child: SingleChildScrollView(
                    controller: navScrollController,
                    child: buildNavContent(isDesktopSplit: true),
                  ),
                ),
              ),
            ],
          ),
        );

        final spotlightPanel = _ClassSpotlightPanel(
          summary: selected,
          cap: cap,
          minLearners: minLearners,
          tutor: selected.aralClass.tutorId == null ? null : tutorsById[selected.aralClass.tutorId!],
          reloadKey: reloadKey,
          scrollController: spotlightScrollController,
          onOpenFull: () => onOpenFull(selected),
          onQuickEdit: onQuickEdit == null ? null : () => onQuickEdit!(selected),
          onPlaceLearner: onPlaceLearner == null ? null : () => onPlaceLearner!(selected),
        );

        final splitRow = Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(flex: 38, child: navPanel),
            const SizedBox(width: 16),
            Expanded(flex: 62, child: spotlightPanel),
          ],
        );

        return fillAvailableHeight ? splitRow : SizedBox(height: _kFallbackHeight, child: splitRow);
      },
    );
  }
}

class _ClassNavigatorRow extends StatelessWidget {
  final AralClassSummary summary;
  final int cap;
  final int minLearners;
  final User? tutor;
  final bool selected;
  final VoidCallback onTap;

  const _ClassNavigatorRow({
    required this.summary,
    required this.cap,
    required this.minLearners,
    required this.tutor,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final dark = theme.brightness == Brightness.dark;
    final c = summary.aralClass;
    final active = summary.activeLearners;
    final warnAmber = HSLColor.fromAHSL(1, 42, dark ? 0.88 : 0.84, dark ? 0.62 : 0.40).toColor();
    final seatColor = active > cap
        ? colors.error
        : (active >= cap || (minLearners > 0 && active < minLearners))
            ? warnAmber
            : colors.tertiary;
    final tutorName = tutor == null
        ? 'Unassigned tutor'
        : (tutor!.fullName.trim().isEmpty ? tutor!.email : tutor!.fullName);

    return InkWell(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 120),
        color: selected ? colors.primaryContainer.withValues(alpha: dark ? 0.28 : 0.36) : Colors.transparent,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
        child: Row(
          children: [
            AnimatedContainer(
              duration: const Duration(milliseconds: 120),
              width: 4,
              height: 36,
              margin: const EdgeInsets.only(right: 10),
              decoration: BoxDecoration(
                color: selected ? colors.primary : Colors.transparent,
                borderRadius: BorderRadius.circular(99),
              ),
            ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          c.className,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            fontWeight: selected ? FontWeight.w900 : FontWeight.w800,
                            color: selected ? colors.primary : colors.onSurface,
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Text(
                        c.program?.label ?? 'Mixed',
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: colors.onSurfaceVariant,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 3),
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          tutorName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: tutor == null ? warnAmber : colors.onSurfaceVariant,
                            fontWeight: tutor == null ? FontWeight.w700 : FontWeight.w500,
                          ),
                        ),
                      ),
                      if (c.sessionType != null) ...[
                        const SizedBox(width: 6),
                        _SessionTypePill(type: c.sessionType!),
                      ],
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                color: seatColor.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(999),
                border: Border.all(color: seatColor.withValues(alpha: 0.45)),
              ),
              child: Text(
                '$active/$cap',
                style: theme.textTheme.labelSmall?.copyWith(
                  color: seatColor,
                  fontWeight: FontWeight.w800,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ClassSpotlightPanel extends StatelessWidget {
  final AralClassSummary summary;
  final int cap;
  final int minLearners;
  final User? tutor;
  final int reloadKey;
  final ScrollController scrollController;
  final VoidCallback onOpenFull;
  final VoidCallback? onQuickEdit;
  final VoidCallback? onPlaceLearner;

  const _ClassSpotlightPanel({
    required this.summary,
    required this.cap,
    required this.minLearners,
    required this.tutor,
    required this.reloadKey,
    required this.scrollController,
    required this.onOpenFull,
    this.onQuickEdit,
    this.onPlaceLearner,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final dark = theme.brightness == Brightness.dark;
    final c = summary.aralClass;
    final active = summary.activeLearners;
    final overMax = active > cap;
    final full = active == cap;
    final belowMin = minLearners > 0 && active < minLearners;
    final openSeats = (cap - active).clamp(0, cap);

    final warnAmber = HSLColor.fromAHSL(1, 42, dark ? 0.88 : 0.84, dark ? 0.62 : 0.40).toColor();
    final seatColor = overMax
        ? colors.error
        : (full || belowMin)
            ? warnAmber
            : colors.tertiary;
    final seatStatus = overMax
        ? 'Over max (+${active - cap})'
        : full
            ? 'Full'
            : belowMin
                ? 'Below min ($minLearners)'
                : '$openSeats open';

    final att = summary.attendance;
    final ratePct = att.rate == null ? null : (att.rate! * 100).round();
    final attColor = ratePct == null
        ? colors.onSurfaceVariant
        : ratePct >= 85
            ? colors.tertiary
            : ratePct >= 70
                ? warnAmber
                : colors.error;
    final tutorName = tutor == null
        ? 'Unassigned tutor'
        : (tutor!.fullName.trim().isEmpty ? tutor!.email : tutor!.fullName);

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
          // Top Spotlight Header
          Container(
            color: colors.surfaceContainer,
            padding: const EdgeInsets.fromLTRB(18, 14, 14, 14),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 42,
                  height: 42,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: colors.primaryContainer,
                    borderRadius: BorderRadius.circular(11),
                  ),
                  child: Text(
                    'G${c.gradeLevel}',
                    style: theme.textTheme.titleSmall?.copyWith(
                      color: colors.onPrimaryContainer,
                      fontWeight: FontWeight.w900,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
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
                            c.className,
                            style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w900),
                          ),
                          if (c.sessionType != null) _SessionTypePill(type: c.sessionType!),
                          if (summary.nextCheckInAfter != null)
                            StatusChip(
                              'Check-in @ ${summary.nextCheckInAfter}',
                              tone: StatusTone.warn,
                              icon: Icons.assignment_outlined,
                              shrink: true,
                            ),
                        ],
                      ),
                      const SizedBox(height: 3),
                      Text(
                        'Grade ${c.gradeLevel} · ${c.program?.label ?? 'Mixed programs'} · SY ${c.schoolYear}',
                        style: theme.textTheme.bodySmall?.copyWith(color: colors.onSurfaceVariant),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    if (onQuickEdit != null)
                      OutlinedButton.icon(
                        onPressed: onQuickEdit,
                        icon: const Icon(Icons.edit_outlined, size: 15),
                        label: const Text('Edit'),
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size(0, 34),
                          padding: const EdgeInsets.symmetric(horizontal: 10),
                        ),
                      ),
                    if (onPlaceLearner != null)
                      OutlinedButton.icon(
                        onPressed: onPlaceLearner,
                        icon: const Icon(Icons.person_add_outlined, size: 15),
                        label: const Text('Place'),
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size(0, 34),
                          padding: const EdgeInsets.symmetric(horizontal: 10),
                        ),
                      ),
                    FilledButton.icon(
                      onPressed: onOpenFull,
                      icon: const Icon(Icons.open_in_new_rounded, size: 15),
                      label: const Text('Open class'),
                      style: FilledButton.styleFrom(
                        minimumSize: const Size(0, 34),
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),

          Divider(height: 1, color: colors.outlineVariant.withValues(alpha: 0.5)),

          // Scrollable Spotlight Body
          Expanded(
            child: Scrollbar(
              controller: scrollController,
              thumbVisibility: true,
              child: SingleChildScrollView(
                controller: scrollController,
                padding: const EdgeInsets.all(18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // Logistics Strip (Tutor + Room + Schedule)
                    Container(
                      padding: const EdgeInsets.all(13),
                      decoration: BoxDecoration(
                        color: colors.surfaceContainer.withValues(alpha: 0.65),
                        borderRadius: BorderRadius.circular(BasaRadius.medium),
                        border: Border.all(color: colors.outlineVariant.withValues(alpha: 0.45)),
                      ),
                      child: Wrap(
                        spacing: 18,
                        runSpacing: 8,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (tutor != null)
                                SizedBox(width: 24, height: 24, child: FittedBox(child: UserAvatar(user: tutor!)))
                              else
                                Icon(Icons.person_off_outlined, size: 18, color: warnAmber),
                              const SizedBox(width: 8),
                              Text(
                                tutorName,
                                style: theme.textTheme.bodyMedium?.copyWith(
                                  fontWeight: FontWeight.w800,
                                  color: tutor == null ? warnAmber : colors.onSurface,
                                ),
                              ),
                            ],
                          ),
                          _MetaItem(
                            icon: Icons.meeting_room_outlined,
                            text: c.room?.trim().isNotEmpty == true ? c.room! : 'No room set',
                            muted: c.room?.trim().isNotEmpty != true,
                          ),
                          _MetaItem(
                            icon: Icons.schedule_rounded,
                            text: c.schedule?.trim().isNotEmpty == true ? c.schedule! : 'No schedule set',
                            muted: c.schedule?.trim().isNotEmpty != true,
                          ),
                        ],
                      ),
                    ),

                    if (c.notes != null && c.notes!.trim().isNotEmpty) ...[
                      const SizedBox(height: 8),
                      Text(
                        'Note: ${c.notes!}',
                        style: theme.textTheme.bodySmall?.copyWith(color: colors.onSurfaceVariant),
                      ),
                    ],

                    const SizedBox(height: 14),

                    // Side-by-side Live Meters: Seats + Attendance Breakdown
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Container(
                            padding: const EdgeInsets.all(13),
                            decoration: BoxDecoration(
                              color: colors.surfaceContainer.withValues(alpha: 0.45),
                              borderRadius: BorderRadius.circular(BasaRadius.medium),
                              border: Border.all(color: colors.outlineVariant.withValues(alpha: 0.45)),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                  children: [
                                    Text(
                                      'SEAT CAPACITY',
                                      style: theme.textTheme.labelSmall?.copyWith(
                                        color: colors.onSurfaceVariant,
                                        fontWeight: FontWeight.w800,
                                        letterSpacing: 0.6,
                                      ),
                                    ),
                                    Text(
                                      seatStatus,
                                      style: theme.textTheme.labelSmall?.copyWith(
                                        color: seatColor,
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 6),
                                Text(
                                  '$active / $cap seats',
                                  style: theme.textTheme.titleMedium?.copyWith(
                                    fontWeight: FontWeight.w900,
                                    fontFeatures: const [FontFeature.tabularFigures()],
                                  ),
                                ),
                                const SizedBox(height: 8),
                                ClipRRect(
                                  borderRadius: BorderRadius.circular(999),
                                  child: LinearProgressIndicator(
                                    value: cap <= 0 ? 0 : (active / cap).clamp(0.0, 1.0),
                                    minHeight: 7,
                                    backgroundColor: colors.surfaceContainerHighest.withValues(alpha: 0.75),
                                    valueColor: AlwaysStoppedAnimation<Color>(seatColor),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Container(
                            padding: const EdgeInsets.all(13),
                            decoration: BoxDecoration(
                              color: colors.surfaceContainer.withValues(alpha: 0.45),
                              borderRadius: BorderRadius.circular(BasaRadius.medium),
                              border: Border.all(color: colors.outlineVariant.withValues(alpha: 0.45)),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                  children: [
                                    Text(
                                      'ATTENDANCE (${summary.sessions} SESSIONS)',
                                      style: theme.textTheme.labelSmall?.copyWith(
                                        color: colors.onSurfaceVariant,
                                        fontWeight: FontWeight.w800,
                                        letterSpacing: 0.5,
                                      ),
                                    ),
                                    Text(
                                      ratePct == null ? '—' : '$ratePct%',
                                      style: theme.textTheme.labelLarge?.copyWith(
                                        color: attColor,
                                        fontWeight: FontWeight.w900,
                                        fontFeatures: const [FontFeature.tabularFigures()],
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 6),
                                Text(
                                  att.marked == 0
                                      ? 'No attendance marked yet'
                                      : '${att.present} present · ${att.absent} absent · ${att.excused} excused',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: theme.textTheme.bodySmall?.copyWith(
                                    color: colors.onSurfaceVariant,
                                    fontWeight: FontWeight.w600,
                                    fontFeatures: const [FontFeature.tabularFigures()],
                                  ),
                                ),
                                const SizedBox(height: 9),
                                ClipRRect(
                                  borderRadius: BorderRadius.circular(999),
                                  child: SizedBox(
                                    height: 7,
                                    child: att.marked == 0
                                        ? ColoredBox(color: colors.surfaceContainerHighest.withValues(alpha: 0.75))
                                        : Row(
                                            children: [
                                              if (att.present > 0)
                                                Expanded(flex: att.present, child: ColoredBox(color: colors.tertiary)),
                                              if (att.excused > 0)
                                                Expanded(flex: att.excused, child: ColoredBox(color: warnAmber)),
                                              if (att.absent > 0)
                                                Expanded(flex: att.absent, child: ColoredBox(color: colors.error)),
                                            ],
                                          ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),

                    const SizedBox(height: 16),

                    // Live Enrolled Learners Preview
                    Row(
                      children: [
                        Text(
                          'ENROLLED LEARNERS',
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: colors.primary,
                            fontWeight: FontWeight.w900,
                            letterSpacing: 0.8,
                          ),
                        ),
                        const Spacer(),
                        TextButton(
                          onPressed: onOpenFull,
                          style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
                          child: const Text('Progress & Attention →'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    LoadView<(List<AralEnrollment>, Map<int, String>)>(
                      where: 'AralClassSpotlight',
                      reloadKey: '${c.id}-$reloadKey',
                      loadingLabel: 'Loading class learners…',
                      load: (vms) async {
                        final r = await vms.aralClass.classRoster(c.id!);
                        return (r, await vms.aralSession.learnerNames(r));
                      },
                      builder: (context, rosterData, _) {
                        final (roster, names) = rosterData;
                        if (roster.isEmpty) {
                          return Container(
                            padding: const EdgeInsets.all(16),
                            decoration: BoxDecoration(
                              color: colors.surfaceContainer.withValues(alpha: 0.35),
                              borderRadius: BorderRadius.circular(BasaRadius.medium),
                              border: Border.all(color: colors.outlineVariant.withValues(alpha: 0.4)),
                            ),
                            child: Text(
                              'No learners placed in ${c.className} yet.',
                              style: theme.textTheme.bodySmall?.copyWith(color: colors.onSurfaceVariant),
                            ),
                          );
                        }
                        return Material(
                          color: colors.surfaceContainer.withValues(alpha: 0.4),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(BasaRadius.medium),
                            side: BorderSide(color: colors.outlineVariant.withValues(alpha: 0.45)),
                          ),
                          clipBehavior: Clip.antiAlias,
                          child: Column(
                            children: [
                              for (var i = 0; i < roster.length; i++) ...[
                                if (i > 0) Divider(height: 1, color: colors.outlineVariant.withValues(alpha: 0.3)),
                                () {
                                  final e = roster[i];
                                  final name = names[e.studentId] ?? 'Learner ${e.studentId}';
                                  return InkWell(
                                    onTap: () => Navigator.of(context).push(MaterialPageRoute(
                                      builder: (_) => LearnerAralScreen(enrollmentId: e.id!, name: name),
                                    )),
                                    child: Padding(
                                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
                                      child: Row(
                                        children: [
                                          SizedBox(
                                            width: 28,
                                            height: 28,
                                            child: FittedBox(child: LetterBadge(initialOf(name))),
                                          ),
                                          const SizedBox(width: 10),
                                          Expanded(
                                            child: Text(
                                              name,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: theme.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w700),
                                            ),
                                          ),
                                          const SizedBox(width: 8),
                                          Text(
                                            aralProgramLabel(e),
                                            style: theme.textTheme.labelSmall?.copyWith(
                                              color: colors.onSurfaceVariant,
                                              fontWeight: FontWeight.w600,
                                            ),
                                          ),
                                          const SizedBox(width: 8),
                                          aralStatusChip(e),
                                          const SizedBox(width: 4),
                                          Icon(Icons.chevron_right_rounded, size: 17, color: colors.onSurfaceVariant),
                                        ],
                                      ),
                                    ),
                                  );
                                }(),
                              ],
                            ],
                          ),
                        );
                      },
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _SessionTypePill extends StatelessWidget {
  final AralSessionType type;

  const _SessionTypePill({required this.type});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final isPullOut = type == AralSessionType.pullOut;
    final tint = isPullOut ? colors.primary : colors.tertiary;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        color: tint.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: tint.withValues(alpha: 0.4)),
      ),
      child: Text(
        type.label,
        style: theme.textTheme.labelSmall?.copyWith(
          color: tint,
          fontWeight: FontWeight.w800,
          fontSize: 10.5,
        ),
      ),
    );
  }
}

class _MetaItem extends StatelessWidget {
  final IconData icon;
  final String text;
  final bool muted;

  const _MetaItem({required this.icon, required this.text, this.muted = false});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 14, color: colors.onSurfaceVariant.withValues(alpha: muted ? 0.55 : 0.9)),
        const SizedBox(width: 5),
        Flexible(
          child: Text(
            text,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.bodySmall?.copyWith(
              color: muted ? colors.onSurfaceVariant.withValues(alpha: 0.65) : colors.onSurfaceVariant,
              fontStyle: muted ? FontStyle.italic : FontStyle.normal,
              fontWeight: FontWeight.w500,
            ),
          ),
        ),
      ],
    );
  }
}

class _ClassesScheduleTable extends StatelessWidget {
  final List<AralClassSummary> items;
  final int cap;
  final int minLearners;
  final Map<String, User> tutorsById;
  final bool fillAvailableHeight;
  final ScrollController scrollController;
  final ScrollController verticalScrollController;
  final ValueChanged<AralClassSummary> onOpen;
  final ValueChanged<AralClassSummary>? onQuickEdit;

  const _ClassesScheduleTable({
    required this.items,
    required this.cap,
    required this.minLearners,
    required this.tutorsById,
    required this.fillAvailableHeight,
    required this.scrollController,
    required this.verticalScrollController,
    required this.onOpen,
    this.onQuickEdit,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final dark = theme.brightness == Brightness.dark;
    final warnAmber = HSLColor.fromAHSL(1, 42, dark ? 0.88 : 0.84, dark ? 0.62 : 0.40).toColor();

    Widget buildRows() => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (var i = 0; i < items.length; i++) ...[
              if (i > 0) Divider(height: 1, color: colors.outlineVariant.withValues(alpha: 0.35)),
              () {
                final s = items[i];
                final c = s.aralClass;
                final tutor = c.tutorId == null ? null : tutorsById[c.tutorId!];
                final tutorName = tutor == null
                    ? null
                    : (tutor.fullName.trim().isEmpty ? tutor.email : tutor.fullName);
                final ratePct = s.attendance.rate == null ? null : (s.attendance.rate! * 100).round();
                final seatColor = s.activeLearners > cap
                    ? colors.error
                    : (s.activeLearners >= cap || (minLearners > 0 && s.activeLearners < minLearners))
                        ? warnAmber
                        : colors.tertiary;
                return InkWell(
                  onTap: () => onOpen(s),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
                    child: Row(
                      children: [
                        Expanded(
                          flex: 24,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Flexible(
                                    child: Text(
                                      c.className,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: theme.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w800),
                                    ),
                                  ),
                                  if (onQuickEdit != null) ...[
                                    const SizedBox(width: 4),
                                    InkWell(
                                      borderRadius: BorderRadius.circular(6),
                                      onTap: () => onQuickEdit!(s),
                                      child: Padding(
                                        padding: const EdgeInsets.all(3),
                                        child: Icon(Icons.edit_outlined, size: 14, color: colors.onSurfaceVariant),
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                              const SizedBox(height: 3),
                              Wrap(
                                spacing: 6,
                                runSpacing: 3,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                children: [
                                  Text(
                                    'G${c.gradeLevel} · ${c.program?.label ?? 'Mixed'}',
                                    style: theme.textTheme.labelSmall?.copyWith(color: colors.onSurfaceVariant),
                                  ),
                                  if (c.sessionType != null) _SessionTypePill(type: c.sessionType!),
                                ],
                              ),
                            ],
                          ),
                        ),
                        Expanded(
                          flex: 20,
                          child: Text(
                            tutorName ?? 'Unassigned',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodySmall?.copyWith(
                              fontWeight: FontWeight.w700,
                              color: tutorName == null ? warnAmber : colors.onSurface,
                            ),
                          ),
                        ),
                        Expanded(
                          flex: 24,
                          child: Text(
                            [c.room, c.schedule].where((x) => x != null && x.trim().isNotEmpty).join(' · ').isEmpty
                                ? '—'
                                : [c.room, c.schedule].where((x) => x != null && x.trim().isNotEmpty).join(' · '),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodySmall?.copyWith(color: colors.onSurfaceVariant),
                          ),
                        ),
                        Expanded(
                          flex: 12,
                          child: Text(
                            '${s.activeLearners}/$cap',
                            textAlign: TextAlign.center,
                            style: theme.textTheme.labelLarge?.copyWith(
                              color: seatColor,
                              fontWeight: FontWeight.w800,
                              fontFeatures: const [FontFeature.tabularFigures()],
                            ),
                          ),
                        ),
                        Expanded(
                          flex: 10,
                          child: Text(
                            '${s.sessions}',
                            textAlign: TextAlign.center,
                            style: theme.textTheme.labelLarge?.copyWith(
                              fontWeight: FontWeight.w700,
                              fontFeatures: const [FontFeature.tabularFigures()],
                            ),
                          ),
                        ),
                        Expanded(
                          flex: 10,
                          child: Text(
                            ratePct == null ? '—' : '$ratePct%',
                            textAlign: TextAlign.right,
                            style: theme.textTheme.labelLarge?.copyWith(
                              fontWeight: FontWeight.w800,
                              color: ratePct == null
                                  ? colors.onSurfaceVariant
                                  : ratePct >= 85
                                      ? colors.tertiary
                                      : warnAmber,
                              fontFeatures: const [FontFeature.tabularFigures()],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              }(),
            ],
          ],
        );

    return Material(
      color: colors.surfaceContainerLow,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(BasaRadius.large),
        side: BorderSide(color: colors.outlineVariant.withValues(alpha: 0.7)),
      ),
      clipBehavior: Clip.antiAlias,
      child: LayoutBuilder(
        builder: (context, box) {
          final tableWidth = box.maxWidth < 860 ? 860.0 : box.maxWidth;
          final tableBody = SizedBox(
            width: tableWidth,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Container(
                  color: colors.surfaceContainer,
                  padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
                  child: Row(
                    children: [
                      _th(theme, colors, 'CLASS & PROGRAM', flex: 24),
                      _th(theme, colors, 'TUTOR', flex: 20),
                      _th(theme, colors, 'ROOM & SCHEDULE', flex: 24),
                      _th(theme, colors, 'SEATS', flex: 12, center: true),
                      _th(theme, colors, 'SESSIONS', flex: 10, center: true),
                      _th(theme, colors, 'ATTEND.', flex: 10, right: true),
                    ],
                  ),
                ),
                Divider(height: 1, color: colors.outlineVariant.withValues(alpha: 0.5)),
                if (fillAvailableHeight)
                  Expanded(
                    child: Scrollbar(
                      controller: verticalScrollController,
                      thumbVisibility: items.length > 6,
                      child: SingleChildScrollView(
                        controller: verticalScrollController,
                        child: buildRows(),
                      ),
                    ),
                  )
                else
                  buildRows(),
              ],
            ),
          );

          if (box.maxWidth >= 860) return tableBody;
          return Scrollbar(
            controller: scrollController,
            thumbVisibility: true,
            child: SingleChildScrollView(
              controller: scrollController,
              scrollDirection: Axis.horizontal,
              child: tableBody,
            ),
          );
        },
      ),
    );
  }

  Widget _th(ThemeData theme, ColorScheme colors, String label, {required int flex, bool center = false, bool right = false}) =>
      Expanded(
        flex: flex,
        child: Text(
          label,
          textAlign: right ? TextAlign.right : (center ? TextAlign.center : TextAlign.left),
          style: theme.textTheme.labelSmall?.copyWith(
            color: colors.onSurfaceVariant,
            fontWeight: FontWeight.w800,
            letterSpacing: 0.7,
          ),
        ),
      );
}

class _PaginationFooter extends StatelessWidget {
  final int start;
  final int end;
  final int total;
  final int page;
  final int totalPages;
  final int rowsPerPage;
  final List<int> options;
  final ValueChanged<int> onRowsPerPageChanged;
  final ValueChanged<int> onPageChanged;

  const _PaginationFooter({
    required this.start,
    required this.end,
    required this.total,
    required this.page,
    required this.totalPages,
    required this.rowsPerPage,
    required this.options,
    required this.onRowsPerPageChanged,
    required this.onPageChanged,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Wrap(
      spacing: 12,
      runSpacing: 8,
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Text(
          'Showing $start–$end of $total',
          style: theme.textTheme.bodySmall?.copyWith(
            color: colors.onSurfaceVariant,
            fontWeight: FontWeight.w600,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
        Wrap(
          spacing: 8,
          runSpacing: 6,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            PopupMenuButton<int>(
              onSelected: onRowsPerPageChanged,
              itemBuilder: (_) => [
                for (final n in options)
                  PopupMenuItem<int>(value: n, child: Text(n == 0 ? 'Show all' : '$n per page')),
              ],
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(
                  color: colors.surfaceContainerLow,
                  borderRadius: BorderRadius.circular(BasaRadius.small),
                  border: Border.all(color: colors.outlineVariant.withValues(alpha: 0.7)),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      rowsPerPage == 0 ? 'All' : '$rowsPerPage / page',
                      style: theme.textTheme.labelMedium?.copyWith(fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(width: 2),
                    Icon(Icons.arrow_drop_down_rounded, size: 18, color: colors.onSurfaceVariant),
                  ],
                ),
              ),
            ),
            OutlinedButton.icon(
              onPressed: page > 0 ? () => onPageChanged(page - 1) : null,
              icon: const Icon(Icons.chevron_left_rounded, size: 18),
              label: const Text('Prev'),
              style: OutlinedButton.styleFrom(
                minimumSize: const Size(0, 34),
                padding: const EdgeInsets.symmetric(horizontal: 10),
              ),
            ),
            Text(
              '${page + 1} / $totalPages',
              style: theme.textTheme.labelMedium?.copyWith(
                fontWeight: FontWeight.w700,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
            OutlinedButton.icon(
              onPressed: page + 1 < totalPages ? () => onPageChanged(page + 1) : null,
              icon: const Icon(Icons.chevron_right_rounded, size: 18),
              label: const Text('Next'),
              iconAlignment: IconAlignment.end,
              style: OutlinedButton.styleFrom(
                minimumSize: const Size(0, 34),
                padding: const EdgeInsets.symmetric(horizontal: 10),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------- class detail

enum _ClassDetailTab { roster, progress, attention }

enum _RosterStatusFilter { all, active, exited }

class _ClassDetailPayload {
  final AralClass aralClass;
  final List<AralEnrollment> roster;
  final Map<int, String> names;
  final int cap;
  final int minLearners;
  final AralClassSummary summary;
  final User? tutor;
  final List<AralLearnerProgress> progress;
  final List<AralNoImprovement> attention;

  const _ClassDetailPayload({
    required this.aralClass,
    required this.roster,
    required this.names,
    required this.cap,
    required this.minLearners,
    required this.summary,
    required this.tutor,
    required this.progress,
    required this.attention,
  });
}

class AralClassScreen extends StatefulWidget {
  final int classId;
  final AralClassEditor? editor;
  const AralClassScreen({super.key, required this.classId, this.editor});

  @override
  State<AralClassScreen> createState() => _AralClassScreenState();
}

class _AralClassScreenState extends State<AralClassScreen> {
  int _reload = 0;
  _ClassDetailTab _tab = _ClassDetailTab.roster;
  String _search = '';
  _RosterStatusFilter _rosterFilter = _RosterStatusFilter.all;

  Future<void> _after(Future<bool> change) async {
    if (await change && mounted) setState(() => _reload++);
  }

  @override
  Widget build(BuildContext context) {
    final editor = widget.editor;
    final wide = isWideScreen(context);
    return LoadView<_ClassDetailPayload>(
      where: 'AralClass',
      reloadKey: _reload,
      loadingLabel: 'Loading class details…',
      load: (vms) async {
        final c = await vms.aralClass.getClass(widget.classId);
        final roster = await vms.aralClass.classRoster(widget.classId);
        final names = await vms.aralSession.learnerNames(roster);
        final cap = await vms.aralClass.classMax(c.schoolId);
        final minLearners = await vms.aralClass.classMin(c.schoolId);
        final summary = await vms.aralSession.classSummary(widget.classId);
        User? tutor;
        if (c.tutorId != null) {
          try {
            final tutors = await vms.aral.tutors(schoolId: c.schoolId, schoolYear: c.schoolYear);
            tutor = tutors.where((t) => t.tutor.id == c.tutorId).firstOrNull?.tutor;
          } catch (_) {}
        }
        var progress = const <AralLearnerProgress>[];
        try {
          progress = await vms.aralClass.classProgress(widget.classId);
        } catch (_) {}
        var attention = const <AralNoImprovement>[];
        try {
          attention = await vms.aralClass.noImprovement(widget.classId);
        } catch (_) {}
        return _ClassDetailPayload(
          aralClass: c,
          roster: roster,
          names: names,
          cap: cap,
          minLearners: minLearners,
          summary: summary,
          tutor: tutor,
          progress: progress,
          attention: attention,
        );
      },
      builder: (context, data, _) {
        final theme = Theme.of(context);
        final colors = theme.colorScheme;
        final c = data.aralClass;
        final roster = data.roster;
        final names = data.names;
        final cap = data.cap;
        final activeCount = roster.where((e) => e.status == AralStatus.active).length;
        final ratePct = data.summary.attendance.rate == null ? null : (data.summary.attendance.rate! * 100).round();
        final tutorName = data.tutor == null
            ? 'Unassigned tutor'
            : (data.tutor!.fullName.trim().isEmpty ? data.tutor!.email : data.tutor!.fullName);

        void place() => _after(editor!.place(context, c));

        final shownRoster = roster.where((e) {
          if (_rosterFilter == _RosterStatusFilter.active && e.status != AralStatus.active) return false;
          if (_rosterFilter == _RosterStatusFilter.exited && e.status == AralStatus.active) return false;
          return matchesSearch(_search, [names[e.studentId], aralProgramLabel(e)]);
        }).toList();

        return Scaffold(
          appBar: AppBar(
            title: const Text('ARAL class'),
            actions: [
              IconButton(
                tooltip: 'Refresh class',
                icon: const Icon(Icons.refresh_rounded),
                onPressed: () => setState(() => _reload++),
              ),
              if (editor != null)
                PopupMenuButton<String>(
                  tooltip: 'Class actions',
                  onSelected: (v) async {
                    if (v == 'edit') {
                      await _after(editor.editClass(context, c, hasLearners: roster.isNotEmpty));
                    } else if (v == 'delete') {
                      final nav = Navigator.of(context);
                      if (await editor.deleteClass(context, c) && mounted) nav.pop();
                    }
                  },
                  itemBuilder: (_) => const [
                    PopupMenuItem(value: 'edit', child: Text('Edit class details')),
                    PopupMenuItem(value: 'delete', child: Text('Delete class')),
                  ],
                ),
            ],
          ),
          floatingActionButton: editor != null && !wide
              ? mainActionFab(onPressed: place, icon: Icons.person_add, label: 'Place a learner')
              : null,
          body: PageBody(
            maxWidth: 1100,
            children: [
              // 1. Borderless Class Dossier Header
              LayoutBuilder(
                builder: (context, box) {
                  final compact = box.maxWidth < 760;
                  final heading = Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'ARAL CLASS · GRADE ${c.gradeLevel} · ${(c.program?.label ?? 'Mixed programs').toUpperCase()} · SY ${c.schoolYear}',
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
                        spacing: 10,
                        runSpacing: 6,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            c.className,
                            style: (compact ? theme.textTheme.headlineSmall : theme.textTheme.headlineMedium)
                                ?.copyWith(fontWeight: FontWeight.w800, letterSpacing: -0.3),
                          ),
                          if (c.sessionType != null) _SessionTypePill(type: c.sessionType!),
                          StatusChip(
                            '$activeCount/$cap seats',
                            tone: activeCount > cap
                                ? StatusTone.bad
                                : activeCount == cap
                                    ? StatusTone.warn
                                    : StatusTone.good,
                            shrink: true,
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 16,
                        runSpacing: 6,
                        children: [
                          _MetaItem(icon: Icons.badge_outlined, text: tutorName, muted: data.tutor == null),
                          if (c.room != null && c.room!.trim().isNotEmpty)
                            _MetaItem(icon: Icons.meeting_room_outlined, text: c.room!),
                          if (c.schedule != null && c.schedule!.trim().isNotEmpty)
                            _MetaItem(icon: Icons.schedule_rounded, text: c.schedule!),
                          _MetaItem(
                            icon: Icons.event_note_outlined,
                            text: '${data.summary.sessions} sessions · ${ratePct == null ? 'no attendance' : '$ratePct% attendance'}',
                          ),
                        ],
                      ),
                      if (c.notes != null && c.notes!.trim().isNotEmpty) ...[
                        const SizedBox(height: 6),
                        Text(
                          c.notes!,
                          style: theme.textTheme.bodySmall?.copyWith(color: colors.onSurfaceVariant),
                        ),
                      ],
                    ],
                  );

                  final actions = editor == null
                      ? null
                      : Wrap(
                          spacing: 10,
                          runSpacing: 8,
                          children: [
                            OutlinedButton.icon(
                              onPressed: () => _after(editor.editClass(context, c, hasLearners: roster.isNotEmpty)),
                              icon: const Icon(Icons.edit_outlined, size: 17),
                              label: const Text('Edit class'),
                              style: OutlinedButton.styleFrom(minimumSize: const Size(0, 42)),
                            ),
                            if (wide)
                              FilledButton.icon(
                                onPressed: place,
                                icon: const Icon(Icons.person_add_outlined, size: 18),
                                label: const Text('Place a learner'),
                                style: FilledButton.styleFrom(minimumSize: const Size(0, 42)),
                              ),
                          ],
                        );

                  if (compact) {
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [heading, if (actions != null) ...[const SizedBox(height: 12), actions]],
                    );
                  }
                  return Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Expanded(child: heading),
                      if (actions != null) ...[const SizedBox(width: 16), actions],
                    ],
                  );
                },
              ),

              // 2. 3-Tab Class Workspace Bar (Roster | Progress | Needs Attention)
              Container(
                padding: const EdgeInsets.all(4),
                decoration: BoxDecoration(
                  color: colors.surfaceContainerLow,
                  borderRadius: BorderRadius.circular(BasaRadius.medium),
                  border: Border.all(color: colors.outlineVariant.withValues(alpha: 0.7)),
                ),
                child: Wrap(
                  spacing: 4,
                  runSpacing: 4,
                  children: [
                    _DetailTabPill(
                      label: 'Roster ($activeCount)',
                      icon: Icons.groups_outlined,
                      active: _tab == _ClassDetailTab.roster,
                      onTap: () => setState(() => _tab = _ClassDetailTab.roster),
                    ),
                    _DetailTabPill(
                      label: 'Progress (${data.progress.length})',
                      icon: Icons.trending_up_rounded,
                      active: _tab == _ClassDetailTab.progress,
                      onTap: () => setState(() => _tab = _ClassDetailTab.progress),
                    ),
                    _DetailTabPill(
                      label: 'Needs Attention (${data.attention.length})',
                      icon: Icons.flag_outlined,
                      alertCount: data.attention.length,
                      active: _tab == _ClassDetailTab.attention,
                      onTap: () => setState(() => _tab = _ClassDetailTab.attention),
                    ),
                  ],
                ),
              ),

              // 3. Active Tab Content
              AnimatedSwitcher(
                duration: const Duration(milliseconds: 170),
                child: KeyedSubtree(
                  key: ValueKey(_tab.name),
                  child: switch (_tab) {
                    _ClassDetailTab.roster => _buildRosterTab(context, data, shownRoster, editor),
                    _ClassDetailTab.progress => _buildProgressTab(context, data.progress),
                    _ClassDetailTab.attention => _buildAttentionTab(context, data.attention),
                  },
                ),
              ),

              if (editor != null && !wide) const SizedBox(height: 72),
            ],
          ),
        );
      },
    );
  }

  Widget _buildRosterTab(
    BuildContext context,
    _ClassDetailPayload data,
    List<AralEnrollment> shown,
    AralClassEditor? editor,
  ) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    if (data.roster.isEmpty) {
      return EmptyNote(
        'No learners placed yet.${editor != null ? ' Add one with Place a learner.' : ''}',
        icon: Icons.person_add_alt_outlined,
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 10,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 280),
              child: SearchField(
                label: 'Search learner name',
                onChanged: (v) => setState(() => _search = v),
              ),
            ),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final f in _RosterStatusFilter.values)
                  ChoiceChip(
                    label: Text(switch (f) {
                      _RosterStatusFilter.all => 'All (${data.roster.length})',
                      _RosterStatusFilter.active =>
                        'Active (${data.roster.where((e) => e.status == AralStatus.active).length})',
                      _RosterStatusFilter.exited =>
                        'Exited (${data.roster.where((e) => e.status != AralStatus.active).length})',
                    }),
                    selected: _rosterFilter == f,
                    visualDensity: VisualDensity.compact,
                    onSelected: (_) => setState(() => _rosterFilter = f),
                  ),
              ],
            ),
          ],
        ),
        const SizedBox(height: 12),
        if (shown.isEmpty)
          const EmptyNote('No learners match.', icon: Icons.search_off_rounded)
        else
          Material(
            color: colors.surfaceContainerLow,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(BasaRadius.large),
              side: BorderSide(color: colors.outlineVariant.withValues(alpha: 0.7)),
            ),
            clipBehavior: Clip.antiAlias,
            child: Column(
              children: [
                for (var i = 0; i < shown.length; i++) ...[
                  if (i > 0) Divider(height: 1, color: colors.outlineVariant.withValues(alpha: 0.35)),
                  () {
                    final e = shown[i];
                    final name = data.names[e.studentId] ?? 'A learner not on this device';
                    return ListTile(
                      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                      leading: LetterBadge(initialOf(name)),
                      title: Text(name, style: theme.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w700)),
                      subtitle: Text(aralProgramLabel(e), style: theme.textTheme.bodySmall?.copyWith(color: colors.onSurfaceVariant)),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          aralStatusChip(e),
                          const SizedBox(width: 6),
                          if (editor != null)
                            IconButton(
                              tooltip: 'Take out of the class',
                              icon: const Icon(Icons.person_remove_outlined, size: 19),
                              onPressed: () => _after(editor.unplace(context, e)),
                            )
                          else
                            Icon(Icons.chevron_right_rounded, color: colors.onSurfaceVariant),
                        ],
                      ),
                      onTap: () => Navigator.of(context).push(MaterialPageRoute(
                        builder: (_) => LearnerAralScreen(enrollmentId: e.id!, name: name),
                      )),
                    );
                  }(),
                ],
              ],
            ),
          ),
      ],
    );
  }

  Widget _buildProgressTab(BuildContext context, List<AralLearnerProgress> items) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    if (items.isEmpty) {
      return const EmptyNote('No learner progress recorded for this class yet.', icon: Icons.trending_up_rounded);
    }

    String fmtNum(double? v, {String suffix = ''}) => v == null ? '—' : '${v.round()}$suffix';

    String metricsLine(AralLearnerProgress p) {
      final s = p.startNumbers;
      final l = p.latestNumbers;
      if (s == null && l == null) return 'No assessment numbers yet';
      final isPhil = p.instrument == AralLearnerProgress.philIri;
      final compSuffix = isPhil ? '%' : '';
      final wordsLabel = isPhil ? 'Word rec' : 'Correct words';
      return '$wordsLabel ${fmtNum(s?.correctWordsPct, suffix: '%')} → ${fmtNum(l?.correctWordsPct, suffix: '%')} · '
          'WPM ${fmtNum(s?.wpm)} → ${fmtNum(l?.wpm)} · '
          'Comp ${fmtNum(s?.comprehension, suffix: compSuffix)} → ${fmtNum(l?.comprehension, suffix: compSuffix)}';
    }

    StatusTone changeTone(AralProgressChange ch) => switch (ch) {
          AralProgressChange.up => StatusTone.good,
          AralProgressChange.same => StatusTone.warn,
          AralProgressChange.down => StatusTone.bad,
          AralProgressChange.notAssessedYet || AralProgressChange.noStartingResult => StatusTone.neutral,
        };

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
          for (var i = 0; i < items.length; i++) ...[
            if (i > 0) Divider(height: 1, color: colors.outlineVariant.withValues(alpha: 0.35)),
            () {
              final p = items[i];
              return InkWell(
                onTap: () => Navigator.of(context).push(MaterialPageRoute(
                  builder: (_) => LearnerAralScreen(enrollmentId: p.enrollment.id!, name: p.learnerName),
                )),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 13),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            child: Wrap(
                              spacing: 8,
                              runSpacing: 4,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                Text(p.learnerName, style: theme.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w800)),
                                Text(
                                  'G${p.grade} ${p.instrument}',
                                  style: theme.textTheme.labelSmall?.copyWith(color: colors.onSurfaceVariant, fontWeight: FontWeight.w700),
                                ),
                                if (p.exited) const StatusChip('Exited', tone: StatusTone.neutral, shrink: true),
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),
                          StatusChip(p.change.label, tone: changeTone(p.change), shrink: true),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Text(
                        '${p.startRoundLabel} ${p.startProfile ?? '—'}  →  '
                        '${p.latestRoundLabel ?? '—'} ${p.latestProfile ?? ''}'.trim(),
                        style: theme.textTheme.bodySmall?.copyWith(fontWeight: FontWeight.w700),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        metricsLine(p),
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: colors.onSurfaceVariant,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ],
                  ),
                ),
              );
            }(),
          ],
        ],
      ),
    );
  }

  Widget _buildAttentionTab(BuildContext context, List<AralNoImprovement> items) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    if (items.isEmpty) {
      return const EmptyNote('No learner needs attention', icon: Icons.check_circle_outline_rounded);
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
          for (var i = 0; i < items.length; i++) ...[
            if (i > 0) Divider(height: 1, color: colors.outlineVariant.withValues(alpha: 0.35)),
            () {
              final item = items[i];
              final p = item.progress;
              return InkWell(
                onTap: () => Navigator.of(context).push(MaterialPageRoute(
                  builder: (_) => LearnerAralScreen(enrollmentId: p.enrollment.id!, name: p.learnerName),
                )),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 13),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              '${p.learnerName} · Grade ${p.grade} ${p.instrument}',
                              style: theme.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w800),
                            ),
                          ),
                          Icon(Icons.chevron_right_rounded, size: 18, color: colors.onSurfaceVariant),
                        ],
                      ),
                      const SizedBox(height: 6),
                      for (final r in item.reasons)
                        Padding(
                          padding: const EdgeInsets.only(top: 3),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Icon(
                                r.kind == AralNoImprovementKind.checkin
                                    ? Icons.assignment_late_outlined
                                    : Icons.trending_flat_rounded,
                                size: 15,
                                color: colors.error,
                              ),
                              const SizedBox(width: 6),
                              Expanded(
                                child: Text(
                                  r.message,
                                  style: theme.textTheme.bodySmall?.copyWith(color: colors.onSurface),
                                ),
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
              );
            }(),
          ],
        ],
      ),
    );
  }
}

class _DetailTabPill extends StatelessWidget {
  final String label;
  final IconData icon;
  final bool active;
  final int alertCount;
  final VoidCallback onTap;

  const _DetailTabPill({
    required this.label,
    required this.icon,
    required this.active,
    required this.onTap,
    this.alertCount = 0,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Material(
      color: active ? colors.primaryContainer : Colors.transparent,
      borderRadius: BorderRadius.circular(BasaRadius.small),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                icon,
                size: 16,
                color: active
                    ? colors.onPrimaryContainer
                    : alertCount > 0
                        ? colors.error
                        : colors.onSurfaceVariant,
              ),
              const SizedBox(width: 6),
              Text(
                label,
                style: theme.textTheme.labelMedium?.copyWith(
                  color: active ? colors.onPrimaryContainer : colors.onSurfaceVariant,
                  fontWeight: active ? FontWeight.w800 : FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Tutors (docs/handoff/screens/aral.md): the school's tutors with their
/// classes and active learners.
class AralTutorsScreen extends StatefulWidget {
  const AralTutorsScreen({super.key});

  @override
  State<AralTutorsScreen> createState() => _AralTutorsScreenState();
}

class _AralTutorsScreenState extends State<AralTutorsScreen> {
  String? _year;
  String _filter = '';

  @override
  Widget build(BuildContext context) {
    final schoolId = mySchoolId(context);
    return Scaffold(
      appBar: AppBar(title: const Text('ARAL tutors')),
      body: schoolId == null
          ? const NeedsSchoolNote()
          : PageBody(
              children: [
                FilterBar(children: [
                  SchoolYearPicker(value: _year, onChanged: (y) => setState(() => _year = y)),
                  if (_year != null) SearchField(label: 'Search name or email', onChanged: (v) => setState(() => _filter = v)),
                ]),
                if (_year != null)
                  LoadView<List<({User tutor, int classes, int activeLearners})>>(
                    where: 'AralTutors',
                    reloadKey: _year,
                    load: (vms) => vms.aral.tutors(schoolId: schoolId, schoolYear: _year!),
                    builder: (context, list, _) {
                      if (list.isEmpty) return const EmptyNote('No tutors at this school.', icon: Icons.badge_outlined);
                      final shown = list.where((t) => matchesSearch(_filter, [t.tutor.fullName, t.tutor.email])).toList();
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          StatGrid(tiles: [
                            StatTile(label: 'Tutors', value: '${list.length}', icon: Icons.badge_outlined),
                            StatTile(
                              label: 'Classes',
                              value: '${list.fold<int>(0, (n, t) => n + t.classes)}',
                              icon: Icons.class_outlined,
                            ),
                            StatTile(
                              label: 'Active learners',
                              value: '${list.fold<int>(0, (n, t) => n + t.activeLearners)}',
                              icon: Icons.groups_outlined,
                            ),
                          ]),
                          const SizedBox(height: 16),
                          if (shown.isEmpty)
                            const EmptyNote('No tutors match.', icon: Icons.search_off)
                          else
                            ListCard(children: [
                              for (final t in shown)
                                ListRow(
                                  leading: UserAvatar(user: t.tutor),
                                  title: t.tutor.fullName.isEmpty ? t.tutor.email : t.tutor.fullName,
                                  subtitle: '${t.classes} class(es) · ${t.activeLearners} active learner(s)',
                                  trailing: [
                                    StatusChip(
                                      t.classes == 0 ? 'no class' : 'teaching',
                                      tone: t.classes == 0 ? StatusTone.neutral : StatusTone.good,
                                    ),
                                  ],
                                ),
                            ]),
                        ],
                      );
                    },
                  ),
              ],
            ),
    );
  }
}
