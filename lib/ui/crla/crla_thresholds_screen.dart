// lib/ui/crla/crla_thresholds_screen.dart
// CRLA thresholds (docs/handoff/screens/crla.md): concise, scannable 3-tab
// scoring reference showing Part 1 score bands, Part 2 fluency % ruler, and a
// compact 4-row Grade Comprehension Matrix (zero wall-of-text repetition).
// Changing rules is admin-only via [CrlaThresholdsEditor] (lib/ui/admin/).
import 'package:flutter/material.dart';

import '../../core/models/region.dart';
import '../../core/models/school.dart';
import '../../viewmodels/app_viewmodels.dart';
import '../../viewmodels/crla_threshold_viewmodel.dart';
import '../common/screen_kit.dart';
import '../theme/basa_theme.dart';

/// Shared tabs used by both the CRLA thresholds screen and its edit modal.
enum CrlaThresholdTab { part1, fluency, comprehension }

/// The admin build's threshold changes. Returns true when something changed.
abstract class CrlaThresholdsEditor {
  const CrlaThresholdsEditor();
  bool canEdit(BuildContext context);
  Future<bool> edit(
    BuildContext context,
    int? schoolId,
    CrlaThresholdLayers layers, {
    CrlaThresholdTab? initialTab,
  });
  Future<bool> reset(BuildContext context, int schoolId);
}

/// Logical rule group for displaying and editing CRLA thresholds.
enum CrlaThresholdGroup {
  part1Standard('Part 1 · MT & Filipino'),
  part1English('Part 1 · English'),
  part2Fluency('Part 2 · Fluency %'),
  part2Comprehension('Part 2 · Comprehension');

  final String label;
  const CrlaThresholdGroup(this.label);
}

/// Concise plain-language metadata for one CRLA threshold key.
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
  'g3_mtfil': (title: 'Grade 3 · MT & Filipino', maxQuestions: 7),
  'g3_eng': (title: 'Grade 3 · English', maxQuestions: 6),
};

const Map<String, CrlaThresholdMeta> _knownMeta = {
  'part1_std_full_max': CrlaThresholdMeta(
    key: 'part1_std_full_max',
    group: CrlaThresholdGroup.part1Standard,
    title: 'Full Refresher max',
    description: 'Task 1 < 7 (0–16 pts) · above = Moderate',
    valuePrefix: '≤ ',
    valueSuffix: ' pts',
    min: 0,
    max: 16,
  ),
  'part1_std_light_max': CrlaThresholdMeta(
    key: 'part1_std_light_max',
    group: CrlaThresholdGroup.part1Standard,
    title: 'Light Refresher max',
    description: 'Task 1 ≥ 7 (17–30 pts) · above = Grade Ready',
    valuePrefix: '≤ ',
    valueSuffix: ' pts',
    min: 17,
    max: 30,
  ),
  'part1_eng_full_max': CrlaThresholdMeta(
    key: 'part1_eng_full_max',
    group: CrlaThresholdGroup.part1English,
    title: 'Full Refresher max',
    description: 'English Part 1 (0–20 pts)',
    valuePrefix: '≤ ',
    valueSuffix: ' pts',
    min: 0,
    max: 20,
  ),
  'part1_eng_moderate_max': CrlaThresholdMeta(
    key: 'part1_eng_moderate_max',
    group: CrlaThresholdGroup.part1English,
    title: 'Moderate Refresher max',
    description: 'Above Full up to this score',
    valuePrefix: '≤ ',
    valueSuffix: ' pts',
    min: 0,
    max: 20,
  ),
  'part1_eng_light_max': CrlaThresholdMeta(
    key: 'part1_eng_light_max',
    group: CrlaThresholdGroup.part1English,
    title: 'Light Refresher max',
    description: 'Above Moderate · higher = Grade Ready',
    valuePrefix: '≤ ',
    valueSuffix: ' pts',
    min: 0,
    max: 20,
  ),
  'pct_high_emerging_max': CrlaThresholdMeta(
    key: 'pct_high_emerging_max',
    group: CrlaThresholdGroup.part2Fluency,
    title: 'High Emerging max',
    description: 'Always High Emerging at or below this %',
    valuePrefix: '≤ ',
    valueSuffix: '%',
    isPercent: true,
    min: 0,
    max: 100,
  ),
  'pct_low_band_max': CrlaThresholdMeta(
    key: 'pct_low_band_max',
    group: CrlaThresholdGroup.part2Fluency,
    title: 'Low band max',
    description: 'High Emerging vs. Developing band ceiling',
    valuePrefix: '≤ ',
    valueSuffix: '%',
    isPercent: true,
    min: 0,
    max: 100,
  ),
  'pct_mid_band_min': CrlaThresholdMeta(
    key: 'pct_mid_band_min',
    group: CrlaThresholdGroup.part2Fluency,
    title: 'Mid band min',
    description: 'Start of Developing vs. Transitioning band',
    valuePrefix: '≥ ',
    valueSuffix: '%',
    isPercent: true,
    min: 0,
    max: 100,
  ),
  'pct_top_band_above': CrlaThresholdMeta(
    key: 'pct_top_band_above',
    group: CrlaThresholdGroup.part2Fluency,
    title: 'Top band floor',
    description: 'Above this % can reach Grade Level',
    valuePrefix: '> ',
    valueSuffix: '%',
    isPercent: true,
    min: 0,
    max: 100,
  ),
  'pct_mid_band_below': CrlaThresholdMeta(
    key: 'pct_mid_band_below',
    group: CrlaThresholdGroup.part2Fluency,
    title: 'Mid band ceiling',
    description: 'Strictly below this % uses mid-band check',
    valuePrefix: '< ',
    valueSuffix: '%',
    isPercent: true,
    min: 0,
    max: 100,
  ),
};

/// Concise plain-language metadata for any CRLA threshold key.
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
        title: 'High Emerging max',
        description: 'Low fluency band · max $maxQ',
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
        title: 'Developing max',
        description: 'Mid fluency band · max $maxQ',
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
        title: 'Grade Level min',
        description: 'Top fluency band · max $maxQ',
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
        title: 'Moderate = Low Emerging',
        description: 'Part 1 Moderate maps directly to Low Emerging',
        isBool: true,
      );
    }
  }

  return CrlaThresholdMeta(
    key: key,
    group: CrlaThresholdGroup.part2Comprehension,
    title: thresholdLabel(key),
    description: 'CRLA scoring cut-off',
  );
}

class _CrlaPalette {
  final Color critical; // Red: Full Refresher / High Emerging
  final Color low; // Orange: Moderate Refresher / Low Band
  final Color warn; // Amber-Gold: Light Refresher / Mid Band
  final Color high; // Emerald: Grade Ready / Top Band

  const _CrlaPalette({
    required this.critical,
    required this.low,
    required this.warn,
    required this.high,
  });

  factory _CrlaPalette.of(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final dark = theme.brightness == Brightness.dark;
    Color tone(double hue, double sat, double light) =>
        HSLColor.fromAHSL(1.0, hue, sat, light).toColor();
    return _CrlaPalette(
      critical: colors.error,
      low: tone(24, dark ? 0.88 : 0.78, dark ? 0.64 : 0.44),
      warn: tone(45, dark ? 0.90 : 0.84, dark ? 0.62 : 0.40),
      high: colors.tertiary,
    );
  }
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
  CrlaThresholdTab _tab = CrlaThresholdTab.part1;
  bool _customOnly = false;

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
          final theme = Theme.of(context);
          final colors = theme.colorScheme;
          final pal = _CrlaPalette.of(context);
          final layers = data.layers;
          final effective = layers.effective.toMap();
          final schoolOverrides = layers.school?.settings ?? const <String, Object?>{};
          final regionOverrides = layers.region?.settings ?? const <String, Object?>{};

          String sourceOf(String key) {
            if (schoolOverrides.containsKey(key)) return 'school';
            if (regionOverrides.containsKey(key)) return 'region';
            return 'default';
          }

          int intVal(String key, int fallback) => (effective[key] as num?)?.toInt() ?? fallback;

          final customizedKeys = [
            for (final k in effective.keys)
              if (schoolId != null ? schoolOverrides.containsKey(k) : regionOverrides.containsKey(k)) k,
          ];
          final showCustomOnly = _customOnly && customizedKeys.isNotEmpty;

          int overridesInTab(CrlaThresholdTab tab) => effective.keys.where((k) {
                if (sourceOf(k) == 'default') return false;
                final g = crlaThresholdMetaFor(k).group;
                return switch (tab) {
                  CrlaThresholdTab.part1 =>
                    g == CrlaThresholdGroup.part1Standard || g == CrlaThresholdGroup.part1English,
                  CrlaThresholdTab.fluency => g == CrlaThresholdGroup.part2Fluency,
                  CrlaThresholdTab.comprehension => g == CrlaThresholdGroup.part2Comprehension,
                };
              }).length;

          void openEditor([CrlaThresholdTab? target]) {
            if (!canEdit) return;
            _after(editor.edit(context, schoolId, layers, initialTab: target ?? _tab));
          }

          final eyebrow = _buildEyebrow(schoolId, data.school);
          final statusText = schoolId == null
              ? (regionOverrides.isEmpty
                  ? 'Region-wide · DepEd defaults'
                  : 'Region-wide · ${regionOverrides.length} customized')
              : (schoolOverrides.isEmpty
                  ? 'DepEd defaults in force'
                  : '${schoolOverrides.length} school ${schoolOverrides.length == 1 ? 'override' : 'overrides'}');
          final hasSchoolCustom = schoolId != null && schoolOverrides.isNotEmpty;

          // Part 1 values
          final stdFullMax = intVal('part1_std_full_max', 9);
          final stdLightMax = intVal('part1_std_light_max', 24);
          final engFullMax = intVal('part1_eng_full_max', 8);
          final engModMax = intVal('part1_eng_moderate_max', 12);
          final engLightMax = intVal('part1_eng_light_max', 16);

          // Part 2 fluency % values
          final highMax = intVal('pct_high_emerging_max', 25).clamp(0, 100);
          final lowMax = intVal('pct_low_band_max', 50).clamp(highMax, 100);
          final midMin = intVal('pct_mid_band_min', 51).clamp(lowMax, 100);
          final topAbove = intVal('pct_top_band_above', 75).clamp(midMin, 100);
          final midBelow = intVal('pct_mid_band_below', 76).clamp(topAbove, 100);

          final defaultCount = effective.keys.where((k) => sourceOf(k) == 'default').length;
          final regionCount = effective.keys.where((k) => sourceOf(k) == 'region').length;
          final schoolCount = effective.keys.where((k) => sourceOf(k) == 'school').length;

          return PageBody(
            maxWidth: 1080,
            children: [
              // 1. Borderless Header
              LayoutBuilder(
                builder: (context, constraints) {
                  final compact = constraints.maxWidth < 740;
                  final heading = Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        eyebrow,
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
                            'CRLA Scoring Thresholds',
                            style: (compact ? theme.textTheme.headlineSmall : theme.textTheme.headlineMedium)
                                ?.copyWith(fontWeight: FontWeight.w800, letterSpacing: -0.3),
                          ),
                          StatusChip(
                            statusText,
                            tone: customizedKeys.isNotEmpty ? StatusTone.good : StatusTone.neutral,
                            shrink: true,
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Grades 1–3 cut-offs for Part 1 word reading, Part 2 oral fluency %, and comprehension.',
                        style: theme.textTheme.bodyMedium?.copyWith(color: colors.onSurfaceVariant),
                      ),
                    ],
                  );

                  final actions = !canEdit
                      ? null
                      : Wrap(
                          spacing: 10,
                          runSpacing: 8,
                          children: [
                            if (hasSchoolCustom)
                              OutlinedButton.icon(
                                onPressed: () => _after(editor.reset(context, schoolId)),
                                icon: const Icon(Icons.restart_alt_rounded, size: 18),
                                label: const Text('Use region defaults'),
                                style: OutlinedButton.styleFrom(
                                  minimumSize: const Size(0, 40),
                                  padding: const EdgeInsets.symmetric(horizontal: 14),
                                ),
                              ),
                            FilledButton.icon(
                              onPressed: () => openEditor(_tab),
                              icon: const Icon(Icons.tune_rounded, size: 18),
                              label: const Text('Edit thresholds'),
                              style: FilledButton.styleFrom(
                                minimumSize: const Size(0, 40),
                                padding: const EdgeInsets.symmetric(horizontal: 16),
                              ),
                            ),
                          ],
                        );

                  if (compact) {
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        heading,
                        if (actions != null) ...[const SizedBox(height: 12), actions],
                      ],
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

              // 2. Clean 3-Tab Switcher + Customized Toggle + Compact Inheritance Tally
              Wrap(
                spacing: 12,
                runSpacing: 10,
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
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
                        _CrlaTabPill(
                          label: 'Part 1',
                          overrideCount: overridesInTab(CrlaThresholdTab.part1),
                          active: !showCustomOnly && _tab == CrlaThresholdTab.part1,
                          onTap: () => setState(() {
                            _customOnly = false;
                            _tab = CrlaThresholdTab.part1;
                          }),
                        ),
                        _CrlaTabPill(
                          label: 'Fluency %',
                          overrideCount: overridesInTab(CrlaThresholdTab.fluency),
                          active: !showCustomOnly && _tab == CrlaThresholdTab.fluency,
                          onTap: () => setState(() {
                            _customOnly = false;
                            _tab = CrlaThresholdTab.fluency;
                          }),
                        ),
                        _CrlaTabPill(
                          label: 'Comprehension',
                          overrideCount: overridesInTab(CrlaThresholdTab.comprehension),
                          active: !showCustomOnly && _tab == CrlaThresholdTab.comprehension,
                          onTap: () => setState(() {
                            _customOnly = false;
                            _tab = CrlaThresholdTab.comprehension;
                          }),
                        ),
                        if (customizedKeys.isNotEmpty)
                          _CrlaTabPill(
                            label: 'Custom (${customizedKeys.length})',
                            overrideCount: 0,
                            active: showCustomOnly,
                            onTap: () => setState(() => _customOnly = !showCustomOnly),
                          ),
                      ],
                    ),
                  ),
                  Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      _MiniCount(label: 'Defaults', count: defaultCount, tone: StatusTone.neutral),
                      Text('·', style: TextStyle(color: colors.onSurfaceVariant)),
                      _MiniCount(
                        label: 'Region',
                        count: regionCount,
                        tone: regionCount > 0 ? StatusTone.warn : StatusTone.neutral,
                      ),
                      Text('·', style: TextStyle(color: colors.onSurfaceVariant)),
                      _MiniCount(
                        label: 'School',
                        count: schoolCount,
                        tone: schoolCount > 0 ? StatusTone.good : StatusTone.neutral,
                      ),
                    ],
                  ),
                ],
              ),

              // 3. Active View Body (Zero clutter, zero 20-word paragraph essays)
              AnimatedSwitcher(
                duration: const Duration(milliseconds: 180),
                child: KeyedSubtree(
                  key: ValueKey(showCustomOnly ? 'custom' : _tab.name),
                  child: showCustomOnly
                      ? _CustomizedSummaryCard(
                          keys: customizedKeys,
                          effective: effective,
                          sourceOf: sourceOf,
                          onEdit: canEdit ? () => openEditor() : null,
                        )
                      : switch (_tab) {
                          CrlaThresholdTab.part1 => _buildPart1Tab(
                              context,
                              pal: pal,
                              stdFullMax: stdFullMax,
                              stdLightMax: stdLightMax,
                              engFullMax: engFullMax,
                              engModMax: engModMax,
                              engLightMax: engLightMax,
                              sourceOf: sourceOf,
                              onEdit: canEdit ? () => openEditor(CrlaThresholdTab.part1) : null,
                            ),
                          CrlaThresholdTab.fluency => _buildFluencyTab(
                              context,
                              pal: pal,
                              highMax: highMax,
                              lowMax: lowMax,
                              midMin: midMin,
                              topAbove: topAbove,
                              midBelow: midBelow,
                              sourceOf: sourceOf,
                              onEdit: canEdit ? () => openEditor(CrlaThresholdTab.fluency) : null,
                            ),
                          CrlaThresholdTab.comprehension => _ComprehensionMatrixCard(
                              effective: effective,
                              sourceOf: sourceOf,
                              pal: pal,
                              onEdit: canEdit ? () => openEditor(CrlaThresholdTab.comprehension) : null,
                            ),
                        },
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildPart1Tab(
    BuildContext context, {
    required _CrlaPalette pal,
    required int stdFullMax,
    required int stdLightMax,
    required int engFullMax,
    required int engModMax,
    required int engLightMax,
    required String Function(String) sourceOf,
    required VoidCallback? onEdit,
  }) {
    final stdCard = _BandMatrixCard(
      icon: Icons.record_voice_over_outlined,
      title: 'Mother Tongue & Filipino',
      subtitle: 'Out of 30 pts (Task 1 splits 0–16 vs. 17–30)',
      onEdit: onEdit,
      segments: [
        _BarSlice('0–$stdFullMax', 'Full Refresher', stdFullMax.clamp(4, 30), pal.critical),
        _BarSlice('${stdFullMax + 1}–16', 'Moderate', (16 - stdFullMax).clamp(4, 30), pal.low),
        _BarSlice('17–$stdLightMax', 'Light', (stdLightMax - 16).clamp(4, 30), pal.warn),
        _BarSlice('${stdLightMax + 1}–30', 'Grade Ready', (30 - stdLightMax).clamp(4, 30), pal.high),
      ],
      ticks: ['0', '$stdFullMax', '16', '$stdLightMax', '30 pts'],
      rows: [
        _MatrixRow(pal.critical, 'Full Refresher', '0–$stdFullMax pts', 'Task 1 < 7', sourceOf('part1_std_full_max')),
        _MatrixRow(pal.low, 'Moderate Refresher', '${stdFullMax + 1}–16 pts', 'Task 1 < 7', 'default'),
        _MatrixRow(pal.warn, 'Light Refresher', '17–$stdLightMax pts', 'Task 1 ≥ 7', sourceOf('part1_std_light_max')),
        _MatrixRow(pal.high, 'Grade Ready', '${stdLightMax + 1}–30 pts', 'Task 1 ≥ 7', 'default'),
      ],
    );

    final engCard = _BandMatrixCard(
      icon: Icons.translate_rounded,
      title: 'English',
      subtitle: 'Out of 20 pts (Task 1 + Task 2)',
      onEdit: onEdit,
      segments: [
        _BarSlice('0–$engFullMax', 'Full Refresher', engFullMax.clamp(3, 20), pal.critical),
        _BarSlice('${engFullMax + 1}–$engModMax', 'Moderate', (engModMax - engFullMax).clamp(3, 20), pal.low),
        _BarSlice('${engModMax + 1}–$engLightMax', 'Light', (engLightMax - engModMax).clamp(3, 20), pal.warn),
        _BarSlice('${engLightMax + 1}–20', 'Grade Ready', (20 - engLightMax).clamp(3, 20), pal.high),
      ],
      ticks: ['0', '$engFullMax', '$engModMax', '$engLightMax', '20 pts'],
      rows: [
        _MatrixRow(pal.critical, 'Full Refresher', '0–$engFullMax pts', '≤ $engFullMax', sourceOf('part1_eng_full_max')),
        _MatrixRow(pal.low, 'Moderate Refresher', '${engFullMax + 1}–$engModMax pts', '≤ $engModMax', sourceOf('part1_eng_moderate_max')),
        _MatrixRow(pal.warn, 'Light Refresher', '${engModMax + 1}–$engLightMax pts', '≤ $engLightMax', sourceOf('part1_eng_light_max')),
        _MatrixRow(pal.high, 'Grade Ready', '${engLightMax + 1}–20 pts', '> $engLightMax', 'default'),
      ],
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _SimpleLegendBar(items: [
          ('Full Refresher', pal.critical),
          ('Moderate Refresher', pal.low),
          ('Light Refresher', pal.warn),
          ('Grade Ready', pal.high),
        ]),
        const SizedBox(height: 14),
        LayoutBuilder(
          builder: (context, box) {
            if (box.maxWidth >= 860) {
              return IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(child: stdCard),
                    const SizedBox(width: 16),
                    Expanded(child: engCard),
                  ],
                ),
              );
            }
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [stdCard, const SizedBox(height: 16), engCard],
            );
          },
        ),
      ],
    );
  }

  Widget _buildFluencyTab(
    BuildContext context, {
    required _CrlaPalette pal,
    required int highMax,
    required int lowMax,
    required int midMin,
    required int topAbove,
    required int midBelow,
    required String Function(String) sourceOf,
    required VoidCallback? onEdit,
  }) {
    final segs = <_BarSlice>[
      if (highMax > 0) _BarSlice('0–$highMax%', 'High Emerging', highMax.clamp(12, 100), pal.critical),
      if (lowMax > highMax) _BarSlice('${highMax + 1}–$lowMax%', 'Low Band', (lowMax - highMax).clamp(12, 100), pal.low),
      if (topAbove > lowMax) _BarSlice('$midMin–$topAbove%', 'Mid Band', (topAbove - lowMax).clamp(12, 100), pal.warn),
      if (100 - topAbove > 0) _BarSlice('${topAbove + 1}–100%', 'Top Band', (100 - topAbove).clamp(12, 100), pal.high),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _SimpleLegendBar(items: [
          ('High Emerging', pal.critical),
          ('Low Band', pal.low),
          ('Mid Band', pal.warn),
          ('Top Band', pal.high),
        ]),
        const SizedBox(height: 14),
        _BandMatrixCard(
          icon: Icons.percent_rounded,
          title: 'Part 2 · Oral Reading Fluency Bands',
          subtitle: 'Words read correctly (0–100%), paired with Comprehension cut-offs',
          onEdit: onEdit,
          segments: segs,
          ticks: ['0%', '$highMax%', '$lowMax%', '$topAbove%', '100%'],
          rows: [
            _MatrixRow(pal.critical, 'High Emerging', '0–$highMax%', 'Always High Emerging', sourceOf('pct_high_emerging_max')),
            _MatrixRow(pal.low, 'Low Band', '${highMax + 1}–$lowMax%', 'High Emerging or Developing', sourceOf('pct_low_band_max')),
            _MatrixRow(
              pal.warn,
              'Mid Band',
              '$midMin–${midBelow - 1}%',
              'Developing or Transitioning',
              sourceOf('pct_mid_band_min') != 'default' ? sourceOf('pct_mid_band_min') : sourceOf('pct_mid_band_below'),
            ),
            _MatrixRow(pal.high, 'Top Band', '${topAbove + 1}–100%', 'Transitioning or Grade Level', sourceOf('pct_top_band_above')),
          ],
        ),
      ],
    );
  }

  String _buildEyebrow(int? schoolId, School? school) {
    if (schoolId == null) return 'CRLA · REGIONAL DEFAULTS';
    if (school == null) return 'CRLA · SCHOOL THRESHOLDS';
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

class _CrlaTabPill extends StatelessWidget {
  final String label;
  final int overrideCount;
  final bool active;
  final VoidCallback onTap;

  const _CrlaTabPill({
    required this.label,
    required this.overrideCount,
    required this.active,
    required this.onTap,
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
          padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 8),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                label,
                style: theme.textTheme.labelMedium?.copyWith(
                  color: active ? colors.onPrimaryContainer : colors.onSurfaceVariant,
                  fontWeight: active ? FontWeight.w800 : FontWeight.w600,
                ),
              ),
              if (overrideCount > 0) ...[
                const SizedBox(width: 6),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                  decoration: BoxDecoration(
                    color: colors.tertiary.withValues(alpha: 0.2),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    '$overrideCount',
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: colors.tertiary,
                      fontWeight: FontWeight.w800,
                      fontFeatures: const [FontFeature.tabularFigures()],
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

class _MiniCount extends StatelessWidget {
  final String label;
  final int count;
  final StatusTone tone;

  const _MiniCount({required this.label, required this.count, required this.tone});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final accent = switch (tone) {
      StatusTone.good => colors.tertiary,
      StatusTone.warn => colors.secondary,
      StatusTone.bad => colors.error,
      StatusTone.neutral => colors.onSurfaceVariant,
    };
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(label, style: theme.textTheme.labelSmall?.copyWith(color: colors.onSurfaceVariant, fontWeight: FontWeight.w600)),
        const SizedBox(width: 4),
        Text(
          '$count',
          style: theme.textTheme.labelMedium?.copyWith(
            color: count > 0 && tone != StatusTone.neutral ? accent : colors.onSurface,
            fontWeight: FontWeight.w800,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
      ],
    );
  }
}

class _SimpleLegendBar extends StatelessWidget {
  final List<(String, Color)> items;

  const _SimpleLegendBar({required this.items});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Material(
      color: colors.surfaceContainerLow,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(BasaRadius.medium),
        side: BorderSide(color: colors.outlineVariant.withValues(alpha: 0.65)),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
        child: Wrap(
          spacing: 16,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(
              'LEGEND',
              style: theme.textTheme.labelSmall?.copyWith(
                color: colors.onSurfaceVariant,
                fontWeight: FontWeight.w800,
                letterSpacing: 0.8,
              ),
            ),
            for (final (label, color) in items)
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 11,
                    height: 11,
                    decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(3)),
                  ),
                  const SizedBox(width: 6),
                  Text(
                    label,
                    style: theme.textTheme.labelMedium?.copyWith(fontWeight: FontWeight.w700),
                  ),
                ],
              ),
          ],
        ),
      ),
    );
  }
}

class _BarSlice {
  final String range;
  final String label;
  final int weight;
  final Color color;

  const _BarSlice(this.range, this.label, this.weight, this.color);
}

class _MatrixRow {
  final Color color;
  final String label;
  final String range;
  final String note;
  final String source;

  const _MatrixRow(this.color, this.label, this.range, this.note, this.source);
}

class _BandMatrixCard extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback? onEdit;
  final List<_BarSlice> segments;
  final List<String> ticks;
  final List<_MatrixRow> rows;

  const _BandMatrixCard({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.segments,
    required this.ticks,
    required this.rows,
    this.onEdit,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final dark = theme.brightness == Brightness.dark;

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
          Container(
            color: colors.surfaceContainer,
            padding: const EdgeInsets.fromLTRB(18, 13, 12, 13),
            child: Row(
              children: [
                Container(
                  width: 34,
                  height: 34,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: colors.primaryContainer.withValues(alpha: 0.7),
                    borderRadius: BorderRadius.circular(9),
                  ),
                  child: Icon(icon, size: 18, color: colors.onPrimaryContainer),
                ),
                const SizedBox(width: 11),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(title, style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w800)),
                      Text(subtitle, style: theme.textTheme.labelSmall?.copyWith(color: colors.onSurfaceVariant)),
                    ],
                  ),
                ),
                if (onEdit != null)
                  TextButton.icon(
                    onPressed: onEdit,
                    icon: const Icon(Icons.edit_outlined, size: 15),
                    label: const Text('Edit'),
                    style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
                  ),
              ],
            ),
          ),
          Divider(height: 1, color: colors.outlineVariant.withValues(alpha: 0.5)),

          // Annotated Ruler
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 14, 18, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: SizedBox(
                    height: 26,
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        for (var i = 0; i < segments.length; i++) ...[
                          if (i > 0) SizedBox(width: 2, child: ColoredBox(color: colors.surfaceContainerLow)),
                          Expanded(
                            flex: segments[i].weight.clamp(1, 200),
                            child: Tooltip(
                              message: '${segments[i].label}: ${segments[i].range}',
                              child: Container(
                                alignment: Alignment.center,
                                padding: const EdgeInsets.symmetric(horizontal: 4),
                                color: segments[i].color.withValues(alpha: dark ? 0.88 : 0.85),
                                child: Text(
                                  segments[i].range,
                                  maxLines: 1,
                                  overflow: TextOverflow.fade,
                                  softWrap: false,
                                  style: theme.textTheme.labelSmall?.copyWith(
                                    color: dark ? const Color(0xFF0A1412) : Colors.white,
                                    fontWeight: FontWeight.w800,
                                    fontSize: 10.5,
                                    fontFeatures: const [FontFeature.tabularFigures()],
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
                const SizedBox(height: 5),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    for (final tk in ticks)
                      Text(
                        tk,
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: colors.onSurfaceVariant,
                          fontSize: 10.5,
                          fontWeight: FontWeight.w600,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),

          // Compact Column Headers
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 7),
            decoration: BoxDecoration(
              color: colors.surfaceContainer,
              border: Border(
                top: BorderSide(color: colors.outlineVariant.withValues(alpha: 0.45)),
                bottom: BorderSide(color: colors.outlineVariant.withValues(alpha: 0.45)),
              ),
            ),
            child: Row(
              children: [
                Expanded(
                  flex: 4,
                  child: Text(
                    'BAND',
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: colors.onSurfaceVariant,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 0.7,
                    ),
                  ),
                ),
                Expanded(
                  flex: 3,
                  child: Text(
                    'RANGE',
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: colors.onSurfaceVariant,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 0.7,
                    ),
                  ),
                ),
                Expanded(
                  flex: 3,
                  child: Text(
                    'RULE',
                    textAlign: TextAlign.right,
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: colors.onSurfaceVariant,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 0.7,
                    ),
                  ),
                ),
              ],
            ),
          ),

          for (var i = 0; i < rows.length; i++) ...[
            if (i > 0) Divider(height: 1, color: colors.outlineVariant.withValues(alpha: 0.35)),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 11),
              child: Row(
                children: [
                  Expanded(
                    flex: 4,
                    child: Row(
                      children: [
                        Container(
                          width: 10,
                          height: 10,
                          decoration: BoxDecoration(color: rows[i].color, borderRadius: BorderRadius.circular(3)),
                        ),
                        const SizedBox(width: 9),
                        Expanded(
                          child: Wrap(
                            spacing: 6,
                            runSpacing: 3,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              Text(
                                rows[i].label,
                                style: theme.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w700),
                              ),
                              if (rows[i].source != 'default') _OverridePill(source: rows[i].source),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  Expanded(
                    flex: 3,
                    child: Text(
                      rows[i].range,
                      style: theme.textTheme.labelLarge?.copyWith(
                        fontWeight: FontWeight.w800,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                  Expanded(
                    flex: 3,
                    child: Text(
                      rows[i].note,
                      textAlign: TextAlign.right,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colors.onSurfaceVariant,
                        fontWeight: FontWeight.w600,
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

/// Replaces 16 repetitive paragraph rows with ONE concise 4-row Grade Matrix.
class _ComprehensionMatrixCard extends StatelessWidget {
  final Map<String, Object?> effective;
  final String Function(String) sourceOf;
  final _CrlaPalette pal;
  final VoidCallback? onEdit;

  const _ComprehensionMatrixCard({
    required this.effective,
    required this.sourceOf,
    required this.pal,
    this.onEdit,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    Widget cellVal(String value, String source, Color accent) => Column(
          crossAxisAlignment: CrossAxisAlignment.center,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              value,
              style: theme.textTheme.labelLarge?.copyWith(
                fontWeight: FontWeight.w800,
                color: source == 'school' ? colors.primary : accent,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
            if (source != 'default') ...[
              const SizedBox(height: 3),
              _OverridePill(source: source),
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
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            color: colors.surfaceContainer,
            padding: const EdgeInsets.fromLTRB(18, 13, 12, 13),
            child: Row(
              children: [
                Container(
                  width: 34,
                  height: 34,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: colors.primaryContainer.withValues(alpha: 0.7),
                    borderRadius: BorderRadius.circular(9),
                  ),
                  child: Icon(Icons.quiz_outlined, size: 18, color: colors.onPrimaryContainer),
                ),
                const SizedBox(width: 11),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Part 2 · Comprehension Cut-offs by Grade',
                        style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w800),
                      ),
                      Text(
                        'Correct answers needed in each fluency band (Low / Mid / Top)',
                        style: theme.textTheme.labelSmall?.copyWith(color: colors.onSurfaceVariant),
                      ),
                    ],
                  ),
                ),
                if (onEdit != null)
                  TextButton.icon(
                    onPressed: onEdit,
                    icon: const Icon(Icons.edit_outlined, size: 15),
                    label: const Text('Edit'),
                    style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
                  ),
              ],
            ),
          ),
          Divider(height: 1, color: colors.outlineVariant.withValues(alpha: 0.5)),

          LayoutBuilder(
            builder: (context, box) {
              final wide = box.maxWidth >= 700;
              final entries = crlaComprehensionSheetTitles.entries.toList();

              if (!wide) {
                return Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (var i = 0; i < entries.length; i++) ...[
                        if (i > 0) const SizedBox(height: 10),
                        () {
                          final k = entries[i].key;
                          final info = entries[i].value;
                          final hVal = effective['${k}_h'];
                          final d2Val = effective['${k}_d2'];
                          final gVal = effective['${k}_g'];
                          final modVal = effective['${k}_moderate_is_low_emerging'] == true;
                          return Container(
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: colors.surfaceContainer,
                              borderRadius: BorderRadius.circular(BasaRadius.medium),
                              border: Border.all(color: colors.outlineVariant.withValues(alpha: 0.45)),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Wrap(
                                  spacing: 8,
                                  runSpacing: 4,
                                  alignment: WrapAlignment.spaceBetween,
                                  children: [
                                    Text(info.title, style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
                                    StatusChip('${info.maxQuestions} Qs', tone: StatusTone.neutral, shrink: true),
                                  ],
                                ),
                                const SizedBox(height: 10),
                                Wrap(
                                  spacing: 12,
                                  runSpacing: 8,
                                  children: [
                                    _CompactMetric('High Em.', '≤ $hVal/${info.maxQuestions}', pal.critical),
                                    _CompactMetric('Developing', '≤ $d2Val/${info.maxQuestions}', pal.warn),
                                    _CompactMetric('Grade Level', '≥ $gVal/${info.maxQuestions}', pal.high),
                                    _CompactMetric('Mod. = Low Em.', modVal ? 'Yes' : 'No', colors.onSurface),
                                  ],
                                ),
                              ],
                            ),
                          );
                        }(),
                      ],
                    ],
                  ),
                );
              }

              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 9),
                    decoration: BoxDecoration(
                      color: colors.surfaceContainer,
                      border: Border(bottom: BorderSide(color: colors.outlineVariant.withValues(alpha: 0.45))),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          flex: 34,
                          child: Text(
                            'GRADE / TEST',
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: colors.onSurfaceVariant,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 0.7,
                            ),
                          ),
                        ),
                        Expanded(
                          flex: 12,
                          child: Text(
                            'ITEMS',
                            textAlign: TextAlign.center,
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: colors.onSurfaceVariant,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 0.7,
                            ),
                          ),
                        ),
                        Expanded(
                          flex: 16,
                          child: Text(
                            'HIGH EMERGING',
                            textAlign: TextAlign.center,
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: pal.critical,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 0.5,
                            ),
                          ),
                        ),
                        Expanded(
                          flex: 16,
                          child: Text(
                            'DEVELOPING',
                            textAlign: TextAlign.center,
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: pal.warn,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 0.5,
                            ),
                          ),
                        ),
                        Expanded(
                          flex: 16,
                          child: Text(
                            'GRADE LEVEL',
                            textAlign: TextAlign.center,
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: pal.high,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 0.5,
                            ),
                          ),
                        ),
                        Expanded(
                          flex: 18,
                          child: Text(
                            'MOD. = LOW EM.',
                            textAlign: TextAlign.center,
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: colors.onSurfaceVariant,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 0.5,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  for (var i = 0; i < entries.length; i++) ...[
                    if (i > 0) Divider(height: 1, color: colors.outlineVariant.withValues(alpha: 0.35)),
                    () {
                      final k = entries[i].key;
                      final info = entries[i].value;
                      final modKey = '${k}_moderate_is_low_emerging';
                      final modYes = effective[modKey] == true;
                      return Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
                        child: Row(
                          children: [
                            Expanded(
                              flex: 34,
                              child: Text(
                                info.title,
                                style: theme.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w700),
                              ),
                            ),
                            Expanded(
                              flex: 12,
                              child: Text(
                                '${info.maxQuestions} Qs',
                                textAlign: TextAlign.center,
                                style: theme.textTheme.labelMedium?.copyWith(
                                  color: colors.onSurfaceVariant,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                            Expanded(
                              flex: 16,
                              child: cellVal('≤ ${effective['${k}_h']}/${info.maxQuestions}', sourceOf('${k}_h'), colors.onSurface),
                            ),
                            Expanded(
                              flex: 16,
                              child: cellVal('≤ ${effective['${k}_d2']}/${info.maxQuestions}', sourceOf('${k}_d2'), colors.onSurface),
                            ),
                            Expanded(
                              flex: 16,
                              child: cellVal('≥ ${effective['${k}_g']}/${info.maxQuestions}', sourceOf('${k}_g'), pal.high),
                            ),
                            Expanded(
                              flex: 18,
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  StatusChip(
                                    modYes ? 'Yes' : 'No',
                                    tone: modYes ? StatusTone.good : StatusTone.neutral,
                                    shrink: true,
                                  ),
                                  if (sourceOf(modKey) != 'default') ...[
                                    const SizedBox(height: 3),
                                    _OverridePill(source: sourceOf(modKey)),
                                  ],
                                ],
                              ),
                            ),
                          ],
                        ),
                      );
                    }(),
                  ],
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}

class _CompactMetric extends StatelessWidget {
  final String label;
  final String value;
  final Color color;

  const _CompactMetric(this.label, this.value, this.color);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(label, style: theme.textTheme.labelSmall?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
        Text(
          value,
          style: theme.textTheme.labelLarge?.copyWith(
            fontWeight: FontWeight.w800,
            color: color,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
      ],
    );
  }
}

class _CustomizedSummaryCard extends StatelessWidget {
  final List<String> keys;
  final Map<String, Object?> effective;
  final String Function(String) sourceOf;
  final VoidCallback? onEdit;

  const _CustomizedSummaryCard({
    required this.keys,
    required this.effective,
    required this.sourceOf,
    this.onEdit,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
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
          Container(
            color: colors.surfaceContainer,
            padding: const EdgeInsets.fromLTRB(18, 13, 12, 13),
            child: Row(
              children: [
                Icon(Icons.tune_rounded, size: 18, color: colors.primary),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'Customized Cut-offs (${keys.length})',
                    style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w800),
                  ),
                ),
                if (onEdit != null)
                  TextButton.icon(
                    onPressed: onEdit,
                    icon: const Icon(Icons.edit_outlined, size: 15),
                    label: const Text('Edit'),
                    style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
                  ),
              ],
            ),
          ),
          Divider(height: 1, color: colors.outlineVariant.withValues(alpha: 0.5)),
          for (var i = 0; i < keys.length; i++) ...[
            if (i > 0) Divider(height: 1, color: colors.outlineVariant.withValues(alpha: 0.35)),
            () {
              final meta = crlaThresholdMetaFor(keys[i]);
              final src = sourceOf(keys[i]);
              return Padding(
                padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            meta.group.label.toUpperCase(),
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: colors.primary,
                              fontWeight: FontWeight.w700,
                              letterSpacing: 0.6,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(meta.title, style: theme.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w700)),
                        ],
                      ),
                    ),
                    const SizedBox(width: 12),
                    Text(
                      meta.formatValue(effective[keys[i]]),
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w800,
                        color: colors.primary,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                    const SizedBox(width: 10),
                    _OverridePill(source: src),
                  ],
                ),
              );
            }(),
          ],
        ],
      ),
    );
  }
}

class _OverridePill extends StatelessWidget {
  final String source;

  const _OverridePill({required this.source});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final isSchool = source == 'school';
    final tint = isSchool ? colors.tertiary : colors.secondary;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
      decoration: BoxDecoration(
        color: tint.withValues(alpha: 0.16),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: tint.withValues(alpha: 0.45)),
      ),
      child: Text(
        isSchool ? 'School custom' : 'Region',
        style: theme.textTheme.labelSmall?.copyWith(
          color: tint,
          fontWeight: FontWeight.w800,
          fontSize: 10.5,
        ),
      ),
    );
  }
}

/// Shared key-to-label fallback used by generic threshold fields.
String thresholdLabel(String key) {
  final s = key.replaceAll('_', ' ');
  return s.isEmpty ? s : s[0].toUpperCase() + s.substring(1);
}
