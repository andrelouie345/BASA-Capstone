// lib/ui/dashboard/calendar_screen.dart
// Round calendar (docs/handoff/screens/dashboard.md): each instrument's round
// windows for a year (region default, school override or skipped) and
// whether each is upcoming, open or closed. Setting, skipping and clearing
// windows is admin-only: the admin build passes a [CalendarEditor]
// (lib/ui/admin/), so the tutor build never contains it.
import 'package:flutter/material.dart';

import '../../core/models/assessment_calendar.dart';
import '../../core/models/calendar_types.dart' show RoundStatus, roundLabel;
import '../../core/models/crla_assessment.dart';
import '../../core/models/phil_iri_assessment.dart';
import '../../core/models/school.dart';
import '../../viewmodels/round_calendar_viewmodel.dart';
import '../common/pickers.dart';
import '../common/screen_kit.dart';
import '../theme/basa_theme.dart';
import 'dashboard_bento.dart';

/// Assessment period grouping for round windows.
enum CalendarPeriod {
  all('All', 'All periods', 'All Assessment Periods'),
  bosy('BOSY', 'BOSY · Beginning of School Year', 'Beginning of School Year (BOSY)'),
  mosy('MOSY', 'MOSY · Middle of School Year', 'Middle of School Year (MOSY)'),
  eosy('EOSY', 'EOSY · End of School Year', 'End of School Year (EOSY)');

  final String shortLabel;
  final String dropdownLabel;
  final String fullTitle;
  const CalendarPeriod(this.shortLabel, this.dropdownLabel, this.fullTitle);
}

/// Layout view mode for the Round Calendar cards.
enum CalendarViewMode {
  byPeriod('By period', Icons.view_agenda_outlined),
  byInstrument('By instrument', Icons.splitscreen_outlined);

  final String label;
  final IconData icon;
  const CalendarViewMode(this.label, this.icon);
}

/// Filterable status bucket for the 4 clickable KPI summary cards.
enum CalendarStatusBucket {
  open('open', 'Open now'),
  upcoming('upcoming', 'Upcoming'),
  closed('closed', 'Closed'),
  none('none', 'Skipped / Unset');

  final String key;
  final String label;
  const CalendarStatusBucket(this.key, this.label);
}

const List<String> kCalendarInstrumentFilters = ['All', 'Phil-IRI', 'CRLA'];

/// The admin build's calendar changes. Returns true when something changed.
abstract class CalendarEditor {
  const CalendarEditor();
  bool canEdit(BuildContext context);
  Future<bool> change(
    BuildContext context, {
    required int? schoolId,
    required String year,
    required CalendarInstrument instrument,
    required String round,
    required CalendarWindow? current,
  });
}

class CalendarScreen extends StatefulWidget {
  final CalendarEditor? editor;
  const CalendarScreen({super.key, this.editor});

  @override
  State<CalendarScreen> createState() => _CalendarScreenState();
}

class _CalendarScreenState extends State<CalendarScreen> {
  String? _year;
  int _reload = 0;

  CalendarStatusBucket? _statusFilter;
  CalendarPeriod _periodFilter = CalendarPeriod.all;
  CalendarPeriod? _expandedPeriod;
  bool _userPickedPeriod = false;
  bool _expandAll = false;
  String _instrumentFilter = 'All';
  CalendarViewMode _viewMode = CalendarViewMode.byPeriod;
  bool _hideSkipped = false;
  String _searchQuery = '';

  List<String> _rounds(CalendarInstrument i) => switch (i) {
    CalendarInstrument.crla => [for (final r in CrlaRound.values) r.name],
    _ => [for (final r in PhilIriRound.values) r.name],
  };

  static CalendarPeriod _periodOfRound(String round) {
    final r = round.toLowerCase();
    if (r == 'bosy') return CalendarPeriod.bosy;
    if (r == 'eosy') return CalendarPeriod.eosy;
    return CalendarPeriod.mosy;
  }

  static CalendarPeriod _defaultActivePeriod(List<_RoundScheduleItem> items) {
    for (final p in const [CalendarPeriod.bosy, CalendarPeriod.mosy, CalendarPeriod.eosy]) {
      if (items.any((i) => i.period == p && i.status == RoundStatus.open)) return p;
    }
    for (final p in const [CalendarPeriod.bosy, CalendarPeriod.mosy, CalendarPeriod.eosy]) {
      if (items.any((i) => i.period == p && i.status == RoundStatus.upcoming)) return p;
    }
    return CalendarPeriod.bosy;
  }

  static List<_RoundScheduleItem> _sortPeriodItems(List<_RoundScheduleItem> list) {
    int statusOrder(RoundStatus? s) => switch (s) {
      RoundStatus.open => 0,
      RoundStatus.upcoming => 1,
      RoundStatus.closed => 2,
      null => 3,
    };
    final sorted = [...list];
    sorted.sort((a, b) {
      final sc = statusOrder(a.status).compareTo(statusOrder(b.status));
      if (sc != 0) return sc;
      final rc = a.displayRoundLabel.compareTo(b.displayRoundLabel);
      if (rc != 0) return rc;
      return a.instrument.index.compareTo(b.instrument.index);
    });
    return sorted;
  }

  @override
  Widget build(BuildContext context) {
    final me = vmsOf(context).auth.currentUser;
    final schoolId = me?.schoolId;
    final editor = widget.editor;
    final canEdit = editor != null && editor.canEdit(context);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Round calendar'),
        actions: [
          if (_year != null)
            IconButton(
              tooltip: 'Refresh calendar',
              icon: const Icon(Icons.refresh_rounded),
              onPressed: () => setState(() => _reload++),
            ),
        ],
      ),
      body: PageBody(
        maxWidth: 1220,
        children: [
          _CalendarTopHeader(
            userName: me?.fullName,
            isRegionalDefault: schoolId == null,
            year: _year,
            onYearChanged: (y) => setState(() => _year = y),
          ),
          if (schoolId == null)
            const NoticeBanner(
              'Showing the region defaults. Individual schools inherit these dates unless overridden.',
              icon: Icons.public,
              tone: StatusTone.neutral,
            ),
          if (_year != null)
            LoadView<({List<CalendarEntry> entries, List<CalendarWindow> invalid, School? school})>(
              where: 'CalendarScreen',
              reloadKey: '$_year-$_reload',
              loadingLabel: 'Loading assessment round calendar…',
              load: (vms) async {
                final entries = await vms.calendar.effectiveCalendar(schoolId, _year!);
                final invalid = await vms.calendar.invalidWindows(schoolId, _year!);
                School? school;
                if (schoolId != null) {
                  try {
                    final all = await vms.school.localSchools();
                    school = all.where((s) => s.id == schoolId).firstOrNull;
                  } catch (_) {}
                }
                return (entries: entries, invalid: invalid, school: school);
              },
              builder: (context, data, _) {
                final entries = data.entries;
                final invalid = data.invalid;
                final school = data.school;
                final calendar = vmsOf(context).calendar;

                CalendarEntry? entryOf(CalendarInstrument instrument, String round) => entries
                    .where((e) => e.window.instrument == instrument && e.window.round == round)
                    .firstOrNull;

                // Build normalized round items for every known (instrument, round).
                final allItems = <_RoundScheduleItem>[];
                final counts = <String, int>{};

                for (final instrument in CalendarInstrument.values) {
                  for (final round in _rounds(instrument)) {
                    final e = entryOf(instrument, round);
                    final w = e?.window;
                    final status = w == null || w.skipped ? null : calendar.status(w);
                    final bucket = status == null
                        ? CalendarStatusBucket.none
                        : switch (status) {
                            RoundStatus.open => CalendarStatusBucket.open,
                            RoundStatus.upcoming => CalendarStatusBucket.upcoming,
                            RoundStatus.closed => CalendarStatusBucket.closed,
                          };
                    counts[bucket.key] = (counts[bucket.key] ?? 0) + 1;
                    allItems.add(
                      _RoundScheduleItem(
                        instrument: instrument,
                        round: round,
                        period: _periodOfRound(round),
                        entry: e,
                        window: w,
                        status: status,
                        bucket: bucket,
                      ),
                    );
                  }
                }

                // Apply client-side search and filters.
                final filtered = [
                  for (final item in allItems)
                    if ((_statusFilter == null || item.bucket == _statusFilter) &&
                        (_periodFilter == CalendarPeriod.all || item.period == _periodFilter) &&
                        (_instrumentFilter == 'All' || item.instrument.label == _instrumentFilter) &&
                        (!_hideSkipped || item.status != null) &&
                        matchesSearch(_searchQuery, [
                          item.displayRoundLabel,
                          item.round,
                          item.instrument.label,
                          item.gradeScopeLabel,
                          item.statusBadgeText,
                          item.humanDateRange,
                          item.countdownSummary,
                          item.sourceLabel(schoolId),
                        ]))
                      item,
                ];

                final hierarchy = school == null ? '' : schoolHierarchyPath(school);

                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (school != null) ...[
                      _SchoolIdentityHeader(
                        title: school.schoolName,
                        hierarchy: hierarchy,
                        subtitle: 'Assessment schedule · School year $_year',
                        openCount: counts['open'] ?? 0,
                      ),
                      const SizedBox(height: 12),
                    ],
                    // 4 Equal-Height Clickable KPI Cards
                    BentoGrid(
                      desktopColumns: 4,
                      tabletColumns: 2,
                      phoneColumns: 1,
                      children: [
                        _ClickableKpiTile(
                          bucket: CalendarStatusBucket.open,
                          selected: _statusFilter == CalendarStatusBucket.open,
                          eyebrow: 'Open now',
                          value: '${counts['open'] ?? 0}',
                          subtitle: (counts['open'] ?? 0) > 0
                              ? 'Active assessment windows'
                              : 'No rounds open today',
                          icon: Icons.lock_open_rounded,
                          tone: StatusTone.good,
                          onTap: () => setState(() {
                            _statusFilter = _statusFilter == CalendarStatusBucket.open
                                ? null
                                : CalendarStatusBucket.open;
                          }),
                        ),
                        _ClickableKpiTile(
                          bucket: CalendarStatusBucket.upcoming,
                          selected: _statusFilter == CalendarStatusBucket.upcoming,
                          eyebrow: 'Upcoming',
                          value: '${counts['upcoming'] ?? 0}',
                          subtitle: 'Scheduled later this year',
                          icon: Icons.schedule_rounded,
                          tone: StatusTone.warn,
                          onTap: () => setState(() {
                            _statusFilter = _statusFilter == CalendarStatusBucket.upcoming
                                ? null
                                : CalendarStatusBucket.upcoming;
                          }),
                        ),
                        _ClickableKpiTile(
                          bucket: CalendarStatusBucket.closed,
                          selected: _statusFilter == CalendarStatusBucket.closed,
                          eyebrow: 'Closed',
                          value: '${counts['closed'] ?? 0}',
                          subtitle: 'Completed windows',
                          icon: Icons.event_available_rounded,
                          tone: StatusTone.neutral,
                          onTap: () => setState(() {
                            _statusFilter = _statusFilter == CalendarStatusBucket.closed
                                ? null
                                : CalendarStatusBucket.closed;
                          }),
                        ),
                        _ClickableKpiTile(
                          bucket: CalendarStatusBucket.none,
                          selected: _statusFilter == CalendarStatusBucket.none,
                          eyebrow: 'Skipped / Unset',
                          value: '${counts['none'] ?? 0}',
                          subtitle: 'Not scheduled or skipped',
                          icon: Icons.event_busy_rounded,
                          tone: StatusTone.bad,
                          mutedTone: true,
                          onTap: () => setState(() {
                            _statusFilter = _statusFilter == CalendarStatusBucket.none
                                ? null
                                : CalendarStatusBucket.none;
                          }),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),

                    // Visual Academic Year Timeline Strip
                    _AcademicTimelineCard(
                      year: _year!,
                      items: allItems,
                      selectedPeriod: _periodFilter,
                      onSelectPeriod: (p) => setState(() {
                        if (_periodFilter == p) {
                          _periodFilter = CalendarPeriod.all;
                        } else {
                          _periodFilter = p;
                          _expandedPeriod = p;
                          _userPickedPeriod = true;
                        }
                      }),
                    ),
                    const SizedBox(height: 14),

                    // Search & Filter Toolbar
                    _CalendarFilterToolbar(
                      selectedPeriod: _periodFilter,
                      onPeriodChanged: (p) => setState(() {
                        _periodFilter = p;
                        if (p != CalendarPeriod.all) {
                          _expandedPeriod = p;
                          _userPickedPeriod = true;
                        }
                      }),
                      selectedInstrument: _instrumentFilter,
                      onInstrumentChanged: (i) => setState(() => _instrumentFilter = i),
                      viewMode: _viewMode,
                      onViewModeChanged: (m) => setState(() => _viewMode = m),
                      hideSkipped: _hideSkipped,
                      onHideSkippedChanged: (v) => setState(() => _hideSkipped = v),
                      expandAll: _expandAll,
                      onExpandAllChanged: (v) => setState(() => _expandAll = v),
                      activeStatusFilter: _statusFilter,
                      onClearStatusFilter: () => setState(() => _statusFilter = null),
                      onSearchChanged: (q) => setState(() => _searchQuery = q),
                    ),
                    const SizedBox(height: 14),

                    // Round Schedule Cards (By Period or By Instrument)
                    if (filtered.isEmpty)
                      BentoCard(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          child: Text(
                            'No assessment rounds match your current filters.',
                            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                              color: Theme.of(context).colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ),
                      )
                    else if (_viewMode == CalendarViewMode.byPeriod)
                      _buildByPeriodSections(context, filtered, allItems, schoolId, canEdit, editor)
                    else
                      _buildByInstrumentSections(context, filtered, schoolId, canEdit, editor),

                    if (invalid.isNotEmpty) ...[
                      const SizedBox(height: 16),
                      ListCard(
                        title: 'INVALID (this app does not know these rounds)',
                        trailing: StatusChip('${invalid.length}', tone: StatusTone.bad),
                        children: [
                          for (final w in invalid)
                            Builder(
                              builder: (context) {
                                final colors = Theme.of(context).colorScheme;
                                return ListRow(
                                  leading: IconBadge(
                                    Icons.error_outline,
                                    background: colors.errorContainer,
                                    foreground: colors.onErrorContainer,
                                  ),
                                  title: '${w.instrument.label} ${w.round}: ${w.opensOn} to ${w.closesOn}',
                                );
                              },
                            ),
                        ],
                      ),
                    ],
                  ],
                );
              },
            )
          else
            const EmptyNote('Pick a school year to see its round windows.', icon: Icons.calendar_month_outlined),
        ],
      ),
    );
  }

  Widget _buildByPeriodSections(
    BuildContext context,
    List<_RoundScheduleItem> items,
    List<_RoundScheduleItem> allItems,
    int? schoolId,
    bool canEdit,
    CalendarEditor? editor,
  ) {
    final periods = [CalendarPeriod.bosy, CalendarPeriod.mosy, CalendarPeriod.eosy];
    final groups = <(CalendarPeriod, List<_RoundScheduleItem>)>[
      for (final p in periods)
        if (items.where((i) => i.period == p).toList() case final list when list.isNotEmpty)
          (p, _sortPeriodItems(list)),
    ];

    final activeFocus = _userPickedPeriod
        ? _expandedPeriod
        : (_expandedPeriod ?? _defaultActivePeriod(allItems));
    final singleFiltered = _periodFilter != CalendarPeriod.all || _searchQuery.trim().isNotEmpty;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < groups.length; i++) ...[
          if (i > 0) const SizedBox(height: 14),
          Builder(
            builder: (context) {
              final period = groups[i].$1;
              final groupItems = groups[i].$2;
              final isExpanded = _expandAll || singleFiltered || activeFocus == period;
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _PeriodSectionHeader(
                    key: ValueKey<String>('period-header-${period.name}'),
                    period: period,
                    items: groupItems,
                    expanded: isExpanded,
                    onToggle: () => setState(() {
                      _userPickedPeriod = true;
                      if (_expandAll) {
                        _expandAll = false;
                        _expandedPeriod = period;
                      } else if (isExpanded && _periodFilter == CalendarPeriod.all) {
                        _expandedPeriod = null;
                      } else {
                        _expandedPeriod = period;
                      }
                    }),
                  ),
                  if (isExpanded) ...[
                    const SizedBox(height: 10),
                    BentoGrid(
                      desktopColumns: 2,
                      tabletColumns: 1,
                      phoneColumns: 1,
                      children: [
                        for (final item in groupItems)
                          _RoundScheduleCard(
                            item: item,
                            schoolId: schoolId,
                            canEdit: canEdit,
                            onEdit: canEdit && editor != null
                                ? () async {
                                    final e = item.entry;
                                    final w = item.window;
                                    final changed = await editor.change(
                                      context,
                                      schoolId: schoolId,
                                      year: _year!,
                                      instrument: item.instrument,
                                      round: item.round,
                                      current: e?.isOverride == true || schoolId == null ? w : null,
                                    );
                                    if (changed && mounted) setState(() => _reload++);
                                  }
                                : null,
                          ),
                      ],
                    ),
                  ],
                ],
              );
            },
          ),
        ],
      ],
    );
  }

  Widget _buildByInstrumentSections(
    BuildContext context,
    List<_RoundScheduleItem> items,
    int? schoolId,
    bool canEdit,
    CalendarEditor? editor,
  ) {
    final instruments = [CalendarInstrument.crla, CalendarInstrument.philIri];
    final groups = <(CalendarInstrument, List<_RoundScheduleItem>)>[
      for (final inst in instruments)
        if (items.where((i) => i.instrument == inst).toList() case final list when list.isNotEmpty)
          (inst, _sortPeriodItems(list)),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < groups.length; i++) ...[
          if (i > 0) const SizedBox(height: 16),
          _InstrumentSectionHeader(
            instrument: groups[i].$1,
            count: groups[i].$2.length,
          ),
          const SizedBox(height: 10),
          BentoGrid(
            desktopColumns: 2,
            tabletColumns: 1,
            phoneColumns: 1,
            children: [
              for (final item in groups[i].$2)
                _RoundScheduleCard(
                  item: item,
                  schoolId: schoolId,
                  canEdit: canEdit,
                  onEdit: canEdit && editor != null
                      ? () async {
                          final e = item.entry;
                          final w = item.window;
                          final changed = await editor.change(
                            context,
                            schoolId: schoolId,
                            year: _year!,
                            instrument: item.instrument,
                            round: item.round,
                            current: e?.isOverride == true || schoolId == null ? w : null,
                          );
                          if (changed && mounted) setState(() => _reload++);
                        }
                      : null,
                ),
            ],
          ),
        ],
      ],
    );
  }
}

// ---- Normalized Round Schedule Item ----

class _RoundScheduleItem {
  final CalendarInstrument instrument;
  final String round;
  final CalendarPeriod period;
  final CalendarEntry? entry;
  final CalendarWindow? window;
  final RoundStatus? status;
  final CalendarStatusBucket bucket;

  const _RoundScheduleItem({
    required this.instrument,
    required this.round,
    required this.period,
    required this.entry,
    required this.window,
    required this.status,
    required this.bucket,
  });

  String get displayRoundLabel => window?.roundLabel ?? roundLabel(round);

  String get gradeScopeLabel =>
      instrument == CalendarInstrument.crla ? 'Grades 1–3' : 'Grades 4–10';

  String get statusBadgeText {
    if (status != null) return status!.label;
    if (window?.skipped == true) return 'SKIPPED';
    return 'NOT SCHEDULED';
  }

  StatusTone get tone {
    if (status == null) return StatusTone.neutral;
    return switch (status!) {
      RoundStatus.open => StatusTone.good,
      RoundStatus.upcoming => StatusTone.warn,
      RoundStatus.closed => StatusTone.neutral,
    };
  }

  IconData get statusIcon {
    if (status == null) return Icons.event_busy_rounded;
    return switch (status!) {
      RoundStatus.open => Icons.lock_open_rounded,
      RoundStatus.upcoming => Icons.schedule_rounded,
      RoundStatus.closed => Icons.check_circle_outline_rounded,
    };
  }

  String get humanDateRange {
    final w = window;
    if (w == null) return 'Not scheduled';
    if (w.skipped) return 'Skipped at this school';
    return formatHumanDateRange(w.opensOn, w.closesOn);
  }

  String get rawIsoSummary {
    final w = window;
    if (w == null) return 'Not scheduled';
    if (w.skipped) return 'Skipped at this school';
    return '${w.opensOn} to ${w.closesOn}';
  }

  String sourceLabel(int? schoolId) {
    final w = window;
    if (w == null || w.skipped) return '';
    if (schoolId == null) return 'Region default';
    return entry?.isOverride == true ? 'School dates' : 'Region dates';
  }

  String get countdownSummary {
    final w = window;
    if (w == null || w.skipped || w.opensOn == null || w.closesOn == null) return '';
    final open = DateTime.tryParse(w.opensOn!);
    final close = DateTime.tryParse(w.closesOn!);
    if (open == null || close == null) return '';
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final openDay = DateTime(open.year, open.month, open.day);
    final closeDay = DateTime(close.year, close.month, close.day);
    final spanDays = closeDay.difference(openDay).inDays + 1;
    final spanText = '$spanDays ${spanDays == 1 ? 'day' : 'days'}';

    if (status == RoundStatus.open) {
      final left = closeDay.difference(today).inDays;
      final leftText = left <= 0 ? 'Closes today' : '$left ${left == 1 ? 'day' : 'days'} left';
      return '$spanText · $leftText';
    }
    if (status == RoundStatus.upcoming) {
      final until = openDay.difference(today).inDays;
      final untilText = until <= 1 ? 'Opens tomorrow' : 'Starts in $until days';
      return '$spanText · $untilText';
    }
    final ago = today.difference(closeDay).inDays;
    final agoText = ago <= 1 ? 'Closed recently' : 'Closed $ago days ago';
    return '$spanText · $agoText';
  }
}

// ---- Top Header & Identity Banner ----

class _CalendarTopHeader extends StatelessWidget {
  final String? userName;
  final bool isRegionalDefault;
  final String? year;
  final ValueChanged<String?> onYearChanged;

  const _CalendarTopHeader({
    required this.userName,
    required this.isRegionalDefault,
    required this.year,
    required this.onYearChanged,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final subtitle = userName != null && userName!.trim().isNotEmpty
        ? '$userName · ${isRegionalDefault ? 'Regional Assessment Windows' : 'School Assessment Schedule'}'
        : (isRegionalDefault ? 'Regional Assessment Windows' : 'School Assessment Schedule');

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
              Text(
                subtitle,
                style: theme.textTheme.titleSmall?.copyWith(color: colors.onSurfaceVariant),
              ),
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

class _SchoolIdentityHeader extends StatelessWidget {
  final String title;
  final String hierarchy;
  final String subtitle;
  final int openCount;

  const _SchoolIdentityHeader({
    required this.title,
    required this.hierarchy,
    required this.subtitle,
    required this.openCount,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        const IconBadge(Icons.calendar_month_outlined, size: 38),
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
        const SizedBox(width: 8),
        openCount > 0
            ? StatusChip('$openCount open now', tone: StatusTone.good, icon: Icons.lock_open_rounded)
            : const StatusChip('NO OPEN ROUNDS', tone: StatusTone.neutral, icon: Icons.schedule_rounded),
      ],
    );
  }
}

// ---- Clickable KPI Card ----

class _ClickableKpiTile extends StatelessWidget {
  final CalendarStatusBucket bucket;
  final bool selected;
  final String eyebrow;
  final String value;
  final String subtitle;
  final IconData icon;
  final StatusTone tone;
  final bool mutedTone;
  final VoidCallback onTap;

  const _ClickableKpiTile({
    required this.bucket,
    required this.selected,
    required this.eyebrow,
    required this.value,
    required this.subtitle,
    required this.icon,
    required this.tone,
    this.mutedTone = false,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final (badgeBg, badgeFg, activeBorder) = mutedTone
        ? (colors.surfaceContainerHighest, colors.onSurfaceVariant, colors.outline)
        : switch (tone) {
            StatusTone.good => (colors.tertiary.withValues(alpha: 0.14), colors.tertiary, colors.tertiary),
            StatusTone.warn => (colors.secondary.withValues(alpha: 0.16), colors.secondary, colors.secondary),
            StatusTone.bad => (colors.error.withValues(alpha: 0.14), colors.error, colors.error),
            StatusTone.neutral => (colors.primaryContainer, colors.onPrimaryContainer, colors.primary),
          };

    return Material(
      color: selected ? colors.primaryContainer.withValues(alpha: 0.25) : colors.surfaceContainerLowest,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(BasaRadius.large),
        side: BorderSide(
          color: selected ? activeBorder : colors.outlineVariant.withValues(alpha: 0.75),
          width: selected ? 2 : 1,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      eyebrow.toUpperCase(),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: colors.onSurfaceVariant,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.7,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  IconBadge(icon, size: 30, background: badgeBg, foreground: badgeFg),
                ],
              ),
              const SizedBox(height: 10),
              Text(
                value,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.headlineMedium?.copyWith(
                  color: colors.onSurface,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.9,
                  height: 1.05,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                subtitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodySmall?.copyWith(color: colors.onSurfaceVariant),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ---- Visual Academic Year Timeline Strip ----

class _AcademicTimelineCard extends StatelessWidget {
  final String year;
  final List<_RoundScheduleItem> items;
  final CalendarPeriod selectedPeriod;
  final ValueChanged<CalendarPeriod> onSelectPeriod;

  const _AcademicTimelineCard({
    required this.year,
    required this.items,
    required this.selectedPeriod,
    required this.onSelectPeriod,
  });

  static const _monthLabels = ['JUN', 'JUL', 'AUG', 'SEP', 'OCT', 'NOV', 'DEC', 'JAN', 'FEB', 'MAR', 'APR', 'MAY'];

  (DateTime, DateTime) _academicBounds() {
    final parts = year.split('-');
    final startYear = int.tryParse(parts.first) ?? DateTime.now().year;
    final endYear = parts.length > 1 ? (int.tryParse(parts[1]) ?? (startYear + 1)) : (startYear + 1);
    return (DateTime(startYear, 6, 1), DateTime(endYear, 5, 31));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final (spanStart, spanEnd) = _academicBounds();
    final totalDays = spanEnd.difference(spanStart).inDays.clamp(1, 400);
    final now = DateTime.now();
    final todayFraction = (now.difference(spanStart).inDays / totalDays).clamp(0.0, 1.0);
    final showToday = !now.isBefore(spanStart) && !now.isAfter(spanEnd);

    return BentoCard(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: 12,
            runSpacing: 6,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.timeline_rounded, size: 18, color: colors.primary),
                  const SizedBox(width: 8),
                  Flexible(
                    child: Text(
                      'ACADEMIC YEAR TIMELINE ($year)',
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: colors.onSurfaceVariant,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.7,
                      ),
                    ),
                  ),
                ],
              ),
              Wrap(
                spacing: 10,
                runSpacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  _TimelineLegendDot(color: colors.tertiary, label: 'Open'),
                  _TimelineLegendDot(color: colors.secondary, label: 'Upcoming'),
                  _TimelineLegendDot(color: colors.primary, label: 'Closed'),
                ],
              ),
            ],
          ),
          const SizedBox(height: 12),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: SizedBox(
              width: 720,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // Month header ticks
                  Row(
                    children: [
                      const SizedBox(width: 96),
                      Expanded(
                        child: Row(
                          children: [
                            for (final m in _monthLabels)
                              Expanded(
                                child: Text(
                                  m,
                                  textAlign: TextAlign.center,
                                  style: theme.textTheme.labelSmall?.copyWith(
                                    color: colors.onSurfaceVariant,
                                    fontWeight: FontWeight.w700,
                                    fontSize: 10,
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  for (final inst in [CalendarInstrument.crla, CalendarInstrument.philIri]) ...[
                    const SizedBox(height: 6),
                    _TimelineInstrumentTrack(
                      instrument: inst,
                      items: [
                        for (final item in items)
                          if (item.instrument == inst &&
                              item.window != null &&
                              !item.window!.skipped &&
                              item.window!.opensOn != null &&
                              item.window!.closesOn != null)
                            item,
                      ],
                      spanStart: spanStart,
                      totalDays: totalDays,
                      showToday: showToday,
                      todayFraction: todayFraction,
                      selectedPeriod: selectedPeriod,
                      onSelectPeriod: onSelectPeriod,
                    ),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _TimelineLegendDot extends StatelessWidget {
  final Color color;
  final String label;
  const _TimelineLegendDot({required this.color, required this.label});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 8,
          height: 8,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 4),
        Text(
          label,
          style: theme.textTheme.labelSmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
            fontWeight: FontWeight.w600,
          ),
        ),
      ],
    );
  }
}

class _TimelineInstrumentTrack extends StatelessWidget {
  final CalendarInstrument instrument;
  final List<_RoundScheduleItem> items;
  final DateTime spanStart;
  final int totalDays;
  final bool showToday;
  final double todayFraction;
  final CalendarPeriod selectedPeriod;
  final ValueChanged<CalendarPeriod> onSelectPeriod;

  const _TimelineInstrumentTrack({
    required this.instrument,
    required this.items,
    required this.spanStart,
    required this.totalDays,
    required this.showToday,
    required this.todayFraction,
    required this.selectedPeriod,
    required this.onSelectPeriod,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final sub = instrument == CalendarInstrument.crla ? 'G1–3' : 'G4–10';

    return Row(
      children: [
        SizedBox(
          width: 96,
          child: Text(
            '${instrument.label} ($sub)',
            style: theme.textTheme.labelMedium?.copyWith(
              fontWeight: FontWeight.w700,
              color: colors.onSurface,
            ),
          ),
        ),
        Expanded(
          child: LayoutBuilder(
            builder: (context, c) {
              final trackW = c.maxWidth;
              return Container(
                height: 30,
                decoration: BoxDecoration(
                  color: colors.surfaceContainerLow,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: colors.outlineVariant.withValues(alpha: 0.55)),
                ),
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    // 12 month dividers
                    Row(
                      children: [
                        for (var i = 0; i < 12; i++)
                          Expanded(
                            child: Container(
                              decoration: BoxDecoration(
                                border: i == 0
                                    ? null
                                    : Border(
                                        left: BorderSide(
                                          color: colors.outlineVariant.withValues(alpha: 0.35),
                                        ),
                                      ),
                              ),
                            ),
                          ),
                      ],
                    ),
                    // Scheduled round bars
                    for (final item in items)
                      Builder(
                        builder: (context) {
                          final open = DateTime.tryParse(item.window!.opensOn!);
                          final close = DateTime.tryParse(item.window!.closesOn!);
                          if (open == null || close == null) return const SizedBox.shrink();
                          final startFrac = (open.difference(spanStart).inDays / totalDays).clamp(0.0, 0.90);
                          final endFrac = ((close.difference(spanStart).inDays + 1) / totalDays).clamp(
                            startFrac + 0.08,
                            1.0,
                          );
                          final rawWidth = (endFrac - startFrac) * trackW;
                          final width = rawWidth < 52.0 ? 52.0 : (rawWidth > trackW ? trackW : rawWidth);
                          final maxLeft = (trackW - width).clamp(0.0, trackW);
                          final left = (startFrac * trackW).clamp(0.0, maxLeft);
                          final barColor = switch (item.status) {
                            RoundStatus.open => colors.tertiary,
                            RoundStatus.upcoming => colors.secondary,
                            _ => colors.primary,
                          };
                          final isHighlighted =
                              selectedPeriod == CalendarPeriod.all || selectedPeriod == item.period;

                          return Positioned(
                            left: left,
                            top: 3,
                            bottom: 3,
                            width: width,
                            child: Tooltip(
                              message: '${item.instrument.label} ${item.displayRoundLabel}: ${item.humanDateRange}',
                              child: InkWell(
                                onTap: () => onSelectPeriod(item.period),
                                borderRadius: BorderRadius.circular(6),
                                child: Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 6),
                                  decoration: BoxDecoration(
                                    color: barColor.withValues(alpha: isHighlighted ? 0.22 : 0.08),
                                    borderRadius: BorderRadius.circular(6),
                                    border: Border.all(
                                      color: barColor.withValues(alpha: isHighlighted ? 0.85 : 0.35),
                                      width: 1.2,
                                    ),
                                  ),
                                  alignment: Alignment.center,
                                  child: Text(
                                    item.displayRoundLabel,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: theme.textTheme.labelSmall?.copyWith(
                                      color: barColor,
                                      fontWeight: FontWeight.w800,
                                      fontSize: 10.5,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          );
                        },
                      ),
                    // Today line marker
                    if (showToday)
                      Positioned(
                        left: (todayFraction * trackW).clamp(2.0, trackW - 2.0),
                        top: -2,
                        bottom: -2,
                        child: Container(
                          width: 2,
                          decoration: BoxDecoration(
                            color: colors.error,
                            borderRadius: BorderRadius.circular(2),
                          ),
                        ),
                      ),
                  ],
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

// ---- Search & Filter Toolbar ----

class _CalendarFilterToolbar extends StatelessWidget {
  final CalendarPeriod selectedPeriod;
  final ValueChanged<CalendarPeriod> onPeriodChanged;
  final String selectedInstrument;
  final ValueChanged<String> onInstrumentChanged;
  final CalendarViewMode viewMode;
  final ValueChanged<CalendarViewMode> onViewModeChanged;
  final bool hideSkipped;
  final ValueChanged<bool> onHideSkippedChanged;
  final bool expandAll;
  final ValueChanged<bool> onExpandAllChanged;
  final CalendarStatusBucket? activeStatusFilter;
  final VoidCallback onClearStatusFilter;
  final ValueChanged<String> onSearchChanged;

  const _CalendarFilterToolbar({
    required this.selectedPeriod,
    required this.onPeriodChanged,
    required this.selectedInstrument,
    required this.onInstrumentChanged,
    required this.viewMode,
    required this.onViewModeChanged,
    required this.hideSkipped,
    required this.onHideSkippedChanged,
    required this.expandAll,
    required this.onExpandAllChanged,
    required this.activeStatusFilter,
    required this.onClearStatusFilter,
    required this.onSearchChanged,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return Container(
      padding: const EdgeInsets.all(14),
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
              final wide = c.maxWidth >= 780;
              final periodDropdown = SizedBox(
                width: wide ? 300 : c.maxWidth,
                child: DropdownButtonFormField<CalendarPeriod>(
                  key: ValueKey<CalendarPeriod>(selectedPeriod),
                  initialValue: selectedPeriod,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: 'Round period',
                    prefixIcon: Icon(Icons.date_range_rounded, size: 18),
                  ),
                  items: [
                    for (final p in CalendarPeriod.values)
                      DropdownMenuItem<CalendarPeriod>(
                        value: p,
                        child: Text(
                          p.dropdownLabel,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                  ],
                  onChanged: (v) {
                    if (v != null) onPeriodChanged(v);
                  },
                ),
              );
              final search = SearchField(
                label: 'Search round (BOSY, MOSY #1), instrument (CRLA, Phil-IRI), month or status',
                onChanged: onSearchChanged,
              );
              if (!wide) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    periodDropdown,
                    const SizedBox(height: 10),
                    search,
                  ],
                );
              }
              return Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  periodDropdown,
                  const SizedBox(width: 12),
                  Expanded(child: search),
                ],
              );
            },
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 16,
            runSpacing: 8,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              // Instrument filter chips
              Wrap(
                spacing: 4,
                runSpacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(right: 4),
                    child: Text(
                      'Program:',
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: colors.onSurfaceVariant,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  for (final inst in kCalendarInstrumentFilters)
                    ChoiceChip(
                      label: Text(inst),
                      selected: selectedInstrument == inst,
                      visualDensity: VisualDensity.compact,
                      onSelected: (_) => onInstrumentChanged(inst),
                    ),
                ],
              ),
              // View mode, Hide skipped & Expand all toggles
              Wrap(
                spacing: 6,
                runSpacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  for (final m in CalendarViewMode.values)
                    ChoiceChip(
                      key: ValueKey<CalendarViewMode>(m),
                      avatar: Icon(m.icon, size: 15),
                      label: Text(m.label),
                      selected: viewMode == m,
                      visualDensity: VisualDensity.compact,
                      onSelected: (_) => onViewModeChanged(m),
                    ),
                  FilterChip(
                    label: const Text('Hide skipped'),
                    selected: hideSkipped,
                    visualDensity: VisualDensity.compact,
                    onSelected: onHideSkippedChanged,
                  ),
                  if (viewMode == CalendarViewMode.byPeriod && selectedPeriod == CalendarPeriod.all)
                    FilterChip(
                      label: const Text('Expand all'),
                      selected: expandAll,
                      visualDensity: VisualDensity.compact,
                      onSelected: onExpandAllChanged,
                    ),
                  if (activeStatusFilter != null)
                    InputChip(
                      label: Text('Status: ${activeStatusFilter!.label}'),
                      visualDensity: VisualDensity.compact,
                      onDeleted: onClearStatusFilter,
                    ),
                ],
              ),
            ],
          ),
        ],
      ),
    );
  }
}

// ---- Section Headers & Round Schedule Bento Card ----

class _PeriodSectionHeader extends StatelessWidget {
  final CalendarPeriod period;
  final List<_RoundScheduleItem> items;
  final bool expanded;
  final VoidCallback onToggle;

  const _PeriodSectionHeader({
    super.key,
    required this.period,
    required this.items,
    required this.expanded,
    required this.onToggle,
  });

  (String label, StatusTone tone) _headerStatusBadge() {
    final openCount = items.where((i) => i.status == RoundStatus.open).length;
    if (openCount > 0) return ('$openCount OPEN', StatusTone.good);
    final upcomingCount = items.where((i) => i.status == RoundStatus.upcoming).length;
    if (upcomingCount > 0) return ('$upcomingCount UPCOMING', StatusTone.warn);
    final closedCount = items.where((i) => i.status == RoundStatus.closed).length;
    if (closedCount > 0) return ('$closedCount CLOSED', StatusTone.neutral);
    return ('SKIPPED', StatusTone.neutral);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final scheduledCount = items.where((i) => i.status != null).length;
    final skippedCount = items.length - scheduledCount;
    final summary = skippedCount > 0
        ? '$scheduledCount scheduled · $skippedCount skipped'
        : '$scheduledCount scheduled';
    final (badgeText, badgeTone) = _headerStatusBadge();

    return Material(
      color: expanded
          ? colors.primaryContainer.withValues(alpha: 0.25)
          : colors.surfaceContainerLow,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(BasaRadius.medium),
        side: BorderSide(
          color: expanded
              ? colors.primary.withValues(alpha: 0.45)
              : colors.outlineVariant.withValues(alpha: 0.65),
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onToggle,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
          child: Row(
            children: [
              Icon(
                expanded ? Icons.keyboard_arrow_down_rounded : Icons.keyboard_arrow_right_rounded,
                size: 22,
                color: colors.primary,
              ),
              const SizedBox(width: 6),
              Icon(Icons.date_range_rounded, size: 18, color: colors.primary),
              const SizedBox(width: 8),
              Expanded(
                child: Wrap(
                  spacing: 10,
                  runSpacing: 4,
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      period.fullTitle,
                      style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w800),
                    ),
                    Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        StatusChip(badgeText, tone: badgeTone, shrink: true),
                        Text(
                          summary,
                          style: theme.textTheme.labelMedium?.copyWith(
                            color: colors.onSurfaceVariant,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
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
}

class _InstrumentSectionHeader extends StatelessWidget {
  final CalendarInstrument instrument;
  final int count;

  const _InstrumentSectionHeader({required this.instrument, required this.count});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final scope = instrument == CalendarInstrument.crla ? 'Grades 1–3' : 'Grades 4–10';

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: colors.surfaceContainerLow,
        borderRadius: BorderRadius.circular(BasaRadius.medium),
      ),
      child: Row(
        children: [
          Icon(_instrumentIcon(instrument), size: 18, color: colors.primary),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              '${instrument.label} ($scope)',
              style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w800),
            ),
          ),
          Text(
            '$count ${count == 1 ? 'round' : 'rounds'}',
            style: theme.textTheme.labelMedium?.copyWith(
              color: colors.onSurfaceVariant,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

class _RoundScheduleCard extends StatelessWidget {
  final _RoundScheduleItem item;
  final int? schoolId;
  final bool canEdit;
  final VoidCallback? onEdit;

  const _RoundScheduleCard({
    required this.item,
    required this.schoolId,
    required this.canEdit,
    required this.onEdit,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final isOpen = item.status == RoundStatus.open;
    final isUpcoming = item.status == RoundStatus.upcoming;
    final isMuted = item.status == null;

    final (accentColor, iconBg, iconFg) = isMuted
        ? (colors.outlineVariant, colors.surfaceContainerHigh, colors.onSurfaceVariant)
        : isOpen
        ? (colors.tertiary, colors.tertiary.withValues(alpha: 0.14), colors.tertiary)
        : isUpcoming
        ? (colors.secondary, colors.secondary.withValues(alpha: 0.16), colors.secondary)
        : (colors.primary, colors.primaryContainer, colors.onPrimaryContainer);

    final sourceText = item.sourceLabel(schoolId);
    final countdown = item.countdownSummary;

    return Container(
      decoration: BoxDecoration(
        color: colors.surfaceContainerLowest,
        borderRadius: BorderRadius.circular(BasaRadius.large),
        border: Border.all(
          color: colors.outlineVariant.withValues(alpha: 0.75),
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(width: 4, color: accentColor),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          IconBadge(
                            _instrumentIcon(item.instrument),
                            size: 34,
                            background: iconBg,
                            foreground: iconFg,
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Wrap(
                                  spacing: 6,
                                  runSpacing: 4,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  children: [
                                    Text(
                                      '${item.instrument.label} · ${item.gradeScopeLabel}'.toUpperCase(),
                                      style: theme.textTheme.labelSmall?.copyWith(
                                        color: isMuted ? colors.onSurfaceVariant : colors.primary,
                                        fontWeight: FontWeight.w800,
                                        letterSpacing: 0.6,
                                      ),
                                    ),
                                    StatusChip(
                                      item.statusBadgeText,
                                      tone: item.tone,
                                      icon: item.statusIcon,
                                      shrink: true,
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  item.displayRoundLabel,
                                  style: theme.textTheme.titleMedium?.copyWith(
                                    fontWeight: FontWeight.w800,
                                    color: colors.onSurface,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Icon(
                            isMuted ? Icons.event_busy_outlined : Icons.calendar_today_outlined,
                            size: 15,
                            color: isMuted ? colors.onSurfaceVariant : colors.primary,
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              item.humanDateRange,
                              style: theme.textTheme.bodyMedium?.copyWith(
                                fontWeight: isMuted ? FontWeight.w500 : FontWeight.w700,
                                color: isMuted ? colors.onSurfaceVariant : colors.onSurface,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                  if (countdown.isNotEmpty || sourceText.isNotEmpty || isMuted || canEdit) ...[
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Wrap(
                          spacing: 8,
                          runSpacing: 4,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            if (countdown.isNotEmpty)
                              Text(
                                countdown,
                                style: theme.textTheme.labelSmall?.copyWith(
                                  color: isOpen ? colors.tertiary : colors.onSurfaceVariant,
                                  fontWeight: FontWeight.w700,
                                ),
                              )
                            else if (isMuted)
                              Text(
                                'No schedule set',
                                style: theme.textTheme.labelSmall?.copyWith(
                                  color: colors.onSurfaceVariant,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            if (sourceText.isNotEmpty)
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                                decoration: BoxDecoration(
                                  color: item.entry?.isOverride == true
                                      ? colors.primary.withValues(alpha: 0.12)
                                      : colors.surfaceContainerHigh,
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: Text(
                                  sourceText,
                                  style: theme.textTheme.labelSmall?.copyWith(
                                    color: item.entry?.isOverride == true
                                        ? colors.primary
                                        : colors.onSurfaceVariant,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                          ],
                        ),
                        if (canEdit && onEdit != null)
                          OutlinedButton.icon(
                            onPressed: onEdit,
                            icon: const Icon(Icons.edit_calendar_outlined, size: 15),
                            label: Text(isMuted ? 'Set dates' : 'Edit dates'),
                            style: OutlinedButton.styleFrom(
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                              visualDensity: VisualDensity.compact,
                            ),
                          ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

IconData _instrumentIcon(CalendarInstrument i) =>
    i == CalendarInstrument.crla ? Icons.record_voice_over_outlined : Icons.menu_book_outlined;
