// lib/ui/admin/crla_threshold_editing.dart
// The CRLA thresholds screen's admin part: change cut-offs (school, or the
// region for a superadmin), and go back to the region's values. Admin build only.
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
  Future<bool> edit(BuildContext context, int? schoolId, CrlaThresholdLayers layers) async {
    final current = layers.effective.toMap();
    final changes = await showDialog<Map<String, Object?>>(
      context: context,
      builder: (_) => _CrlaThresholdsEditDialog(schoolId: schoolId, current: current),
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

enum _EditTab {
  part1('Part 1 (Scores)'),
  fluency('Part 2 (Fluency %)'),
  comprehension('Part 2 (Comprehension)');

  final String label;
  const _EditTab(this.label);
}

class _CrlaThresholdsEditDialog extends StatefulWidget {
  final int? schoolId;
  final Map<String, Object?> current;

  const _CrlaThresholdsEditDialog({required this.schoolId, required this.current});

  @override
  State<_CrlaThresholdsEditDialog> createState() => _CrlaThresholdsEditDialogState();
}

class _CrlaThresholdsEditDialogState extends State<_CrlaThresholdsEditDialog> {
  _EditTab _tab = _EditTab.part1;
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

    return AlertDialog(
      titlePadding: const EdgeInsets.fromLTRB(24, 22, 24, 10),
      contentPadding: const EdgeInsets.fromLTRB(24, 8, 24, 16),
      actionsPadding: const EdgeInsets.fromLTRB(24, 8, 24, 20),
      title: Row(
        children: [
          const IconBadge(Icons.tune_rounded, size: 42),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: theme.textTheme.titleLarge),
                Text(
                  'Only changed values are saved. Applies to new attempts.',
                  style: theme.textTheme.bodySmall?.copyWith(color: colors.onSurfaceVariant),
                ),
              ],
            ),
          ),
        ],
      ),
      content: SizedBox(
        width: 620,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final t in _EditTab.values)
                  ChoiceChip(
                    label: Text(t.label),
                    selected: _tab == t,
                    visualDensity: VisualDensity.compact,
                    onSelected: (_) => setState(() => _tab = t),
                  ),
              ],
            ),
            if (_error != null) ...[
              const SizedBox(height: 12),
              NoticeBanner(_error!, icon: Icons.error_outline, tone: StatusTone.bad),
            ],
            const SizedBox(height: 12),
            Flexible(
              child: SingleChildScrollView(
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 160),
                  child: switch (_tab) {
                    _EditTab.part1 => _buildPart1Form(context),
                    _EditTab.fluency => _buildFluencyForm(context),
                    _EditTab.comprehension => _buildComprehensionForm(context),
                  },
                ),
              ),
            ),
          ],
        ),
      ),
      actions: [
        OutlinedButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel')),
        FilledButton.icon(
          onPressed: _save,
          icon: const Icon(Icons.save_outlined, size: 18),
          label: const Text('Save changes'),
        ),
      ],
    );
  }

  Widget _buildPart1Form(BuildContext context) {
    final std = _metas.where((m) => m.group == CrlaThresholdGroup.part1Standard).toList();
    final eng = _metas.where((m) => m.group == CrlaThresholdGroup.part1English).toList();
    return Column(
      key: const ValueKey('tab-part1'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        _groupBox(context, 'Part 1 · Mother Tongue & Filipino (0–30 pts)', std),
        const SizedBox(height: 12),
        _groupBox(context, 'Part 1 · English (0–20 pts)', eng),
      ],
    );
  }

  Widget _buildFluencyForm(BuildContext context) {
    final pct = _metas.where((m) => m.group == CrlaThresholdGroup.part2Fluency).toList();
    return Column(
      key: const ValueKey('tab-fluency'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        _groupBox(context, 'Part 2 · Oral Reading Fluency Bands (0%–100%)', pct),
      ],
    );
  }

  Widget _buildComprehensionForm(BuildContext context) {
    final comp = _metas.where((m) => m.group == CrlaThresholdGroup.part2Comprehension).toList();
    return Column(
      key: const ValueKey('tab-comp'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final entry in crlaComprehensionSheetTitles.entries) ...[
          if (entry.key != crlaComprehensionSheetTitles.keys.first) const SizedBox(height: 12),
          _groupBox(
            context,
            '${entry.value.title} (Max ${entry.value.maxQuestions} questions)',
            comp.where((m) => m.sheetGroup == entry.key).toList(),
          ),
        ],
      ],
    );
  }

  Widget _groupBox(BuildContext context, String heading, List<CrlaThresholdMeta> items) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Material(
      color: colors.surfaceContainerLow,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(BasaRadius.medium),
        side: BorderSide(color: colors.outlineVariant.withValues(alpha: 0.7)),
      ),
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              heading,
              style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700, color: colors.primary),
            ),
            const SizedBox(height: 10),
            for (var i = 0; i < items.length; i++) ...[
              if (i > 0) const SizedBox(height: 12),
              if (items[i].isBool)
                SwitchListTile.adaptive(
                  contentPadding: EdgeInsets.zero,
                  title: Text(items[i].title, style: theme.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600)),
                  subtitle: Text(items[i].description, style: theme.textTheme.bodySmall),
                  value: _boolValues[items[i].key] ?? false,
                  onChanged: (v) => setState(() {
                    _boolValues[items[i].key] = v;
                    _error = null;
                  }),
                )
              else
                TextField(
                  controller: _intControllers[items[i].key],
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  onChanged: (_) {
                    if (_error != null) setState(() => _error = null);
                  },
                  decoration: InputDecoration(
                    labelText: items[i].title,
                    helperText: '${items[i].description} (Allowed: ${items[i].min}–${items[i].max})',
                    helperMaxLines: 2,
                    suffixText: items[i].isPercent ? '%' : null,
                  ),
                ),
            ],
          ],
        ),
      ),
    );
  }
}
