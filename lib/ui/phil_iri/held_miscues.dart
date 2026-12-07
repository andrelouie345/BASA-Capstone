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
    return SectionCard(
      title: 'Choose the miscue types',
      icon: Icons.checklist,
      children: [
        Text('Saved as Mispronunciation unless you change them. You can change a type later by tapping the word.',
            style: theme.textTheme.bodySmall?.copyWith(color: colors.onSurfaceVariant)),
        const SizedBox(height: 10),
        Align(
          alignment: Alignment.centerLeft,
          child: FilledButton.icon(
            onPressed: widget.saving ? null : widget.onSave,
            icon: const Icon(Icons.save_outlined),
            label: Text(n == 1 ? 'Save 1 miscue' : 'Save $n miscues'),
          ),
        ),
        for (final m in marks) ...[
          const Divider(height: 24),
          Column(
            key: ValueKey('held-${m.wordIndex}'),
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('“${_word(m.wordIndex)}”', style: theme.textTheme.titleMedium),
              const SizedBox(height: 8),
              Wrap(spacing: 6, runSpacing: 6, children: [
                for (final t in PhilIriMiscueType.values)
                  ChoiceChip(
                    label: Text(t.label),
                    selected: m.type == t,
                    onSelected: (_) {
                      setState(() => m.type = t);
                      widget.onChanged();
                    },
                  ),
              ]),
              if (m.type == PhilIriMiscueType.insertion)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text('This records the added word before “${_word(m.wordIndex)}”.', style: theme.textTheme.bodySmall),
                ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                value: m.selfCorrected,
                title: const Text('Self-corrected (recorded, not counted)'),
                onChanged: (v) {
                  setState(() => m.selfCorrected = v);
                  widget.onChanged();
                },
              ),
              TextField(
                controller: _controller(m),
                decoration: const InputDecoration(labelText: 'What the learner said (optional)'),
                onChanged: (v) => m.spoken = v,
              ),
            ],
          ),
        ],
      ],
    );
  }
}
