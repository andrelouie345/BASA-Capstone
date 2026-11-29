// lib/ui/dashboard/dashboard_screen.dart
// Dashboard home (docs/handoff/screens/dashboard.md, M1-06 & M1-13):
// Bento-grid overview per role: a tutor's own work, a school's CRLA / Phil-IRI /
// ARAL figures and categorized visual analytics, or a superadmin's regional
// totals and searchable schools list. Compact year picker at the top; theme
// colours only.
import 'package:flutter/material.dart';

import '../../core/models/aral_enrollment.dart' show AralExitReason;
import '../../core/models/aral_progress.dart' show AralLearnerProgress;
import '../../core/models/assessment_calendar.dart' show CalendarInstrument;
import '../../core/models/calendar_types.dart' show RoundStatus;
import '../../core/models/region.dart';
import '../../core/models/report_setting.dart' show PhilIriValueList, thresholdPercent;
import '../../core/models/section.dart';
import '../../core/models/trend_chart.dart';
import '../../viewmodels/dashboard_viewmodel.dart';
import '../../viewmodels/nla_report_viewmodel.dart' show nlaValuesLabel, progressPercent;
import '../../viewmodels/reminder_viewmodel.dart';
import '../aral/classes_screen.dart';
import '../common/pickers.dart';
import '../common/screen_kit.dart';
import '../theme/basa_theme.dart';
import 'dashboard_bento.dart';

/// Analytics category tabs on School and Regional dashboards.
enum DashboardCategory {
  overview('Overview', Icons.space_dashboard_outlined),
  crla('CRLA', Icons.record_voice_over_outlined),
  philIri('Phil-IRI', Icons.menu_book_outlined),
  aralNotices('ARAL & Notices', Icons.auto_stories_outlined);

  final String label;
  final IconData icon;
  const DashboardCategory(this.label, this.icon);
}

/// Notice filter chips on the ARAL & Notices tab.
enum _NoticeFilter {
  all('All'),
  rounds('Round reminders'),
  noImprovement('No improvement'),
  classRoster('Class & roster');

  final String label;
  const _NoticeFilter(this.label);
}

const List<String> kDashboardRoundFilters = ['All', 'BOSY', 'MOSY', 'EOSY'];

class DashboardScreen extends StatefulWidget {
  const DashboardScreen({super.key});

  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen> {
  static const _schoolPageSize = 10;
  String? _year;
  String _schoolQuery = '';
  int _schoolPage = 0;
  int _reload = 0;

  @override
  Widget build(BuildContext context) {
    final me = vmsOf(context).auth.currentUser;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Dashboard'),
        actions: [
          if (_year != null)
            IconButton(
              tooltip: 'Refresh dashboard',
              icon: const Icon(Icons.refresh_rounded),
              onPressed: () => setState(() => _reload++),
            ),
        ],
      ),
      body: PageBody(
        maxWidth: 1180,
        children: [
          _CompactTopBar(
            userName: me?.fullName,
            year: _year,
            onYearChanged: (y) => setState(() {
              _year = y;
              _schoolPage = 0;
            }),
          ),
          if (_year != null)
            LoadView<DashboardSummary>(
              where: 'DashboardScreen',
              reloadKey: '$_year-$_reload',
              loadingLabel: me?.schoolId == null
                  ? 'Loading regional overview across all schools on this device…'
                  : 'Loading dashboard summary…',
              load: (vms) => vms.dashboard.summary(_year!),
              builder: (context, s, _) => switch (s) {
                TutorDashboard t => _TutorDashboardView(summary: t),
                SchoolDashboard d => _SchoolDashboardView(
                  summary: d.school,
                  year: d.schoolYear,
                  today: d.today,
                  showHeader: true,
                ),
                RegionDashboard r => _buildRegion(context, r),
              },
            ),
        ],
      ),
    );
  }

  Widget _buildRegion(BuildContext context, RegionDashboard r) {
    final filteredSchools = [
      for (final s in r.schools)
        if (matchesSearch(_schoolQuery, [
          s.school.schoolName,
          s.school.division,
          s.school.schoolId,
          if (s.school.regionId != null) Region.byId(s.school.regionId!)?.code,
          if (s.school.regionId != null) Region.byId(s.school.regionId!)?.name,
        ]))
          s,
    ];
    final totalPages = filteredSchools.isEmpty ? 1 : ((filteredSchools.length - 1) ~/ _schoolPageSize) + 1;
    final page = _schoolPage.clamp(0, totalPages - 1);
    final start = page * _schoolPageSize;
    final visibleSchools = filteredSchools.skip(start).take(_schoolPageSize).toList();

    return _RegionDashboardView(
      summary: r,
      schoolQuery: _schoolQuery,
      filteredSchools: filteredSchools,
      visibleSchools: visibleSchools,
      currentPage: page,
      totalPages: totalPages,
      onQueryChanged: (q) => setState(() {
        _schoolQuery = q;
        _schoolPage = 0;
      }),
      onPageChanged: (p) => setState(() => _schoolPage = p),
    );
  }
}

// ---- Tutor dashboard ----

class _TutorDashboardView extends StatefulWidget {
  final TutorDashboard summary;
  const _TutorDashboardView({required this.summary});

  @override
  State<_TutorDashboardView> createState() => _TutorDashboardViewState();
}

class _TutorDashboardViewState extends State<_TutorDashboardView> {
  static const _pageSize = 5;
  int _page = 0;

  @override
  Widget build(BuildContext context) {
    final t = widget.summary;
    final totalLearners = t.sections.fold(0, (a, s) => a + s.$2);
    var crlaSections = 0, crlaLearners = 0, philSections = 0, philLearners = 0;
    for (final (sec, count) in t.sections) {
      final g = int.tryParse(sec.gradeLevel);
      if (g != null && g >= 1 && g <= 3) {
        crlaSections++;
        crlaLearners += count;
      } else if (g != null && g >= 4 && g <= 10) {
        philSections++;
        philLearners += count;
      }
    }
    final splitParts = <String>[
      if (crlaSections > 0) 'CRLA G1–3: $crlaLearners',
      if (philSections > 0) 'Phil-IRI G4–10: $philLearners',
    ];
    final allReminders = t.reminders.reminders;
    final noImp = allReminders.where((r) => r.kind == TutorReminderKind.noImprovement).toList();
    final noImpLearners = noImp.fold<int>(0, (a, r) => a + r.learners.length);
    final overdue = allReminders.where((r) => r.kind == TutorReminderKind.overdueAssessment).length;

    final totalPages = allReminders.isEmpty ? 1 : ((allReminders.length - 1) ~/ _pageSize) + 1;
    final page = _page.clamp(0, totalPages - 1);
    final pageItems = allReminders.skip(page * _pageSize).take(_pageSize).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        BentoGrid(
          desktopColumns: 4,
          tabletColumns: 2,
          phoneColumns: 2,
          children: [
            BentoKpiTile(
              surface: BentoSurface.hero,
              eyebrow: 'Learners',
              value: '$totalLearners',
              subtitle: splitParts.isEmpty ? 'Assigned this year' : splitParts.join(' · '),
              icon: Icons.people_alt_outlined,
            ),
            BentoKpiTile(
              eyebrow: 'My sections',
              value: '${t.sections.length}',
              subtitle: t.sections.isEmpty
                  ? 'None assigned'
                  : '${crlaSections > 0 ? '$crlaSections CRLA' : ''}${crlaSections > 0 && philSections > 0 ? ' · ' : ''}${philSections > 0 ? '$philSections Phil-IRI' : ''}',
              icon: Icons.class_outlined,
            ),
            BentoKpiTile(
              eyebrow: 'ARAL active',
              value: '${t.aral.active}',
              subtitle: t.aral.exited > 0 ? '${t.aral.exited} exited this year' : 'No exits yet',
              icon: Icons.auto_stories_outlined,
            ),
            BentoKpiTile(
              eyebrow: 'Sessions held',
              value: '${t.reminders.sessionsHeld}',
              subtitle: t.reminders.lastSession == null ? 'No session logged yet' : 'Last: ${t.reminders.lastSession}',
              icon: Icons.event_available_outlined,
            ),
          ],
        ),
        const SizedBox(height: 14),
        BentoGrid(
          desktopColumns: 2,
          tabletColumns: 1,
          phoneColumns: 1,
          children: [
            BentoCard(
              eyebrow: 'Assigned classes',
              title: 'My sections',
              icon: Icons.class_outlined,
              trailing: StatusChip('${t.sections.length}', tone: StatusTone.neutral),
              child: t.sections.isEmpty
                  ? const _Quiet('No sections assigned to you for this school year.')
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        for (var i = 0; i < t.sections.length; i++) ...[
                          if (i > 0) const Divider(height: 16),
                          _TutorSectionRow(section: t.sections[i].$1, count: t.sections[i].$2),
                        ],
                      ],
                    ),
            ),
            LoadView<({TrendChart sessions, TrendChart attendance})>(
              where: 'DashboardScreen.tutorActivity',
              reloadKey: '${t.tutorId}-${t.schoolYear}',
              load: (vms) => vms.trend.aralActivity(TutorScope(t.tutorId), t.schoolYear),
              builder: (context, activity, _) =>
                  TutorActivityBentoCard(sessions: activity.sessions, attendance: activity.attendance),
            ),
          ],
        ),
        const SizedBox(height: 14),
        BentoCard(
          eyebrow: 'Needs attention',
          title: 'Reminders & alerts',
          icon: Icons.notifications_active_outlined,
          trailing: allReminders.isEmpty
              ? const StatusChip('ALL CLEAR', tone: StatusTone.good, icon: Icons.check)
              : StatusChip(
                  '${allReminders.length}',
                  tone: noImp.isNotEmpty || overdue > 0 ? StatusTone.bad : StatusTone.warn,
                ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (noImp.isNotEmpty || overdue > 0) ...[
                AlertCalloutStrip(
                  title: noImp.isNotEmpty
                      ? '${_plural(noImp.length, 'class', 'classes')} · ${_plural(noImpLearners, 'learner')} showing no improvement'
                      : _plural(overdue, 'overdue assessment reminder'),
                  detail: overdue > 0 && noImp.isNotEmpty
                      ? '${_plural(overdue, 'overdue assessment')} also waiting. Expand a row below to see each learner and reason.'
                      : 'Tap any alert below to review the flagged learners and reasons.',
                ),
                const SizedBox(height: 12),
              ],
              if (allReminders.isEmpty)
                const _AllClearRow('Nothing needs your attention right now.')
              else ...[
                for (var i = 0; i < pageItems.length; i++) ...[
                  if (i > 0) const SizedBox(height: 8),
                  _tutorReminderTile(context, pageItems[i]),
                ],
                if (totalPages > 1) ...[
                  const SizedBox(height: 12),
                  _PaginationFooter(
                    currentPage: page,
                    totalPages: totalPages,
                    totalItems: allReminders.length,
                    pageSize: _pageSize,
                    itemNoun: 'alerts',
                    onPageChanged: (p) => setState(() => _page = p),
                  ),
                ],
              ],
            ],
          ),
        ),
      ],
    );
  }

  Widget _tutorReminderTile(BuildContext context, TutorReminder r) {
    final (badge, tone, icon) = switch (r.kind) {
      TutorReminderKind.overdueAssessment => ('Overdue', StatusTone.bad, Icons.warning_amber_rounded),
      TutorReminderKind.noImprovement => ('No improvement', StatusTone.bad, Icons.trending_flat_rounded),
      TutorReminderKind.checkinDue => ('Check-in due', StatusTone.warn, Icons.checklist_rounded),
      TutorReminderKind.openAssessment => ('Open round', StatusTone.warn, Icons.fact_check_outlined),
      TutorReminderKind.noGst => ('Missing GST', StatusTone.warn, Icons.assignment_late_outlined),
      TutorReminderKind.noIrip => ('Missing IRIP', StatusTone.warn, Icons.flag_outlined),
      TutorReminderKind.noSessionLately => ('Idle class', StatusTone.warn, Icons.hourglass_empty_rounded),
      TutorReminderKind.fewSessionsThisWeek => ('Low sessions', StatusTone.warn, Icons.event_busy_outlined),
    };
    return ExpandableReminderTile(
      badge: badge,
      tone: tone,
      icon: icon,
      message: r.message,
      learners: r.learners,
      actionLabel: r.aralClass?.id != null ? 'Open class' : null,
      onAction: r.aralClass?.id == null
          ? null
          : () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => AralClassScreen(classId: r.aralClass!.id!))),
    );
  }
}

// ---- School dashboard (coordinator / school admin / expanded superadmin school) ----

class _SchoolDashboardView extends StatefulWidget {
  final SchoolSummary summary;
  final String year;
  final String today;
  final bool showHeader;

  const _SchoolDashboardView({
    required this.summary,
    required this.year,
    required this.today,
    required this.showHeader,
  });

  @override
  State<_SchoolDashboardView> createState() => _SchoolDashboardViewState();
}

class _SchoolDashboardViewState extends State<_SchoolDashboardView> {
  DashboardCategory _category = DashboardCategory.overview;
  String _roundFilter = 'All';

  @override
  Widget build(BuildContext context) {
    final s = widget.summary;
    final crla = s.counts[CalendarInstrument.crla] ?? SectionLearnerCount.zero;
    final philIri = s.counts[CalendarInstrument.philIri] ?? SectionLearnerCount.zero;
    final totalLearners = crla.learners + philIri.learners + s.otherGrades.learners;
    final totalSections = crla.sections + philIri.sections + s.otherGrades.sections;
    final alertCount = s.reminders.reminders.length + s.reminders.aral.length;
    final crlaRound = _primaryRound(s, CalendarInstrument.crla);
    final philRound = _primaryRound(s, CalendarInstrument.philIri);
    final path = schoolHierarchyPath(s.school);
    final reloadKey = '${s.school.id}-${widget.year}-${crla.learners}-${philIri.learners}';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (widget.showHeader) ...[
          _SchoolIdentityStrip(
            schoolName: s.school.schoolName,
            hierarchy: path,
            meta: 'As of ${widget.today} · Done target ${thresholdPercent(s.doneThreshold)}',
          ),
          const SizedBox(height: 12),
        ],
        BentoGrid(
          desktopColumns: 4,
          tabletColumns: 2,
          phoneColumns: 1,
          children: [
            BentoKpiTile(
              surface: BentoSurface.hero,
              eyebrow: 'Total enrolled',
              value: '$totalLearners',
              subtitle: '${_plural(totalSections, 'section')} across all grades',
              icon: Icons.school_outlined,
              footer: Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  HeroStatPill('${s.aral.active} ARAL active', icon: Icons.auto_stories_outlined),
                  HeroStatPill(
                    alertCount == 0 ? 'All clear' : _plural(alertCount, 'alert'),
                    icon: alertCount == 0 ? Icons.check_circle_outline : Icons.notifications_active_outlined,
                  ),
                ],
              ),
            ),
            _InstrumentSummaryCard(
              eyebrow: 'CRLA · Grades 1–3',
              count: crla,
              round: crlaRound,
              doneThreshold: s.doneThreshold,
              icon: Icons.record_voice_over_outlined,
            ),
            _InstrumentSummaryCard(
              eyebrow: 'Phil-IRI · Grades 4–10',
              count: philIri,
              round: philRound,
              doneThreshold: s.doneThreshold,
              icon: Icons.menu_book_outlined,
              extraNote: s.masterlistLearners > 0
                  ? '${s.masterlistLearners} not grade-level ready'
                        '${s.masterlistNotAssessed > 0 ? ' (${s.masterlistNotAssessed} unassessed)' : ''}'
                  : (philIri.learners > 0 ? 'All assessed learners grade-level ready' : null),
            ),
            _AralSrpSummaryCard(
              aral: s.aral,
              srpClasses: s.srpClasses,
              srpClassLearners: s.srpClassLearners,
              srpCandidates: s.srpCandidates,
            ),
          ],
        ),
        const SizedBox(height: 14),
        _AnalyticsFilterBar(
          category: _category,
          alertCount: alertCount,
          roundFilter: _roundFilter,
          onCategoryChanged: (c) => setState(() => _category = c),
          onRoundFilterChanged: (r) => setState(() => _roundFilter = r),
        ),
        const SizedBox(height: 14),
        switch (_category) {
          DashboardCategory.overview => _buildOverviewTab(s),
          DashboardCategory.crla => BentoGrid(
            desktopColumns: 2,
            tabletColumns: 1,
            phoneColumns: 1,
            children: [
              _CrlaProfilesCard(
                scope: SchoolScope(s.school.id!),
                year: widget.year,
                hasCrla: crla.learners > 0,
                roundFilter: _roundFilter,
                reloadKey: reloadKey,
              ),
              _SingleAralProgressCard(
                scope: SchoolScope(s.school.id!),
                year: widget.year,
                instrument: AralLearnerProgress.crla,
                hasLearners: crla.learners > 0,
                roundFilter: _roundFilter,
                reloadKey: '$reloadKey-aral-crla',
              ),
            ],
          ),
          DashboardCategory.philIri => BentoGrid(
            desktopColumns: 2,
            tabletColumns: 1,
            phoneColumns: 1,
            children: [
              _PhilIriBandsCard(
                scope: SchoolScope(s.school.id!),
                schoolIdForValues: s.school.id!,
                year: widget.year,
                hasPhilIri: philIri.learners > 0,
                roundFilter: _roundFilter,
                reloadKey: reloadKey,
              ),
              _SingleAralProgressCard(
                scope: SchoolScope(s.school.id!),
                year: widget.year,
                instrument: AralLearnerProgress.philIri,
                hasLearners: philIri.learners > 0,
                roundFilter: _roundFilter,
                reloadKey: '$reloadKey-aral-phil',
              ),
            ],
          ),
          DashboardCategory.aralNotices => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              BentoGrid(
                desktopColumns: 2,
                tabletColumns: 1,
                phoneColumns: 1,
                children: [
                  _SingleAralProgressCard(
                    scope: SchoolScope(s.school.id!),
                    year: widget.year,
                    instrument: AralLearnerProgress.crla,
                    hasLearners: crla.learners > 0,
                    roundFilter: _roundFilter,
                    reloadKey: '$reloadKey-aral-crla',
                  ),
                  _SingleAralProgressCard(
                    scope: SchoolScope(s.school.id!),
                    year: widget.year,
                    instrument: AralLearnerProgress.philIri,
                    hasLearners: philIri.learners > 0,
                    roundFilter: _roundFilter,
                    reloadKey: '$reloadKey-aral-phil',
                  ),
                ],
              ),
              const SizedBox(height: 14),
              _SchoolRemindersBentoCard(
                reminders: s.reminders,
                previewLimit: null,
              ),
            ],
          ),
        },
      ],
    );
  }

  Widget _buildOverviewTab(SchoolSummary s) {
    final noImp = s.reminders.aral.where((n) => n.kind == AralClassNoticeKind.noImprovement).toList();
    final noImpLearners = noImp.fold<int>(0, (a, n) => a + n.learners.length);
    final overdue = s.reminders.reminders.where((r) => r.kind == ReminderKind.overdue).length;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (noImp.isNotEmpty || overdue > 0) ...[
          AlertCalloutStrip(
            title: noImp.isNotEmpty
                ? '${_plural(noImp.length, 'class', 'classes')} · ${_plural(noImpLearners, 'learner')} showing no improvement'
                : _plural(overdue, 'overdue assessment round'),
            detail: overdue > 0 && noImp.isNotEmpty
                ? '${_plural(overdue, 'overdue round')} also below target. Review the top notices below or open ARAL & Notices.'
                : 'Inspect the top notices on the right or open ARAL & Notices for the full paginated list.',
            actionLabel: 'ARAL & Notices',
            onAction: () => setState(() => _category = DashboardCategory.aralNotices),
          ),
          const SizedBox(height: 14),
        ],
        BentoGrid(
          desktopColumns: 2,
          tabletColumns: 1,
          phoneColumns: 1,
          children: [
            _RoundsBentoCard(
              current: s.current,
              next: s.next,
              doneThreshold: s.doneThreshold,
              roundFilter: _roundFilter,
            ),
            _SchoolRemindersBentoCard(
              reminders: s.reminders,
              previewLimit: 5,
              onViewAll: () => setState(() => _category = DashboardCategory.aralNotices),
            ),
          ],
        ),
      ],
    );
  }
}

// ---- Regional dashboard (superadmin) ----

class _RegionDashboardView extends StatefulWidget {
  final RegionDashboard summary;
  final String schoolQuery;
  final List<SchoolSummary> filteredSchools;
  final List<SchoolSummary> visibleSchools;
  final int currentPage;
  final int totalPages;
  final ValueChanged<String> onQueryChanged;
  final ValueChanged<int> onPageChanged;

  const _RegionDashboardView({
    required this.summary,
    required this.schoolQuery,
    required this.filteredSchools,
    required this.visibleSchools,
    required this.currentPage,
    required this.totalPages,
    required this.onQueryChanged,
    required this.onPageChanged,
  });

  @override
  State<_RegionDashboardView> createState() => _RegionDashboardViewState();
}

class _RegionDashboardViewState extends State<_RegionDashboardView> {
  DashboardCategory _category = DashboardCategory.overview;
  String _roundFilter = 'All';

  @override
  Widget build(BuildContext context) {
    final r = widget.summary;
    final crla = r.counts[CalendarInstrument.crla] ?? SectionLearnerCount.zero;
    final philIri = r.counts[CalendarInstrument.philIri] ?? SectionLearnerCount.zero;
    final totalLearners = crla.learners + philIri.learners + r.otherGrades.learners;
    final totalReminders = r.reminders.values.fold(0, (a, b) => a + b);
    final overdue = r.reminders[ReminderKind.overdue] ?? 0;
    final inProgress = r.reminders[ReminderKind.inProgress] ?? 0;
    final headsUp = r.reminders[ReminderKind.headsUp] ?? 0;
    final reloadKey = 'region-${r.schoolYear}-${crla.learners}-${philIri.learners}';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _SchoolIdentityStrip(
          schoolName: 'Regional Overview',
          hierarchy: '${_plural(r.schools.length, 'school')} on this device',
          meta: 'As of ${r.today}',
        ),
        const SizedBox(height: 12),
        BentoGrid(
          desktopColumns: 4,
          tabletColumns: 2,
          phoneColumns: 1,
          children: [
            BentoKpiTile(
              surface: BentoSurface.hero,
              eyebrow: 'Regional learners',
              value: '$totalLearners',
              subtitle:
                  '${_plural(r.schools.length, 'school')} · ${_plural(crla.sections + philIri.sections + r.otherGrades.sections, 'section')}',
              icon: Icons.account_balance_outlined,
              footer: Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  HeroStatPill('$overdue overdue', icon: Icons.warning_amber_rounded),
                  HeroStatPill('$inProgress open', icon: Icons.timelapse),
                  if (headsUp > 0) HeroStatPill('$headsUp coming up', icon: Icons.event_note),
                ],
              ),
            ),
            BentoKpiTile(
              eyebrow: 'CRLA · Grades 1–3',
              value: '${crla.learners}',
              subtitle: _plural(crla.sections, 'section'),
              icon: Icons.record_voice_over_outlined,
            ),
            BentoKpiTile(
              eyebrow: 'Phil-IRI · Grades 4–10',
              value: '${philIri.learners}',
              subtitle: '${_plural(philIri.sections, 'section')} · ${r.masterlistLearners} not grade-level ready',
              icon: Icons.menu_book_outlined,
            ),
            _AralSrpSummaryCard(
              aral: r.aral,
              srpClasses: r.srpClasses,
              srpClassLearners: r.srpClassLearners,
              srpCandidates: r.srpCandidates,
            ),
          ],
        ),
        const SizedBox(height: 14),
        _AnalyticsFilterBar(
          category: _category,
          alertCount: totalReminders,
          roundFilter: _roundFilter,
          onCategoryChanged: (c) => setState(() => _category = c),
          onRoundFilterChanged: (rf) => setState(() => _roundFilter = rf),
        ),
        const SizedBox(height: 14),
        switch (_category) {
          DashboardCategory.overview => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (overdue > 0) ...[
                AlertCalloutStrip(
                  title: '${_plural(overdue, 'overdue round reminder')} across the region',
                  detail:
                      'Total reminders: $totalReminders ($overdue overdue, $inProgress in progress, $headsUp coming up). Expand a school below to inspect.',
                ),
                const SizedBox(height: 14),
              ],
              _buildSchoolsDirectory(context, r),
            ],
          ),
          DashboardCategory.crla => BentoGrid(
            desktopColumns: 2,
            tabletColumns: 1,
            phoneColumns: 1,
            children: [
              _CrlaProfilesCard(
                scope: const RegionScope(),
                year: r.schoolYear,
                hasCrla: crla.learners > 0,
                roundFilter: _roundFilter,
                reloadKey: reloadKey,
              ),
              _SingleAralProgressCard(
                scope: const RegionScope(),
                year: r.schoolYear,
                instrument: AralLearnerProgress.crla,
                hasLearners: crla.learners > 0,
                roundFilter: _roundFilter,
                reloadKey: '$reloadKey-aral-crla',
              ),
            ],
          ),
          DashboardCategory.philIri => BentoGrid(
            desktopColumns: 2,
            tabletColumns: 1,
            phoneColumns: 1,
            children: [
              _PhilIriBandsCard(
                scope: const RegionScope(),
                schoolIdForValues: null,
                year: r.schoolYear,
                hasPhilIri: philIri.learners > 0,
                roundFilter: _roundFilter,
                reloadKey: reloadKey,
              ),
              _SingleAralProgressCard(
                scope: const RegionScope(),
                year: r.schoolYear,
                instrument: AralLearnerProgress.philIri,
                hasLearners: philIri.learners > 0,
                roundFilter: _roundFilter,
                reloadKey: '$reloadKey-aral-phil',
              ),
            ],
          ),
          DashboardCategory.aralNotices => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              BentoGrid(
                desktopColumns: 2,
                tabletColumns: 1,
                phoneColumns: 1,
                children: [
                  _SingleAralProgressCard(
                    scope: const RegionScope(),
                    year: r.schoolYear,
                    instrument: AralLearnerProgress.crla,
                    hasLearners: crla.learners > 0,
                    roundFilter: _roundFilter,
                    reloadKey: '$reloadKey-aral-crla',
                  ),
                  _SingleAralProgressCard(
                    scope: const RegionScope(),
                    year: r.schoolYear,
                    instrument: AralLearnerProgress.philIri,
                    hasLearners: philIri.learners > 0,
                    roundFilter: _roundFilter,
                    reloadKey: '$reloadKey-aral-phil',
                  ),
                ],
              ),
              const SizedBox(height: 14),
              _buildSchoolsDirectory(context, r),
            ],
          ),
        },
      ],
    );
  }

  Widget _buildSchoolsDirectory(BuildContext context, RegionDashboard r) {
    return BentoCard(
      eyebrow: 'Directory',
      title: 'Schools',
      icon: Icons.apartment_outlined,
      trailing: StatusChip(
        widget.schoolQuery.trim().isEmpty
            ? '${r.schools.length}'
            : '${widget.filteredSchools.length} of ${r.schools.length}',
        tone: StatusTone.neutral,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SearchField(
            label: 'Search schools by name, division, region, or ID',
            onChanged: widget.onQueryChanged,
          ),
          const SizedBox(height: 12),
          if (widget.filteredSchools.isEmpty)
            const _Quiet('No schools match your search.')
          else ...[
            for (var i = 0; i < widget.visibleSchools.length; i++) ...[
              if (i > 0) const SizedBox(height: 10),
              _ExpandableSchoolCard(
                summary: widget.visibleSchools[i],
                bodyBuilder: () => [
                  _SchoolDashboardView(
                    summary: widget.visibleSchools[i],
                    year: r.schoolYear,
                    today: r.today,
                    showHeader: false,
                  ),
                ],
              ),
            ],
            if (widget.totalPages > 1) ...[
              const SizedBox(height: 12),
              _PaginationFooter(
                currentPage: widget.currentPage,
                totalPages: widget.totalPages,
                totalItems: widget.filteredSchools.length,
                pageSize: 10,
                itemNoun: 'schools',
                onPageChanged: widget.onPageChanged,
              ),
            ],
          ],
        ],
      ),
    );
  }
}

// ---- Analytics category tab bar + Round filter bar ----

class _AnalyticsFilterBar extends StatelessWidget {
  final DashboardCategory category;
  final int alertCount;
  final String roundFilter;
  final ValueChanged<DashboardCategory> onCategoryChanged;
  final ValueChanged<String> onRoundFilterChanged;

  const _AnalyticsFilterBar({
    required this.category,
    required this.alertCount,
    required this.roundFilter,
    required this.onCategoryChanged,
    required this.onRoundFilterChanged,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: colors.surfaceContainerLowest,
        borderRadius: BorderRadius.circular(BasaRadius.large),
        border: Border.all(color: colors.outlineVariant.withValues(alpha: 0.75)),
      ),
      child: Wrap(
        spacing: 12,
        runSpacing: 10,
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final tab in DashboardCategory.values)
                _CategoryTabChip(
                  key: ValueKey<DashboardCategory>(tab),
                  tab: tab,
                  selected: category == tab,
                  badgeCount: tab == DashboardCategory.aralNotices && alertCount > 0 ? alertCount : null,
                  onTap: () => onCategoryChanged(tab),
                ),
            ],
          ),
          Wrap(
            spacing: 4,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Padding(
                padding: const EdgeInsets.only(right: 4),
                child: Text(
                  'Round:',
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: colors.onSurfaceVariant,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              for (final r in kDashboardRoundFilters)
                ChoiceChip(
                  label: Text(r),
                  selected: roundFilter == r,
                  visualDensity: VisualDensity.compact,
                  onSelected: (_) => onRoundFilterChanged(r),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _CategoryTabChip extends StatelessWidget {
  final DashboardCategory tab;
  final bool selected;
  final int? badgeCount;
  final VoidCallback onTap;

  const _CategoryTabChip({
    super.key,
    required this.tab,
    required this.selected,
    required this.onTap,
    this.badgeCount,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final bg = selected ? colors.primary : colors.surfaceContainerLow;
    final fg = selected ? colors.onPrimary : colors.onSurface;
    return Material(
      color: bg,
      borderRadius: BorderRadius.circular(BasaRadius.medium),
      child: InkWell(
        borderRadius: BorderRadius.circular(BasaRadius.medium),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(tab.icon, size: 16, color: fg),
              const SizedBox(width: 6),
              Text(
                tab.label,
                style: theme.textTheme.labelLarge?.copyWith(
                  color: fg,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
                ),
              ),
              if (badgeCount != null) ...[
                const SizedBox(width: 6),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                  decoration: BoxDecoration(
                    color: selected ? colors.onPrimary.withValues(alpha: 0.22) : colors.errorContainer,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    '$badgeCount',
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: selected ? colors.onPrimary : colors.onErrorContainer,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

// ---- Compact top header bar (M1-06 shorter school-year picker) ----

class _CompactTopBar extends StatelessWidget {
  final String? userName;
  final String? year;
  final ValueChanged<String?> onYearChanged;

  const _CompactTopBar({required this.userName, required this.year, required this.onYearChanged});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final greeting = userName == null || userName!.trim().isEmpty ? 'School year overview' : 'Overview · $userName';
    return LayoutBuilder(
      builder: (context, c) {
        final picker = SizedBox(
          width: c.maxWidth >= 520 ? 210 : c.maxWidth,
          child: SchoolYearPicker(value: year, onChanged: onYearChanged),
        );
        if (c.maxWidth < 520) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                greeting,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.labelLarge?.copyWith(color: colors.onSurfaceVariant),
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
                greeting,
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

class _SchoolIdentityStrip extends StatelessWidget {
  final String schoolName;
  final String hierarchy;
  final String meta;
  const _SchoolIdentityStrip({required this.schoolName, required this.hierarchy, required this.meta});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        const IconBadge(Icons.school_outlined, size: 38),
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
              Text(schoolName, style: theme.textTheme.titleLarge, maxLines: 2, overflow: TextOverflow.ellipsis),
              Text(meta, style: theme.textTheme.bodySmall?.copyWith(color: colors.onSurfaceVariant)),
            ],
          ),
        ),
      ],
    );
  }
}

// ---- Instrument & ARAL bento summary cards ----

class _InstrumentSummaryCard extends StatelessWidget {
  final String eyebrow;
  final SectionLearnerCount count;
  final RoundSnapshot? round;
  final double doneThreshold;
  final IconData icon;
  final String? extraNote;

  const _InstrumentSummaryCard({
    required this.eyebrow,
    required this.count,
    required this.round,
    required this.doneThreshold,
    required this.icon,
    this.extraNote,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final r = round;
    final reached = r != null && r.share != null && r.share! >= doneThreshold;
    return BentoCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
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
              IconBadge(icon, size: 30),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Text(
                '${count.learners}',
                style: theme.textTheme.headlineMedium?.copyWith(
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.9,
                  height: 1.05,
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  'learners · ${_plural(count.sections, 'section')}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall?.copyWith(color: colors.onSurfaceVariant),
                ),
              ),
            ],
          ),
          if (r != null) ...[
            const SizedBox(height: 10),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Flexible(
                  child: StatusChip(
                    '${r.window.roundLabel} · ${r.status.label}',
                    tone: _roundTone(r.status, reached),
                    shrink: true,
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  '${progressPercent(r.share)}%',
                  style: theme.textTheme.labelLarge?.copyWith(
                    color: reached ? colors.tertiary : colors.primary,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            TargetProgressBar(value: r.share ?? 0, target: doneThreshold, reached: reached),
            const SizedBox(height: 4),
            Text(
              '${r.assessed}/${r.enrolled} assessed · ${r.sectionsDone}/${r.sectionCount} sections done',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodySmall?.copyWith(color: colors.onSurfaceVariant),
            ),
          ] else if (count.learners > 0) ...[
            const SizedBox(height: 10),
            Text(
              'No assessment round scheduled yet.',
              style: theme.textTheme.bodySmall?.copyWith(color: colors.onSurfaceVariant),
            ),
          ],
          if (extraNote != null) ...[
            const SizedBox(height: 6),
            Text(
              extraNote!,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.labelSmall?.copyWith(color: colors.secondary, fontWeight: FontWeight.w700),
            ),
          ],
        ],
      ),
    );
  }
}

class _AralSrpSummaryCard extends StatelessWidget {
  final AralRosterCount aral;
  final int srpClasses;
  final int srpClassLearners;
  final int srpCandidates;

  const _AralSrpSummaryCard({
    required this.aral,
    required this.srpClasses,
    required this.srpClassLearners,
    required this.srpCandidates,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final glrExits = aral.exitedBy[AralExitReason.gradeLevelReady] ?? 0;
    final csExits = aral.exitedBy[AralExitReason.classroomSupport] ?? 0;
    return BentoCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'ARAL & SRP',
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
              const IconBadge(Icons.auto_stories_outlined, size: 30),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Text(
                '${aral.active}',
                style: theme.textTheme.headlineMedium?.copyWith(
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.9,
                  height: 1.05,
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  'active · ${aral.exited} exited',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall?.copyWith(color: colors.onSurfaceVariant),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          SegmentedBar(
            height: 8,
            slices: [
              BarSlice(label: 'Active', value: aral.active.toDouble(), color: colors.primary),
              BarSlice(label: 'Exited', value: aral.exited.toDouble(), color: colors.tertiary),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              if (glrExits > 0) StatusChip('$glrExits grade-level ready', tone: StatusTone.good),
              if (csExits > 0) StatusChip('$csExits classroom support', tone: StatusTone.neutral),
              StatusChip(
                srpClasses > 0
                    ? 'SRP: ${_plural(srpClasses, 'class', 'classes')} ($srpClassLearners)'
                    : 'SRP: ${_plural(srpCandidates, 'candidate')}',
                tone: StatusTone.neutral,
                icon: Icons.wb_sunny_outlined,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

// ---- Individual visual analytics cards (loaded per active tab) ----

class _CrlaProfilesCard extends StatelessWidget {
  final TrendScope scope;
  final String year;
  final bool hasCrla;
  final String roundFilter;
  final String reloadKey;

  const _CrlaProfilesCard({
    required this.scope,
    required this.year,
    required this.hasCrla,
    required this.roundFilter,
    required this.reloadKey,
  });

  @override
  Widget build(BuildContext context) {
    if (!hasCrla) {
      return const SegmentedTrendCard(
        eyebrow: 'CRLA · Grades 1–3',
        title: 'CRLA reading profiles',
        icon: Icons.record_voice_over_outlined,
        chart: TrendChart('CRLA reading profiles', [], []),
        emptyMessage: 'No Grades 1–3 sections in this scope.',
      );
    }
    return LoadView<TrendChart>(
      where: 'DashboardScreen.crlaProfiles',
      reloadKey: reloadKey,
      load: (vms) => vms.trend.crlaProfiles(scope, year),
      builder: (context, chart, _) => SegmentedTrendCard(
        eyebrow: 'CRLA · Grades 1–3',
        title: 'CRLA reading profiles',
        icon: Icons.record_voice_over_outlined,
        chart: chart,
        roundFilter: roundFilter,
        emptyMessage: 'No CRLA results recorded for this school year yet.',
      ),
    );
  }
}

class _PhilIriBandsCard extends StatelessWidget {
  final TrendScope scope;
  final int? schoolIdForValues;
  final String year;
  final bool hasPhilIri;
  final String roundFilter;
  final String reloadKey;

  const _PhilIriBandsCard({
    required this.scope,
    required this.schoolIdForValues,
    required this.year,
    required this.hasPhilIri,
    required this.roundFilter,
    required this.reloadKey,
  });

  @override
  Widget build(BuildContext context) {
    if (!hasPhilIri) {
      return const SegmentedTrendCard(
        eyebrow: 'Phil-IRI · Grades 4–10',
        title: 'Phil-IRI Form 2b bands',
        icon: Icons.stacked_bar_chart,
        chart: TrendChart('Phil-IRI Form 2b bands', [], []),
        emptyMessage: 'No Grades 4–10 sections in this scope.',
      );
    }
    return LoadView<(TrendChart, String)>(
      where: 'DashboardScreen.philIriBands',
      reloadKey: reloadKey,
      load: (vms) async {
        final chart = await vms.trend.bandDistribution(scope, year);
        final note = schoolIdForValues == null
            ? "Values: each school's own Form 2b setting (carried or actual)"
            : nlaValuesLabel(await vms.philIri.valueSource(schoolIdForValues!, PhilIriValueList.form2b));
        return (chart, note);
      },
      builder: (context, data, _) => SegmentedTrendCard(
        eyebrow: 'Phil-IRI · Grades 4–10',
        title: 'Phil-IRI Form 2b bands',
        icon: Icons.stacked_bar_chart,
        chart: data.$1,
        roundFilter: roundFilter,
        emptyMessage: 'No Phil-IRI results recorded for this school year yet.',
        footer: data.$1.isEmpty ? null : ValuesNote(data.$2),
      ),
    );
  }
}

class _SingleAralProgressCard extends StatelessWidget {
  final TrendScope scope;
  final String year;
  final String instrument;
  final bool hasLearners;
  final String roundFilter;
  final String reloadKey;

  const _SingleAralProgressCard({
    required this.scope,
    required this.year,
    required this.instrument,
    required this.hasLearners,
    required this.roundFilter,
    required this.reloadKey,
  });

  @override
  Widget build(BuildContext context) {
    final isCrla = instrument == AralLearnerProgress.crla;
    final eyebrow = isCrla ? 'ARAL effectiveness · CRLA' : 'ARAL effectiveness · Phil-IRI';
    final title = isCrla ? 'ARAL progress since start (CRLA)' : 'ARAL progress since start (Phil-IRI)';
    const emptyChart = TrendChart('ARAL progress since start', [], []);

    if (!hasLearners) {
      return SegmentedTrendCard(
        eyebrow: eyebrow,
        title: title,
        icon: Icons.trending_up_rounded,
        chart: emptyChart,
        valuesArePercent: true,
        progressColors: true,
        roundFilter: roundFilter,
        emptyMessage: 'No ARAL class learner has a result after their start yet.',
      );
    }
    return LoadView<TrendChart>(
      where: 'DashboardScreen.aralProgress.$instrument',
      reloadKey: reloadKey,
      load: (vms) => vms.trend.aralProgress(scope, year, instrument: instrument),
      builder: (context, chart, _) => SegmentedTrendCard(
        eyebrow: eyebrow,
        title: title,
        icon: Icons.trending_up_rounded,
        chart: chart,
        valuesArePercent: true,
        progressColors: true,
        roundFilter: roundFilter,
        emptyMessage: 'No ARAL class learner has a result after their start yet.',
      ),
    );
  }
}

// ---- Rounds & School reminders bento cards ----

class _RoundsBentoCard extends StatelessWidget {
  final List<RoundSnapshot> current;
  final List<RoundSnapshot> next;
  final double doneThreshold;
  final String roundFilter;

  const _RoundsBentoCard({
    required this.current,
    required this.next,
    required this.doneThreshold,
    this.roundFilter = 'All',
  });

  @override
  Widget build(BuildContext context) {
    final allRounds = [...current, ...next];
    final activeFilter = roundFilter == 'All' ? null : roundFilter.toUpperCase();
    final rounds = [
      for (final r in allRounds)
        if (activeFilter == null || r.window.roundLabel.toUpperCase().startsWith(activeFilter)) r,
    ];
    return BentoCard(
      eyebrow: 'Assessment schedule',
      title: 'Rounds (done at ${thresholdPercent(doneThreshold)})',
      icon: Icons.donut_large_outlined,
      trailing: StatusChip('${rounds.length}', tone: StatusTone.neutral),
      child: rounds.isEmpty
          ? _Quiet(
              activeFilter == null
                  ? 'No rounds scheduled for this school year.'
                  : 'No $activeFilter rounds in the current or upcoming schedule.',
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var i = 0; i < rounds.length; i++) ...[
                  if (i > 0) const Divider(height: 20),
                  _RoundProgressRow(round: rounds[i], doneThreshold: doneThreshold),
                ],
              ],
            ),
    );
  }
}

class _RoundProgressRow extends StatelessWidget {
  final RoundSnapshot round;
  final double doneThreshold;
  const _RoundProgressRow({required this.round, required this.doneThreshold});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final reached = round.share != null && round.share! >= doneThreshold;
    final carried = round.carriedOver ?? 0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            StatusChip(round.instrument.label, tone: StatusTone.neutral),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                round.window.roundLabel,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.titleSmall,
              ),
            ),
            const SizedBox(width: 6),
            StatusChip(round.status.label, tone: _roundTone(round.status, reached)),
            const SizedBox(width: 8),
            Text(
              '${progressPercent(round.share)}%',
              style: theme.textTheme.titleSmall?.copyWith(
                color: reached ? colors.tertiary : colors.onSurface,
                fontWeight: FontWeight.w800,
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        TargetProgressBar(value: round.share ?? 0, target: doneThreshold, reached: reached),
        const SizedBox(height: 4),
        Text(
          '${round.assessed}/${round.enrolled} assessed · '
          '${round.sectionsDone}/${round.sectionCount} sections done'
          '${carried > 0 ? ' · $carried carried over' : ''}',
          style: theme.textTheme.bodySmall?.copyWith(color: colors.onSurfaceVariant),
        ),
      ],
    );
  }
}

class _SchoolRemindersBentoCard extends StatefulWidget {
  final SchoolReminders reminders;

  /// When non-null (e.g. 5 on the Overview tab), caps items to [previewLimit]
  /// with a "View all" link instead of full pagination controls.
  final int? previewLimit;
  final VoidCallback? onViewAll;

  const _SchoolRemindersBentoCard({
    required this.reminders,
    this.previewLimit,
    this.onViewAll,
  });

  @override
  State<_SchoolRemindersBentoCard> createState() => _SchoolRemindersBentoCardState();
}

class _SchoolRemindersBentoCardState extends State<_SchoolRemindersBentoCard> {
  static const _pageSize = 5;
  _NoticeFilter _filter = _NoticeFilter.all;
  int _page = 0;

  @override
  Widget build(BuildContext context) {
    final reminders = widget.reminders;
    final total = reminders.reminders.length + reminders.aral.length;
    final noImp = reminders.aral.where((n) => n.kind == AralClassNoticeKind.noImprovement).toList();
    final overdue = reminders.reminders.where((r) => r.kind == ReminderKind.overdue).length;

    final allItems = <Widget>[
      if (_filter == _NoticeFilter.all || _filter == _NoticeFilter.rounds)
        for (final r in reminders.reminders) _coordinatorReminderTile(r),
      if (_filter == _NoticeFilter.all || _filter == _NoticeFilter.noImprovement)
        for (final n in reminders.aral)
          if (n.kind == AralClassNoticeKind.noImprovement) _aralNoticeTile(context, n),
      if (_filter == _NoticeFilter.all || _filter == _NoticeFilter.classRoster)
        for (final n in reminders.aral)
          if (n.kind != AralClassNoticeKind.noImprovement) _aralNoticeTile(context, n),
    ];

    final isPreview = widget.previewLimit != null;
    final totalPages = allItems.isEmpty ? 1 : ((allItems.length - 1) ~/ _pageSize) + 1;
    final page = _page.clamp(0, totalPages - 1);
    final visibleItems = isPreview
        ? allItems.take(widget.previewLimit!).toList()
        : allItems.skip(page * _pageSize).take(_pageSize).toList();

    return BentoCard(
      eyebrow: 'Needs attention',
      title: 'Reminders & ARAL notices',
      icon: Icons.notifications_active_outlined,
      trailing: total == 0
          ? const StatusChip('ALL CLEAR', tone: StatusTone.good, icon: Icons.check)
          : StatusChip('$total', tone: noImp.isNotEmpty || overdue > 0 ? StatusTone.bad : StatusTone.warn),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (!isPreview && total > 0) ...[
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final f in _NoticeFilter.values)
                  ChoiceChip(
                    label: Text(f.label),
                    selected: _filter == f,
                    visualDensity: VisualDensity.compact,
                    onSelected: (_) => setState(() {
                      _filter = f;
                      _page = 0;
                    }),
                  ),
              ],
            ),
            const SizedBox(height: 12),
          ],
          if (total == 0)
            const _AllClearRow('Nothing needs attention right now.')
          else if (visibleItems.isEmpty)
            const _Quiet('No notices match this filter.')
          else ...[
            for (var i = 0; i < visibleItems.length; i++) ...[
              if (i > 0) const SizedBox(height: 8),
              visibleItems[i],
            ],
            if (isPreview && total > visibleItems.length) ...[
              const SizedBox(height: 12),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'Showing ${visibleItems.length} of $total notices',
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ),
                  if (widget.onViewAll != null)
                    TextButton.icon(
                      onPressed: widget.onViewAll,
                      icon: const Icon(Icons.arrow_forward_rounded, size: 16),
                      label: Text('View all $total notices'),
                    ),
                ],
              ),
            ] else if (!isPreview && totalPages > 1) ...[
              const SizedBox(height: 12),
              _PaginationFooter(
                currentPage: page,
                totalPages: totalPages,
                totalItems: allItems.length,
                pageSize: _pageSize,
                itemNoun: 'notices',
                onPageChanged: (p) => setState(() => _page = p),
              ),
            ],
          ],
        ],
      ),
    );
  }

  Widget _coordinatorReminderTile(CoordinatorReminder r) {
    final (badge, tone, icon) = switch (r.kind) {
      ReminderKind.overdue => ('Overdue', StatusTone.bad, Icons.warning_amber_rounded),
      ReminderKind.inProgress => ('Open', StatusTone.warn, Icons.timelapse),
      ReminderKind.headsUp => ('Coming up', StatusTone.neutral, Icons.event_note),
    };
    return ExpandableReminderTile(
      badge: badge,
      tone: tone,
      icon: icon,
      message: r.message,
      extraDetails: [
        for (final b in r.below)
          _BelowSectionBar(
            label: 'Grade ${b.section.gradeLevel} · ${b.section.sectionName}',
            assessed: b.assessed,
            enrolled: b.enrolled,
          ),
      ],
    );
  }

  Widget _aralNoticeTile(BuildContext context, AralClassNotice n) {
    final (badge, tone, icon) = switch (n.kind) {
      AralClassNoticeKind.noImprovement => ('No improvement', StatusTone.bad, Icons.trending_flat_rounded),
      AralClassNoticeKind.noTutor => ('No tutor', StatusTone.bad, Icons.person_off_outlined),
      AralClassNoticeKind.overMax => ('Over max', StatusTone.warn, Icons.group_add_outlined),
      AralClassNoticeKind.underMin => ('Below min', StatusTone.warn, Icons.group_remove_outlined),
      AralClassNoticeKind.fewSessionsThisWeek => ('Low sessions', StatusTone.warn, Icons.event_busy_outlined),
      AralClassNoticeKind.waiting => ('Waiting', StatusTone.warn, Icons.hourglass_top_rounded),
      AralClassNoticeKind.programMismatch => ('Program check', StatusTone.warn, Icons.swap_horiz_rounded),
      AralClassNoticeKind.otherGrade => ('Grade check', StatusTone.warn, Icons.grade_outlined),
    };
    return ExpandableReminderTile(
      badge: badge,
      tone: tone,
      icon: icon,
      message: n.message,
      learners: n.learners,
      actionLabel: n.aralClass?.id != null ? 'Open class' : null,
      onAction: n.aralClass?.id == null
          ? null
          : () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => AralClassScreen(classId: n.aralClass!.id!))),
    );
  }
}

class _PaginationFooter extends StatelessWidget {
  final int currentPage;
  final int totalPages;
  final int totalItems;
  final int pageSize;
  final String itemNoun;
  final ValueChanged<int> onPageChanged;

  const _PaginationFooter({
    required this.currentPage,
    required this.totalPages,
    required this.totalItems,
    required this.pageSize,
    required this.itemNoun,
    required this.onPageChanged,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final start = currentPage * pageSize + 1;
    final end = ((currentPage + 1) * pageSize).clamp(1, totalItems);
    return Wrap(
      spacing: 10,
      runSpacing: 8,
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Text(
          'Showing $start–$end of $totalItems $itemNoun (Page ${currentPage + 1} of $totalPages)',
          style: theme.textTheme.bodySmall?.copyWith(color: colors.onSurfaceVariant),
        ),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            OutlinedButton.icon(
              onPressed: currentPage > 0 ? () => onPageChanged(currentPage - 1) : null,
              icon: const Icon(Icons.chevron_left_rounded, size: 18),
              label: const Text('Previous'),
            ),
            const SizedBox(width: 8),
            OutlinedButton.icon(
              onPressed: currentPage + 1 < totalPages ? () => onPageChanged(currentPage + 1) : null,
              icon: const Icon(Icons.chevron_right_rounded, size: 18),
              label: const Text('Next'),
            ),
          ],
        ),
      ],
    );
  }
}

class _BelowSectionBar extends StatelessWidget {
  final String label;
  final int assessed;
  final int enrolled;
  const _BelowSectionBar({required this.label, required this.assessed, required this.enrolled});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final share = enrolled == 0 ? 0.0 : (assessed / enrolled).clamp(0.0, 1.0);
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(child: Text(label, style: theme.textTheme.labelSmall)),
              Text('$assessed/$enrolled', style: theme.textTheme.labelSmall?.copyWith(color: colors.onSurfaceVariant)),
            ],
          ),
          const SizedBox(height: 3),
          ClipRRect(
            borderRadius: BorderRadius.circular(3),
            child: LinearProgressIndicator(value: share, minHeight: 5),
          ),
        ],
      ),
    );
  }
}

// ---- Supporting small widgets ----

class _TutorSectionRow extends StatelessWidget {
  final Section section;
  final int count;
  const _TutorSectionRow({required this.section, required this.count});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final grade = int.tryParse(section.gradeLevel);
    final instrument = grade == null
        ? null
        : grade <= 3
        ? 'CRLA'
        : 'Phil-IRI';
    return Row(
      children: [
        LetterBadge('G${section.gradeLevel}', size: 36),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Grade ${section.gradeLevel} · ${section.sectionName}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.titleSmall,
              ),
              Text(
                _plural(count, 'learner'),
                style: theme.textTheme.bodySmall?.copyWith(color: colors.onSurfaceVariant),
              ),
            ],
          ),
        ),
        if (instrument != null) StatusChip(instrument, tone: StatusTone.neutral),
      ],
    );
  }
}

class _ExpandableSchoolCard extends StatefulWidget {
  final SchoolSummary summary;
  final List<Widget> Function() bodyBuilder;
  const _ExpandableSchoolCard({required this.summary, required this.bodyBuilder});

  @override
  State<_ExpandableSchoolCard> createState() => _ExpandableSchoolCardState();
}

class _ExpandableSchoolCardState extends State<_ExpandableSchoolCard> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final summary = widget.summary;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final crla = summary.counts[CalendarInstrument.crla]?.learners ?? 0;
    final philIri = summary.counts[CalendarInstrument.philIri]?.learners ?? 0;
    final alerts = summary.reminders.reminders.length + summary.reminders.aral.length;
    final hasUrgent =
        summary.reminders.reminders.any((r) => r.kind == ReminderKind.overdue) ||
        summary.reminders.aral.any((n) => n.kind == AralClassNoticeKind.noImprovement);
    final path = schoolHierarchyPath(summary.school);

    return Container(
      decoration: BoxDecoration(
        color: colors.surfaceContainerLow,
        borderRadius: BorderRadius.circular(BasaRadius.medium),
        border: Border.all(color: colors.outlineVariant.withValues(alpha: 0.65)),
      ),
      clipBehavior: Clip.antiAlias,
      child: ExpansionTile(
        leading: const IconBadge(Icons.school_outlined, size: 36),
        title: Text(summary.school.schoolName, style: theme.textTheme.titleSmall),
        onExpansionChanged: (v) => setState(() => _expanded = v),
        subtitle: Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (path.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Text(path, style: theme.textTheme.bodySmall?.copyWith(color: colors.onSurfaceVariant)),
                ),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  StatusChip('CRLA $crla', tone: StatusTone.neutral),
                  StatusChip('Phil-IRI $philIri', tone: StatusTone.neutral),
                  StatusChip('ARAL ${summary.aral.active} active', tone: StatusTone.neutral),
                  StatusChip(
                    alerts == 0 ? 'All clear' : _plural(alerts, 'alert'),
                    tone: alerts == 0
                        ? StatusTone.good
                        : hasUrgent
                        ? StatusTone.bad
                        : StatusTone.warn,
                  ),
                ],
              ),
            ],
          ),
        ),
        childrenPadding: const EdgeInsets.fromLTRB(14, 4, 14, 14),
        // Build child summary and chart widgets only once expanded.
        children: _expanded
            ? [Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: widget.bodyBuilder())]
            : const [],
      ),
    );
  }
}

class _Quiet extends StatelessWidget {
  final String text;
  const _Quiet(this.text);

  @override
  Widget build(BuildContext context) => Text(
    text,
    style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
  );
}

class _AllClearRow extends StatelessWidget {
  final String text;
  const _AllClearRow(this.text);

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Row(
      children: [
        Icon(Icons.check_circle_outline, size: 20, color: colors.tertiary),
        const SizedBox(width: 8),
        Expanded(child: Text(text, style: TextStyle(color: colors.onSurfaceVariant))),
      ],
    );
  }
}

RoundSnapshot? _primaryRound(SchoolSummary s, CalendarInstrument instrument) {
  for (final r in s.current) {
    if (r.instrument == instrument) return r;
  }
  for (final r in s.next) {
    if (r.instrument == instrument) return r;
  }
  return null;
}

StatusTone _roundTone(RoundStatus status, bool reached) => switch (status) {
  RoundStatus.open => reached ? StatusTone.good : StatusTone.warn,
  RoundStatus.closed => reached ? StatusTone.good : StatusTone.bad,
  RoundStatus.upcoming => StatusTone.neutral,
};

String _plural(int n, String singular, [String? plural]) => '$n ${n == 1 ? singular : (plural ?? '${singular}s')}';
