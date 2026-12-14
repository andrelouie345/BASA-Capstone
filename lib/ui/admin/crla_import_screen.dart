// lib/ui/admin/crla_import_screen.dart
// Scoresheet import (docs/handoff/screens/crla.md): Google Classroom-style
// flow to choose a Grade 1–3 class, drag-and-drop or browse for a filled DepEd
// CRLA2 (.xlsx) workbook, automatically check learner rows, and import.
// Admin build only.
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:desktop_drop/desktop_drop.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;

import '../../core/models/crla_assessment.dart';
import '../../core/models/section.dart';
import '../../viewmodels/crla_import_viewmodel.dart';
import '../common/error_display.dart';
import '../common/pickers.dart';
import '../common/screen_kit.dart';
import '../crla/crla_section_screen.dart';
import '../theme/basa_theme.dart';
import 'admin_scope.dart';

typedef WorkbookPickerCallback = Future<PickedWorkbook?> Function();

class PickedWorkbook {
  final String name;
  final Uint8List bytes;
  final String? path;

  const PickedWorkbook({required this.name, required this.bytes, this.path});
}

class CrlaImportScreen extends StatefulWidget {
  /// Optional hook for tests to supply a workbook without opening the OS dialog.
  final WorkbookPickerCallback? pickWorkbook;

  const CrlaImportScreen({super.key, this.pickWorkbook});

  @override
  State<CrlaImportScreen> createState() => _CrlaImportScreenState();
}

enum _ReviewFilter { all, ready, skipped, issues }

class _CrlaImportScreenState extends State<CrlaImportScreen> {
  final _rowSearchController = TextEditingController();

  Section? _section;
  bool _autoSelectedInitialSection = false;
  CrlaRound? _round; // null = match round from workbook
  bool _again = false;
  bool _optionsExpanded = false;
  int _reload = 0;

  PickedWorkbook? _workbook;
  String? _fileMessage;
  bool _isDragging = false;

  bool _checking = false;
  bool _importing = false;
  int _checkToken = 0;
  CrlaImportPreview? _preview;
  String? _previewError;
  CrlaImportResult? _doneResult;
  bool _bannerDismissed = false;

  String _rowSearch = '';
  _ReviewFilter _filter = _ReviewFilter.all;

  @override
  void dispose() {
    _rowSearchController.dispose();
    super.dispose();
  }

  Future<void> _browseFile() async {
    if (_checking || _importing) return;
    setState(() => _fileMessage = null);

    PickedWorkbook? picked;
    if (widget.pickWorkbook != null) {
      picked = await widget.pickWorkbook!();
    } else {
      final result = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: const ['xlsx'],
        withData: true,
        lockParentWindow: true,
        dialogTitle: 'Select filled CRLA2 scoresheet (.xlsx)',
      );
      if (result == null || result.files.isEmpty) return;
      final file = result.files.single;
      var bytes = file.bytes;
      final filePath = file.path;
      if (bytes == null && filePath != null && filePath.isNotEmpty) {
        bytes = await File(filePath).readAsBytes();
      }
      if (bytes == null) {
        if (!mounted) return;
        setState(() => _fileMessage = 'Could not read the selected file. Please try another copy.');
        return;
      }
      picked = PickedWorkbook(
        name: file.name.isNotEmpty ? file.name : p.basename(filePath ?? 'scoresheet.xlsx'),
        bytes: bytes,
        path: filePath,
      );
    }

    if (!mounted || picked == null) return;
    await _acceptWorkbook(picked);
  }

  Future<void> _handleDrop(DropDoneDetails details) async {
    if (_checking || _importing) return;
    if (details.files.isEmpty) return;
    final dropped = details.files.first;
    final name = dropped.name.isNotEmpty ? dropped.name : p.basename(dropped.path);
    if (!name.toLowerCase().endsWith('.xlsx')) {
      setState(() {
        _fileMessage = '"$name" is not an Excel (.xlsx) file. Please drop a .xlsx scoresheet.';
      });
      return;
    }
    try {
      final bytes = await dropped.readAsBytes();
      if (!mounted) return;
      await _acceptWorkbook(
        PickedWorkbook(
          name: name,
          bytes: bytes,
          path: dropped.path.isEmpty ? null : dropped.path,
        ),
      );
    } catch (e, st) {
      debugPrint('CrlaImport drop read failed: $e\n$st');
      if (!mounted) return;
      setState(() => _fileMessage = 'Could not open "$name". Please try Browse files instead.');
    }
  }

  Future<void> _acceptWorkbook(PickedWorkbook picked) async {
    if (!picked.name.toLowerCase().endsWith('.xlsx')) {
      setState(() {
        _fileMessage = '"${picked.name}" is not an Excel (.xlsx) file. Please select a .xlsx scoresheet.';
      });
      return;
    }
    if (picked.bytes.isEmpty) {
      setState(() {
        _fileMessage = '"${picked.name}" appears to be empty. Please choose a filled scoresheet.';
      });
      return;
    }

    setState(() {
      _workbook = picked;
      _fileMessage = null;
      _doneResult = null;
      _bannerDismissed = false;
      _preview = null;
      _previewError = null;
      _filter = _ReviewFilter.all;
      _rowSearchController.clear();
      _rowSearch = '';
    });

    await _runPreview();
  }

  void _clearWorkbook() {
    if (_checking || _importing) return;
    setState(() {
      _checkToken++;
      _workbook = null;
      _fileMessage = null;
      _preview = null;
      _previewError = null;
      _doneResult = null;
      _bannerDismissed = false;
      _filter = _ReviewFilter.all;
      _rowSearchController.clear();
      _rowSearch = '';
    });
  }

  Future<void> _runPreview({bool reloadFromDisk = false}) async {
    final section = _section;
    var wb = _workbook;
    if (section == null || section.id == null || wb == null) return;

    if (reloadFromDisk && wb.path != null && File(wb.path!).existsSync()) {
      final refreshedBytes = await File(wb.path!).readAsBytes();
      if (!mounted) return;
      wb = PickedWorkbook(name: wb.name, bytes: refreshedBytes, path: wb.path);
      _workbook = wb;
    }

    final vm = AdminScope.of(context).crlaImport;
    final token = ++_checkToken;
    setState(() {
      _checking = true;
      _previewError = null;
      _doneResult = null;
    });

    try {
      final prev = await vm.preview(section.id!, wb.bytes, round: _round, again: _again);
      if (!mounted || token != _checkToken) return;
      setState(() {
        _checking = false;
        _preview = prev;
        _previewError = null;
        _filter = _ReviewFilter.all;
      });
    } catch (e, st) {
      debugPrint('CrlaImport preview failed: $e\n$st');
      if (!mounted || token != _checkToken) return;
      setState(() {
        _checking = false;
        _preview = null;
        _previewError = errorMessageFor(e, where: 'CrlaImport');
      });
    }
  }

  Future<void> _runImport() async {
    final section = _section;
    final wb = _workbook;
    if (section == null || section.id == null || wb == null || _checking || _importing) return;
    final vm = AdminScope.of(context).crlaImport;
    setState(() => _importing = true);

    final res = await runAction(context, () async {
      return vm.importScoresheet(section.id!, wb.bytes, round: _round, again: _again);
    }, where: 'CrlaImport');

    if (!mounted) return;
    setState(() {
      _importing = false;
      if (res != null) {
        _preview = res.preview;
        _doneResult = res;
        _bannerDismissed = false;
      }
    });
  }

  void _onSectionChanged(Section? section) {
    setState(() {
      _section = section;
      _doneResult = null;
      _bannerDismissed = false;
      _preview = null;
      _previewError = null;
      _filter = _ReviewFilter.all;
      _rowSearchController.clear();
      _rowSearch = '';
    });
    if (section != null && _workbook != null) {
      _runPreview();
    }
  }

  void _onRoundChanged(CrlaRound? round) {
    setState(() {
      _round = round;
      _doneResult = null;
      _bannerDismissed = false;
    });
    if (_section != null && _workbook != null) {
      _runPreview();
    }
  }

  void _onAgainChanged(bool value) {
    setState(() {
      _again = value;
      _doneResult = null;
      _bannerDismissed = false;
    });
    if (_section != null && _workbook != null) {
      _runPreview();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Scoresheet import'),
        actions: [
          IconButton(
            tooltip: 'Refresh classes',
            icon: const Icon(Icons.refresh_rounded),
            onPressed: (_checking || _importing) ? null : () => setState(() => _reload++),
          ),
        ],
      ),
      body: PageBody(
        maxWidth: 780,
        children: [
          LoadView<_ImportDirectoryData>(
            where: 'CrlaImport',
            reloadKey: _reload,
            loadingLabel: 'Loading your Grade 1–3 classes…',
            load: (vms) async {
              final all = await vms.section.localSections();
              final sections = all.where((s) => const {'1', '2', '3'}.contains(s.gradeLevel.trim())).toList()
                ..sort((a, b) {
                  final y = b.schoolYear.compareTo(a.schoolYear);
                  if (y != 0) return y;
                  final g = _gradeNum(a.gradeLevel).compareTo(_gradeNum(b.gradeLevel));
                  if (g != 0) return g;
                  return a.sectionName.toLowerCase().compareTo(b.sectionName.toLowerCase());
                });
              final schoolNames = await schoolNamesIfSeveral(vms, all);
              return _ImportDirectoryData(sections: sections, schoolNames: schoolNames);
            },
            builder: (context, data, _) {
              if (!_autoSelectedInitialSection && _section == null && data.sections.length == 1) {
                _autoSelectedInitialSection = true;
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  if (!mounted || _section != null) return;
                  _onSectionChanged(data.sections.first);
                });
              }

              final activeSection = _section == null
                  ? null
                  : data.sections.where((s) => s.id == _section!.id).firstOrNull;

              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _ClassroomClassCard(
                    sections: data.sections,
                    schoolNames: data.schoolNames,
                    selectedSection: activeSection,
                    enabled: !_checking && !_importing,
                    onChanged: _onSectionChanged,
                  ),
                  const SizedBox(height: 16),
                  _ClassroomUploadCard(
                    workbook: _workbook,
                    fileMessage: _fileMessage,
                    isDragging: _isDragging,
                    busy: _checking || _importing,
                    round: _round,
                    again: _again,
                    optionsExpanded: _optionsExpanded,
                    onToggleOptions: () => setState(() => _optionsExpanded = !_optionsExpanded),
                    onRoundChanged: _onRoundChanged,
                    onAgainChanged: _onAgainChanged,
                    onBrowse: _browseFile,
                    onClear: _clearWorkbook,
                    onDragEntered: () => setState(() => _isDragging = true),
                    onDragExited: () => setState(() => _isDragging = false),
                    onDragDone: (details) {
                      setState(() => _isDragging = false);
                      _handleDrop(details);
                    },
                  ),
                  if (activeSection != null && _workbook != null) ...[
                    const SizedBox(height: 16),
                    AnimatedSwitcher(
                      duration: const Duration(milliseconds: 220),
                      child: _checking
                          ? const _CheckingCard(key: ValueKey('checking'))
                          : _previewError != null
                              ? _CheckErrorCard(
                                  key: const ValueKey('check-error'),
                                  message: _previewError!,
                                  onRetry: () => _runPreview(),
                                )
                              : _preview != null
                                  ? _ClassroomReviewCard(
                                      key: ValueKey(
                                        'review-${_preview!.section.id}-${_preview!.round.name}-${_preview!.rows.length}',
                                      ),
                                      preview: _preview!,
                                      doneResult: _doneResult,
                                      bannerDismissed: _bannerDismissed,
                                      importing: _importing,
                                      hasDiskPath: _workbook?.path != null,
                                      filter: _filter,
                                      rowSearch: _rowSearch,
                                      rowSearchController: _rowSearchController,
                                      onFilterChanged: (f) => setState(() => _filter = f),
                                      onRowSearchChanged: (v) => setState(() => _rowSearch = v),
                                      onClearRowSearch: () => setState(() {
                                        _rowSearchController.clear();
                                        _rowSearch = '';
                                      }),
                                      onDismissBanner: () => setState(() => _bannerDismissed = true),
                                      onImportAnother: _clearWorkbook,
                                      onRecheck: () => _runPreview(reloadFromDisk: true),
                                      onImport: _runImport,
                                    )
                                  : const SizedBox.shrink(),
                    ),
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

class _ImportDirectoryData {
  final List<Section> sections;
  final Map<int, String>? schoolNames;

  const _ImportDirectoryData({required this.sections, required this.schoolNames});
}

class _ClassroomClassCard extends StatelessWidget {
  final List<Section> sections;
  final Map<int, String>? schoolNames;
  final Section? selectedSection;
  final bool enabled;
  final ValueChanged<Section?> onChanged;

  const _ClassroomClassCard({
    required this.sections,
    required this.schoolNames,
    required this.selectedSection,
    required this.enabled,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: colors.surfaceContainerLow,
        borderRadius: BorderRadius.circular(BasaRadius.large),
        border: Border.all(color: colors.outlineVariant.withValues(alpha: 0.75)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const _StepHeader(
            step: '1',
            title: 'Choose your class',
            subtitle: 'Select the Grade 1–3 class you want to import scores into.',
          ),
          const SizedBox(height: 14),
          if (sections.isEmpty)
            const NoticeBanner(
              'No Grade 1–3 classes are on this device yet. Sync your data first.',
              icon: Icons.cloud_download_outlined,
            )
          else
            DropdownButtonFormField<Section>(
              key: ValueKey<int?>(selectedSection?.id),
              initialValue: selectedSection,
              isExpanded: true,
              decoration: InputDecoration(
                labelText: 'Class / Section',
                hintText: 'Choose a class',
                prefixIcon: const Icon(Icons.class_outlined),
                filled: true,
                fillColor: colors.surfaceContainerLowest,
              ),
              items: [
                for (final s in sections)
                  DropdownMenuItem<Section>(
                    value: s,
                    child: Text(sectionLabel(s, schoolNames), overflow: TextOverflow.ellipsis),
                  ),
              ],
              onChanged: enabled ? onChanged : null,
            ),
        ],
      ),
    );
  }
}

class _ClassroomUploadCard extends StatelessWidget {
  final PickedWorkbook? workbook;
  final String? fileMessage;
  final bool isDragging;
  final bool busy;
  final CrlaRound? round;
  final bool again;
  final bool optionsExpanded;
  final VoidCallback onToggleOptions;
  final ValueChanged<CrlaRound?> onRoundChanged;
  final ValueChanged<bool> onAgainChanged;
  final VoidCallback onBrowse;
  final VoidCallback onClear;
  final VoidCallback onDragEntered;
  final VoidCallback onDragExited;
  final ValueChanged<DropDoneDetails> onDragDone;

  const _ClassroomUploadCard({
    required this.workbook,
    required this.fileMessage,
    required this.isDragging,
    required this.busy,
    required this.round,
    required this.again,
    required this.optionsExpanded,
    required this.onToggleOptions,
    required this.onRoundChanged,
    required this.onAgainChanged,
    required this.onBrowse,
    required this.onClear,
    required this.onDragEntered,
    required this.onDragExited,
    required this.onDragDone,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: colors.surfaceContainerLow,
        borderRadius: BorderRadius.circular(BasaRadius.large),
        border: Border.all(color: colors.outlineVariant.withValues(alpha: 0.75)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const _StepHeader(
            step: '2',
            title: 'Upload your scoresheet',
            subtitle: 'Add the filled DepEd CRLA2 Excel file (.xlsx) from your computer.',
          ),
          const SizedBox(height: 14),
          DropTarget(
            enable: !busy,
            onDragEntered: (_) => onDragEntered(),
            onDragExited: (_) => onDragExited(),
            onDragDone: onDragDone,
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 200),
              child: workbook == null
                  ? _ClassroomDropZone(
                      key: const ValueKey('dropzone-empty'),
                      isDragging: isDragging,
                      busy: busy,
                      onBrowse: onBrowse,
                    )
                  : _AttachedWorkbookCard(
                      key: ValueKey('attached-${workbook!.name}-${workbook!.bytes.length}'),
                      workbook: workbook!,
                      isDragging: isDragging,
                      busy: busy,
                      onBrowse: onBrowse,
                      onClear: onClear,
                    ),
            ),
          ),
          if (fileMessage != null) ...[
            const SizedBox(height: 12),
            NoticeBanner(fileMessage!, icon: Icons.info_outline_rounded),
          ],
          const SizedBox(height: 12),
          InkWell(
            borderRadius: BorderRadius.circular(BasaRadius.small),
            onTap: onToggleOptions,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
              child: Row(
                children: [
                  Icon(Icons.tune_rounded, size: 18, color: colors.onSurfaceVariant),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Import options (optional)',
                          style: theme.textTheme.labelLarge?.copyWith(color: colors.onSurfaceVariant),
                        ),
                        Text(
                          '${round == null ? 'Matches file' : round!.label} · ${again ? 'Allow retake' : 'Skip existing'}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall?.copyWith(color: colors.onSurfaceVariant),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Icon(
                    optionsExpanded ? Icons.expand_less_rounded : Icons.expand_more_rounded,
                    color: colors.onSurfaceVariant,
                  ),
                ],
              ),
            ),
          ),
          if (optionsExpanded) ...[
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: colors.surfaceContainerLowest,
                borderRadius: BorderRadius.circular(BasaRadius.medium),
                border: Border.all(color: colors.outlineVariant.withValues(alpha: 0.7)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Assessment period', style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w600)),
                  const SizedBox(height: 4),
                  Text(
                    'Leave on "Same as file" unless you want to save all scores under a different period.',
                    style: theme.textTheme.bodySmall?.copyWith(color: colors.onSurfaceVariant),
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      ChoiceChip(
                        label: const Text('Same as file'),
                        selected: round == null,
                        onSelected: busy ? null : (_) => onRoundChanged(null),
                      ),
                      for (final r in CrlaRound.values)
                        ChoiceChip(
                          label: Text(r.label),
                          selected: round == r,
                          onSelected: busy ? null : (_) => onRoundChanged(round == r ? null : r),
                        ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Divider(height: 1, color: colors.outlineVariant.withValues(alpha: 0.5)),
                  const SizedBox(height: 6),
                  Material(
                    color: Colors.transparent,
                    child: SwitchListTile.adaptive(
                      contentPadding: EdgeInsets.zero,
                      value: again,
                      onChanged: busy ? null : onAgainChanged,
                      title: Text(
                        'Allow a new attempt if learner already has a score',
                        style: theme.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600),
                      ),
                      subtitle: Text(
                        'Off by default to avoid duplicates. Turn on only when re-testing learners in the same period.',
                        style: theme.textTheme.bodySmall?.copyWith(color: colors.onSurfaceVariant),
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

class _ClassroomDropZone extends StatelessWidget {
  final bool isDragging;
  final bool busy;
  final VoidCallback onBrowse;

  const _ClassroomDropZone({
    super.key,
    required this.isDragging,
    required this.busy,
    required this.onBrowse,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    final borderColor = isDragging ? colors.primary : colors.outlineVariant.withValues(alpha: 0.95);
    final fillColor = isDragging ? colors.primary.withValues(alpha: 0.08) : colors.surfaceContainerLowest;

    return Material(
      color: Colors.transparent,
      borderRadius: BorderRadius.circular(BasaRadius.medium),
      child: InkWell(
        onTap: busy ? null : onBrowse,
        borderRadius: BorderRadius.circular(BasaRadius.medium),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          decoration: BoxDecoration(
            color: fillColor,
            borderRadius: BorderRadius.circular(BasaRadius.medium),
          ),
          child: CustomPaint(
            painter: _DashedRRectPainter(
              color: borderColor,
              strokeWidth: isDragging ? 2.0 : 1.5,
              radius: BasaRadius.medium,
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 30),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  AnimatedContainer(
                    duration: const Duration(milliseconds: 160),
                    width: 60,
                    height: 60,
                    decoration: BoxDecoration(
                      color: isDragging ? colors.primary : colors.primaryContainer,
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      isDragging ? Icons.file_download_outlined : Icons.cloud_upload_outlined,
                      size: 30,
                      color: isDragging ? colors.onPrimary : colors.onPrimaryContainer,
                    ),
                  ),
                  const SizedBox(height: 14),
                  Text(
                    isDragging ? 'Drop your Excel file here' : 'Drag your scoresheet here',
                    textAlign: TextAlign.center,
                    style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'DepEd CRLA2 Excel file (.xlsx) · or choose a file from your computer',
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodyMedium?.copyWith(color: colors.onSurfaceVariant),
                  ),
                  const SizedBox(height: 16),
                  FilledButton.icon(
                    onPressed: busy ? null : onBrowse,
                    icon: const Icon(Icons.folder_open_rounded, size: 18),
                    label: const Text('Browse files'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _AttachedWorkbookCard extends StatelessWidget {
  final PickedWorkbook workbook;
  final bool isDragging;
  final bool busy;
  final VoidCallback onBrowse;
  final VoidCallback onClear;

  const _AttachedWorkbookCard({
    super.key,
    required this.workbook,
    required this.isDragging,
    required this.busy,
    required this.onBrowse,
    required this.onClear,
  });

  String _formatSize(int bytes) {
    if (bytes < 1024) return '$bytes B';
    final kb = bytes / 1024;
    if (kb < 1024) return '${kb.toStringAsFixed(1)} KB';
    return '${(kb / 1024).toStringAsFixed(1)} MB';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return AnimatedContainer(
      duration: const Duration(milliseconds: 160),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: isDragging ? colors.primary.withValues(alpha: 0.08) : colors.surfaceContainerLowest,
        borderRadius: BorderRadius.circular(BasaRadius.medium),
        border: Border.all(
          color: isDragging ? colors.primary : colors.tertiary.withValues(alpha: 0.55),
          width: isDragging ? 2 : 1,
        ),
      ),
      child: Row(
        children: [
          IconBadge(
            Icons.table_view_rounded,
            size: 42,
            background: colors.tertiary.withValues(alpha: 0.16),
            foreground: colors.tertiary,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  isDragging ? 'Drop to replace with new file' : workbook.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 2),
                Text(
                  '${_formatSize(workbook.bytes.length)} · Excel spreadsheet (.xlsx)',
                  style: theme.textTheme.bodySmall?.copyWith(color: colors.onSurfaceVariant),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          OutlinedButton(
            onPressed: busy ? null : onBrowse,
            child: const Text('Change'),
          ),
          const SizedBox(width: 4),
          IconButton(
            tooltip: 'Remove file',
            onPressed: busy ? null : onClear,
            icon: const Icon(Icons.close_rounded, size: 20),
          ),
        ],
      ),
    );
  }
}

class _CheckingCard extends StatelessWidget {
  const _CheckingCard({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: colors.surfaceContainerLow,
        borderRadius: BorderRadius.circular(BasaRadius.large),
        border: Border.all(color: colors.outlineVariant.withValues(alpha: 0.75)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2.2)),
              const SizedBox(width: 12),
              Text(
                'Checking learners in your scoresheet…',
                style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w600),
              ),
            ],
          ),
          const SizedBox(height: 12),
          const LinearProgressIndicator(),
        ],
      ),
    );
  }
}

class _CheckErrorCard extends StatelessWidget {
  final String message;
  final VoidCallback onRetry;

  const _CheckErrorCard({super.key, required this.message, required this.onRetry});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: colors.error.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(BasaRadius.large),
        border: Border.all(color: colors.error.withValues(alpha: 0.4)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.error_outline_rounded, color: colors.error),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  'Could not read this scoresheet',
                  style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700, color: colors.error),
                ),
              ),
              TextButton(onPressed: onRetry, child: const Text('Try again')),
            ],
          ),
          const SizedBox(height: 6),
          Text(message, style: theme.textTheme.bodyMedium?.copyWith(color: colors.onSurface)),
        ],
      ),
    );
  }
}

class _ClassroomReviewCard extends StatelessWidget {
  final CrlaImportPreview preview;
  final CrlaImportResult? doneResult;
  final bool bannerDismissed;
  final bool importing;
  final bool hasDiskPath;
  final _ReviewFilter filter;
  final String rowSearch;
  final TextEditingController rowSearchController;
  final ValueChanged<_ReviewFilter> onFilterChanged;
  final ValueChanged<String> onRowSearchChanged;
  final VoidCallback onClearRowSearch;
  final VoidCallback onDismissBanner;
  final VoidCallback onImportAnother;
  final VoidCallback onRecheck;
  final VoidCallback onImport;

  const _ClassroomReviewCard({
    super.key,
    required this.preview,
    required this.doneResult,
    required this.bannerDismissed,
    required this.importing,
    required this.hasDiskPath,
    required this.filter,
    required this.rowSearch,
    required this.rowSearchController,
    required this.onFilterChanged,
    required this.onRowSearchChanged,
    required this.onClearRowSearch,
    required this.onDismissBanner,
    required this.onImportAnother,
    required this.onRecheck,
    required this.onImport,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    final readyCount = preview.count(CrlaImportOutcome.import);
    final skippedCount = preview.count(CrlaImportOutcome.alreadyAssessed);
    final errorCount = preview.count(CrlaImportOutcome.error);

    final filtered = [
      for (final r in preview.rows)
        if (_matchesFilter(r) &&
            matchesSearch(rowSearch, [
              r.row.name,
              r.row.lrn,
              r.student?.lastName,
              r.student?.firstName,
              crlaVariantLabel(r.row.variant),
            ]))
          r,
    ];

    final headline = readyCount > 0
        ? '$readyCount ${_plural(readyCount, 'learner')} ready to import'
        : 'No new scores ready to import';

    return Container(
      decoration: BoxDecoration(
        color: colors.surfaceContainerLow,
        borderRadius: BorderRadius.circular(BasaRadius.large),
        border: Border.all(color: colors.outlineVariant.withValues(alpha: 0.75)),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            color: colors.surfaceContainerLowest,
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 14),
            child: Row(
              children: [
                IconBadge(
                  Icons.fact_check_outlined,
                  size: 38,
                  background: readyCount > 0 ? colors.tertiary.withValues(alpha: 0.16) : null,
                  foreground: readyCount > 0 ? colors.tertiary : null,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '3. Review & import',
                        style: theme.textTheme.labelMedium?.copyWith(
                          color: colors.onSurfaceVariant,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      Text(
                        headline,
                        style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
                      ),
                      Text(
                        '${preview.section} · ${preview.round.label} · Grade ${preview.file.grade} file',
                        style: theme.textTheme.bodySmall?.copyWith(color: colors.onSurfaceVariant),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          Divider(height: 1, color: colors.outlineVariant.withValues(alpha: 0.65)),
          if (doneResult != null && !bannerDismissed)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 0),
              child: _ImportDoneBanner(
                result: doneResult!,
                onImportAnother: onImportAnother,
                onDismiss: onDismissBanner,
              ),
            ),
          if (preview.warnings.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (var i = 0; i < preview.warnings.length; i++) ...[
                    if (i > 0) const SizedBox(height: 8),
                    NoticeBanner(preview.warnings[i]),
                  ],
                ],
              ),
            ),
          if (preview.rows.isNotEmpty) ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      ChoiceChip(
                        label: Text('All (${preview.rows.length})'),
                        selected: filter == _ReviewFilter.all,
                        onSelected: (_) => onFilterChanged(_ReviewFilter.all),
                      ),
                      ChoiceChip(
                        label: Text('Ready ($readyCount)'),
                        selected: filter == _ReviewFilter.ready,
                        onSelected: (_) => onFilterChanged(_ReviewFilter.ready),
                      ),
                      ChoiceChip(
                        label: Text('Already scored ($skippedCount)'),
                        selected: filter == _ReviewFilter.skipped,
                        onSelected: (_) => onFilterChanged(_ReviewFilter.skipped),
                      ),
                      ChoiceChip(
                        label: Text('Needs attention ($errorCount)'),
                        selected: filter == _ReviewFilter.issues,
                        onSelected: (_) => onFilterChanged(_ReviewFilter.issues),
                      ),
                    ],
                  ),
                  if (preview.rows.length > 8) ...[
                    const SizedBox(height: 12),
                    TextField(
                      controller: rowSearchController,
                      onChanged: onRowSearchChanged,
                      decoration: InputDecoration(
                        prefixIcon: const Icon(Icons.search_rounded, size: 18),
                        labelText: 'Find a learner by name or LRN',
                        suffixIcon: rowSearch.isEmpty
                            ? null
                            : IconButton(
                                tooltip: 'Clear search',
                                icon: const Icon(Icons.close_rounded, size: 18),
                                onPressed: onClearRowSearch,
                              ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
            Divider(height: 1, color: colors.outlineVariant.withValues(alpha: 0.5)),
            if (filtered.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 20, vertical: 24),
                child: EmptyNote('No learners match your filter.', icon: Icons.search_off_rounded),
              )
            else
              for (var i = 0; i < filtered.length; i++) ...[
                if (i > 0) Divider(height: 1, color: colors.outlineVariant.withValues(alpha: 0.35)),
                _ClassroomLearnerRow(row: filtered[i]),
              ],
          ] else
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 20, vertical: 24),
              child: EmptyNote('No learner scores were found in this file.', icon: Icons.inbox_outlined),
            ),
          Divider(height: 1, color: colors.outlineVariant.withValues(alpha: 0.65)),
          Container(
            color: colors.surfaceContainerLowest,
            padding: const EdgeInsets.fromLTRB(20, 14, 20, 14),
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 12,
              runSpacing: 10,
              children: [
                Text(
                  readyCount > 0
                      ? 'Nothing is saved yet until you click Import.'
                      : 'No new scores to import from this file.',
                  style: theme.textTheme.bodySmall?.copyWith(color: colors.onSurfaceVariant),
                ),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (hasDiskPath) ...[
                      TextButton(
                        onPressed: importing ? null : onRecheck,
                        child: const Text('Re-check file'),
                      ),
                      const SizedBox(width: 8),
                    ],
                    FilledButton.icon(
                      onPressed: (readyCount > 0 && !importing) ? onImport : null,
                      icon: importing
                          ? const SizedBox.square(dimension: 16, child: CircularProgressIndicator(strokeWidth: 2))
                          : const Icon(Icons.upload_file_rounded, size: 18),
                      label: Text(
                        importing
                            ? 'Importing…'
                            : (readyCount > 0 ? 'Import $readyCount ${_plural(readyCount, 'score')}' : 'Import scores'),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  bool _matchesFilter(CrlaImportRow r) => switch (filter) {
    _ReviewFilter.all => true,
    _ReviewFilter.ready => r.outcome == CrlaImportOutcome.import,
    _ReviewFilter.skipped => r.outcome == CrlaImportOutcome.alreadyAssessed,
    _ReviewFilter.issues => r.outcome == CrlaImportOutcome.error,
  };
}

class _ImportDoneBanner extends StatelessWidget {
  final CrlaImportResult result;
  final VoidCallback onImportAnother;
  final VoidCallback onDismiss;

  const _ImportDoneBanner({
    required this.result,
    required this.onImportAnother,
    required this.onDismiss,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final hasFailures = result.failed.isNotEmpty;
    final accent = hasFailures ? colors.secondary : colors.tertiary;
    final failureText = result.failed.entries
        .map((e) => '${e.key.row.name ?? e.key.row.lrn ?? 'Row ${e.key.row.rowNo}'}: ${e.value}')
        .join('; ');

    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
      decoration: BoxDecoration(
        color: accent.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(BasaRadius.medium),
        border: Border.all(color: accent.withValues(alpha: 0.45)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Icon(
              hasFailures ? Icons.warning_amber_rounded : Icons.check_circle_rounded,
              size: 20,
              color: accent,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Scores imported',
                  style: theme.textTheme.titleSmall?.copyWith(color: accent, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 2),
                Text(
                  'Saved ${result.assessmentIds.length} ${_plural(result.assessmentIds.length, 'assessment')} for ${result.preview.section} (${result.preview.round.label}).',
                  style: theme.textTheme.bodySmall?.copyWith(color: colors.onSurface),
                ),
                if (hasFailures) ...[
                  const SizedBox(height: 4),
                  SelectableText(
                    'Failed: $failureText',
                    style: theme.textTheme.bodySmall?.copyWith(color: colors.error),
                  ),
                ],
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  onPressed: onImportAnother,
                  icon: const Icon(Icons.upload_file_outlined, size: 16),
                  label: const Text('Import another file'),
                ),
              ],
            ),
          ),
          IconButton(
            tooltip: 'Dismiss',
            visualDensity: VisualDensity.compact,
            icon: const Icon(Icons.close_rounded, size: 18),
            onPressed: onDismiss,
          ),
        ],
      ),
    );
  }
}

class _ClassroomLearnerRow extends StatelessWidget {
  final CrlaImportRow row;

  const _ClassroomLearnerRow({required this.row});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final r = row.row;

    final (icon, tone, statusLabel) = switch (row.outcome) {
      CrlaImportOutcome.import => (Icons.check_rounded, StatusTone.good, 'Ready'),
      CrlaImportOutcome.alreadyAssessed => (Icons.repeat_rounded, StatusTone.warn, 'Already scored'),
      CrlaImportOutcome.error => (Icons.error_outline_rounded, StatusTone.bad, 'Needs attention'),
    };
    final accent = switch (tone) {
      StatusTone.good => colors.tertiary,
      StatusTone.warn => colors.secondary,
      _ => colors.error,
    };

    final displayName = row.student != null
        ? '${row.student!.lastName}, ${row.student!.firstName}'
        : (r.name?.trim().isNotEmpty == true ? r.name!.trim() : 'Unnamed learner');
    final lrnText = (row.student?.lrn ?? r.lrn ?? '').trim();

    final parsedSummary = _parsedScoresSummary(row);
    final detailLine = row.problems.isNotEmpty
        ? row.problems.join('; ')
        : [
            crlaVariantLabel(r.variant),
            ?parsedSummary,
          ].join(' · ');

    return Container(
      color: row.outcome == CrlaImportOutcome.error ? colors.error.withValues(alpha: 0.05) : Colors.transparent,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          IconBadge(icon, size: 36, background: accent.withValues(alpha: 0.14), foreground: accent),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  displayName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
                ),
                if (lrnText.isNotEmpty) ...[
                  const SizedBox(height: 1),
                  Text(
                    'LRN $lrnText',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.labelSmall?.copyWith(color: colors.onSurfaceVariant),
                  ),
                ],
                const SizedBox(height: 3),
                Text(
                  detailLine,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: row.problems.isNotEmpty ? colors.error : colors.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          StatusChip(statusLabel, tone: tone),
        ],
      ),
    );
  }

  String? _parsedScoresSummary(CrlaImportRow ir) {
    final r = ir.row;
    final parts = <String>[];
    if (r.hasPart1) {
      final t2 = r.task2 ?? r.task2High ?? r.task2Low;
      parts.add('Part 1: ${r.task1! + (t2 ?? 0)}');
    }
    if (r.hasPart2) {
      final p2Bits = <String>[
        'Story ${r.storyNo}',
        if (r.wordsRead != null) '${r.wordsRead} words',
        if (r.comprehension != null) '${r.comprehension} correct',
      ];
      parts.add('Part 2: ${p2Bits.join(', ')}');
    }
    return parts.isEmpty ? null : parts.join(' · ');
  }
}

class _StepHeader extends StatelessWidget {
  final String step;
  final String title;
  final String subtitle;

  const _StepHeader({required this.step, required this.title, required this.subtitle});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 26,
          height: 26,
          alignment: Alignment.center,
          decoration: BoxDecoration(color: colors.primaryContainer, shape: BoxShape.circle),
          child: Text(
            step,
            style: theme.textTheme.labelLarge?.copyWith(
              color: colors.onPrimaryContainer,
              fontWeight: FontWeight.w800,
            ),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
              const SizedBox(height: 2),
              Text(subtitle, style: theme.textTheme.bodySmall?.copyWith(color: colors.onSurfaceVariant)),
            ],
          ),
        ),
      ],
    );
  }
}

class _DashedRRectPainter extends CustomPainter {
  final Color color;
  final double strokeWidth;
  final double radius;

  const _DashedRRectPainter({
    required this.color,
    required this.strokeWidth,
    required this.radius,
  });

  @override
  void paint(Canvas canvas, Size size) {
    const dashLength = 7.0;
    const gapLength = 5.0;
    final paint = Paint()
      ..color = color
      ..strokeWidth = strokeWidth
      ..style = PaintingStyle.stroke;

    final rrect = RRect.fromRectAndRadius(
      Offset.zero & size,
      Radius.circular(radius),
    ).deflate(strokeWidth / 2);

    final path = Path()..addRRect(rrect);
    for (final metric in path.computeMetrics()) {
      var distance = 0.0;
      while (distance < metric.length) {
        final next = math.min(distance + dashLength, metric.length);
        canvas.drawPath(metric.extractPath(distance, next), paint);
        distance = next + gapLength;
      }
    }
  }

  @override
  bool shouldRepaint(_DashedRRectPainter oldDelegate) =>
      oldDelegate.color != color || oldDelegate.strokeWidth != strokeWidth || oldDelegate.radius != radius;
}

int _gradeNum(String g) => int.tryParse(g.trim()) ?? 999;

String _plural(int count, String singular) => count == 1 ? singular : '${singular}s';
