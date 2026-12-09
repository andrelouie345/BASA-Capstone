// lib/ui/dashboard/dashboard_bento.dart
// Bento-grid layout, KPI tiles, segmented horizontal distribution bars,
// urgent alert callouts and expandable reminder tiles for Dashboard home.
// Theme-driven only: every colour comes from Theme.of(context).colorScheme.
import 'package:flutter/material.dart';

import '../../core/models/region.dart';
import '../../core/models/school.dart';
import '../../core/models/trend_chart.dart';
import '../../viewmodels/reminder_viewmodel.dart' show ReminderLearner;
import '../common/screen_kit.dart';
import '../theme/basa_theme.dart';

/// Surface contrast level of a [BentoCard] or [BentoKpiTile].
enum BentoSurface { neutral, hero, callout, subtle }

/// Plain-language hierarchy path for a school ("Region X › Division"), without
/// inventing fields not in the database yet (M1-08: district is backend-pending).
String schoolHierarchyPath(School school) {
  final region = school.regionId == null ? null : Region.byId(school.regionId!);
  final parts = <String>[
    if (region != null) region.code,
    if (school.division != null && school.division!.trim().isNotEmpty) school.division!.trim(),
  ];
  return parts.join(' › ');
}

/// A crisp, rounded bento card with intentional surface contrast.
class BentoCard extends StatelessWidget {
  final BentoSurface surface;
  final String? eyebrow;
  final String? title;
  final IconData? icon;
  final Widget? trailing;
  final EdgeInsetsGeometry padding;
  final Widget child;

  const BentoCard({
    super.key,
    this.surface = BentoSurface.neutral,
    this.eyebrow,
    this.title,
    this.icon,
    this.trailing,
    this.padding = const EdgeInsets.all(18),
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final (bg, fg, muted, border) = _surfaceColors(colors, surface);
    final hasHeader = eyebrow != null || title != null || icon != null || trailing != null;
    return Container(
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(BasaRadius.large),
        border: border == null ? null : Border.all(color: border),
      ),
      padding: padding,
      child: DefaultTextStyle.merge(
        style: TextStyle(color: fg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            if (hasHeader) ...[
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  if (icon != null) ...[
                    IconBadge(
                      icon!,
                      size: 32,
                      background: surface == BentoSurface.hero
                          ? colors.onPrimary.withValues(alpha: 0.16)
                          : surface == BentoSurface.callout
                          ? colors.onInverseSurface.withValues(alpha: 0.14)
                          : colors.primaryContainer,
                      foreground: surface == BentoSurface.hero
                          ? colors.onPrimary
                          : surface == BentoSurface.callout
                          ? colors.onInverseSurface
                          : colors.onPrimaryContainer,
                    ),
                    const SizedBox(width: 10),
                  ],
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (eyebrow != null)
                          Text(
                            eyebrow!.toUpperCase(),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: muted,
                              fontWeight: FontWeight.w700,
                              letterSpacing: 0.7,
                            ),
                          ),
                        if (title != null)
                          Text(
                            title!,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.titleMedium?.copyWith(color: fg),
                          ),
                      ],
                    ),
                  ),
                  if (trailing != null) ...[const SizedBox(width: 8), trailing!],
                ],
              ),
              const SizedBox(height: 12),
            ],
            child,
          ],
        ),
      ),
    );
  }
}

/// Oversized, tight-tracked KPI figure with an uppercase eyebrow and optional
/// supporting detail or pill chips.
class BentoKpiTile extends StatelessWidget {
  final String eyebrow;
  final String value;
  final String? subtitle;
  final IconData icon;
  final BentoSurface surface;
  final Widget? footer;

  const BentoKpiTile({
    super.key,
    required this.eyebrow,
    required this.value,
    required this.icon,
    this.subtitle,
    this.surface = BentoSurface.neutral,
    this.footer,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final (_, fg, muted, _) = _surfaceColors(colors, surface);
    final badgeBg = switch (surface) {
      BentoSurface.hero => colors.onPrimary.withValues(alpha: 0.16),
      BentoSurface.callout => colors.onInverseSurface.withValues(alpha: 0.14),
      _ => colors.primaryContainer,
    };
    final badgeFg = switch (surface) {
      BentoSurface.hero => colors.onPrimary,
      BentoSurface.callout => colors.onInverseSurface,
      _ => colors.onPrimaryContainer,
    };
    return BentoCard(
      surface: surface,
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
                    color: muted,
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
              color: fg,
              fontWeight: FontWeight.w800,
              letterSpacing: -0.9,
              height: 1.05,
            ),
          ),
          if (subtitle != null && subtitle!.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              subtitle!,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodySmall?.copyWith(color: muted),
            ),
          ],
          if (footer != null) ...[const SizedBox(height: 10), footer!],
        ],
      ),
    );
  }
}

/// Responsive bento grid: packs children into equal-height rows of
/// [desktopColumns], [tabletColumns] or [phoneColumns] spanning the full width.
class BentoGrid extends StatelessWidget {
  final List<Widget> children;
  final int desktopColumns;
  final int tabletColumns;
  final int phoneColumns;
  final double gap;

  const BentoGrid({
    super.key,
    required this.children,
    this.desktopColumns = 3,
    this.tabletColumns = 2,
    this.phoneColumns = 1,
    this.gap = 12,
  });

  @override
  Widget build(BuildContext context) {
    if (children.isEmpty) return const SizedBox.shrink();
    return LayoutBuilder(
      builder: (context, c) {
        final target = c.maxWidth >= 900
            ? desktopColumns
            : c.maxWidth >= 560
            ? tabletColumns
            : phoneColumns;
        final cols = target.clamp(1, children.length);
        final rows = <Widget>[];
        for (var i = 0; i < children.length; i += cols) {
          if (i > 0) rows.add(SizedBox(height: gap));
          rows.add(
            IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (var col = 0; col < cols; col++) ...[
                    if (col > 0) SizedBox(width: gap),
                    Expanded(
                      child: i + col < children.length ? children[i + col] : const SizedBox.shrink(),
                    ),
                  ],
                ],
              ),
            ),
          );
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: rows,
        );
      },
    );
  }
}

/// One slice of a [SegmentedBar].
class BarSlice {
  final String label;
  final double value;
  final Color color;
  const BarSlice({required this.label, required this.value, required this.color});
}

/// Horizontal segmented distribution bar (replaces plain-text breakdowns).
class SegmentedBar extends StatelessWidget {
  final List<BarSlice> slices;
  final double height;
  const SegmentedBar({super.key, required this.slices, this.height = 12});

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final positive = [for (final s in slices) if (s.value > 0) s];
    final total = positive.fold<double>(0, (a, s) => a + s.value);
    if (total <= 0) {
      return Container(
        height: height,
        decoration: BoxDecoration(
          color: colors.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(height / 2),
        ),
      );
    }
    return ClipRRect(
      borderRadius: BorderRadius.circular(height / 2),
      child: SizedBox(
        height: height,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (var i = 0; i < positive.length; i++) ...[
              if (i > 0)
                SizedBox(
                  width: 2,
                  child: ColoredBox(color: colors.surfaceContainerLowest, child: const SizedBox.expand()),
                ),
              Expanded(
                flex: (positive[i].value * 1000 / total).round().clamp(1, 10000),
                child: Tooltip(
                  message: '${positive[i].label}: ${_fmtNum(positive[i].value)}',
                  child: ColoredBox(color: positive[i].color, child: const SizedBox.expand()),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Visual card rendering a [TrendChart] as segmented horizontal bars per round,
/// with compact colour legend chips and the selected/latest-round values.
class SegmentedTrendCard extends StatelessWidget {
  final String eyebrow;
  final String title;
  final IconData icon;
  final TrendChart chart;
  final String emptyMessage;
  final bool valuesArePercent;

  /// Semantic palette: when true, maps Up / Same / Down to good / warn / bad.
  final bool progressColors;

  /// Optional round filter ('All', 'BOSY', 'MOSY', 'EOSY').
  final String? roundFilter;

  /// Optional compact control rendered in the top-right card header (replaces
  /// the default `'N rounds'` chip when provided).
  final Widget? headerTrailing;
  final Widget? footer;

  const SegmentedTrendCard({
    super.key,
    required this.eyebrow,
    required this.title,
    required this.icon,
    required this.chart,
    required this.emptyMessage,
    this.valuesArePercent = false,
    this.progressColors = false,
    this.roundFilter,
    this.headerTrailing,
    this.footer,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final palette = _seriesPalette(colors, chart.series, progressColors: progressColors);

    if (chart.isEmpty) {
      return BentoCard(
        eyebrow: eyebrow,
        title: title,
        icon: icon,
        trailing: headerTrailing,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(emptyMessage, style: theme.textTheme.bodyMedium?.copyWith(color: colors.onSurfaceVariant)),
            if (footer != null) ...[const SizedBox(height: 12), footer!],
          ],
        ),
      );
    }

    final activeFilter = (roundFilter == null || roundFilter == 'All') ? null : roundFilter!.toUpperCase();
    final visibleIndices = <int>[
      for (var i = 0; i < chart.xLabels.length; i++)
        if (activeFilter == null || chart.xLabels[i].toUpperCase().startsWith(activeFilter)) i,
    ];

    if (visibleIndices.isEmpty) {
      return BentoCard(
        eyebrow: eyebrow,
        title: title,
        icon: icon,
        trailing: headerTrailing,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'No $activeFilter results recorded for this school year yet.',
              style: theme.textTheme.bodyMedium?.copyWith(color: colors.onSurfaceVariant),
            ),
            if (footer != null) ...[const SizedBox(height: 12), footer!],
          ],
        ),
      );
    }

    final focusIdx = visibleIndices.last;
    final focusRoundLabel = chart.xLabels[focusIdx];
    final focusTotal = chart.series.fold<double>(
      0,
      (sum, s) => sum + ((focusIdx < s.values.length ? s.values[focusIdx] : null)?.toDouble() ?? 0),
    );

    return BentoCard(
      eyebrow: eyebrow,
      title: title,
      icon: icon,
      // Prefer explicit headerTrailing (e.g. CRLA language picker); otherwise show round count when > 1.
      trailing:
          headerTrailing ??
          (visibleIndices.length > 1 ? StatusChip('${visibleIndices.length} rounds', tone: StatusTone.neutral) : null),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var k = 0; k < visibleIndices.length; k++) ...[
            if (k > 0) const SizedBox(height: 12),
            _SegmentedRoundRow(
              label: chart.xLabels[visibleIndices[k]],
              slices: [
                for (var i = 0; i < chart.series.length; i++)
                  BarSlice(
                    label: chart.series[i].name,
                    value:
                        (visibleIndices[k] < chart.series[i].values.length
                                ? chart.series[i].values[visibleIndices[k]]
                                : null)
                            ?.toDouble() ??
                        0,
                    color: palette[i],
                  ),
              ],
              valuesArePercent: valuesArePercent,
            ),
          ],
          const SizedBox(height: 14),
          if (visibleIndices.length > 1) ...[
            Text(
              'Breakdown · $focusRoundLabel',
              style: theme.textTheme.labelSmall?.copyWith(
                color: colors.onSurfaceVariant,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.4,
              ),
            ),
            const SizedBox(height: 6),
          ],
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              for (var i = 0; i < chart.series.length; i++)
                _LegendPill(
                  color: palette[i],
                  label: chart.series[i].name,
                  valueText: _latestLegendValue(
                    focusIdx < chart.series[i].values.length ? chart.series[i].values[focusIdx] : null,
                    focusTotal,
                    valuesArePercent: valuesArePercent,
                  ),
                ),
            ],
          ),
          if (footer != null) ...[const SizedBox(height: 12), footer!],
        ],
      ),
    );
  }
}

class _SegmentedRoundRow extends StatelessWidget {
  final String label;
  final List<BarSlice> slices;
  final bool valuesArePercent;

  const _SegmentedRoundRow({required this.label, required this.slices, required this.valuesArePercent});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final total = slices.fold<double>(0, (a, s) => a + s.value);
    final trailingText = valuesArePercent
        ? (slices.isEmpty ? '—' : '${slices.first.value.round()}% ${slices.first.label.toLowerCase()}')
        : '${total.round()} assessed';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.labelLarge,
              ),
            ),
            const SizedBox(width: 8),
            Text(
              trailingText,
              style: theme.textTheme.labelMedium?.copyWith(color: colors.onSurfaceVariant),
            ),
          ],
        ),
        const SizedBox(height: 6),
        SegmentedBar(slices: slices, height: 12),
      ],
    );
  }
}

class _LegendPill extends StatelessWidget {
  final Color color;
  final String label;
  final String valueText;
  const _LegendPill({required this.color, required this.label, required this.valueText});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: colors.surfaceContainerLow,
        borderRadius: BorderRadius.circular(BasaRadius.small),
        border: Border.all(color: colors.outlineVariant.withValues(alpha: 0.5)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(width: 9, height: 9, decoration: BoxDecoration(color: color, shape: BoxShape.circle)),
          const SizedBox(width: 6),
          Text(label, style: theme.textTheme.labelSmall?.copyWith(color: colors.onSurface)),
          if (valueText.isNotEmpty) ...[
            const SizedBox(width: 5),
            Text(
              valueText,
              style: theme.textTheme.labelSmall?.copyWith(color: colors.onSurfaceVariant, fontWeight: FontWeight.w700),
            ),
          ],
        ],
      ),
    );
  }
}

/// Compact monthly sessions + attendance card for a tutor's own ARAL activity.
class TutorActivityBentoCard extends StatelessWidget {
  final TrendChart sessions;
  final TrendChart attendance;
  const TutorActivityBentoCard({super.key, required this.sessions, required this.attendance});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    if (sessions.isEmpty) {
      return BentoCard(
        eyebrow: 'ARAL activity',
        title: 'Monthly sessions & attendance',
        icon: Icons.insights_outlined,
        child: Text(
          'No ARAL sessions recorded yet this school year.',
          style: theme.textTheme.bodyMedium?.copyWith(color: colors.onSurfaceVariant),
        ),
      );
    }
    final months = sessions.xLabels;
    final sessValues = sessions.series.isEmpty ? const <num?>[] : sessions.series.first.values;
    final attValues = attendance.series.isEmpty ? const <num?>[] : attendance.series.first.values;
    final maxSess = sessValues.whereType<num>().fold<double>(0, (a, b) => b > a ? b.toDouble() : a);
    // Show the most recent 6 months so the card stays compact and scannable.
    final start = months.length > 6 ? months.length - 6 : 0;

    return BentoCard(
      eyebrow: 'ARAL activity',
      title: 'Monthly sessions & attendance',
      icon: Icons.insights_outlined,
      trailing: StatusChip('${months.length} ${months.length == 1 ? 'month' : 'months'}', tone: StatusTone.neutral),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var i = start; i < months.length; i++) ...[
            if (i > start) const SizedBox(height: 10),
            _MonthActivityRow(
              month: formatYearMonthLabel(months[i], includeYear: true),
              sessions: (i < sessValues.length ? sessValues[i] : null)?.toInt() ?? 0,
              maxSessions: maxSess,
              attendancePct: (i < attValues.length ? attValues[i] : null)?.toDouble(),
            ),
          ],
        ],
      ),
    );
  }
}

class _MonthActivityRow extends StatelessWidget {
  final String month;
  final int sessions;
  final double maxSessions;
  final double? attendancePct;

  const _MonthActivityRow({
    required this.month,
    required this.sessions,
    required this.maxSessions,
    required this.attendancePct,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final share = maxSessions <= 0 ? 0.0 : (sessions / maxSessions).clamp(0.0, 1.0);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            SizedBox(width: 72, child: Text(month, style: theme.textTheme.labelMedium)),
            Expanded(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: LinearProgressIndicator(
                  value: share,
                  minHeight: 8,
                  color: colors.primary,
                  backgroundColor: colors.surfaceContainerHighest,
                ),
              ),
            ),
            const SizedBox(width: 10),
            Text('$sessions', style: theme.textTheme.labelLarge),
            const SizedBox(width: 8),
            SizedBox(
              width: 52,
              child: Text(
                attendancePct == null ? '—' : '${attendancePct!.toStringAsFixed(0)}%',
                textAlign: TextAlign.right,
                style: theme.textTheme.labelMedium?.copyWith(
                  color: attendancePct != null && attendancePct! >= 80 ? colors.tertiary : colors.onSurfaceVariant,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

/// High-contrast urgent callout strip inside the Dashboard (e.g. overdue rounds
/// or "No improvement" alerts), using inverseSurface for clear visual contrast
/// in both light and dark modes.
class AlertCalloutStrip extends StatelessWidget {
  final String title;
  final String detail;
  final IconData icon;
  final bool critical;
  final String? actionLabel;
  final VoidCallback? onAction;

  const AlertCalloutStrip({
    super.key,
    required this.title,
    required this.detail,
    this.icon = Icons.priority_high_rounded,
    this.critical = true,
    this.actionLabel,
    this.onAction,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      decoration: BoxDecoration(
        color: colors.inverseSurface,
        borderRadius: BorderRadius.circular(BasaRadius.medium),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          IconBadge(
            icon,
            size: 32,
            background: critical ? colors.error : colors.secondary,
            foreground: critical ? colors.onError : colors.onSecondary,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  title,
                  style: theme.textTheme.titleSmall?.copyWith(
                    color: colors.onInverseSurface,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  detail,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colors.onInverseSurface.withValues(alpha: 0.82),
                  ),
                ),
              ],
            ),
          ),
          if (onAction != null && actionLabel != null) ...[
            const SizedBox(width: 10),
            TextButton.icon(
              onPressed: onAction,
              icon: Icon(Icons.arrow_forward_rounded, size: 16, color: colors.onInverseSurface),
              label: Text(
                actionLabel!,
                style: theme.textTheme.labelMedium?.copyWith(
                  color: colors.onInverseSurface,
                  fontWeight: FontWeight.w700,
                ),
              ),
              style: TextButton.styleFrom(
                backgroundColor: colors.onInverseSurface.withValues(alpha: 0.14),
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Severity-coded reminder row with optional expandable learner list (with
/// no-improvement reasons) or section progress details, plus an optional action.
class ExpandableReminderTile extends StatefulWidget {
  final String badge;
  final StatusTone tone;
  final IconData icon;
  final String message;
  final List<ReminderLearner> learners;
  final List<Widget> extraDetails;
  final String? actionLabel;
  final VoidCallback? onAction;

  const ExpandableReminderTile({
    super.key,
    required this.badge,
    required this.tone,
    required this.icon,
    required this.message,
    this.learners = const [],
    this.extraDetails = const [],
    this.actionLabel,
    this.onAction,
  });

  @override
  State<ExpandableReminderTile> createState() => _ExpandableReminderTileState();
}

class _ExpandableReminderTileState extends State<ExpandableReminderTile> {
  bool _expanded = false;

  bool get _hasDetails => widget.learners.isNotEmpty || widget.extraDetails.isNotEmpty;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final (iconBg, iconFg) = switch (widget.tone) {
      StatusTone.bad => (colors.errorContainer, colors.onErrorContainer),
      StatusTone.warn => (colors.secondaryContainer, colors.onSecondaryContainer),
      StatusTone.good => (colors.tertiaryContainer, colors.onTertiaryContainer),
      StatusTone.neutral => (colors.surfaceContainerHigh, colors.onSurfaceVariant),
    };
    return Container(
      decoration: BoxDecoration(
        color: colors.surfaceContainerLow,
        borderRadius: BorderRadius.circular(BasaRadius.medium),
        border: Border.all(
          color: widget.tone == StatusTone.bad
              ? colors.error.withValues(alpha: 0.35)
              : colors.outlineVariant.withValues(alpha: 0.55),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          InkWell(
            borderRadius: BorderRadius.circular(BasaRadius.medium),
            onTap: _hasDetails ? () => setState(() => _expanded = !_expanded) : widget.onAction,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 10, 10, 10),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  IconBadge(widget.icon, size: 30, background: iconBg, foreground: iconFg),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Wrap(
                          spacing: 6,
                          runSpacing: 4,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            StatusChip(widget.badge, tone: widget.tone, shrink: true),
                            if (widget.learners.isNotEmpty)
                              Text(
                                '${widget.learners.length} ${widget.learners.length == 1 ? 'learner' : 'learners'}',
                                style: theme.textTheme.labelSmall?.copyWith(color: colors.onSurfaceVariant),
                              ),
                          ],
                        ),
                        const SizedBox(height: 5),
                        Text(widget.message, style: theme.textTheme.bodyMedium),
                        if (widget.onAction != null && widget.actionLabel != null)
                          Padding(
                            padding: const EdgeInsets.only(top: 4),
                            child: TextButton.icon(
                              onPressed: widget.onAction,
                              icon: const Icon(Icons.open_in_new_rounded, size: 15),
                              label: Text(widget.actionLabel!),
                              style: TextButton.styleFrom(
                                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                                minimumSize: const Size(0, 30),
                                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                  if (_hasDetails)
                    Icon(
                      _expanded ? Icons.expand_less : Icons.expand_more,
                      size: 20,
                      color: colors.onSurfaceVariant,
                    ),
                ],
              ),
            ),
          ),
          if (_expanded && _hasDetails)
            Padding(
              padding: const EdgeInsets.fromLTRB(52, 0, 12, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (widget.learners.isNotEmpty)
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        for (final l in widget.learners)
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                            decoration: BoxDecoration(
                              color: colors.surfaceContainerLowest,
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(color: colors.outlineVariant.withValues(alpha: 0.6)),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  l.lrn.isEmpty ? l.name : '${l.name} · ${l.lrn}',
                                  style: theme.textTheme.labelSmall?.copyWith(fontWeight: FontWeight.w700),
                                ),
                                if (l.reasons.isNotEmpty)
                                  Padding(
                                    padding: const EdgeInsets.only(top: 2),
                                    child: Text(
                                      l.reasons.join(' · '),
                                      style: theme.textTheme.labelSmall?.copyWith(color: colors.onSurfaceVariant),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                      ],
                    ),
                  for (final d in widget.extraDetails) ...[
                    if (widget.learners.isNotEmpty) const SizedBox(height: 8),
                    d,
                  ],
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// A compact pill suitable for high-contrast hero surfaces as well as neutral cards.
class HeroStatPill extends StatelessWidget {
  final String label;
  final BentoSurface surface;
  final IconData? icon;
  const HeroStatPill(this.label, {super.key, this.surface = BentoSurface.hero, this.icon});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final (bg, fg) = switch (surface) {
      BentoSurface.hero => (colors.onPrimary.withValues(alpha: 0.16), colors.onPrimary),
      BentoSurface.callout => (colors.onInverseSurface.withValues(alpha: 0.14), colors.onInverseSurface),
      _ => (colors.surfaceContainerHigh, colors.onSurfaceVariant),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(BasaRadius.small)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[Icon(icon, size: 13, color: fg), const SizedBox(width: 4)],
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.labelSmall?.copyWith(color: fg, fontWeight: FontWeight.w700),
            ),
          ),
        ],
      ),
    );
  }
}

/// Progress bar with a subtle target tick at [target] (e.g. 0.85).
class TargetProgressBar extends StatelessWidget {
  final double value;
  final double target;
  final bool reached;
  const TargetProgressBar({super.key, required this.value, required this.target, required this.reached});

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final clamped = value.clamp(0.0, 1.0);
    final tick = target.clamp(0.0, 1.0);
    return SizedBox(
      height: 14,
      child: Stack(
        alignment: Alignment.centerLeft,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(5),
            child: LinearProgressIndicator(
              value: clamped,
              minHeight: 8,
              color: reached ? colors.tertiary : colors.primary,
              backgroundColor: colors.surfaceContainerHighest,
            ),
          ),
          if (tick > 0 && tick < 1)
            Align(
              alignment: Alignment(tick * 2 - 1, 0),
              child: Container(
                width: 2,
                height: 14,
                decoration: BoxDecoration(
                  color: colors.onSurface.withValues(alpha: 0.65),
                  borderRadius: BorderRadius.circular(1),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

(Color bg, Color fg, Color muted, Color? border) _surfaceColors(ColorScheme c, BentoSurface s) => switch (s) {
  BentoSurface.neutral => (
    c.surfaceContainerLowest,
    c.onSurface,
    c.onSurfaceVariant,
    c.outlineVariant.withValues(alpha: 0.75),
  ),
  BentoSurface.hero => (c.primary, c.onPrimary, c.onPrimary.withValues(alpha: 0.8), null),
  BentoSurface.callout => (c.inverseSurface, c.onInverseSurface, c.onInverseSurface.withValues(alpha: 0.78), null),
  BentoSurface.subtle => (
    c.surfaceContainerLow,
    c.onSurface,
    c.onSurfaceVariant,
    c.outlineVariant.withValues(alpha: 0.55),
  ),
};

/// Semantic colour mapping for reading assessment series (CRLA profiles,
/// Phil-IRI Form 2b bands, and ARAL progress). Always maps positive/ready
/// levels to green (`tertiary`), near-ready/independent to blue/teal,
/// developing/instructional to amber/gold, and struggling/frustration/down to
/// orange/red (`error`), with strong contrast in both light and dark modes.
Color seriesColorFor(
  ColorScheme c,
  String seriesName, {
  int fallbackIndex = 0,
  bool progressColors = false,
}) {
  final n = seriesName.trim().toLowerCase();
  if (progressColors) {
    return switch (n) {
      'up' => c.tertiary,
      'same' => c.secondary,
      'down' => c.error,
      _ => c.primary,
    };
  }
  // 1. Best / Positive → Green (tertiary)
  if (n.contains('grade level ready') ||
      n.contains('reading at grade level') ||
      n.contains('exited (grade level)') ||
      n.contains('exited') ||
      n == 'up' ||
      n == 'independent') {
    return c.tertiary;
  }
  // 2. Near-ready / Moderate → Cobalt Blue or Teal
  if (n.contains('transitioning') ||
      n.contains('2-ld independent') ||
      n.contains('aral (3-ld + 2-ld)') ||
      n.contains('school total') ||
      n.contains('region total')) {
    return c.primary;
  }
  if (n.contains('3-ld independent')) {
    return Color.lerp(c.tertiary, c.primary, 0.5)!;
  }
  // 3. Developing / Needs watch → Amber or High-contrast Gold-Blue
  if (n.contains('developing') || n.contains('2-ld instructional') || n == 'instructional' || n == 'same') {
    return c.secondary;
  }
  if (n.contains('3-ld instructional')) {
    return Color.lerp(c.secondary, c.onSurface, 0.28)!;
  }
  // 4. Struggling / Urgent → Orange to Red (error)
  if (n.contains('high emerging') || n.contains('2-ld frustration') || n == 'struggling') {
    return Color.lerp(c.secondary, c.error, 0.55)!;
  }
  if (n.contains('low emerging') || n.contains('3-ld frustration') || n.contains('frustration') || n.contains('non-reader') || n == 'down') {
    return c.error;
  }
  if (n == 'no profile') return c.onSurfaceVariant;

  final fallback = <Color>[
    c.primary,
    c.tertiary,
    c.secondary,
    Color.lerp(c.secondary, c.error, 0.55)!,
    c.error,
    Color.lerp(c.tertiary, c.primary, 0.5)!,
  ];
  return fallback[fallbackIndex % fallback.length];
}

/// Distinct categorical colour for tutor / school time-series lines and stacked
/// columns, derived from [ColorScheme] so it stays accessible in both light and
/// dark modes and never collides with `School total` / `Region total` (`onSurface`).
Color tutorSeriesColor(ColorScheme c, int index) {
  final isDark = c.brightness == Brightness.dark;
  final palette = <Color>[
    c.primary,
    c.tertiary,
    c.secondary,
    isDark ? const Color(0xFFB388FF) : const Color(0xFF6D28D9), // Violet
    Color.lerp(c.tertiary, c.primary, 0.48)!, // Teal
    Color.lerp(c.secondary, c.error, 0.55)!, // Coral Orange
    isDark ? const Color(0xFFF48FB1) : const Color(0xFFBE185D), // Rose
    isDark ? const Color(0xFF8C9EFF) : const Color(0xFF3730A3), // Indigo
  ];
  return palette[index % palette.length];
}

/// Whether [seriesName] is a synthetic aggregate series (`School total` or `Region total`).
bool isAggregateSeriesName(String seriesName) {
  final n = seriesName.trim().toLowerCase();
  return n == 'school total' || n == 'region total';
}

const List<String> _bentoShortMonths = [
  'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
  'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
];

/// Formats `YYYY-MM` (`"2026-08"`) as `"Aug"` (or `"Aug 2026"` when [includeYear] is true).
String formatYearMonthLabel(String raw, {bool includeYear = false}) {
  final m = RegExp(r'^(\d{4})-(0[1-9]|1[0-2])$').firstMatch(raw.trim());
  if (m == null) return raw;
  final year = m.group(1)!;
  final monthIdx = int.parse(m.group(2)!) - 1;
  final shortName = _bentoShortMonths[monthIdx];
  return includeYear ? '$shortName $year' : shortName;
}

/// Formats a span of `YYYY-MM` labels as `"Aug–Nov 2026"` (or `"Aug 2026 – Feb 2027"`).
String formatMonthSpanLabel(List<String> ymLabels) {
  if (ymLabels.isEmpty) return '';
  if (ymLabels.length == 1) return formatYearMonthLabel(ymLabels.first, includeYear: true);
  final first = ymLabels.first.trim();
  final last = ymLabels.last.trim();
  final m1 = RegExp(r'^(\d{4})-(0[1-9]|1[0-2])$').firstMatch(first);
  final m2 = RegExp(r'^(\d{4})-(0[1-9]|1[0-2])$').firstMatch(last);
  if (m1 == null || m2 == null) return '$first – $last';
  final y1 = m1.group(1)!;
  final y2 = m2.group(1)!;
  final s1 = _bentoShortMonths[int.parse(m1.group(2)!) - 1];
  final s2 = _bentoShortMonths[int.parse(m2.group(2)!) - 1];
  return y1 == y2 ? '$s1–$s2 $y1' : '$s1 $y1 – $s2 $y2';
}

List<Color> _seriesPalette(ColorScheme c, List<TrendSeries> series, {required bool progressColors}) => [
  for (var i = 0; i < series.length; i++)
    seriesColorFor(c, series[i].name, fallbackIndex: i, progressColors: progressColors),
];

String _latestLegendValue(num? v, double total, {required bool valuesArePercent}) {
  if (v == null) return '';
  if (valuesArePercent) return '${v.round()}%';
  if (total <= 0) return '${v.round()}';
  final pct = (v.toDouble() * 100 / total).round();
  return '${v.round()} ($pct%)';
}

String _fmtNum(num v) => v == v.roundToDouble() ? v.round().toString() : v.toStringAsFixed(1);
