// lib/ui/phil_iri/held_miscues.dart
// Miscues marked during a Phil-IRI oral reading but not saved yet ("held"):
// the tutor taps the missed words while the learner reads (no drawer, no
// save, so the tutor keeps pace), then chooses each word's type in the
// "Choose the miscue types" card and saves them all at once. Spec
// docs/superpowers/specs/2026-12-07-phil-iri-mark-then-classify-design.md.
import 'package:flutter/material.dart';

import '../../core/models/phil_iri_miscue.dart';
import '../common/screen_kit.dart';

/// One word marked during the reading, not saved yet.
class HeldMiscue {
  final int wordIndex;
  PhilIriMiscueType type = PhilIriMiscueType.mispronunciation;
  bool selfCorrected;
  String spoken = '';
  HeldMiscue(this.wordIndex, {this.selfCorrected = false});
}

/// The next mark of a word on a tap: none -> miscue -> self-corrected -> none.
HeldMiscue? cycleHeldMiscue(HeldMiscue? current, int wordIndex) {
  if (current == null) return HeldMiscue(wordIndex);
  if (!current.selfCorrected) return current..selfCorrected = true;
  return null;
}

/// The held marks in passage order, each with its type (Mispronunciation
/// unless changed), self-corrected switch and what the learner said. Going
/// over the list is optional: Save at the top saves them as they are.
class HeldMiscuesCard extends StatefulWidget {
  final List<HeldMiscue> marks;
  final List<String> words;
  final VoidCallback onChanged;
  final VoidCallback onSave;
  final bool saving;
  const HeldMiscuesCard(
      {super.key, required this.marks, required this.words, required this.onChanged, required this.onSave, this.saving = false});

  @override
  State<HeldMiscuesCard> createState() => _HeldMiscuesCardState();
}

class _HeldMiscuesCardState extends State<HeldMiscuesCard> {
  final _said = <int, TextEditingController>{};

  TextEditingController _controller(HeldMiscue m) =>
      _said.putIfAbsent(m.wordIndex, () => TextEditingController(text: m.spoken));

  @override
  void dispose() {
    for (final c in _said.values) {
      c.dispose();
    }
    super.dispose();
  }

  String _word(int i) => i < widget.words.length ? widget.words[i] : '?';

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final marks = [...widget.marks]..sort((a, b) => a.wordIndex.compareTo(b.wordIndex));
    // Controllers of words no longer held go away with them.
    for (final gone in _said.keys.where((k) => !marks.any((m) => m.wordIndex == k)).toList()) {
      _said.remove(gone)!.dispose();
    }
    final n = marks.length;
    return Material(
      color: colors.surfaceContainerLow,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(color: colors.primary.withValues(alpha: 0.4)),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
            decoration: BoxDecoration(
              color: colors.primaryContainer.withValues(alpha: 0.25),
              border: Border(bottom: BorderSide(color: colors.outlineVariant.withValues(alpha: 0.55))),
            ),
            child: LayoutBuilder(
              builder: (context, constraints) {
                final narrow = constraints.maxWidth < 520;
                final heading = Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    IconBadge(
                      Icons.checklist,
                      size: 34,
                      background: colors.primaryContainer,
                      foreground: colors.onPrimaryContainer,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Choose the miscue types',
                            style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            'Saved as Mispronunciation unless you change them. You can change a type later by tapping the word.',
                            style: theme.textTheme.bodySmall?.copyWith(color: colors.onSurfaceVariant),
                          ),
                        ],
                      ),
                    ),
                  ],
                );
                final saveBtn = FilledButton.icon(
                  onPressed: widget.saving ? null : widget.onSave,
                  style: FilledButton.styleFrom(
                    backgroundColor: colors.primaryContainer,
                    foregroundColor: colors.onPrimaryContainer,
                    side: BorderSide(color: colors.primary.withValues(alpha: 0.45)),
                    minimumSize: const Size(0, 40),
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                  ),
                  icon: const Icon(Icons.save_outlined, size: 18),
                  label: Text(n == 1 ? 'Save 1 miscue' : 'Save $n miscues'),
                );
                if (narrow) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      heading,
                      const SizedBox(height: 10),
                      Align(alignment: Alignment.centerLeft, child: saveBtn),
                    ],
                  );
                }
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Expanded(child: heading),
                    const SizedBox(width: 12),
                    saveBtn,
                  ],
                );
              },
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var i = 0; i < marks.length; i++) ...[
                  if (i > 0) const SizedBox(height: 12),
                  () {
                    final m = marks[i];
                    return Material(
                      key: ValueKey('held-${m.wordIndex}'),
                      color: colors.surfaceContainerLowest,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                        side: BorderSide(color: colors.outlineVariant.withValues(alpha: 0.65)),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.all(14),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                              decoration: BoxDecoration(
                                color: colors.errorContainer.withValues(alpha: 0.7),
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(color: colors.error.withValues(alpha: 0.4)),
                              ),
                              child: Text(
                                '“${_word(m.wordIndex)}”',
                                style: theme.textTheme.titleSmall?.copyWith(
                                  fontWeight: FontWeight.w800,
                                  color: colors.onErrorContainer,
                                ),
                              ),
                            ),
                            const SizedBox(height: 10),
                            Wrap(
                              spacing: 6,
                              runSpacing: 6,
                              children: [
                                for (final t in PhilIriMiscueType.values)
                                  ChoiceChip(
                                    label: Text(t.label),
                                    selected: m.type == t,
                                    selectedColor: colors.primaryContainer,
                                    checkmarkColor: colors.onPrimaryContainer,
                                    visualDensity: VisualDensity.compact,
                                    onSelected: (_) {
                                      setState(() => m.type = t);
                                      widget.onChanged();
                                    },
                                  ),
                              ],
                            ),
                            if (m.type == PhilIriMiscueType.insertion)
                              Padding(
                                padding: const EdgeInsets.only(top: 8),
                                child: Text(
                                  'This records the added word before “${_word(m.wordIndex)}”.',
                                  style: theme.textTheme.bodySmall?.copyWith(color: colors.onSurfaceVariant),
                                ),
                              ),
                            const SizedBox(height: 6),
                            SwitchListTile(
                              dense: true,
                              contentPadding: EdgeInsets.zero,
                              value: m.selfCorrected,
                              title: Text(
                                'Self-corrected (recorded, not counted)',
                                style: theme.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w500),
                              ),
                              onChanged: (v) {
                                setState(() => m.selfCorrected = v);
                                widget.onChanged();
                              },
                            ),
                            const SizedBox(height: 4),
                            TextField(
                              controller: _controller(m),
                              decoration: InputDecoration(
                                labelText: 'What the learner said (optional)',
                                isDense: true,
                                filled: true,
                                fillColor: colors.surfaceContainerLow,
                              ),
                              onChanged: (v) => m.spoken = v,
                            ),
                          ],
                        ),
                      ),
                    );
                  }(),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}
