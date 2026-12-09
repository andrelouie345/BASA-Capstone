// lib/ui/dashboard/trends_screen.dart
// Trends (docs/handoff/screens/dashboard.md): a tutor sees their own ARAL
// activity (sessions, attendance); admins and coordinators see their school
// (or the region / a chosen school for the superadmin) with categorized
// Phil-IRI completion & Form 2b bands, CRLA reading profiles, ARAL progress
// since start (CRLA & Phil-IRI), ARAL exits, and monthly activity.
import 'package:flutter/material.dart';

import '../../core/models/aral_progress.dart' show AralLearnerProgress;
import '../../core/models/report_setting.dart' show PhilIriValueList;
import '../../core/models/school.dart';
import '../../core/models/trend_chart.dart';
import '../../viewmodels/nla_report_viewmodel.dart' show nlaValuesLabel;
import '../common/error_display.dart';
import '../common/pickers.dart';
import '../common/screen_kit.dart';
import '../common/signed_in_user.dart';
import '../theme/basa_theme.dart';
import 'dashboard_bento.dart';
import 'trend_chart_view.dart';

/// Category tabs on the Coordinator / Admin Trends screen.
enum TrendCategoryTab {
  all('Overview', Icons.dashboard_customize_outlined),
  philIri('Phil-IRI', Icons.menu_book_outlined),
  crla('CRLA', Icons.record_voice_over_outlined),
  aral('ARAL', Icons.trending_up_rounded);

  final String label;
  final IconData icon;
  const TrendCategoryTab(this.label, this.icon);
}

const List<String> kTrendsRoundFilters = ['All', 'BOSY', 'MOSY', 'EOSY'];

const List<(String? code, String label)> _crlaVariantOptions = [
  (null, 'All languages'),
  ('mt', 'Mother Tongue'),
  ('fil', 'Filipino'),
  ('eng', 'English'),
];

class TrendsScreen extends StatefulWidget {
  const TrendsScreen({super.key});

  @override
  State<TrendsScreen> createState() => _TrendsScreenState();
}

class _TrendsScreenState extends State<TrendsScreen> {
  String? _year;
  int? _superadminSchoolId; // null = All schools (Region) for superadmin
  String? _crlaVariant;
  TrendCategoryTab _tab = TrendCategoryTab.all;
  String _roundFilter = 'All';
  String? _selectedTutor;
  MonthlyDisplayMode _monthlyDisplayMode = MonthlyDisplayMode.chart;
  int _reload = 0;

  @override
  Widget build(BuildContext context) {
    final me = vmsOf(context).auth.currentUser;
    final admin = me != null && isAdminOrCoordinator(me);
    final isSuperadmin = admin && me.schoolId == null;

    final TrendScope scope = !admin
        ? TutorScope(me?.id)
        : me.schoolId != null
        ? SchoolScope(me.schoolId!)
        : (_superadminSchoolId == null ? const RegionScope() : SchoolScope(_superadminSchoolId!));

    return Scaffold(
      appBar: AppBar(
        title: const Text('Trends'),
        actions: [
          if (_year != null)
            IconButton(
              tooltip: 'Refresh trends',
              icon: const Icon(Icons.refresh_rounded),
              onPressed: () => setState(() => _reload++),
            ),
        ],
      ),
      body: PageBody(
        maxWidth: 1220,
        children: [
          _TrendsTopHeader(
            userName: me?.fullName,
            roleSubtitle: !admin
                ? 'Tutor ARAL Activity Trends'
                : isSuperadmin
                ? 'Regional & School Assessment Trends'
                : 'Reading & ARAL Analytics',
            year: _year,
            onYearChanged: (y) => setState(() => _year = y),
          ),
          if (_year == null)
            const EmptyNote('Pick a school year to see its trends.', icon: Icons.insights_outlined)
          else if (!admin)
            LoadView<_TutorTrendsData>(
              where: 'TrendsScreen.tutor',
              reloadKey: '$_year-$_reload',
              loadingLabel: 'Loading your ARAL activity trends…',
              load: (vms) async {
                final activity = await vms.trend.aralActivity(scope, _year!);
                School? school;
                if (me?.schoolId != null) {
                  try {
                    final all = await vms.school.localSchools();
                    school = all.where((s) => s.id == me!.schoolId).firstOrNull;
                  } catch (_) {}
                }
                return _TutorTrendsData(
                  sessions: activity.sessions,
                  attendance: activity.attendance,
                  school: school,
                );
              },
              builder: (context, data, _) => _TutorTrendsView(
                year: _year!,
                data: data,
                displayMode: _monthlyDisplayMode,
                onDisplayModeChanged: (m) => setState(() => _monthlyDisplayMode = m),
              ),
            )
          else
            LoadView<_AdminTrendsData>(
              where: 'TrendsScreen.admin',
              reloadKey: '$_year-$_superadminSchoolId-$_crlaVariant-$_reload',
              loadingLabel: 'Loading reading & ARAL trend analytics…',
              load: (vms) async {
                final t = vms.trend;
                final y = _year!;
                List<School> schools = const [];
                try {
                  schools = await vms.school.localSchools();
                } catch (_) {}

                final activeSchoolId = me.schoolId ?? _superadminSchoolId;
                final activeSchool = activeSchoolId == null
                    ? null
                    : schools.where((s) => s.id == activeSchoolId).firstOrNull;

                Future<_SafeChart> safe(String fallbackTitle, Future<TrendChart> Function() fn) async {
                  try {
                    return _SafeChart(chart: await fn());
                  } catch (e) {
                    return _SafeChart(
                      chart: TrendChart(fallbackTitle, const [], const []),
                      error: errorMessageFor(e, where: 'TrendsScreen'),
                    );
                  }
                }

                final completion = await safe('Phil-IRI Round Completion', () => t.completion(scope, y));
                final bands = await safe('Phil-IRI Form 2b Bands', () => t.bandDistribution(scope, y));
                final crla = await safe(
                  'CRLA Reading Profiles',
                  () => t.crlaProfiles(scope, y, variant: _crlaVariant),
                );
                final aralCrla = await safe(
                  'ARAL Progress Since Start (CRLA)',
                  () => t.aralProgress(scope, y, instrument: AralLearnerProgress.crla),
                );
                final aralPhil = await safe(
                  'ARAL Progress Since Start (Phil-IRI)',
                  () => t.aralProgress(scope, y, instrument: AralLearnerProgress.philIri),
                );
                final exits = await safe('ARAL Exits (Division Report)', () => t.aralExits(scope, y));

                _SafeChart sessionsChart;
                _SafeChart attendanceChart;
                try {
                  final act = await t.aralActivity(scope, y);
                  sessionsChart = _SafeChart(chart: act.sessions);
                  attendanceChart = _SafeChart(chart: act.attendance);
                } catch (e) {
                  final err = errorMessageFor(e, where: 'TrendsScreen');
                  sessionsChart = _SafeChart(chart: const TrendChart('ARAL Sessions per Month', [], []), error: err);
                  attendanceChart = _SafeChart(
                    chart: const TrendChart('ARAL Attendance per Month', [], []),
                    error: err,
                  );
                }

                String? bandValues;
                try {
                  if (activeSchoolId == null) {
                    bandValues = "Values: each school's own Form 2b setting (carried or actual)";
                  } else {
                    bandValues = nlaValuesLabel(
                      await vms.philIri.valueSource(activeSchoolId, PhilIriValueList.form2b),
                    );
                  }
                } catch (_) {}

                return _AdminTrendsData(
                  schools: schools,
                  activeSchool: activeSchool,
                  completion: completion,
                  bands: bands,
                  crlaProfiles: crla,
                  aralProgressCrla: aralCrla,
                  aralProgressPhilIri: aralPhil,
                  aralExits: exits,
                  sessions: sessionsChart,
                  attendance: attendanceChart,
                  bandValues: bandValues,
                );
              },
              builder: (context, data, _) => _AdminTrendsView(
                year: _year!,
                isSuperadmin: isSuperadmin,
                selectedSchoolId: _superadminSchoolId,
                onSchoolChanged: (id) => setState(() {
                  _superadminSchoolId = id;
                  _selectedTutor = null;
                }),
                selectedCategory: _tab,
                onCategoryChanged: (c) => setState(() => _tab = c),
                selectedRound: _roundFilter,
                onRoundChanged: (r) => setState(() => _roundFilter = r),
                crlaVariant: _crlaVariant,
                onCrlaVariantChanged: (v) => setState(() => _crlaVariant = v),
                selectedTutor: _selectedTutor,
                onTutorSelected: (t) => setState(() => _selectedTutor = t),
                monthlyDisplayMode: _monthlyDisplayMode,
                onMonthlyDisplayModeChanged: (m) => setState(() => _monthlyDisplayMode = m),
                data: data,
              ),
            ),
        ],
      ),
    );
  }
}

// ---- Data Holders ----

class _SafeChart {
  final TrendChart chart;
  final String? error;
  const _SafeChart({required this.chart, this.error});
}

class _TutorTrendsData {
  final TrendChart sessions;
  final TrendChart attendance;
  final School? school;

  const _TutorTrendsData({
    required this.sessions,
    required this.attendance,
    this.school,
  });
}

class _AdminTrendsData {
  final List<School> schools;
  final School? activeSchool;
  final _SafeChart completion;
  final _SafeChart bands;
  final _SafeChart crlaProfiles;
  final _SafeChart aralProgressCrla;
  final _SafeChart aralProgressPhilIri;
  final _SafeChart aralExits;
  final _SafeChart sessions;
  final _SafeChart attendance;
  final String? bandValues;

  const _AdminTrendsData({
    required this.schools,
    required this.activeSchool,
    required this.completion,
    required this.bands,
    required this.crlaProfiles,
    required this.aralProgressCrla,
    required this.aralProgressPhilIri,
    required this.aralExits,
    required this.sessions,
    required this.attendance,
    this.bandValues,
  });
}

// ---- Top Header & Identity Banner ----

class _TrendsTopHeader extends StatelessWidget {
  final String? userName;
  final String roleSubtitle;
  final String? year;
  final ValueChanged<String?> onYearChanged;

  const _TrendsTopHeader({
    required this.userName,
    required this.roleSubtitle,
    required this.year,
    required this.onYearChanged,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final subtitle = userName != null && userName!.trim().isNotEmpty
        ? '$userName · $roleSubtitle'
        : roleSubtitle;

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

class _TrendsIdentityBanner extends StatelessWidget {
  final String title;
  final String hierarchy;
  final String subtitle;
  final Widget? trailing;

  const _TrendsIdentityBanner({
    required this.title,
    required this.hierarchy,
    required this.subtitle,
    this.trailing,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        const IconBadge(Icons.insights_outlined, size: 38),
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
        if (trailing != null) ...[
          const SizedBox(width: 12),
          trailing!,
        ],
      ],
    );
  }
}

// ---- Tutor Trends View ----

class _TutorTrendsView extends StatelessWidget {
  final String year;
  final _TutorTrendsData data;
  final MonthlyDisplayMode displayMode;
  final ValueChanged<MonthlyDisplayMode> onDisplayModeChanged;

  const _TutorTrendsView({
    required this.year,
    required this.data,
    required this.displayMode,
    required this.onDisplayModeChanged,
  });

  @override
  Widget build(BuildContext context) {
    final school = data.school;
    final hierarchy = school == null ? '' : schoolHierarchyPath(school);
    final sessValues = data.sessions.series.isEmpty
        ? const <num>[]
        : data.sessions.series.first.values.whereType<num>().toList();
    final totalSessions = sessValues.fold<int>(0, (a, b) => a + b.toInt());
    final activeMonths = data.sessions.xLabels.length;
    final attValues = data.attendance.series.isEmpty
        ? const <num>[]
        : data.attendance.series.first.values.whereType<num>().toList();
    final latestAtt = attValues.isEmpty ? null : attValues.last.toDouble();
    final tutorNames = [for (final s in data.sessions.series) if (!isAggregateSeriesName(s.name)) s.name];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (school != null) ...[
          _TrendsIdentityBanner(
            title: school.schoolName,
            hierarchy: hierarchy,
            subtitle: 'Tutor ARAL sessions & attendance · School year $year',
            trailing: StatusChip('$totalSessions sessions', tone: StatusTone.neutral, icon: Icons.event_repeat),
          ),
          const SizedBox(height: 12),
        ],
        BentoGrid(
          desktopColumns: 3,
          tabletColumns: 3,
          phoneColumns: 1,
          children: [
            BentoKpiTile(
              surface: BentoSurface.hero,
              eyebrow: 'Total sessions held',
              value: '$totalSessions',
              subtitle: activeMonths == 0
                  ? 'No sessions recorded yet'
                  : 'Across $activeMonths ${activeMonths == 1 ? 'month' : 'months'} in $year',
              icon: Icons.event_repeat_rounded,
            ),
            BentoKpiTile(
              eyebrow: 'Active months',
              value: '$activeMonths',
              subtitle: activeMonths == 0
                  ? 'Log a session to start tracking'
                  : formatMonthSpanLabel(data.sessions.xLabels),
              icon: Icons.calendar_month_outlined,
            ),
            BentoKpiTile(
              eyebrow: 'Latest attendance rate',
              value: latestAtt == null ? '—' : '${latestAtt.toStringAsFixed(0)}%',
              subtitle: latestAtt == null
                  ? 'No counted attendance marks yet'
                  : 'Present / (present + absent) in ${formatYearMonthLabel(data.attendance.xLabels.last, includeYear: true)}',
              icon: Icons.how_to_reg_outlined,
            ),
          ],
        ),
        const SizedBox(height: 14),
        TutorActivityBentoCard(
          sessions: data.sessions,
          attendance: data.attendance,
        ),
        if (!data.sessions.isEmpty || !data.attendance.isEmpty) ...[
          const SizedBox(height: 14),
          MonthlyActivityControlBar(
            tutorNames: tutorNames,
            selectedTutor: null,
            onTutorSelected: (_) {},
            displayMode: displayMode,
            onDisplayModeChanged: onDisplayModeChanged,
          ),
        ],
        const SizedBox(height: 12),
        BentoGrid(
          desktopColumns: 2,
          tabletColumns: 1,
          phoneColumns: 1,
          children: [
            MonthlySessionsChartCard(
              eyebrow: 'ARAL SESSIONS · MONTHLY',
              title: 'ARAL Sessions per Month',
              chart: data.sessions,
              displayMode: displayMode,
              emptyMessage: 'No ARAL sessions recorded for $year yet.',
            ),
            MonthlyAttendanceChartCard(
              eyebrow: 'ARAL ATTENDANCE · MONTHLY',
              title: 'ARAL Attendance per Month',
              chart: data.attendance,
              displayMode: displayMode,
              emptyMessage: 'No ARAL attendance marks recorded for $year yet.',
            ),
          ],
        ),
      ],
    );
  }
}

// ---- Coordinator / Admin Trends View ----

class _AdminTrendsView extends StatelessWidget {
  final String year;
  final bool isSuperadmin;
  final int? selectedSchoolId;
  final ValueChanged<int?> onSchoolChanged;
  final TrendCategoryTab selectedCategory;
  final ValueChanged<TrendCategoryTab> onCategoryChanged;
  final String selectedRound;
  final ValueChanged<String> onRoundChanged;
  final String? crlaVariant;
  final ValueChanged<String?> onCrlaVariantChanged;
  final String? selectedTutor;
  final ValueChanged<String?> onTutorSelected;
  final MonthlyDisplayMode monthlyDisplayMode;
  final ValueChanged<MonthlyDisplayMode> onMonthlyDisplayModeChanged;
  final _AdminTrendsData data;

  const _AdminTrendsView({
    required this.year,
    required this.isSuperadmin,
    required this.selectedSchoolId,
    required this.onSchoolChanged,
    required this.selectedCategory,
    required this.onCategoryChanged,
    required this.selectedRound,
    required this.onRoundChanged,
    required this.crlaVariant,
    required this.onCrlaVariantChanged,
    required this.selectedTutor,
    required this.onTutorSelected,
    required this.monthlyDisplayMode,
    required this.onMonthlyDisplayModeChanged,
    required this.data,
  });

  // Extracts KPI summaries from the loaded TrendCharts without extra VM calls.
  ({String value, String subtitle}) _completionKpi() {
    final c = data.completion.chart;
    if (c.isEmpty || c.series.isEmpty) {
      return (value: '—', subtitle: 'No scheduled rounds assessed yet');
    }
    final s = c.series.last; // School total or Region total
    int? lastIdx;
    for (var i = s.values.length - 1; i >= 0; i--) {
      if (s.values[i] != null) {
        lastIdx = i;
        break;
      }
    }
    if (lastIdx == null) return (value: '0%', subtitle: 'No assessments recorded yet');
    final val = s.values[lastIdx]!.toDouble();
    final roundName = c.xLabels[lastIdx];
    final target = c.referenceLine;
    final targetNote = target == null ? '' : ' · Done target ${target.round()}%';
    return (
      value: '${val == val.roundToDouble() ? val.round() : val.toStringAsFixed(1)}%',
      subtitle: '$roundName completion$targetNote',
    );
  }

  ({String value, String subtitle}) _readyKpi(TrendChart chart, String readySeriesPrefix, String label) {
    if (chart.isEmpty || chart.xLabels.isEmpty) {
      return (value: '—', subtitle: 'No $label results yet');
    }
    final idx = chart.xLabels.length - 1;
    final roundName = chart.xLabels[idx];
    final total = chart.series.fold<double>(
      0,
      (sum, s) => sum + ((idx < s.values.length ? s.values[idx] : null)?.toDouble() ?? 0),
    );
    final readySeries = chart.series
        .where((s) => s.name.toLowerCase().contains(readySeriesPrefix.toLowerCase()))
        .firstOrNull;
    final count = (readySeries != null && idx < readySeries.values.length ? readySeries.values[idx] : null)
            ?.round() ??
        0;
    final pct = total <= 0 ? 0 : (count * 100 / total).round();
    return (
      value: total <= 0 ? '0' : '$count ($pct%)',
      subtitle: '$roundName · ${total.round()} assessed',
    );
  }

  ({String value, String subtitle}) _aralSessionsKpi() {
    final c = data.sessions.chart;
    if (c.isEmpty || c.series.isEmpty) {
      return (value: '0', subtitle: 'No ARAL sessions logged in $year');
    }
    final totalSeries = c.series.last;
    final total = totalSeries.values.whereType<num>().fold<int>(0, (a, b) => a + b.toInt());
    final attSeries = data.attendance.chart.series.lastOrNull;
    final attVals = attSeries?.values.whereType<num>().toList() ?? const [];
    final latestAtt = attVals.isEmpty ? null : attVals.last.round();
    final moCount = c.xLabels.length;
    final moText = '$moCount ${moCount == 1 ? 'month' : 'months'}';
    return (
      value: '$total',
      subtitle: latestAtt == null ? 'Across $moText' : '$moText · Latest attendance $latestAtt%',
    );
  }

  @override
  Widget build(BuildContext context) {
    final school = data.activeSchool;
    final hierarchy = school != null
        ? schoolHierarchyPath(school)
        : '${data.schools.length} ${data.schools.length == 1 ? 'school' : 'schools'} on this device';
    final bannerTitle = school?.schoolName ?? 'Regional Trends Overview';
    final bannerSubtitle = 'Reading assessments & ARAL effectiveness · School year $year';

    final compKpi = _completionKpi();
    final philReadyKpi = _readyKpi(data.bands.chart, 'grade level ready', 'Phil-IRI');
    final crlaReadyKpi = _readyKpi(data.crlaProfiles.chart, 'reading at grade level', 'CRLA');
    final sessKpi = _aralSessionsKpi();

    final philCompletionCard = _TrendChartBentoCard(
      eyebrow: 'PHIL-IRI · GRADES 4–10',
      title: 'Phil-IRI Round Completion',
      icon: Icons.task_alt_rounded,
      safeChart: data.completion,
      valuesArePercent100: true,
      referenceLabel: 'Done target',
      roundFilter: selectedRound,
      emptyMessage: 'No scheduled Phil-IRI rounds or enrolled Grades 4–10 sections yet.',
    );

    final philBandsCard = _SafeSegmentedTrendBentoCard(
      eyebrow: 'PHIL-IRI · GRADES 4–10',
      title: 'Phil-IRI Form 2b Bands',
      icon: Icons.stacked_bar_chart_rounded,
      safeChart: data.bands,
      roundFilter: selectedRound,
      emptyMessage: 'No Phil-IRI Form 2b reading results recorded for $year yet.',
      footer: data.bandValues == null ? null : ValuesNote(data.bandValues!),
    );

    final crlaProfilesCard = _SafeSegmentedTrendBentoCard(
      eyebrow: 'CRLA · GRADES 1–3',
      title: 'CRLA Reading Profiles',
      icon: Icons.record_voice_over_outlined,
      safeChart: data.crlaProfiles,
      roundFilter: selectedRound,
      emptyMessage: 'No CRLA reading profile results recorded for $year yet.',
      headerAction: _CrlaVariantSelector(
        selectedVariant: crlaVariant,
        onChanged: onCrlaVariantChanged,
      ),
    );

    final aralCrlaCard = _SafeSegmentedTrendBentoCard(
      eyebrow: 'ARAL EFFECTIVENESS · CRLA',
      title: 'ARAL Progress Since Start (CRLA)',
      icon: Icons.trending_up_rounded,
      safeChart: data.aralProgressCrla,
      valuesArePercent: true,
      progressColors: true,
      roundFilter: selectedRound,
      emptyMessage: 'No ARAL class learner has a CRLA result after their start yet.',
    );

    final aralPhilCard = _SafeSegmentedTrendBentoCard(
      eyebrow: 'ARAL EFFECTIVENESS · PHIL-IRI',
      title: 'ARAL Progress Since Start (Phil-IRI)',
      icon: Icons.trending_up_rounded,
      safeChart: data.aralProgressPhilIri,
      valuesArePercent: true,
      progressColors: true,
      roundFilter: selectedRound,
      emptyMessage: 'No ARAL class learner has a Phil-IRI result after their start yet.',
    );

    final aralExitsCard = _TrendChartBentoCard(
      eyebrow: 'ARAL · DIVISION REPORT',
      title: 'ARAL Exits (Grades 4–10)',
      icon: Icons.logout_rounded,
      safeChart: data.aralExits,
      roundFilter: selectedRound,
      emptyMessage: 'No Division ARAL report results recorded for $year yet.',
    );

    final tutorNames = [
      for (final s in data.sessions.chart.series)
        if (!isAggregateSeriesName(s.name)) s.name,
    ];
    final hasMonthlyData =
        data.sessions.error == null && (!data.sessions.chart.isEmpty || !data.attendance.chart.isEmpty);

    final monthlyControlBar = hasMonthlyData
        ? MonthlyActivityControlBar(
            tutorNames: tutorNames,
            selectedTutor: tutorNames.contains(selectedTutor) ? selectedTutor : null,
            onTutorSelected: onTutorSelected,
            displayMode: monthlyDisplayMode,
            onDisplayModeChanged: onMonthlyDisplayModeChanged,
          )
        : null;

    final aralSessionsCard = MonthlySessionsChartCard(
      eyebrow: 'ARAL ACTIVITY · MONTHLY',
      title: 'ARAL Sessions per Month',
      chart: data.sessions.chart,
      error: data.sessions.error,
      selectedTutor: tutorNames.contains(selectedTutor) ? selectedTutor : null,
      displayMode: monthlyDisplayMode,
      emptyMessage: 'No ARAL sessions recorded for $year yet.',
    );

    final aralAttendanceCard = MonthlyAttendanceChartCard(
      eyebrow: 'ARAL ATTENDANCE · MONTHLY',
      title: 'ARAL Attendance per Month',
      chart: data.attendance.chart,
      error: data.attendance.error,
      selectedTutor: tutorNames.contains(selectedTutor) ? selectedTutor : null,
      displayMode: monthlyDisplayMode,
      emptyMessage: 'No ARAL attendance marks recorded for $year yet.',
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _TrendsIdentityBanner(
          title: bannerTitle,
          hierarchy: hierarchy,
          subtitle: bannerSubtitle,
          trailing: isSuperadmin && data.schools.isNotEmpty
              ? SizedBox(
                  width: 260,
                  child: DropdownButtonFormField<int?>(
                    key: ValueKey<int?>(selectedSchoolId),
                    initialValue: selectedSchoolId,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      labelText: 'Scope',
                      prefixIcon: Icon(Icons.public_rounded, size: 18),
                    ),
                    items: [
                      const DropdownMenuItem<int?>(
                        value: null,
                        child: Text('All schools (Region)', overflow: TextOverflow.ellipsis),
                      ),
                      for (final s in data.schools)
                        DropdownMenuItem<int?>(
                          value: s.id,
                          child: Text(s.schoolName, overflow: TextOverflow.ellipsis),
                        ),
                    ],
                    onChanged: onSchoolChanged,
                  ),
                )
              : null,
        ),
        const SizedBox(height: 12),

        // 4 Equal-Height KPI Cards
        BentoGrid(
          desktopColumns: 4,
          tabletColumns: 2,
          phoneColumns: 1,
          children: [
            BentoKpiTile(
              surface: BentoSurface.hero,
              eyebrow: 'Phil-IRI completion',
              value: compKpi.value,
              subtitle: compKpi.subtitle,
              icon: Icons.task_alt_rounded,
            ),
            BentoKpiTile(
              eyebrow: 'Phil-IRI grade ready',
              value: philReadyKpi.value,
              subtitle: philReadyKpi.subtitle,
              icon: Icons.menu_book_outlined,
            ),
            BentoKpiTile(
              eyebrow: 'CRLA grade ready',
              value: crlaReadyKpi.value,
              subtitle: crlaReadyKpi.subtitle,
              icon: Icons.record_voice_over_outlined,
            ),
            BentoKpiTile(
              eyebrow: 'ARAL sessions held',
              value: sessKpi.value,
              subtitle: sessKpi.subtitle,
              icon: Icons.event_repeat_rounded,
            ),
          ],
        ),
        const SizedBox(height: 14),

        // Category Tabs + Round Filter Bar
        _TrendsFilterToolbar(
          selectedCategory: selectedCategory,
          onCategoryChanged: onCategoryChanged,
          selectedRound: selectedRound,
          onRoundChanged: onRoundChanged,
        ),
        const SizedBox(height: 14),

        // Category Content — focused 2–4 chart views per tab to eliminate visual overload
        switch (selectedCategory) {
          TrendCategoryTab.all => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Row 1: Reading distributions side-by-side (matching segmented bar geometry & height)
              BentoGrid(
                desktopColumns: 2,
                tabletColumns: 1,
                phoneColumns: 1,
                children: [philBandsCard, crlaProfilesCard],
              ),
              const SizedBox(height: 12),
              // Row 2: Round completion & ARAL division exits side-by-side (matching horizontal bar geometry)
              BentoGrid(
                desktopColumns: 2,
                tabletColumns: 1,
                phoneColumns: 1,
                children: [philCompletionCard, aralExitsCard],
              ),
              const SizedBox(height: 12),
              // Calm progressive-disclosure callout for ARAL effectiveness & monthly tutor activity
              _AralDeepDiveCallout(
                sessionsSummary: '${sessKpi.value} ARAL sessions (${sessKpi.subtitle})',
                onOpenAral: () => onCategoryChanged(TrendCategoryTab.aral),
              ),
            ],
          ),
          TrendCategoryTab.philIri => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              BentoGrid(
                desktopColumns: 2,
                tabletColumns: 1,
                phoneColumns: 1,
                children: [philCompletionCard, philBandsCard],
              ),
              const SizedBox(height: 12),
              aralPhilCard,
            ],
          ),
          TrendCategoryTab.crla => BentoGrid(
            desktopColumns: 2,
            tabletColumns: 1,
            phoneColumns: 1,
            children: [crlaProfilesCard, aralCrlaCard],
          ),
          TrendCategoryTab.aral => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              BentoGrid(
                desktopColumns: 2,
                tabletColumns: 1,
                phoneColumns: 1,
                children: [aralCrlaCard, aralPhilCard],
              ),
              if (monthlyControlBar != null) ...[
                const SizedBox(height: 14),
                monthlyControlBar,
              ],
              const SizedBox(height: 12),
              BentoGrid(
                desktopColumns: 2,
                tabletColumns: 1,
                phoneColumns: 1,
                children: [aralSessionsCard, aralAttendanceCard],
              ),
              const SizedBox(height: 12),
              aralExitsCard,
            ],
          ),
        },
      ],
    );
  }
}

// ---- Filter Toolbar & Cards ----

class _TrendsFilterToolbar extends StatelessWidget {
  final TrendCategoryTab selectedCategory;
  final ValueChanged<TrendCategoryTab> onCategoryChanged;
  final String selectedRound;
  final ValueChanged<String> onRoundChanged;

  const _TrendsFilterToolbar({
    required this.selectedCategory,
    required this.onCategoryChanged,
    required this.selectedRound,
    required this.onRoundChanged,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: colors.surfaceContainerLowest,
        borderRadius: BorderRadius.circular(BasaRadius.large),
        border: Border.all(color: colors.outlineVariant.withValues(alpha: 0.75)),
      ),
      child: Wrap(
        spacing: 16,
        runSpacing: 10,
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final cat in TrendCategoryTab.values)
                _TrendCategoryChip(
                  key: ValueKey<TrendCategoryTab>(cat),
                  category: cat,
                  selected: cat == selectedCategory,
                  onTap: () => onCategoryChanged(cat),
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
              for (final r in kTrendsRoundFilters)
                ChoiceChip(
                  key: ValueKey<String>('round-$r'),
                  label: Text(r),
                  selected: selectedRound == r,
                  visualDensity: VisualDensity.compact,
                  onSelected: (_) => onRoundChanged(r),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _TrendCategoryChip extends StatelessWidget {
  final TrendCategoryTab category;
  final bool selected;
  final VoidCallback onTap;

  const _TrendCategoryChip({
    super.key,
    required this.category,
    required this.selected,
    required this.onTap,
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
              Icon(category.icon, size: 16, color: fg),
              const SizedBox(width: 6),
              Text(
                category.label,
                style: theme.textTheme.labelLarge?.copyWith(
                  color: fg,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _AralDeepDiveCallout extends StatelessWidget {
  final String sessionsSummary;
  final VoidCallback onOpenAral;

  const _AralDeepDiveCallout({
    required this.sessionsSummary,
    required this.onOpenAral,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return BentoCard(
      surface: BentoSurface.subtle,
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
      child: Wrap(
        spacing: 14,
        runSpacing: 10,
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const IconBadge(Icons.trending_up_rounded, size: 34),
              const SizedBox(width: 12),
              Flexible(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      'ARAL Effectiveness & Monthly Tutor Activity',
                      style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '$sessionsSummary · Compare learner progress since start and monthly attendance.',
                      style: theme.textTheme.bodySmall?.copyWith(color: colors.onSurfaceVariant),
                    ),
                  ],
                ),
              ),
            ],
          ),
          FilledButton.tonalIcon(
            key: const ValueKey<String>('open-aral-trends'),
            onPressed: onOpenAral,
            icon: const Icon(Icons.arrow_forward_rounded, size: 16),
            label: const Text('Open ARAL trends'),
          ),
        ],
      ),
    );
  }
}

class _CrlaVariantSelector extends StatelessWidget {
  static const String _allSentinel = '_all';

  final String? selectedVariant;
  final ValueChanged<String?> onChanged;

  const _CrlaVariantSelector({
    required this.selectedVariant,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final activeLabel = _crlaVariantOptions
            .where((opt) => opt.$1 == selectedVariant)
            .map((opt) => opt.$2)
            .firstOrNull ??
        'All languages';

    return PopupMenuButton<String>(
      key: const ValueKey<String>('crla-language-menu'),
      tooltip: 'Filter CRLA language',
      initialValue: selectedVariant ?? _allSentinel,
      onSelected: (val) => onChanged(val == _allSentinel ? null : val),
      itemBuilder: (context) => [
        for (final (code, label) in _crlaVariantOptions)
          PopupMenuItem<String>(
            value: code ?? _allSentinel,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  selectedVariant == code ? Icons.check_rounded : Icons.translate_rounded,
                  size: 16,
                  color: selectedVariant == code ? colors.primary : colors.onSurfaceVariant,
                ),
                const SizedBox(width: 8),
                Text(
                  label,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    fontWeight: selectedVariant == code ? FontWeight.w700 : FontWeight.w500,
                  ),
                ),
              ],
            ),
          ),
      ],
      child: Container(
        constraints: const BoxConstraints(maxWidth: 148),
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
        decoration: BoxDecoration(
          color: colors.surfaceContainerHigh,
          borderRadius: BorderRadius.circular(BasaRadius.small),
          border: Border.all(color: colors.outlineVariant.withValues(alpha: 0.7)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.translate_rounded, size: 13, color: colors.primary),
            const SizedBox(width: 5),
            Flexible(
              child: Text(
                activeLabel,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.labelSmall?.copyWith(
                  color: colors.onSurface,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            const SizedBox(width: 2),
            Icon(Icons.keyboard_arrow_down_rounded, size: 15, color: colors.onSurfaceVariant),
          ],
        ),
      ),
    );
  }
}

class _SafeSegmentedTrendBentoCard extends StatelessWidget {
  final String eyebrow;
  final String title;
  final IconData icon;
  final _SafeChart safeChart;
  final bool valuesArePercent;
  final bool progressColors;
  final String? roundFilter;
  final String emptyMessage;
  final Widget? headerAction;
  final Widget? footer;

  const _SafeSegmentedTrendBentoCard({
    required this.eyebrow,
    required this.title,
    required this.icon,
    required this.safeChart,
    this.valuesArePercent = false,
    this.progressColors = false,
    this.roundFilter,
    required this.emptyMessage,
    this.headerAction,
    this.footer,
  });

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    if (safeChart.error != null) {
      return BentoCard(
        eyebrow: eyebrow,
        title: title,
        icon: icon,
        trailing: headerAction,
        child: Text(safeChart.error!, style: TextStyle(color: colors.error)),
      );
    }
    return SegmentedTrendCard(
      eyebrow: eyebrow,
      title: title,
      icon: icon,
      chart: safeChart.chart,
      valuesArePercent: valuesArePercent,
      progressColors: progressColors,
      roundFilter: roundFilter,
      emptyMessage: emptyMessage,
      headerTrailing: headerAction,
      footer: footer,
    );
  }
}

class _TrendChartBentoCard extends StatelessWidget {
  final String eyebrow;
  final String title;
  final IconData icon;
  final _SafeChart safeChart;
  final bool valuesArePercent100;
  final String? referenceLabel;
  final String? roundFilter;
  final String emptyMessage;

  const _TrendChartBentoCard({
    required this.eyebrow,
    required this.title,
    required this.icon,
    required this.safeChart,
    this.valuesArePercent100 = false,
    this.referenceLabel,
    this.roundFilter,
    required this.emptyMessage,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final chart = safeChart.chart;

    if (safeChart.error != null) {
      return BentoCard(
        eyebrow: eyebrow,
        title: title,
        icon: icon,
        child: Text(safeChart.error!, style: TextStyle(color: colors.error)),
      );
    }

    if (chart.isEmpty) {
      return BentoCard(
        eyebrow: eyebrow,
        title: title,
        icon: icon,
        child: Text(emptyMessage, style: theme.textTheme.bodyMedium?.copyWith(color: colors.onSurfaceVariant)),
      );
    }

    return BentoCard(
      eyebrow: eyebrow,
      title: title,
      icon: icon,
      trailing: chart.xLabels.length > 1
          ? StatusChip('${chart.xLabels.length} rounds', tone: StatusTone.neutral)
          : null,
      child: TrendChartView(
        chart: chart,
        valuesArePercent100: valuesArePercent100,
        referenceLabel: referenceLabel,
        roundFilter: roundFilter,
        showHeader: false,
      ),
    );
  }
}
