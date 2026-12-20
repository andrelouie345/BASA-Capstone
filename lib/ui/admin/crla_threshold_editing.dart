// lib/ui/admin/crla_threshold_editing.dart
// The CRLA thresholds screen's admin part: concise 3-tab row-based edit modal
// (school override, or region defaults for superadmin) and reset to region
// values. Admin build only.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/models/crla_types.dart';
import '../../viewmodels/crla_threshold_viewmodel.dart';
import '../common/screen_kit.dart';
import '../common/signed_in_user.dart';
import '../crla/crla_thresholds_screen.dart';
import '../theme/basa_theme.dart';

class AdminCrlaThresholdsEditor extends CrlaThresholdsEditor {
  const AdminCrlaThresholdsEditor();

  @override
  bool canEdit(BuildContext context) {
    final me = vmsOf(context).auth.currentUser;
    return me != null && isAdminOrCoordinator(me);
  }

  @override
  Future<bool> edit(
    BuildContext context,
    int? schoolId,
    CrlaThresholdLayers layers, {
    CrlaThresholdTab? initialTab,
  }) async {
    final current = layers.effective.toMap();
    final changes = await showDialog<Map<String, Object?>>(
      context: context,
      builder: (_) => _CrlaThresholdsEditDialog(
        schoolId: schoolId,
        current: current,
        initialTab: initialTab ?? CrlaThresholdTab.part1,
      ),
    );
    if (changes == null || changes.isEmpty || !context.mounted) return false;
    final vm = vmsOf(context).crlaThresholds;
    final saved = await runAction(
      context,
      () => vm.saveThresholds(schoolId: schoolId, changes: changes),
      done: 'Thresholds saved. Profiles of new attempts use them.',
      where: 'CrlaThresholds',
    );
    if (vm.lastMirrorWarning != null && context.mounted) showNote(context, vm.lastMirrorWarning!);
    return saved != null;
  }

  @override
  Future<bool> reset(BuildContext context, int schoolId) async {
    if (!await confirm(
      context,
      title: "Use the region's thresholds?",
      body: "The school's own cut-offs are removed.",
      action: 'Reset',
    )) {
      return false;
    }
    if (!context.mounted) return false;
    final vm = vmsOf(context).crlaThresholds;
    return runStep(
      context,
      () => vm.resetSchoolThresholds(schoolId),
      done: 'School thresholds removed.',
      where: 'CrlaThresholds',
    );
  }
}

class _CrlaThresholdsEditDialog extends StatefulWidget {
  final int? schoolId;
  final Map<String, Object?> current;
  final CrlaThresholdTab initialTab;

  const _CrlaThresholdsEditDialog({
    required this.schoolId,
    required this.current,
    required this.initialTab,
  });

  @override
  State<_CrlaThresholdsEditDialog> createState() => _CrlaThresholdsEditDialogState();
}

class _CrlaThresholdsEditDialogState extends State<_CrlaThresholdsEditDialog> {
  late CrlaThresholdTab _tab = widget.initialTab;
  String? _error;

  late final Map<String, TextEditingController> _intControllers;
  late final Map<String, bool> _boolValues;
  late final List<CrlaThresholdMeta> _metas;

  @override
  void initState() {
    super.initState();
    _metas = [for (final k in widget.current.keys) crlaThresholdMetaFor(k)];
    _intControllers = {};
    _boolValues = {};
    for (final entry in widget.current.entries) {
      if (entry.value is bool) {
        _boolValues[entry.key] = entry.value as bool;
      } else {
        _intControllers[entry.key] = TextEditingController(text: '${entry.value ?? ''}');
      }
    }
  }

  @override
  void dispose() {
    for (final c in _intControllers.values) {
      c.dispose();
    }
    super.dispose();
  }

  void _save() {
    final merged = Map<String, Object?>.of(widget.current);
    final changes = <String, Object?>{};

    for (final meta in _metas) {
      final oldVal = widget.current[meta.key];
      if (meta.isBool) {
        final next = _boolValues[meta.key] ?? false;
        merged[meta.key] = next;
        if (next != oldVal) changes[meta.key] = next;
      } else {
        final raw = _intControllers[meta.key]!.text.trim();
        final parsed = int.tryParse(raw);
        if (parsed == null) {
          setState(() => _error = '${meta.title}: enter a whole number.');
          return;
        }
        merged[meta.key] = parsed;
        if (parsed != oldVal) changes[meta.key] = parsed;
      }
    }

    if (changes.isEmpty) {
      Navigator.of(context).pop(<String, Object?>{});
      return;
    }

    try {
      CrlaThresholds.fromMap(merged).validate();
    } on ArgumentError catch (e) {
      setState(() => _error = '${e.message}');
      return;
    }

    Navigator.of(context).pop(changes);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final title = widget.schoolId == null ? 'Edit Region CRLA Thresholds' : 'Edit School CRLA Thresholds';

    Widget tabPill(CrlaThresholdTab t, String label) {
      final active = _tab == t;
      return Material(
        color: active ? colors.primaryContainer : Colors.transparent,
        borderRadius: BorderRadius.circular(BasaRadius.small),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => setState(() => _tab = t),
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
        constraints: const BoxConstraints(maxWidth: 580, maxHeight: 680),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Header
            Padding(
              padding: const EdgeInsets.fromLTRB(22, 18, 14, 12),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(title, style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800)),
                        const SizedBox(height: 2),
                        Text(
                          'Only changed values are saved. Applies to new attempts.',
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

            // Matching 3-tab switcher
            Padding(
              padding: const EdgeInsets.fromLTRB(22, 0, 22, 12),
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
                      tabPill(CrlaThresholdTab.part1, 'Part 1'),
                      const SizedBox(width: 3),
                      tabPill(CrlaThresholdTab.fluency, 'Fluency %'),
                      const SizedBox(width: 3),
                      tabPill(CrlaThresholdTab.comprehension, 'Comprehension'),
                    ],
                  ),
                ),
              ),
            ),

            Divider(height: 1, color: colors.outlineVariant.withValues(alpha: 0.5)),

            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(22, 16, 22, 20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (_error != null) ...[
                      NoticeBanner(_error!, icon: Icons.error_outline, tone: StatusTone.bad),
                      const SizedBox(height: 14),
                    ],
                    switch (_tab) {
                      CrlaThresholdTab.part1 => Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            _sectionBox(
                              context,
                              'Mother Tongue & Filipino (0–30 pts)',
                              _metas.where((m) => m.group == CrlaThresholdGroup.part1Standard).toList(),
                            ),
                            const SizedBox(height: 16),
                            _sectionBox(
                              context,
                              'English (0–20 pts)',
                              _metas.where((m) => m.group == CrlaThresholdGroup.part1English).toList(),
                            ),
                          ],
                        ),
                      CrlaThresholdTab.fluency => _sectionBox(
                          context,
                          'Oral Reading Fluency (0–100%)',
                          _metas.where((m) => m.group == CrlaThresholdGroup.part2Fluency).toList(),
                        ),
                      CrlaThresholdTab.comprehension => Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            for (final entry in crlaComprehensionSheetTitles.entries) ...[
                              if (entry.key != crlaComprehensionSheetTitles.keys.first) const SizedBox(height: 16),
                              _sectionBox(
                                context,
                                '${entry.value.title} (${entry.value.maxQuestions} Qs)',
                                _metas.where((m) => m.sheetGroup == entry.key).toList(),
                              ),
                            ],
                          ],
                        ),
                    },
                  ],
                ),
              ),
            ),

            // Footer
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
                    onPressed: _save,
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

  Widget _sectionBox(BuildContext context, String heading, List<CrlaThresholdMeta> items) {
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
              for (var i = 0; i < items.length; i++) ...[
                if (i > 0) Divider(height: 1, color: colors.outlineVariant.withValues(alpha: 0.35)),
                if (items[i].isBool)
                  SwitchListTile.adaptive(
                    title: Text(items[i].title, style: theme.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w700)),
                    subtitle: Text(items[i].description, style: theme.textTheme.bodySmall),
                    value: _boolValues[items[i].key] ?? false,
                    onChanged: (v) => setState(() {
                      _boolValues[items[i].key] = v;
                      _error = null;
                    }),
                  )
                else
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                items[i].title,
                                style: theme.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w700),
                              ),
                              Text(
                                '${items[i].description} (${items[i].min}–${items[i].max})',
                                style: theme.textTheme.bodySmall?.copyWith(color: colors.onSurfaceVariant),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 12),
                        SizedBox(
                          width: 108,
                          child: TextField(
                            controller: _intControllers[items[i].key],
                            keyboardType: TextInputType.number,
                            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                            textAlign: TextAlign.right,
                            onChanged: (_) {
                              if (_error != null) setState(() => _error = null);
                            },
                            style: theme.textTheme.titleSmall?.copyWith(
                              fontWeight: FontWeight.w800,
                              fontFeatures: const [FontFeature.tabularFigures()],
                            ),
                            decoration: InputDecoration(
                              isDense: true,
                              filled: true,
                              fillColor: colors.surfaceContainer,
                              contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
                              suffixText: items[i].isPercent ? ' %' : items[i].valueSuffix,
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
}
