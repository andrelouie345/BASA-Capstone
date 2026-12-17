// lib/ui/admin/phil_iri_threshold_editing.dart
// The Phil-IRI thresholds screen's admin part: clean single-column row-based
// calibration modal matching the main screen's 3 category tabs (no cramped
// 2-column grid collisions or orphan bottom-left inputs). Admin build only.
import 'package:flutter/material.dart';

import '../../viewmodels/phil_iri_content_viewmodel.dart';
import '../common/screen_kit.dart';
import '../common/signed_in_user.dart';
import '../phil_iri/phil_iri_thresholds_screen.dart';
import '../theme/basa_theme.dart';

class AdminPhilIriThresholdsEditor extends PhilIriThresholdsEditor {
  const AdminPhilIriThresholdsEditor();

  @override
  bool canEdit(BuildContext context) {
    final me = vmsOf(context).auth.currentUser;
    return me != null && isAdminOrCoordinator(me);
  }

  @override
  Future<bool> edit(
    BuildContext context,
    int? schoolId,
    PhilIriThresholdLayers layers, {
    PhilIriThresholdSection? initialSection,
  }) async {
    final changes = await showDialog<Map<String, Object?>>(
      context: context,
      builder: (_) => _PhilIriThresholdsDialog(
        title: schoolId == null ? 'Region Phil-IRI thresholds' : 'School Phil-IRI thresholds',
        layers: layers,
        initialSection: initialSection ?? PhilIriThresholdSection.accuracy,
      ),
    );
    if (changes == null || changes.isEmpty || !context.mounted) return false;
    final vm = vmsOf(context).philIriContent;
    final saved = await runAction(
      context,
      () => vm.saveThresholds(schoolId: schoolId, changes: changes),
      done: 'Thresholds saved.',
      where: 'PhilIriThresholds',
    );
    if (vm.lastMirrorWarning != null && context.mounted) showNote(context, vm.lastMirrorWarning!);
    return saved != null;
  }

  @override
  Future<bool> reset(BuildContext context, int schoolId) async {
    if (!await confirm(
      context,
      title: "Use the region's thresholds?",
      body: "The school's own cut-offs are removed and the region's rules apply again.",
      action: 'Reset',
    )) {
      return false;
    }
    if (!context.mounted) return false;
    final vm = vmsOf(context).philIriContent;
    return runStep(
      context,
      () => vm.resetSchoolThresholds(schoolId),
      done: 'School thresholds removed.',
      where: 'PhilIriThresholds',
    );
  }
}

enum _ToneDot { critical, low, warn, mid, high }

class _ThresholdFieldMeta {
  final String key;
  final String label;
  final String description;
  final String unit;
  final _ToneDot tone;

  const _ThresholdFieldMeta(this.key, this.label, this.description, this.unit, this.tone);
}

class _PhilIriThresholdsDialog extends StatefulWidget {
  final String title;
  final PhilIriThresholdLayers layers;
  final PhilIriThresholdSection initialSection;

  const _PhilIriThresholdsDialog({
    required this.title,
    required this.layers,
    required this.initialSection,
  });

  @override
  State<_PhilIriThresholdsDialog> createState() => _PhilIriThresholdsDialogState();
}

class _PhilIriThresholdsDialogState extends State<_PhilIriThresholdsDialog> {
  static const _wordReadingFields = [
    _ThresholdFieldMeta('non_reader_max', 'Non-Reader max', 'At or below this % is Non-Reader', '%', _ToneDot.critical),
    _ThresholdFieldMeta('word_reading_struggling_max', 'Struggling max', 'Above Non-Reader up to this %', '%', _ToneDot.low),
    _ThresholdFieldMeta(
      'word_reading_instructional_min',
      'Instructional min',
      'At or above this % (below is Frustration)',
      '%',
      _ToneDot.mid,
    ),
    _ThresholdFieldMeta('word_reading_independent_min', 'Independent min', 'At or above this % is Independent', '%', _ToneDot.high),
  ];

  static const _comprehensionFields = [
    _ThresholdFieldMeta('comprehension_struggling_max', 'Struggling max', 'At or below this % is Struggling', '%', _ToneDot.critical),
    _ThresholdFieldMeta(
      'comprehension_instructional_min',
      'Instructional min',
      'At or above this % (below is Frustration)',
      '%',
      _ToneDot.mid,
    ),
    _ThresholdFieldMeta('comprehension_independent_min', 'Independent min', 'At or above this % is Independent', '%', _ToneDot.high),
  ];

  static const _speedFields = [
    _ThresholdFieldMeta('speed_struggling_max', 'Struggling max', 'At or below this speed is Struggling', 'WPM', _ToneDot.critical),
    _ThresholdFieldMeta('speed_slow_max', 'Slow max', 'Above Struggling up to this speed', 'WPM', _ToneDot.warn),
    _ThresholdFieldMeta('speed_fast_min', 'Fast min', 'At or above this speed (below is Average)', 'WPM', _ToneDot.high),
  ];

  static const _gstFields = [
    _ThresholdFieldMeta('gst_elementary_pass_min', 'Elementary pass min (Grades 4–6)', 'Minimum raw score out of 20', '/ 20', _ToneDot.high),
    _ThresholdFieldMeta('gst_jhs_pass_min', 'Junior High pass min (Grades 7–10)', 'Minimum raw score out of 40', '/ 40', _ToneDot.high),
  ];

  static const _steppingFields = [
    _ThresholdFieldMeta('frustration_four_down_max', '4 levels down max', 'Comprehension at or below this %', '%', _ToneDot.critical),
    _ThresholdFieldMeta('frustration_three_down_max', '3 levels down max', 'Above 4-down up to this %', '%', _ToneDot.low),
    _ThresholdFieldMeta('frustration_two_down_max', '2 levels down max', 'Above 3-down up to this %', '%', _ToneDot.warn),
    _ThresholdFieldMeta('frustration_keep_level_min', 'Keep base level min', 'At or above this % stays at base grade', '%', _ToneDot.high),
  ];

  late PhilIriThresholdSection _section = widget.initialSection;
  late final Map<String, Object?> _initial = widget.layers.effective.toMap();
  late final Map<String, TextEditingController> _controllers;
  late bool _groupLevelsDown = (_initial['group_levels_down'] as bool?) ?? true;
  late final TextEditingController _groupsController;
  String? _errorText;

  @override
  void initState() {
    super.initState();
    final numericFields = [
      ..._wordReadingFields,
      ..._comprehensionFields,
      ..._speedFields,
      ..._gstFields,
      ..._steppingFields,
    ];
    _controllers = {
      for (final f in numericFields) f.key: TextEditingController(text: '${_initial[f.key] ?? ''}'),
    };
    final groups = (_initial['levels_down_groups'] as List?)?.join(', ') ?? '2';
    _groupsController = TextEditingController(text: groups);
  }

  @override
  void dispose() {
    for (final c in _controllers.values) {
      c.dispose();
    }
    _groupsController.dispose();
    super.dispose();
  }

  Color _dotColor(ColorScheme colors, _ToneDot tone) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    Color h(double hue, double sat, double light) => HSLColor.fromAHSL(1.0, hue, sat, light).toColor();
    return switch (tone) {
      _ToneDot.critical => colors.error,
      _ToneDot.low => h(24, dark ? 0.88 : 0.78, dark ? 0.64 : 0.44),
      _ToneDot.warn => h(45, dark ? 0.90 : 0.84, dark ? 0.62 : 0.40),
      _ToneDot.mid => h(205, dark ? 0.82 : 0.74, dark ? 0.65 : 0.40),
      _ToneDot.high => colors.tertiary,
    };
  }

  Map<String, Object?>? _collectChanges() {
    final changes = <String, Object?>{};
    for (final entry in _controllers.entries) {
      final raw = entry.value.text.trim();
      final old = _initial[entry.key];
      if (raw == '$old') continue;
      final parsed = int.tryParse(raw);
      if (parsed == null) {
        setState(() => _errorText = 'Enter a whole number for "${entry.key.replaceAll('_', ' ')}" (got "$raw").');
        return null;
      }
      changes[entry.key] = parsed;
    }

    if (_groupLevelsDown != (_initial['group_levels_down'] as bool?)) {
      changes['group_levels_down'] = _groupLevelsDown;
    }

    final oldGroups = (_initial['levels_down_groups'] as List?)?.join(', ') ?? '';
    final rawGroups = _groupsController.text.trim();
    if (rawGroups != oldGroups) {
      final parts = rawGroups.split(',').map((s) => int.tryParse(s.trim())).toList();
      if (rawGroups.isEmpty || parts.contains(null)) {
        setState(() => _errorText = 'Levels-down groups must be comma-separated whole numbers (e.g. 2).');
        return null;
      }
      changes['levels_down_groups'] = parts.cast<int>();
    }

    setState(() => _errorText = null);
    return changes;
  }

  Widget _fieldSection(String heading, List<_ThresholdFieldMeta> fields) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Text(
            heading.toUpperCase(),
            style: theme.textTheme.labelSmall?.copyWith(
              color: colors.primary,
              fontWeight: FontWeight.w800,
              letterSpacing: 0.8,
            ),
          ),
        ),
        Material(
          color: colors.surfaceContainerLow,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(BasaRadius.medium),
            side: BorderSide(color: colors.outlineVariant.withValues(alpha: 0.6)),
          ),
          clipBehavior: Clip.antiAlias,
          child: Column(
            children: [
              for (var i = 0; i < fields.length; i++) ...[
                if (i > 0) Divider(height: 1, color: colors.outlineVariant.withValues(alpha: 0.35)),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                  child: Row(
                    children: [
                      Container(
                        width: 9,
                        height: 9,
                        decoration: BoxDecoration(
                          color: _dotColor(colors, fields[i].tone),
                          shape: BoxShape.circle,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              fields[i].label,
                              style: theme.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w700),
                            ),
                            const SizedBox(height: 1),
                            Text(
                              fields[i].description,
                              style: theme.textTheme.bodySmall?.copyWith(color: colors.onSurfaceVariant),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 12),
                      SizedBox(
                        width: 112,
                        child: TextField(
                          controller: _controllers[fields[i].key],
                          keyboardType: TextInputType.number,
                          textAlign: TextAlign.right,
                          style: theme.textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.w800,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                          decoration: InputDecoration(
                            isDense: true,
                            filled: true,
                            fillColor: colors.surfaceContainer,
                            contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
                            suffixText: ' ${fields[i].unit}',
                            suffixStyle: theme.textTheme.labelSmall?.copyWith(color: colors.onSurfaceVariant),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    Widget tabPill(PhilIriThresholdSection sec, String label) {
      final active = _section == sec;
      return Material(
        color: active ? colors.primaryContainer : Colors.transparent,
        borderRadius: BorderRadius.circular(BasaRadius.small),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => setState(() => _section = sec),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
            child: Text(
              label,
              style: theme.textTheme.labelMedium?.copyWith(
                color: active ? colors.onPrimaryContainer : colors.onSurfaceVariant,
                fontWeight: active ? FontWeight.w800 : FontWeight.w600,
              ),
            ),
          ),
        ),
      );
    }

    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(BasaRadius.large)),
      clipBehavior: Clip.antiAlias,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 560, maxHeight: 680),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Modal Header
            Padding(
              padding: const EdgeInsets.fromLTRB(22, 20, 14, 14),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          widget.title,
                          style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          'Only values you change are saved. Boundaries must increase in order.',
                          style: theme.textTheme.bodySmall?.copyWith(color: colors.onSurfaceVariant),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'Close',
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close_rounded),
                  ),
                ],
              ),
            ),

            // Matching 3-Tab Switcher
            Padding(
              padding: const EdgeInsets.fromLTRB(22, 0, 22, 14),
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Container(
                  padding: const EdgeInsets.all(3),
                  decoration: BoxDecoration(
                    color: colors.surfaceContainerLow,
                    borderRadius: BorderRadius.circular(BasaRadius.medium),
                    border: Border.all(color: colors.outlineVariant.withValues(alpha: 0.7)),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      tabPill(PhilIriThresholdSection.accuracy, 'Reading & Comp'),
                      const SizedBox(width: 3),
                      tabPill(PhilIriThresholdSection.speedAndGst, 'Speed & GST'),
                      const SizedBox(width: 3),
                      tabPill(PhilIriThresholdSection.steppingAndReports, 'Stepping & Reports'),
                    ],
                  ),
                ),
              ),
            ),

            Divider(height: 1, color: colors.outlineVariant.withValues(alpha: 0.5)),

            // Scrollable Clean Single-Column Settings Body
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(22, 16, 22, 20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (_errorText != null) ...[
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                        decoration: BoxDecoration(
                          color: colors.errorContainer,
                          borderRadius: BorderRadius.circular(BasaRadius.small),
                        ),
                        child: Text(_errorText!, style: TextStyle(color: colors.onErrorContainer)),
                      ),
                      const SizedBox(height: 14),
                    ],
                    if (_section == PhilIriThresholdSection.accuracy) ...[
                      _fieldSection('Word Reading Accuracy (0–100%)', _wordReadingFields),
                      const SizedBox(height: 18),
                      _fieldSection('Comprehension Accuracy (0–100%)', _comprehensionFields),
                    ] else if (_section == PhilIriThresholdSection.speedAndGst) ...[
                      _fieldSection('Oral Reading Speed (WPM)', _speedFields),
                      const SizedBox(height: 18),
                      _fieldSection('GST Screening Pass Cut-offs', _gstFields),
                    ] else ...[
                      _fieldSection('Frustration Grade-Level Stepping', _steppingFields),
                      const SizedBox(height: 18),
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: Text(
                          'REPORT LEVEL-DOWN GROUPING',
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: colors.primary,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 0.8,
                          ),
                        ),
                      ),
                      Material(
                        color: colors.surfaceContainerLow,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(BasaRadius.medium),
                          side: BorderSide(color: colors.outlineVariant.withValues(alpha: 0.6)),
                        ),
                        clipBehavior: Clip.antiAlias,
                        child: Column(
                          children: [
                            SwitchListTile(
                              title: const Text('Group levels down in reports'),
                              subtitle: const Text('Combines levels into report columns like 2-LD and 3-LD'),
                              value: _groupLevelsDown,
                              onChanged: (v) => setState(() => _groupLevelsDown = v),
                            ),
                            Divider(height: 1, color: colors.outlineVariant.withValues(alpha: 0.35)),
                            Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                              child: Row(
                                children: [
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          'Grouping cut-offs',
                                          style: theme.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w700),
                                        ),
                                        const SizedBox(height: 2),
                                        Text(
                                          'Comma-separated whole numbers (e.g. 2 → 1–2 down = 2-LD)',
                                          style: theme.textTheme.bodySmall?.copyWith(color: colors.onSurfaceVariant),
                                        ),
                                      ],
                                    ),
                                  ),
                                  const SizedBox(width: 12),
                                  SizedBox(
                                    width: 112,
                                    child: TextField(
                                      controller: _groupsController,
                                      textAlign: TextAlign.right,
                                      style: theme.textTheme.titleSmall?.copyWith(
                                        fontWeight: FontWeight.w800,
                                        fontFeatures: const [FontFeature.tabularFigures()],
                                      ),
                                      decoration: InputDecoration(
                                        isDense: true,
                                        filled: true,
                                        fillColor: colors.surfaceContainer,
                                        contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),

            // Footer Actions
            Container(
              padding: const EdgeInsets.fromLTRB(22, 12, 22, 16),
              decoration: BoxDecoration(
                color: colors.surfaceContainerLow,
                border: Border(top: BorderSide(color: colors.outlineVariant.withValues(alpha: 0.5))),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel')),
                  const SizedBox(width: 10),
                  FilledButton.icon(
                    onPressed: () {
                      final changes = _collectChanges();
                      if (changes == null) return;
                      Navigator.of(context).pop(changes);
                    },
                    icon: const Icon(Icons.check_rounded, size: 18),
                    label: const Text('Save changes'),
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
