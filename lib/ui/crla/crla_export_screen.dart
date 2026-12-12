// lib/ui/crla/crla_export_screen.dart
// Scoresheet export (docs/handoff/screens/crla.md): fills the blank DepEd
// CRLA2 scoresheet of the section's grade with a round's results and saves
// the filled .xlsx workbook in the export folder.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;

import '../../core/models/crla_assessment.dart';
import '../../core/models/region.dart';
import '../../core/models/school.dart';
import '../../core/models/section.dart';
import '../../viewmodels/crla_export_viewmodel.dart';
import '../common/error_display.dart';
import '../common/pickers.dart';
import '../common/screen_kit.dart';
import '../theme/basa_theme.dart';
import 'crla_section_screen.dart';

class CrlaExportScreen extends StatefulWidget {
  const CrlaExportScreen({super.key});

  @override
  State<CrlaExportScreen> createState() => _CrlaExportScreenState();
}

class _CrlaExportScreenState extends State<CrlaExportScreen> {
  final _template = TextEditingController();
  final _teacher = TextEditingController();

  Section? _section;
  CrlaRound _round = CrlaRound.values.first;
  int _reload = 0;
  bool _busy = false;

  // Live readiness state loaded from shared ViewModels for the selected section.
  bool _loadingPreview = false;
  int? _previewSectionId;
  int _rosterCount = 0;
  List<CrlaAssessment> _sectionAssessments = const [];
  String? _previewError;

  // Post-export confirmation state.
  CrlaScoresheetExport? _done;
  String? _savedTo;
  bool _bannerDismissed = false;

  @override
  void dispose() {
    _template.dispose();
    _teacher.dispose();
    super.dispose();
  }

  String _cleanPath() {
    var raw = _template.text.trim();
    if (raw.length >= 2 &&
        ((raw.startsWith('"') && raw.endsWith('"')) || (raw.startsWith("'") && raw.endsWith("'")))) {
      raw = raw.substring(1, raw.length - 1).trim();
    }
    return raw;
  }

  _TemplateState _templateState() {
    final path = _cleanPath();
    if (path.isEmpty) return const _TemplateState.empty();
    if (!path.toLowerCase().endsWith('.xlsx')) return _TemplateState.notXlsx(path);
    if (!File(path).existsSync()) return _TemplateState.missing(path);
    return _TemplateState.ready(path, p.basename(path));
  }

  Future<void> _selectSection(Section? section) async {
    setState(() {
      _section = section;
      _done = null;
      _savedTo = null;
      _bannerDismissed = false;
      _previewError = null;
      _sectionAssessments = const [];
      _rosterCount = 0;
      _previewSectionId = section?.id;
      _loadingPreview = section != null && section.id != null;
    });
    if (section == null || section.id == null) return;
    await _loadSectionPreview(section);
  }

  Future<void> _loadSectionPreview(Section section) async {
    final vms = vmsOf(context);
    final sectionId = section.id!;
    try {
      final students = await vms.student.localStudents(sectionId);
      await vms.crla.loadForSection(sectionId, schoolYear: section.schoolYear);
      final assessments = List.of(vms.crla.assessments);
      if (!mounted || _previewSectionId != sectionId) return;
      setState(() {
        _rosterCount = students.length;
        _sectionAssessments = assessments;
        _loadingPreview = false;
        _previewError = null;
      });
    } catch (e) {
      if (!mounted || _previewSectionId != sectionId) return;
      setState(() {
        _loadingPreview = false;
        _previewError = errorMessageFor(e, where: 'CrlaExportPreview');
      });
    }
  }

  Map<String, int> _roundAssessedCounts() {
    final seen = <(int, String)>{};
    final counts = <String, int>{'mt': 0, 'fil': 0, 'eng': 0};
    for (final a in _sectionAssessments) {
      if (a.round != _round) continue;
      if (seen.add((a.studentId, a.subjectVariant))) {
        counts[a.subjectVariant] = (counts[a.subjectVariant] ?? 0) + 1;
      }
    }
    return counts;
  }

  Future<void> _export() async {
    final section = _section;
    final tpl = _templateState();
    if (section == null || section.id == null || !tpl.isReady) return;
    final exporter = vmsOf(context).crlaExport;
    final teacher = _teacher.text.trim();
    setState(() => _busy = true);
    final r = await runAction(context, () async {
      final bytes = await File(tpl.path!).readAsBytes();
      final e = await exporter.exportScoresheet(
        section.id!,
        bytes,
        round: _round,
        teacher: teacher.isEmpty ? null : teacher,
      );
      final out = await exportPath('CRLA_${section.gradeLevel}_${section.sectionName}_${_round.name}.xlsx');
      await File(out).writeAsBytes(e.bytes);
      return (e, out);
    }, where: 'CrlaExport');
    if (!mounted) return;
    setState(() {
      _busy = false;
      if (r != null) {
        final (e, out) = r;
        _done = e;
        _savedTo = out;
        _bannerDismissed = false;
      }
    });
  }

  String? _disabledReason(_TemplateState tpl) {
    if (_section == null) return 'Select a Grade 1–3 section to enable export.';
    return switch (tpl.status) {
      _TemplateStatus.empty => 'Provide the blank DepEd CRLA2 .xlsx template path to enable export.',
      _TemplateStatus.notXlsx => 'Template file must end with .xlsx.',
      _TemplateStatus.missing => 'Template file was not found at that path.',
      _TemplateStatus.ready => null,
    };
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Scoresheet export'),
        actions: [
          IconButton(
            tooltip: 'Refresh sections',
            icon: const Icon(Icons.refresh_rounded),
            onPressed: () {
              setState(() => _reload++);
              if (_section != null && _section!.id != null) {
                setState(() => _loadingPreview = true);
                _loadSectionPreview(_section!);
              }
            },
          ),
        ],
      ),
      body: PageBody(
        maxWidth: 1160,
        children: [
          LoadView<_ExportDirectoryData>(
            where: 'CrlaExport',
            reloadKey: _reload,
            loadingLabel: 'Loading Grade 1–3 sections…',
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
              List<School> schools = const [];
              try {
                schools = await vms.school.localSchools();
              } catch (_) {}
              return _ExportDirectoryData(sections: sections, schools: schools);
            },
            builder: (context, data, _) {
              final schoolById = {
                for (final s in data.schools)
                  if (s.id != null) s.id!: s,
              };
              final multiSchoolNames = data.sections.map((s) => s.schoolId).toSet().length > 1
                  ? {for (final e in schoolById.entries) e.key: e.value.schoolName}
                  : null;
              final activeSection = _section == null
                  ? null
                  : data.sections.where((s) => s.id == _section!.id).firstOrNull;
              final activeSchool = activeSection == null ? null : schoolById[activeSection.schoolId];
              final tpl = _templateState();
              final disabledReason = _disabledReason(tpl);
              final roundCounts = _roundAssessedCounts();

              return LayoutBuilder(
                builder: (context, c) {
                  final wide = c.maxWidth >= 860;
                  final leftPane = _ConfigurationPane(
                    sections: data.sections,
                    selectedSection: activeSection,
                    schoolNames: multiSchoolNames,
                    onSectionChanged: _selectSection,
                    round: _round,
                    onRoundChanged: (r) => setState(() {
                      _round = r;
                      _done = null;
                      _savedTo = null;
                      _bannerDismissed = false;
                    }),
                    teacherController: _teacher,
                    onTeacherChanged: () => setState(() {}),
                    templateController: _template,
                    templateState: tpl,
                    onTemplateChanged: () => setState(() {}),
                    onClearTemplate: () => setState(() => _template.clear()),
                  );

                  final rightPane = _SummarySheetPane(
                    section: activeSection,
                    school: activeSchool,
                    round: _round,
                    teacher: _teacher.text.trim(),
                    templateState: tpl,
                    loadingPreview: _loadingPreview,
                    previewError: _previewError,
                    rosterCount: _rosterCount,
                    roundCounts: roundCounts,
                    busy: _busy,
                    disabledReason: disabledReason,
                    onExport: (!_busy && activeSection != null && tpl.isReady) ? _export : null,
                    exportResult: _done,
                    savedTo: _savedTo,
                    bannerDismissed: _bannerDismissed,
                    onDismissBanner: () => setState(() => _bannerDismissed = true),
                  );

                  if (!wide) {
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        leftPane,
                        const SizedBox(height: 20),
                        rightPane,
                      ],
                    );
                  }

                  return Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(flex: 11, child: leftPane),
                      const SizedBox(width: 28),
                      Expanded(flex: 9, child: rightPane),
                    ],
                  );
                },
              );
            },
          ),
        ],
      ),
    );
  }
}

class _ExportDirectoryData {
  final List<Section> sections;
  final List<School> schools;
  const _ExportDirectoryData({required this.sections, required this.schools});
}

enum _TemplateStatus { empty, notXlsx, missing, ready }

class _TemplateState {
  final _TemplateStatus status;
  final String? path;
  final String? fileName;

  const _TemplateState._(this.status, {this.path, this.fileName});
  const _TemplateState.empty() : this._(_TemplateStatus.empty);
  const _TemplateState.notXlsx(String path) : this._(_TemplateStatus.notXlsx, path: path);
  const _TemplateState.missing(String path) : this._(_TemplateStatus.missing, path: path);
  const _TemplateState.ready(String path, String fileName)
      : this._(_TemplateStatus.ready, path: path, fileName: fileName);

  bool get isReady => status == _TemplateStatus.ready;
}

class _ConfigurationPane extends StatelessWidget {
  final List<Section> sections;
  final Section? selectedSection;
  final Map<int, String>? schoolNames;
  final ValueChanged<Section?> onSectionChanged;
  final CrlaRound round;
  final ValueChanged<CrlaRound> onRoundChanged;
  final TextEditingController teacherController;
  final VoidCallback onTeacherChanged;
  final TextEditingController templateController;
  final _TemplateState templateState;
  final VoidCallback onTemplateChanged;
  final VoidCallback onClearTemplate;

  const _ConfigurationPane({
    required this.sections,
    required this.selectedSection,
    required this.schoolNames,
    required this.onSectionChanged,
    required this.round,
    required this.onRoundChanged,
    required this.teacherController,
    required this.onTeacherChanged,
    required this.templateController,
    required this.templateState,
    required this.onTemplateChanged,
    required this.onClearTemplate,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const _SectionHeading(
          step: '1',
          title: 'Target Class & Assessment Round',
          subtitle: 'Choose the Grade 1–3 class and administration period to export.',
        ),
        const SizedBox(height: 12),
        if (sections.isEmpty)
          const NoticeBanner(
            'No Grade 1–3 sections on this device yet. Download the latest data first.',
            icon: Icons.cloud_download_outlined,
          )
        else
          DropdownButtonFormField<Section>(
            key: ValueKey<int?>(selectedSection?.id),
            initialValue: selectedSection,
            isExpanded: true,
            decoration: const InputDecoration(
              labelText: 'Section',
              prefixIcon: Icon(Icons.class_outlined),
              hintText: 'Choose a Grade 1–3 section',
            ),
            items: [
              for (final s in sections)
                DropdownMenuItem<Section>(
                  value: s,
                  child: Text(sectionLabel(s, schoolNames), overflow: TextOverflow.ellipsis),
                ),
            ],
            onChanged: onSectionChanged,
          ),
        const SizedBox(height: 16),
        Text(
          'Assessment round',
          style: theme.textTheme.labelLarge?.copyWith(color: colors.onSurfaceVariant),
        ),
        const SizedBox(height: 8),
        SegmentedButton<CrlaRound>(
          segments: [
            for (final r in CrlaRound.values)
              ButtonSegment<CrlaRound>(value: r, label: Text(r.label)),
          ],
          selected: {round},
          onSelectionChanged: (sel) => onRoundChanged(sel.first),
        ),
        const SizedBox(height: 6),
        Text(
          _roundFullName(round),
          style: theme.textTheme.bodySmall?.copyWith(color: colors.onSurfaceVariant),
        ),
        const SizedBox(height: 20),
        Divider(height: 1, color: colors.outlineVariant.withValues(alpha: 0.6)),
        const SizedBox(height: 20),
        const _SectionHeading(
          step: '2',
          title: 'Workbook Details',
          subtitle: 'Optional metadata written into the official CRLA2 class sheet header.',
        ),
        const SizedBox(height: 12),
        TextField(
          controller: teacherController,
          onChanged: (_) => onTeacherChanged(),
          decoration: const InputDecoration(
            labelText: 'Teacher (optional)',
            prefixIcon: Icon(Icons.person_outline_rounded),
            helperText: 'Printed in the workbook header; leave blank to use default.',
          ),
        ),
        const SizedBox(height: 20),
        Divider(height: 1, color: colors.outlineVariant.withValues(alpha: 0.6)),
        const SizedBox(height: 20),
        const _SectionHeading(
          step: '3',
          title: 'Source Template (.xlsx)',
          subtitle: 'Select the blank DepEd CRLA2 workbook on this device to populate.',
        ),
        const SizedBox(height: 12),
        _TemplateAttachmentRow(
          gradeLevel: selectedSection?.gradeLevel,
          templateState: templateState,
        ),
        const SizedBox(height: 10),
        TextField(
          controller: templateController,
          onChanged: (_) => onTemplateChanged(),
          decoration: InputDecoration(
            labelText: 'Template file path (.xlsx)',
            hintText: r'e.g. C:\Users\me\Downloads\CRLA2_Grade2.xlsx',
            prefixIcon: const Icon(Icons.folder_open_outlined),
            suffixIcon: templateController.text.isEmpty
                ? null
                : IconButton(
                    tooltip: 'Clear path',
                    icon: const Icon(Icons.close_rounded, size: 18),
                    onPressed: onClearTemplate,
                  ),
            helperText: selectedSection == null
                ? 'Provide the blank DepEd CRLA2 .xlsx file matching your section grade.'
                : 'Provide the blank DepEd CRLA2 .xlsx file for Grade ${selectedSection!.gradeLevel}.',
          ),
        ),
      ],
    );
  }
}

class _SectionHeading extends StatelessWidget {
  final String step;
  final String title;
  final String subtitle;

  const _SectionHeading({required this.step, required this.title, required this.subtitle});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '$step. $title',
          style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 2),
        Text(
          subtitle,
          style: theme.textTheme.bodySmall?.copyWith(color: colors.onSurfaceVariant),
        ),
      ],
    );
  }
}

class _TemplateAttachmentRow extends StatelessWidget {
  final String? gradeLevel;
  final _TemplateState templateState;

  const _TemplateAttachmentRow({required this.gradeLevel, required this.templateState});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    final (pillText, tone) = switch (templateState.status) {
      _TemplateStatus.empty => ('Waiting for path', StatusTone.neutral),
      _TemplateStatus.notXlsx => ('Must be .xlsx', StatusTone.bad),
      _TemplateStatus.missing => ('File not found', StatusTone.warn),
      _TemplateStatus.ready => ('Ready', StatusTone.good),
    };

    final subtitle = switch (templateState.status) {
      _TemplateStatus.ready => templateState.fileName!,
      _TemplateStatus.empty => gradeLevel == null
          ? 'Blank DepEd CRLA2 .xlsx workbook'
          : 'Blank Grade $gradeLevel DepEd CRLA2 .xlsx workbook',
      _ => p.basename(templateState.path!),
    };

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: colors.surfaceContainerLow,
        borderRadius: BorderRadius.circular(BasaRadius.medium),
        border: Border.all(color: colors.outlineVariant.withValues(alpha: 0.7)),
      ),
      child: Row(
        children: [
          Icon(
            Icons.table_view_outlined,
            size: 22,
            color: templateState.isReady ? colors.tertiary : colors.primary,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'CRLA Part 2 Official Scoresheet (.xlsx)',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall?.copyWith(color: colors.onSurfaceVariant),
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          StatusChip(pillText, tone: tone, shrink: true),
        ],
      ),
    );
  }
}

class _SummarySheetPane extends StatelessWidget {
  final Section? section;
  final School? school;
  final CrlaRound round;
  final String teacher;
  final _TemplateState templateState;
  final bool loadingPreview;
  final String? previewError;
  final int rosterCount;
  final Map<String, int> roundCounts;
  final bool busy;
  final String? disabledReason;
  final VoidCallback? onExport;
  final CrlaScoresheetExport? exportResult;
  final String? savedTo;
  final bool bannerDismissed;
  final VoidCallback onDismissBanner;

  const _SummarySheetPane({
    required this.section,
    required this.school,
    required this.round,
    required this.teacher,
    required this.templateState,
    required this.loadingPreview,
    required this.previewError,
    required this.rosterCount,
    required this.roundCounts,
    required this.busy,
    required this.disabledReason,
    required this.onExport,
    required this.exportResult,
    required this.savedTo,
    required this.bannerDismissed,
    required this.onDismissBanner,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    final region = school?.regionId == null ? null : Region.byId(school!.regionId!);
    final hierarchy = [
      if (region != null) region.code,
      if (school?.division != null && school!.division!.trim().isNotEmpty) school!.division!.trim(),
    ].join(' › ');
    final schoolSummary = school == null
        ? (section == null ? 'Select a section' : 'Local school')
        : (hierarchy.isEmpty ? school!.schoolName : '${school!.schoolName} ($hierarchy)');

    final templateLabel = switch (templateState.status) {
      _TemplateStatus.ready => templateState.fileName!,
      _TemplateStatus.empty => 'Not attached',
      _TemplateStatus.notXlsx => 'Invalid file type',
      _TemplateStatus.missing => 'Path not found',
    };

    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: colors.surfaceContainerLow,
        borderRadius: BorderRadius.circular(BasaRadius.large),
        border: Border.all(color: colors.outlineVariant.withValues(alpha: 0.8)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              const IconBadge(Icons.table_chart_outlined, size: 36),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Export Summary', style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
                    Text(
                      'Official DepEd CRLA2 workbook',
                      style: theme.textTheme.bodySmall?.copyWith(color: colors.onSurfaceVariant),
                    ),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                decoration: BoxDecoration(
                  color: colors.primaryContainer,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  '.XLSX',
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: colors.onPrimaryContainer,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.6,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Divider(height: 1, color: colors.outlineVariant.withValues(alpha: 0.6)),
          const SizedBox(height: 10),
          _SummaryRow('School', schoolSummary, muted: section == null),
          _SummaryRow(
            'Section & grade',
            section == null ? 'Not selected' : 'Grade ${section!.gradeLevel} · ${section!.sectionName}',
            muted: section == null,
          ),
          _SummaryRow('School year', section?.schoolYear ?? '—', muted: section == null),
          _SummaryRow('Assessment round', '${round.label} (${_roundFullName(round)})'),
          _SummaryRow('Teacher header', teacher.isEmpty ? 'Default' : teacher, muted: teacher.isEmpty),
          _SummaryRow('Template', templateLabel, muted: !templateState.isReady),
          const SizedBox(height: 10),
          Divider(height: 1, color: colors.outlineVariant.withValues(alpha: 0.6)),
          const SizedBox(height: 10),
          if (section == null)
            Text(
              'Select a section to inspect its active roster and ${round.label} readiness.',
              style: theme.textTheme.bodySmall?.copyWith(color: colors.onSurfaceVariant),
            )
          else if (loadingPreview)
            Row(
              children: [
                const SizedBox.square(dimension: 14, child: CircularProgressIndicator(strokeWidth: 2)),
                const SizedBox(width: 8),
                Text(
                  'Checking section roster and ${round.label} results…',
                  style: theme.textTheme.bodySmall?.copyWith(color: colors.onSurfaceVariant),
                ),
              ],
            )
          else if (previewError != null)
            NoticeBanner(previewError!, tone: StatusTone.warn)
          else ...[
            _SummaryRow('Roster', '$rosterCount active ${_plural(rosterCount, 'learner')}'),
            _SummaryRow(
              '${round.label} results',
              'MT: ${roundCounts['mt'] ?? 0} · FIL: ${roundCounts['fil'] ?? 0} · ENG: ${roundCounts['eng'] ?? 0}',
            ),
          ],
          if (exportResult != null && savedTo != null && !bannerDismissed) ...[
            const SizedBox(height: 14),
            _SavedConfirmationBanner(
              export: exportResult!,
              savedTo: savedTo!,
              onDismiss: onDismissBanner,
            ),
          ],
          if (exportResult != null && exportResult!.notes.isNotEmpty) ...[
            const SizedBox(height: 10),
            for (var i = 0; i < exportResult!.notes.length; i++) ...[
              if (i > 0) const SizedBox(height: 6),
              NoticeBanner(exportResult!.notes[i]),
            ],
          ],
          const SizedBox(height: 18),
          FilledButton.icon(
            onPressed: onExport,
            icon: busy
                ? const SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2))
                : const Icon(Icons.file_download_outlined),
            label: Text(busy ? 'Generating workbook…' : 'Export Scoresheet (.xlsx)'),
          ),
          if (disabledReason != null) ...[
            const SizedBox(height: 8),
            Text(
              disabledReason!,
              textAlign: TextAlign.center,
              style: theme.textTheme.bodySmall?.copyWith(color: colors.onSurfaceVariant),
            ),
          ],
        ],
      ),
    );
  }
}

class _SummaryRow extends StatelessWidget {
  final String label;
  final String value;
  final bool muted;

  const _SummaryRow(this.label, this.value, {this.muted = false});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 132,
            child: Text(
              label,
              style: theme.textTheme.bodySmall?.copyWith(color: colors.onSurfaceVariant),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: SelectableText(
              value,
              textAlign: TextAlign.right,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: muted ? colors.onSurfaceVariant : colors.onSurface,
                fontWeight: muted ? FontWeight.w400 : FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _SavedConfirmationBanner extends StatelessWidget {
  final CrlaScoresheetExport export;
  final String savedTo;
  final VoidCallback onDismiss;

  const _SavedConfirmationBanner({
    required this.export,
    required this.savedTo,
    required this.onDismiss,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final countsText = [
      '${export.learners} ${_plural(export.learners, 'learner')}',
      for (final v in export.resultsByVariant.entries) '${crlaVariantLabel(v.key)}: ${v.value}',
    ].join(' · ');

    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 8, 12),
      decoration: BoxDecoration(
        color: colors.tertiary.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(BasaRadius.medium),
        border: Border.all(color: colors.tertiary.withValues(alpha: 0.4)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Icon(Icons.check_circle_outline_rounded, size: 20, color: colors.tertiary),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Workbook exported',
                  style: theme.textTheme.titleSmall?.copyWith(color: colors.tertiary, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 2),
                Text(
                  countsText,
                  style: theme.textTheme.bodySmall?.copyWith(color: colors.onSurface),
                ),
                const SizedBox(height: 4),
                SelectableText(
                  'Saved to $savedTo',
                  style: theme.textTheme.labelSmall?.copyWith(color: colors.onSurfaceVariant),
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

String _roundFullName(CrlaRound r) => switch (r) {
  CrlaRound.bosy => 'Beginning of School Year',
  CrlaRound.mosy => 'Middle of School Year',
  CrlaRound.eosy => 'End of School Year',
};

int _gradeNum(String g) => int.tryParse(g.trim()) ?? 999;

String _plural(int count, String singular) => count == 1 ? singular : '${singular}s';
