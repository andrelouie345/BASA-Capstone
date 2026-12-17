// lib/ui/phil_iri/phil_iri_thresholds_screen.dart
// Phil-IRI thresholds (docs/handoff/screens/phil-iri.md): 3-tab scoring
// calibration workspace with an explicit semantic color legend, annotated
// spectrum rulers, aligned cut-off tables, and a live score simulator that
// highlights the active band in real time. Changing rules is admin-only via
// [PhilIriThresholdsEditor] (lib/ui/admin/).
import 'package:flutter/material.dart';

import '../../viewmodels/phil_iri_content_viewmodel.dart';
import '../common/screen_kit.dart';
import '../theme/basa_theme.dart';

/// Shared section tabs used by both the thresholds console and the edit modal.
enum PhilIriThresholdSection { accuracy, speedAndGst, steppingAndReports }

/// The admin build's threshold changes. Returns true when something changed.
abstract class PhilIriThresholdsEditor {
  const PhilIriThresholdsEditor();
  bool canEdit(BuildContext context);
  Future<bool> edit(
    BuildContext context,
    int? schoolId,
    PhilIriThresholdLayers layers, {
    PhilIriThresholdSection? initialSection,
  });
  Future<bool> reset(BuildContext context, int schoolId);
}

enum _RuleSource { school, region, builtin }

/// Five distinct, accessible severity tones harmonized with the active
/// brightness (light = richer deeper hues, dark = luminous readable hues) so
/// adjacent bands on a spectrum bar are never confused.
class _ScalePalette {
  final Color critical; // Red (Non-Reader / Struggling / -4)
  final Color low; // Orange (Struggling / -3)
  final Color warn; // Amber-Gold (Frustration / Slow / -2)
  final Color mid; // Sky Blue (Instructional / Average / -1)
  final Color high; // Emerald (Independent / Fast / Pass / Keep)

  const _ScalePalette({
    required this.critical,
    required this.low,
    required this.warn,
    required this.mid,
    required this.high,
  });

  factory _ScalePalette.of(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final dark = theme.brightness == Brightness.dark;
    Color tone(double hue, double sat, double light) =>
        HSLColor.fromAHSL(1.0, hue, sat, light).toColor();

    return _ScalePalette(
      critical: colors.error,
      low: tone(24, dark ? 0.88 : 0.78, dark ? 0.64 : 0.44),
      warn: tone(45, dark ? 0.90 : 0.84, dark ? 0.62 : 0.40),
      mid: tone(205, dark ? 0.82 : 0.74, dark ? 0.65 : 0.40),
      high: colors.tertiary,
    );
  }
}

class PhilIriThresholdsScreen extends StatefulWidget {
  final PhilIriThresholdsEditor? editor;
  const PhilIriThresholdsScreen({super.key, this.editor});

  @override
  State<PhilIriThresholdsScreen> createState() => _PhilIriThresholdsScreenState();
}

class _PhilIriThresholdsScreenState extends State<PhilIriThresholdsScreen> {
  int _reload = 0;
  PhilIriThresholdSection _section = PhilIriThresholdSection.accuracy;

  // Live cut-off simulator values (strictly read-only preview against loaded rules).
  double _simWordPct = 92;
  double _simCompPct = 80;
  double _simWpm = 130;
  double _simGstElem = 14;
  double _simGstJhs = 28;
  double _simFrustComp = 35;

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
        title: const Text('Phil-IRI thresholds'),
        actions: [
          IconButton(
            tooltip: 'Refresh',
            icon: const Icon(Icons.refresh_rounded),
            onPressed: () => setState(() => _reload++),
          ),
        ],
      ),
      body: LoadView<PhilIriThresholdLayers>(
        where: 'PhilIriThresholds',
        reloadKey: _reload,
        loadingLabel: 'Loading scoring thresholds…',
        load: (vms) => vms.philIriContent.thresholdLayers(schoolId),
        builder: (context, layers, _) {
          final theme = Theme.of(context);
          final colors = theme.colorScheme;
          final pal = _ScalePalette.of(context);
          final t = layers.effective;
          final schoolMap = layers.school?.settings ?? const <String, Object?>{};
          final regionMap = layers.region?.settings ?? const <String, Object?>{};
          final allEntries = t.toMap().entries.toList();

          _RuleSource sourceOf(String key) {
            if (schoolMap.containsKey(key)) return _RuleSource.school;
            if (regionMap.containsKey(key)) return _RuleSource.region;
            return _RuleSource.builtin;
          }

          int countSource(_RuleSource s) => allEntries.where((e) => sourceOf(e.key) == s).length;
          int overridesIn(List<String> keys) => keys.where((k) => sourceOf(k) != _RuleSource.builtin).length;

          final schoolCount = countSource(_RuleSource.school);
          final regionCount = countSource(_RuleSource.region);
          final defaultCount = countSource(_RuleSource.builtin);

          const accuracyKeys = [
            'non_reader_max',
            'word_reading_struggling_max',
            'word_reading_instructional_min',
            'word_reading_independent_min',
            'comprehension_struggling_max',
            'comprehension_instructional_min',
            'comprehension_independent_min',
          ];
          const speedGstKeys = [
            'speed_struggling_max',
            'speed_slow_max',
            'speed_fast_min',
            'gst_elementary_pass_min',
            'gst_jhs_pass_min',
          ];
          const steppingKeys = [
            'frustration_four_down_max',
            'frustration_three_down_max',
            'frustration_two_down_max',
            'frustration_keep_level_min',
            'group_levels_down',
            'levels_down_groups',
          ];

          final accOverrides = overridesIn(accuracyKeys);
          final speedOverrides = overridesIn(speedGstKeys);
          final stepOverrides = overridesIn(steppingKeys);

          void openEditor([PhilIriThresholdSection? target]) {
            if (!canEdit) return;
            _after(editor.edit(context, schoolId, layers, initialSection: target ?? _section));
          }

          final scopeBadgeLabel = schoolId == null
              ? 'Region-wide rules'
              : schoolCount > 0
                  ? 'School override active'
                  : regionCount > 0
                      ? 'Region rules in force'
                      : 'DepEd defaults';

          final scopeTone = schoolCount > 0
              ? StatusTone.good
              : regionCount > 0
                  ? StatusTone.warn
                  : StatusTone.neutral;

          // Live classifications against the loaded PhilIriThresholds (read-only).
          int activeWordBand(int pct) {
            if (pct <= t.nonReaderMax) return 0;
            if (pct <= t.wordReadingStrugglingMax) return 1;
            if (pct < t.wordReadingInstructionalMin) return 2;
            if (pct < t.wordReadingIndependentMin) return 3;
            return 4;
          }

          int activeCompBand(int pct) {
            if (pct <= t.comprehensionStrugglingMax) return 0;
            if (pct < t.comprehensionInstructionalMin) return 1;
            if (pct < t.comprehensionIndependentMin) return 2;
            return 3;
          }

          int activeSpeedBand(int wpm) {
            if (wpm <= t.speedStrugglingMax) return 0;
            if (wpm <= t.speedSlowMax) return 1;
            if (wpm < t.speedFastMin) return 2;
            return 3;
          }

          int activeStepBand(int pct) {
            if (pct <= t.frustrationFourDownMax) return 0;
            if (pct <= t.frustrationThreeDownMax) return 1;
            if (pct <= t.frustrationTwoDownMax) return 2;
            if (pct < t.frustrationKeepLevelMin) return 3;
            return 4;
          }

          String reportBucketForLevelsDown(int down) {
            if (down <= 0) return 'Base grade level (0-LD)';
            if (!t.groupLevelsDown) return '$down-LD (individual)';
            final g = t.levelsDownGroups;
            for (final bound in g) {
              if (down <= bound) return '$bound-LD bucket';
            }
            final next = g.isEmpty ? down : g.last + 1;
            return '$next-LD bucket';
          }

          String levelsDownSummary() {
            if (!t.groupLevelsDown) return 'Each level down is reported separately (1-LD, 2-LD, 3-LD, …).';
            final g = t.levelsDownGroups;
            if (g.isEmpty) return 'No grouped buckets configured.';
            final parts = <String>[];
            var start = 1;
            for (final bound in g) {
              parts.add(start == bound ? '$bound down → $bound-LD' : '$start–$bound down → $bound-LD');
              start = bound + 1;
            }
            parts.add('$start+ down → $start-LD');
            return parts.join(' · ');
          }

          final wordIdx = activeWordBand(_simWordPct.round());
          final compIdx = activeCompBand(_simCompPct.round());
          final speedIdx = activeSpeedBand(_simWpm.round());
          final stepIdx = activeStepBand(_simFrustComp.round());

          const wordBandNames = ['Non-Reader', 'Struggling', 'Frustration', 'Instructional', 'Independent'];
          final wordBandColors = [pal.critical, pal.low, pal.warn, pal.mid, pal.high];
          const compBandNames = ['Struggling', 'Frustration', 'Instructional', 'Independent'];
          final compBandColors = [pal.critical, pal.warn, pal.mid, pal.high];
          const speedBandNames = ['Struggling', 'Slow', 'Average', 'Fast'];
          final speedBandColors = [pal.critical, pal.warn, pal.mid, pal.high];
          const stepBandNames = ['4 levels down', '3 levels down', '2 levels down', '1 level down', 'Keep base level'];
          const stepBandDowns = [4, 3, 2, 1, 0];
          final stepBandColors = [pal.critical, pal.low, pal.warn, pal.mid, pal.high];

          // Legend items for the active tab (explicit color-to-label key).
          final legendItems = switch (_section) {
            PhilIriThresholdSection.accuracy => [
                _LegendItem('Non-Reader', pal.critical),
                _LegendItem('Struggling', pal.low),
                _LegendItem('Frustration', pal.warn),
                _LegendItem('Instructional', pal.mid),
                _LegendItem('Independent', pal.high),
              ],
            PhilIriThresholdSection.speedAndGst => [
                _LegendItem('Struggling', pal.critical),
                _LegendItem('Slow / Below GST', pal.warn),
                _LegendItem('Average', pal.mid),
                _LegendItem('Fast / GST Pass', pal.high),
              ],
            PhilIriThresholdSection.steppingAndReports => [
                _LegendItem('−4 levels', pal.critical),
                _LegendItem('−3 levels', pal.low),
                _LegendItem('−2 levels', pal.warn),
                _LegendItem('−1 level', pal.mid),
                _LegendItem('Keep base level', pal.high),
              ],
          };

          Widget buildMainCards() => Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (_section == PhilIriThresholdSection.accuracy) ...[
                    _CalibrationCard(
                      icon: Icons.record_voice_over_outlined,
                      title: 'Word Reading Accuracy',
                      subtitle: 'Oral word recognition (0–100%) after counted miscues',
                      onEdit: canEdit ? () => openEditor(PhilIriThresholdSection.accuracy) : null,
                      activeIndex: wordIdx,
                      segments: [
                        _RulerSegment(
                          shortRange: '0–${t.nonReaderMax}%',
                          label: 'Non-Reader',
                          weight: t.nonReaderMax.clamp(12, 100),
                          color: pal.critical,
                        ),
                        _RulerSegment(
                          shortRange: '${t.nonReaderMax + 1}–${t.wordReadingStrugglingMax}%',
                          label: 'Struggling',
                          weight: (t.wordReadingStrugglingMax - t.nonReaderMax).clamp(12, 100),
                          color: pal.low,
                        ),
                        _RulerSegment(
                          shortRange: '${t.wordReadingStrugglingMax + 1}–${t.wordReadingInstructionalMin - 1}%',
                          label: 'Frustration',
                          weight: (t.wordReadingInstructionalMin - 1 - t.wordReadingStrugglingMax).clamp(16, 100),
                          color: pal.warn,
                        ),
                        _RulerSegment(
                          shortRange: '${t.wordReadingInstructionalMin}–${t.wordReadingIndependentMin - 1}%',
                          label: 'Instructional',
                          weight: (t.wordReadingIndependentMin - t.wordReadingInstructionalMin).clamp(14, 100),
                          color: pal.mid,
                        ),
                        _RulerSegment(
                          shortRange: '${t.wordReadingIndependentMin}–100%',
                          label: 'Independent',
                          weight: (100 - t.wordReadingIndependentMin + 1).clamp(14, 100),
                          color: pal.high,
                        ),
                      ],
                      ticks: [
                        '0%',
                        '${t.nonReaderMax}%',
                        '${t.wordReadingStrugglingMax}%',
                        '${t.wordReadingInstructionalMin}%',
                        '${t.wordReadingIndependentMin}%',
                        '100%',
                      ],
                      rows: [
                        _CalibrationRow(
                          color: pal.critical,
                          band: 'Non-Reader',
                          range: '0–${t.nonReaderMax}%',
                          rule: '≤ ${t.nonReaderMax}%',
                          source: sourceOf('non_reader_max'),
                        ),
                        _CalibrationRow(
                          color: pal.low,
                          band: 'Struggling',
                          range: '${t.nonReaderMax + 1}–${t.wordReadingStrugglingMax}%',
                          rule: '≤ ${t.wordReadingStrugglingMax}%',
                          source: sourceOf('word_reading_struggling_max'),
                        ),
                        _CalibrationRow(
                          color: pal.warn,
                          band: 'Frustration',
                          range: '${t.wordReadingStrugglingMax + 1}–${t.wordReadingInstructionalMin - 1}%',
                          rule: 'Between bands',
                          source: _RuleSource.builtin,
                        ),
                        _CalibrationRow(
                          color: pal.mid,
                          band: 'Instructional',
                          range: '${t.wordReadingInstructionalMin}–${t.wordReadingIndependentMin - 1}%',
                          rule: '≥ ${t.wordReadingInstructionalMin}%',
                          source: sourceOf('word_reading_instructional_min'),
                        ),
                        _CalibrationRow(
                          color: pal.high,
                          band: 'Independent',
                          range: '${t.wordReadingIndependentMin}–100%',
                          rule: '≥ ${t.wordReadingIndependentMin}%',
                          source: sourceOf('word_reading_independent_min'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    _CalibrationCard(
                      icon: Icons.psychology_alt_outlined,
                      title: 'Comprehension Accuracy',
                      subtitle: 'Passage comprehension questions answered correctly (0–100%)',
                      onEdit: canEdit ? () => openEditor(PhilIriThresholdSection.accuracy) : null,
                      activeIndex: compIdx,
                      segments: [
                        _RulerSegment(
                          shortRange: '0–${t.comprehensionStrugglingMax}%',
                          label: 'Struggling',
                          weight: t.comprehensionStrugglingMax.clamp(16, 100),
                          color: pal.critical,
                        ),
                        _RulerSegment(
                          shortRange: '${t.comprehensionStrugglingMax + 1}–${t.comprehensionInstructionalMin - 1}%',
                          label: 'Frustration',
                          weight: (t.comprehensionInstructionalMin - 1 - t.comprehensionStrugglingMax).clamp(16, 100),
                          color: pal.warn,
                        ),
                        _RulerSegment(
                          shortRange: '${t.comprehensionInstructionalMin}–${t.comprehensionIndependentMin - 1}%',
                          label: 'Instructional',
                          weight: (t.comprehensionIndependentMin - t.comprehensionInstructionalMin).clamp(16, 100),
                          color: pal.mid,
                        ),
                        _RulerSegment(
                          shortRange: '${t.comprehensionIndependentMin}–100%',
                          label: 'Independent',
                          weight: (100 - t.comprehensionIndependentMin + 1).clamp(16, 100),
                          color: pal.high,
                        ),
                      ],
                      ticks: [
                        '0%',
                        '${t.comprehensionStrugglingMax}%',
                        '${t.comprehensionInstructionalMin}%',
                        '${t.comprehensionIndependentMin}%',
                        '100%',
                      ],
                      rows: [
                        _CalibrationRow(
                          color: pal.critical,
                          band: 'Struggling',
                          range: '0–${t.comprehensionStrugglingMax}%',
                          rule: '≤ ${t.comprehensionStrugglingMax}%',
                          source: sourceOf('comprehension_struggling_max'),
                        ),
                        _CalibrationRow(
                          color: pal.warn,
                          band: 'Frustration',
                          range: '${t.comprehensionStrugglingMax + 1}–${t.comprehensionInstructionalMin - 1}%',
                          rule: 'Between bands',
                          source: _RuleSource.builtin,
                        ),
                        _CalibrationRow(
                          color: pal.mid,
                          band: 'Instructional',
                          range: '${t.comprehensionInstructionalMin}–${t.comprehensionIndependentMin - 1}%',
                          rule: '≥ ${t.comprehensionInstructionalMin}%',
                          source: sourceOf('comprehension_instructional_min'),
                        ),
                        _CalibrationRow(
                          color: pal.high,
                          band: 'Independent',
                          range: '${t.comprehensionIndependentMin}–100%',
                          rule: '≥ ${t.comprehensionIndependentMin}%',
                          source: sourceOf('comprehension_independent_min'),
                        ),
                      ],
                    ),
                  ] else if (_section == PhilIriThresholdSection.speedAndGst) ...[
                    _CalibrationCard(
                      icon: Icons.speed_rounded,
                      title: 'Oral Reading Speed',
                      subtitle: 'Reading rate in words per minute (WPM)',
                      onEdit: canEdit ? () => openEditor(PhilIriThresholdSection.speedAndGst) : null,
                      activeIndex: speedIdx,
                      segments: [
                        _RulerSegment(
                          shortRange: '≤ ${t.speedStrugglingMax}',
                          label: 'Struggling',
                          weight: t.speedStrugglingMax.clamp(20, 200),
                          color: pal.critical,
                        ),
                        _RulerSegment(
                          shortRange: '${t.speedStrugglingMax + 1}–${t.speedSlowMax}',
                          label: 'Slow',
                          weight: (t.speedSlowMax - t.speedStrugglingMax).clamp(20, 200),
                          color: pal.warn,
                        ),
                        _RulerSegment(
                          shortRange: '${t.speedSlowMax + 1}–${t.speedFastMin - 1}',
                          label: 'Average',
                          weight: (t.speedFastMin - 1 - t.speedSlowMax).clamp(20, 200),
                          color: pal.mid,
                        ),
                        _RulerSegment(
                          shortRange: '≥ ${t.speedFastMin}',
                          label: 'Fast',
                          weight: 55,
                          color: pal.high,
                        ),
                      ],
                      ticks: [
                        '0',
                        '${t.speedStrugglingMax} WPM',
                        '${t.speedSlowMax} WPM',
                        '${t.speedFastMin}+ WPM',
                      ],
                      rows: [
                        _CalibrationRow(
                          color: pal.critical,
                          band: 'Struggling',
                          range: '≤ ${t.speedStrugglingMax} WPM',
                          rule: '≤ ${t.speedStrugglingMax} WPM',
                          source: sourceOf('speed_struggling_max'),
                        ),
                        _CalibrationRow(
                          color: pal.warn,
                          band: 'Slow',
                          range: '${t.speedStrugglingMax + 1}–${t.speedSlowMax} WPM',
                          rule: '≤ ${t.speedSlowMax} WPM',
                          source: sourceOf('speed_slow_max'),
                        ),
                        _CalibrationRow(
                          color: pal.mid,
                          band: 'Average',
                          range: '${t.speedSlowMax + 1}–${t.speedFastMin - 1} WPM',
                          rule: 'Between bands',
                          source: _RuleSource.builtin,
                        ),
                        _CalibrationRow(
                          color: pal.high,
                          band: 'Fast',
                          range: '≥ ${t.speedFastMin} WPM',
                          rule: '≥ ${t.speedFastMin} WPM',
                          source: sourceOf('speed_fast_min'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    _CalibrationCard(
                      icon: Icons.fact_check_outlined,
                      title: 'GST Screening Pass Cut-offs',
                      subtitle: 'Scores at or above pass GST; below cut-off proceed to individual oral reading',
                      onEdit: canEdit ? () => openEditor(PhilIriThresholdSection.speedAndGst) : null,
                      rows: [
                        _CalibrationRow(
                          color: _simGstElem.round() >= t.gstElementaryPassMin ? pal.high : pal.warn,
                          band: 'Elementary (Grades 4–6)',
                          range: '≥ ${t.gstElementaryPassMin} / 20',
                          rule: '${((t.gstElementaryPassMin / 20) * 100).round()}% pass',
                          source: sourceOf('gst_elementary_pass_min'),
                        ),
                        _CalibrationRow(
                          color: _simGstJhs.round() >= t.gstJhsPassMin ? pal.high : pal.warn,
                          band: 'Junior High (Grades 7–10)',
                          range: '≥ ${t.gstJhsPassMin} / 40',
                          rule: '${((t.gstJhsPassMin / 40) * 100).round()}% pass',
                          source: sourceOf('gst_jhs_pass_min'),
                        ),
                      ],
                    ),
                  ] else ...[
                    _CalibrationCard(
                      icon: Icons.stairs_outlined,
                      title: 'Frustration Grade-Level Stepping',
                      subtitle: 'Adjusted grade level by comprehension % when reading profile is Frustration',
                      onEdit: canEdit ? () => openEditor(PhilIriThresholdSection.steppingAndReports) : null,
                      activeIndex: stepIdx,
                      segments: [
                        _RulerSegment(
                          shortRange: '−4',
                          label: '4 levels down',
                          weight: t.frustrationFourDownMax.clamp(14, 100),
                          color: pal.critical,
                        ),
                        _RulerSegment(
                          shortRange: '−3',
                          label: '3 levels down',
                          weight: (t.frustrationThreeDownMax - t.frustrationFourDownMax).clamp(12, 100),
                          color: pal.low,
                        ),
                        _RulerSegment(
                          shortRange: '−2',
                          label: '2 levels down',
                          weight: (t.frustrationTwoDownMax - t.frustrationThreeDownMax).clamp(14, 100),
                          color: pal.warn,
                        ),
                        _RulerSegment(
                          shortRange: '−1',
                          label: '1 level down',
                          weight: (t.frustrationKeepLevelMin - 1 - t.frustrationTwoDownMax).clamp(18, 100),
                          color: pal.mid,
                        ),
                        _RulerSegment(
                          shortRange: 'Keep',
                          label: 'Keep base level',
                          weight: (100 - t.frustrationKeepLevelMin + 1).clamp(16, 100),
                          color: pal.high,
                        ),
                      ],
                      ticks: [
                        '0%',
                        '${t.frustrationFourDownMax}%',
                        '${t.frustrationThreeDownMax}%',
                        '${t.frustrationTwoDownMax}%',
                        '${t.frustrationKeepLevelMin}%',
                        '100%',
                      ],
                      rows: [
                        _CalibrationRow(
                          color: pal.critical,
                          band: '4 levels down',
                          range: '0–${t.frustrationFourDownMax}%',
                          rule: '≤ ${t.frustrationFourDownMax}%',
                          source: sourceOf('frustration_four_down_max'),
                        ),
                        _CalibrationRow(
                          color: pal.low,
                          band: '3 levels down',
                          range: '${t.frustrationFourDownMax + 1}–${t.frustrationThreeDownMax}%',
                          rule: '≤ ${t.frustrationThreeDownMax}%',
                          source: sourceOf('frustration_three_down_max'),
                        ),
                        _CalibrationRow(
                          color: pal.warn,
                          band: '2 levels down',
                          range: '${t.frustrationThreeDownMax + 1}–${t.frustrationTwoDownMax}%',
                          rule: '≤ ${t.frustrationTwoDownMax}%',
                          source: sourceOf('frustration_two_down_max'),
                        ),
                        _CalibrationRow(
                          color: pal.mid,
                          band: '1 level down',
                          range: '${t.frustrationTwoDownMax + 1}–${t.frustrationKeepLevelMin - 1}%',
                          rule: 'Between bands',
                          source: _RuleSource.builtin,
                        ),
                        _CalibrationRow(
                          color: pal.high,
                          band: 'Keep base level',
                          range: '${t.frustrationKeepLevelMin}–100%',
                          rule: '≥ ${t.frustrationKeepLevelMin}%',
                          source: sourceOf('frustration_keep_level_min'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    _CalibrationCard(
                      icon: Icons.table_chart_outlined,
                      title: 'Report Level-Down Grouping',
                      subtitle: levelsDownSummary(),
                      onEdit: canEdit ? () => openEditor(PhilIriThresholdSection.steppingAndReports) : null,
                      rows: [
                        _CalibrationRow(
                          color: t.groupLevelsDown ? pal.high : colors.onSurfaceVariant,
                          band: 'Group levels down',
                          range: t.groupLevelsDown ? 'Enabled' : 'Disabled',
                          rule: 'Report columns',
                          source: sourceOf('group_levels_down'),
                        ),
                        _CalibrationRow(
                          color: pal.mid,
                          band: 'Grouping boundaries',
                          range: t.levelsDownGroups.join(', '),
                          rule: 'Cut-off list',
                          source: sourceOf('levels_down_groups'),
                        ),
                      ],
                    ),
                  ],
                ],
              );

          Widget buildSimulatorPanel() => Material(
                color: colors.surfaceContainerLow,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(BasaRadius.large),
                  side: BorderSide(color: colors.outlineVariant.withValues(alpha: 0.7)),
                ),
                clipBehavior: Clip.antiAlias,
                child: Padding(
                  padding: const EdgeInsets.all(18),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          Container(
                            width: 32,
                            height: 32,
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: colors.primaryContainer.withValues(alpha: 0.7),
                              borderRadius: BorderRadius.circular(9),
                            ),
                            child: Icon(Icons.science_outlined, size: 17, color: colors.onPrimaryContainer),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Live Cut-off Checker',
                                  style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w800),
                                ),
                                Text(
                                  'Drag sliders to verify how scores classify',
                                  style: theme.textTheme.bodySmall?.copyWith(color: colors.onSurfaceVariant),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 16),
                      if (_section == PhilIriThresholdSection.accuracy) ...[
                        _SimulatorSlider(
                          label: 'Word reading score',
                          valueLabel: '${_simWordPct.round()}%',
                          value: _simWordPct,
                          min: 0,
                          max: 100,
                          resultLabel: wordBandNames[wordIdx],
                          accent: wordBandColors[wordIdx],
                          onChanged: (v) => setState(() => _simWordPct = v),
                        ),
                        const SizedBox(height: 16),
                        Divider(height: 1, color: colors.outlineVariant.withValues(alpha: 0.45)),
                        const SizedBox(height: 16),
                        _SimulatorSlider(
                          label: 'Comprehension score',
                          valueLabel: '${_simCompPct.round()}%',
                          value: _simCompPct,
                          min: 0,
                          max: 100,
                          resultLabel: compBandNames[compIdx],
                          accent: compBandColors[compIdx],
                          onChanged: (v) => setState(() => _simCompPct = v),
                        ),
                      ] else if (_section == PhilIriThresholdSection.speedAndGst) ...[
                        _SimulatorSlider(
                          label: 'Oral reading speed',
                          valueLabel: '${_simWpm.round()} WPM',
                          value: _simWpm,
                          min: 0,
                          max: 220,
                          resultLabel: speedBandNames[speedIdx],
                          accent: speedBandColors[speedIdx],
                          onChanged: (v) => setState(() => _simWpm = v),
                        ),
                        const SizedBox(height: 16),
                        Divider(height: 1, color: colors.outlineVariant.withValues(alpha: 0.45)),
                        const SizedBox(height: 16),
                        _SimulatorSlider(
                          label: 'GST Elementary (Grades 4–6)',
                          valueLabel: '${_simGstElem.round()} / 20',
                          value: _simGstElem,
                          min: 0,
                          max: 20,
                          resultLabel: _simGstElem.round() >= t.gstElementaryPassMin ? 'Passes GST' : 'Needs oral reading',
                          accent: _simGstElem.round() >= t.gstElementaryPassMin ? pal.high : pal.warn,
                          onChanged: (v) => setState(() => _simGstElem = v),
                        ),
                        const SizedBox(height: 14),
                        _SimulatorSlider(
                          label: 'GST Junior High (Grades 7–10)',
                          valueLabel: '${_simGstJhs.round()} / 40',
                          value: _simGstJhs,
                          min: 0,
                          max: 40,
                          resultLabel: _simGstJhs.round() >= t.gstJhsPassMin ? 'Passes GST' : 'Needs oral reading',
                          accent: _simGstJhs.round() >= t.gstJhsPassMin ? pal.high : pal.warn,
                          onChanged: (v) => setState(() => _simGstJhs = v),
                        ),
                      ] else ...[
                        _SimulatorSlider(
                          label: 'Frustration comprehension %',
                          valueLabel: '${_simFrustComp.round()}%',
                          value: _simFrustComp,
                          min: 0,
                          max: 100,
                          resultLabel: stepBandNames[stepIdx],
                          accent: stepBandColors[stepIdx],
                          onChanged: (v) => setState(() => _simFrustComp = v),
                        ),
                        const SizedBox(height: 14),
                        Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: colors.surfaceContainer,
                            borderRadius: BorderRadius.circular(BasaRadius.medium),
                            border: Border.all(color: colors.outlineVariant.withValues(alpha: 0.5)),
                          ),
                          child: Row(
                            children: [
                              Icon(Icons.table_chart_outlined, size: 16, color: colors.primary),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  'Report column: ${reportBucketForLevelsDown(stepBandDowns[stepIdx])}',
                                  style: theme.textTheme.labelMedium?.copyWith(fontWeight: FontWeight.w700),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              );

          return PageBody(
            maxWidth: 1120,
            children: [
              // 1. Borderless Calibration Header
              LayoutBuilder(
                builder: (context, constraints) {
                  final compact = constraints.maxWidth < 740;
                  final heading = Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'PHIL-IRI SCORING RULES · GRADES 4–10',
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
                            'Scoring & Cut-off Calibration',
                            style: (compact ? theme.textTheme.headlineSmall : theme.textTheme.headlineMedium)
                                ?.copyWith(fontWeight: FontWeight.w800, letterSpacing: -0.3),
                          ),
                          StatusChip(scopeBadgeLabel, tone: scopeTone, shrink: true),
                        ],
                      ),
                    ],
                  );

                  final actions = !canEdit
                      ? null
                      : Wrap(
                          spacing: 10,
                          runSpacing: 8,
                          children: [
                            if (schoolId != null && schoolMap.isNotEmpty)
                              OutlinedButton.icon(
                                onPressed: () => _after(editor.reset(context, schoolId)),
                                icon: const Icon(Icons.restart_alt_rounded, size: 18),
                                label: const Text("Use region's values"),
                                style: OutlinedButton.styleFrom(
                                  minimumSize: const Size(0, 40),
                                  padding: const EdgeInsets.symmetric(horizontal: 14),
                                ),
                              ),
                            FilledButton.icon(
                              onPressed: () => openEditor(_section),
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
                        if (actions != null) ...[const SizedBox(height: 10), actions],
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

              // 2. Category Tabs + Compact Rule Inheritance Summary
              Wrap(
                spacing: 12,
                runSpacing: 10,
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Container(
                      padding: const EdgeInsets.all(4),
                      decoration: BoxDecoration(
                        color: colors.surfaceContainerLow,
                        borderRadius: BorderRadius.circular(BasaRadius.medium),
                        border: Border.all(color: colors.outlineVariant.withValues(alpha: 0.7)),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          _CategoryTab(
                            label: 'Reading & Comp',
                            overrideCount: accOverrides,
                            active: _section == PhilIriThresholdSection.accuracy,
                            onTap: () => setState(() => _section = PhilIriThresholdSection.accuracy),
                          ),
                          const SizedBox(width: 4),
                          _CategoryTab(
                            label: 'Speed & GST',
                            overrideCount: speedOverrides,
                            active: _section == PhilIriThresholdSection.speedAndGst,
                            onTap: () => setState(() => _section = PhilIriThresholdSection.speedAndGst),
                          ),
                          const SizedBox(width: 4),
                          _CategoryTab(
                            label: 'Stepping & Reports',
                            overrideCount: stepOverrides,
                            active: _section == PhilIriThresholdSection.steppingAndReports,
                            onTap: () => setState(() => _section = PhilIriThresholdSection.steppingAndReports),
                          ),
                        ],
                      ),
                    ),
                  ),
                  Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      _MiniLayerStat(label: 'Defaults', count: defaultCount, tone: StatusTone.neutral),
                      Text('·', style: TextStyle(color: colors.onSurfaceVariant)),
                      _MiniLayerStat(
                        label: 'Region',
                        count: regionCount,
                        tone: regionCount > 0 ? StatusTone.warn : StatusTone.neutral,
                      ),
                      Text('·', style: TextStyle(color: colors.onSurfaceVariant)),
                      _MiniLayerStat(
                        label: 'School',
                        count: schoolCount,
                        tone: schoolCount > 0 ? StatusTone.good : StatusTone.neutral,
                      ),
                    ],
                  ),
                ],
              ),

              // 3. Explicit Color Legend Bar (unmistakable color key for the active tab)
              _ColorLegendStrip(items: legendItems),

              // 4. Balanced 2-Column Workspace (62% Calibration Tables + Rulers | 38% Live Cut-off Checker)
              AnimatedSwitcher(
                duration: const Duration(milliseconds: 180),
                child: KeyedSubtree(
                  key: ValueKey(_section),
                  child: LayoutBuilder(
                    builder: (context, box) {
                      if (box.maxWidth >= 900) {
                        return Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(flex: 63, child: buildMainCards()),
                            const SizedBox(width: 16),
                            Expanded(flex: 37, child: buildSimulatorPanel()),
                          ],
                        );
                      }
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          buildMainCards(),
                          const SizedBox(height: 16),
                          buildSimulatorPanel(),
                        ],
                      );
                    },
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _LegendItem {
  final String label;
  final Color color;

  const _LegendItem(this.label, this.color);
}

class _ColorLegendStrip extends StatelessWidget {
  final List<_LegendItem> items;

  const _ColorLegendStrip({required this.items});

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
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        child: Wrap(
          spacing: 14,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(
              'COLOR LEGEND',
              style: theme.textTheme.labelSmall?.copyWith(
                color: colors.onSurfaceVariant,
                fontWeight: FontWeight.w800,
                letterSpacing: 0.8,
              ),
            ),
            for (final item in items)
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 11,
                    height: 11,
                    decoration: BoxDecoration(
                      color: item.color,
                      borderRadius: BorderRadius.circular(3),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Text(
                    item.label,
                    style: theme.textTheme.labelMedium?.copyWith(
                      color: colors.onSurface,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
          ],
        ),
      ),
    );
  }
}

class _CategoryTab extends StatelessWidget {
  final String label;
  final int overrideCount;
  final bool active;
  final VoidCallback onTap;

  const _CategoryTab({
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
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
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

class _MiniLayerStat extends StatelessWidget {
  final String label;
  final int count;
  final StatusTone tone;

  const _MiniLayerStat({required this.label, required this.count, required this.tone});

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
        Text(
          label,
          style: theme.textTheme.labelSmall?.copyWith(color: colors.onSurfaceVariant, fontWeight: FontWeight.w600),
        ),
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

class _RulerSegment {
  final String shortRange;
  final String label;
  final int weight;
  final Color color;

  const _RulerSegment({
    required this.shortRange,
    required this.label,
    required this.weight,
    required this.color,
  });
}

class _CalibrationRow {
  final Color color;
  final String band;
  final String range;
  final String rule;
  final _RuleSource source;

  const _CalibrationRow({
    required this.color,
    required this.band,
    required this.range,
    required this.rule,
    required this.source,
  });
}

class _CalibrationCard extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback? onEdit;
  final List<_RulerSegment>? segments;
  final List<String>? ticks;
  final int? activeIndex;
  final List<_CalibrationRow> rows;

  const _CalibrationCard({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.rows,
    this.onEdit,
    this.segments,
    this.ticks,
    this.activeIndex,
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
          // Header
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 16, 14, 12),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 34,
                  height: 34,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: colors.primaryContainer.withValues(alpha: 0.65),
                    borderRadius: BorderRadius.circular(9),
                  ),
                  child: Icon(icon, size: 18, color: colors.onPrimaryContainer),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800),
                      ),
                      const SizedBox(height: 1),
                      Text(
                        subtitle,
                        style: theme.textTheme.bodySmall?.copyWith(color: colors.onSurfaceVariant),
                      ),
                    ],
                  ),
                ),
                if (onEdit != null)
                  TextButton.icon(
                    onPressed: onEdit,
                    icon: const Icon(Icons.edit_outlined, size: 15),
                    label: const Text('Edit'),
                    style: TextButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    ),
                  ),
              ],
            ),
          ),

          // Annotated Segmented Calibration Ruler + Scale Ticks
          if (segments != null && segments!.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 0, 18, 14),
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
                          for (var i = 0; i < segments!.length; i++) ...[
                            if (i > 0) SizedBox(width: 2, child: ColoredBox(color: colors.surfaceContainerLow)),
                            Expanded(
                              flex: segments![i].weight.clamp(1, 500),
                              child: Tooltip(
                                message: '${segments![i].label}: ${segments![i].shortRange}',
                                child: AnimatedContainer(
                                  duration: const Duration(milliseconds: 160),
                                  alignment: Alignment.center,
                                  padding: const EdgeInsets.symmetric(horizontal: 4),
                                  decoration: BoxDecoration(
                                    color: segments![i].color.withValues(
                                      alpha: activeIndex == null || activeIndex == i
                                          ? (dark ? 0.88 : 0.85)
                                          : (dark ? 0.34 : 0.38),
                                    ),
                                  ),
                                  child: Text(
                                    segments![i].shortRange,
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
                  if (ticks != null && ticks!.isNotEmpty) ...[
                    const SizedBox(height: 5),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        for (final tick in ticks!)
                          Text(
                            tick,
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
                ],
              ),
            ),

          // Column Headers
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 7),
            decoration: BoxDecoration(
              color: colors.surfaceContainer,
              border: Border(
                top: BorderSide(color: colors.outlineVariant.withValues(alpha: 0.5)),
                bottom: BorderSide(color: colors.outlineVariant.withValues(alpha: 0.5)),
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
                    'CUT-OFF',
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

          // Compact Aligned Table Rows (highlights active simulated band)
          for (var i = 0; i < rows.length; i++) ...[
            if (i > 0) Divider(height: 1, color: colors.outlineVariant.withValues(alpha: 0.35)),
            _CompactCalibrationRowTile(
              row: rows[i],
              highlighted: activeIndex == i,
            ),
          ],
        ],
      ),
    );
  }
}

class _CompactCalibrationRowTile extends StatelessWidget {
  final _CalibrationRow row;
  final bool highlighted;

  const _CompactCalibrationRowTile({required this.row, required this.highlighted});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final dark = theme.brightness == Brightness.dark;
    final overrideLabel = switch (row.source) {
      _RuleSource.school => 'School',
      _RuleSource.region => 'Region',
      _RuleSource.builtin => null,
    };
    final overrideColor = row.source == _RuleSource.school ? colors.tertiary : colors.secondary;

    return AnimatedContainer(
      duration: const Duration(milliseconds: 150),
      color: highlighted ? row.color.withValues(alpha: dark ? 0.12 : 0.09) : Colors.transparent,
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
      child: Row(
        children: [
          Expanded(
            flex: 4,
            child: Row(
              children: [
                Container(
                  width: 10,
                  height: 10,
                  decoration: BoxDecoration(
                    color: row.color,
                    borderRadius: BorderRadius.circular(3),
                  ),
                ),
                const SizedBox(width: 9),
                Expanded(
                  child: Wrap(
                    spacing: 6,
                    runSpacing: 3,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        row.band,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          fontWeight: highlighted ? FontWeight.w800 : FontWeight.w600,
                          color: colors.onSurface,
                        ),
                      ),
                      if (overrideLabel != null)
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                          decoration: BoxDecoration(
                            color: overrideColor.withValues(alpha: 0.16),
                            borderRadius: BorderRadius.circular(999),
                            border: Border.all(color: overrideColor.withValues(alpha: 0.45)),
                          ),
                          child: Text(
                            overrideLabel,
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: overrideColor,
                              fontWeight: FontWeight.w800,
                              fontSize: 10.5,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            flex: 3,
            child: Text(
              row.range,
              style: theme.textTheme.labelLarge?.copyWith(
                fontWeight: FontWeight.w800,
                color: highlighted ? row.color : colors.onSurface,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
          Expanded(
            flex: 3,
            child: Text(
              row.rule,
              textAlign: TextAlign.right,
              style: theme.textTheme.bodySmall?.copyWith(
                color: colors.onSurfaceVariant,
                fontWeight: FontWeight.w600,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _SimulatorSlider extends StatelessWidget {
  final String label;
  final String valueLabel;
  final double value;
  final double min;
  final double max;
  final String resultLabel;
  final Color accent;
  final ValueChanged<double> onChanged;

  const _SimulatorSlider({
    required this.label,
    required this.valueLabel,
    required this.value,
    required this.min,
    required this.max,
    required this.resultLabel,
    required this.accent,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final dark = theme.brightness == Brightness.dark;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 4,
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(
              label,
              style: theme.textTheme.labelLarge?.copyWith(fontWeight: FontWeight.w700),
            ),
            Text(
              valueLabel,
              style: theme.textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.w800,
                color: accent,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ],
        ),
        SliderTheme(
          data: SliderTheme.of(context).copyWith(
            activeTrackColor: accent,
            thumbColor: accent,
            inactiveTrackColor: colors.surfaceContainerHighest,
            overlayColor: accent.withValues(alpha: 0.16),
            trackHeight: 5,
          ),
          child: Slider(
            value: value.clamp(min, max),
            min: min,
            max: max,
            onChanged: onChanged,
          ),
        ),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            color: accent.withValues(alpha: dark ? 0.16 : 0.11),
            borderRadius: BorderRadius.circular(BasaRadius.small),
            border: Border.all(color: accent.withValues(alpha: 0.45)),
          ),
          child: Row(
            children: [
              Container(
                width: 9,
                height: 9,
                decoration: BoxDecoration(color: accent, borderRadius: BorderRadius.circular(3)),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  resultLabel,
                  style: theme.textTheme.labelLarge?.copyWith(
                    color: accent,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
