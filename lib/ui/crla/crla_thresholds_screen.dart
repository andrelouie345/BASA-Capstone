// lib/ui/crla/crla_thresholds_screen.dart
// CRLA thresholds (docs/handoff/screens/crla.md): visual rules & band
// inspector showing the cut-offs in force for the user's school (or region
// defaults for a superadmin) with plain-language labels, a live 0%-100%
// fluency band scale bar, and source badges. Changing them is admin-only:
// the admin build passes a [CrlaThresholdsEditor] (lib/ui/admin/).
import 'package:flutter/material.dart';

import '../../core/models/region.dart';
import '../../core/models/school.dart';
import '../../viewmodels/app_viewmodels.dart';
import '../../viewmodels/crla_threshold_viewmodel.dart';
import '../common/screen_kit.dart';
import '../theme/basa_theme.dart';

/// The admin build's threshold changes. Returns true when something changed.
abstract class CrlaThresholdsEditor {
  const CrlaThresholdsEditor();
  bool canEdit(BuildContext context);
  Future<bool> edit(BuildContext context, int? schoolId, CrlaThresholdLayers layers);
  Future<bool> reset(BuildContext context, int schoolId);
}

/// Logical rule group for displaying and filtering CRLA thresholds.
enum CrlaThresholdGroup {
  part1Standard('Part 1 · MT & Filipino'),
  part1English('Part 1 · English'),
  part2Fluency('Part 2 · Percentage Bands'),
  part2Comprehension('Part 2 · Comprehension');

  final String label;
  const CrlaThresholdGroup(this.label);
}

/// Plain-language metadata for one CRLA threshold key.
class CrlaThresholdMeta {
  final String key;
  final CrlaThresholdGroup group;
  final String title;
  final String description;
  final String valuePrefix;
  final String valueSuffix;
  final bool isPercent;
  final bool isBool;
  final int min;
  final int max;
  final String? sheetGroup;

  const CrlaThresholdMeta({
    required this.key,
    required this.group,
    required this.title,
    required this.description,
    this.valuePrefix = '',
    this.valueSuffix = '',
    this.isPercent = false,
    this.isBool = false,
    this.min = 0,
    this.max = 100,
    this.sheetGroup,
  });

  String formatValue(Object? raw) {
    if (isBool) return raw == true ? 'Yes' : 'No';
    return '$valuePrefix$raw$valueSuffix';
  }
}

/// Metadata for the 4 comprehension sheets in [CrlaThresholds].
const crlaComprehensionSheetTitles = <String, ({String title, int maxQuestions})>{
  'g1': (title: 'Grade 1 (All Tests)', maxQuestions: 5),
  'g2': (title: 'Grade 2 (All Tests)', maxQuestions: 6),
  'g3_mtfil': (title: 'Grade 3 · Mother Tongue & Filipino', maxQuestions: 7),
  'g3_eng': (title: 'Grade 3 · English', maxQuestions: 6),
};

const Map<String, CrlaThresholdMeta> _knownMeta = {
  'part1_std_full_max': CrlaThresholdMeta(
    key: 'part1_std_full_max',
    group: CrlaThresholdGroup.part1Standard,
    title: 'Full Refresher (Max Score)',
    description: 'Task 1 below 7 (0–16 pts): scores at or below this need Full Refresher; above need Moderate Refresher.',
    valuePrefix: '≤ ',
    valueSuffix: ' pts',
    min: 0,
    max: 16,
  ),
  'part1_std_light_max': CrlaThresholdMeta(
    key: 'part1_std_light_max',
    group: CrlaThresholdGroup.part1Standard,
    title: 'Light Refresher (Max Score)',
    description: 'Task 1 is 7 or above (17–30 pts): scores at or below this need Light Refresher; above are Grade Ready.',
    valuePrefix: '≤ ',
    valueSuffix: ' pts',
    min: 17,
    max: 30,
  ),
  'part1_eng_full_max': CrlaThresholdMeta(
    key: 'part1_eng_full_max',
    group: CrlaThresholdGroup.part1English,
    title: 'Full Refresher (Max Score)',
    description: 'English Part 1 (0–20 pts): scores at or below this need Full Refresher.',
    valuePrefix: '≤ ',
    valueSuffix: ' pts',
    min: 0,
    max: 20,
  ),
  'part1_eng_moderate_max': CrlaThresholdMeta(
    key: 'part1_eng_moderate_max',
    group: CrlaThresholdGroup.part1English,
    title: 'Moderate Refresher (Max Score)',
    description: 'Scores above Full Refresher up to this score need Moderate Refresher.',
    valuePrefix: '≤ ',
    valueSuffix: ' pts',
    min: 0,
    max: 20,
  ),
  'part1_eng_light_max': CrlaThresholdMeta(
    key: 'part1_eng_light_max',
    group: CrlaThresholdGroup.part1English,
    title: 'Light Refresher (Max Score)',
    description: 'Scores above Moderate Refresher up to this score need Light Refresher; above are Grade Ready.',
    valuePrefix: '≤ ',
    valueSuffix: ' pts',
    min: 0,
    max: 20,
  ),
  'pct_high_emerging_max': CrlaThresholdMeta(
    key: 'pct_high_emerging_max',
    group: CrlaThresholdGroup.part2Fluency,
    title: 'High Emerging Ceiling (Max %)',
    description: 'Words read correctly at or below this percentage are always classified as High Emerging.',
    valuePrefix: '≤ ',
    valueSuffix: '%',
    isPercent: true,
    min: 0,
    max: 100,
  ),
  'pct_low_band_max': CrlaThresholdMeta(
    key: 'pct_low_band_max',
    group: CrlaThresholdGroup.part2Fluency,
    title: 'Low Fluency Band Upper Limit (Max %)',
    description: 'Upper bound of the lower fluency band checked against comprehension for High Emerging vs. Developing.',
    valuePrefix: '≤ ',
    valueSuffix: '%',
    isPercent: true,
    min: 0,
    max: 100,
  ),
  'pct_mid_band_min': CrlaThresholdMeta(
    key: 'pct_mid_band_min',
    group: CrlaThresholdGroup.part2Fluency,
    title: 'Mid Fluency Band Floor (Min %)',
    description: 'Minimum percentage where strong comprehension qualifies a learner as Transitioning.',
    valuePrefix: '≥ ',
    valueSuffix: '%',
    isPercent: true,
    min: 0,
    max: 100,
  ),
  'pct_top_band_above': CrlaThresholdMeta(
    key: 'pct_top_band_above',
    group: CrlaThresholdGroup.part2Fluency,
    title: 'Top Band Threshold (Above %)',
    description: 'Fluency strictly above this percentage can reach Reading At Grade Level with passing comprehension.',
    valuePrefix: '> ',
    valueSuffix: '%',
    isPercent: true,
    min: 0,
    max: 100,
  ),
  'pct_mid_band_below': CrlaThresholdMeta(
    key: 'pct_mid_band_below',
    group: CrlaThresholdGroup.part2Fluency,
    title: 'Mid Fluency Band Ceiling (Below %)',
    description: 'Fluency strictly below this percentage uses the mid-band comprehension check for Developing vs. Transitioning.',
    valuePrefix: '< ',
    valueSuffix: '%',
    isPercent: true,
    min: 0,
    max: 100,
  ),
};

/// Plain-language metadata for any CRLA threshold key returned by the ViewModel.
CrlaThresholdMeta crlaThresholdMetaFor(String key) {
  final direct = _knownMeta[key];
  if (direct != null) return direct;

  for (final entry in crlaComprehensionSheetTitles.entries) {
    final prefix = entry.key;
    final maxQ = entry.value.maxQuestions;
    if (key == '${prefix}_h') {
      return CrlaThresholdMeta(
        key: key,
        group: CrlaThresholdGroup.part2Comprehension,
        sheetGroup: prefix,
        title: 'High Emerging Max Correct',
        description: 'In the low fluency band, comprehension at or below this score stays High Emerging (max $maxQ).',
        valuePrefix: '≤ ',
        valueSuffix: '/$maxQ',
        min: 0,
        max: maxQ,
      );
    }
    if (key == '${prefix}_d2') {
      return CrlaThresholdMeta(
        key: key,
        group: CrlaThresholdGroup.part2Comprehension,
        sheetGroup: prefix,
        title: 'Developing Max Correct',
        description: 'In the mid fluency band, comprehension at or below this score stays Developing (max $maxQ).',
        valuePrefix: '≤ ',
        valueSuffix: '/$maxQ',
        min: 0,
        max: maxQ,
      );
    }
    if (key == '${prefix}_g') {
      return CrlaThresholdMeta(
        key: key,
        group: CrlaThresholdGroup.part2Comprehension,
        sheetGroup: prefix,
        title: 'Grade-Level Min Correct',
        description: 'Above the top fluency %, comprehension at or above this score reaches Reading At Grade Level (max $maxQ).',
        valuePrefix: '≥ ',
        valueSuffix: '/$maxQ',
        min: 0,
        max: maxQ,
      );
    }
    if (key == '${prefix}_moderate_is_low_emerging') {
      return CrlaThresholdMeta(
        key: key,
        group: CrlaThresholdGroup.part2Comprehension,
        sheetGroup: prefix,
        title: 'Moderate Refresher = Low Emerging',
        description: 'When enabled, a Part 1 Moderate Refresher is classified directly as Low Emerging Reader.',
        isBool: true,
      );
    }
  }

  return CrlaThresholdMeta(
    key: key,
    group: CrlaThresholdGroup.part2Comprehension,
    title: thresholdLabel(key),
    description: 'CRLA scoring cut-off rule.',
  );
}

enum _ThresholdFilter {
  all('All'),
  part1Std('Part 1 · MT/Fil'),
  part1Eng('Part 1 · English'),
  part2Pct('Part 2 · % Bands'),
  part2Comp('Part 2 · Comprehension'),
  customized('Customized only');

  final String label;
  const _ThresholdFilter(this.label);
}

class CrlaThresholdsScreen extends StatefulWidget {
  final CrlaThresholdsEditor? editor;

  /// Optional test hook for providing [CrlaThresholdLayers] without a live server.
  final Future<CrlaThresholdLayers> Function(AppViewModels vms, int? schoolId)? loadLayers;

  const CrlaThresholdsScreen({super.key, this.editor, this.loadLayers});

  @override
  State<CrlaThresholdsScreen> createState() => _CrlaThresholdsScreenState();
}

class _CrlaThresholdsScreenState extends State<CrlaThresholdsScreen> {
  int _reload = 0;
  _ThresholdFilter _filter = _ThresholdFilter.all;

  Future<void> _after(Future<bool> change) async {
    if (await change && mounted) setState(() => _reload++);
  }

  @override
  Widget build(BuildContext context) {
    final schoolId = vmsOf(context).auth.currentUser?.schoolId;
    final editor = widget.editor;
    final canEdit = editor != null && editor.canEdit(context);

    return Scaffold(
      appBar: AppBar(
        title: const Text('CRLA thresholds'),
        actions: [
          IconButton(
            tooltip: 'Refresh thresholds',
            icon: const Icon(Icons.refresh_rounded),
            onPressed: () => setState(() => _reload++),
          ),
        ],
      ),
      body: LoadView<_ThresholdsViewData>(
        where: 'CrlaThresholds',
        reloadKey: _reload,
        loadingLabel: 'Loading CRLA thresholds…',
        load: (vms) async {
          final layers = widget.loadLayers != null
              ? await widget.loadLayers!(vms, schoolId)
              : await vms.crlaThresholds.thresholdLayers(schoolId);
          School? school;
          if (schoolId != null) {
            try {
              school = (await vms.school.localSchools()).where((s) => s.id == schoolId).firstOrNull;
            } catch (_) {}
          }
          return _ThresholdsViewData(layers: layers, school: school);
        },
        builder: (context, data, _) {
          final layers = data.layers;
          final effective = layers.effective.toMap();
          final schoolOverrides = layers.school?.settings ?? const <String, Object?>{};
          final regionOverrides = layers.region?.settings ?? const <String, Object?>{};

          String sourceOf(String key) {
            if (schoolOverrides.containsKey(key)) return 'school';
            if (regionOverrides.containsKey(key)) return 'region';
            return 'default';
          }

          final customizedKeys = [
            for (final k in effective.keys)
              if (schoolId != null ? schoolOverrides.containsKey(k) : regionOverrides.containsKey(k)) k,
          ];
          final activeFilter = (_filter == _ThresholdFilter.customized && customizedKeys.isEmpty)
              ? _ThresholdFilter.all
              : _filter;

          final showPart1Std = activeFilter == _ThresholdFilter.all ||
              activeFilter == _ThresholdFilter.part1Std ||
              activeFilter == _ThresholdFilter.customized;
          final showPart1Eng = activeFilter == _ThresholdFilter.all ||
              activeFilter == _ThresholdFilter.part1Eng ||
              activeFilter == _ThresholdFilter.customized;
          final showPart2Pct = activeFilter == _ThresholdFilter.all ||
              activeFilter == _ThresholdFilter.part2Pct ||
              activeFilter == _ThresholdFilter.customized;
          final showPart2Comp = activeFilter == _ThresholdFilter.all ||
              activeFilter == _ThresholdFilter.part2Comp ||
              activeFilter == _ThresholdFilter.customized;

          List<CrlaThresholdMeta> rulesFor(CrlaThresholdGroup group) => [
            for (final k in effective.keys)
              if (crlaThresholdMetaFor(k).group == group &&
                  (activeFilter != _ThresholdFilter.customized || customizedKeys.contains(k)))
                crlaThresholdMetaFor(k),
          ];

          final stdRules = showPart1Std ? rulesFor(CrlaThresholdGroup.part1Standard) : const <CrlaThresholdMeta>[];
          final engRules = showPart1Eng ? rulesFor(CrlaThresholdGroup.part1English) : const <CrlaThresholdMeta>[];
          final pctRules = showPart2Pct ? rulesFor(CrlaThresholdGroup.part2Fluency) : const <CrlaThresholdMeta>[];
          final compRules =
              showPart2Comp ? rulesFor(CrlaThresholdGroup.part2Comprehension) : const <CrlaThresholdMeta>[];

          final eyebrow = _buildEyebrow(schoolId, data.school);
          final statusText = schoolId == null
              ? (regionOverrides.isEmpty
                  ? 'Region-wide · Built-in defaults'
                  : 'Region-wide · ${regionOverrides.length} customized')
              : (schoolOverrides.isEmpty
                  ? 'In force at your school · Using region defaults'
                  : 'In force at your school · ${schoolOverrides.length} customized');
          final hasSchoolCustom = schoolId != null && schoolOverrides.isNotEmpty;

          return PageBody(
            maxWidth: 1180,
            children: [
              _ThresholdsHeaderCard(
                eyebrow: eyebrow,
                title: 'CRLA thresholds',
                statusText: statusText,
                hasCustom: customizedKeys.isNotEmpty,
                isSchoolScoped: schoolId != null,
                canEdit: canEdit,
                onEdit: canEdit ? () => _after(editor.edit(context, schoolId, layers)) : null,
                onReset: (canEdit && hasSchoolCustom) ? () => _after(editor.reset(context, schoolId)) : null,
              ),
              _FilterChipRow(
                totalCount: effective.length,
                customizedCount: customizedKeys.length,
                activeFilter: activeFilter,
                onSelected: (f) => setState(() => _filter = f),
              ),
              LayoutBuilder(
                builder: (context, c) {
                  final wide = c.maxWidth >= 860;
                  final showStdCard = stdRules.isNotEmpty;
                  final showEngCard = engRules.isNotEmpty;
                  if (!showStdCard && !showEngCard) return const SizedBox.shrink();

                  final stdCard = showStdCard
                      ? _RuleGroupCard(
                          eyebrow: 'PART 1 · MOTHER TONGUE & FILIPINO',
                          title: 'Standard Part 1 Cut-offs',
                          subtitle: 'Scored out of 30 pts (Task 1 + Task 2)',
                          icon: Icons.record_voice_over_outlined,
                          rules: stdRules,
                          effective: effective,
                          sourceOf: sourceOf,
                        )
                      : null;

                  final engCard = showEngCard
                      ? _RuleGroupCard(
                          eyebrow: 'PART 1 · ENGLISH',
                          title: 'English Part 1 Cut-offs',
                          subtitle: 'Scored out of 20 pts (Task 1 + Task 2)',
                          icon: Icons.translate_rounded,
                          rules: engRules,
                          effective: effective,
                          sourceOf: sourceOf,
                        )
                      : null;

                  if (wide && stdCard != null && engCard != null) {
                    return IntrinsicHeight(
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Expanded(child: stdCard),
                          const SizedBox(width: 14),
                          Expanded(child: engCard),
                        ],
                      ),
                    );
                  }

                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      ?stdCard,
                      if (stdCard != null && engCard != null) const SizedBox(height: 14),
                      ?engCard,
                    ],
                  );
                },
              ),
              if (pctRules.isNotEmpty)
                _PercentageBandsCard(
                  rules: pctRules,
                  effective: effective,
                  sourceOf: sourceOf,
                ),
              if (compRules.isNotEmpty)
                _ComprehensionSheetsCard(
                  rules: compRules,
                  effective: effective,
                  sourceOf: sourceOf,
                ),
            ],
          );
        },
      ),
    );
  }

  String _buildEyebrow(int? schoolId, School? school) {
    if (schoolId == null) return 'REGIONAL DEFAULTS';
    if (school == null) return 'SCHOOL THRESHOLDS';
    final region = school.regionId == null ? null : Region.byId(school.regionId!);
    final parts = <String>[
      if (region != null) region.code,
      if (school.division != null && school.division!.trim().isNotEmpty) school.division!.trim(),
      school.schoolName,
    ];
    return parts.join(' › ').toUpperCase();
  }
}

class _ThresholdsViewData {
  final CrlaThresholdLayers layers;
  final School? school;

  const _ThresholdsViewData({required this.layers, required this.school});
}

class _ThresholdsHeaderCard extends StatelessWidget {
  final String eyebrow;
  final String title;
  final String statusText;
  final bool hasCustom;
  final bool isSchoolScoped;
  final bool canEdit;
  final VoidCallback? onEdit;
  final VoidCallback? onReset;

  const _ThresholdsHeaderCard({
    required this.eyebrow,
    required this.title,
    required this.statusText,
    required this.hasCustom,
    required this.isSchoolScoped,
    required this.canEdit,
    required this.onEdit,
    required this.onReset,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
      decoration: BoxDecoration(
        color: colors.surfaceContainerLow,
        borderRadius: BorderRadius.circular(BasaRadius.large),
        border: Border.all(color: colors.outlineVariant.withValues(alpha: 0.75)),
      ),
      child: LayoutBuilder(
        builder: (context, c) {
          final stackActions = c.maxWidth < 740;
          final identity = Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              IconBadge(isSchoolScoped ? Icons.tune_rounded : Icons.map_outlined, size: 42),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      eyebrow,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: colors.primary,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.7,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      title,
                      style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800),
                    ),
                    const SizedBox(height: 6),
                    StatusChip(
                      statusText,
                      tone: hasCustom ? StatusTone.good : StatusTone.neutral,
                      icon: hasCustom ? Icons.check_circle_outline : Icons.info_outline,
                      shrink: true,
                    ),
                  ],
                ),
              ),
            ],
          );

          final actions = !canEdit
              ? null
              : Wrap(
                  spacing: 10,
                  runSpacing: 8,
                  alignment: WrapAlignment.end,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    if (onReset != null)
                      OutlinedButton.icon(
                        onPressed: onReset,
                        icon: const Icon(Icons.restart_alt_rounded, size: 18),
                        label: const Text('Use region defaults'),
                      ),
                    FilledButton.icon(
                      onPressed: onEdit,
                      icon: const Icon(Icons.edit_outlined, size: 18),
                      label: const Text('Edit thresholds'),
                    ),
                  ],
                );

          if (actions == null) return identity;
          if (stackActions) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [identity, const SizedBox(height: 14), actions],
            );
          }

          return Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(child: identity),
              const SizedBox(width: 16),
              actions,
            ],
          );
        },
      ),
    );
  }
}

class _FilterChipRow extends StatelessWidget {
  final int totalCount;
  final int customizedCount;
  final _ThresholdFilter activeFilter;
  final ValueChanged<_ThresholdFilter> onSelected;

  const _FilterChipRow({
    required this.totalCount,
    required this.customizedCount,
    required this.activeFilter,
    required this.onSelected,
  });

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final f in _ThresholdFilter.values)
          if (f != _ThresholdFilter.customized || customizedCount > 0)
            ChoiceChip(
              label: Text(
                switch (f) {
                  _ThresholdFilter.all => '${f.label} ($totalCount)',
                  _ThresholdFilter.customized => '${f.label} ($customizedCount)',
                  _ => f.label,
                },
              ),
              selected: activeFilter == f,
              visualDensity: VisualDensity.compact,
              onSelected: (_) => onSelected(f),
            ),
      ],
    );
  }
}

class _RuleGroupCard extends StatelessWidget {
  final String eyebrow;
  final String title;
  final String subtitle;
  final IconData icon;
  final List<CrlaThresholdMeta> rules;
  final Map<String, Object?> effective;
  final String Function(String key) sourceOf;

  const _RuleGroupCard({
    required this.eyebrow,
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.rules,
    required this.effective,
    required this.sourceOf,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return Container(
      decoration: BoxDecoration(
        color: colors.surfaceContainerLowest,
        borderRadius: BorderRadius.circular(BasaRadius.large),
        border: Border.all(color: colors.outlineVariant.withValues(alpha: 0.75)),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            color: colors.surfaceContainerLow,
            padding: const EdgeInsets.fromLTRB(18, 14, 18, 12),
            child: Row(
              children: [
                IconBadge(icon, size: 34),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        eyebrow,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: colors.primary,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0.7,
                        ),
                      ),
                      Text(title, style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
                      Text(
                        subtitle,
                        style: theme.textTheme.bodySmall?.copyWith(color: colors.onSurfaceVariant),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          Divider(height: 1, color: colors.outlineVariant.withValues(alpha: 0.65)),
          for (var i = 0; i < rules.length; i++) ...[
            if (i > 0) Divider(height: 1, color: colors.outlineVariant.withValues(alpha: 0.4)),
            _ThresholdRuleRow(
              meta: rules[i],
              value: effective[rules[i].key],
              source: sourceOf(rules[i].key),
            ),
          ],
        ],
      ),
    );
  }
}

class _PercentageBandsCard extends StatelessWidget {
  final List<CrlaThresholdMeta> rules;
  final Map<String, Object?> effective;
  final String Function(String key) sourceOf;

  const _PercentageBandsCard({
    required this.rules,
    required this.effective,
    required this.sourceOf,
  });

  int _intVal(String key, int fallback) => (effective[key] as num?)?.toInt() ?? fallback;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    final highMax = _intVal('pct_high_emerging_max', 25).clamp(0, 100);
    final lowMax = _intVal('pct_low_band_max', 50).clamp(highMax, 100);
    final midMin = _intVal('pct_mid_band_min', 51).clamp(lowMax, 100);
    final topAbove = _intVal('pct_top_band_above', 75).clamp(midMin, 100);
    final midBelow = _intVal('pct_mid_band_below', 76).clamp(topAbove, 100);

    final segs = <_BandSegment>[
      if (highMax > 0)
        _BandSegment(
          label: 'High Emerging',
          range: '0–$highMax%',
          span: highMax,
          color: colors.error,
          description: '0–$highMax% always scores High Emerging',
        ),
      if (lowMax > highMax)
        _BandSegment(
          label: 'Low Band',
          range: '${highMax + 1}–$lowMax%',
          span: lowMax - highMax,
          color: Color.lerp(colors.secondary, colors.error, 0.55)!,
          description: '${highMax + 1}–$lowMax%: High Emerging or Developing',
        ),
      if (midMin > lowMax + 1)
        _BandSegment(
          label: 'Gap',
          range: '${lowMax + 1}–${midMin - 1}%',
          span: midMin - lowMax - 1,
          color: colors.surfaceContainerHighest,
          description: '${lowMax + 1}–${midMin - 1}%: transition gap (no profile unless low/high band applies)',
        ),
      if (topAbove > lowMax)
        _BandSegment(
          label: 'Mid Band',
          range: '$midMin–$topAbove%',
          span: topAbove - (midMin > lowMax + 1 ? midMin - 1 : lowMax),
          color: colors.secondary,
          description: '$midMin–${midBelow - 1}%: Developing or Transitioning',
        ),
      if (100 - topAbove > 0)
        _BandSegment(
          label: 'Top Band',
          range: '${topAbove + 1}–100%',
          span: 100 - topAbove,
          color: colors.tertiary,
          description: '${topAbove + 1}–100%: Transitioning or Reading At Grade Level',
        ),
    ];

    return Container(
      decoration: BoxDecoration(
        color: colors.surfaceContainerLowest,
        borderRadius: BorderRadius.circular(BasaRadius.large),
        border: Border.all(color: colors.outlineVariant.withValues(alpha: 0.75)),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            color: colors.surfaceContainerLow,
            padding: const EdgeInsets.fromLTRB(18, 14, 18, 12),
            child: Row(
              children: [
                const IconBadge(Icons.percent_rounded, size: 34),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'PART 2 · ORAL READING FLUENCY',
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: colors.primary,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0.7,
                        ),
                      ),
                      Text(
                        'Part 2 · Percentage Score Bands',
                        style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
                      ),
                      Text(
                        'Share of words read correctly (0%–100%), paired with comprehension cut-offs below.',
                        style: theme.textTheme.bodySmall?.copyWith(color: colors.onSurfaceVariant),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          Divider(height: 1, color: colors.outlineVariant.withValues(alpha: 0.65)),
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 16, 18, 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'LIVE 0%–100% FLUENCY BAND SCALE',
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: colors.onSurfaceVariant,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.6,
                  ),
                ),
                const SizedBox(height: 10),
                ClipRRect(
                  borderRadius: BorderRadius.circular(10),
                  child: SizedBox(
                    height: 30,
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        for (var i = 0; i < segs.length; i++) ...[
                          if (i > 0) SizedBox(width: 2, child: ColoredBox(color: colors.surfaceContainerLowest)),
                          Expanded(
                            flex: segs[i].span.clamp(1, 100),
                            child: Tooltip(
                              message: segs[i].description,
                              child: ColoredBox(
                                color: segs[i].color,
                                child: Center(
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(horizontal: 4),
                                    child: Text(
                                      segs[i].range,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: theme.textTheme.labelSmall?.copyWith(
                                        color: _contrastOn(segs[i].color),
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 6),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    for (final tick in ['0%', '$highMax%', '$lowMax%', '$topAbove%', '100%'])
                      Text(tick, style: theme.textTheme.labelSmall?.copyWith(color: colors.onSurfaceVariant)),
                  ],
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 14,
                  runSpacing: 8,
                  children: [
                    for (final s in segs)
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            width: 10,
                            height: 10,
                            decoration: BoxDecoration(color: s.color, borderRadius: BorderRadius.circular(3)),
                          ),
                          const SizedBox(width: 6),
                          Text(
                            '${s.label} (${s.range})',
                            style: theme.textTheme.labelSmall?.copyWith(color: colors.onSurface),
                          ),
                        ],
                      ),
                  ],
                ),
              ],
            ),
          ),
          Divider(height: 1, color: colors.outlineVariant.withValues(alpha: 0.5)),
          for (var i = 0; i < rules.length; i++) ...[
            if (i > 0) Divider(height: 1, color: colors.outlineVariant.withValues(alpha: 0.4)),
            _ThresholdRuleRow(
              meta: rules[i],
              value: effective[rules[i].key],
              source: sourceOf(rules[i].key),
            ),
          ],
        ],
      ),
    );
  }

  Color _contrastOn(Color bg) =>
      ThemeData.estimateBrightnessForColor(bg) == Brightness.dark ? Colors.white : Colors.black87;
}

class _BandSegment {
  final String label;
  final String range;
  final int span;
  final Color color;
  final String description;

  const _BandSegment({
    required this.label,
    required this.range,
    required this.span,
    required this.color,
    required this.description,
  });
}

class _ComprehensionSheetsCard extends StatelessWidget {
  final List<CrlaThresholdMeta> rules;
  final Map<String, Object?> effective;
  final String Function(String key) sourceOf;

  const _ComprehensionSheetsCard({
    required this.rules,
    required this.effective,
    required this.sourceOf,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    final grouped = <String, List<CrlaThresholdMeta>>{};
    for (final r in rules) {
      grouped.putIfAbsent(r.sheetGroup ?? 'other', () => []).add(r);
    }
    final sheetKeys = [
      for (final k in crlaComprehensionSheetTitles.keys)
        if (grouped.containsKey(k)) k,
      if (grouped.containsKey('other')) 'other',
    ];

    return Container(
      decoration: BoxDecoration(
        color: colors.surfaceContainerLowest,
        borderRadius: BorderRadius.circular(BasaRadius.large),
        border: Border.all(color: colors.outlineVariant.withValues(alpha: 0.75)),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            color: colors.surfaceContainerLow,
            padding: const EdgeInsets.fromLTRB(18, 14, 18, 12),
            child: Row(
              children: [
                const IconBadge(Icons.quiz_outlined, size: 34),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'PART 2 · COMPREHENSION & GRADE RULES',
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: colors.primary,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0.7,
                        ),
                      ),
                      Text(
                        'Comprehension Cut-offs by Grade & Instrument',
                        style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
                      ),
                      Text(
                        'Minimum comprehension scores paired with the fluency bands above to decide reading profiles.',
                        style: theme.textTheme.bodySmall?.copyWith(color: colors.onSurfaceVariant),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          Divider(height: 1, color: colors.outlineVariant.withValues(alpha: 0.65)),
          Padding(
            padding: const EdgeInsets.all(16),
            child: LayoutBuilder(
              builder: (context, c) {
                final twoCols = c.maxWidth >= 780 && sheetKeys.length > 1;
                if (!twoCols) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (var i = 0; i < sheetKeys.length; i++) ...[
                        if (i > 0) const SizedBox(height: 12),
                        _SheetPanel(
                          sheetKey: sheetKeys[i],
                          rules: grouped[sheetKeys[i]]!,
                          effective: effective,
                          sourceOf: sourceOf,
                        ),
                      ],
                    ],
                  );
                }

                final rows = <Widget>[];
                for (var i = 0; i < sheetKeys.length; i += 2) {
                  if (i > 0) rows.add(const SizedBox(height: 12));
                  final left = _SheetPanel(
                    sheetKey: sheetKeys[i],
                    rules: grouped[sheetKeys[i]]!,
                    effective: effective,
                    sourceOf: sourceOf,
                  );
                  final right = (i + 1 < sheetKeys.length)
                      ? _SheetPanel(
                          sheetKey: sheetKeys[i + 1],
                          rules: grouped[sheetKeys[i + 1]]!,
                          effective: effective,
                          sourceOf: sourceOf,
                        )
                      : null;
                  rows.add(
                    IntrinsicHeight(
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Expanded(child: left),
                          const SizedBox(width: 12),
                          Expanded(child: right ?? const SizedBox.shrink()),
                        ],
                      ),
                    ),
                  );
                }
                return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: rows);
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _SheetPanel extends StatelessWidget {
  final String sheetKey;
  final List<CrlaThresholdMeta> rules;
  final Map<String, Object?> effective;
  final String Function(String key) sourceOf;

  const _SheetPanel({
    required this.sheetKey,
    required this.rules,
    required this.effective,
    required this.sourceOf,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final info = crlaComprehensionSheetTitles[sheetKey];
    final title = info?.title ?? 'Other rules';
    final maxLabel = info == null ? null : 'Max ${info.maxQuestions} questions';

    return Container(
      decoration: BoxDecoration(
        color: colors.surfaceContainerLow,
        borderRadius: BorderRadius.circular(BasaRadius.medium),
        border: Border.all(color: colors.outlineVariant.withValues(alpha: 0.65)),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 10),
            child: Row(
              children: [
                Expanded(
                  child: Text(title, style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
                ),
                if (maxLabel != null) StatusChip(maxLabel),
              ],
            ),
          ),
          Divider(height: 1, color: colors.outlineVariant.withValues(alpha: 0.5)),
          for (var i = 0; i < rules.length; i++) ...[
            if (i > 0) Divider(height: 1, color: colors.outlineVariant.withValues(alpha: 0.35)),
            _ThresholdRuleRow(
              meta: rules[i],
              value: effective[rules[i].key],
              source: sourceOf(rules[i].key),
              compact: true,
            ),
          ],
        ],
      ),
    );
  }
}

class _ThresholdRuleRow extends StatelessWidget {
  final CrlaThresholdMeta meta;
  final Object? value;
  final String source;
  final bool compact;

  const _ThresholdRuleRow({
    required this.meta,
    required this.value,
    required this.source,
    this.compact = false,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final isSchool = source == 'school';
    final isRegion = source == 'region';
    final formatted = meta.formatValue(value);

    final rowBg = isSchool ? colors.primary.withValues(alpha: 0.06) : Colors.transparent;
    final sourceLabel = switch (source) {
      'school' => 'School custom',
      'region' => 'Region',
      _ => 'Default',
    };

    return Container(
      color: rowBg,
      padding: EdgeInsets.symmetric(horizontal: compact ? 14 : 18, vertical: compact ? 10 : 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  meta.title,
                  style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 2),
                Text(
                  meta.description,
                  style: theme.textTheme.bodySmall?.copyWith(color: colors.onSurfaceVariant),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                formatted,
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w800,
                  color: isSchool ? colors.primary : colors.onSurface,
                ),
              ),
              const SizedBox(height: 4),
              StatusChip(
                sourceLabel,
                tone: isSchool ? StatusTone.good : (isRegion ? StatusTone.warn : StatusTone.neutral),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Shared key-to-label fallback used by Phil-IRI thresholds and generic fields.
String thresholdLabel(String key) {
  final s = key.replaceAll('_', ' ');
  return s.isEmpty ? s : s[0].toUpperCase() + s.substring(1);
}
