// lib/ui/common/screen_kit.dart
// Small pieces every screen reuses, so each screen file holds only what is
// its own: a body that loads from a ViewModel (loading / error / retry), an
// action runner that applies the error rule, dialogs, labelled values and a
// place to save exported files.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';

import '../../viewmodels/app_viewmodels.dart';
import '../basa_scope.dart';
import 'error_display.dart';
import 'search.dart';

export 'search.dart';

/// The ViewModels (both builds). Read before any await.
AppViewModels vmsOf(BuildContext context) => BasaScope.of(context);

/// Loads [load] once (and again when [reloadKey] changes or the user asks),
/// shows a spinner meanwhile and the error rule on failure, then [builder].
/// [load] gets the ViewModels, read before the call (no context across an await).
class LoadView<T> extends StatefulWidget {
  final Future<T> Function(AppViewModels vms) load;
  final Widget Function(BuildContext context, T data, VoidCallback reload) builder;
  final Object? reloadKey;

  /// Names the screen in the log line of an unexpected error.
  final String where;

  /// Optional plain-language status shown beneath the loading spinner.
  final String? loadingLabel;

  const LoadView({
    super.key,
    required this.load,
    required this.builder,
    this.reloadKey,
    this.where = 'LoadView',
    this.loadingLabel,
  });

  @override
  State<LoadView<T>> createState() => _LoadViewState<T>();
}

class _LoadViewState<T> extends State<LoadView<T>> {
  bool _loading = true;
  String? _error;
  T? _data;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  @override
  void didUpdateWidget(covariant LoadView<T> old) {
    super.didUpdateWidget(old);
    // After this frame: a ViewModel logs at once, and the debug console redraws on every log line.
    if (old.reloadKey != widget.reloadKey) WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    if (!mounted) return;
    final vms = BasaScope.of(context);
    // The spinner only on the first load (or after an error): a reload after
    // an action keeps the page as it is until the new data is in, so marking
    // a word mid-reading doesn't blink the screen (digitized screens review C1).
    setState(() {
      _loading = _data == null || _error != null;
      _error = null;
    });
    try {
      final data = await widget.load(vms);
      if (mounted) {
        setState(() {
          _data = data;
          _loading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = errorMessageFor(e, where: widget.where);
          _loading = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final Widget child;
    if (_loading) {
      child = LoadingNote(key: const ValueKey('loading'), label: widget.loadingLabel);
    } else if (_error != null) {
      child = ErrorMessage(key: const ValueKey('error'), message: _error!, onRetry: _load, fill: true);
    } else {
      child = KeyedSubtree(key: const ValueKey('data'), child: widget.builder(context, _data as T, _load));
    }
    return AnimatedSwitcher(duration: const Duration(milliseconds: 180), child: child);
  }
}

/// Runs [action]; on failure shows the error rule in a snack bar and returns
/// null. On success shows [done] (when given) and returns the result.
Future<R?> runAction<R>(BuildContext context, Future<R> Function() action, {String? done, String where = 'BASA'}) async {
  final messenger = ScaffoldMessenger.of(context);
  final colors = Theme.of(context).colorScheme;
  try {
    final r = await action();
    if (done != null) messenger.showSnackBar(SnackBar(content: Text(done)));
    return r;
  } catch (e) {
    messenger.showSnackBar(SnackBar(
      backgroundColor: colors.errorContainer,
      content: Text(errorMessageFor(e, where: where), style: TextStyle(color: colors.onErrorContainer)),
    ));
    return null;
  }
}

/// [runAction] for an action without a result: true when it succeeded.
Future<bool> runStep(BuildContext context, Future<void> Function() action, {String? done, String where = 'BASA'}) async =>
    await runAction<bool>(context, () async {
      await action();
      return true;
    }, done: done, where: where) ??
    false;

/// A plain message in a snack bar.
void showNote(BuildContext context, String text) =>
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

/// Asks yes / no. True only on [action].
Future<bool> confirm(BuildContext context,
    {required String title, String? body, String action = 'OK', bool destructive = false}) async {
  final colors = Theme.of(context).colorScheme;
  final yes = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(title),
      content: body == null ? null : SingleChildScrollView(child: Text(body)),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(false), child: const Text('Cancel')),
        FilledButton(
          style: destructive ? FilledButton.styleFrom(backgroundColor: colors.error, foregroundColor: colors.onError) : null,
          onPressed: () => Navigator.of(context).pop(true),
          child: Text(action),
        ),
      ],
    ),
  );
  return yes == true;
}

/// Shows a long text (a report, a result) that can be selected and copied.
Future<void> showTextDialog(BuildContext context, {required String title, required String text}) => showDialog<void>(
  context: context,
  builder: (context) => AlertDialog(
    title: Text(title),
    content: SizedBox(width: 560, child: SingleChildScrollView(child: SelectableText(text))),
    actions: [TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Close'))],
  ),
);

/// The warning every Remove of unsent work shows (owner 2026-11-15).
const removeUnsentWarning = "Only the learner's latest one can be removed, and only before it is uploaded. "
    'Once it is on the server it stays: ask your coordinator.';

/// One field of [askFields].
class FieldSpec {
  final String key;
  final String label;
  final String initial;
  final String? hint;
  /// Shown under the field, kept visible while typing (several lines).
  final String? helper;
  final bool number;
  final bool multiline;
  final bool optional;

  const FieldSpec(
    this.key,
    this.label, {
    this.initial = '',
    this.hint,
    this.helper,
    this.number = false,
    this.multiline = false,
    this.optional = false,
  });
}

/// A dialog with text fields; returns key → trimmed text, or null when
/// cancelled. Required fields must not be empty. [onHelp] adds a "?" to the
/// title (e.g. opening a help page over the dialog; what was typed stays).
Future<Map<String, String>?> askFields(BuildContext context,
    {required String title,
    required List<FieldSpec> fields,
    String action = 'Save',
    String? note,
    VoidCallback? onHelp,
    String helpTooltip = 'Help'}) {
  return showDialog<Map<String, String>>(
    context: context,
    builder: (context) => _FieldsDialog(
        title: title, fields: fields, action: action, note: note, onHelp: onHelp, helpTooltip: helpTooltip),
  );
}

class _FieldsDialog extends StatefulWidget {
  final String title;
  final List<FieldSpec> fields;
  final String action;
  final String? note;
  final VoidCallback? onHelp;
  final String helpTooltip;
  const _FieldsDialog(
      {required this.title,
      required this.fields,
      required this.action,
      this.note,
      this.onHelp,
      this.helpTooltip = 'Help'});

  @override
  State<_FieldsDialog> createState() => _FieldsDialogState();
}

class _FieldsDialogState extends State<_FieldsDialog> {
  late final Map<String, TextEditingController> _c = {
    for (final f in widget.fields) f.key: TextEditingController(text: f.initial),
  };
  final _form = GlobalKey<FormState>();

  @override
  void dispose() {
    for (final c in _c.values) {
      c.dispose();
    }
    super.dispose();
  }

  void _submit() {
    if (!_form.currentState!.validate()) return;
    Navigator.of(context).pop({for (final e in _c.entries) e.key: e.value.text.trim()});
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: widget.onHelp == null
          ? Text(widget.title)
          : Row(children: [
              Expanded(child: Text(widget.title)),
              IconButton(icon: const Icon(Icons.help_outline), tooltip: widget.helpTooltip, onPressed: widget.onHelp),
            ]),
      content: SizedBox(
        width: 460,
        child: Form(
          key: _form,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (widget.note != null)
                  Padding(padding: const EdgeInsets.only(bottom: 12), child: Text(widget.note!)),
                for (final f in widget.fields)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: TextFormField(
                      controller: _c[f.key],
                      decoration: InputDecoration(labelText: f.label, hintText: f.hint, helperText: f.helper, helperMaxLines: 6),
                      keyboardType: f.number
                          ? const TextInputType.numberWithOptions(decimal: true)
                          : f.multiline
                          ? TextInputType.multiline
                          : TextInputType.text,
                      minLines: f.multiline ? 2 : 1,
                      maxLines: f.multiline ? 5 : 1,
                      validator: (v) => !f.optional && (v == null || v.trim().isEmpty) ? 'Required' : null,
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel')),
        FilledButton(onPressed: _submit, child: Text(widget.action)),
      ],
    );
  }
}

/// Picks one of [options] in a dialog; null when cancelled. More than
/// [kSearchableThreshold] options get a search box, unless [searchable] is
/// false (an action menu).
Future<T?> pickOne<T>(BuildContext context,
    {required String title, required List<T> options, required String Function(T) label, bool? searchable}) {
  if (searchable ?? options.length > kSearchableThreshold) {
    return showSearchPick<T>(context, title: title, options: options, label: label);
  }
  return showDialog<T>(
    context: context,
    builder: (context) => SimpleDialog(
      title: Text(title),
      children: [
        for (final o in options)
          SimpleDialogOption(onPressed: () => Navigator.of(context).pop(o), child: Text(label(o))),
      ],
    ),
  );
}

/// A label and its value on one line.
class InfoRow extends StatelessWidget {
  final String label;
  final String value;
  const InfoRow(this.label, this.value, {super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final labelStyle = theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant);
    final valueStyle = theme.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w500);
    return LayoutBuilder(
      builder: (context, c) {
        // Narrow (a phone card): the label above its value.
        if (c.maxWidth < 360) {
          return Padding(
            padding: const EdgeInsets.symmetric(vertical: 5),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label, style: theme.textTheme.labelMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
                const SizedBox(height: 2),
                SelectableText(value, style: valueStyle),
              ],
            ),
          );
        }
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 5),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(width: 170, child: Text(label, style: labelStyle)),
              const SizedBox(width: 8),
              Expanded(child: SelectableText(value, style: valueStyle)),
            ],
          ),
        );
      },
    );
  }
}

/// A rounded, tinted square holding an icon: the leading mark of cards and tiles.
class IconBadge extends StatelessWidget {
  final IconData icon;
  final double size;

  /// Background and icon colour; primaryContainer / onPrimaryContainer when null.
  final Color? background;
  final Color? foreground;

  const IconBadge(this.icon, {super.key, this.size = 40, this.background, this.foreground});

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: background ?? colors.primaryContainer,
        borderRadius: BorderRadius.circular(size * 0.3),
      ),
      child: Icon(icon, size: size * 0.52, color: foreground ?? colors.onPrimaryContainer),
    );
  }
}

/// A titled card around [children], with an optional leading [icon].
class SectionCard extends StatelessWidget {
  final String title;
  final List<Widget> children;
  final Widget? trailing;
  final IconData? icon;
  const SectionCard({super.key, required this.title, required this.children, this.trailing, this.icon});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                if (icon != null) ...[IconBadge(icon!, size: 34), const SizedBox(width: 12)],
                Expanded(child: Text(title, style: theme.textTheme.titleMedium)),
                ?trailing,
              ],
            ),
            const SizedBox(height: 12),
            ...children,
          ],
        ),
      ),
    );
  }
}

/// A big figure with its label, for summaries.
class StatTile extends StatelessWidget {
  final String label;
  final String value;
  final IconData? icon;
  const StatTile({super.key, required this.label, required this.value, this.icon});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          children: [
            if (icon != null) ...[IconBadge(icon!, size: 42), const SizedBox(width: 14)],
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    value,
                    style: theme.textTheme.headlineSmall?.copyWith(color: colors.onSurface, height: 1.1),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    label,
                    style: theme.textTheme.bodySmall?.copyWith(color: colors.onSurfaceVariant),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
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

/// [StatTile]s in as many columns as fit (about [tileWidth] px each).
class StatGrid extends StatelessWidget {
  final List<StatTile> tiles;
  final double tileWidth;
  const StatGrid({super.key, required this.tiles, this.tileWidth = 220});

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, c) {
      const gap = 12.0;
      final columns = (c.maxWidth / tileWidth).floor().clamp(1, 6);
      final w = (c.maxWidth - gap * (columns - 1)) / columns;
      return Wrap(
        spacing: gap,
        runSpacing: gap,
        children: [for (final t in tiles) SizedBox(width: w, child: t)],
      );
    },
  );
}

/// What a [StatusChip] says about its item.
enum StatusTone { neutral, good, warn, bad }

/// A small rounded label for an item's state (active, failed, passed, ...),
/// coloured from the scheme: good = tertiary, warn = secondary, bad = error.
class StatusChip extends StatelessWidget {
  final String label;
  final StatusTone tone;
  final IconData? icon;

  /// Cut the label with "…" when the space is too narrow. Only where the chip
  /// gets a bounded width (a Wrap, a column), never in an unbounded row.
  final bool shrink;
  const StatusChip(this.label, {super.key, this.tone = StatusTone.neutral, this.icon, this.shrink = false});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final fg = switch (tone) {
      StatusTone.neutral => colors.onSurfaceVariant,
      StatusTone.good => colors.tertiary,
      StatusTone.warn => colors.secondary,
      StatusTone.bad => colors.error,
    };
    final bg = tone == StatusTone.neutral ? colors.surfaceContainerHigh : fg.withValues(alpha: 0.12);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(8)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[Icon(icon, size: 14, color: fg), const SizedBox(width: 4)],
          if (shrink)
            Flexible(
              child: Text(label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelSmall?.copyWith(color: fg, fontWeight: FontWeight.w700)),
            )
          else
            Text(label, style: theme.textTheme.labelSmall?.copyWith(color: fg, fontWeight: FontWeight.w700)),
        ],
      ),
    );
  }
}

/// Pickers and search fields in one light panel: side by side when there is
/// room (each about [fieldWidth] px), stacked on phones.
class FilterBar extends StatelessWidget {
  final List<Widget> children;
  final double fieldWidth;
  const FilterBar({super.key, required this.children, this.fieldWidth = 300});

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: colors.surfaceContainerLow,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: colors.outlineVariant.withValues(alpha: 0.5)),
      ),
      child: LayoutBuilder(
        builder: (context, c) {
          const gap = 12.0;
          final columns = (c.maxWidth / fieldWidth).floor().clamp(1, children.isEmpty ? 1 : children.length);
          final w = (c.maxWidth - gap * (columns - 1)) / columns;
          return Wrap(
            spacing: gap,
            runSpacing: gap,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [for (final f in children) SizedBox(width: w, child: f)],
          );
        },
      ),
    );
  }
}

/// Rows of one list in one card, with dividers between them.
class ListCard extends StatelessWidget {
  final List<Widget> children;

  /// Shown above the rows, with an optional [trailing] (a count chip, a button).
  final String? title;
  final Widget? trailing;
  const ListCard({super.key, required this.children, this.title, this.trailing});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (title != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 14, 14, 6),
              child: Row(children: [
                Expanded(child: Text(title!, style: theme.textTheme.titleMedium)),
                ?trailing,
              ]),
            ),
          for (var i = 0; i < children.length; i++) ...[
            if (i > 0) const Divider(indent: 72),
            children[i],
          ],
          if (children.isNotEmpty) const SizedBox(height: 4),
        ],
      ),
    );
  }
}

/// A list row: leading badge, bold title, muted subtitle, trailing widgets.
class ListRow extends StatelessWidget {
  final Widget leading;
  final String title;
  final String? subtitle;
  final List<Widget> trailing;
  final VoidCallback? onTap;

  /// Under the subtitle (chips that are too long for the right side).
  final Widget? footer;
  const ListRow({
    super.key,
    required this.leading,
    required this.title,
    this.subtitle,
    this.trailing = const [],
    this.onTap,
    this.footer,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 10, 8, 10),
        child: Row(
          children: [
            leading,
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: theme.textTheme.titleSmall, maxLines: 2, overflow: TextOverflow.ellipsis),
                  if (subtitle != null && subtitle!.isNotEmpty) ...[
                    const SizedBox(height: 2),
                    Text(
                      subtitle!,
                      style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                  if (footer != null) ...[const SizedBox(height: 6), footer!],
                ],
              ),
            ),
            for (final t in trailing) ...[const SizedBox(width: 8), t],
          ],
        ),
      ),
    );
  }
}

/// A notice inside the page (a warning, a note), tinted by [tone].
class NoticeBanner extends StatelessWidget {
  final String text;
  final IconData icon;
  final StatusTone tone;
  const NoticeBanner(this.text, {super.key, this.icon = Icons.info_outline, this.tone = StatusTone.warn});

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final (bg, fg) = switch (tone) {
      StatusTone.bad => (colors.errorContainer, colors.onErrorContainer),
      StatusTone.good => (colors.tertiary.withValues(alpha: 0.12), colors.onSurface),
      StatusTone.warn => (colors.secondaryContainer, colors.onSecondaryContainer),
      StatusTone.neutral => (colors.surfaceContainerHigh, colors.onSurface),
    };
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(14)),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Icon(icon, size: 20, color: fg),
        const SizedBox(width: 10),
        Expanded(child: Text(text, style: TextStyle(color: fg))),
      ]),
    );
  }
}

/// Which Phil-IRI values a list shows ("Values: carried …" / "Values: actual …",
/// from `philIriValuesLabel` / `nlaValuesLabel`), shown above the list.
class ValuesNote extends StatelessWidget {
  final String label;
  const ValuesNote(this.label, {super.key});

  @override
  Widget build(BuildContext context) => NoticeBanner(label, icon: Icons.swap_vert, tone: StatusTone.neutral);
}

/// [child] with a [ValuesNote] above it.
Widget withValuesNote(String label, Widget child) => Column(
  crossAxisAlignment: CrossAxisAlignment.stretch,
  children: [ValuesNote(label), const SizedBox(height: 12), child],
);

/// At least this wide: the main action sits in the app bar, not a floating button.
const wideActionWidth = 600.0;

/// Whether the screen is wide enough for the main action in the app bar.
bool isWideScreen(BuildContext context) => MediaQuery.sizeOf(context).width >= wideActionWidth;

/// The main action as an app-bar button (wide screens); pair with [mainActionFab].
/// A null [onPressed] disables it; [busy] shows a spinner in place of the icon.
Widget mainActionButton({required VoidCallback? onPressed, required IconData icon, required String label, bool busy = false}) =>
    Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8),
      child: FilledButton.icon(
        onPressed: busy ? null : onPressed,
        icon: busy ? const _ActionSpinner() : Icon(icon),
        label: Text(label),
        style: FilledButton.styleFrom(minimumSize: const Size(0, 40)),
      ),
    );

/// The main action as a floating button (phones), greyed out when disabled.
Widget mainActionFab({required VoidCallback? onPressed, required IconData icon, required String label, bool busy = false}) =>
    Builder(builder: (context) {
      final colors = Theme.of(context).colorScheme;
      final enabled = onPressed != null && !busy;
      return FloatingActionButton.extended(
        onPressed: enabled ? onPressed : null,
        backgroundColor: enabled ? null : colors.surfaceContainerHighest,
        foregroundColor: enabled ? null : colors.onSurfaceVariant,
        icon: busy ? const _ActionSpinner() : Icon(icon),
        label: Text(label),
      );
    });

class _ActionSpinner extends StatelessWidget {
  const _ActionSpinner();

  @override
  Widget build(BuildContext context) =>
      const SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2));
}

/// The first letter of [s], upper case, or "?".
String initialOf(String s) => s.trim().isEmpty ? '?' : s.trim()[0].toUpperCase();

/// A badge with a letter or a short number instead of an icon.
class LetterBadge extends StatelessWidget {
  final String text;
  final double size;
  final Color? background;
  final Color? foreground;
  const LetterBadge(this.text, {super.key, this.size = 40, this.background, this.foreground});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: background ?? colors.primaryContainer,
        borderRadius: BorderRadius.circular(size * 0.3),
      ),
      child: Text(
        text,
        style: theme.textTheme.titleMedium?.copyWith(
          color: foreground ?? colors.onPrimaryContainer,
          fontSize: size * 0.42,
          fontWeight: FontWeight.w800,
        ),
      ),
    );
  }
}

/// Branded status feedback while a screen loads.
class LoadingNote extends StatelessWidget {
  final String? label;
  const LoadingNote({super.key, this.label});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Semantics(
          liveRegion: true,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox.square(
                dimension: 42,
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    const Positioned.fill(child: CircularProgressIndicator(strokeWidth: 2.5)),
                    Icon(Icons.auto_stories_outlined, size: 18, color: colors.primary),
                  ],
                ),
              ),
              const SizedBox(height: 8),
              Text(label ?? 'Loading…', textAlign: TextAlign.center,
                style: theme.textTheme.bodyMedium?.copyWith(color: colors.onSurfaceVariant)),
            ],
          ),
        ),
      ),
    );
  }
}

/// Centered text for an empty list.
class EmptyNote extends StatelessWidget {
  final String text;
  final IconData icon;
  const EmptyNote(this.text, {super.key, this.icon = Icons.inbox_outlined});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 72,
              height: 72,
              decoration: BoxDecoration(color: colors.surfaceContainerHigh, shape: BoxShape.circle),
              child: Icon(icon, size: 34, color: colors.onSurfaceVariant),
            ),
            const SizedBox(height: 16),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 360),
              child: Text(
                text,
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyMedium?.copyWith(color: colors.onSurfaceVariant),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A scrolling page body with a readable width and padding.
class PageBody extends StatelessWidget {
  final List<Widget> children;
  final double maxWidth;
  const PageBody({super.key, required this.children, this.maxWidth = 960});

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
      children: [
        Center(
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: maxWidth),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: _spaced(children)),
          ),
        ),
      ],
    );
  }

  static List<Widget> _spaced(List<Widget> c) => [
    for (var i = 0; i < c.length; i++) ...[if (i > 0) const SizedBox(height: 12), c[i]],
  ];
}

/// Where exported files go: the app documents folder, then BASA/exports (created on first use).
Future<String> exportFolder() async {
  final docs = await getApplicationDocumentsDirectory();
  final dir = Directory('${docs.path}${Platform.pathSeparator}BASA${Platform.pathSeparator}exports');
  await dir.create(recursive: true);
  return dir.path;
}

/// A path for a new export named [fileName] in [exportFolder].
Future<String> exportPath(String fileName) async =>
    '${await exportFolder()}${Platform.pathSeparator}${fileName.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_')}';

/// Saves [text] as [fileName] in the export folder; returns the full path.
Future<String> saveTextExport(String fileName, String text) async {
  final path = await exportPath(fileName);
  await File(path).writeAsString(text);
  return path;
}

/// Saves binary [bytes] (such as an `.xlsx` workbook) as [fileName] in the export folder; returns the full path.
Future<String> saveBytesExport(String fileName, List<int> bytes) async {
  final path = await exportPath(fileName);
  await File(path).writeAsBytes(bytes);
  return path;
}

/// Says where a file was saved, the path selectable.
Future<void> showSaved(BuildContext context, String path) =>
    showTextDialog(context, title: 'Saved', text: 'The file was saved to:\n$path');

/// A text field for a file on this device (desktop admin tasks take a path).
class FilePathField extends StatelessWidget {
  final TextEditingController controller;
  final String label;
  final String? hint;
  const FilePathField({super.key, required this.controller, required this.label, this.hint});

  @override
  Widget build(BuildContext context) => TextField(
    controller: controller,
    decoration: InputDecoration(
      labelText: label,
      hintText: hint ?? r'e.g. C:\Users\me\Downloads\file.xlsx',
      prefixIcon: const Icon(Icons.insert_drive_file_outlined),
    ),
  );
}

/// Today as yyyy-mm-dd.
String isoDate(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

/// Asks for a date; returns it as yyyy-mm-dd, or null.
Future<String?> pickDate(BuildContext context, {String? initial}) async {
  final now = DateTime.now();
  final d = await showDatePicker(
    context: context,
    initialDate: DateTime.tryParse(initial ?? '') ?? now,
    firstDate: DateTime(now.year - 5),
    lastDate: DateTime(now.year + 2),
  );
  return d == null ? null : isoDate(d);
}

// ---- Electric Calm Date Range Dialog ----

/// Outcome of [showBasaDateRangeDialog]: either a chosen [range] (`action == 'save'`)
/// or a custom secondary action key (such as `'skip'` or `'clear'`).
class BasaDateRangeResult {
  final String action;
  final DateTimeRange? range;

  const BasaDateRangeResult.save(DateTimeRange this.range) : action = 'save';
  const BasaDateRangeResult.custom(this.action) : range = null;
}

/// Secondary action button shown on the bottom-left of [showBasaDateRangeDialog].
class BasaDateDialogAction {
  final String key;
  final String label;
  final IconData icon;
  final bool destructive;

  const BasaDateDialogAction({
    required this.key,
    required this.label,
    required this.icon,
    this.destructive = false,
  });
}

const List<String> _shortMonths = [
  'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
  'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
];

const List<String> _fullMonths = [
  'January', 'February', 'March', 'April', 'May', 'June',
  'July', 'August', 'September', 'October', 'November', 'December',
];

/// Formats a `YYYY-MM-DD` date string as `Nov 2, 2026`.
String formatHumanDate(String iso) {
  final d = DateTime.tryParse(iso);
  if (d == null) return iso;
  return '${_shortMonths[d.month - 1]} ${d.day}, ${d.year}';
}

/// Formats two `YYYY-MM-DD` strings as `Nov 2 – Dec 11, 2026` (or `Jul 6, 2026 – Mar 15, 2027`).
String formatHumanDateRange(String? opensOn, String? closesOn) {
  if (opensOn == null || closesOn == null) return 'Not scheduled';
  final a = DateTime.tryParse(opensOn);
  final b = DateTime.tryParse(closesOn);
  if (a == null || b == null) return '$opensOn to $closesOn';
  if (a.year == b.year) {
    if (a.month == b.month) {
      return '${_shortMonths[a.month - 1]} ${a.day}–${b.day}, ${a.year}';
    }
    return '${_shortMonths[a.month - 1]} ${a.day} – ${_shortMonths[b.month - 1]} ${b.day}, ${a.year}';
  }
  return '${_shortMonths[a.month - 1]} ${a.day}, ${a.year} – ${_shortMonths[b.month - 1]} ${b.day}, ${b.year}';
}

/// Shows a centered, modern "Electric Calm" Date Range Dialog with a 2-month
/// side-by-side grid on desktop (1-month on phone), start/end summary boxes,
/// quick duration presets (`+2 weeks`, `+4 weeks`, `+6 weeks`, `+8 weeks`),
/// and optional secondary actions (e.g., `Skip round`, `Use region default`).
Future<BasaDateRangeResult?> showBasaDateRangeDialog(
  BuildContext context, {
  required String title,
  String? subtitle,
  DateTimeRange? initialDateRange,
  DateTime? firstDate,
  DateTime? lastDate,
  String saveLabel = 'Save dates',
  List<BasaDateDialogAction> extraActions = const [],
}) {
  final now = DateTime.now();
  return showDialog<BasaDateRangeResult>(
    context: context,
    builder: (context) => _BasaDateRangeDialog(
      title: title,
      subtitle: subtitle,
      initialDateRange: initialDateRange,
      firstDate: firstDate ?? DateTime(now.year - 3, 1, 1),
      lastDate: lastDate ?? DateTime(now.year + 3, 12, 31),
      saveLabel: saveLabel,
      extraActions: extraActions,
    ),
  );
}

class _BasaDateRangeDialog extends StatefulWidget {
  final String title;
  final String? subtitle;
  final DateTimeRange? initialDateRange;
  final DateTime firstDate;
  final DateTime lastDate;
  final String saveLabel;
  final List<BasaDateDialogAction> extraActions;

  const _BasaDateRangeDialog({
    required this.title,
    this.subtitle,
    this.initialDateRange,
    required this.firstDate,
    required this.lastDate,
    required this.saveLabel,
    required this.extraActions,
  });

  @override
  State<_BasaDateRangeDialog> createState() => _BasaDateRangeDialogState();
}

class _BasaDateRangeDialogState extends State<_BasaDateRangeDialog> {
  DateTime? _start;
  DateTime? _end;
  late DateTime _visibleMonth;

  static DateTime _dayOnly(DateTime d) => DateTime(d.year, d.month, d.day);

  @override
  void initState() {
    super.initState();
    final init = widget.initialDateRange;
    if (init != null) {
      _start = _dayOnly(init.start);
      _end = _dayOnly(init.end);
      _visibleMonth = DateTime(_start!.year, _start!.month);
    } else {
      final now = DateTime.now();
      _start = _dayOnly(now);
      _end = _dayOnly(now.add(const Duration(days: 39)));
      _visibleMonth = DateTime(now.year, now.month);
    }
  }

  void _onDayTapped(DateTime day) {
    final d = _dayOnly(day);
    setState(() {
      if (_start == null || (_start != null && _end != null)) {
        _start = d;
        _end = null;
      } else if (d.isBefore(_start!)) {
        _end = _start;
        _start = d;
      } else {
        _end = d;
      }
    });
  }

  void _applyPresetWeeks(int weeks) {
    final base = _start ?? _dayOnly(DateTime.now());
    setState(() {
      _start = base;
      _end = _dayOnly(base.add(Duration(days: weeks * 7 - 1)));
    });
  }

  void _shiftMonth(int delta) {
    setState(() {
      _visibleMonth = DateTime(_visibleMonth.year, _visibleMonth.month + delta);
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final screenW = MediaQuery.sizeOf(context).width;
    final twoMonths = screenW >= 680;
    final secondMonth = DateTime(_visibleMonth.year, _visibleMonth.month + 1);
    final canSave = _start != null && _end != null && !_end!.isBefore(_start!);
    final durationDays = canSave ? _end!.difference(_start!).inDays + 1 : null;
    final durationWeeks = durationDays == null ? null : (durationDays / 7).round();

    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      backgroundColor: colors.surfaceContainerLowest,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: twoMonths ? 690 : 400),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(22, 18, 22, 18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Header
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 38,
                    height: 38,
                    decoration: BoxDecoration(
                      color: colors.primaryContainer,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Icon(Icons.date_range_rounded, size: 20, color: colors.onPrimaryContainer),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          widget.title,
                          style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800),
                        ),
                        if (widget.subtitle != null) ...[
                          const SizedBox(height: 2),
                          Text(
                            widget.subtitle!,
                            style: theme.textTheme.bodySmall?.copyWith(color: colors.onSurfaceVariant),
                          ),
                        ],
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'Close',
                    visualDensity: VisualDensity.compact,
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close_rounded, size: 20),
                  ),
                ],
              ),
              const SizedBox(height: 14),

              // Summary Boxes (Opens On / Closes On / Duration)
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: colors.surfaceContainerLow,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: colors.outlineVariant.withValues(alpha: 0.7)),
                ),
                child: Wrap(
                  spacing: 16,
                  runSpacing: 10,
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    _DateSummaryField(
                      label: 'OPENS ON',
                      value: _start == null ? 'Pick start date' : formatHumanDate(isoDate(_start!)),
                      active: _start != null,
                      icon: Icons.play_circle_outline_rounded,
                    ),
                    Icon(Icons.arrow_forward_rounded, size: 16, color: colors.onSurfaceVariant),
                    _DateSummaryField(
                      label: 'CLOSES ON',
                      value: _end == null ? 'Pick end date' : formatHumanDate(isoDate(_end!)),
                      active: _end != null,
                      icon: Icons.flag_outlined,
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                      decoration: BoxDecoration(
                        color: canSave ? colors.primary.withValues(alpha: 0.12) : colors.surfaceContainerHighest,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        durationDays == null
                            ? 'Select end date'
                            : '$durationDays ${durationDays == 1 ? 'day' : 'days'}'
                                  '${durationWeeks != null && durationWeeks > 0 ? ' (~$durationWeeks wks)' : ''}',
                        style: theme.textTheme.labelMedium?.copyWith(
                          color: canSave ? colors.primary : colors.onSurfaceVariant,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 10),

              // Quick Duration Presets
              Wrap(
                spacing: 6,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(
                    'Quick window:',
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: colors.onSurfaceVariant,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  for (final w in const [2, 4, 6, 8])
                    ActionChip(
                      label: Text('+$w weeks'),
                      visualDensity: VisualDensity.compact,
                      onPressed: () => _applyPresetWeeks(w),
                    ),
                ],
              ),
              const SizedBox(height: 12),

              // Month navigation bar
              Row(
                children: [
                  IconButton.outlined(
                    tooltip: 'Previous month',
                    visualDensity: VisualDensity.compact,
                    onPressed: () => _shiftMonth(-1),
                    icon: const Icon(Icons.chevron_left_rounded, size: 18),
                  ),
                  Expanded(
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            '${_fullMonths[_visibleMonth.month - 1]} ${_visibleMonth.year}',
                            textAlign: TextAlign.center,
                            style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w800),
                          ),
                        ),
                        if (twoMonths)
                          Expanded(
                            child: Text(
                              '${_fullMonths[secondMonth.month - 1]} ${secondMonth.year}',
                              textAlign: TextAlign.center,
                              style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w800),
                            ),
                          ),
                      ],
                    ),
                  ),
                  IconButton.outlined(
                    tooltip: 'Next month',
                    visualDensity: VisualDensity.compact,
                    onPressed: () => _shiftMonth(1),
                    icon: const Icon(Icons.chevron_right_rounded, size: 18),
                  ),
                ],
              ),
              const SizedBox(height: 8),

              // Calendar Grid(s)
              if (twoMonths)
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: _MonthRangeGrid(
                        month: _visibleMonth,
                        start: _start,
                        end: _end,
                        firstDate: widget.firstDate,
                        lastDate: widget.lastDate,
                        onDayTapped: _onDayTapped,
                      ),
                    ),
                    const SizedBox(width: 18),
                    Expanded(
                      child: _MonthRangeGrid(
                        month: secondMonth,
                        start: _start,
                        end: _end,
                        firstDate: widget.firstDate,
                        lastDate: widget.lastDate,
                        onDayTapped: _onDayTapped,
                      ),
                    ),
                  ],
                )
              else
                _MonthRangeGrid(
                  month: _visibleMonth,
                  start: _start,
                  end: _end,
                  firstDate: widget.firstDate,
                  lastDate: widget.lastDate,
                  onDayTapped: _onDayTapped,
                ),

              const SizedBox(height: 16),
              Divider(height: 1, color: colors.outlineVariant.withValues(alpha: 0.65)),
              const SizedBox(height: 14),

              // Footer actions
              Wrap(
                spacing: 8,
                runSpacing: 8,
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      for (final act in widget.extraActions)
                        OutlinedButton.icon(
                          onPressed: () => Navigator.of(context).pop(BasaDateRangeResult.custom(act.key)),
                          icon: Icon(act.icon, size: 16),
                          label: Text(act.label),
                          style: act.destructive
                              ? OutlinedButton.styleFrom(
                                  foregroundColor: colors.error,
                                  side: BorderSide(color: colors.error.withValues(alpha: 0.5)),
                                  visualDensity: VisualDensity.compact,
                                )
                              : OutlinedButton.styleFrom(visualDensity: VisualDensity.compact),
                        ),
                    ],
                  ),
                  Wrap(
                    spacing: 8,
                    children: [
                      TextButton(
                        onPressed: () => Navigator.of(context).pop(),
                        child: const Text('Cancel'),
                      ),
                      FilledButton.icon(
                        onPressed: canSave
                            ? () => Navigator.of(context).pop(
                                  BasaDateRangeResult.save(DateTimeRange(start: _start!, end: _end!)),
                                )
                            : null,
                        icon: const Icon(Icons.check_rounded, size: 18),
                        label: Text(widget.saveLabel),
                      ),
                    ],
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DateSummaryField extends StatelessWidget {
  final String label;
  final String value;
  final bool active;
  final IconData icon;

  const _DateSummaryField({
    required this.label,
    required this.value,
    required this.active,
    required this.icon,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 18, color: active ? colors.primary : colors.onSurfaceVariant),
        const SizedBox(width: 8),
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              label,
              style: theme.textTheme.labelSmall?.copyWith(
                color: colors.onSurfaceVariant,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.6,
              ),
            ),
            Text(
              value,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: active ? colors.onSurface : colors.onSurfaceVariant,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _MonthRangeGrid extends StatelessWidget {
  final DateTime month;
  final DateTime? start;
  final DateTime? end;
  final DateTime firstDate;
  final DateTime lastDate;
  final ValueChanged<DateTime> onDayTapped;

  const _MonthRangeGrid({
    required this.month,
    required this.start,
    required this.end,
    required this.firstDate,
    required this.lastDate,
    required this.onDayTapped,
  });

  static const _weekdays = ['Su', 'Mo', 'Tu', 'We', 'Th', 'Fr', 'Sa'];

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final firstOfMonth = DateTime(month.year, month.month, 1);
    final daysInMonth = DateTime(month.year, month.month + 1, 0).day;
    final leadingBlanks = firstOfMonth.weekday % 7; // Sunday = 0
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);

    final cells = <Widget>[];
    for (var i = 0; i < leadingBlanks; i++) {
      cells.add(const SizedBox(height: 36));
    }

    for (var d = 1; d <= daysInMonth; d++) {
      final date = DateTime(month.year, month.month, d);
      final disabled = date.isBefore(firstDate) || date.isAfter(lastDate);
      final isStart = start != null && date == start;
      final isEnd = end != null && date == end;
      final isEndpoint = isStart || isEnd;
      final inBetween = start != null && end != null && date.isAfter(start!) && date.isBefore(end!);
      final isToday = date == today;

      final rangeFill = colors.primary.withValues(alpha: 0.16);
      BorderRadius? trackRadius;
      if (isStart && isEnd) {
        trackRadius = BorderRadius.circular(18);
      } else if (isStart && end != null) {
        trackRadius = const BorderRadius.horizontal(left: Radius.circular(18));
      } else if (isEnd && start != null) {
        trackRadius = const BorderRadius.horizontal(right: Radius.circular(18));
      }

      cells.add(
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: disabled ? null : () => onDayTapped(date),
          child: Container(
            height: 36,
            margin: const EdgeInsets.symmetric(vertical: 2),
            decoration: BoxDecoration(
              color: (inBetween || (isEndpoint && start != null && end != null && start != end))
                  ? rangeFill
                  : null,
              borderRadius: trackRadius,
            ),
            alignment: Alignment.center,
            child: Container(
              width: 34,
              height: 34,
              decoration: BoxDecoration(
                color: isEndpoint ? colors.primary : null,
                shape: BoxShape.circle,
                border: isToday && !isEndpoint
                    ? Border.all(color: colors.primary, width: 1.5)
                    : null,
              ),
              alignment: Alignment.center,
              child: Text(
                '$d',
                style: theme.textTheme.labelMedium?.copyWith(
                  color: disabled
                      ? colors.onSurfaceVariant.withValues(alpha: 0.35)
                      : isEndpoint
                      ? colors.onPrimary
                      : inBetween
                      ? colors.primary
                      : colors.onSurface,
                  fontWeight: (isEndpoint || inBetween || isToday) ? FontWeight.w800 : FontWeight.w500,
                ),
              ),
            ),
          ),
        ),
      );
    }

    while (cells.length % 7 != 0) {
      cells.add(const SizedBox(height: 36));
    }

    final rows = <Widget>[
      Row(
        children: [
          for (final w in _weekdays)
            Expanded(
              child: Center(
                child: Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: Text(
                    w,
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: colors.onSurfaceVariant,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    ];

    for (var r = 0; r < cells.length; r += 7) {
      rows.add(
        Row(
          children: [
            for (var c = 0; c < 7; c++) Expanded(child: cells[r + c]),
          ],
        ),
      );
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: rows,
    );
  }
}

// ---- Unified Horizontal Split Summary & Distribution Card ----

/// One secondary metric pair shown below the hero ratio on the left side of
/// [BasaDistributionSummaryCard] (e.g. `42 Total Learners`).
class BasaDistributionStat {
  final String value;
  final String label;
  final Color? color;

  const BasaDistributionStat({
    required this.value,
    required this.label,
    this.color,
  });
}

/// One proportional slice + legend chip on the right side of
/// [BasaDistributionSummaryCard] (e.g. `● 15 Independent (36%)`).
class BasaDistributionSegment {
  final String label;
  final int count;
  final Color color;
  final Color? barColor;
  final Color? emphasisColor;
  final bool selected;
  final VoidCallback? onTap;
  final bool showZero;

  const BasaDistributionSegment({
    required this.label,
    required this.count,
    required this.color,
    this.barColor,
    this.emphasisColor,
    this.selected = false,
    this.onTap,
    this.showZero = true,
  });
}

/// Shared horizontal split summary & distribution dashboard strip used across
/// CRLA, Phil-IRI, GST, Learner Results, and ARAL screens for consistent
/// visual hierarchy in both light and dark modes.
class BasaDistributionSummaryCard extends StatelessWidget {
  final String heroValue;
  final String badgeLabel;
  final StatusTone badgeTone;
  final IconData? badgeIcon;
  final List<BasaDistributionStat> stats;
  final String? footnote;
  final String distributionTitle;
  final String? calloutText;
  final Color? calloutColor;
  final int totalCount;
  final List<BasaDistributionSegment> segments;
  final double leftWidth;

  const BasaDistributionSummaryCard({
    super.key,
    required this.heroValue,
    required this.badgeLabel,
    this.badgeTone = StatusTone.neutral,
    this.badgeIcon,
    this.stats = const [],
    this.footnote,
    required this.distributionTitle,
    this.calloutText,
    this.calloutColor,
    required this.totalCount,
    required this.segments,
    this.leftWidth = 290,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    int shareOf(int n) => totalCount == 0 ? 0 : ((n / totalCount) * 100).round();

    Widget buildLegendChip(BasaDistributionSegment seg) {
      final inner = Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 8,
              height: 8,
              decoration: BoxDecoration(color: seg.color, shape: BoxShape.circle),
            ),
            const SizedBox(width: 6),
            Text(
              '${seg.count}',
              style: theme.textTheme.labelLarge?.copyWith(
                fontWeight: FontWeight.w800,
                color: seg.emphasisColor ?? colors.onSurface,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
            const SizedBox(width: 4),
            Text(
              seg.label,
              style: theme.textTheme.labelMedium?.copyWith(
                color: colors.onSurfaceVariant,
                fontWeight: FontWeight.w600,
              ),
            ),
            if (totalCount > 0) ...[
              const SizedBox(width: 4),
              Text(
                '(${shareOf(seg.count)}%)',
                style: theme.textTheme.labelSmall?.copyWith(
                  color: colors.onSurfaceVariant.withValues(alpha: 0.8),
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ],
        ),
      );

      final decoration = BoxDecoration(
        color: seg.selected ? colors.primaryContainer.withValues(alpha: 0.5) : Colors.transparent,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: seg.selected ? colors.primary : Colors.transparent),
      );

      if (seg.onTap == null) {
        return Container(decoration: decoration, child: inner);
      }
      return InkWell(
        onTap: seg.onTap,
        borderRadius: BorderRadius.circular(8),
        child: Container(decoration: decoration, child: inner),
      );
    }

    final leftZone = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Wrap(
          spacing: 10,
          runSpacing: 6,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(
              heroValue,
              style: theme.textTheme.headlineMedium?.copyWith(
                fontWeight: FontWeight.w800,
                color: colors.onSurface,
                letterSpacing: -0.5,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
            StatusChip(
              badgeLabel,
              tone: badgeTone,
              icon: badgeIcon,
              shrink: true,
            ),
          ],
        ),
        if (stats.isNotEmpty) ...[
          const SizedBox(height: 8),
          Wrap(
            spacing: 18,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              for (final st in stats)
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      st.value,
                      style: theme.textTheme.labelLarge?.copyWith(
                        fontWeight: FontWeight.w800,
                        color: st.color ?? colors.onSurface,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                    const SizedBox(width: 5),
                    Text(
                      st.label,
                      style: theme.textTheme.labelSmall?.copyWith(color: colors.onSurfaceVariant),
                    ),
                  ],
                ),
            ],
          ),
        ],
        if (footnote != null && footnote!.trim().isNotEmpty) ...[
          const SizedBox(height: 3),
          Text(
            footnote!,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.labelSmall?.copyWith(color: colors.onSurfaceVariant),
          ),
        ],
      ],
    );

    final barSegments = [for (final s in segments) if (s.count > 0) s];
    final legendSegments = [for (final s in segments) if (s.count > 0 || s.showZero || s.selected) s];

    final rightZone = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 4,
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(
              distributionTitle.toUpperCase(),
              style: theme.textTheme.labelSmall?.copyWith(
                color: colors.onSurfaceVariant,
                fontWeight: FontWeight.w800,
                letterSpacing: 0.7,
              ),
            ),
            if (calloutText != null && calloutText!.trim().isNotEmpty)
              Text(
                calloutText!,
                style: theme.textTheme.labelSmall?.copyWith(
                  color: calloutColor ?? colors.error,
                  fontWeight: FontWeight.w700,
                ),
              ),
          ],
        ),
        const SizedBox(height: 10),
        ClipRRect(
          borderRadius: BorderRadius.circular(999),
          child: SizedBox(
            height: 12,
            child: totalCount == 0 || barSegments.isEmpty
                ? ColoredBox(color: colors.surfaceContainerHighest)
                : Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (final seg in barSegments)
                        Expanded(
                          flex: seg.count,
                          child: ColoredBox(color: seg.barColor ?? seg.color),
                        ),
                    ],
                  ),
          ),
        ),
        if (legendSegments.isNotEmpty) ...[
          const SizedBox(height: 10),
          Wrap(
            spacing: 10,
            runSpacing: 4,
            children: [
              for (final seg in legendSegments) buildLegendChip(seg),
            ],
          ),
        ],
      ],
    );

    return Material(
      color: colors.surfaceContainerLow,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(color: colors.outlineVariant.withValues(alpha: 0.75)),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
        child: LayoutBuilder(
          builder: (context, constraints) {
            if (constraints.maxWidth >= 780) {
              return Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  SizedBox(width: leftWidth, child: leftZone),
                  Container(
                    width: 1,
                    height: 68,
                    margin: const EdgeInsets.symmetric(horizontal: 20),
                    color: colors.outlineVariant.withValues(alpha: 0.6),
                  ),
                  Expanded(child: rightZone),
                ],
              );
            }
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                leftZone,
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  child: Divider(height: 1, color: colors.outlineVariant.withValues(alpha: 0.6)),
                ),
                rightZone,
              ],
            );
          },
        ),
      ),
    );
  }
}
