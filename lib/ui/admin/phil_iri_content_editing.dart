// lib/ui/admin/phil_iri_content_editing.dart
// The Phil-IRI content screen's admin part: add collections, rubric
// criteria, passages and questions; turn a collection or passage on or
// off, promote or delete it. Admin build only.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/models/phil_iri_collection.dart';
import '../../core/models/phil_iri_passage.dart';
import '../../core/models/phil_iri_question.dart';
import '../common/screen_kit.dart';
import '../common/signed_in_user.dart';
import '../phil_iri/content_screen.dart';
import '../theme/basa_theme.dart';

class AdminPhilIriContentEditor extends PhilIriContentEditor {
  const AdminPhilIriContentEditor();

  @override
  bool canEdit(BuildContext context) {
    final me = vmsOf(context).auth.currentUser;
    return me != null && isAdminOrCoordinator(me);
  }

  void _warn(BuildContext context) {
    final w = vmsOf(context).philIriContent.lastMirrorWarning;
    if (w != null && context.mounted) showNote(context, w);
  }

  @override
  Future<bool> addCollection(BuildContext context) async {
    final vm = vmsOf(context).philIriContent;
    final schoolId = vmsOf(context).auth.currentUser?.schoolId;
    final draft = await showDialog<_CollectionDraft>(
      context: context,
      builder: (_) => const _AddCollectionDialog(),
    );
    if (draft == null || !context.mounted) return false;
    final made = await runAction(
      context,
      () => vm.createCollection(
        schoolId: schoolId,
        name: draft.name,
        description: draft.description,
        isGradeLeveled: draft.isGradeLeveled,
        hasComprehension: draft.hasComprehension,
      ),
      done: 'Collection added.',
      where: 'PhilIriContent',
    );
    if (context.mounted) _warn(context);
    return made != null;
  }

  /// True when the collection is gone (the caller closes its page).
  @override
  Future<bool> collectionAction(BuildContext context, PhilIriCollection c) async {
    final vm = vmsOf(context).philIriContent;
    final a = await _pickAction(
      context,
      title: c.name,
      subtitle: c.isActive ? 'Currently active in the library' : 'Currently hidden (inactive)',
      options: [c.isActive ? 'off' : 'on', if (c.schoolId != null) 'promote', 'delete'],
      label: (a) => switch (a) {
        'off' => 'Turn off (hide from new readings)',
        'on' => 'Turn on (make active)',
        'promote' => 'Make region-wide',
        _ => 'Delete collection',
      },
    );
    if (a == null || !context.mounted) return false;
    switch (a) {
      case 'off' || 'on':
        await runAction(
          context,
          () => vm.setCollectionActive(c.id!, a == 'on'),
          done: 'Saved.',
          where: 'PhilIriContent',
        );
        return false;
      case 'promote':
        await runAction(
          context,
          () => vm.promoteCollection(c.id!),
          done: 'Collection is region-wide now.',
          where: 'PhilIriContent',
        );
        return false;
      default:
        if (!await confirm(
              context,
              title: 'Delete ${c.name}?',
              body: 'This removes the collection and its unused passages from this device.',
              action: 'Delete',
              destructive: true,
            ) ||
            !context.mounted) {
          return false;
        }
        return runStep(
          context,
          () => vm.deleteCollection(c.id!),
          done: 'Collection deleted.',
          where: 'PhilIriContent',
        );
    }
  }

  @override
  Future<bool> addCriterion(BuildContext context, PhilIriCollection c) async {
    final vm = vmsOf(context).philIriContent;
    final draft = await showDialog<_CriterionDraft>(
      context: context,
      builder: (_) => _AddCriterionDialog(collectionName: c.name),
    );
    if (draft == null || !context.mounted) return false;
    return await runAction(
          context,
          () => vm.addCriterion(
            collectionId: c.id!,
            name: draft.name,
            scaleMin: draft.scaleMin,
            scaleMax: draft.scaleMax,
          ),
          done: 'Criterion added.',
          where: 'PhilIriContent',
        ) !=
        null;
  }

  @override
  Future<bool> deleteCriterion(BuildContext context, PhilIriRubricCriterion k) async {
    if (!await confirm(context, title: 'Delete ${k.name}?', action: 'Delete', destructive: true) || !context.mounted) {
      return false;
    }
    final vm = vmsOf(context).philIriContent;
    return runStep(
      context,
      () => vm.deleteCriterion(k.collectionId, k.id!),
      done: 'Criterion deleted.',
      where: 'PhilIriContent',
    );
  }

  @override
  Future<bool> addPassage(BuildContext context, PhilIriCollection c) async {
    final vm = vmsOf(context).philIriContent;
    final draft = await showDialog<_PassageDraft>(
      context: context,
      builder: (_) => _AddPassageDialog(collection: c),
    );
    if (draft == null || !context.mounted) return false;
    final made = await runAction(
      context,
      () => vm.addPassage(
        PhilIriPassage(
          collectionId: c.id!,
          title: draft.title,
          level: draft.level,
          setCode: draft.setCode,
          testType: draft.testType,
          motivation: draft.motivation,
          body: draft.body,
          wordCount: draft.wordCount,
        ),
      ),
      done: 'Passage added.',
      where: 'PhilIriContent',
    );
    if (context.mounted) _warn(context);
    return made != null;
  }

  @override
  Future<bool> passageAction(BuildContext context, PhilIriPassage p) async {
    final vm = vmsOf(context).philIriContent;
    final a = await _pickAction(
      context,
      title: p.title,
      subtitle: p.isActive ? 'Currently available for readings' : 'Currently inactive',
      options: [p.isActive ? 'off' : 'on', 'delete'],
      label: (a) => switch (a) {
        'off' => 'Turn off passage',
        'on' => 'Turn on passage',
        _ => 'Delete passage',
      },
    );
    if (a == null || !context.mounted) return false;
    if (a != 'delete') {
      await runAction(
        context,
        () => vm.setPassageActive(p.id!, a == 'on'),
        done: 'Saved.',
        where: 'PhilIriContent',
      );
      return false;
    }
    if (!await confirm(context, title: 'Delete ${p.title}?', action: 'Delete', destructive: true) || !context.mounted) {
      return false;
    }
    return runStep(
      context,
      () => vm.deletePassage(p.id!),
      done: 'Passage deleted.',
      where: 'PhilIriContent',
    );
  }

  @override
  Future<bool> addQuestion(BuildContext context, PhilIriPassage p) async {
    final vm = vmsOf(context).philIriContent;
    final draft = await showDialog<_QuestionDraft>(
      context: context,
      builder: (_) => _AddQuestionDialog(passageTitle: p.title),
    );
    if (draft == null || !context.mounted) return false;
    return await runAction(
          context,
          () => vm.addQuestion(
            passageId: p.id!,
            prompt: draft.prompt,
            choices: draft.choices,
            answerKey: draft.answerKey,
            questionType: draft.questionType,
          ),
          done: 'Question added.',
          where: 'PhilIriContent',
        ) !=
        null;
  }

  @override
  Future<bool> deleteQuestion(BuildContext context, PhilIriQuestion q) async {
    if (!await confirm(
          context,
          title: 'Delete question ${q.questionNo}?',
          action: 'Delete',
          destructive: true,
        ) ||
        !context.mounted) {
      return false;
    }
    final vm = vmsOf(context).philIriContent;
    return runStep(
      context,
      () => vm.deleteQuestion(q.passageId, q.id!),
      done: 'Question deleted.',
      where: 'PhilIriContent',
    );
  }
}

// ---- Shared Modal Chrome ----

class _StudioDialogShell extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final double maxWidth;
  final Widget content;
  final List<Widget> actions;

  const _StudioDialogShell({
    required this.icon,
    required this.title,
    required this.subtitle,
    this.maxWidth = 520,
    required this.content,
    required this.actions,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
      backgroundColor: colors.surfaceContainerLowest,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(color: colors.outlineVariant.withValues(alpha: 0.75)),
      ),
      clipBehavior: Clip.antiAlias,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxWidth, maxHeight: 680),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 18, 12, 14),
              child: Row(
                children: [
                  IconBadge(
                    icon,
                    size: 40,
                    background: colors.primaryContainer,
                    foreground: colors.onPrimaryContainer,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(title, style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
                        const SizedBox(height: 2),
                        Text(
                          subtitle,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall?.copyWith(color: colors.onSurfaceVariant),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'Close',
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close_rounded, size: 20),
                  ),
                ],
              ),
            ),
            Divider(height: 1, color: colors.outlineVariant.withValues(alpha: 0.6)),
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(20),
                child: content,
              ),
            ),
            Divider(height: 1, color: colors.outlineVariant.withValues(alpha: 0.6)),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 14),
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                alignment: WrapAlignment.end,
                children: actions,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ---- 1. Add Collection Modal (with real toggles — no "yes/no" text fields!) ----

class _CollectionDraft {
  final String name;
  final String? description;
  final bool isGradeLeveled;
  final bool hasComprehension;
  const _CollectionDraft({
    required this.name,
    this.description,
    required this.isGradeLeveled,
    required this.hasComprehension,
  });
}

class _AddCollectionDialog extends StatefulWidget {
  const _AddCollectionDialog();

  @override
  State<_AddCollectionDialog> createState() => _AddCollectionDialogState();
}

class _AddCollectionDialogState extends State<_AddCollectionDialog> {
  final _formKey = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _desc = TextEditingController();
  bool _gradeLeveled = true;
  bool _hasComprehension = true;

  @override
  void dispose() {
    _name.dispose();
    _desc.dispose();
    super.dispose();
  }

  void _submit() {
    if (!_formKey.currentState!.validate()) return;
    final desc = _desc.text.trim();
    Navigator.of(context).pop(
      _CollectionDraft(
        name: _name.text.trim(),
        description: desc.isEmpty ? null : desc,
        isGradeLeveled: _gradeLeveled,
        hasComprehension: _hasComprehension,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return _StudioDialogShell(
      icon: Icons.collections_bookmark_outlined,
      title: 'Add collection',
      subtitle: 'Create a reading booklet or material pool for Phil-IRI sessions',
      content: Form(
        key: _formKey,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextFormField(
              controller: _name,
              autofocus: true,
              decoration: InputDecoration(
                labelText: 'Collection name',
                hintText: 'e.g. Grade 4–6 Remedial Booklet',
                filled: true,
                fillColor: colors.surfaceContainerLow,
              ),
              validator: (v) => (v == null || v.trim().isEmpty) ? 'Enter a collection name.' : null,
            ),
            const SizedBox(height: 14),
            TextFormField(
              controller: _desc,
              minLines: 2,
              maxLines: 4,
              decoration: InputDecoration(
                labelText: 'Description (optional)',
                hintText: 'Brief note on which grades, sets, or rounds use this collection',
                filled: true,
                fillColor: colors.surfaceContainerLow,
              ),
            ),
            const SizedBox(height: 16),
            Text(
              'COLLECTION SETTINGS',
              style: theme.textTheme.labelSmall?.copyWith(
                color: colors.onSurfaceVariant,
                fontWeight: FontWeight.w800,
                letterSpacing: 0.7,
              ),
            ),
            const SizedBox(height: 8),
            Material(
              color: colors.surfaceContainerLow,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(BasaRadius.medium),
                side: BorderSide(color: colors.outlineVariant.withValues(alpha: 0.7)),
              ),
              clipBehavior: Clip.antiAlias,
              child: Column(
                children: [
                  SwitchListTile(
                    value: _gradeLeveled,
                    onChanged: (v) => setState(() => _gradeLeveled = v),
                    title: Text(
                      'Grade-leveled passages',
                      style: theme.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w700),
                    ),
                    subtitle: Text(
                      'Passages carry a grade level (used for level stepping)',
                      style: theme.textTheme.bodySmall?.copyWith(color: colors.onSurfaceVariant),
                    ),
                  ),
                  Divider(height: 1, color: colors.outlineVariant.withValues(alpha: 0.55)),
                  SwitchListTile(
                    value: _hasComprehension,
                    onChanged: (v) => setState(() => _hasComprehension = v),
                    title: Text(
                      'Comprehension questions',
                      style: theme.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w700),
                    ),
                    subtitle: Text(
                      'Passages come with multiple-choice comprehension items',
                      style: theme.textTheme.bodySmall?.copyWith(color: colors.onSurfaceVariant),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel')),
        FilledButton.icon(
          onPressed: _submit,
          icon: const Icon(Icons.check_rounded, size: 18),
          label: const Text('Save collection'),
        ),
      ],
    );
  }
}

// ---- 2. Add Passage Modal (visual Grade/Set/Round chips + live word count) ----

class _PassageDraft {
  final String title;
  final int? level;
  final String? setCode;
  final String? testType;
  final String? motivation;
  final String body;
  final int wordCount;

  const _PassageDraft({
    required this.title,
    this.level,
    this.setCode,
    this.testType,
    this.motivation,
    required this.body,
    required this.wordCount,
  });
}

class _AddPassageDialog extends StatefulWidget {
  final PhilIriCollection collection;
  const _AddPassageDialog({required this.collection});

  @override
  State<_AddPassageDialog> createState() => _AddPassageDialogState();
}

class _AddPassageDialogState extends State<_AddPassageDialog> {
  final _formKey = GlobalKey<FormState>();
  final _title = TextEditingController();
  final _motivation = TextEditingController();
  final _body = TextEditingController();
  final _wordOverride = TextEditingController();

  int? _level = 4;
  String? _setCode;
  String? _testType;
  bool _manualWords = false;

  int get _detectedWords {
    final text = _body.text.trim();
    return text.isEmpty ? 0 : text.split(RegExp(r'\s+')).length;
  }

  @override
  void initState() {
    super.initState();
    if (!widget.collection.isGradeLeveled) _level = null;
  }

  @override
  void dispose() {
    _title.dispose();
    _motivation.dispose();
    _body.dispose();
    _wordOverride.dispose();
    super.dispose();
  }

  void _submit() {
    if (!_formKey.currentState!.validate()) return;
    final body = _body.text.trim();
    final detected = _detectedWords;
    final words = _manualWords ? (int.tryParse(_wordOverride.text.trim()) ?? detected) : detected;
    final motivation = _motivation.text.trim();
    Navigator.of(context).pop(
      _PassageDraft(
        title: _title.text.trim(),
        level: _level,
        setCode: _setCode,
        testType: _testType,
        motivation: motivation.isEmpty ? null : motivation,
        body: body,
        wordCount: words,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    const sets = ['A', 'B', 'C', 'D'];
    const types = [
      (null, 'Any round'),
      ('pre', 'Pretest'),
      ('mosy', 'MOSY'),
      ('post', 'Posttest'),
    ];

    return _StudioDialogShell(
      icon: Icons.auto_stories_outlined,
      title: 'Add passage',
      subtitle: 'Adding to ${widget.collection.name}',
      maxWidth: 640,
      content: Form(
        key: _formKey,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextFormField(
              controller: _title,
              autofocus: true,
              decoration: InputDecoration(
                labelText: 'Passage title',
                hintText: 'e.g. The Clever Heron',
                filled: true,
                fillColor: colors.surfaceContainerLow,
              ),
              validator: (v) => (v == null || v.trim().isEmpty) ? 'Enter a title.' : null,
            ),
            const SizedBox(height: 16),
            if (widget.collection.isGradeLeveled) ...[
              Text(
                'GRADE LEVEL',
                style: theme.textTheme.labelSmall?.copyWith(
                  color: colors.onSurfaceVariant,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 0.7,
                ),
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  ChoiceChip(
                    label: const Text('None'),
                    selected: _level == null,
                    selectedColor: colors.primaryContainer,
                    checkmarkColor: colors.onPrimaryContainer,
                    visualDensity: VisualDensity.compact,
                    onSelected: (_) => setState(() => _level = null),
                  ),
                  for (var g = 2; g <= 10; g++)
                    ChoiceChip(
                      label: Text('G$g'),
                      selected: _level == g,
                      selectedColor: colors.primaryContainer,
                      checkmarkColor: colors.onPrimaryContainer,
                      visualDensity: VisualDensity.compact,
                      onSelected: (_) => setState(() => _level = g),
                    ),
                ],
              ),
              const SizedBox(height: 14),
            ],
            LayoutBuilder(
              builder: (context, c) {
                final setPicker = Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'BOOKLET SET',
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: colors.onSurfaceVariant,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.7,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        ChoiceChip(
                          label: const Text('None'),
                          selected: _setCode == null,
                          selectedColor: colors.primaryContainer,
                          checkmarkColor: colors.onPrimaryContainer,
                          visualDensity: VisualDensity.compact,
                          onSelected: (_) => setState(() => _setCode = null),
                        ),
                        for (final s in sets)
                          ChoiceChip(
                            label: Text('Set $s'),
                            selected: _setCode == s,
                            selectedColor: colors.primaryContainer,
                            checkmarkColor: colors.onPrimaryContainer,
                            visualDensity: VisualDensity.compact,
                            onSelected: (_) => setState(() => _setCode = s),
                          ),
                      ],
                    ),
                  ],
                );
                final typePicker = Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'BOOKLET LABEL',
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: colors.onSurfaceVariant,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.7,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        for (final (code, label) in types)
                          ChoiceChip(
                            label: Text(label),
                            selected: _testType == code,
                            selectedColor: colors.primaryContainer,
                            checkmarkColor: colors.onPrimaryContainer,
                            visualDensity: VisualDensity.compact,
                            onSelected: (_) => setState(() => _testType = code),
                          ),
                      ],
                    ),
                  ],
                );
                if (c.maxWidth >= 540) {
                  return Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(child: setPicker),
                      const SizedBox(width: 14),
                      Expanded(child: typePicker),
                    ],
                  );
                }
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [setPicker, const SizedBox(height: 12), typePicker],
                );
              },
            ),
            const SizedBox(height: 14),
            TextFormField(
              controller: _motivation,
              decoration: InputDecoration(
                labelText: 'Motivation question (optional)',
                hintText: 'Prompt asked before the learner reads the story',
                filled: true,
                fillColor: colors.surfaceContainerLow,
              ),
            ),
            const SizedBox(height: 14),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  'PASSAGE TEXT',
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: colors.onSurfaceVariant,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.7,
                  ),
                ),
                StatusChip('$_detectedWords words detected', tone: StatusTone.neutral, shrink: true),
              ],
            ),
            const SizedBox(height: 6),
            TextFormField(
              controller: _body,
              minLines: 5,
              maxLines: 10,
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(
                hintText: 'Paste or type the passage here (separate paragraphs with a new line)…',
                filled: true,
                fillColor: colors.surfaceContainerLow,
              ),
              validator: (v) => (v == null || v.trim().isEmpty) ? 'Enter the passage text.' : null,
            ),
            const SizedBox(height: 8),
            CheckboxListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              value: _manualWords,
              onChanged: (v) => setState(() => _manualWords = v ?? false),
              title: Text(
                'Override printed word count (optional)',
                style: theme.textTheme.bodySmall?.copyWith(color: colors.onSurfaceVariant),
              ),
            ),
            if (_manualWords) ...[
              const SizedBox(height: 4),
              SizedBox(
                width: 180,
                child: TextFormField(
                  controller: _wordOverride,
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  decoration: InputDecoration(
                    labelText: 'Number of words',
                    hintText: '$_detectedWords',
                    isDense: true,
                    filled: true,
                    fillColor: colors.surfaceContainerLow,
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel')),
        FilledButton.icon(
          onPressed: _submit,
          icon: const Icon(Icons.check_rounded, size: 18),
          label: const Text('Save passage'),
        ),
      ],
    );
  }
}

// ---- 3. Add Question Modal (interactive A/B/C/D builder + visual Answer Key) ----

class _QuestionDraft {
  final String prompt;
  final List<String> choices;
  final String answerKey;
  final PhilIriQuestionType? questionType;

  const _QuestionDraft({
    required this.prompt,
    required this.choices,
    required this.answerKey,
    this.questionType,
  });
}

class _AddQuestionDialog extends StatefulWidget {
  final String passageTitle;
  const _AddQuestionDialog({required this.passageTitle});

  @override
  State<_AddQuestionDialog> createState() => _AddQuestionDialogState();
}

class _AddQuestionDialogState extends State<_AddQuestionDialog> {
  final _formKey = GlobalKey<FormState>();
  final _prompt = TextEditingController();
  final List<TextEditingController> _choices = [
    TextEditingController(),
    TextEditingController(),
    TextEditingController(),
    TextEditingController(),
  ];
  int _keyIndex = 0;
  PhilIriQuestionType? _type;

  @override
  void dispose() {
    _prompt.dispose();
    for (final c in _choices) {
      c.dispose();
    }
    super.dispose();
  }

  void _addChoice() {
    if (_choices.length >= 6) return;
    setState(() => _choices.add(TextEditingController()));
  }

  void _removeChoice(int index) {
    if (_choices.length <= 2) return;
    setState(() {
      _choices.removeAt(index).dispose();
      if (_keyIndex >= _choices.length) _keyIndex = _choices.length - 1;
    });
  }

  void _submit() {
    if (!_formKey.currentState!.validate()) return;
    final nonEmpty = <String>[];
    String? keyLetter;
    for (var i = 0; i < _choices.length; i++) {
      final text = _choices[i].text.trim();
      if (text.isEmpty) continue;
      if (i == _keyIndex) keyLetter = PhilIriQuestion.letterOf(nonEmpty.length);
      nonEmpty.add(text);
    }
    if (nonEmpty.length < 2) {
      showNote(context, 'Enter at least 2 answer choices.');
      return;
    }
    keyLetter ??= 'a';
    Navigator.of(context).pop(
      _QuestionDraft(
        prompt: _prompt.text.trim(),
        choices: nonEmpty,
        answerKey: keyLetter,
        questionType: _type,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return _StudioDialogShell(
      icon: Icons.quiz_outlined,
      title: 'Add comprehension question',
      subtitle: widget.passageTitle,
      maxWidth: 580,
      content: Form(
        key: _formKey,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextFormField(
              controller: _prompt,
              autofocus: true,
              minLines: 2,
              maxLines: 4,
              decoration: InputDecoration(
                labelText: 'Question prompt',
                hintText: 'e.g. Why did the heron wait by the river?',
                filled: true,
                fillColor: colors.surfaceContainerLow,
              ),
              validator: (v) => (v == null || v.trim().isEmpty) ? 'Enter a question.' : null,
            ),
            const SizedBox(height: 14),
            Text(
              'QUESTION TYPE (OPTIONAL)',
              style: theme.textTheme.labelSmall?.copyWith(
                color: colors.onSurfaceVariant,
                fontWeight: FontWeight.w800,
                letterSpacing: 0.7,
              ),
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                ChoiceChip(
                  label: const Text('Unlabeled'),
                  selected: _type == null,
                  selectedColor: colors.primaryContainer,
                  checkmarkColor: colors.onPrimaryContainer,
                  visualDensity: VisualDensity.compact,
                  onSelected: (_) => setState(() => _type = null),
                ),
                for (final t in PhilIriQuestionType.values)
                  ChoiceChip(
                    label: Text('${t.name[0].toUpperCase()}${t.name.substring(1)} (${t.code})'),
                    selected: _type == t,
                    selectedColor: colors.primaryContainer,
                    checkmarkColor: colors.onPrimaryContainer,
                    visualDensity: VisualDensity.compact,
                    onSelected: (_) => setState(() => _type = t),
                  ),
              ],
            ),
            const SizedBox(height: 16),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  'CHOICES (TAP LETTER TO SET ANSWER KEY)',
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: colors.onSurfaceVariant,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.6,
                  ),
                ),
                if (_choices.length < 6)
                  TextButton.icon(
                    onPressed: _addChoice,
                    icon: const Icon(Icons.add_rounded, size: 16),
                    label: const Text('Add choice'),
                  ),
              ],
            ),
            const SizedBox(height: 6),
            for (var i = 0; i < _choices.length; i++) ...[
              if (i > 0) const SizedBox(height: 8),
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Tooltip(
                    message: _keyIndex == i ? 'Correct answer' : 'Mark as correct answer',
                    child: InkWell(
                      onTap: () => setState(() => _keyIndex = i),
                      borderRadius: BorderRadius.circular(10),
                      child: Container(
                        width: 36,
                        height: 36,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: _keyIndex == i ? colors.tertiary : colors.surfaceContainerHighest,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: _keyIndex == i ? colors.tertiary : colors.outlineVariant,
                          ),
                        ),
                        child: Text(
                          PhilIriQuestion.letterOf(i).toUpperCase(),
                          style: theme.textTheme.labelLarge?.copyWith(
                            fontWeight: FontWeight.w800,
                            color: _keyIndex == i ? colors.onTertiary : colors.onSurfaceVariant,
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: TextFormField(
                      controller: _choices[i],
                      decoration: InputDecoration(
                        isDense: true,
                        filled: true,
                        fillColor: _keyIndex == i
                            ? colors.tertiary.withValues(alpha: 0.08)
                            : colors.surfaceContainerLow,
                        hintText: 'Choice ${PhilIriQuestion.letterOf(i).toUpperCase()}${i >= 3 ? ' (optional)' : ''}',
                      ),
                    ),
                  ),
                  if (_choices.length > 2) ...[
                    const SizedBox(width: 4),
                    IconButton(
                      tooltip: 'Remove choice',
                      visualDensity: VisualDensity.compact,
                      onPressed: () => _removeChoice(i),
                      icon: Icon(Icons.close_rounded, size: 18, color: colors.onSurfaceVariant),
                    ),
                  ],
                ],
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel')),
        FilledButton.icon(
          onPressed: _submit,
          icon: const Icon(Icons.check_rounded, size: 18),
          label: const Text('Save question'),
        ),
      ],
    );
  }
}

// ---- 4. Add Rubric Criterion Modal ----

class _CriterionDraft {
  final String name;
  final int scaleMin;
  final int scaleMax;
  const _CriterionDraft({required this.name, required this.scaleMin, required this.scaleMax});
}

class _AddCriterionDialog extends StatefulWidget {
  final String collectionName;
  const _AddCriterionDialog({required this.collectionName});

  @override
  State<_AddCriterionDialog> createState() => _AddCriterionDialogState();
}

class _AddCriterionDialogState extends State<_AddCriterionDialog> {
  final _formKey = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _min = TextEditingController(text: '1');
  final _max = TextEditingController(text: '4');

  @override
  void dispose() {
    _name.dispose();
    _min.dispose();
    _max.dispose();
    super.dispose();
  }

  void _submit() {
    if (!_formKey.currentState!.validate()) return;
    final min = int.tryParse(_min.text.trim());
    final max = int.tryParse(_max.text.trim());
    if (min == null || max == null || max <= min) {
      showNote(context, 'Highest score must be a whole number greater than lowest score.');
      return;
    }
    Navigator.of(context).pop(_CriterionDraft(name: _name.text.trim(), scaleMin: min, scaleMax: max));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final min = int.tryParse(_min.text.trim());
    final max = int.tryParse(_max.text.trim());
    final validPreview = min != null && max != null && max > min && (max - min) <= 10;

    return _StudioDialogShell(
      icon: Icons.rule_rounded,
      title: 'Add rubric criterion',
      subtitle: widget.collectionName,
      maxWidth: 460,
      content: Form(
        key: _formKey,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextFormField(
              controller: _name,
              autofocus: true,
              decoration: InputDecoration(
                labelText: 'Criterion name',
                hintText: 'e.g. Fluency & Expression',
                filled: true,
                fillColor: colors.surfaceContainerLow,
              ),
              validator: (v) => (v == null || v.trim().isEmpty) ? 'Enter a criterion name.' : null,
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  child: TextFormField(
                    controller: _min,
                    keyboardType: TextInputType.number,
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                    onChanged: (_) => setState(() {}),
                    decoration: InputDecoration(
                      labelText: 'Lowest score',
                      filled: true,
                      fillColor: colors.surfaceContainerLow,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: TextFormField(
                    controller: _max,
                    keyboardType: TextInputType.number,
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                    onChanged: (_) => setState(() {}),
                    decoration: InputDecoration(
                      labelText: 'Highest score',
                      filled: true,
                      fillColor: colors.surfaceContainerLow,
                    ),
                  ),
                ),
              ],
            ),
            if (validPreview) ...[
              const SizedBox(height: 14),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: colors.surfaceContainerLow,
                  borderRadius: BorderRadius.circular(BasaRadius.medium),
                  border: Border.all(color: colors.outlineVariant.withValues(alpha: 0.65)),
                ),
                child: Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      'Scale preview:',
                      style: theme.textTheme.labelSmall?.copyWith(color: colors.onSurfaceVariant),
                    ),
                    for (var v = min; v <= max; v++)
                      Container(
                        width: 26,
                        height: 24,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: colors.primaryContainer,
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          '$v',
                          style: theme.textTheme.labelSmall?.copyWith(
                            fontWeight: FontWeight.w800,
                            color: colors.onPrimaryContainer,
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
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel')),
        FilledButton.icon(
          onPressed: _submit,
          icon: const Icon(Icons.check_rounded, size: 18),
          label: const Text('Save criterion'),
        ),
      ],
    );
  }
}

/// Polished action modal for a collection or passage.
Future<String?> _pickAction(
  BuildContext context, {
  required String title,
  String? subtitle,
  required List<String> options,
  required String Function(String) label,
}) {
  return showDialog<String>(
    context: context,
    builder: (context) {
      final theme = Theme.of(context);
      final colors = theme.colorScheme;
      return Dialog(
        insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
        backgroundColor: colors.surfaceContainerLowest,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: BorderSide(color: colors.outlineVariant.withValues(alpha: 0.75)),
        ),
        clipBehavior: Clip.antiAlias,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 18, 12, 12),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            title,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800),
                          ),
                          if (subtitle != null) ...[
                            const SizedBox(height: 2),
                            Text(
                              subtitle,
                              style: theme.textTheme.bodySmall?.copyWith(color: colors.onSurfaceVariant),
                            ),
                          ],
                        ],
                      ),
                    ),
                    IconButton(
                      tooltip: 'Close',
                      onPressed: () => Navigator.of(context).pop(),
                      icon: const Icon(Icons.close_rounded, size: 20),
                    ),
                  ],
                ),
              ),
              Divider(height: 1, color: colors.outlineVariant.withValues(alpha: 0.6)),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (final o in options)
                      () {
                        final delete = o == 'delete';
                        final icon = switch (o) {
                          'off' => Icons.visibility_off_outlined,
                          'on' => Icons.visibility_outlined,
                          'promote' => Icons.public_rounded,
                          _ => Icons.delete_outline_rounded,
                        };
                        return ListTile(
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                          leading: IconBadge(
                            icon,
                            size: 34,
                            background: delete ? colors.errorContainer : colors.primaryContainer,
                            foreground: delete ? colors.onErrorContainer : colors.onPrimaryContainer,
                          ),
                          title: Text(
                            label(o),
                            style: theme.textTheme.bodyMedium?.copyWith(
                              fontWeight: FontWeight.w600,
                              color: delete ? colors.error : colors.onSurface,
                            ),
                          ),
                          onTap: () => Navigator.of(context).pop(o),
                        );
                      }(),
                  ],
                ),
              ),
              Divider(height: 1, color: colors.outlineVariant.withValues(alpha: 0.6)),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                child: Align(
                  alignment: Alignment.centerRight,
                  child: TextButton(
                    onPressed: () => Navigator.of(context).pop(),
                    child: const Text('Cancel'),
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    },
  );
}
