// lib/ui/dashboard/trend_chart_view.dart
// Draws a TrendChart (core/models/trend_chart.dart) as rows of bars: one
// row per x label, one bar per series, the value beside it. A reference
// line (e.g. the done threshold) is drawn across every row using Align
// (safe inside IntrinsicHeight / BentoGrid). Uses semantic theme colours.
import 'package:flutter/material.dart';

import '../../core/models/trend_chart.dart';
import '../common/screen_kit.dart';
import '../theme/basa_theme.dart';
import 'dashboard_bento.dart' show seriesColorFor;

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
        seriesColorFor(colors, chart.series[i].name, fallbackIndex: i),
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
                        chart.xLabels[x],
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
