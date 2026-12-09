// lib/ui/dashboard/trend_chart_view.dart
// Draws TrendChart visualizations for the Trends screen:
// 1. TrendChartView: horizontal round comparison bars (e.g., Phil-IRI Round Completion, ARAL Exits).
// 2. MonthlySessionsChartCard: calm solid monthly column chart with average guide line & aligned breakdown.
// 3. MonthlyAttendanceChartCard: calm single-line school trend (with min–max tutor band) or 1-tutor comparison.
// All colours derive from Theme.of(context).colorScheme (light & dark mode safe).
import 'package:flutter/material.dart';

import '../../core/models/trend_chart.dart';
import '../common/screen_kit.dart';
import '../theme/basa_theme.dart';
import 'dashboard_bento.dart'
    show
        BentoCard,
        formatMonthSpanLabel,
        formatYearMonthLabel,
        isAggregateSeriesName,
        seriesColorFor,
        tutorSeriesColor;

/// Display mode for monthly ARAL activity cards (`Chart` vs `Table`).
enum MonthlyDisplayMode {
  chart('Chart', Icons.bar_chart_rounded),
  table('Table', Icons.table_chart_outlined);

  final String label;
  final IconData icon;
  const MonthlyDisplayMode(this.label, this.icon);
}

class TrendChartView extends StatelessWidget {
  final TrendChart chart;

  /// Values are shares (0–1) shown as percents.
  final bool percent;

  /// Values are already percentages (0–100) and should be formatted with `%`.
  final bool valuesArePercent100;

  /// Optional plain-language label for [chart.referenceLine] (e.g. `Done target`).
  final String? referenceLabel;

  /// Optional round prefix filter (`'All'`, `'BOSY'`, `'MOSY'`, `'EOSY'`).
  final String? roundFilter;

  /// Shown beside the title when [showHeader] is true.
  final IconData? icon;

  /// Whether to render the internal icon + title header row.
  final bool showHeader;

  const TrendChartView({
    super.key,
    required this.chart,
    this.percent = false,
    this.valuesArePercent100 = false,
    this.referenceLabel,
    this.roundFilter,
    this.icon,
    this.showHeader = true,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final palette = [
      for (var i = 0; i < chart.series.length; i++)
        isAggregateSeriesName(chart.series[i].name)
            ? colors.onSurface
            : seriesColorFor(colors, chart.series[i].name, fallbackIndex: i),
    ];

    if (chart.isEmpty) {
      return Row(
        children: [
          IconBadge(
            icon ?? Icons.insights_outlined,
            size: 34,
            background: colors.surfaceContainerHigh,
            foreground: colors.onSurfaceVariant,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              'No data yet for ${chart.title}.',
              style: TextStyle(color: colors.onSurfaceVariant),
            ),
          ),
        ],
      );
    }

    final activeFilter = (roundFilter == null || roundFilter == 'All') ? null : roundFilter!.toUpperCase();
    final visibleIndices = <int>[
      for (var x = 0; x < chart.xLabels.length; x++)
        if (activeFilter == null || chart.xLabels[x].toUpperCase().startsWith(activeFilter)) x,
    ];

    if (visibleIndices.isEmpty) {
      return Text(
        'No $activeFilter data recorded for this school year yet.',
        style: theme.textTheme.bodyMedium?.copyWith(color: colors.onSurfaceVariant),
      );
    }

    final labelWidth = MediaQuery.sizeOf(context).width < 400 ? 78.0 : 108.0;
    final values = [for (final s in chart.series) ...s.values.whereType<num>()];
    final maxValue = [
      if (percent) 1.0,
      if (valuesArePercent100) 100.0,
      ...values.map((v) => v.toDouble()),
      ?chart.referenceLine,
    ].fold<double>(0, (a, b) => b > a ? b : a);

    String fmt(num? v) {
      if (v == null) return '—';
      if (percent) return '${_num(v * 100)}%';
      if (valuesArePercent100) return '${_num(v)}%';
      return _num(v);
    }

    final refLabel = referenceLabel ?? 'Done target';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (showHeader) ...[
          Row(
            children: [
              if (icon != null) ...[IconBadge(icon!, size: 34), const SizedBox(width: 12)],
              Expanded(child: Text(chart.title, style: theme.textTheme.titleMedium)),
            ],
          ),
          const SizedBox(height: 10),
        ],
        if (chart.series.length > 1 || chart.referenceLine != null) ...[
          Wrap(
            spacing: 12,
            runSpacing: 6,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              if (chart.series.length > 1)
                Wrap(
                  spacing: 14,
                  runSpacing: 6,
                  children: [
                    for (var i = 0; i < chart.series.length; i++)
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            width: 10,
                            height: 10,
                            decoration: BoxDecoration(color: palette[i], shape: BoxShape.circle),
                          ),
                          const SizedBox(width: 6),
                          Text(chart.series[i].name, style: theme.textTheme.bodySmall),
                        ],
                      ),
                  ],
                ),
              if (chart.referenceLine != null)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: colors.surfaceContainerHigh,
                    borderRadius: BorderRadius.circular(BasaRadius.small),
                  ),
                  child: Text(
                    '$refLabel: ${fmt(chart.referenceLine)}',
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: colors.onSurfaceVariant,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 10),
        ],
        for (var idx = 0; idx < visibleIndices.length; idx++)
          Builder(
            builder: (context) {
              final x = visibleIndices[idx];
              return Padding(
                padding: const EdgeInsets.symmetric(vertical: 5),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    SizedBox(
                      width: labelWidth,
                      child: Text(
                        formatYearMonthLabel(chart.xLabels[x]),
                        style: theme.textTheme.labelMedium?.copyWith(fontWeight: FontWeight.w600),
                      ),
                    ),
                    Expanded(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          for (var i = 0; i < chart.series.length; i++)
                            _Bar(
                              value: x < chart.series[i].values.length ? chart.series[i].values[x] : null,
                              max: maxValue,
                              reference: chart.referenceLine,
                              color: palette[i],
                              label: fmt(x < chart.series[i].values.length ? chart.series[i].values[x] : null),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
      ],
    );
  }
}

String _num(num v) => v == v.roundToDouble() ? v.round().toString() : v.toStringAsFixed(1);

class _Bar extends StatelessWidget {
  final num? value;
  final double max;
  final double? reference;
  final Color color;
  final String label;

  const _Bar({
    required this.value,
    required this.max,
    required this.reference,
    required this.color,
    required this.label,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final share = max <= 0 || value == null ? 0.0 : (value!.toDouble() / max).clamp(0.0, 1.0);
    final tick = (reference != null && max > 0) ? (reference! / max).clamp(0.0, 1.0) : null;
    final reached = reference != null && value != null && value!.toDouble() >= reference! - 1e-9;
    final barColor = (reference != null && reached) ? colors.tertiary : color;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        children: [
          Expanded(
            child: SizedBox(
              height: 16,
              child: Stack(
                alignment: Alignment.centerLeft,
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(5),
                    child: LinearProgressIndicator(
                      value: share,
                      minHeight: 10,
                      color: barColor,
                      backgroundColor: colors.surfaceContainerHighest,
                    ),
                  ),
                  if (tick != null && tick > 0 && tick < 1)
                    Align(
                      alignment: Alignment(tick * 2 - 1, 0),
                      child: Container(
                        width: 2,
                        height: 16,
                        decoration: BoxDecoration(
                          color: colors.onSurface.withValues(alpha: 0.7),
                          borderRadius: BorderRadius.circular(1),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
          SizedBox(
            width: 62,
            child: Text(
              label,
              textAlign: TextAlign.right,
              style: theme.textTheme.labelMedium?.copyWith(
                color: (reference != null && reached) ? colors.tertiary : colors.onSurface,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ============================================================================
// Shared Tutor / Series Interactive Filter + Chart/Table Bar
// ============================================================================

/// Interactive legend & display mode bar shared across the monthly ARAL cards.
class MonthlyActivityControlBar extends StatelessWidget {
  final List<String> tutorNames;
  final String? selectedTutor;
  final ValueChanged<String?> onTutorSelected;
  final MonthlyDisplayMode displayMode;
  final ValueChanged<MonthlyDisplayMode> onDisplayModeChanged;

  const MonthlyActivityControlBar({
    super.key,
    required this.tutorNames,
    required this.selectedTutor,
    required this.onTutorSelected,
    required this.displayMode,
    required this.onDisplayModeChanged,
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
        spacing: 12,
        runSpacing: 8,
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          if (tutorNames.length > 1)
            Wrap(
              spacing: 6,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  'Tutor focus:',
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: colors.onSurfaceVariant,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                ChoiceChip(
                  label: const Text('All tutors'),
                  selected: selectedTutor == null,
                  visualDensity: VisualDensity.compact,
                  onSelected: (_) => onTutorSelected(null),
                ),
                for (var i = 0; i < tutorNames.length; i++)
                  _TutorFilterPill(
                    name: tutorNames[i],
                    color: tutorSeriesColor(colors, i),
                    selected: selectedTutor == tutorNames[i],
                    dimmed: selectedTutor != null && selectedTutor != tutorNames[i],
                    onTap: () => onTutorSelected(
                      selectedTutor == tutorNames[i] ? null : tutorNames[i],
                    ),
                  ),
              ],
            )
          else
            Text(
              tutorNames.isEmpty ? 'Monthly ARAL Activity' : 'Tutor: ${tutorNames.first}',
              style: theme.textTheme.labelMedium?.copyWith(
                color: colors.onSurfaceVariant,
                fontWeight: FontWeight.w700,
              ),
            ),
          Wrap(
            spacing: 4,
            children: [
              for (final mode in MonthlyDisplayMode.values)
                ChoiceChip(
                  key: ValueKey<MonthlyDisplayMode>(mode),
                  avatar: Icon(mode.icon, size: 15),
                  label: Text(mode.label),
                  selected: displayMode == mode,
                  visualDensity: VisualDensity.compact,
                  onSelected: (_) => onDisplayModeChanged(mode),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _TutorFilterPill extends StatelessWidget {
  final String name;
  final Color color;
  final bool selected;
  final bool dimmed;
  final VoidCallback onTap;

  const _TutorFilterPill({
    required this.name,
    required this.color,
    required this.selected,
    required this.dimmed,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Material(
      color: selected
          ? color.withValues(alpha: 0.16)
          : colors.surfaceContainerLow,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(BasaRadius.small),
        side: BorderSide(
          color: selected ? color : colors.outlineVariant.withValues(alpha: 0.6),
          width: selected ? 1.5 : 1,
        ),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(BasaRadius.small),
        onTap: onTap,
        child: Opacity(
          opacity: dimmed ? 0.55 : 1.0,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 9,
                  height: 9,
                  decoration: BoxDecoration(color: color, shape: BoxShape.circle),
                ),
                const SizedBox(width: 6),
                Text(
                  name,
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: colors.onSurface,
                    fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// ============================================================================
// Card A — ARAL Sessions per Month (Vertical Stacked Column Chart + Table)
// ============================================================================

class MonthlySessionsChartCard extends StatefulWidget {
  final String eyebrow;
  final String title;
  final TrendChart chart;
  final String? error;
  final String emptyMessage;
  final String? selectedTutor;
  final MonthlyDisplayMode displayMode;

  const MonthlySessionsChartCard({
    super.key,
    this.eyebrow = 'ARAL ACTIVITY · MONTHLY',
    this.title = 'ARAL Sessions per Month',
    required this.chart,
    this.error,
    required this.emptyMessage,
    this.selectedTutor,
    this.displayMode = MonthlyDisplayMode.chart,
  });

  @override
  State<MonthlySessionsChartCard> createState() => _MonthlySessionsChartCardState();
}

class _MonthlySessionsChartCardState extends State<MonthlySessionsChartCard> {
  int? _focusedMonthIdx;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final chart = widget.chart;

    if (widget.error != null) {
      return BentoCard(
        eyebrow: widget.eyebrow,
        title: widget.title,
        icon: Icons.event_repeat_rounded,
        child: Text(widget.error!, style: TextStyle(color: colors.error)),
      );
    }

    if (chart.isEmpty) {
      return BentoCard(
        eyebrow: widget.eyebrow,
        title: widget.title,
        icon: Icons.event_repeat_rounded,
        child: Text(widget.emptyMessage, style: theme.textTheme.bodyMedium?.copyWith(color: colors.onSurfaceVariant)),
      );
    }

    final months = chart.xLabels;
    final tutorSeries = [for (final s in chart.series) if (!isAggregateSeriesName(s.name)) s];
    final aggSeries = chart.series.where((s) => isAggregateSeriesName(s.name)).firstOrNull;

    // Effective series to display when a tutor is isolated vs all tutors.
    final isolatedIdx = widget.selectedTutor == null
        ? -1
        : tutorSeries.indexWhere((s) => s.name == widget.selectedTutor);
    final activeTutors = isolatedIdx >= 0 ? [tutorSeries[isolatedIdx]] : tutorSeries;

    // Monthly totals (either isolated tutor's count or sum/aggregate across tutors).
    final monthTotals = List<int>.generate(months.length, (m) {
      if (isolatedIdx >= 0) {
        return (m < tutorSeries[isolatedIdx].values.length ? tutorSeries[isolatedIdx].values[m] : null)?.round() ?? 0;
      }
      if (aggSeries != null && m < aggSeries.values.length && aggSeries.values[m] != null) {
        return aggSeries.values[m]!.round();
      }
      return activeTutors.fold<int>(
        0,
        (sum, s) => sum + ((m < s.values.length ? s.values[m] : null)?.round() ?? 0),
      );
    });

    final grandTotal = monthTotals.fold<int>(0, (a, b) => a + b);
    final avgPerMonth = months.isEmpty ? 0 : (grandTotal / months.length).round();
    final maxMonthTotal = monthTotals.fold<int>(1, (a, b) => b > a ? b : a);
    final spanText = formatMonthSpanLabel(months);
    final focusIdx = (_focusedMonthIdx ?? (months.length - 1)).clamp(0, months.length - 1);

    return BentoCard(
      eyebrow: widget.eyebrow,
      title: widget.title,
      icon: Icons.event_repeat_rounded,
      trailing: StatusChip(
        '${months.length} ${months.length == 1 ? 'month' : 'months'}',
        tone: StatusTone.neutral,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          // Headline KPI Summary
          Wrap(
            spacing: 10,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                '$grandTotal ${grandTotal == 1 ? 'session' : 'sessions'} total',
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w800,
                  color: colors.primary,
                ),
              ),
              Text(
                '· Avg $avgPerMonth/mo${spanText.isEmpty ? '' : ' · $spanText'}',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colors.onSurfaceVariant,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),

          if (widget.displayMode == MonthlyDisplayMode.table)
            _MonthlyMatrixTable(
              months: months,
              tutorSeries: tutorSeries,
              aggregateSeries: aggSeries,
              selectedTutor: widget.selectedTutor,
              isPercent: false,
            )
          else ...[
            // Calm Solid Monthly Column Chart with dashed Avg guide (no LayoutBuilder so safe inside IntrinsicHeight)
            SizedBox(
              height: 172,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  if (avgPerMonth > 0 && maxMonthTotal > 0)
                    CustomPaint(
                      painter: _SessionAvgGuidePainter(
                        avgRatio: (avgPerMonth / maxMonthTotal).clamp(0.0, 1.0),
                        lineColor: colors.outlineVariant.withValues(alpha: 0.7),
                      ),
                    ),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      for (var m = 0; m < months.length; m++)
                        Expanded(
                          child: _SolidMonthColumn(
                            monthLabel: formatYearMonthLabel(months[m]),
                            total: monthTotals[m],
                            maxTotal: maxMonthTotal,
                            focused: m == focusIdx,
                            barColor: isolatedIdx >= 0
                                ? tutorSeriesColor(colors, isolatedIdx)
                                : colors.primary,
                            onTap: () => setState(() => _focusedMonthIdx = m),
                          ),
                        ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),

            // Focused Month Aligned Breakdown Box (avoids repeating the bar label directly twice)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                color: colors.surfaceContainerLow,
                borderRadius: BorderRadius.circular(BasaRadius.small),
                border: Border.all(color: colors.outlineVariant.withValues(alpha: 0.55)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Expanded(
                        child: Text(
                          '${formatYearMonthLabel(months[focusIdx], includeYear: true)} · '
                          '${monthTotals[focusIdx]} ${monthTotals[focusIdx] == 1 ? 'session' : 'sessions'}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.labelMedium?.copyWith(fontWeight: FontWeight.w800),
                        ),
                      ),
                      if (months.length > 1)
                        Text(
                          'Tap month to inspect',
                          style: theme.textTheme.labelSmall?.copyWith(color: colors.onSurfaceVariant),
                        ),
                    ],
                  ),
                  if (tutorSeries.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    for (var t = 0; t < tutorSeries.length; t++)
                      if (isolatedIdx < 0 || isolatedIdx == t)
                        Builder(
                          builder: (context) {
                            final count =
                                (focusIdx < tutorSeries[t].values.length ? tutorSeries[t].values[focusIdx] : null)
                                    ?.round() ??
                                0;
                            final focusTotal = monthTotals[focusIdx];
                            final share = focusTotal <= 0 ? 0.0 : (count / focusTotal).clamp(0.0, 1.0);
                            return Padding(
                              padding: const EdgeInsets.symmetric(vertical: 3),
                              child: _FocusedTutorMetricRow(
                                tutorName: tutorSeries[t].name,
                                dotColor: tutorSeriesColor(colors, t),
                                valueLabel: '$count',
                                barFraction: share,
                              ),
                            );
                          },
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

class _SolidMonthColumn extends StatelessWidget {
  final String monthLabel;
  final int total;
  final int maxTotal;
  final bool focused;
  final Color barColor;
  final VoidCallback onTap;

  const _SolidMonthColumn({
    required this.monthLabel,
    required this.total,
    required this.maxTotal,
    required this.focused,
    required this.barColor,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    const maxBarHeight = 118.0;
    final barHeight = maxTotal <= 0 || total <= 0
        ? 4.0
        : (total / maxTotal * maxBarHeight).clamp(8.0, maxBarHeight);

    return InkWell(
      borderRadius: BorderRadius.circular(BasaRadius.small),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
        decoration: focused
            ? BoxDecoration(
                color: colors.primary.withValues(alpha: 0.06),
                borderRadius: BorderRadius.circular(BasaRadius.small),
              )
            : null,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.end,
          children: [
            Text(
              '$total',
              maxLines: 1,
              style: theme.textTheme.labelSmall?.copyWith(
                color: focused ? barColor : colors.onSurface,
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 5),
            Container(
              width: 34,
              height: barHeight,
              decoration: BoxDecoration(
                color: total <= 0
                    ? colors.surfaceContainerHighest
                    : (focused ? barColor : barColor.withValues(alpha: 0.58)),
                borderRadius: const BorderRadius.vertical(top: Radius.circular(7), bottom: Radius.circular(3)),
              ),
            ),
            const SizedBox(height: 6),
            Text(
              monthLabel,
              maxLines: 1,
              style: theme.textTheme.labelSmall?.copyWith(
                color: focused ? colors.primary : colors.onSurfaceVariant,
                fontWeight: focused ? FontWeight.w800 : FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SessionAvgGuidePainter extends CustomPainter {
  final double avgRatio;
  final Color lineColor;

  const _SessionAvgGuidePainter({required this.avgRatio, required this.lineColor});

  @override
  void paint(Canvas canvas, Size size) {
    // Bottom offset matches _SolidMonthColumn's label + padding (~26px), maxBarHeight = 118.
    const bottomPad = 26.0;
    const maxBarHeight = 118.0;
    final y = (size.height - bottomPad - avgRatio * maxBarHeight).clamp(8.0, size.height - bottomPad);
    final paint = Paint()
      ..color = lineColor
      ..strokeWidth = 1.2;
    const dash = 5.0;
    const gap = 4.0;
    var x = 4.0;
    while (x < size.width - 4) {
      final end = (x + dash).clamp(0.0, size.width - 4);
      canvas.drawLine(Offset(x, y), Offset(end, y), paint);
      x += dash + gap;
    }
  }

  @override
  bool shouldRepaint(covariant _SessionAvgGuidePainter old) =>
      old.avgRatio != avgRatio || old.lineColor != lineColor;
}

class _FocusedTutorMetricRow extends StatelessWidget {
  final String tutorName;
  final Color dotColor;
  final String valueLabel;
  final double barFraction;

  const _FocusedTutorMetricRow({
    required this.tutorName,
    required this.dotColor,
    required this.valueLabel,
    required this.barFraction,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Row(
      children: [
        Container(
          width: 8,
          height: 8,
          decoration: BoxDecoration(color: dotColor, shape: BoxShape.circle),
        ),
        const SizedBox(width: 7),
        Expanded(
          flex: 5,
          child: Text.rich(
            TextSpan(
              children: [
                TextSpan(
                  text: tutorName,
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: colors.onSurface,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                TextSpan(
                  text: ' · $valueLabel',
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: colors.onSurfaceVariant,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          flex: 3,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(
              value: barFraction.clamp(0.0, 1.0),
              minHeight: 6,
              color: dotColor.withValues(alpha: 0.85),
              backgroundColor: colors.surfaceContainerHighest,
            ),
          ),
        ),
      ],
    );
  }
}

// ============================================================================
// Card B — ARAL Attendance per Month (Smart Y-Axis Multi-Line Chart + Table)
// ============================================================================

class MonthlyAttendanceChartCard extends StatefulWidget {
  final String eyebrow;
  final String title;
  final TrendChart chart;
  final String? error;
  final String emptyMessage;
  final String? selectedTutor;
  final MonthlyDisplayMode displayMode;

  const MonthlyAttendanceChartCard({
    super.key,
    this.eyebrow = 'ARAL ATTENDANCE · MONTHLY',
    this.title = 'ARAL Attendance per Month',
    required this.chart,
    this.error,
    required this.emptyMessage,
    this.selectedTutor,
    this.displayMode = MonthlyDisplayMode.chart,
  });

  @override
  State<MonthlyAttendanceChartCard> createState() => _MonthlyAttendanceChartCardState();
}

class _MonthlyAttendanceChartCardState extends State<MonthlyAttendanceChartCard> {
  int? _focusedMonthIdx;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final chart = widget.chart;

    if (widget.error != null) {
      return BentoCard(
        eyebrow: widget.eyebrow,
        title: widget.title,
        icon: Icons.how_to_reg_outlined,
        child: Text(widget.error!, style: TextStyle(color: colors.error)),
      );
    }

    if (chart.isEmpty) {
      return BentoCard(
        eyebrow: widget.eyebrow,
        title: widget.title,
        icon: Icons.how_to_reg_outlined,
        child: Text(widget.emptyMessage, style: theme.textTheme.bodyMedium?.copyWith(color: colors.onSurfaceVariant)),
      );
    }

    final months = chart.xLabels;
    final tutorSeries = [for (final s in chart.series) if (!isAggregateSeriesName(s.name)) s];
    final aggSeries = chart.series.where((s) => isAggregateSeriesName(s.name)).firstOrNull;
    final isolatedIdx = widget.selectedTutor == null
        ? -1
        : tutorSeries.indexWhere((s) => s.name == widget.selectedTutor);

    // Compute headline average attendance.
    final summarySource = isolatedIdx >= 0
        ? tutorSeries[isolatedIdx].values.whereType<num>().toList()
        : (aggSeries ?? chart.series.last).values.whereType<num>().toList();
    final avgAttendance = summarySource.isEmpty
        ? null
        : summarySource.fold<double>(0, (a, b) => a + b.toDouble()) / summarySource.length;

    // Smart Y-axis bounds: zoom into the actual data band (e.g. 80%–100%) instead of 0%–100%.
    final allNumbers = [
      for (final s in chart.series)
        for (final v in s.values)
          if (v != null) v.toDouble(),
    ];
    final rawMin = allNumbers.isEmpty ? 80.0 : allNumbers.reduce((a, b) => a < b ? a : b);
    final yMin = (((rawMin - 4.0) / 5.0).floor() * 5.0).clamp(0.0, 90.0);
    const yMax = 100.0;

    final spanText = formatMonthSpanLabel(months);
    final focusIdx = (_focusedMonthIdx ?? (months.length - 1)).clamp(0, months.length - 1);

    final focusAvg = isolatedIdx >= 0
        ? (focusIdx < tutorSeries[isolatedIdx].values.length ? tutorSeries[isolatedIdx].values[focusIdx] : null)
        : (aggSeries != null && focusIdx < aggSeries.values.length
              ? aggSeries.values[focusIdx]
              : (tutorSeries.isNotEmpty && focusIdx < tutorSeries.first.values.length
                    ? tutorSeries.first.values[focusIdx]
                    : null));

    // Calm progressive disclosure:
    // - All tutors (isolatedIdx < 0): plot ONE clean aggregate line + subtle min–max shaded band (no crossing spaghetti).
    // - Single tutor selected (isolatedIdx >= 0): plot that tutor's solid line against the dashed school average reference.
    final aggregateValues = List<num?>.generate(months.length, (m) {
      if (aggSeries != null && m < aggSeries.values.length && aggSeries.values[m] != null) {
        return aggSeries.values[m];
      }
      final vals = [
        for (final s in tutorSeries)
          if (m < s.values.length && s.values[m] != null) s.values[m]!.toDouble(),
      ];
      if (vals.isEmpty) return null;
      return vals.fold<double>(0, (a, b) => a + b) / vals.length;
    });

    final rangeBand = (isolatedIdx < 0 && tutorSeries.length > 1)
        ? List<(double, double)?>.generate(months.length, (m) {
            final vals = [
              for (final s in tutorSeries)
                if (m < s.values.length && s.values[m] != null) s.values[m]!.toDouble(),
            ];
            if (vals.length < 2) return null;
            final lo = vals.reduce((a, b) => a < b ? a : b);
            final hi = vals.reduce((a, b) => a > b ? a : b);
            return (lo, hi);
          })
        : null;

    final paintedLines = <_PaintedSeriesLine>[
      if (isolatedIdx < 0)
        _PaintedSeriesLine(
          values: aggregateValues,
          color: colors.primary,
          strokeWidth: 2.8,
          opacity: 1.0,
          dashed: false,
        )
      else ...[
        if (aggSeries != null && tutorSeries.length > 1)
          _PaintedSeriesLine(
            values: aggregateValues,
            color: colors.onSurfaceVariant,
            strokeWidth: 1.8,
            opacity: 0.65,
            dashed: true,
          ),
        _PaintedSeriesLine(
          values: tutorSeries[isolatedIdx].values,
          color: tutorSeriesColor(colors, isolatedIdx),
          strokeWidth: 2.8,
          opacity: 1.0,
          dashed: false,
        ),
      ],
    ];

    return BentoCard(
      eyebrow: widget.eyebrow,
      title: widget.title,
      icon: Icons.how_to_reg_outlined,
      trailing: StatusChip(
        '${months.length} ${months.length == 1 ? 'month' : 'months'}',
        tone: StatusTone.neutral,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          // Headline KPI Summary
          Wrap(
            spacing: 10,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                avgAttendance == null ? '—' : '${avgAttendance.toStringAsFixed(1)}% avg attendance',
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w800,
                  color: avgAttendance != null && avgAttendance >= 85 ? colors.tertiary : colors.primary,
                ),
              ),
              if (spanText.isNotEmpty)
                Text(
                  '· $spanText',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colors.onSurfaceVariant,
                    fontWeight: FontWeight.w600,
                  ),
                ),
            ],
          ),
          const SizedBox(height: 14),

          if (widget.displayMode == MonthlyDisplayMode.table)
            _MonthlyMatrixTable(
              months: months,
              tutorSeries: tutorSeries,
              aggregateSeries: aggSeries,
              selectedTutor: widget.selectedTutor,
              isPercent: true,
            )
          else ...[
            // Calm Smart Y-Axis Trend Chart (CustomPaint, no LayoutBuilder)
            SizedBox(
              height: 172,
              child: Column(
                children: [
                  Expanded(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        // Y-axis ticks (yMax, mid, yMin)
                        SizedBox(
                          width: 38,
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              for (final tick in [
                                yMax,
                                yMin + (yMax - yMin) * 0.66,
                                yMin + (yMax - yMin) * 0.33,
                                yMin,
                              ])
                                Padding(
                                  padding: const EdgeInsets.only(right: 6),
                                  child: Text(
                                    '${tick.round()}%',
                                    style: theme.textTheme.labelSmall?.copyWith(
                                      color: colors.onSurfaceVariant,
                                      fontSize: 10,
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                        // Plot canvas + interactive tap zones
                        Expanded(
                          child: Stack(
                            fit: StackFit.expand,
                            children: [
                              CustomPaint(
                                painter: _AttendanceLinePainter(
                                  monthCount: months.length,
                                  yMin: yMin,
                                  yMax: yMax,
                                  focusedMonthIdx: focusIdx,
                                  gridColor: colors.outlineVariant.withValues(alpha: 0.45),
                                  focusGuideColor: colors.primary.withValues(alpha: 0.25),
                                  rangeBand: rangeBand,
                                  rangeBandColor: colors.primary.withValues(alpha: 0.12),
                                  lines: paintedLines,
                                ),
                              ),
                              // Interactive month columns for tapping/selecting a month
                              Row(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  for (var m = 0; m < months.length; m++)
                                    Expanded(
                                      child: GestureDetector(
                                        behavior: HitTestBehavior.opaque,
                                        onTap: () => setState(() => _focusedMonthIdx = m),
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
                  const SizedBox(height: 6),
                  // X-axis month labels
                  Row(
                    children: [
                      const SizedBox(width: 38),
                      for (var m = 0; m < months.length; m++)
                        Expanded(
                          child: InkWell(
                            onTap: () => setState(() => _focusedMonthIdx = m),
                            child: Text(
                              formatYearMonthLabel(months[m]),
                              textAlign: TextAlign.center,
                              style: theme.textTheme.labelSmall?.copyWith(
                                color: m == focusIdx ? colors.primary : colors.onSurfaceVariant,
                                fontWeight: m == focusIdx ? FontWeight.w800 : FontWeight.w600,
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),

            // Focused Month Aligned Attendance Breakdown Box
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                color: colors.surfaceContainerLow,
                borderRadius: BorderRadius.circular(BasaRadius.small),
                border: Border.all(color: colors.outlineVariant.withValues(alpha: 0.55)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Expanded(
                        child: Text(
                          focusAvg == null
                              ? formatYearMonthLabel(months[focusIdx], includeYear: true)
                              : '${formatYearMonthLabel(months[focusIdx], includeYear: true)} · '
                                    '${isolatedIdx >= 0 ? '${focusAvg.toDouble().toStringAsFixed(1)}%' : 'School avg ${focusAvg.toDouble().toStringAsFixed(1)}%'}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.labelMedium?.copyWith(fontWeight: FontWeight.w800),
                        ),
                      ),
                      if (rangeBand != null)
                        Text(
                          'Shaded: tutor range',
                          style: theme.textTheme.labelSmall?.copyWith(color: colors.onSurfaceVariant),
                        ),
                    ],
                  ),
                  if (tutorSeries.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    for (var t = 0; t < tutorSeries.length; t++)
                      if (isolatedIdx < 0 || isolatedIdx == t)
                        Builder(
                          builder: (context) {
                            final v = focusIdx < tutorSeries[t].values.length
                                ? tutorSeries[t].values[focusIdx]
                                : null;
                            final pct = v == null ? 0.0 : (v.toDouble() / 100.0).clamp(0.0, 1.0);
                            return Padding(
                              padding: const EdgeInsets.symmetric(vertical: 3),
                              child: _FocusedTutorMetricRow(
                                tutorName: tutorSeries[t].name,
                                dotColor: tutorSeriesColor(colors, t),
                                valueLabel: v == null ? '—' : '${v.toDouble().toStringAsFixed(1)}%',
                                barFraction: pct,
                              ),
                            );
                          },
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

class _PaintedSeriesLine {
  final List<num?> values;
  final Color color;
  final double strokeWidth;
  final double opacity;
  final bool dashed;

  const _PaintedSeriesLine({
    required this.values,
    required this.color,
    required this.strokeWidth,
    required this.opacity,
    required this.dashed,
  });
}

class _AttendanceLinePainter extends CustomPainter {
  final int monthCount;
  final double yMin;
  final double yMax;
  final int focusedMonthIdx;
  final Color gridColor;
  final Color focusGuideColor;
  final List<(double, double)?>? rangeBand;
  final Color? rangeBandColor;
  final List<_PaintedSeriesLine> lines;

  const _AttendanceLinePainter({
    required this.monthCount,
    required this.yMin,
    required this.yMax,
    required this.focusedMonthIdx,
    required this.gridColor,
    required this.focusGuideColor,
    this.rangeBand,
    this.rangeBandColor,
    required this.lines,
  });

  double _xFor(int index, double width) {
    if (monthCount <= 1) return width / 2;
    final step = width / monthCount;
    return step * index + step / 2;
  }

  double _yFor(double value, double height) {
    final span = (yMax - yMin).clamp(1.0, 100.0);
    final norm = ((value - yMin) / span).clamp(0.0, 1.0);
    const pad = 8.0;
    return height - pad - norm * (height - pad * 2);
  }

  @override
  void paint(Canvas canvas, Size size) {
    final gridPaint = Paint()
      ..color = gridColor
      ..strokeWidth = 1;

    // 4 horizontal gridlines matching the 4 Y-axis labels.
    for (var i = 0; i < 4; i++) {
      final v = yMax - (yMax - yMin) * (i / 3.0);
      final y = _yFor(v, size.height);
      canvas.drawLine(Offset(0, y), Offset(size.width, y), gridPaint);
    }

    // Subtle min–max range band across tutors when viewing All tutors.
    if (rangeBand != null && rangeBandColor != null) {
      final bandPaint = Paint()
        ..color = rangeBandColor!
        ..style = PaintingStyle.fill;
      var start = 0;
      while (start < monthCount && start < rangeBand!.length) {
        if (rangeBand![start] == null) {
          start++;
          continue;
        }
        var end = start;
        while (end + 1 < monthCount && end + 1 < rangeBand!.length && rangeBand![end + 1] != null) {
          end++;
        }
        if (end > start) {
          final path = Path()
            ..moveTo(_xFor(start, size.width), _yFor(rangeBand![start]!.$2, size.height));
          for (var m = start + 1; m <= end; m++) {
            path.lineTo(_xFor(m, size.width), _yFor(rangeBand![m]!.$2, size.height));
          }
          for (var m = end; m >= start; m--) {
            path.lineTo(_xFor(m, size.width), _yFor(rangeBand![m]!.$1, size.height));
          }
          path.close();
          canvas.drawPath(path, bandPaint);
        }
        start = end + 1;
      }
    }

    // Vertical guide for focused month.
    if (monthCount > 0 && focusedMonthIdx >= 0 && focusedMonthIdx < monthCount) {
      final fx = _xFor(focusedMonthIdx, size.width);
      final focusPaint = Paint()
        ..color = focusGuideColor
        ..strokeWidth = 1.5;
      canvas.drawLine(Offset(fx, 4), Offset(fx, size.height - 4), focusPaint);
    }

    // Series lines & point markers.
    for (final line in lines) {
      final paint = Paint()
        ..color = line.color.withValues(alpha: line.opacity)
        ..strokeWidth = line.strokeWidth
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round;

      final pts = <(int, Offset)>[];
      for (var m = 0; m < monthCount && m < line.values.length; m++) {
        final val = line.values[m];
        if (val != null) {
          pts.add((m, Offset(_xFor(m, size.width), _yFor(val.toDouble(), size.height))));
        }
      }

      for (var i = 0; i + 1 < pts.length; i++) {
        if (pts[i + 1].$1 == pts[i].$1 + 1) {
          if (line.dashed) {
            _drawDashedSegment(canvas, pts[i].$2, pts[i + 1].$2, paint);
          } else {
            canvas.drawLine(pts[i].$2, pts[i + 1].$2, paint);
          }
        }
      }

      final dotFill = Paint()
        ..color = line.color.withValues(alpha: line.opacity)
        ..style = PaintingStyle.fill;
      final ringPaint = Paint()
        ..color = line.color.withValues(alpha: 0.24 * line.opacity)
        ..style = PaintingStyle.fill;
      for (final (m, pt) in pts) {
        if (m == focusedMonthIdx && !line.dashed) {
          canvas.drawCircle(pt, 8.0, ringPaint);
          canvas.drawCircle(pt, 4.5, dotFill);
        } else {
          canvas.drawCircle(pt, line.dashed ? 2.6 : 3.4, dotFill);
        }
      }
    }
  }

  void _drawDashedSegment(Canvas canvas, Offset a, Offset b, Paint paint) {
    final total = (b - a).distance;
    if (total <= 0) return;
    final dir = (b - a) / total;
    const dash = 5.0;
    const gap = 4.0;
    var dist = 0.0;
    while (dist < total) {
      final end = (dist + dash).clamp(0.0, total);
      canvas.drawLine(a + dir * dist, a + dir * end, paint);
      dist += dash + gap;
    }
  }

  @override
  bool shouldRepaint(covariant _AttendanceLinePainter old) =>
      old.monthCount != monthCount ||
      old.yMin != yMin ||
      old.focusedMonthIdx != focusedMonthIdx ||
      old.rangeBand != rangeBand ||
      old.lines.length != lines.length;
}

// ============================================================================
// Aligned Monthly Tutor Matrix Table (for `Table` toggle)
// ============================================================================

class _MonthlyMatrixTable extends StatelessWidget {
  final List<String> months;
  final List<TrendSeries> tutorSeries;
  final TrendSeries? aggregateSeries;
  final String? selectedTutor;
  final bool isPercent;

  const _MonthlyMatrixTable({
    required this.months,
    required this.tutorSeries,
    required this.aggregateSeries,
    required this.selectedTutor,
    required this.isPercent,
  });

  String _cellText(num? v) {
    if (v == null) return '—';
    return isPercent ? '${v.toDouble().toStringAsFixed(1)}%' : '${v.round()}';
  }

  String _summaryText(List<num?> values) {
    final nums = values.whereType<num>().toList();
    if (nums.isEmpty) return '—';
    if (isPercent) {
      final avg = nums.fold<double>(0, (a, b) => a + b.toDouble()) / nums.length;
      return '${avg.toStringAsFixed(1)}%';
    }
    return '${nums.fold<int>(0, (a, b) => a + b.round())}';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    final rows = <(String name, Color? dotColor, List<num?> values, bool bold)>[
      for (var i = 0; i < tutorSeries.length; i++)
        if (selectedTutor == null || selectedTutor == tutorSeries[i].name)
          (tutorSeries[i].name, tutorSeriesColor(colors, i), tutorSeries[i].values, false),
      if (aggregateSeries != null && selectedTutor == null)
        (
          isPercent ? 'School avg' : aggregateSeries!.name,
          null,
          aggregateSeries!.values,
          true,
        ),
    ];

    return Container(
      decoration: BoxDecoration(
        color: colors.surfaceContainerLow,
        borderRadius: BorderRadius.circular(BasaRadius.medium),
        border: Border.all(color: colors.outlineVariant.withValues(alpha: 0.6)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Header Row
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            child: Row(
              children: [
                Expanded(
                  flex: 3,
                  child: Text(
                    'TUTOR / SERIES',
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: colors.onSurfaceVariant,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                for (final m in months)
                  Expanded(
                    child: Text(
                      formatYearMonthLabel(m),
                      textAlign: TextAlign.right,
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: colors.onSurfaceVariant,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                Expanded(
                  child: Text(
                    isPercent ? 'AVG' : 'TOTAL',
                    textAlign: TextAlign.right,
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: colors.primary,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ],
            ),
          ),
          Divider(height: 1, color: colors.outlineVariant.withValues(alpha: 0.5)),
          for (var r = 0; r < rows.length; r++) ...[
            if (r > 0) Divider(height: 1, color: colors.outlineVariant.withValues(alpha: 0.35)),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              child: Row(
                children: [
                  Expanded(
                    flex: 3,
                    child: Row(
                      children: [
                        if (rows[r].$2 != null) ...[
                          Container(
                            width: 8,
                            height: 8,
                            decoration: BoxDecoration(color: rows[r].$2, shape: BoxShape.circle),
                          ),
                          const SizedBox(width: 6),
                        ],
                        Expanded(
                          child: Text(
                            rows[r].$1,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.labelSmall?.copyWith(
                              fontWeight: rows[r].$4 ? FontWeight.w800 : FontWeight.w600,
                              color: colors.onSurface,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  for (var m = 0; m < months.length; m++)
                    Expanded(
                      child: Text(
                        _cellText(m < rows[r].$3.length ? rows[r].$3[m] : null),
                        textAlign: TextAlign.right,
                        style: theme.textTheme.labelSmall?.copyWith(
                          fontWeight: rows[r].$4 ? FontWeight.w800 : FontWeight.w500,
                          color: rows[r].$4 ? colors.onSurface : colors.onSurfaceVariant,
                        ),
                      ),
                    ),
                  Expanded(
                    child: Text(
                      _summaryText(rows[r].$3),
                      textAlign: TextAlign.right,
                      style: theme.textTheme.labelSmall?.copyWith(
                        fontWeight: FontWeight.w800,
                        color: colors.primary,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}
