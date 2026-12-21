// lib/ui/aral/sessions_screen.dart
// Sessions and attendance (docs/handoff/screens/aral.md):
// - Auto-selects the active school year and first ARAL class (zero blank void).
// - Static desktop viewport with independent scrollable containers:
//   Left (38%): Month-grouped Session Logbook Timeline.
//   Right (62%): Live Attendance Roll Call Sheet (Present / Absent / Excused,
//   1-click mark-unmarked, stacked attendance bar, inline edit/delete).
// - Wide 2-column Log / Edit Session modal with duration presets, substitute
//   tutor selector (admin/coordinator), inline verbatim ViewModelException
//   handling, and vm.lastWarning display.
// - Excel export via TableExportViewModel.xlsx and upgraded phone AttendanceSheetScreen.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/models/aral_class.dart';
import '../../core/models/aral_session.dart';
import '../../core/models/export_table.dart';
import '../../core/models/region.dart';
import '../../core/models/school.dart';
import '../../core/models/user.dart';
import '../../viewmodels/aral_session_viewmodel.dart';
import '../../viewmodels/viewmodel_exception.dart';
import '../common/pickers.dart';
import '../common/screen_kit.dart';
import '../common/signed_in_user.dart';
import '../theme/basa_theme.dart';
import 'aral_common.dart';

const _kMonthNames = <String>[
  '',
  'January',
  'February',
  'March',
  'April',
  'May',
  'June',
  'July',
  'August',
  'September',
  'October',
  'November',
  'December',
];

const _kShortMonths = <String>[
  '',
  'Jan',
  'Feb',
  'Mar',
  'Apr',
  'May',
  'Jun',
  'Jul',
  'Aug',
  'Sep',
  'Oct',
  'Nov',
  'Dec',
];

const _kShortDays = <String>['', 'Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

String _monthKey(String heldOn) => heldOn.length >= 7 ? heldOn.substring(0, 7) : heldOn;

String _monthLabel(String ym) {
  final parts = ym.split('-');
  if (parts.length < 2) return ym;
  final y = parts[0];
  final m = int.tryParse(parts[1]) ?? 0;
  if (m < 1 || m > 12) return ym;
  return '${_kMonthNames[m]} $y';
}

String _friendlyDate(String heldOn) {
  final d = DateTime.tryParse(heldOn);
  if (d == null) return heldOn;
  return '${_kShortDays[d.weekday]}, ${_kShortMonths[d.month]} ${d.day}, ${d.year}';
}

String _shortDate(String heldOn) {
  final d = DateTime.tryParse(heldOn);
  if (d == null) return heldOn;
  return '${_kShortDays[d.weekday]}, ${_kShortMonths[d.month]} ${d.day}';
}

Color _amberColor(BuildContext context) {
  final dark = Theme.of(context).brightness == Brightness.dark;
  return HSLColor.fromAHSL(1, 42, dark ? 0.88 : 0.84, dark ? 0.62 : 0.40).toColor();
}

Color _markColor(BuildContext context, AralMark m) {
  final colors = Theme.of(context).colorScheme;
  return switch (m) {
    AralMark.present => colors.tertiary,
    AralMark.absent => colors.error,
    AralMark.excused => _amberColor(context),
  };
}

class _SessionsWorkspacePayload {
  final List<AralClass> classes;
  final AralClass? activeClass;
  final List<AralSession> sessions;
  final AralClassSummary? summary;
  final School? school;

  const _SessionsWorkspacePayload({
    required this.classes,
    required this.activeClass,
    required this.sessions,
    required this.summary,
    required this.school,
  });
}

class AralSessionsScreen extends StatefulWidget {
  const AralSessionsScreen({super.key});

  @override
  State<AralSessionsScreen> createState() => _AralSessionsScreenState();
}

class _AralSessionsScreenState extends State<AralSessionsScreen> {
  String? _year;
  int? _selectedClassId;
  int? _selectedSessionId;
  DateTime? _calendarMonth;
  bool _calendarExpanded = true;
  int _reload = 0;
  int _sheetReload = 0;

  String _search = '';
  String? _monthFilter; // 'YYYY-MM' or null
  AralSetup? _setupFilter; // null = All setups
  bool _exporting = false;

  final ScrollController _logbookScroll = ScrollController();
  final ScrollController _rollCallScroll = ScrollController();

  @override
  void dispose() {
    _logbookScroll.dispose();
    _rollCallScroll.dispose();
    super.dispose();
  }

  bool get _hasFilters => _search.trim().isNotEmpty || _monthFilter != null || _setupFilter != null;

  void _resetFilters() => setState(() {
        _search = '';
        _monthFilter = null;
        _setupFilter = null;
      });

  Future<void> _openSessionDialog(AralClass c, {AralSession? existing, DateTime? initialDate}) async {
    final vms = vmsOf(context);
    final me = vms.auth.currentUser;
    final canPickTutor = me != null && isAdminOrCoordinator(me);
    var tutors = const <({User tutor, int classes, int activeLearners})>[];
    if (canPickTutor) {
      try {
        tutors = await vms.aral.tutors(schoolId: c.schoolId, schoolYear: c.schoolYear);
      } catch (_) {}
    }
    if (!mounted) return;
    final saved = await showDialog<AralSession>(
      context: context,
      builder: (_) => _SessionFormDialog(
        aralClass: c,
        existing: existing,
        initialDate: initialDate,
        canPickTutor: canPickTutor,
        tutors: tutors,
      ),
    );
    if (saved == null || !mounted) return;
    final warning = vms.aralSession.lastWarning;
    showNote(context, warning != null ? 'Session saved. $warning' : 'Session saved.');
    final savedDate = DateTime.tryParse(saved.heldOn);
    setState(() {
      _selectedSessionId = saved.id;
      if (savedDate != null) _calendarMonth = DateTime(savedDate.year, savedDate.month);
      _reload++;
      _sheetReload++;
    });
  }

  Future<void> _deleteSession(AralSession s) async {
    if (!await confirm(
          context,
          title: 'Delete session ${s.sessionNo ?? ''}?',
          body: 'Its attendance marks will be deleted too.',
          action: 'Delete',
          destructive: true,
        ) ||
        !mounted) {
      return;
    }
    final vm = vmsOf(context).aralSession;
    final ok = await runStep(context, () => vm.deleteSession(s.id!), done: 'Session deleted.', where: 'AralSessions');
    if (ok && mounted) {
      setState(() {
        if (_selectedSessionId == s.id) _selectedSessionId = null;
        _reload++;
      });
    }
  }

  Future<void> _exportExcel(_SessionsWorkspacePayload payload, List<AralSession> rows) async {
    final c = payload.activeClass;
    if (_exporting || c == null) return;
    if (rows.isEmpty) {
      showNote(context, 'No sessions to export for the current filters.');
      return;
    }
    final tableExport = vmsOf(context).tableExport;
    final filters = <String>[
      'Class: ${c.className} (Grade ${c.gradeLevel})',
      if (_monthFilter != null) 'Month: ${_monthLabel(_monthFilter!)}',
      if (_setupFilter != null) 'Setup: ${_setupFilter!.label}',
      if (_search.trim().isNotEmpty) 'Search: ${_search.trim()}',
    ];
    final table = ExportTable(
      'ARAL Sessions - ${c.className}',
      school: payload.school?.schoolName,
      schoolYear: c.schoolYear,
      filters: filters,
      columns: const [
        ExportColumn('Session #', kind: ExportColumnKind.number),
        ExportColumn('Date'),
        ExportColumn('Minutes', kind: ExportColumnKind.number),
        ExportColumn('Setup'),
        ExportColumn('Lesson'),
        ExportColumn('Remarks'),
      ],
      rows: [
        for (final s in rows)
          [
            s.sessionNo,
            s.heldOn,
            s.minutes,
            s.setup.label,
            s.lesson ?? '',
            s.remarks ?? '',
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
      where: 'AralSessions.exportExcel',
    );
    if (!mounted) return;
    setState(() => _exporting = false);
    if (path != null) await showSaved(context, path);
  }

  String _buildEyebrow(School? school) {
    if (school == null) return 'ARAL-READING · SESSION LOGBOOK';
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
    final wide = isWideScreen(context);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Sessions and attendance'),
        actions: [
          IconButton(
            tooltip: 'Refresh sessions',
            icon: const Icon(Icons.refresh_rounded),
            onPressed: () => setState(() {
              _reload++;
              _sheetReload++;
            }),
          ),
        ],
      ),
      body: schoolId == null
          ? const NeedsSchoolNote()
          : LayoutBuilder(
              builder: (context, viewport) {
                final lockViewport = viewport.maxWidth >= 860 && viewport.maxHeight >= 520;
                if (_year == null) {
                  return PageBody(
                    maxWidth: 1160,
                    children: [
                      _InitialSessionsYearCard(
                        yearPicker: SchoolYearPicker(
                          value: _year,
                          onChanged: (y) => setState(() {
                            _year = y;
                            _selectedClassId = null;
                            _selectedSessionId = null;
                          }),
                        ),
                      ),
                    ],
                  );
                }

                final loadView = LoadView<_SessionsWorkspacePayload>(
                  where: 'AralSessions',
                  reloadKey: '$_year-$_selectedClassId-$_reload',
                  loadingLabel: 'Loading class sessions…',
                  load: (vms) async {
                    final classes = await vms.aralClass.classes(schoolId: schoolId, schoolYear: _year);
                    final activeClass = classes.isEmpty
                        ? null
                        : classes.where((c) => c.id == _selectedClassId).firstOrNull ?? classes.first;
                    final sessions = activeClass == null
                        ? const <AralSession>[]
                        : await vms.aralSession.classSessions(activeClass.id!);
                    final summary =
                        activeClass == null ? null : await vms.aralSession.classSummary(activeClass.id!);
                    School? school;
                    try {
                      school = (await vms.school.localSchools()).where((s) => s.id == schoolId).firstOrNull;
                    } catch (_) {}
                    return _SessionsWorkspacePayload(
                      classes: classes,
                      activeClass: activeClass,
                      sessions: sessions,
                      summary: summary,
                      school: school,
                    );
                  },
                  builder: (context, payload, _) {
                    final theme = Theme.of(context);
                    final colors = theme.colorScheme;
                    final activeClass = payload.activeClass;
                    final allSessions = payload.sessions.reversed.toList(); // newest first
                    final months = ({for (final s in allSessions) _monthKey(s.heldOn)}).toList()
                      ..sort((a, b) => b.compareTo(a));
                    final validMonth = _monthFilter != null && months.contains(_monthFilter) ? _monthFilter : null;

                    final filtered = allSessions.where((s) {
                      if (validMonth != null && _monthKey(s.heldOn) != validMonth) return false;
                      if (_setupFilter != null && s.setup != _setupFilter) return false;
                      return matchesSearch(_search, [
                        s.heldOn,
                        _friendlyDate(s.heldOn),
                        s.sessionNo == null ? '' : '#${s.sessionNo}',
                        s.setup.label,
                        s.lesson,
                        s.remarks,
                      ]);
                    }).toList();

                    final selectedSession = filtered.isEmpty
                        ? null
                        : filtered.where((s) => s.id == _selectedSessionId).firstOrNull ?? filtered.first;

                    final totalMin = allSessions.fold<int>(0, (n, s) => n + s.minutes);
                    final avgAtt = payload.summary?.attendance.rate == null
                        ? null
                        : (payload.summary!.attendance.rate! * 100).round();

                    // 1. Borderless Header (clean actions on right; SY + Class stay in toolbar below)
                    final header = LayoutBuilder(
                      builder: (context, box) {
                        final compact = box.maxWidth < 740;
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
                                  'Sessions & Attendance',
                                  style: (compact ? theme.textTheme.headlineSmall : theme.textTheme.headlineMedium)
                                      ?.copyWith(fontWeight: FontWeight.w800, letterSpacing: -0.3),
                                ),
                                if (payload.summary?.nextCheckInAfter != null)
                                  StatusChip(
                                    'Next check-in @ ${payload.summary!.nextCheckInAfter}',
                                    tone: StatusTone.warn,
                                    icon: Icons.assignment_outlined,
                                    shrink: true,
                                  ),
                              ],
                            ),
                            if (activeClass != null) ...[
                              const SizedBox(height: 5),
                              Wrap(
                                spacing: 12,
                                runSpacing: 4,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                children: [
                                  _StatPair('${allSessions.length}', 'Sessions'),
                                  _Dot(),
                                  _StatPair('$totalMin min', 'Total time'),
                                  _Dot(),
                                  _StatPair(
                                    avgAtt == null ? '—' : '$avgAtt%',
                                    'Class attendance',
                                    accent: avgAtt != null && avgAtt >= 85 ? colors.tertiary : null,
                                  ),
                                ],
                              ),
                            ],
                          ],
                        );

                        final actions = activeClass == null
                            ? null
                            : Wrap(
                                spacing: 10,
                                runSpacing: 10,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                children: [
                                  OutlinedButton.icon(
                                    onPressed: _exporting || filtered.isEmpty
                                        ? null
                                        : () => _exportExcel(payload, filtered),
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
                                      padding: const EdgeInsets.symmetric(horizontal: 13),
                                    ),
                                  ),
                                  FilledButton.icon(
                                    onPressed: () => _openSessionDialog(activeClass),
                                    icon: const Icon(Icons.add_rounded, size: 18),
                                    label: const Text('Log session'),
                                    style: FilledButton.styleFrom(
                                      minimumSize: const Size(0, 42),
                                      padding: const EdgeInsets.symmetric(horizontal: 15),
                                    ),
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
                    );

                    // 2. Scope & Filter Toolbar (SY + ARAL Class + Search + Month + Setup)
                    final classSelector = payload.classes.isEmpty
                        ? null
                        : _ClassSelectorPill(
                            classes: payload.classes,
                            value: activeClass,
                            onSelected: (cls) => setState(() {
                              _selectedClassId = cls.id;
                              _selectedSessionId = null;
                              _calendarMonth = null;
                              _monthFilter = null;
                            }),
                          );

                    final filterBar = Material(
                      color: colors.surfaceContainerLow,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(BasaRadius.medium),
                        side: BorderSide(color: colors.outlineVariant.withValues(alpha: 0.65)),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                        child: LayoutBuilder(
                          builder: (context, box) {
                            final narrow = box.maxWidth < 620;
                            return Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                SizedBox(
                                  width: narrow ? box.maxWidth : 158,
                                  child: SchoolYearPicker(
                                    value: _year,
                                    onChanged: (y) => setState(() {
                                      _year = y;
                                      _selectedClassId = null;
                                      _selectedSessionId = null;
                                      _calendarMonth = null;
                                      _monthFilter = null;
                                    }),
                                  ),
                                ),
                                ?classSelector,
                                if (activeClass != null && allSessions.isNotEmpty) ...[
                                  SizedBox(
                                    width: narrow ? box.maxWidth : 230,
                                    child: SearchField(
                                      label: 'Search lesson, date, remarks…',
                                      onChanged: (v) => setState(() => _search = v),
                                    ),
                                  ),
                                  if (months.isNotEmpty)
                                    _FilterMenuPill<String?>(
                                      icon: Icons.calendar_month_outlined,
                                      label: validMonth == null ? 'All months' : _monthLabel(validMonth),
                                      active: validMonth != null,
                                      items: [
                                        const PopupMenuItem<String?>(value: null, child: Text('All months')),
                                        for (final m in months)
                                          PopupMenuItem<String?>(value: m, child: Text(_monthLabel(m))),
                                      ],
                                      onSelected: (m) => setState(() {
                                        _monthFilter = m;
                                        if (m != null) {
                                          final p = m.split('-');
                                          if (p.length == 2) {
                                            final yr = int.tryParse(p[0]);
                                            final mo = int.tryParse(p[1]);
                                            if (yr != null && mo != null) _calendarMonth = DateTime(yr, mo);
                                          }
                                        }
                                      }),
                                    ),
                                  _FilterMenuPill<AralSetup?>(
                                    icon: Icons.tune_rounded,
                                    label: _setupFilter == null ? 'All setups' : _setupFilter!.label,
                                    active: _setupFilter != null,
                                    items: [
                                      const PopupMenuItem<AralSetup?>(value: null, child: Text('All setups')),
                                      for (final st in AralSetup.values)
                                        PopupMenuItem<AralSetup?>(value: st, child: Text(st.label)),
                                    ],
                                    onSelected: (st) => setState(() => _setupFilter = st),
                                  ),
                                  if (_hasFilters)
                                    TextButton.icon(
                                      onPressed: _resetFilters,
                                      icon: const Icon(Icons.close_rounded, size: 15),
                                      label: const Text('Reset'),
                                      style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
                                    ),
                                ],
                              ],
                            );
                          },
                        ),
                      ),
                    );

                    // 3. Body Content
                    Widget bodyContent() {
                      if (activeClass == null) {
                        return const Center(
                          child: EmptyNote(
                            'No ARAL classes for this school year yet. Create a class first to log sessions.',
                            icon: Icons.class_outlined,
                          ),
                        );
                      }
                      if (allSessions.isEmpty) {
                        return Center(
                          child: EmptyNote(
                            'No sessions logged for ${activeClass.className} yet. Use Log session to record the first meeting.',
                            icon: Icons.event_note_outlined,
                          ),
                        );
                      }
                      if (filtered.isEmpty) {
                        return const Center(
                          child: EmptyNote('No sessions match the active filters.', icon: Icons.search_off_rounded),
                        );
                      }

                      final selectedDate = selectedSession == null ? null : DateTime.tryParse(selectedSession.heldOn);
                      final displayMonth = _calendarMonth ??
                          (selectedDate != null
                              ? DateTime(selectedDate.year, selectedDate.month)
                              : DateTime(DateTime.now().year, DateTime.now().month));

                      if (!lockViewport) {
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            _SessionMonthCalendar(
                              month: displayMonth,
                              sessions: allSessions,
                              selectedSession: selectedSession,
                              checkInTarget: payload.summary?.nextCheckInAfter,
                              onMonthChanged: (m) => setState(() => _calendarMonth = m),
                              onSelectSession: (s) async {
                                await Navigator.of(context).push(
                                  MaterialPageRoute(builder: (_) => AttendanceSheetScreen(session: s)),
                                );
                                if (mounted) setState(() => _reload++);
                              },
                              onTapEmptyDate: (d) => _openSessionDialog(activeClass, initialDate: d),
                            ),
                            const SizedBox(height: 12),
                            _SessionLogbookList(
                              sessions: filtered,
                              aralClass: activeClass,
                              selectedId: null,
                              checkInTarget: payload.summary?.nextCheckInAfter,
                              onSelect: (s) async {
                                await Navigator.of(context).push(
                                  MaterialPageRoute(builder: (_) => AttendanceSheetScreen(session: s)),
                                );
                                if (mounted) setState(() => _reload++);
                              },
                              onEdit: (s) => _openSessionDialog(activeClass, existing: s),
                              onDelete: _deleteSession,
                            ),
                          ],
                        );
                      }

                      return Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          // Left Container (39%): Calendar-Style Session Logbook
                          Expanded(
                            flex: 39,
                            child: Material(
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
                                    padding: const EdgeInsets.fromLTRB(16, 10, 10, 10),
                                    child: Row(
                                      children: [
                                        Icon(Icons.calendar_month_outlined, size: 17, color: colors.primary),
                                        const SizedBox(width: 8),
                                        Expanded(
                                          child: Text(
                                            'Session Logbook (${filtered.length})',
                                            style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w800),
                                          ),
                                        ),
                                        TextButton.icon(
                                          onPressed: () => setState(() => _calendarExpanded = !_calendarExpanded),
                                          icon: Icon(
                                            _calendarExpanded
                                                ? Icons.keyboard_arrow_up_rounded
                                                : Icons.keyboard_arrow_down_rounded,
                                            size: 16,
                                          ),
                                          label: Text(_calendarExpanded ? 'Hide calendar' : 'Calendar'),
                                          style: TextButton.styleFrom(
                                            visualDensity: VisualDensity.compact,
                                            padding: const EdgeInsets.symmetric(horizontal: 8),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  Divider(height: 1, color: colors.outlineVariant.withValues(alpha: 0.5)),
                                  AnimatedSize(
                                    duration: const Duration(milliseconds: 160),
                                    curve: Curves.easeOut,
                                    child: !_calendarExpanded
                                        ? const SizedBox.shrink()
                                        : Column(
                                            children: [
                                              _SessionMonthCalendar(
                                                month: displayMonth,
                                                sessions: allSessions,
                                                selectedSession: selectedSession,
                                                checkInTarget: payload.summary?.nextCheckInAfter,
                                                embedded: true,
                                                onMonthChanged: (m) => setState(() => _calendarMonth = m),
                                                onSelectSession: (s) {
                                                  final d = DateTime.tryParse(s.heldOn);
                                                  setState(() {
                                                    _selectedSessionId = s.id;
                                                    if (d != null) _calendarMonth = DateTime(d.year, d.month);
                                                  });
                                                },
                                                onTapEmptyDate: (d) => _openSessionDialog(activeClass, initialDate: d),
                                              ),
                                              Divider(height: 1, color: colors.outlineVariant.withValues(alpha: 0.5)),
                                            ],
                                          ),
                                  ),
                                  Expanded(
                                    child: Scrollbar(
                                      controller: _logbookScroll,
                                      thumbVisibility: filtered.length > 5,
                                      child: SingleChildScrollView(
                                        controller: _logbookScroll,
                                        child: _SessionLogbookList(
                                          sessions: filtered,
                                          aralClass: activeClass,
                                          selectedId: selectedSession?.id,
                                          checkInTarget: payload.summary?.nextCheckInAfter,
                                          inCard: true,
                                          onSelect: (s) {
                                            final d = DateTime.tryParse(s.heldOn);
                                            setState(() {
                                              _selectedSessionId = s.id;
                                              if (d != null) _calendarMonth = DateTime(d.year, d.month);
                                            });
                                          },
                                          onEdit: (s) => _openSessionDialog(activeClass, existing: s),
                                          onDelete: _deleteSession,
                                        ),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                          const SizedBox(width: 16),
                          // Right Container (61%): Live Attendance Roll Call Sheet
                          Expanded(
                            flex: 61,
                            child: _LiveRollCallPanel(
                              aralClass: activeClass,
                              session: selectedSession!,
                              reloadKey: _sheetReload,
                              scrollController: _rollCallScroll,
                              onEdit: () => _openSessionDialog(activeClass, existing: selectedSession),
                              onDelete: () => _deleteSession(selectedSession),
                              onAttendanceChanged: () => setState(() {
                                _sheetReload++;
                                _reload++;
                              }),
                            ),
                          ),
                        ],
                      );
                    }

                    if (lockViewport) {
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          header,
                          const SizedBox(height: 14),
                          filterBar,
                          const SizedBox(height: 14),
                          Expanded(child: bodyContent()),
                        ],
                      );
                    }

                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        header,
                        const SizedBox(height: 14),
                        filterBar,
                        const SizedBox(height: 14),
                        bodyContent(),
                        if (!wide) const SizedBox(height: 36),
                      ],
                    );
                  },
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

class _InitialSessionsYearCard extends StatelessWidget {
  final Widget yearPicker;
  const _InitialSessionsYearCard({required this.yearPicker});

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
              'ARAL-READING · SESSION LOGBOOK',
              style: theme.textTheme.labelSmall?.copyWith(
                color: colors.primary,
                fontWeight: FontWeight.w800,
                letterSpacing: 0.9,
              ),
            ),
            const SizedBox(height: 4),
            Text('Sessions & Attendance', style: theme.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w800)),
            const SizedBox(height: 12),
            ConstrainedBox(constraints: const BoxConstraints(maxWidth: 260), child: yearPicker),
          ],
        ),
      ),
    );
  }
}

class _StatPair extends StatelessWidget {
  final String value;
  final String label;
  final Color? accent;

  const _StatPair(this.value, this.label, {this.accent});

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
            color: accent ?? colors.onSurface,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
        const SizedBox(width: 5),
        Text(label, style: theme.textTheme.bodySmall?.copyWith(color: colors.onSurfaceVariant)),
      ],
    );
  }
}

class _Dot extends StatelessWidget {
  @override
  Widget build(BuildContext context) =>
      Text('·', style: TextStyle(color: Theme.of(context).colorScheme.outline, fontWeight: FontWeight.w700));
}

class _ClassSelectorPill extends StatelessWidget {
  final List<AralClass> classes;
  final AralClass? value;
  final ValueChanged<AralClass> onSelected;

  const _ClassSelectorPill({required this.classes, required this.value, required this.onSelected});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final label = value == null ? 'Pick ARAL class' : '${value!.className} · G${value!.gradeLevel}';

    return PopupMenuButton<AralClass>(
      tooltip: 'Switch ARAL class',
      onSelected: onSelected,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(BasaRadius.medium)),
      itemBuilder: (_) => [
        for (final c in classes)
          PopupMenuItem<AralClass>(
            value: c,
            child: Row(
              children: [
                Icon(
                  c.id == value?.id ? Icons.check_rounded : Icons.class_outlined,
                  size: 17,
                  color: c.id == value?.id ? colors.primary : colors.onSurfaceVariant,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    '${c.className} · Grade ${c.gradeLevel} (${c.program?.label ?? 'Mixed'})',
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontWeight: c.id == value?.id ? FontWeight.w800 : FontWeight.w500),
                  ),
                ),
              ],
            ),
          ),
      ],
      child: Container(
        height: 42,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        decoration: BoxDecoration(
          color: colors.surfaceContainerLow,
          borderRadius: BorderRadius.circular(BasaRadius.small + 2),
          border: Border.all(color: colors.outlineVariant.withValues(alpha: 0.8)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.class_outlined, size: 17, color: colors.primary),
            const SizedBox(width: 8),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 190),
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.labelLarge?.copyWith(fontWeight: FontWeight.w800),
              ),
            ),
            const SizedBox(width: 4),
            Icon(Icons.arrow_drop_down_rounded, size: 20, color: colors.onSurfaceVariant),
          ],
        ),
      ),
    );
  }
}

class _FilterMenuPill<T> extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool active;
  final List<PopupMenuEntry<T>> items;
  final ValueChanged<T> onSelected;

  const _FilterMenuPill({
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
            Text(
              label,
              style: theme.textTheme.labelMedium?.copyWith(
                color: active ? colors.onPrimaryContainer : colors.onSurface,
                fontWeight: active ? FontWeight.w800 : FontWeight.w600,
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

class _CalendarDateTile extends StatelessWidget {
  final String heldOn;
  final bool active;

  const _CalendarDateTile({required this.heldOn, this.active = false});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final d = DateTime.tryParse(heldOn);
    final mon = d == null ? '—' : _kShortMonths[d.month].toUpperCase();
    final day = d == null ? '—' : '${d.day}';
    final dow = d == null ? '' : _kShortDays[d.weekday].toUpperCase();

    return Container(
      width: 48,
      decoration: BoxDecoration(
        color: active ? colors.primaryContainer.withValues(alpha: 0.35) : colors.surfaceContainer,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: active ? colors.primary.withValues(alpha: 0.75) : colors.outlineVariant.withValues(alpha: 0.7),
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(vertical: 2),
            color: active ? colors.primary : colors.surfaceContainerHighest.withValues(alpha: 0.9),
            alignment: Alignment.center,
            child: Text(
              mon,
              style: theme.textTheme.labelSmall?.copyWith(
                color: active ? colors.onPrimary : colors.onSurfaceVariant,
                fontWeight: FontWeight.w900,
                fontSize: 9.5,
                letterSpacing: 0.6,
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(2, 3, 2, 3),
            child: Column(
              children: [
                Text(
                  day,
                  style: theme.textTheme.titleSmall?.copyWith(
                    height: 1.05,
                    fontWeight: FontWeight.w900,
                    color: active ? colors.primary : colors.onSurface,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
                if (dow.isNotEmpty)
                  Text(
                    dow,
                    style: theme.textTheme.labelSmall?.copyWith(
                      height: 1.1,
                      fontSize: 9,
                      color: colors.onSurfaceVariant,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _SessionMonthCalendar extends StatelessWidget {
  final DateTime month;
  final List<AralSession> sessions;
  final AralSession? selectedSession;
  final int? checkInTarget;
  final bool embedded;
  final ValueChanged<DateTime> onMonthChanged;
  final ValueChanged<AralSession> onSelectSession;
  final ValueChanged<DateTime> onTapEmptyDate;

  const _SessionMonthCalendar({
    required this.month,
    required this.sessions,
    required this.selectedSession,
    required this.checkInTarget,
    required this.onMonthChanged,
    required this.onSelectSession,
    required this.onTapEmptyDate,
    this.embedded = false,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final dark = theme.brightness == Brightness.dark;
    final warnAmber = _amberColor(context);

    final ymPrefix = '${month.year}-${month.month.toString().padLeft(2, '0')}';
    final byDay = <int, AralSession>{};
    for (final s in sessions) {
      if (s.heldOn.startsWith(ymPrefix)) {
        final d = DateTime.tryParse(s.heldOn);
        if (d != null) byDay[d.day] = s;
      }
    }

    final firstOfMonth = DateTime(month.year, month.month, 1);
    final daysInMonth = DateTime(month.year, month.month + 1, 0).day;
    final leadingBlanks = firstOfMonth.weekday - 1; // Mon = 0 .. Sun = 6
    final totalCells = leadingBlanks + daysInMonth;
    final rowCount = (totalCells / 7).ceil();

    final body = Padding(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Month Navigation Row
          Row(
            children: [
              IconButton(
                tooltip: 'Previous month',
                visualDensity: VisualDensity.compact,
                iconSize: 18,
                onPressed: () => onMonthChanged(DateTime(month.year, month.month - 1)),
                icon: const Icon(Icons.chevron_left_rounded),
              ),
              Expanded(
                child: Column(
                  children: [
                    Text(
                      '${_kMonthNames[month.month]} ${month.year}',
                      textAlign: TextAlign.center,
                      style: theme.textTheme.labelLarge?.copyWith(fontWeight: FontWeight.w800),
                    ),
                    Text(
                      byDay.isEmpty
                          ? 'No sessions · tap any day to log'
                          : '${byDay.length} ${byDay.length == 1 ? 'session' : 'sessions'} logged',
                      textAlign: TextAlign.center,
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: byDay.isEmpty ? colors.onSurfaceVariant : colors.tertiary,
                        fontWeight: FontWeight.w600,
                        fontSize: 10.5,
                      ),
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: 'Next month',
                visualDensity: VisualDensity.compact,
                iconSize: 18,
                onPressed: () => onMonthChanged(DateTime(month.year, month.month + 1)),
                icon: const Icon(Icons.chevron_right_rounded),
              ),
            ],
          ),
          const SizedBox(height: 6),

          // Weekday Header Row (Mo..Su)
          Row(
            children: [
              for (final wd in const ['Mo', 'Tu', 'We', 'Th', 'Fr', 'Sa', 'Su'])
                Expanded(
                  child: Text(
                    wd,
                    textAlign: TextAlign.center,
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: colors.onSurfaceVariant,
                      fontWeight: FontWeight.w700,
                      fontSize: 10.5,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 4),

          // Day Grid
          for (var r = 0; r < rowCount; r++)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Row(
                children: [
                  for (var c = 0; c < 7; c++)
                    Expanded(
                      child: () {
                        final idx = r * 7 + c;
                        final dayNum = idx - leadingBlanks + 1;
                        if (dayNum < 1 || dayNum > daysInMonth) {
                          return const SizedBox(height: 30);
                        }
                        final session = byDay[dayNum];
                        final isSelected = session != null && session.id == selectedSession?.id;
                        final isMilestone = session != null &&
                            session.sessionNo != null &&
                            (session.sessionNo == 16 || session.sessionNo == 32 || session.sessionNo == checkInTarget);
                        final dateObj = DateTime(month.year, month.month, dayNum);
                        final isWeekend = dateObj.weekday == DateTime.saturday || dateObj.weekday == DateTime.sunday;
                        final dotColor = isSelected
                            ? colors.onPrimary
                            : isMilestone
                                ? warnAmber
                                : colors.tertiary;

                        return Tooltip(
                          message: session == null
                              ? 'Log session on ${_shortDate(isoDate(dateObj))}'
                              : 'Session #${session.sessionNo ?? ''} · ${session.minutes} min · ${session.setup.label}',
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 2),
                            child: Material(
                              color: isSelected
                                  ? colors.primary
                                  : session != null
                                      ? (isMilestone ? warnAmber : colors.tertiary).withValues(alpha: dark ? 0.20 : 0.16)
                                      : Colors.transparent,
                              borderRadius: BorderRadius.circular(8),
                              clipBehavior: Clip.antiAlias,
                              child: InkWell(
                                onTap: () => session != null ? onSelectSession(session) : onTapEmptyDate(dateObj),
                                child: SizedBox(
                                  height: 30,
                                  child: Column(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      Text(
                                        '$dayNum',
                                        style: theme.textTheme.labelSmall?.copyWith(
                                          height: 1.0,
                                          fontWeight: (isSelected || session != null) ? FontWeight.w900 : FontWeight.w500,
                                          color: isSelected
                                              ? colors.onPrimary
                                              : session != null
                                                  ? colors.onSurface
                                                  : isWeekend
                                                      ? colors.onSurfaceVariant.withValues(alpha: 0.45)
                                                      : colors.onSurfaceVariant,
                                          fontFeatures: const [FontFeature.tabularFigures()],
                                        ),
                                      ),
                                      const SizedBox(height: 2),
                                      Container(
                                        width: 4.5,
                                        height: 4.5,
                                        decoration: BoxDecoration(
                                          color: session != null ? dotColor : Colors.transparent,
                                          shape: BoxShape.circle,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),
                        );
                      }(),
                    ),
                ],
              ),
            ),

          const SizedBox(height: 6),
          // Compact Calendar Legend
          Wrap(
            alignment: WrapAlignment.center,
            spacing: 10,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(width: 6, height: 6, decoration: BoxDecoration(color: colors.tertiary, shape: BoxShape.circle)),
                  const SizedBox(width: 4),
                  Text('Logged', style: theme.textTheme.labelSmall?.copyWith(fontSize: 10, color: colors.onSurfaceVariant)),
                ],
              ),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(width: 6, height: 6, decoration: BoxDecoration(color: warnAmber, shape: BoxShape.circle)),
                  const SizedBox(width: 4),
                  Text('Check-in', style: theme.textTheme.labelSmall?.copyWith(fontSize: 10, color: colors.onSurfaceVariant)),
                ],
              ),
              Text('Tap empty day to log', style: theme.textTheme.labelSmall?.copyWith(fontSize: 10, color: colors.onSurfaceVariant)),
            ],
          ),
        ],
      ),
    );

    if (embedded) return body;
    return Material(
      color: colors.surfaceContainerLow,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(BasaRadius.large),
        side: BorderSide(color: colors.outlineVariant.withValues(alpha: 0.7)),
      ),
      clipBehavior: Clip.antiAlias,
      child: body,
    );
  }
}

class _SessionLogbookList extends StatelessWidget {
  final List<AralSession> sessions;
  final AralClass aralClass;
  final int? selectedId;
  final int? checkInTarget;
  final bool inCard;
  final ValueChanged<AralSession> onSelect;
  final ValueChanged<AralSession> onEdit;
  final ValueChanged<AralSession> onDelete;

  const _SessionLogbookList({
    required this.sessions,
    required this.aralClass,
    required this.selectedId,
    required this.checkInTarget,
    required this.onSelect,
    required this.onEdit,
    required this.onDelete,
    this.inCard = false,
  });

  List<(String, List<AralSession>)> _groupByMonth() {
    final map = <String, List<AralSession>>{};
    for (final s in sessions) {
      map.putIfAbsent(_monthKey(s.heldOn), () => []).add(s);
    }
    return [for (final e in map.entries) (e.key, e.value)];
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final dark = theme.brightness == Brightness.dark;
    final groups = _groupByMonth();

    final listBody = Column(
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
                  _monthLabel(groups[gi].$1).toUpperCase(),
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: colors.primary,
                    fontWeight: FontWeight.w900,
                    letterSpacing: 0.8,
                  ),
                ),
                const Spacer(),
                Text(
                  '${groups[gi].$2.length} ${groups[gi].$2.length == 1 ? 'session' : 'sessions'}',
                  style: theme.textTheme.labelSmall?.copyWith(color: colors.onSurfaceVariant, fontWeight: FontWeight.w600),
                ),
              ],
            ),
          ),
          for (var i = 0; i < groups[gi].$2.length; i++) ...[
            if (i > 0) Divider(height: 1, color: colors.outlineVariant.withValues(alpha: 0.3)),
            () {
              final s = groups[gi].$2[i];
              final selected = selectedId != null && s.id == selectedId;
              final isMilestone =
                  s.sessionNo != null && (s.sessionNo == 16 || s.sessionNo == 32 || s.sessionNo == checkInTarget);
              final hasLesson = s.lesson != null && s.lesson!.trim().isNotEmpty;
              final hasRemarks = s.remarks != null && s.remarks!.trim().isNotEmpty;
              final scheduleText = aralClass.schedule?.trim();
              return InkWell(
                onTap: () => onSelect(s),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 120),
                  color: selected ? colors.primaryContainer.withValues(alpha: dark ? 0.24 : 0.32) : Colors.transparent,
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      AnimatedContainer(
                        duration: const Duration(milliseconds: 120),
                        width: 3.5,
                        height: 46,
                        margin: const EdgeInsets.only(right: 9),
                        decoration: BoxDecoration(
                          color: selected ? colors.primary : Colors.transparent,
                          borderRadius: BorderRadius.circular(99),
                        ),
                      ),
                      _CalendarDateTile(heldOn: s.heldOn, active: selected),
                      const SizedBox(width: 11),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            // Row 1: Session # + duration + setup + check-in milestone
                            Wrap(
                              spacing: 6,
                              runSpacing: 3,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                Text(
                                  s.sessionNo == null ? 'Session' : 'Session #${s.sessionNo}',
                                  style: theme.textTheme.bodyMedium?.copyWith(
                                    fontWeight: selected ? FontWeight.w900 : FontWeight.w800,
                                    color: selected ? colors.primary : colors.onSurface,
                                    fontFeatures: const [FontFeature.tabularFigures()],
                                  ),
                                ),
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
                                  decoration: BoxDecoration(
                                    color: colors.surfaceContainerHighest.withValues(alpha: 0.7),
                                    borderRadius: BorderRadius.circular(6),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(Icons.schedule_rounded, size: 11, color: colors.onSurfaceVariant),
                                      const SizedBox(width: 3),
                                      Text(
                                        '${s.minutes} min',
                                        style: theme.textTheme.labelSmall?.copyWith(
                                          fontSize: 10.5,
                                          fontWeight: FontWeight.w700,
                                          color: colors.onSurfaceVariant,
                                          fontFeatures: const [FontFeature.tabularFigures()],
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                Text(
                                  s.setup.label,
                                  style: theme.textTheme.labelSmall?.copyWith(
                                    color: colors.tertiary,
                                    fontWeight: FontWeight.w700,
                                    fontSize: 11,
                                  ),
                                ),
                                if (isMilestone) StatusChip('Check-in', tone: StatusTone.warn, shrink: true),
                              ],
                            ),
                            const SizedBox(height: 3),
                            // Row 2: Lesson title
                            Text(
                              hasLesson ? s.lesson!.trim() : 'No lesson recorded',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: hasLesson ? colors.onSurface : colors.onSurfaceVariant.withValues(alpha: 0.65),
                                fontWeight: hasLesson ? FontWeight.w600 : FontWeight.w400,
                                fontStyle: hasLesson ? FontStyle.normal : FontStyle.italic,
                              ),
                            ),
                            const SizedBox(height: 2),
                            // Row 3: Consistent time/schedule or remarks line
                            Text(
                              hasRemarks
                                  ? s.remarks!.trim()
                                  : (scheduleText != null && scheduleText.isNotEmpty
                                      ? scheduleText
                                      : s.heldOn),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.labelSmall?.copyWith(
                                color: colors.onSurfaceVariant,
                                fontSize: 10.5,
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (!inCard)
                        PopupMenuButton<String>(
                          iconSize: 18,
                          onSelected: (v) => v == 'edit' ? onEdit(s) : onDelete(s),
                          itemBuilder: (_) => const [
                            PopupMenuItem(value: 'edit', child: Text('Edit session')),
                            PopupMenuItem(value: 'delete', child: Text('Delete session')),
                          ],
                        ),
                    ],
                  ),
                ),
              );
            }(),
          ],
        ],
      ],
    );

    if (inCard) return listBody;
    return Material(
      color: colors.surfaceContainerLow,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(BasaRadius.large),
        side: BorderSide(color: colors.outlineVariant.withValues(alpha: 0.7)),
      ),
      clipBehavior: Clip.antiAlias,
      child: listBody,
    );
  }
}

class _LiveRollCallPanel extends StatefulWidget {
  final AralClass aralClass;
  final AralSession session;
  final int reloadKey;
  final ScrollController scrollController;
  final VoidCallback onEdit;
  final VoidCallback onDelete;
  final VoidCallback onAttendanceChanged;

  const _LiveRollCallPanel({
    required this.aralClass,
    required this.session,
    required this.reloadKey,
    required this.scrollController,
    required this.onEdit,
    required this.onDelete,
    required this.onAttendanceChanged,
  });

  @override
  State<_LiveRollCallPanel> createState() => _LiveRollCallPanelState();
}

class _LiveRollCallPanelState extends State<_LiveRollCallPanel> {
  Future<void> _mark(int enrollmentId, AralMark? m) async {
    final vm = vmsOf(context).aralSession;
    final id = widget.session.id!;
    if (m == null) {
      await runStep(context, () => vm.unmark(id, enrollmentId), where: 'AttendanceSheet');
    } else {
      await runAction(context, () => vm.mark(id, enrollmentId, m), where: 'AttendanceSheet');
    }
    if (mounted) widget.onAttendanceChanged();
  }

  Future<void> _markRest(AralMark m) async {
    final vm = vmsOf(context).aralSession;
    await runAction(
      context,
      () => vm.markRest(widget.session.id!, m),
      done: 'Everyone unmarked is now ${aralMarkLabel(m).toLowerCase()}.',
      where: 'AttendanceSheet',
    );
    if (mounted) widget.onAttendanceChanged();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final s = widget.session;
    final c = widget.aralClass;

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
          // Pinned Session Header (matching Calendar Date Tile + Date/Time/Room context)
          Container(
            color: colors.surfaceContainer,
            padding: const EdgeInsets.fromLTRB(18, 13, 12, 13),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _CalendarDateTile(heldOn: s.heldOn, active: true),
                const SizedBox(width: 13),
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
                            '${s.sessionNo == null ? 'Session' : 'Session #${s.sessionNo}'} · ${_friendlyDate(s.heldOn)}',
                            style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w900),
                          ),
                          StatusChip('${s.minutes} min', tone: StatusTone.neutral, shrink: true),
                          StatusChip(s.setup.label, tone: StatusTone.good, shrink: true),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Wrap(
                        spacing: 12,
                        runSpacing: 3,
                        children: [
                          if (c.schedule != null && c.schedule!.trim().isNotEmpty)
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(Icons.schedule_rounded, size: 13, color: colors.onSurfaceVariant),
                                const SizedBox(width: 4),
                                Text(
                                  c.schedule!.trim(),
                                  style: theme.textTheme.labelSmall?.copyWith(color: colors.onSurfaceVariant),
                                ),
                              ],
                            ),
                          if (c.room != null && c.room!.trim().isNotEmpty)
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(Icons.meeting_room_outlined, size: 13, color: colors.onSurfaceVariant),
                                const SizedBox(width: 4),
                                Text(
                                  c.room!.trim(),
                                  style: theme.textTheme.labelSmall?.copyWith(color: colors.onSurfaceVariant),
                                ),
                              ],
                            ),
                        ],
                      ),
                      if ((s.lesson != null && s.lesson!.trim().isNotEmpty) ||
                          (s.remarks != null && s.remarks!.trim().isNotEmpty)) ...[
                        const SizedBox(height: 4),
                        Text(
                          [
                            if (s.lesson != null && s.lesson!.trim().isNotEmpty) 'Lesson: ${s.lesson!.trim()}',
                            if (s.remarks != null && s.remarks!.trim().isNotEmpty) s.remarks!.trim(),
                          ].join(' · '),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall?.copyWith(color: colors.onSurface),
                        ),
                      ],
                    ],
                  ),
                ),
                IconButton(
                  tooltip: 'Edit session',
                  visualDensity: VisualDensity.compact,
                  onPressed: widget.onEdit,
                  icon: Icon(Icons.edit_outlined, size: 18, color: colors.onSurfaceVariant),
                ),
                IconButton(
                  tooltip: 'Delete session',
                  visualDensity: VisualDensity.compact,
                  onPressed: widget.onDelete,
                  icon: Icon(Icons.delete_outline_rounded, size: 18, color: colors.error),
                ),
              ],
            ),
          ),

          Divider(height: 1, color: colors.outlineVariant.withValues(alpha: 0.5)),

          // Live Roll Call Sheet (loads attendance for selected session)
          Expanded(
            child: LoadView<(List<AralSheetLine>, Map<int, String>)>(
              where: 'AttendanceSheet',
              reloadKey: '${s.id}-${widget.reloadKey}',
              loadingLabel: 'Loading attendance sheet…',
              load: (vms) async {
                final sheet = await vms.aralSession.sheet(s.id!);
                return (sheet, await vms.aralSession.learnerNames([for (final l in sheet) l.enrollment]));
              },
              builder: (context, data, _) {
                final (sheet, names) = data;
                if (sheet.isEmpty) {
                  return const Center(
                    child: EmptyNote('No learners enrolled in this class on this session date.', icon: Icons.groups_outlined),
                  );
                }

                final present = sheet.where((l) => l.attendance?.mark == AralMark.present).length;
                final absent = sheet.where((l) => l.attendance?.mark == AralMark.absent).length;
                final excused = sheet.where((l) => l.attendance?.mark == AralMark.excused).length;
                final unmarked = sheet.where((l) => l.attendance == null).length;

                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // Live Roll-Call Tally Bar + Mark Unmarked control
                    Container(
                      padding: const EdgeInsets.fromLTRB(18, 12, 16, 12),
                      decoration: BoxDecoration(
                        color: colors.surfaceContainer.withValues(alpha: 0.45),
                        border: Border(bottom: BorderSide(color: colors.outlineVariant.withValues(alpha: 0.4))),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Wrap(
                                  spacing: 14,
                                  runSpacing: 6,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  children: [
                                    _TallyDot(color: colors.tertiary, label: '$present Present'),
                                    _TallyDot(color: colors.error, label: '$absent Absent'),
                                    _TallyDot(color: _amberColor(context), label: '$excused Excused'),
                                    _TallyDot(color: colors.onSurfaceVariant, label: '$unmarked Unmarked'),
                                  ],
                                ),
                              ),
                              if (unmarked > 0)
                                PopupMenuButton<AralMark>(
                                  onSelected: _markRest,
                                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(BasaRadius.medium)),
                                  itemBuilder: (_) => [
                                    for (final m in AralMark.values)
                                      PopupMenuItem<AralMark>(
                                        value: m,
                                        child: Text('Mark $unmarked unmarked as ${aralMarkLabel(m)}'),
                                      ),
                                  ],
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                                    decoration: BoxDecoration(
                                      color: colors.primaryContainer.withValues(alpha: 0.65),
                                      borderRadius: BorderRadius.circular(BasaRadius.small),
                                      border: Border.all(color: colors.primary.withValues(alpha: 0.5)),
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Icon(Icons.done_all_rounded, size: 15, color: colors.onPrimaryContainer),
                                        const SizedBox(width: 5),
                                        Text(
                                          'Mark unmarked',
                                          style: theme.textTheme.labelSmall?.copyWith(
                                            color: colors.onPrimaryContainer,
                                            fontWeight: FontWeight.w800,
                                          ),
                                        ),
                                        Icon(Icons.arrow_drop_down_rounded, size: 16, color: colors.onPrimaryContainer),
                                      ],
                                    ),
                                  ),
                                ),
                            ],
                          ),
                          const SizedBox(height: 9),
                          ClipRRect(
                            borderRadius: BorderRadius.circular(999),
                            child: SizedBox(
                              height: 7,
                              child: Row(
                                children: [
                                  if (present > 0) Expanded(flex: present, child: ColoredBox(color: colors.tertiary)),
                                  if (excused > 0)
                                    Expanded(flex: excused, child: ColoredBox(color: _amberColor(context))),
                                  if (absent > 0) Expanded(flex: absent, child: ColoredBox(color: colors.error)),
                                  if (unmarked > 0)
                                    Expanded(
                                      flex: unmarked,
                                      child: ColoredBox(color: colors.surfaceContainerHighest.withValues(alpha: 0.8)),
                                    ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),

                    // Scrollable Learner Roll Call Rows
                    Expanded(
                      child: Scrollbar(
                        controller: widget.scrollController,
                        thumbVisibility: sheet.length > 7,
                        child: SingleChildScrollView(
                          controller: widget.scrollController,
                          child: Column(
                            children: [
                              for (var i = 0; i < sheet.length; i++) ...[
                                if (i > 0) Divider(height: 1, color: colors.outlineVariant.withValues(alpha: 0.3)),
                                _RollCallRow(
                                  name: names[sheet[i].enrollment.studentId] ?? 'Learner',
                                  line: sheet[i],
                                  compact: false,
                                  onMark: (m) => _mark(sheet[i].enrollment.id!, m),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _TallyDot extends StatelessWidget {
  final Color color;
  final String label;
  const _TallyDot({required this.color, required this.label});

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(width: 9, height: 9, decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(3))),
        const SizedBox(width: 6),
        Text(
          label,
          style: Theme.of(context).textTheme.labelMedium?.copyWith(
                fontWeight: FontWeight.w700,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
        ),
      ],
    );
  }
}

class _RollCallRow extends StatelessWidget {
  final String name;
  final AralSheetLine line;
  final bool compact;
  final ValueChanged<AralMark?> onMark;

  const _RollCallRow({
    required this.name,
    required this.line,
    required this.compact,
    required this.onMark,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final current = line.attendance?.mark;

    Widget markBtn(AralMark m) {
      final selected = current == m;
      final accent = _markColor(context, m);
      return Material(
        color: selected ? accent.withValues(alpha: 0.18) : colors.surfaceContainer.withValues(alpha: 0.6),
        borderRadius: BorderRadius.circular(BasaRadius.small),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => onMark(selected ? null : m),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(BasaRadius.small),
              border: Border.all(
                color: selected ? accent : colors.outlineVariant.withValues(alpha: 0.55),
                width: selected ? 1.4 : 1,
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(aralMarkIcon(m), size: 15, color: selected ? accent : colors.onSurfaceVariant),
                const SizedBox(width: 5),
                Text(
                  aralMarkLabel(m),
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: selected ? accent : colors.onSurface,
                    fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    final toggles = Wrap(
      spacing: 6,
      runSpacing: 6,
      children: [for (final m in AralMark.values) markBtn(m)],
    );

    final avatar = current == null
        ? SizedBox(width: 32, height: 32, child: FittedBox(child: LetterBadge(initialOf(name))))
        : IconBadge(
            aralMarkIcon(current),
            size: 32,
            background: _markColor(context, current).withValues(alpha: 0.16),
            foreground: _markColor(context, current),
          );

    if (compact) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                avatar,
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(name, style: theme.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w700)),
                      if (!line.expected)
                        const Padding(
                          padding: EdgeInsets.only(top: 2),
                          child: StatusChip('From another class', tone: StatusTone.warn, shrink: true),
                        ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            toggles,
          ],
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
      child: Row(
        children: [
          avatar,
          const SizedBox(width: 11),
          Expanded(
            child: Wrap(
              spacing: 8,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(name, style: theme.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w700)),
                if (!line.expected) const StatusChip('From another class', tone: StatusTone.warn, shrink: true),
              ],
            ),
          ),
          const SizedBox(width: 12),
          toggles,
        ],
      ),
    );
  }
}

/// Wide 2-column Log / Edit Session modal with duration presets, substitute
/// tutor selector, and inline verbatim ViewModelException error banner.
class _SessionFormDialog extends StatefulWidget {
  final AralClass aralClass;
  final AralSession? existing;
  final DateTime? initialDate;
  final bool canPickTutor;
  final List<({User tutor, int classes, int activeLearners})> tutors;

  const _SessionFormDialog({
    required this.aralClass,
    required this.existing,
    this.initialDate,
    required this.canPickTutor,
    required this.tutors,
  });

  @override
  State<_SessionFormDialog> createState() => _SessionFormDialogState();
}

class _SessionFormDialogState extends State<_SessionFormDialog> {
  late DateTime _date = DateTime.tryParse(widget.existing?.heldOn ?? '') ?? widget.initialDate ?? DateTime.now();
  late AralSetup _setup = widget.existing?.setup ??
      (widget.aralClass.sessionType == AralSessionType.beforeAfter ? AralSetup.afterClass : AralSetup.pullOut);
  late String? _tutorId = widget.existing?.tutorId ?? widget.aralClass.tutorId;

  late final TextEditingController _minutes = TextEditingController(text: '${widget.existing?.minutes ?? 60}');
  late final TextEditingController _lesson = TextEditingController(text: widget.existing?.lesson ?? '');
  late final TextEditingController _remarks = TextEditingController(text: widget.existing?.remarks ?? '');

  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _minutes.dispose();
    _lesson.dispose();
    _remarks.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_saving) return;
    final mins = int.tryParse(_minutes.text.trim());
    if (mins == null || mins <= 0) {
      setState(() => _error = 'Enter the session duration in whole minutes.');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    String? opt(TextEditingController c) {
      final t = c.text.trim();
      return t.isEmpty ? null : t;
    }

    final vm = vmsOf(context).aralSession;
    try {
      final AralSession saved;
      if (widget.existing == null) {
        saved = await vm.logSession(
          classId: widget.aralClass.id!,
          heldOn: _date,
          minutes: mins,
          setup: _setup,
          lesson: opt(_lesson),
          remarks: opt(_remarks),
          tutorId: widget.canPickTutor ? _tutorId : null,
        );
      } else {
        saved = await vm.editSession(
          widget.existing!.id!,
          heldOn: _date,
          minutes: mins,
          setup: _setup,
          lesson: () => opt(_lesson),
          remarks: () => opt(_remarks),
        );
      }
      if (!mounted) return;
      Navigator.of(context).pop(saved);
    } on ViewModelException catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.message;
        _saving = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = '$e';
        _saving = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final editing = widget.existing != null;
    final validTutorId = _tutorId != null && widget.tutors.any((t) => t.tutor.id == _tutorId) ? _tutorId : null;

    Widget leftCol() => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'WHEN & DURATION',
              style: theme.textTheme.labelSmall?.copyWith(
                color: colors.primary,
                fontWeight: FontWeight.w800,
                letterSpacing: 0.8,
              ),
            ),
            const SizedBox(height: 10),
            Material(
              color: colors.surfaceContainerLow,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(BasaRadius.medium),
                side: BorderSide(color: colors.outlineVariant.withValues(alpha: 0.7)),
              ),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: () async {
                  final d = await pickDate(context, initial: isoDate(_date));
                  if (d != null && mounted) setState(() => _date = DateTime.parse(d));
                },
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                  child: Row(
                    children: [
                      Icon(Icons.event_rounded, size: 18, color: colors.primary),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('Held on', style: theme.textTheme.labelSmall?.copyWith(color: colors.onSurfaceVariant)),
                            Text(
                              _friendlyDate(isoDate(_date)),
                              style: theme.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w800),
                            ),
                          ],
                        ),
                      ),
                      Icon(Icons.edit_calendar_outlined, size: 18, color: colors.onSurfaceVariant),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(height: 14),
            TextField(
              controller: _minutes,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              decoration: const InputDecoration(
                labelText: 'Duration (minutes)',
                suffixText: 'min',
              ),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final m in [30, 45, 60, 90, 120])
                  ActionChip(
                    label: Text('${m}m'),
                    visualDensity: VisualDensity.compact,
                    onPressed: () => setState(() => _minutes.text = '$m'),
                  ),
              ],
            ),
            if (widget.canPickTutor && !editing && widget.tutors.isNotEmpty) ...[
              const SizedBox(height: 14),
              DropdownButtonFormField<String?>(
                key: ValueKey('sess-tutor-$validTutorId'),
                initialValue: validTutorId,
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: 'Held by (class tutor / substitute)',
                ),
                items: [
                  for (final t in widget.tutors)
                    DropdownMenuItem<String?>(
                      value: t.tutor.id,
                      child: Text(
                        t.tutor.fullName.trim().isEmpty ? t.tutor.email : t.tutor.fullName,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                ],
                onChanged: (v) => setState(() => _tutorId = v),
              ),
            ],
          ],
        );

    Widget rightCol() => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'DELIVERY & LESSON LOG',
              style: theme.textTheme.labelSmall?.copyWith(
                color: colors.primary,
                fontWeight: FontWeight.w800,
                letterSpacing: 0.8,
              ),
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final st in AralSetup.values)
                  ChoiceChip(
                    label: Text(st.label),
                    selected: _setup == st,
                    visualDensity: VisualDensity.compact,
                    onSelected: (_) => setState(() => _setup = st),
                  ),
              ],
            ),
            const SizedBox(height: 14),
            TextField(
              controller: _lesson,
              decoration: const InputDecoration(
                labelText: 'Lesson (optional)',
                hintText: 'e.g. KS1 Fluency Lesson 14',
              ),
            ),
            const SizedBox(height: 14),
            TextField(
              controller: _remarks,
              maxLines: 3,
              decoration: const InputDecoration(
                labelText: 'Remarks (optional)',
                hintText: 'Observations, pacing notes, or follow-ups',
              ),
            ),
          ],
        );

    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 20),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(BasaRadius.large)),
      clipBehavior: Clip.antiAlias,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 700, maxHeight: 680),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 18, 14, 12),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          editing ? 'Edit Session #${widget.existing!.sessionNo ?? ''}' : 'Log ARAL Session',
                          style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '${widget.aralClass.className} · Grade ${widget.aralClass.gradeLevel} · ${widget.aralClass.schoolYear}',
                          style: theme.textTheme.bodySmall?.copyWith(color: colors.onSurfaceVariant),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'Close',
                    onPressed: _saving ? null : () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close_rounded),
                  ),
                ],
              ),
            ),
            Divider(height: 1, color: colors.outlineVariant.withValues(alpha: 0.5)),

            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(24, 16, 24, 18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (_error != null) ...[
                      NoticeBanner(_error!, icon: Icons.error_outline, tone: StatusTone.bad),
                      const SizedBox(height: 14),
                    ],
                    LayoutBuilder(
                      builder: (context, box) {
                        if (box.maxWidth >= 560) {
                          return Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(child: leftCol()),
                              const SizedBox(width: 22),
                              Expanded(child: rightCol()),
                            ],
                          );
                        }
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [leftCol(), const SizedBox(height: 16), rightCol()],
                        );
                      },
                    ),
                  ],
                ),
              ),
            ),

            Container(
              padding: const EdgeInsets.fromLTRB(24, 12, 24, 14),
              decoration: BoxDecoration(
                color: colors.surfaceContainerLow,
                border: Border(top: BorderSide(color: colors.outlineVariant.withValues(alpha: 0.5))),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  TextButton(onPressed: _saving ? null : () => Navigator.of(context).pop(), child: const Text('Cancel')),
                  const SizedBox(width: 10),
                  FilledButton.icon(
                    onPressed: _saving ? null : _submit,
                    icon: _saving
                        ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                        : const Icon(Icons.check_rounded, size: 18),
                    label: Text(editing ? 'Save changes' : 'Save session'),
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

/// Standalone attendance roll-call sheet used on narrow phones when tapping a
/// session from the logbook.
class AttendanceSheetScreen extends StatefulWidget {
  final AralSession session;
  const AttendanceSheetScreen({super.key, required this.session});

  @override
  State<AttendanceSheetScreen> createState() => _AttendanceSheetScreenState();
}

class _AttendanceSheetScreenState extends State<AttendanceSheetScreen> {
  int _reload = 0;

  Future<void> _mark(int enrollmentId, AralMark? m) async {
    final vm = vmsOf(context).aralSession;
    final id = widget.session.id!;
    if (m == null) {
      await runStep(context, () => vm.unmark(id, enrollmentId), where: 'AttendanceSheet');
    } else {
      await runAction(context, () => vm.mark(id, enrollmentId, m), where: 'AttendanceSheet');
    }
    if (mounted) setState(() => _reload++);
  }

  Future<void> _rest(AralMark m) async {
    final vm = vmsOf(context).aralSession;
    await runAction(
      context,
      () => vm.markRest(widget.session.id!, m),
      done: 'Everyone unmarked is now ${aralMarkLabel(m).toLowerCase()}.',
      where: 'AttendanceSheet',
    );
    if (mounted) setState(() => _reload++);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final s = widget.session;

    return Scaffold(
      appBar: AppBar(
        title: Text('Session #${s.sessionNo ?? ''} · ${_shortDate(s.heldOn)}'),
        actions: [
          PopupMenuButton<AralMark>(
            tooltip: 'Mark everyone unmarked',
            icon: const Icon(Icons.done_all_rounded),
            onSelected: _rest,
            itemBuilder: (_) => [
              for (final m in AralMark.values)
                PopupMenuItem(value: m, child: Text('Mark unmarked as ${aralMarkLabel(m)}')),
            ],
          ),
        ],
      ),
      body: LoadView<(List<AralSheetLine>, Map<int, String>)>(
        where: 'AttendanceSheet',
        reloadKey: _reload,
        loadingLabel: 'Loading attendance sheet…',
        load: (vms) async {
          final sheet = await vms.aralSession.sheet(s.id!);
          return (sheet, await vms.aralSession.learnerNames([for (final l in sheet) l.enrollment]));
        },
        builder: (context, data, _) {
          final (sheet, names) = data;
          if (sheet.isEmpty) {
            return const PageBody(children: [EmptyNote('No learners in this class.', icon: Icons.groups_outlined)]);
          }
          final present = sheet.where((l) => l.attendance?.mark == AralMark.present).length;
          final absent = sheet.where((l) => l.attendance?.mark == AralMark.absent).length;
          final excused = sheet.where((l) => l.attendance?.mark == AralMark.excused).length;
          final unmarked = sheet.where((l) => l.attendance == null).length;

          return PageBody(
            maxWidth: 900,
            children: [
              Material(
                color: colors.surfaceContainerLow,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(BasaRadius.medium),
                  side: BorderSide(color: colors.outlineVariant.withValues(alpha: 0.7)),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Wrap(
                        spacing: 12,
                        runSpacing: 6,
                        children: [
                          _TallyDot(color: colors.tertiary, label: '$present Present'),
                          _TallyDot(color: colors.error, label: '$absent Absent'),
                          _TallyDot(color: _amberColor(context), label: '$excused Excused'),
                          _TallyDot(color: colors.onSurfaceVariant, label: '$unmarked Unmarked'),
                        ],
                      ),
                      const SizedBox(height: 10),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(999),
                        child: SizedBox(
                          height: 7,
                          child: Row(
                            children: [
                              if (present > 0) Expanded(flex: present, child: ColoredBox(color: colors.tertiary)),
                              if (excused > 0)
                                Expanded(flex: excused, child: ColoredBox(color: _amberColor(context))),
                              if (absent > 0) Expanded(flex: absent, child: ColoredBox(color: colors.error)),
                              if (unmarked > 0)
                                Expanded(
                                  flex: unmarked,
                                  child: ColoredBox(color: colors.surfaceContainerHighest.withValues(alpha: 0.8)),
                                ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              LayoutBuilder(
                builder: (context, box) {
                  final compact = box.maxWidth < 600;
                  return Material(
                    color: colors.surfaceContainerLow,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(BasaRadius.large),
                      side: BorderSide(color: colors.outlineVariant.withValues(alpha: 0.7)),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: Column(
                      children: [
                        for (var i = 0; i < sheet.length; i++) ...[
                          if (i > 0) Divider(height: 1, color: colors.outlineVariant.withValues(alpha: 0.35)),
                          _RollCallRow(
                            name: names[sheet[i].enrollment.studentId] ?? 'Learner',
                            line: sheet[i],
                            compact: compact,
                            onMark: (m) => _mark(sheet[i].enrollment.id!, m),
                          ),
                        ],
                      ],
                    ),
                  );
                },
              ),
            ],
          );
        },
      ),
    );
  }
}
