// lib/ui/admin/aral_editing.dart
// The ARAL screens' admin parts: roster changes (propose, enroll, refer,
// placement, move, exit, reactivate, notes, remove, apply new results),
// classes (create, edit, delete, place, take out), settings and the
// material catalog. Admin build only; the shared screens in lib/ui/aral/
// show the data in both builds.
import 'package:flutter/material.dart';

import '../../core/models/aral_class.dart';
import '../../core/models/aral_enrollment.dart';
import '../../core/models/aral_material.dart';
import '../../core/models/report_setting.dart' show philIriValuesLabel;
import '../../core/models/section.dart';
import '../../core/models/student.dart';
import '../../core/models/user.dart';
import '../../viewmodels/aral_viewmodel.dart';
import '../../viewmodels/viewmodel_exception.dart';
import '../aral/aral_common.dart';
import '../aral/aral_settings_screen.dart';
import '../aral/classes_screen.dart';
import '../aral/materials_screen.dart';
import '../aral/roster_screen.dart';
import '../common/pickers.dart';
import '../common/screen_kit.dart';
import '../common/signed_in_user.dart';
import '../theme/basa_theme.dart';

bool _isAdmin(BuildContext context) {
  final me = vmsOf(context).auth.currentUser;
  return me != null && isAdminOrCoordinator(me);
}

/// "KS2 Basic" style choices for a placement.
const _placements = <(AralKeyStage, AralTrack?)>[
  (AralKeyStage.foundational, null),
  (AralKeyStage.ks1, null),
  (AralKeyStage.ks2, AralTrack.basic),
  (AralKeyStage.ks2, AralTrack.plus),
  (AralKeyStage.ks3, AralTrack.basic),
  (AralKeyStage.ks3, AralTrack.plus),
];

/// What a proposal says about a learner, in words.
String _candidateLabel(AralCandidateStatus s) => switch (s) {
      AralCandidateStatus.proposed => 'proposed',
      AralCandidateStatus.notQualified => 'not needed (reads at grade level)',
      AralCandidateStatus.noResult => 'no result yet',
      AralCandidateStatus.enrolled => 'already on the roster',
    };

/// What "Update from results" did to a learner, in words.
String _updateLabel(AralUpdateKind k) => switch (k) {
      AralUpdateKind.programChanged => 'Program changed',
      AralUpdateKind.exited => 'Exited: reads at grade level',
      AralUpdateKind.refreshed => 'Same program, newer result',
      AralUpdateKind.unchanged => 'No change',
      AralUpdateKind.noResult => 'No result yet',
      AralUpdateKind.programMismatch => 'Not the program of their class',
      AralUpdateKind.otherGrade => 'Not the grade of their class',
      AralUpdateKind.unplaced => 'Waiting for a class',
      AralUpdateKind.otherSection => 'Now in another section',
      AralUpdateKind.leftSchool => 'Left the school',
    };

/// Why a learner leaves ARAL, in words.
String _exitLabel(AralExitReason r) => switch (r) {
      AralExitReason.gradeLevelReady => 'Reads at grade level',
      AralExitReason.transferredOut => 'Transferred out',
      AralExitReason.droppedOut => 'Dropped out',
      AralExitReason.classroomSupport => 'Classroom support is enough (KS1)',
      AralExitReason.other => 'Other reason',
    };

String _placementLabel((AralKeyStage, AralTrack?) p) => p.$2 == null ? p.$1.label : '${p.$1.label} ${p.$2!.label}';

Future<(AralKeyStage, AralTrack?)?> _pickPlacement(BuildContext context) =>
    pickOne(context, title: 'Program', options: _placements, label: _placementLabel);

// ---------------------------------------------------------------- roster

class AdminAralRosterEditor extends AralRosterEditor {
  const AdminAralRosterEditor();

  @override
  bool canEdit(BuildContext context) => _isAdmin(context);

  @override
  Future<bool> sectionActions(BuildContext context, Section section) async {
    final aral = vmsOf(context).aral;
    final a = await pickOne<String>(
      context,
      title: 'Enroll learners of $section',
      options: const ['propose', 'enroll', 'refer'],
      label: (a) => switch (a) {
        'propose' => 'See who BASA proposes (and enroll them all)',
        'enroll' => 'Enroll one learner',
        _ => 'Enroll a teacher referral',
      },
    );
    if (a == null || !context.mounted) return false;
    switch (a) {
      case 'propose':
        final list = await runAction(context, () => aral.propose(sectionId: section.id!, schoolYear: section.schoolYear), where: 'AralRoster');
        if (list == null || !context.mounted) return false;
        final proposed = list.where((c) => c.status == AralCandidateStatus.proposed).length;
        final text = [
          for (final c in list)
            '${studentLabel(c.student)}: ${_candidateLabel(c.status)}${c.suggestion == null ? '' : ' → ${c.suggestion!.label}'} (${c.reason})',
        ].join('\n');
        // Grades 4-10: which Phil-IRI values the proposals used (null for Grades 1-3).
        final values = aral.lastProposalValues;
        final body = text.isEmpty ? 'No learners.' : text;
        await showTextDialog(context,
            title: '$proposed proposed', text: values == null ? body : '${philIriValuesLabel(values)}\n\n$body');
        if (proposed == 0 || !context.mounted) return false;
        if (!await confirm(context, title: 'Enroll the $proposed proposed learner(s)?', action: 'Enroll') || !context.mounted) return false;
        final r = await runAction(context, () => aral.enrollProposed(sectionId: section.id!, schoolYear: section.schoolYear),
            where: 'AralRoster');
        if (r != null && context.mounted) showNote(context, 'Enrolled ${r.length} learner(s).');
        return r != null;
      case 'enroll' || 'refer':
        final learners = await runAction(context, () => vmsOf(context).student.localStudents(section.id!), where: 'AralRoster');
        if (learners == null || !context.mounted) return false;
        final s = await pickOne<Student>(context, title: 'Learner', options: learners, label: studentLabel);
        if (s == null || !context.mounted) return false;
        final p = await _pickPlacement(context);
        if (p == null || !context.mounted) return false;
        if (a == 'enroll') {
          return await runAction(
                context,
                () => aral.enroll(sectionId: section.id!, schoolYear: section.schoolYear, studentId: s.id!, keyStage: p.$1, track: p.$2),
                done: 'Enrolled.',
                where: 'AralRoster',
              ) !=
              null;
        }
        final f = await askFields(context, title: 'Referral', fields: const [
          FieldSpec('by', 'Referred by'),
          FieldSpec('why', 'Reason', multiline: true),
        ]);
        if (f == null || !context.mounted) return false;
        return await runAction(
              context,
              () => aral.refer(
                sectionId: section.id!,
                schoolYear: section.schoolYear,
                studentId: s.id!,
                keyStage: p.$1,
                track: p.$2,
                referredBy: f['by']!,
                reason: f['why']!,
              ),
              done: 'Referral enrolled.',
              where: 'AralRoster',
            ) !=
            null;
    }
    return false;
  }

  @override
  Future<bool> updateFromResults(BuildContext context, Section section) async {
    final aral = vmsOf(context).aral;
    if (!await confirm(context,
            title: 'Update the roster of $section?',
            body: "BASA reads the learners' newest CRLA and Phil-IRI results: a learner's program can change, and a "
                'learner who now reads at grade level exits ARAL.',
            action: 'Update') ||
        !context.mounted) {
      return false;
    }
    final r = await runAction(context, () => aral.applyResults(sectionId: section.id!, schoolYear: section.schoolYear), where: 'AralRoster');
    if (r == null || !context.mounted) return false;
    await showTextDialog(context,
        title: r.length == 1 ? '1 learner checked' : '${r.length} learners checked',
        text: r.isEmpty ? 'Nothing to update.' : r.map((u) => '${_updateLabel(u.kind)}: ${u.reason}').join('\n'));
    return r.isNotEmpty;
  }

  @override
  Future<bool> updateSchoolFromResults(BuildContext context, int schoolId, String schoolYear) async {
    final aral = vmsOf(context).aral;
    if (!await confirm(
          context,
          title: 'Update the school roster for $schoolYear?',
          body: "BASA reads every learner's newest CRLA and Phil-IRI results across the school: programs can update, "
              'and learners who now read at grade level exit ARAL.',
          action: 'Update school',
        ) ||
        !context.mounted) {
      return false;
    }
    final r = await runAction(
      context,
      () => aral.applySchoolResults(schoolId: schoolId, schoolYear: schoolYear),
      where: 'AralRoster',
    );
    if (r == null || !context.mounted) return false;
    await showTextDialog(
      context,
      title: r.length == 1 ? '1 learner checked' : '${r.length} learners checked',
      text: r.isEmpty ? 'Nothing to update.' : r.map((u) => '${_updateLabel(u.kind)}: ${u.reason}').join('\n'),
    );
    return r.isNotEmpty;
  }

  @override
  Future<bool> enrollmentActions(BuildContext context, AralEnrollment e) async {
    final aral = vmsOf(context).aral;
    final active = e.status == AralStatus.active;
    final a = await pickOne<String>(
      context,
      title: aralProgramLabel(e),
      options: [if (active) ...['placement', 'move', 'exit'] else 'reactivate', 'notes', 'remove'],
      label: (a) => switch (a) {
        'placement' => 'Change the program',
        'move' => 'Move to the learner\'s current section',
        'exit' => 'Exit from ARAL',
        'reactivate' => 'Reactivate',
        'notes' => 'Notes',
        _ => 'Remove from the roster',
      },
    );
    if (a == null || !context.mounted) return false;
    Future<bool> step(Future<Object?> Function() f, String done) async => await runAction(context, f, done: done, where: 'AralRoster') != null;
    switch (a) {
      case 'placement':
        final p = await _pickPlacement(context);
        if (p == null || !context.mounted) return false;
        return step(() => aral.setPlacement(e.id!, p.$1, p.$2), 'Program changed.');
      case 'move':
        return step(() => aral.moveToSection(e.id!), 'Moved.');
      case 'exit':
        final r = await pickOne<AralExitReason>(context,
            title: 'Why does the learner exit?', options: AralExitReason.values, label: _exitLabel);
        if (r == null || !context.mounted) return false;
        return step(() => aral.exit(e.id!, r), 'Exited.');
      case 'reactivate':
        return step(() => aral.reactivate(e.id!), 'Reactivated.');
      case 'notes':
        final f = await askFields(context, title: 'Notes', fields: const [FieldSpec('n', 'Notes', optional: true, multiline: true)]);
        if (f == null || !context.mounted) return false;
        return step(() => aral.setNotes(e.id!, f['n']!.isEmpty ? null : f['n']), 'Notes saved.');
      default:
        if (!await confirm(context, title: 'Remove from the roster?', body: 'Only for a learner enrolled by mistake.', action: 'Remove', destructive: true) ||
            !context.mounted) {
          return false;
        }
        return runStep(context, () => aral.remove(e.id!), done: 'Removed.', where: 'AralRoster');
    }
  }
}

// ---------------------------------------------------------------- classes

class AdminAralClassEditor extends AralClassEditor {
  const AdminAralClassEditor();

  @override
  bool canEdit(BuildContext context) => _isAdmin(context);

  Future<List<({User tutor, int classes, int activeLearners})>> _loadTutors(
    BuildContext context,
    int schoolId,
    String schoolYear,
  ) async {
    try {
      return await vmsOf(context).aral.tutors(schoolId: schoolId, schoolYear: schoolYear);
    } catch (_) {
      return const [];
    }
  }

  @override
  Future<bool> addClass(BuildContext context, int schoolId, String schoolYear) async {
    final tutors = await _loadTutors(context, schoolId, schoolYear);
    if (!context.mounted) return false;
    final created = await showDialog<AralClass>(
      context: context,
      builder: (_) => _AralClassFormDialog(
        schoolId: schoolId,
        schoolYear: schoolYear,
        tutors: tutors,
        existing: null,
        hasLearners: false,
      ),
    );
    if (created != null && context.mounted) {
      showNote(context, 'Class "${created.className}" created.');
      return true;
    }
    return false;
  }

  @override
  Future<bool> editClass(BuildContext context, AralClass c, {bool hasLearners = false}) async {
    final tutors = await _loadTutors(context, c.schoolId, c.schoolYear);
    if (!context.mounted) return false;
    final updated = await showDialog<AralClass>(
      context: context,
      builder: (_) => _AralClassFormDialog(
        schoolId: c.schoolId,
        schoolYear: c.schoolYear,
        tutors: tutors,
        existing: c,
        hasLearners: hasLearners,
      ),
    );
    if (updated != null && context.mounted) {
      showNote(context, 'Class "${updated.className}" saved.');
      return true;
    }
    return false;
  }

  @override
  Future<bool> deleteClass(BuildContext context, AralClass c) async {
    if (!await confirm(
          context,
          title: 'Delete ${c.className}?',
          body: 'Only classes with no learners or logged sessions can be deleted.',
          action: 'Delete',
          destructive: true,
        ) ||
        !context.mounted) {
      return false;
    }
    final vm = vmsOf(context).aralClass;
    return runStep(context, () => vm.deleteClass(c.id!), done: 'Class deleted.', where: 'AralClasses');
  }

  /// True when the class is gone (the caller closes its page).
  @override
  Future<bool> classActions(BuildContext context, AralClass c) async {
    final a = await pickOne<String>(
      context,
      title: c.className,
      options: const ['edit', 'delete'],
      label: (a) => a == 'edit' ? 'Edit class details' : 'Delete the class',
    );
    if (a == null || !context.mounted) return false;
    if (a == 'edit') {
      await editClass(context, c);
      return false;
    }
    return deleteClass(context, c);
  }

  @override
  Future<bool> place(BuildContext context, AralClass c) async {
    final vms = vmsOf(context);
    final waiting = await runAction(context, () async {
      final all = await vms.aral.schoolRoster(schoolId: c.schoolId, schoolYear: c.schoolYear);
      final list = all.where((e) => e.status == AralStatus.active && e.classId == null).toList();
      return (list, await vms.aralSession.learnerNames(list));
    }, where: 'AralClasses');
    if (waiting == null || !context.mounted) return false;
    final (list, names) = waiting;
    if (list.isEmpty) {
      showNote(context,
          "No learner is waiting for a class in ${c.schoolYear}. Learners waiting in other school years can't join this class.");
      return false;
    }
    final e = await pickOne<AralEnrollment>(context,
        title: 'Place in ${c.className}', options: list, label: (e) => '${names[e.studentId] ?? 'Learner'} · ${aralProgramLabel(e)}');
    if (e == null || !context.mounted) return false;

    // Try standard placement first; only prompt if the learner is of another grade.
    try {
      await vms.aralClass.place(e.id!, c.id!, otherGrade: false);
      if (context.mounted) showNote(context, 'Placed in ${c.className}.');
      return true;
    } on ViewModelException catch (ex) {
      if (!context.mounted) return false;
      if (ex.message.toLowerCase().contains('other-grade') || ex.message.toLowerCase().contains('other grade')) {
        final ok = await confirm(
          context,
          title: 'Place learner from another grade?',
          body: ex.message,
          action: 'Place anyway',
        );
        if (!ok || !context.mounted) return false;
        return await runAction(
              context,
              () => vms.aralClass.place(e.id!, c.id!, otherGrade: true),
              done: 'Placed in ${c.className}.',
              where: 'AralClasses',
            ) !=
            null;
      }
      showNote(context, ex.message);
      return false;
    }
  }

  @override
  Future<bool> unplace(BuildContext context, AralEnrollment e) async {
    if (!await confirm(context, title: 'Take this learner out of the class?', body: 'They wait for a class again.', action: 'Take out') ||
        !context.mounted) {
      return false;
    }
    final vm = vmsOf(context).aralClass;
    return await runAction(context, () => vm.unplace(e.id!), done: 'Taken out.', where: 'AralClasses') != null;
  }
}

/// Unified single-step dialog for creating or editing an ARAL class.
class _AralClassFormDialog extends StatefulWidget {
  final int schoolId;
  final String schoolYear;
  final List<({User tutor, int classes, int activeLearners})> tutors;
  final AralClass? existing;
  final bool hasLearners;

  const _AralClassFormDialog({
    required this.schoolId,
    required this.schoolYear,
    required this.tutors,
    required this.existing,
    required this.hasLearners,
  });

  @override
  State<_AralClassFormDialog> createState() => _AralClassFormDialogState();
}

class _AralClassFormDialogState extends State<_AralClassFormDialog> {
  late int _grade = widget.existing?.gradeLevel ?? 2;
  late AralClassProgram? _program = widget.existing?.program;
  late String? _tutorId = widget.existing?.tutorId;
  late AralSessionType? _sessionType = widget.existing?.sessionType;

  late final TextEditingController _name = TextEditingController(text: widget.existing?.className ?? '');
  late final TextEditingController _room = TextEditingController(text: widget.existing?.room ?? '');
  late final TextEditingController _schedule = TextEditingController(text: widget.existing?.schedule ?? '');
  late final TextEditingController _notes = TextEditingController(text: widget.existing?.notes ?? '');

  bool _nameEditedManually = false;
  bool _saving = false;
  String? _suggestedCode;
  String? _error;

  @override
  void initState() {
    super.initState();
    if (widget.existing != null) {
      _nameEditedManually = true;
    } else {
      WidgetsBinding.instance.addPostFrameCallback((_) => _suggestCode(_grade));
    }
  }

  @override
  void dispose() {
    _name.dispose();
    _room.dispose();
    _schedule.dispose();
    _notes.dispose();
    super.dispose();
  }

  Future<void> _suggestCode(int grade, {bool forceFill = false}) async {
    try {
      final code = await vmsOf(context).aralClass.suggestClassName(
            schoolId: widget.schoolId,
            schoolYear: widget.schoolYear,
            grade: grade,
          );
      if (!mounted) return;
      setState(() {
        _suggestedCode = code;
        if (forceFill || (!_nameEditedManually && widget.existing == null)) {
          _name.text = code;
        }
      });
    } catch (_) {}
  }

  Future<void> _submit() async {
    if (_saving) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    final vm = vmsOf(context).aralClass;
    String? opt(TextEditingController c) {
      final t = c.text.trim();
      return t.isEmpty ? null : t;
    }

    try {
      final AralClass saved;
      if (widget.existing == null) {
        final chosenName = opt(_name) ??
            await vm.suggestClassName(schoolId: widget.schoolId, schoolYear: widget.schoolYear, grade: _grade);
        saved = await vm.createClass(
          schoolId: widget.schoolId,
          schoolYear: widget.schoolYear,
          className: chosenName,
          gradeLevel: _grade,
          program: _program,
          tutorId: _tutorId,
          room: opt(_room),
          schedule: opt(_schedule),
          notes: opt(_notes),
          sessionType: _sessionType,
        );
      } else {
        saved = await vm.editClass(
          widget.existing!.copyWith(
            className: _name.text.trim(),
            gradeLevel: _grade,
            program: () => _program,
            tutorId: () => _tutorId,
            room: () => opt(_room),
            schedule: () => opt(_schedule),
            notes: () => opt(_notes),
            sessionType: () => _sessionType,
          ),
        );
      }
      if (!mounted) return;
      Navigator.of(context).pop(saved);
    } on ViewModelException catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.message;
        _saving = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = '$e';
        _saving = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final editing = widget.existing != null;
    final lockGradeProgram = editing && widget.hasLearners;

    final tutorItems = <DropdownMenuItem<String?>>[
      const DropdownMenuItem<String?>(value: null, child: Text('No tutor assigned yet')),
      for (final t in widget.tutors)
        DropdownMenuItem<String?>(
          value: t.tutor.id,
          child: Text(
            '${t.tutor.fullName.trim().isEmpty ? t.tutor.email : t.tutor.fullName} '
            '(${t.classes} ${t.classes == 1 ? 'class' : 'classes'} · ${t.activeLearners} learners)',
            overflow: TextOverflow.ellipsis,
          ),
        ),
    ];
    final validTutorId = _tutorId != null && widget.tutors.any((t) => t.tutor.id == _tutorId) ? _tutorId : null;

    Widget sessionPill(AralSessionType? target, String label) {
      final active = _sessionType == target;
      return Expanded(
        child: Material(
          color: active ? colors.primaryContainer : Colors.transparent,
          borderRadius: BorderRadius.circular(BasaRadius.small),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: () => setState(() => _sessionType = target),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 8),
              child: Text(
                label,
                textAlign: TextAlign.center,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.labelMedium?.copyWith(
                  color: active ? colors.onPrimaryContainer : colors.onSurfaceVariant,
                  fontWeight: active ? FontWeight.w800 : FontWeight.w600,
                ),
              ),
            ),
          ),
        ),
      );
    }

    final previewName = _name.text.trim().isEmpty ? (_suggestedCode ?? 'ARAL-R-G$_grade-01') : _name.text.trim();
    final previewParts = <String>[
      'G$_grade',
      previewName,
      _program?.label ?? 'Mixed programs',
      if (_sessionType != null) _sessionType!.label,
      if (_room.text.trim().isNotEmpty) _room.text.trim(),
    ];

    const schedulePresets = [
      'Mon, Wed, Fri 1:00–2:00 PM',
      'Mon, Wed, Fri 2:00–3:00 PM',
      'Tue, Thu 1:00–2:00 PM',
      'Tue, Thu 2:00–3:00 PM',
    ];

    Widget leftColumn() => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'IDENTITY & ASSIGNMENT',
              style: theme.textTheme.labelSmall?.copyWith(
                color: colors.primary,
                fontWeight: FontWeight.w800,
                letterSpacing: 0.8,
              ),
            ),
            const SizedBox(height: 10),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: TextField(
                    controller: _name,
                    onChanged: (_) => setState(() => _nameEditedManually = true),
                    decoration: InputDecoration(
                      labelText: 'Class name / code',
                      hintText: _suggestedCode ?? 'ARAL-R-G$_grade-01',
                      helperText: editing ? null : 'Auto-filled DepEd code; editable.',
                    ),
                  ),
                ),
                if (!editing) ...[
                  const SizedBox(width: 8),
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: OutlinedButton(
                      onPressed: () {
                        _nameEditedManually = false;
                        _suggestCode(_grade, forceFill: true);
                      },
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size(0, 48),
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                      ),
                      child: const Text('Auto-code'),
                    ),
                  ),
                ],
              ],
            ),
            const SizedBox(height: 14),
            DropdownButtonFormField<AralClassProgram?>(
              key: ValueKey('prog-$_program'),
              initialValue: _program,
              isExpanded: true,
              decoration: InputDecoration(
                labelText: 'Reading program',
                helperText: lockGradeProgram ? 'Locked while class has learners.' : null,
              ),
              items: [
                const DropdownMenuItem<AralClassProgram?>(value: null, child: Text('Mixed programs')),
                for (final p in AralClassProgram.values)
                  DropdownMenuItem<AralClassProgram?>(value: p, child: Text(p.label)),
              ],
              onChanged: lockGradeProgram ? null : (v) => setState(() => _program = v),
            ),
            const SizedBox(height: 14),
            DropdownButtonFormField<String?>(
              key: ValueKey('tutor-$validTutorId'),
              initialValue: validTutorId,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Assigned tutor'),
              items: tutorItems,
              onChanged: (v) => setState(() => _tutorId = v),
            ),
          ],
        );

    Widget rightColumn() => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'SCHEDULE & LOGISTICS',
              style: theme.textTheme.labelSmall?.copyWith(
                color: colors.primary,
                fontWeight: FontWeight.w800,
                letterSpacing: 0.8,
              ),
            ),
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.all(3),
              decoration: BoxDecoration(
                color: colors.surfaceContainerLow,
                borderRadius: BorderRadius.circular(BasaRadius.medium),
                border: Border.all(color: colors.outlineVariant.withValues(alpha: 0.7)),
              ),
              child: Row(
                children: [
                  sessionPill(AralSessionType.pullOut, 'Pull-out'),
                  const SizedBox(width: 3),
                  sessionPill(AralSessionType.beforeAfter, 'Before/after'),
                  const SizedBox(width: 3),
                  sessionPill(null, 'Not set'),
                ],
              ),
            ),
            const SizedBox(height: 14),
            TextField(
              controller: _room,
              onChanged: (_) => setState(() {}),
              decoration: const InputDecoration(
                labelText: 'Room',
                hintText: 'e.g. Reading Room 1',
              ),
            ),
            const SizedBox(height: 14),
            TextField(
              controller: _schedule,
              decoration: const InputDecoration(
                labelText: 'Schedule',
                hintText: 'e.g. Mon, Wed, Fri 1:00–2:00 PM',
              ),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final preset in schedulePresets)
                  ActionChip(
                    label: Text(
                      preset.replaceFirst('Mon, Wed, Fri', 'MWF').replaceFirst('Tue, Thu', 'TTh'),
                      style: theme.textTheme.labelSmall?.copyWith(fontWeight: FontWeight.w600),
                    ),
                    visualDensity: VisualDensity.compact,
                    onPressed: () => setState(() => _schedule.text = preset),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _notes,
              maxLines: 2,
              decoration: const InputDecoration(
                labelText: 'Notes (optional)',
                hintText: 'Grouping notes, materials, or special reminders',
              ),
            ),
          ],
        );

    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 20),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(BasaRadius.large)),
      clipBehavior: Clip.antiAlias,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 780, maxHeight: 720),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Header
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 18, 14, 12),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          editing ? 'Edit ARAL Class' : 'New ARAL Class',
                          style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'School year ${widget.schoolYear} · Configure grade, program, tutor, and schedule in one step.',
                          style: theme.textTheme.bodySmall?.copyWith(color: colors.onSurfaceVariant),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'Close',
                    onPressed: _saving ? null : () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close_rounded),
                  ),
                ],
              ),
            ),
            Divider(height: 1, color: colors.outlineVariant.withValues(alpha: 0.5)),

            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(24, 16, 24, 18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (_error != null) ...[
                      NoticeBanner(_error!, icon: Icons.error_outline, tone: StatusTone.bad),
                      const SizedBox(height: 14),
                    ],

                    // Home Grade strip — all G1..G10 on ONE single clean row on desktop
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          'HOME GRADE',
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: colors.primary,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 0.8,
                          ),
                        ),
                        if (lockGradeProgram)
                          Text(
                            'Locked while class has learners',
                            style: theme.textTheme.labelSmall?.copyWith(color: colors.onSurfaceVariant),
                          ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    LayoutBuilder(
                      builder: (context, box) {
                        Widget gradePill(int g) {
                          final active = _grade == g;
                          return Material(
                            color: active ? colors.primaryContainer : colors.surfaceContainerLow,
                            borderRadius: BorderRadius.circular(BasaRadius.small),
                            clipBehavior: Clip.antiAlias,
                            child: InkWell(
                              onTap: lockGradeProgram
                                  ? null
                                  : () {
                                      setState(() => _grade = g);
                                      if (!editing) _suggestCode(g);
                                    },
                              child: Container(
                                height: 36,
                                alignment: Alignment.center,
                                padding: const EdgeInsets.symmetric(horizontal: 10),
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(BasaRadius.small),
                                  border: Border.all(
                                    color: active
                                        ? colors.primary.withValues(alpha: 0.75)
                                        : colors.outlineVariant.withValues(alpha: 0.65),
                                  ),
                                ),
                                child: Text(
                                  'G$g',
                                  style: theme.textTheme.labelMedium?.copyWith(
                                    color: active ? colors.onPrimaryContainer : colors.onSurface,
                                    fontWeight: active ? FontWeight.w900 : FontWeight.w700,
                                  ),
                                ),
                              ),
                            ),
                          );
                        }

                        if (box.maxWidth >= 560) {
                          return Row(
                            children: [
                              for (var g = 1; g <= 10; g++) ...[
                                if (g > 1) const SizedBox(width: 6),
                                Expanded(child: gradePill(g)),
                              ],
                            ],
                          );
                        }
                        return Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: [for (var g = 1; g <= 10; g++) gradePill(g)],
                        );
                      },
                    ),

                    const SizedBox(height: 18),

                    // 2-column balanced body on desktop, single column on narrow screens
                    LayoutBuilder(
                      builder: (context, box) {
                        if (box.maxWidth >= 600) {
                          return Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(child: leftColumn()),
                              const SizedBox(width: 22),
                              Expanded(child: rightColumn()),
                            ],
                          );
                        }
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [leftColumn(), const SizedBox(height: 18), rightColumn()],
                        );
                      },
                    ),
                  ],
                ),
              ),
            ),

            // Live Summary + Footer
            Container(
              padding: const EdgeInsets.fromLTRB(24, 12, 24, 14),
              decoration: BoxDecoration(
                color: colors.surfaceContainerLow,
                border: Border(top: BorderSide(color: colors.outlineVariant.withValues(alpha: 0.5))),
              ),
              child: LayoutBuilder(
                builder: (context, box) {
                  final preview = Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.class_outlined, size: 15, color: colors.primary),
                      const SizedBox(width: 6),
                      Flexible(
                        child: Text(
                          previewParts.join(' · '),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.labelMedium?.copyWith(
                            color: colors.onSurfaceVariant,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
                  );
                  final buttons = Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      TextButton(
                        onPressed: _saving ? null : () => Navigator.of(context).pop(),
                        child: const Text('Cancel'),
                      ),
                      const SizedBox(width: 10),
                      FilledButton.icon(
                        onPressed: _saving ? null : _submit,
                        icon: _saving
                            ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                            : const Icon(Icons.check_rounded, size: 18),
                        label: Text(editing ? 'Save changes' : 'Create class'),
                      ),
                    ],
                  );
                  if (box.maxWidth >= 520) {
                    return Row(
                      children: [
                        Expanded(child: preview),
                        const SizedBox(width: 16),
                        buttons,
                      ],
                    );
                  }
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [preview, const SizedBox(height: 10), Align(alignment: Alignment.centerRight, child: buttons)],
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------- settings

class AdminAralSettingsEditor extends AralSettingsEditor {
  const AdminAralSettingsEditor();

  @override
  bool canEdit(BuildContext context) => _isAdmin(context);

  @override
  Future<bool> change(BuildContext context, int? schoolId, AralSettingKey key, Object current) async {
    final vm = vmsOf(context).aralCheckin;
    Future<bool> step(Future<Object?> Function() f) async => await runAction(context, f, done: 'Saved.', where: 'AralSettings') != null;
    if (current is bool) {
      final on = await pickOne<bool>(context, title: key == AralSettingKey.sharp ? 'SHARP' : 'KS1 extended', options: const [true, false], label: (b) => b ? 'On' : 'Off');
      if (on == null || !context.mounted) return false;
      return step(() => key == AralSettingKey.sharp ? vm.setFoundationalProgram(schoolId, on) : vm.setKs1Extended(schoolId, on));
    }
    final f = await askFields(context,
        title: key == AralSettingKey.passPct ? 'Check-in cut-off (%)' : 'Idle-session reminder (days)',
        fields: [FieldSpec('v', 'Value', initial: '$current', number: true)]);
    final v = int.tryParse(f?['v'] ?? '');
    if (v == null || !context.mounted) return false;
    return step(() => key == AralSettingKey.passPct ? vm.setPassPct(schoolId, v) : vm.setIdleSessionDays(schoolId, v));
  }

  @override
  Future<bool> changeRule(BuildContext context, int? schoolId, String key, Object? current) async {
    final vm = vmsOf(context).aralCheckin;
    final label = aralRuleLabels[key] ?? key;
    const useDefault = 'Use the region value / default';
    Object? value;
    if (current is bool || key == 'basis_round') {
      final choices = current is bool ? const ['On', 'Off', useDefault] : const ['BoSY', 'MoSY', useDefault];
      final pick = await pickOne<String>(context, title: label, options: choices, label: (c) => c);
      if (pick == null || !context.mounted) return false;
      value = switch (pick) { 'On' => true, 'Off' => false, 'BoSY' => 'bosy', 'MoSY' => 'mosy', _ => null };
    } else {
      final f = await askFields(context, title: label, fields: [
        FieldSpec('v', 'Value',
            initial: current is List ? current.join(',') : (current == null ? '' : '$current'),
            optional: true,
            hint: key == 'checkin_after_sessions' ? 'two sessions, e.g. 16,32' : null,
            helper: 'Leave it empty to use the region value or the default.'),
      ]);
      if (f == null || !context.mounted) return false;
      final text = f['v']!.trim();
      value = text.isEmpty ? null : vm.ruleSettingValue(key, text);
    }
    return await runAction(context, () => vm.setRuleSetting(schoolId, key, value),
            done: value == null ? 'School value removed.' : 'Saved.', where: 'AralRules') !=
        null;
  }

  @override
  Future<bool> reset(BuildContext context, int schoolId) async {
    if (!await confirm(context, title: "Use the region's ARAL settings?", action: 'Reset') || !context.mounted) return false;
    final vm = vmsOf(context).aralCheckin;
    return runStep(context, () => vm.resetSchoolSettings(schoolId), done: 'School settings removed.', where: 'AralSettings');
  }
}

// ---------------------------------------------------------------- materials

class AdminAralMaterialsEditor extends AralMaterialsEditor {
  const AdminAralMaterialsEditor();

  @override
  bool canEdit(BuildContext context) => _isAdmin(context);

  @override
  Future<bool> add(BuildContext context) async {
    final vm = vmsOf(context).aralMaterial;
    final schoolId = vmsOf(context).auth.currentUser?.schoolId;
    final p = await _pickPlacement(context);
    if (p == null || !context.mounted) return false;
    final kind = await pickOne<AralMaterialKind>(context, title: 'Kind', options: AralMaterialKind.values, label: (k) => k.label);
    if (kind == null || !context.mounted) return false;
    final f = await askFields(context, title: 'Add material', fields: const [
      FieldSpec('title', 'Title'),
      FieldSpec('language', 'Language', initial: 'English'),
      FieldSpec('min', 'Lowest grade', initial: '$aralMaterialDefaultMinGrade', number: true),
      FieldSpec('max', 'Highest grade', initial: '$aralMaterialDefaultMaxGrade', number: true),
      FieldSpec('file', 'File name', optional: true),
      FieldSpec('link', 'Link (e.g. Google Drive)', optional: true),
      FieldSpec('desc', 'Description', optional: true, multiline: true),
    ]);
    if (f == null || !context.mounted) return false;
    String? opt(String k) => f[k]!.isEmpty ? null : f[k];
    final made = await runAction(
      context,
      () => vm.addMaterial(
        schoolId: schoolId,
        title: f['title']!,
        keyStage: p.$1,
        track: p.$2,
        kind: kind,
        language: f['language']!,
        minGrade: int.tryParse(f['min']!) ?? aralMaterialDefaultMinGrade,
        maxGrade: int.tryParse(f['max']!) ?? aralMaterialDefaultMaxGrade,
        fileName: opt('file'),
        link: opt('link'),
        description: opt('desc'),
      ),
      done: 'Material added.',
      where: 'AralMaterials',
    );
    if (vm.lastMirrorWarning != null && context.mounted) showNote(context, vm.lastMirrorWarning!);
    return made != null;
  }

  @override
  Future<bool> actions(BuildContext context, AralMaterial m) async {
    final vm = vmsOf(context).aralMaterial;
    final schoolId = vmsOf(context).auth.currentUser?.schoolId;
    final a = await pickOne<String>(context,
        title: m.title,
        options: ['edit', m.isActive ? 'off' : 'on', if (schoolId != null) 'link', 'delete'],
        label: (a) => switch (a) {
          'edit' => 'Edit title, file name and link',
          'off' => 'Turn off',
          'on' => 'Turn on',
          'link' => "Set this school's own link",
          _ => 'Delete',
        });
    if (a == null || !context.mounted) return false;
    switch (a) {
      case 'edit':
        final f = await askFields(context, title: 'Edit material', fields: [
          FieldSpec('title', 'Title', initial: m.title),
          FieldSpec('file', 'File name', initial: m.fileName ?? '', optional: true),
          FieldSpec('link', 'Link', initial: m.link ?? '', optional: true),
        ]);
        if (f == null || !context.mounted) return false;
        String? opt(String k) => f[k]!.isEmpty ? null : f[k];
        return await runAction(context, () => vm.updateMaterial(m.id!, title: f['title'], fileName: () => opt('file'), link: () => opt('link')),
                done: 'Saved.', where: 'AralMaterials') !=
            null;
      case 'off' || 'on':
        return await runAction(context, () => vm.setActive(m.id!, a == 'on'), done: 'Saved.', where: 'AralMaterials') != null;
      case 'link':
        final f = await askFields(context, title: "This school's link", fields: const [FieldSpec('link', 'Link (empty = none)', optional: true)]);
        if (f == null || !context.mounted) return false;
        return await runAction(context, () => vm.setSchoolLink(m.id!, schoolId!, f['link']!.isEmpty ? null : f['link']),
                done: 'Saved.', where: 'AralMaterials') !=
            null || f['link']!.isEmpty;
      default:
        if (!await confirm(context, title: 'Delete ${m.title}?', action: 'Delete', destructive: true) || !context.mounted) return false;
        return runStep(context, () => vm.deleteMaterial(m.id!), done: 'Material deleted.', where: 'AralMaterials');
    }
  }
}
