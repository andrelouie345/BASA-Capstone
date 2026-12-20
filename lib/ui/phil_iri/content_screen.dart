// lib/ui/phil_iri/content_screen.dart
// Phil-IRI content (docs/handoff/screens/phil-iri.md, Content):
// Editorial Reading Library & Curriculum Studio for collections, graded
// passages, rubrics, and comprehension question keys.
// Read in both builds; changing content is admin-only via [PhilIriContentEditor].
import 'package:flutter/material.dart';

import '../../core/models/phil_iri_collection.dart';
import '../../core/models/phil_iri_passage.dart';
import '../../core/models/phil_iri_question.dart';
import '../common/pickers.dart';
import '../common/screen_kit.dart';
import '../theme/basa_theme.dart';

/// The admin build's content changes. Each returns true when something changed.
abstract class PhilIriContentEditor {
  const PhilIriContentEditor();
  bool canEdit(BuildContext context);
  Future<bool> addCollection(BuildContext context);
  Future<bool> collectionAction(BuildContext context, PhilIriCollection c);
  Future<bool> addCriterion(BuildContext context, PhilIriCollection c);
  Future<bool> deleteCriterion(BuildContext context, PhilIriRubricCriterion criterion);
  Future<bool> addPassage(BuildContext context, PhilIriCollection c);
  Future<bool> passageAction(BuildContext context, PhilIriPassage p);
  Future<bool> addQuestion(BuildContext context, PhilIriPassage p);
  Future<bool> deleteQuestion(BuildContext context, PhilIriQuestion q);
}

enum _LibraryFilter {
  all('All'),
  active('Active'),
  inactive('Inactive'),
  prescribed('DepEd-prescribed');

  final String label;
  const _LibraryFilter(this.label);
}

class _CollectionSummary {
  final PhilIriCollection collection;
  final int passageCount;
  final int activePassageCount;
  final int criterionCount;
  final int? minGrade;
  final int? maxGrade;

  const _CollectionSummary({
    required this.collection,
    required this.passageCount,
    required this.activePassageCount,
    required this.criterionCount,
    required this.minGrade,
    required this.maxGrade,
  });

  String? get gradeSpanLabel {
    if (minGrade == null || maxGrade == null) return null;
    if (minGrade == maxGrade) return 'Grade $minGrade';
    return 'Grades $minGrade–$maxGrade';
  }
}

class _LibraryData {
  final List<_CollectionSummary> summaries;
  final Map<int, String> schools;

  const _LibraryData({required this.summaries, required this.schools});
}

class PhilIriContentScreen extends StatefulWidget {
  final PhilIriContentEditor? editor;
  const PhilIriContentScreen({super.key, this.editor});

  @override
  State<PhilIriContentScreen> createState() => _PhilIriContentScreenState();
}

class _PhilIriContentScreenState extends State<PhilIriContentScreen> {
  int _reload = 0;
  String _search = '';
  _LibraryFilter _filter = _LibraryFilter.all;
  final TextEditingController _searchController = TextEditingController();

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _after(Future<bool> change) async {
    if (await change && mounted) setState(() => _reload++);
  }

  bool _matchesFilter(_CollectionSummary s) => switch (_filter) {
        _LibraryFilter.all => true,
        _LibraryFilter.active => s.collection.isActive,
        _LibraryFilter.inactive => !s.collection.isActive,
        _LibraryFilter.prescribed => s.collection.isPrescribed,
      };

  @override
  Widget build(BuildContext context) {
    final editor = widget.editor;
    final canEdit = editor != null && editor.canEdit(context);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Passages and questions'),
        actions: [
          IconButton(
            tooltip: 'Refresh',
            icon: const Icon(Icons.refresh_rounded),
            onPressed: () => setState(() => _reload++),
          ),
        ],
      ),
      body: LoadView<_LibraryData>(
        where: 'PhilIriContent',
        reloadKey: _reload,
        loadingLabel: 'Loading reading library…',
        load: (vms) async {
          await vms.philIriContent.loadCollections();
          final collections = List.of(vms.philIriContent.collections);
          final schools = await schoolNameMap(vms);
          final summaries = await Future.wait([
            for (final c in collections)
              () async {
                final cid = c.id;
                List<PhilIriPassage> passages = const [];
                List<PhilIriRubricCriterion> criteria = const [];
                if (cid != null) {
                  try {
                    final results = await Future.wait([
                      vms.philIriContent.passages(cid),
                      vms.philIriContent.criteria(cid),
                    ]);
                    passages = results[0] as List<PhilIriPassage>;
                    criteria = results[1] as List<PhilIriRubricCriterion>;
                  } catch (_) {}
                }
                final levels = passages.map((p) => p.level).whereType<int>().toList()..sort();
                return _CollectionSummary(
                  collection: c,
                  passageCount: passages.length,
                  activePassageCount: passages.where((p) => p.isActive).length,
                  criterionCount: criteria.length,
                  minGrade: levels.isEmpty ? null : levels.first,
                  maxGrade: levels.isEmpty ? null : levels.last,
                );
              }(),
          ]);
          // Active collections first, then prescribed, then alphabetical.
          summaries.sort((a, b) {
            if (a.collection.isActive != b.collection.isActive) {
              return a.collection.isActive ? -1 : 1;
            }
            if (a.collection.isPrescribed != b.collection.isPrescribed) {
              return a.collection.isPrescribed ? -1 : 1;
            }
            return a.collection.name.toLowerCase().compareTo(b.collection.name.toLowerCase());
          });
          return _LibraryData(summaries: summaries, schools: schools);
        },
        builder: (context, data, _) {
          final theme = Theme.of(context);
          final colors = theme.colorScheme;
          final all = data.summaries;
          final activeCount = all.where((s) => s.collection.isActive).length;
          final prescribedCount = all.where((s) => s.collection.isPrescribed).length;
          final totalPassages = all.fold<int>(0, (n, s) => n + s.passageCount);

          final shown = [
            for (final s in all)
              if (_matchesFilter(s) &&
                  matchesSearch(_search, [
                    s.collection.name,
                    s.collection.description,
                    s.collection.schoolId == null ? 'Region-wide' : schoolNameOf(data.schools, s.collection.schoolId!),
                  ]))
                s,
          ];

          final counts = <_LibraryFilter, int>{
            _LibraryFilter.all: all.length,
            _LibraryFilter.active: activeCount,
            _LibraryFilter.inactive: all.length - activeCount,
            _LibraryFilter.prescribed: prescribedCount,
          };

          return PageBody(
            maxWidth: 1200,
            children: [
              // Borderless Editorial Header
              LayoutBuilder(
                builder: (context, constraints) {
                  final compact = constraints.maxWidth < 720;
                  final heading = Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'PHIL-IRI ENGLISH · READING LIBRARY',
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: colors.primary,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 0.8,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Passages and questions',
                        style: (compact ? theme.textTheme.headlineSmall : theme.textTheme.headlineMedium)?.copyWith(
                          fontWeight: FontWeight.w800,
                          letterSpacing: -0.4,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        all.isEmpty
                            ? 'Manage graded reading booklets, rubrics, and comprehension keys'
                            : '${all.length} ${all.length == 1 ? 'collection' : 'collections'} · '
                              '$activeCount active · '
                              '$totalPassages ${totalPassages == 1 ? 'passage' : 'passages'} on this device',
                        style: theme.textTheme.bodyMedium?.copyWith(color: colors.onSurfaceVariant),
                      ),
                    ],
                  );

                  final addBtn = canEdit
                      ? FilledButton.icon(
                          onPressed: () => _after(editor.addCollection(context)),
                          icon: const Icon(Icons.add_rounded, size: 19),
                          label: const Text('Add collection'),
                          style: FilledButton.styleFrom(
                            minimumSize: const Size(0, 42),
                            padding: const EdgeInsets.symmetric(horizontal: 16),
                          ),
                        )
                      : null;

                  if (compact) {
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        heading,
                        if (addBtn != null) ...[
                          const SizedBox(height: 12),
                          Align(alignment: Alignment.centerLeft, child: addBtn),
                        ],
                      ],
                    );
                  }
                  return Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Expanded(child: heading),
                      if (addBtn != null) ...[const SizedBox(width: 16), addBtn],
                    ],
                  );
                },
              ),

              if (all.isEmpty) ...[
                const SizedBox(height: 16),
                const EmptyNote(
                  'No collections on this device. Download the latest data first.',
                  icon: Icons.collections_bookmark_outlined,
                ),
              ] else ...[
                const SizedBox(height: 8),
                // Search & Filter Ribbon
                LayoutBuilder(
                  builder: (context, constraints) {
                    final narrow = constraints.maxWidth < 740;
                    final searchField = ConstrainedBox(
                      constraints: BoxConstraints(
                        minWidth: narrow ? constraints.maxWidth : 240,
                        maxWidth: narrow ? constraints.maxWidth : 340,
                      ),
                      child: TextField(
                        controller: _searchController,
                        onChanged: (v) => setState(() => _search = v),
                        decoration: InputDecoration(
                          isDense: true,
                          filled: true,
                          fillColor: colors.surfaceContainerLow,
                          contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
                          prefixIcon: const Icon(Icons.search_rounded, size: 18),
                          hintText: 'Search collections…',
                          suffixIcon: _search.isEmpty
                              ? null
                              : IconButton(
                                  tooltip: 'Clear search',
                                  icon: const Icon(Icons.close_rounded, size: 18),
                                  onPressed: () {
                                    _searchController.clear();
                                    setState(() => _search = '');
                                  },
                                ),
                        ),
                      ),
                    );

                    final chips = Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        for (final f in _LibraryFilter.values)
                          ChoiceChip(
                            label: Text('${f.label} (${counts[f] ?? 0})'),
                            selected: _filter == f,
                            selectedColor: colors.primaryContainer,
                            checkmarkColor: colors.onPrimaryContainer,
                            visualDensity: VisualDensity.compact,
                            onSelected: (_) => setState(() => _filter = f),
                          ),
                      ],
                    );

                    if (narrow) {
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [searchField, const SizedBox(height: 10), chips],
                      );
                    }
                    return Row(
                      children: [
                        searchField,
                        const SizedBox(width: 14),
                        Expanded(child: Align(alignment: Alignment.centerRight, child: chips)),
                      ],
                    );
                  },
                ),
                const SizedBox(height: 8),
                if (shown.isEmpty)
                  Material(
                    color: colors.surfaceContainerLow,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(BasaRadius.large),
                      side: BorderSide(color: colors.outlineVariant.withValues(alpha: 0.7)),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.all(28),
                      child: Column(
                        children: [
                          Icon(Icons.menu_book_outlined, size: 32, color: colors.onSurfaceVariant),
                          const SizedBox(height: 10),
                          Text('No collections match the current filters.', style: theme.textTheme.titleSmall),
                          const SizedBox(height: 10),
                          OutlinedButton.icon(
                            onPressed: () {
                              _searchController.clear();
                              setState(() {
                                _search = '';
                                _filter = _LibraryFilter.all;
                              });
                            },
                            icon: const Icon(Icons.restart_alt_rounded, size: 17),
                            label: const Text('Reset filters'),
                          ),
                        ],
                      ),
                    ),
                  )
                else
                  LayoutBuilder(
                    builder: (context, constraints) {
                      final cols = constraints.maxWidth >= 860 ? 2 : 1;
                      const gap = 14.0;
                      final cardWidth = (constraints.maxWidth - gap * (cols - 1)) / cols;
                      return Wrap(
                        spacing: gap,
                        runSpacing: gap,
                        children: [
                          for (final summary in shown)
                            SizedBox(
                              width: cardWidth,
                              child: _BookletCollectionCard(
                                summary: summary,
                                scopeLabel: summary.collection.schoolId == null
                                    ? 'Region-wide'
                                    : schoolNameOf(data.schools, summary.collection.schoolId!),
                                onOpen: () async {
                                  await Navigator.of(context).push(
                                    MaterialPageRoute(
                                      builder: (_) => _CollectionScreen(
                                        collection: summary.collection,
                                        scopeLabel: summary.collection.schoolId == null
                                            ? 'Region-wide'
                                            : schoolNameOf(data.schools, summary.collection.schoolId!),
                                        editor: canEdit ? editor : null,
                                      ),
                                    ),
                                  );
                                  if (mounted) setState(() => _reload++);
                                },
                                onManage: canEdit
                                    ? () async {
                                        if (await editor.collectionAction(context, summary.collection) ||
                                            mounted) {
                                          setState(() => _reload++);
                                        }
                                      }
                                    : null,
                              ),
                            ),
                        ],
                      );
                    },
                  ),
              ],
            ],
          );
        },
      ),
    );
  }
}

class _BookletCollectionCard extends StatefulWidget {
  final _CollectionSummary summary;
  final String scopeLabel;
  final VoidCallback onOpen;
  final VoidCallback? onManage;

  const _BookletCollectionCard({
    required this.summary,
    required this.scopeLabel,
    required this.onOpen,
    this.onManage,
  });

  @override
  State<_BookletCollectionCard> createState() => _BookletCollectionCardState();
}

class _BookletCollectionCardState extends State<_BookletCollectionCard> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final c = widget.summary.collection;
    final active = c.isActive;
    final spineColor = active ? colors.primary : colors.outlineVariant;

    final metaParts = <String>[
      '${widget.summary.passageCount} ${widget.summary.passageCount == 1 ? 'passage' : 'passages'}',
      if (widget.summary.gradeSpanLabel != null) widget.summary.gradeSpanLabel!,
      if (widget.summary.criterionCount > 0) '${widget.summary.criterionCount} rubric criteria',
    ];

    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: Material(
        color: colors.surfaceContainerLow,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(BasaRadius.large),
          side: BorderSide(
            color: _hovered
                ? colors.primary.withValues(alpha: 0.65)
                : active
                    ? colors.outlineVariant.withValues(alpha: 0.85)
                    : colors.outlineVariant.withValues(alpha: 0.55),
            width: _hovered ? 1.4 : 1,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: widget.onOpen,
          child: DecoratedBox(
            decoration: BoxDecoration(
              border: Border(left: BorderSide(color: spineColor, width: 5)),
            ),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(18, 16, 16, 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _MiniBookletCover(
                        title: c.name,
                        gradeSpan: widget.summary.gradeSpanLabel,
                        active: active,
                        prescribed: c.isPrescribed,
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Expanded(
                                  child: Text(
                                    c.name,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: theme.textTheme.titleMedium?.copyWith(
                                      fontWeight: FontWeight.w800,
                                      color: active ? colors.onSurface : colors.onSurfaceVariant,
                                    ),
                                  ),
                                ),
                                if (widget.onManage != null)
                                  IconButton(
                                    tooltip: 'Collection actions',
                                    visualDensity: VisualDensity.compact,
                                    onPressed: widget.onManage,
                                    icon: Icon(Icons.more_vert_rounded, size: 19, color: colors.onSurfaceVariant),
                                  ),
                              ],
                            ),
                            const SizedBox(height: 3),
                            Row(
                              children: [
                                Icon(
                                  c.schoolId == null ? Icons.public_rounded : Icons.school_outlined,
                                  size: 13,
                                  color: colors.onSurfaceVariant,
                                ),
                                const SizedBox(width: 5),
                                Expanded(
                                  child: Text(
                                    widget.scopeLabel,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: theme.textTheme.labelSmall?.copyWith(
                                      color: colors.onSurfaceVariant,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 8),
                            Text(
                              (c.description?.trim().isNotEmpty ?? false)
                                  ? c.description!.trim()
                                  : 'Graded English reading passages and comprehension material.',
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: colors.onSurfaceVariant,
                                height: 1.45,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      StatusChip(
                        active ? 'Active' : 'Inactive',
                        tone: active ? StatusTone.good : StatusTone.neutral,
                        icon: active ? Icons.check_circle_outline_rounded : Icons.pause_circle_outline_rounded,
                        shrink: true,
                      ),
                      if (c.isPrescribed)
                        const StatusChip(
                          'DepEd-prescribed',
                          tone: StatusTone.good,
                          icon: Icons.verified_outlined,
                          shrink: true,
                        ),
                      if (c.isGradeLeveled)
                        const StatusChip('Grade-leveled', tone: StatusTone.neutral, shrink: true),
                      if (c.hasComprehension)
                        const StatusChip('Comprehension', tone: StatusTone.neutral, shrink: true),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Divider(height: 1, color: colors.outlineVariant.withValues(alpha: 0.5)),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 10,
                    runSpacing: 6,
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        metaParts.join(' · '),
                        style: theme.textTheme.labelMedium?.copyWith(
                          color: colors.onSurfaceVariant,
                          fontWeight: FontWeight.w600,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            'Open booklet',
                            style: theme.textTheme.labelLarge?.copyWith(
                              color: colors.primary,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          const SizedBox(width: 4),
                          Icon(Icons.arrow_forward_rounded, size: 16, color: colors.primary),
                        ],
                      ),
                    ],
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

// ---- Level 2: Editorial Magazine Passage Anthology & Rubric Studio ----

enum _CollectionTab { passages, rubric }

enum _AnthologyView { magazine, catalogIndex }

class _GradeBucket {
  final String label;
  final Set<int> grades;

  const _GradeBucket(this.label, this.grades);
}

class _EditorialTopic {
  final String genre;
  final IconData icon;

  const _EditorialTopic(this.genre, this.icon);
}

const List<String> _editorialSerifFallback = ['Times New Roman', 'Noto Serif', 'serif'];

TextStyle _editorialSerif(TextStyle? base, {double? fontSize, FontWeight? fontWeight, Color? color, double? height}) =>
    (base ?? const TextStyle()).copyWith(
      fontFamily: 'Georgia',
      fontFamilyFallback: _editorialSerifFallback,
      fontSize: fontSize,
      fontWeight: fontWeight,
      color: color,
      height: height,
    );

/// Title-first lightweight genre & icon classifier (no invented backend columns).
/// Keeps water icons strictly for marine/water passages.
_EditorialTopic _editorialTopicFor(PhilIriPassage p) {
  final title = p.title.toLowerCase();
  final lead = p.body.length > 140 ? p.body.substring(0, 140).toLowerCase() : p.body.toLowerCase();

  bool titleHas(List<String> keys) => keys.any(title.contains);
  bool anyHas(List<String> keys) => keys.any((k) => title.contains(k) || lead.contains(k));

  if (titleHas(['coral', 'reef', 'ocean', 'sea', 'marine', 'whale', 'dolphin', 'river', 'lagoon', 'water'])) {
    return const _EditorialTopic('MARINE SCIENCE', Icons.water_rounded);
  }
  if (titleHas(['flying rocks', 'asteroid', 'planet', 'solar', 'space', 'galaxy', 'comet', 'orbit', 'mars'])) {
    return const _EditorialTopic('ASTRONOMY', Icons.public_rounded);
  }
  if (titleHas(['dream', 'sleep', 'night', 'moonlight', 'starlight'])) {
    return const _EditorialTopic('SCIENCE', Icons.nights_stay_outlined);
  }
  if (titleHas(['jeepney', 'bus', 'train', 'traffic'])) {
    return const _EditorialTopic('CULTURE', Icons.directions_bus_outlined);
  }
  if (titleHas(['filipino', 'tradition', 'fiesta', 'heritage', 'culture', 'bayani'])) {
    return const _EditorialTopic('CULTURE', Icons.festival_outlined);
  }
  if (titleHas(['ai', 'artificial intelligence', 'robot', 'tesla', 'computer', 'machine', 'tech'])) {
    return const _EditorialTopic('TECHNOLOGY', Icons.smart_toy_outlined);
  }
  if (titleHas(['social media', 'communication', 'internet', 'smartphone', 'online'])) {
    return const _EditorialTopic('MEDIA & SOCIETY', Icons.forum_outlined);
  }
  if (titleHas(['anansi', 'spider', 'legend', 'myth', 'fable', 'folktale', 'fairy', 'giant', 'magic'])) {
    return const _EditorialTopic('FOLKTALE', Icons.auto_awesome_outlined);
  }
  if (titleHas(['experiment', 'lab', 'invention', 'microscope'])) {
    return const _EditorialTopic('SCIENCE', Icons.science_outlined);
  }
  if (titleHas(['trading places', 'speech'])) {
    return const _EditorialTopic('HUMOR & LIFE', Icons.record_voice_over_outlined);
  }
  if (titleHas(['lizard', 'gecko', 'cat', 'dog', 'pet', 'bird', 'heron', 'duck', 'frog', 'butterfly', 'ant', 'turtle'])) {
    return const _EditorialTopic('ANIMAL STORY', Icons.pets_rounded);
  }
  if (titleHas(['good deed', 'kind', 'friend', 'family', 'mama', 'mother', 'father', 'help', 'gift'])) {
    return const _EditorialTopic('VALUES & LIFE', Icons.volunteer_activism_outlined);
  }
  if (titleHas(['hot day', 'sun', 'rain', 'storm', 'wind', 'summer', 'weather'])) {
    return const _EditorialTopic('EVERYDAY STORY', Icons.wb_sunny_outlined);
  }
  if (titleHas(['tree', 'leaf', 'garden', 'plant', 'flower', 'forest', 'farm', 'mango', 'seed'])) {
    return const _EditorialTopic('NATURE', Icons.eco_outlined);
  }
  if (titleHas(['school', 'education', 'university', 'professor', 'teacher', 'class'])) {
    return const _EditorialTopic('EDUCATION', Icons.school_outlined);
  }

  // Secondary fallback using opening lines (still keeping water strict).
  if (anyHas(['coral reef', 'underwater', 'ocean', 'marine'])) {
    return const _EditorialTopic('MARINE SCIENCE', Icons.water_rounded);
  }
  if (anyHas(['solar system', 'asteroid', 'planet', 'astronomy'])) {
    return const _EditorialTopic('ASTRONOMY', Icons.public_rounded);
  }
  if (anyHas(['artificial intelligence', 'robot', 'technology'])) {
    return const _EditorialTopic('TECHNOLOGY', Icons.smart_toy_outlined);
  }
  if (anyHas(['experiment', 'science', 'scientist'])) {
    return const _EditorialTopic('SCIENCE', Icons.science_outlined);
  }
  if (anyHas(['professor', 'university', 'classroom', 'student'])) {
    return const _EditorialTopic('SCHOOL LIFE', Icons.school_outlined);
  }
  if (anyHas(['lizard', 'gecko', 'cat', 'dog', 'bird', 'animal'])) {
    return const _EditorialTopic('ANIMAL STORY', Icons.pets_rounded);
  }
  if (anyHas(['garden', 'forest', 'plant', 'leaves', 'mango'])) {
    return const _EditorialTopic('NATURE', Icons.eco_outlined);
  }
  return const _EditorialTopic('SHORT STORY', Icons.menu_book_rounded);
}

/// Trims passage text cleanly at whole word boundaries so cards never clip mid-word.
String _wholeWordExcerpt(String raw, {required int maxChars}) {
  final normalized = raw.replaceAll(RegExp(r'\s+'), ' ').trim();
  if (normalized.isEmpty) return 'Open to read this passage and its comprehension questions.';
  if (normalized.length <= maxChars) return normalized;
  final slice = normalized.substring(0, maxChars);
  final cut = slice.lastIndexOf(' ');
  var trimmed = (cut > maxChars * 0.55 ? slice.substring(0, cut) : slice).trimRight();
  trimmed = trimmed.replaceAll(RegExp(r'[,;:\-\(\["“]+$'), '').trimRight();
  return '$trimmed…';
}

/// One strict color rule across the anthology:
/// Pretest -> primary, Posttest -> tertiary, other/MOSY -> neutral onSurfaceVariant.
Color _anthologyAccent(ColorScheme colors, String? testType) => switch (testType?.toLowerCase()) {
      'pre' => colors.primary,
      'post' => colors.tertiary,
      _ => colors.onSurfaceVariant,
    };

String _languageCode(String language) {
  final l = language.trim().toLowerCase();
  if (l.startsWith('eng')) return 'EN';
  if (l.startsWith('fil') || l.startsWith('tag')) return 'FIL';
  return l.length <= 3 ? l.toUpperCase() : l.substring(0, 2).toUpperCase();
}

class _CollectionScreen extends StatefulWidget {
  final PhilIriCollection collection;
  final String scopeLabel;
  final PhilIriContentEditor? editor;

  const _CollectionScreen({
    required this.collection,
    required this.scopeLabel,
    this.editor,
  });

  @override
  State<_CollectionScreen> createState() => _CollectionScreenState();
}

class _CollectionScreenState extends State<_CollectionScreen> {
  static const List<int> _pageSizes = [12, 24, 48];

  int _reload = 0;
  _CollectionTab _tab = _CollectionTab.passages;
  _AnthologyView _view = _AnthologyView.magazine;
  String _search = '';
  String? _gradeBucketLabel;
  String? _typeFilter;
  String? _setFilter;
  int _rowsPerPage = 12;
  int _page = 0;

  final TextEditingController _searchController = TextEditingController();

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _after(Future<bool> change) async {
    if (await change && mounted) setState(() => _reload++);
  }

  String _testTypeLabel(String code) => switch (code.toLowerCase()) {
        'pre' => 'Pretest',
        'mosy' => 'MOSY',
        'post' => 'Posttest',
        _ => code,
      };

  List<_GradeBucket> _buildGradeBuckets(List<int> grades) {
    if (grades.length <= 1) return const [];
    final low = grades.where((g) => g <= 7).toList();
    final high = grades.where((g) => g >= 8).toList();
    return [
      for (final g in low) _GradeBucket('G$g', {g}),
      if (high.length >= 2)
        _GradeBucket('G${high.first}–${high.last}', high.toSet())
      else
        for (final g in high) _GradeBucket('G$g', {g}),
    ];
  }

  String _mastheadSubtitle(PhilIriCollection c, List<int> grades, List<String> types, int totalCount) {
    final parts = <String>[];
    final yearMatch = RegExp(r'\b(20\d{2})\b').firstMatch(c.name);
    if (yearMatch != null) {
      parts.add('${yearMatch.group(1)} Set');
    } else {
      parts.add(c.name);
    }
    if (grades.isNotEmpty) {
      parts.add(grades.length == 1 ? 'Grade ${grades.first}' : 'Grades ${grades.first}–${grades.last}');
    }
    final typeNames = [
      if (types.contains('pre')) 'Pretest',
      if (types.contains('mosy')) 'MOSY',
      if (types.contains('post')) 'Posttest',
    ];
    if (typeNames.isNotEmpty) {
      parts.add('${typeNames.join(' & ')} Library');
    }
    parts.add('$totalCount ${totalCount == 1 ? 'passage' : 'passages'}');
    return parts.join(' · ');
  }

  Future<void> _openPassage(PhilIriPassage p) async {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => _PassageScreen(
          passage: p,
          collectionName: widget.collection.name,
          editor: widget.editor,
        ),
      ),
    );
    if (mounted) setState(() => _reload++);
  }

  Future<void> _showQuickPreview(PhilIriPassage p, int issueNumber) async {
    final width = MediaQuery.sizeOf(context).width;
    final topic = _editorialTopicFor(p);
    final typeLabel = p.testType == null ? null : _testTypeLabel(p.testType!);

    Widget content(BuildContext sheetContext) => _PassageQuickPreview(
          passage: p,
          issueNumber: issueNumber,
          topic: topic,
          testTypeLabel: typeLabel,
          collectionName: widget.collection.name,
          onOpenPassage: () {
            Navigator.of(sheetContext).pop();
            _openPassage(p);
          },
        );

    if (width >= 760) {
      await showGeneralDialog<void>(
        context: context,
        barrierDismissible: true,
        barrierLabel: 'Close passage preview',
        barrierColor: Colors.black54,
        transitionDuration: const Duration(milliseconds: 220),
        pageBuilder: (dialogContext, _, _) => Align(
          alignment: Alignment.centerRight,
          child: Material(
            color: Theme.of(dialogContext).colorScheme.surface,
            elevation: 12,
            child: SizedBox(
              width: 440,
              height: double.infinity,
              child: content(dialogContext),
            ),
          ),
        ),
        transitionBuilder: (_, animation, _, child) => SlideTransition(
          position: Tween<Offset>(begin: const Offset(1, 0), end: Offset.zero).animate(
            CurvedAnimation(parent: animation, curve: Curves.easeOutCubic),
          ),
          child: child,
        ),
      );
    } else {
      await showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        showDragHandle: true,
        builder: (sheetContext) => FractionallySizedBox(
          heightFactor: 0.84,
          child: content(sheetContext),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.collection;
    final editor = widget.editor;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Phil-IRI Passage Anthology'),
        actions: [
          IconButton(
            tooltip: 'Refresh',
            icon: const Icon(Icons.refresh_rounded),
            onPressed: () => setState(() => _reload++),
          ),
          if (editor != null)
            IconButton(
              tooltip: 'Collection actions',
              icon: const Icon(Icons.more_vert_rounded),
              onPressed: () async {
                final nav = Navigator.of(context);
                if (await editor.collectionAction(context, c)) {
                  nav.pop();
                } else if (mounted) {
                  setState(() => _reload++);
                }
              },
            ),
        ],
      ),
      body: LoadView<(List<PhilIriRubricCriterion>, List<PhilIriPassage>)>(
        where: 'PhilIriContent',
        reloadKey: _reload,
        loadingLabel: 'Loading passages…',
        load: (vms) async => (
          await vms.philIriContent.criteria(c.id!),
          await vms.philIriContent.passages(c.id!),
        ),
        builder: (context, data, _) {
          final (criteria, passages) = data;
          final theme = Theme.of(context);
          final colors = theme.colorScheme;

          final grades = passages.map((p) => p.level).whereType<int>().toSet().toList()..sort();
          final rawTypes = passages.map((p) => p.testType).whereType<String>().toSet();
          final orderedTypes = [
            if (rawTypes.contains('pre')) 'pre',
            if (rawTypes.contains('mosy')) 'mosy',
            if (rawTypes.contains('post')) 'post',
            for (final t in rawTypes)
              if (t != 'pre' && t != 'mosy' && t != 'post') t,
          ];
          final sets = passages.map((p) => p.setCode).whereType<String>().toSet().toList()..sort();

          final gradeBuckets = _buildGradeBuckets(grades);
          final activeBucket = _gradeBucketLabel == null
              ? null
              : gradeBuckets.where((b) => b.label == _gradeBucketLabel).firstOrNull;
          final activeType = (_typeFilter != null && orderedTypes.contains(_typeFilter)) ? _typeFilter : null;
          final activeSet = (_setFilter != null && sets.contains(_setFilter)) ? _setFilter : null;

          int testTypeRank(String? t) => switch (t?.toLowerCase()) {
                'pre' => 0,
                'mosy' => 1,
                'post' => 2,
                _ => 3,
              };

          final filtered = [
            for (final p in passages)
              if ((activeBucket == null || (p.level != null && activeBucket.grades.contains(p.level))) &&
                  (activeType == null || p.testType == activeType) &&
                  (activeSet == null || p.setCode == activeSet) &&
                  matchesSearch(_search, [
                    p.title,
                    _editorialTopicFor(p).genre,
                    if (p.level != null) 'Grade ${p.level}',
                    if (p.setCode != null) 'Set ${p.setCode}',
                    p.testType,
                    if (p.testType != null) _testTypeLabel(p.testType!),
                    p.body,
                  ]))
                p,
          ]..sort((a, b) {
              final gA = a.level ?? 999;
              final gB = b.level ?? 999;
              if (gA != gB) return gA.compareTo(gB);
              final tA = testTypeRank(a.testType);
              final tB = testTypeRank(b.testType);
              if (tA != tB) return tA.compareTo(tB);
              final sA = a.setCode ?? '';
              final sB = b.setCode ?? '';
              if (sA != sB) return sA.compareTo(sB);
              final nA = a.selectionNo ?? a.id ?? 999999;
              final nB = b.selectionNo ?? b.id ?? 999999;
              if (nA != nB) return nA.compareTo(nB);
              return a.title.toLowerCase().compareTo(b.title.toLowerCase());
            });

          final totalPages = filtered.isEmpty ? 1 : ((filtered.length - 1) ~/ _rowsPerPage) + 1;
          final safePage = _page.clamp(0, totalPages - 1);
          final startIndex = safePage * _rowsPerPage;
          final endIndex = (startIndex + _rowsPerPage).clamp(0, filtered.length);
          final pagePassages = filtered.isEmpty
              ? const <PhilIriPassage>[]
              : filtered.sublist(startIndex, endIndex);

          // Group current page's passages into Grade Issue Chapters (preserving issue numbering).
          final chapters = <({int? grade, List<({int issueNo, PhilIriPassage passage})> items})>[];
          final chapterMap = <int?, List<({int issueNo, PhilIriPassage passage})>>{};
          for (var i = 0; i < pagePassages.length; i++) {
            final p = pagePassages[i];
            chapterMap.putIfAbsent(p.level, () => []).add((issueNo: startIndex + i + 1, passage: p));
          }
          final sortedGradeKeys = chapterMap.keys.toList()
            ..sort((a, b) {
              if (a == null && b == null) return 0;
              if (a == null) return 1;
              if (b == null) return -1;
              return a.compareTo(b);
            });
          for (final g in sortedGradeKeys) {
            chapters.add((grade: g, items: chapterMap[g]!));
          }

          final hasActiveFilters = activeBucket != null ||
              activeType != null ||
              activeSet != null ||
              _search.isNotEmpty;

          void resetFilters() {
            _searchController.clear();
            setState(() {
              _search = '';
              _gradeBucketLabel = null;
              _typeFilter = null;
              _setFilter = null;
              _page = 0;
            });
          }

          return LayoutBuilder(
            builder: (context, viewport) {
              final compact = viewport.maxWidth < 860;
              final hPad = viewport.maxWidth >= 960 ? 24.0 : 16.0;

              Widget centered(Widget child) => Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 1180),
                      child: Padding(
                        padding: EdgeInsets.symmetric(horizontal: hPad),
                        child: child,
                      ),
                    ),
                  );

              final eyebrowParts = <String>[
                widget.scopeLabel.toUpperCase(),
                if (c.isPrescribed) 'DEPED-PRESCRIBED',
                c.name.toUpperCase(),
              ];

              final masthead = centered(
                Padding(
                  padding: const EdgeInsets.only(top: 18, bottom: 14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Wrap(
                        spacing: 12,
                        runSpacing: 12,
                        alignment: WrapAlignment.spaceBetween,
                        crossAxisAlignment: WrapCrossAlignment.end,
                        children: [
                          ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 740),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  eyebrowParts.join(' · '),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: theme.textTheme.labelSmall?.copyWith(
                                    color: colors.primary,
                                    fontWeight: FontWeight.w800,
                                    letterSpacing: 0.9,
                                  ),
                                ),
                                const SizedBox(height: 5),
                                Wrap(
                                  spacing: 10,
                                  runSpacing: 6,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  children: [
                                    Text(
                                      'Phil-IRI Passage Anthology',
                                      style: _editorialSerif(
                                        compact ? theme.textTheme.headlineSmall : theme.textTheme.headlineMedium,
                                        fontWeight: FontWeight.w700,
                                        height: 1.15,
                                        color: colors.onSurface,
                                      ),
                                    ),
                                    StatusChip(
                                      c.isActive ? 'Active' : 'Inactive',
                                      tone: c.isActive ? StatusTone.good : StatusTone.neutral,
                                      shrink: true,
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 5),
                                Text(
                                  _mastheadSubtitle(c, grades, orderedTypes, passages.length),
                                  style: theme.textTheme.bodyMedium?.copyWith(
                                    color: colors.onSurfaceVariant,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Wrap(
                            spacing: 10,
                            runSpacing: 8,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              SingleChildScrollView(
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
                                      _TabPill(
                                        icon: Icons.auto_stories_outlined,
                                        label: 'Passages (${passages.length})',
                                        active: _tab == _CollectionTab.passages,
                                        onTap: () => setState(() => _tab = _CollectionTab.passages),
                                      ),
                                      const SizedBox(width: 3),
                                      _TabPill(
                                        icon: Icons.rule_rounded,
                                        label: 'Rubric (${criteria.length})',
                                        active: _tab == _CollectionTab.rubric,
                                        onTap: () => setState(() => _tab = _CollectionTab.rubric),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                              if (editor != null)
                                FilledButton.icon(
                                  onPressed: () => _after(
                                    _tab == _CollectionTab.passages
                                        ? editor.addPassage(context, c)
                                        : editor.addCriterion(context, c),
                                  ),
                                  icon: const Icon(Icons.add_rounded, size: 18),
                                  label: Text(_tab == _CollectionTab.passages ? 'Add passage' : 'Add criterion'),
                                  style: FilledButton.styleFrom(
                                    minimumSize: const Size(0, 42),
                                    padding: const EdgeInsets.symmetric(horizontal: 15),
                                  ),
                                ),
                            ],
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              );

              // Sticky Editorial Filter Bar (shown on Passages tab when passages exist).
              final showStickyBar = _tab == _CollectionTab.passages && passages.isNotEmpty;
              final stickyHeight = compact ? 156.0 : 114.0;

              Widget buildSearchField({double? maxWidth}) => ConstrainedBox(
                    constraints: BoxConstraints(maxWidth: maxWidth ?? double.infinity),
                    child: SizedBox(
                      height: 38,
                      child: TextField(
                        controller: _searchController,
                        onChanged: (v) => setState(() {
                          _search = v;
                          _page = 0;
                        }),
                        style: theme.textTheme.bodySmall?.copyWith(fontSize: 13.5),
                        decoration: InputDecoration(
                          isDense: true,
                          filled: true,
                          fillColor: colors.surfaceContainerLow,
                          contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                          prefixIcon: const Icon(Icons.search_rounded, size: 17),
                          prefixIconConstraints: const BoxConstraints(minWidth: 36, minHeight: 36),
                          hintText: 'Search title, genre, or excerpt…',
                          suffixIcon: _search.isEmpty
                              ? null
                              : IconButton(
                                  tooltip: 'Clear search',
                                  padding: EdgeInsets.zero,
                                  constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                                  icon: const Icon(Icons.close_rounded, size: 16),
                                  onPressed: () {
                                    _searchController.clear();
                                    setState(() {
                                      _search = '';
                                      _page = 0;
                                    });
                                  },
                                ),
                        ),
                      ),
                    ),
                  );

              Widget buildGradeJumpStrip() => SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        _EditorialJumpPill(
                          label: 'All',
                          active: activeBucket == null,
                          onTap: () => setState(() {
                            _gradeBucketLabel = null;
                            _page = 0;
                          }),
                        ),
                        for (final b in gradeBuckets) ...[
                          const SizedBox(width: 6),
                          _EditorialJumpPill(
                            label: b.label,
                            active: activeBucket?.label == b.label,
                            onTap: () => setState(() {
                              _gradeBucketLabel = activeBucket?.label == b.label ? null : b.label;
                              _page = 0;
                            }),
                          ),
                        ],
                      ],
                    ),
                  );

              Widget buildTypeToggle() => Container(
                    padding: const EdgeInsets.all(3),
                    decoration: BoxDecoration(
                      color: colors.surfaceContainerLow,
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(color: colors.outlineVariant.withValues(alpha: 0.7)),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        _SegmentedOptionPill(
                          label: 'All',
                          active: activeType == null,
                          accent: colors.primary,
                          onTap: () => setState(() {
                            _typeFilter = null;
                            _page = 0;
                          }),
                        ),
                        for (final t in orderedTypes) ...[
                          const SizedBox(width: 2),
                          _SegmentedOptionPill(
                            label: _testTypeLabel(t),
                            active: activeType == t,
                            accent: _anthologyAccent(colors, t),
                            onTap: () => setState(() {
                              _typeFilter = activeType == t ? null : t;
                              _page = 0;
                            }),
                          ),
                        ],
                      ],
                    ),
                  );

              Widget buildViewSwitcher() => Container(
                    padding: const EdgeInsets.all(3),
                    decoration: BoxDecoration(
                      color: colors.surfaceContainerLow,
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(color: colors.outlineVariant.withValues(alpha: 0.7)),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        _SegmentedOptionPill(
                          icon: Icons.dashboard_outlined,
                          label: 'Magazine',
                          active: _view == _AnthologyView.magazine,
                          accent: colors.primary,
                          onTap: () => setState(() => _view = _AnthologyView.magazine),
                        ),
                        const SizedBox(width: 2),
                        _SegmentedOptionPill(
                          icon: Icons.format_list_bulleted_rounded,
                          label: 'Index',
                          active: _view == _AnthologyView.catalogIndex,
                          accent: colors.primary,
                          onTap: () => setState(() => _view = _AnthologyView.catalogIndex),
                        ),
                      ],
                    ),
                  );

              Widget buildStickyFilterBar() => Container(
                    decoration: BoxDecoration(
                      color: colors.surface.withValues(alpha: 0.96),
                      border: Border(
                        top: BorderSide(color: colors.outlineVariant.withValues(alpha: 0.5)),
                        bottom: BorderSide(color: colors.outlineVariant.withValues(alpha: 0.65)),
                      ),
                    ),
                    child: centered(
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 10),
                        child: compact
                            ? Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                children: [
                                  buildSearchField(),
                                  if (gradeBuckets.isNotEmpty)
                                    SizedBox(height: 34, child: buildGradeJumpStrip())
                                  else
                                    const SizedBox(height: 34),
                                  SizedBox(
                                    height: 36,
                                    child: SingleChildScrollView(
                                      scrollDirection: Axis.horizontal,
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          if (orderedTypes.length > 1) ...[
                                            buildTypeToggle(),
                                            const SizedBox(width: 8),
                                          ],
                                          if (sets.length > 1) ...[
                                            _FilterDropdownPill<String>(
                                              icon: Icons.layers_outlined,
                                              allLabel: 'All sets',
                                              value: activeSet,
                                              options: sets,
                                              labelOf: (s) => 'Set $s',
                                              compact: true,
                                              onChanged: (s) => setState(() {
                                                _setFilter = s;
                                                _page = 0;
                                              }),
                                            ),
                                            const SizedBox(width: 8),
                                          ],
                                          buildViewSwitcher(),
                                          if (hasActiveFilters) ...[
                                            const SizedBox(width: 6),
                                            TextButton.icon(
                                              onPressed: resetFilters,
                                              icon: const Icon(Icons.restart_alt_rounded, size: 15),
                                              label: const Text('Reset'),
                                              style: TextButton.styleFrom(
                                                minimumSize: const Size(0, 34),
                                                padding: const EdgeInsets.symmetric(horizontal: 8),
                                              ),
                                            ),
                                          ],
                                        ],
                                      ),
                                    ),
                                  ),
                                ],
                              )
                            : Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                children: [
                                  // Row 1: Search + Grade Jump Pills
                                  Row(
                                    children: [
                                      SizedBox(width: 300, child: buildSearchField()),
                                      if (gradeBuckets.isNotEmpty) ...[
                                        const SizedBox(width: 14),
                                        Expanded(
                                          child: Align(
                                            alignment: Alignment.centerRight,
                                            child: buildGradeJumpStrip(),
                                          ),
                                        ),
                                      ],
                                    ],
                                  ),
                                  // Row 2: Pretest/Posttest Toggle + optional Set menu + Reset | Magazine/Index
                                  Row(
                                    children: [
                                      Expanded(
                                        child: SingleChildScrollView(
                                          scrollDirection: Axis.horizontal,
                                          child: Row(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              if (orderedTypes.length > 1) ...[
                                                buildTypeToggle(),
                                                const SizedBox(width: 10),
                                              ],
                                              if (sets.length > 1) ...[
                                                _FilterDropdownPill<String>(
                                                  icon: Icons.layers_outlined,
                                                  allLabel: 'All sets',
                                                  value: activeSet,
                                                  options: sets,
                                                  labelOf: (s) => 'Set $s',
                                                  compact: true,
                                                  onChanged: (s) => setState(() {
                                                    _setFilter = s;
                                                    _page = 0;
                                                  }),
                                                ),
                                                const SizedBox(width: 8),
                                              ],
                                              if (hasActiveFilters)
                                                TextButton.icon(
                                                  onPressed: resetFilters,
                                                  icon: const Icon(Icons.restart_alt_rounded, size: 15),
                                                  label: const Text('Reset'),
                                                  style: TextButton.styleFrom(
                                                    minimumSize: const Size(0, 34),
                                                    padding: const EdgeInsets.symmetric(horizontal: 10),
                                                  ),
                                                ),
                                            ],
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 12),
                                      buildViewSwitcher(),
                                    ],
                                  ),
                                ],
                              ),
                      ),
                    ),
                  );

              Widget buildPaginationFooter() => Material(
                    color: colors.surfaceContainerLow,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(BasaRadius.medium),
                      side: BorderSide(color: colors.outlineVariant.withValues(alpha: 0.65)),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                      child: Wrap(
                        spacing: 12,
                        runSpacing: 8,
                        alignment: WrapAlignment.spaceBetween,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            'Showing ${startIndex + 1}–$endIndex of ${filtered.length} passages',
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: colors.onSurfaceVariant,
                              fontWeight: FontWeight.w600,
                              fontFeatures: const [FontFeature.tabularFigures()],
                            ),
                          ),
                          Wrap(
                            spacing: 8,
                            runSpacing: 6,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    'Per page:',
                                    style: theme.textTheme.bodySmall?.copyWith(color: colors.onSurfaceVariant),
                                  ),
                                  const SizedBox(width: 6),
                                  MenuAnchor(
                                    menuChildren: [
                                      for (final n in _pageSizes)
                                        MenuItemButton(
                                          onPressed: () => setState(() {
                                            _rowsPerPage = n;
                                            _page = 0;
                                          }),
                                          child: Text('$n per page'),
                                        ),
                                    ],
                                    builder: (context, controller, _) => OutlinedButton(
                                      onPressed: () => controller.isOpen ? controller.close() : controller.open(),
                                      style: OutlinedButton.styleFrom(
                                        minimumSize: const Size(0, 34),
                                        padding: const EdgeInsets.symmetric(horizontal: 10),
                                      ),
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Text('$_rowsPerPage'),
                                          const SizedBox(width: 2),
                                          const Icon(Icons.keyboard_arrow_down_rounded, size: 16),
                                        ],
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              OutlinedButton.icon(
                                onPressed: safePage > 0 ? () => setState(() => _page = safePage - 1) : null,
                                icon: const Icon(Icons.chevron_left_rounded, size: 18),
                                label: const Text('Prev'),
                                style: OutlinedButton.styleFrom(
                                  minimumSize: const Size(0, 34),
                                  padding: const EdgeInsets.symmetric(horizontal: 10),
                                ),
                              ),
                              Text(
                                '${safePage + 1} / $totalPages',
                                style: theme.textTheme.labelMedium?.copyWith(
                                  fontWeight: FontWeight.w700,
                                  fontFeatures: const [FontFeature.tabularFigures()],
                                ),
                              ),
                              OutlinedButton(
                                onPressed: safePage + 1 < totalPages ? () => setState(() => _page = safePage + 1) : null,
                                style: OutlinedButton.styleFrom(
                                  minimumSize: const Size(0, 34),
                                  padding: const EdgeInsets.symmetric(horizontal: 10),
                                ),
                                child: const Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Text('Next'),
                                    SizedBox(width: 2),
                                    Icon(Icons.chevron_right_rounded, size: 18),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  );

              Widget buildChapterBody(
                ({int? grade, List<({int issueNo, PhilIriPassage passage})> items}) chapter,
                double contentWidth,
              ) {
                final items = chapter.items;
                final preCount = items.where((e) => e.passage.testType?.toLowerCase() == 'pre').length;
                final mosyCount = items.where((e) => e.passage.testType?.toLowerCase() == 'mosy').length;
                final postCount = items.where((e) => e.passage.testType?.toLowerCase() == 'post').length;

                final chapterMeta = <String>[
                  '${items.length} ${items.length == 1 ? 'passage' : 'passages'}',
                  if (preCount > 0) '$preCount Pretest',
                  if (mosyCount > 0) '$mosyCount MOSY',
                  if (postCount > 0) '$postCount Posttest',
                ].join(' · ');

                final chapterTitleText = Text(
                  chapter.grade != null ? 'GRADE ${chapter.grade}' : 'GENERAL PASSAGES',
                  style: _editorialSerif(
                    theme.textTheme.labelLarge,
                    fontWeight: FontWeight.w700,
                    color: colors.onSurface,
                  ).copyWith(letterSpacing: 1.4),
                );
                final chapterMetaText = Text(
                  chapterMeta,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: colors.onSurfaceVariant,
                    fontWeight: FontWeight.w600,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                );
                final header = Padding(
                  padding: const EdgeInsets.only(bottom: 14),
                  child: contentWidth < 520
                      ? Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Wrap(
                              spacing: 10,
                              runSpacing: 4,
                              alignment: WrapAlignment.spaceBetween,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [chapterTitleText, chapterMetaText],
                            ),
                            const SizedBox(height: 6),
                            Divider(height: 1, color: colors.outlineVariant.withValues(alpha: 0.7)),
                          ],
                        )
                      : Row(
                          children: [
                            chapterTitleText,
                            const SizedBox(width: 14),
                            Expanded(
                              child: Divider(
                                height: 1,
                                color: colors.outlineVariant.withValues(alpha: 0.7),
                              ),
                            ),
                            const SizedBox(width: 14),
                            ConstrainedBox(
                              constraints: const BoxConstraints(maxWidth: 300),
                              child: chapterMetaText,
                            ),
                          ],
                        ),
                );

                if (_view == _AnthologyView.catalogIndex) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      header,
                      Material(
                        color: colors.surfaceContainerLow,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(BasaRadius.large),
                          side: BorderSide(color: colors.outlineVariant.withValues(alpha: 0.65)),
                        ),
                        clipBehavior: Clip.antiAlias,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            for (var i = 0; i < items.length; i++) ...[
                              if (i > 0) Divider(height: 1, color: colors.outlineVariant.withValues(alpha: 0.45)),
                              _PassageIndexRow(
                                issueNumber: items[i].issueNo,
                                passage: items[i].passage,
                                topic: _editorialTopicFor(items[i].passage),
                                testTypeLabel: items[i].passage.testType == null
                                    ? null
                                    : _testTypeLabel(items[i].passage.testType!),
                                compact: contentWidth < 680,
                                onTap: () => _openPassage(items[i].passage),
                                onPreview: () => _showQuickPreview(items[i].passage, items[i].issueNo),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ],
                  );
                }

                // Magazine view: consistent horizontal editorial feature cards on desktop/tablet
                // (>= 640px) and clean stacked vertical cards on narrow phones (< 640px).
                const gap = 14.0;
                final variant = contentWidth >= 640
                    ? _MagazineCardVariant.soloHorizontal
                    : _MagazineCardVariant.card;

                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    header,
                    for (var i = 0; i < items.length; i++) ...[
                      if (i > 0) const SizedBox(height: gap),
                      _EditorialPassageCard(
                        issueNumber: items[i].issueNo,
                        passage: items[i].passage,
                        topic: _editorialTopicFor(items[i].passage),
                        testTypeLabel: items[i].passage.testType == null
                            ? null
                            : _testTypeLabel(items[i].passage.testType!),
                        variant: variant,
                        onTap: () => _openPassage(items[i].passage),
                        onPreview: () => _showQuickPreview(items[i].passage, items[i].issueNo),
                      ),
                    ],
                  ],
                );
              }

              return CustomScrollView(
                slivers: [
                  SliverToBoxAdapter(child: masthead),
                  if (showStickyBar)
                    SliverPersistentHeader(
                      pinned: true,
                      delegate: _StickyFilterHeaderDelegate(
                        height: stickyHeight,
                        child: buildStickyFilterBar(),
                      ),
                    ),
                  SliverToBoxAdapter(
                    child: centered(
                      Padding(
                        padding: const EdgeInsets.only(top: 20, bottom: 32),
                        child: _tab == _CollectionTab.rubric
                            ? Material(
                                color: colors.surfaceContainerLow,
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(BasaRadius.large),
                                  side: BorderSide(color: colors.outlineVariant.withValues(alpha: 0.7)),
                                ),
                                clipBehavior: Clip.antiAlias,
                                child: criteria.isEmpty
                                    ? Padding(
                                        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 32),
                                        child: Column(
                                          children: [
                                            const EmptyNote(
                                              'No rubric criteria defined for this collection.',
                                              icon: Icons.rule_rounded,
                                            ),
                                            if (editor != null) ...[
                                              const SizedBox(height: 6),
                                              FilledButton.icon(
                                                onPressed: () => _after(editor.addCriterion(context, c)),
                                                icon: const Icon(Icons.add_rounded, size: 18),
                                                label: const Text('Add rubric criterion'),
                                              ),
                                            ],
                                          ],
                                        ),
                                      )
                                    : Column(
                                        crossAxisAlignment: CrossAxisAlignment.stretch,
                                        children: [
                                          for (var i = 0; i < criteria.length; i++) ...[
                                            if (i > 0)
                                              Divider(
                                                height: 1,
                                                color: colors.outlineVariant.withValues(alpha: 0.5),
                                              ),
                                            _RubricCriterionRow(
                                              criterion: criteria[i],
                                              onDelete: editor == null
                                                  ? null
                                                  : () => _after(editor.deleteCriterion(context, criteria[i])),
                                            ),
                                          ],
                                        ],
                                      ),
                              )
                            : passages.isEmpty
                                ? Material(
                                    color: colors.surfaceContainerLow,
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(BasaRadius.large),
                                      side: BorderSide(color: colors.outlineVariant.withValues(alpha: 0.7)),
                                    ),
                                    child: Padding(
                                      padding: const EdgeInsets.all(28),
                                      child: Column(
                                        children: [
                                          const EmptyNote(
                                            'No passages in this collection yet.',
                                            icon: Icons.auto_stories_outlined,
                                          ),
                                          if (editor != null) ...[
                                            const SizedBox(height: 8),
                                            FilledButton.icon(
                                              onPressed: () => _after(editor.addPassage(context, c)),
                                              icon: const Icon(Icons.add_rounded, size: 18),
                                              label: const Text('Add first passage'),
                                            ),
                                          ],
                                        ],
                                      ),
                                    ),
                                  )
                                : filtered.isEmpty
                                    ? Material(
                                        color: colors.surfaceContainerLow,
                                        shape: RoundedRectangleBorder(
                                          borderRadius: BorderRadius.circular(BasaRadius.large),
                                          side: BorderSide(color: colors.outlineVariant.withValues(alpha: 0.7)),
                                        ),
                                        child: Padding(
                                          padding: const EdgeInsets.all(28),
                                          child: Column(
                                            children: [
                                              const EmptyNote(
                                                'No passages match the current filters.',
                                                icon: Icons.search_off_rounded,
                                              ),
                                              OutlinedButton.icon(
                                                onPressed: resetFilters,
                                                icon: const Icon(Icons.restart_alt_rounded, size: 17),
                                                label: const Text('Reset filters'),
                                              ),
                                            ],
                                          ),
                                        ),
                                      )
                                    : LayoutBuilder(
                                        builder: (context, innerBox) => Column(
                                          crossAxisAlignment: CrossAxisAlignment.stretch,
                                          children: [
                                            for (var i = 0; i < chapters.length; i++) ...[
                                              if (i > 0) const SizedBox(height: 28),
                                              buildChapterBody(chapters[i], innerBox.maxWidth),
                                            ],
                                            const SizedBox(height: 24),
                                            buildPaginationFooter(),
                                          ],
                                        ),
                                      ),
                      ),
                    ),
                  ),
                ],
              );
            },
          );
        },
      ),
    );
  }
}

class _StickyFilterHeaderDelegate extends SliverPersistentHeaderDelegate {
  final double height;
  final Widget child;

  const _StickyFilterHeaderDelegate({required this.height, required this.child});

  @override
  double get minExtent => height;

  @override
  double get maxExtent => height;

  @override
  Widget build(BuildContext context, double shrinkOffset, bool overlapsContent) => SizedBox.expand(child: child);

  @override
  bool shouldRebuild(covariant _StickyFilterHeaderDelegate oldDelegate) => true;
}

class _EditorialJumpPill extends StatelessWidget {
  final String label;
  final bool active;
  final VoidCallback onTap;

  const _EditorialJumpPill({required this.label, required this.active, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Material(
      color: active ? colors.primaryContainer : colors.surfaceContainerLow,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(999),
        side: BorderSide(
          color: active ? colors.primary.withValues(alpha: 0.75) : colors.outlineVariant.withValues(alpha: 0.7),
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          child: Text(
            label,
            style: theme.textTheme.labelMedium?.copyWith(
              color: active ? colors.onPrimaryContainer : colors.onSurfaceVariant,
              fontWeight: active ? FontWeight.w800 : FontWeight.w600,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ),
      ),
    );
  }
}

class _SegmentedOptionPill extends StatelessWidget {
  final IconData? icon;
  final String label;
  final bool active;
  final Color accent;
  final VoidCallback onTap;

  const _SegmentedOptionPill({
    this.icon,
    required this.label,
    required this.active,
    required this.accent,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final dark = theme.brightness == Brightness.dark;
    final activeBg = accent.withValues(alpha: dark ? 0.22 : 0.14);
    return Material(
      color: active ? activeBg : Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(999),
        side: BorderSide(
          color: active ? accent.withValues(alpha: 0.55) : Colors.transparent,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (icon != null) ...[
                Icon(icon, size: 15, color: active ? accent : colors.onSurfaceVariant),
                const SizedBox(width: 5),
              ],
              Text(
                label,
                style: theme.textTheme.labelMedium?.copyWith(
                  color: active ? accent : colors.onSurfaceVariant,
                  fontWeight: active ? FontWeight.w800 : FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _FilterDropdownPill<T> extends StatelessWidget {
  final IconData icon;
  final String allLabel;
  final T? value;
  final List<T> options;
  final String Function(T) labelOf;
  final ValueChanged<T?> onChanged;
  final bool compact;

  const _FilterDropdownPill({
    required this.icon,
    required this.allLabel,
    required this.value,
    required this.options,
    required this.labelOf,
    required this.onChanged,
    this.compact = false,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final active = value != null;
    final currentLabel = value == null ? allLabel : labelOf(value as T);

    return MenuAnchor(
      style: MenuStyle(
        maximumSize: const WidgetStatePropertyAll(Size(240, 320)),
        shape: WidgetStatePropertyAll(
          RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(BasaRadius.medium),
            side: BorderSide(color: colors.outlineVariant.withValues(alpha: 0.7)),
          ),
        ),
      ),
      menuChildren: [
        MenuItemButton(
          leadingIcon: Icon(
            value == null ? Icons.check_rounded : Icons.circle_outlined,
            size: 16,
            color: value == null ? colors.primary : colors.onSurfaceVariant.withValues(alpha: 0.45),
          ),
          onPressed: () => onChanged(null),
          child: Text(
            allLabel,
            style: TextStyle(fontWeight: value == null ? FontWeight.w700 : FontWeight.w500),
          ),
        ),
        for (final opt in options)
          MenuItemButton(
            leadingIcon: Icon(
              value == opt ? Icons.check_rounded : Icons.circle_outlined,
              size: 16,
              color: value == opt ? colors.primary : colors.onSurfaceVariant.withValues(alpha: 0.45),
            ),
            onPressed: () => onChanged(opt),
            child: Text(
              labelOf(opt),
              style: TextStyle(fontWeight: value == opt ? FontWeight.w700 : FontWeight.w500),
            ),
          ),
      ],
      builder: (context, controller, _) => OutlinedButton(
        onPressed: () => controller.isOpen ? controller.close() : controller.open(),
        style: OutlinedButton.styleFrom(
          minimumSize: Size(0, compact ? 34 : 40),
          padding: EdgeInsets.symmetric(horizontal: compact ? 10 : 12),
          backgroundColor: active
              ? colors.primaryContainer.withValues(alpha: 0.55)
              : colors.surfaceContainerLow,
          foregroundColor: active ? colors.onPrimaryContainer : colors.onSurface,
          side: BorderSide(
            color: controller.isOpen || active
                ? colors.primary.withValues(alpha: 0.75)
                : colors.outlineVariant.withValues(alpha: 0.7),
          ),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(compact ? 999 : BasaRadius.medium),
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              icon,
              size: 15,
              color: active ? colors.primary : colors.onSurfaceVariant,
            ),
            const SizedBox(width: 6),
            Text(
              currentLabel,
              style: theme.textTheme.labelMedium?.copyWith(
                fontWeight: active ? FontWeight.w700 : FontWeight.w600,
                color: active ? colors.onPrimaryContainer : colors.onSurface,
              ),
            ),
            const SizedBox(width: 3),
            Icon(
              controller.isOpen
                  ? Icons.keyboard_arrow_up_rounded
                  : Icons.keyboard_arrow_down_rounded,
              size: 17,
              color: active ? colors.onPrimaryContainer : colors.onSurfaceVariant,
            ),
          ],
        ),
      ),
    );
  }
}

class _TabPill extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool active;
  final VoidCallback onTap;

  const _TabPill({
    required this.icon,
    required this.label,
    required this.active,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Material(
      color: active ? colors.primaryContainer : Colors.transparent,
      borderRadius: BorderRadius.circular(BasaRadius.small),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 8),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 16, color: active ? colors.onPrimaryContainer : colors.onSurfaceVariant),
              const SizedBox(width: 6),
              Text(
                label,
                style: theme.textTheme.labelMedium?.copyWith(
                  fontWeight: active ? FontWeight.w800 : FontWeight.w600,
                  color: active ? colors.onPrimaryContainer : colors.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

enum _MagazineCardVariant { card, soloHorizontal }

class _EditorialPassageCard extends StatefulWidget {
  final int issueNumber;
  final PhilIriPassage passage;
  final _EditorialTopic topic;
  final String? testTypeLabel;
  final _MagazineCardVariant variant;
  final VoidCallback onTap;
  final VoidCallback onPreview;

  const _EditorialPassageCard({
    required this.issueNumber,
    required this.passage,
    required this.topic,
    required this.testTypeLabel,
    required this.variant,
    required this.onTap,
    required this.onPreview,
  });

  @override
  State<_EditorialPassageCard> createState() => _EditorialPassageCardState();
}

class _EditorialPassageCardState extends State<_EditorialPassageCard> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final dark = theme.brightness == Brightness.dark;
    final p = widget.passage;
    final accent = p.isActive ? _anthologyAccent(colors, p.testType) : colors.onSurfaceVariant;
    final issueStr = widget.issueNumber.toString().padLeft(2, '0');
    final readMin = ((p.wordCount / 130).ceil()).clamp(1, 30);
    final lang = _languageCode(p.language);
    final isSoloHorizontal = widget.variant == _MagazineCardVariant.soloHorizontal;

    final eyebrow = [
      widget.topic.genre,
      if (p.level != null) 'GRADE ${p.level}',
      if (p.setCode != null) 'SET ${p.setCode!.toUpperCase()}',
    ].join(' · ');

    final excerpt = _wholeWordExcerpt(
      p.body,
      maxChars: isSoloHorizontal ? 220 : 145,
    );

    Widget typePill() {
      if (widget.testTypeLabel == null) return const SizedBox.shrink();
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
        decoration: BoxDecoration(
          color: accent.withValues(alpha: dark ? 0.18 : 0.12),
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: accent.withValues(alpha: 0.45)),
        ),
        child: Text(
          widget.testTypeLabel!,
          style: theme.textTheme.labelSmall?.copyWith(
            color: accent,
            fontWeight: FontWeight.w800,
            letterSpacing: 0.2,
          ),
        ),
      );
    }

    Widget topicBadge() => Container(
          width: 30,
          height: 30,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: accent.withValues(alpha: dark ? 0.15 : 0.10),
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: accent.withValues(alpha: 0.28)),
          ),
          child: Icon(widget.topic.icon, size: 16, color: accent),
        );

    Widget typographicCoverBand({bool vertical = false}) => Container(
          height: vertical ? null : 72,
          width: vertical ? 196 : null,
          padding: const EdgeInsets.fromLTRB(18, 10, 16, 10),
          decoration: BoxDecoration(
            color: accent.withValues(alpha: dark ? 0.08 : 0.06),
            border: Border(
              top: BorderSide(color: accent, width: 3),
              bottom: vertical
                  ? BorderSide.none
                  : BorderSide(color: colors.outlineVariant.withValues(alpha: 0.45)),
              right: vertical
                  ? BorderSide(color: colors.outlineVariant.withValues(alpha: 0.45))
                  : BorderSide.none,
            ),
          ),
          child: vertical
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        typePill(),
                        topicBadge(),
                      ],
                    ),
                    Text(
                      issueStr,
                      style: _editorialSerif(
                        theme.textTheme.displayMedium,
                        fontSize: 52,
                        fontWeight: FontWeight.w700,
                        color: accent.withValues(alpha: dark ? 0.24 : 0.18),
                        height: 1.0,
                      ).copyWith(fontFeatures: const [FontFeature.tabularFigures()]),
                    ),
                  ],
                )
              : Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Text(
                      issueStr,
                      style: _editorialSerif(
                        theme.textTheme.displaySmall,
                        fontSize: 38,
                        fontWeight: FontWeight.w700,
                        color: accent.withValues(alpha: dark ? 0.24 : 0.18),
                        height: 1.0,
                      ).copyWith(fontFeatures: const [FontFeature.tabularFigures()]),
                    ),
                    const Spacer(),
                    if (!p.isActive) ...[
                      const StatusChip('Inactive', tone: StatusTone.neutral, shrink: true),
                      const SizedBox(width: 8),
                    ],
                    if (widget.testTypeLabel != null) ...[
                      typePill(),
                      const SizedBox(width: 8),
                    ],
                    topicBadge(),
                  ],
                ),
        );

    Widget bodyColumn() => Padding(
          padding: const EdgeInsets.fromLTRB(18, 14, 18, 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                eyebrow,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.labelSmall?.copyWith(
                  color: accent,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 0.9,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                p.title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: _editorialSerif(
                  isSoloHorizontal ? theme.textTheme.titleLarge : theme.textTheme.titleMedium,
                  fontSize: isSoloHorizontal ? 20 : 18,
                  fontWeight: FontWeight.w700,
                  height: 1.24,
                  color: !p.isActive
                      ? colors.onSurfaceVariant
                      : _hovered
                          ? accent
                          : colors.onSurface,
                ).copyWith(
                  decoration: _hovered ? TextDecoration.underline : TextDecoration.none,
                  decorationColor: accent.withValues(alpha: 0.55),
                ),
              ),
              const SizedBox(height: 8),
              Text(
                excerpt,
                maxLines: isSoloHorizontal ? 3 : 2,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodyMedium?.copyWith(
                  fontSize: 13.5,
                  height: 1.52,
                  color: colors.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 14),
              const SizedBox(height: 12),
              Divider(height: 1, color: colors.outlineVariant.withValues(alpha: 0.45)),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      '${p.wordCount} words · ~$readMin min · $lang',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: colors.onSurfaceVariant,
                        fontWeight: FontWeight.w600,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Quick preview',
                    visualDensity: VisualDensity.compact,
                    constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                    padding: EdgeInsets.zero,
                    onPressed: widget.onPreview,
                    icon: Icon(Icons.visibility_outlined, size: 17, color: colors.onSurfaceVariant),
                  ),
                  const SizedBox(width: 4),
                  Text(
                    isSoloHorizontal ? 'Read passage' : 'Read',
                    style: theme.textTheme.labelMedium?.copyWith(
                      color: accent,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(width: 3),
                  Icon(Icons.arrow_forward_rounded, size: 15, color: accent),
                ],
              ),
            ],
          ),
        );

    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        curve: Curves.easeOutCubic,
        transform: Matrix4.translationValues(0, _hovered ? -2.5 : 0, 0),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(BasaRadius.large),
          boxShadow: [
            BoxShadow(
              color: colors.shadow.withValues(alpha: _hovered ? 0.14 : 0.04),
              blurRadius: _hovered ? 16 : 6,
              offset: Offset(0, _hovered ? 6 : 2),
            ),
          ],
        ),
        child: Material(
          color: _hovered ? colors.surfaceContainer : colors.surfaceContainerLow,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(BasaRadius.large),
            side: BorderSide(
              color: _hovered
                  ? accent.withValues(alpha: 0.65)
                  : colors.outlineVariant.withValues(alpha: 0.65),
              width: _hovered ? 1.3 : 1,
            ),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: widget.onTap,
            child: isSoloHorizontal
                ? IntrinsicHeight(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        typographicCoverBand(vertical: true),
                        Expanded(child: bodyColumn()),
                      ],
                    ),
                  )
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      typographicCoverBand(),
                      bodyColumn(),
                    ],
                  ),
          ),
        ),
      ),
    );
  }
}

class _PassageIndexRow extends StatefulWidget {
  final int issueNumber;
  final PhilIriPassage passage;
  final _EditorialTopic topic;
  final String? testTypeLabel;
  final bool compact;
  final VoidCallback onTap;
  final VoidCallback onPreview;

  const _PassageIndexRow({
    required this.issueNumber,
    required this.passage,
    required this.topic,
    required this.testTypeLabel,
    required this.compact,
    required this.onTap,
    required this.onPreview,
  });

  @override
  State<_PassageIndexRow> createState() => _PassageIndexRowState();
}

class _PassageIndexRowState extends State<_PassageIndexRow> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final dark = theme.brightness == Brightness.dark;
    final p = widget.passage;
    final accent = p.isActive ? _anthologyAccent(colors, p.testType) : colors.onSurfaceVariant;
    final issueStr = widget.issueNumber.toString().padLeft(2, '0');
    final readMin = ((p.wordCount / 130).ceil()).clamp(1, 30);
    final lang = _languageCode(p.language);

    Widget typePill() {
      if (widget.testTypeLabel == null) return const SizedBox.shrink();
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(
          color: accent.withValues(alpha: dark ? 0.18 : 0.12),
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: accent.withValues(alpha: 0.45)),
        ),
        child: Text(
          widget.testTypeLabel!,
          style: theme.textTheme.labelSmall?.copyWith(
            color: accent,
            fontWeight: FontWeight.w800,
          ),
        ),
      );
    }

    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: Material(
        color: _hovered ? colors.surfaceContainer : Colors.transparent,
        child: InkWell(
          onTap: widget.onTap,
          child: DecoratedBox(
            decoration: BoxDecoration(
              border: Border(left: BorderSide(color: accent, width: 3)),
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              child: widget.compact
                  ? Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Text(
                              issueStr,
                              style: _editorialSerif(
                                theme.textTheme.labelLarge,
                                fontWeight: FontWeight.w700,
                                color: accent.withValues(alpha: 0.7),
                              ).copyWith(fontFeatures: const [FontFeature.tabularFigures()]),
                            ),
                            const SizedBox(width: 8),
                            Icon(widget.topic.icon, size: 15, color: accent),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Text(
                                [
                                  widget.topic.genre,
                                  if (p.setCode != null) 'SET ${p.setCode!.toUpperCase()}',
                                ].join(' · '),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.labelSmall?.copyWith(
                                  color: accent,
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: 0.7,
                                ),
                              ),
                            ),
                            typePill(),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Text(
                          p.title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: _editorialSerif(
                            theme.textTheme.titleSmall,
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                            color: colors.onSurface,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                '${p.wordCount} words · ~$readMin min · $lang',
                                style: theme.textTheme.labelSmall?.copyWith(
                                  color: colors.onSurfaceVariant,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                            IconButton(
                              tooltip: 'Quick preview',
                              visualDensity: VisualDensity.compact,
                              constraints: const BoxConstraints(minWidth: 30, minHeight: 30),
                              padding: EdgeInsets.zero,
                              onPressed: widget.onPreview,
                              icon: Icon(Icons.visibility_outlined, size: 17, color: colors.onSurfaceVariant),
                            ),
                            const SizedBox(width: 4),
                            Icon(Icons.arrow_forward_rounded, size: 16, color: accent),
                          ],
                        ),
                      ],
                    )
                  : Row(
                      children: [
                        SizedBox(
                          width: 30,
                          child: Text(
                            issueStr,
                            style: _editorialSerif(
                              theme.textTheme.titleSmall,
                              fontWeight: FontWeight.w700,
                              color: accent.withValues(alpha: 0.7),
                            ).copyWith(fontFeatures: const [FontFeature.tabularFigures()]),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Container(
                          width: 28,
                          height: 28,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: accent.withValues(alpha: dark ? 0.14 : 0.10),
                            borderRadius: BorderRadius.circular(7),
                          ),
                          child: Icon(widget.topic.icon, size: 15, color: accent),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          flex: 4,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                p.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: _editorialSerif(
                                  theme.textTheme.titleSmall,
                                  fontSize: 16,
                                  fontWeight: FontWeight.w700,
                                  color: _hovered ? accent : colors.onSurface,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                _wholeWordExcerpt(p.body, maxChars: 96),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.bodySmall?.copyWith(color: colors.onSurfaceVariant),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 12),
                        SizedBox(
                          width: 132,
                          child: Text(
                            [
                              widget.topic.genre,
                              if (p.setCode != null) 'SET ${p.setCode!.toUpperCase()}',
                            ].join(' · '),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: colors.onSurfaceVariant,
                              fontWeight: FontWeight.w700,
                              letterSpacing: 0.6,
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        SizedBox(width: 82, child: Align(alignment: Alignment.centerLeft, child: typePill())),
                        const SizedBox(width: 10),
                        SizedBox(
                          width: 122,
                          child: Text(
                            '${p.wordCount}w · ~$readMin min · $lang',
                            textAlign: TextAlign.right,
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: colors.onSurfaceVariant,
                              fontWeight: FontWeight.w600,
                              fontFeatures: const [FontFeature.tabularFigures()],
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        IconButton(
                          tooltip: 'Quick preview',
                          visualDensity: VisualDensity.compact,
                          onPressed: widget.onPreview,
                          icon: Icon(Icons.visibility_outlined, size: 18, color: colors.onSurfaceVariant),
                        ),
                        Icon(Icons.arrow_forward_rounded, size: 17, color: accent),
                      ],
                    ),
            ),
          ),
        ),
      ),
    );
  }
}

class _PassageQuickPreview extends StatefulWidget {
  final PhilIriPassage passage;
  final int issueNumber;
  final _EditorialTopic topic;
  final String? testTypeLabel;
  final String collectionName;
  final VoidCallback onOpenPassage;

  const _PassageQuickPreview({
    required this.passage,
    required this.issueNumber,
    required this.topic,
    required this.testTypeLabel,
    required this.collectionName,
    required this.onOpenPassage,
  });

  @override
  State<_PassageQuickPreview> createState() => _PassageQuickPreviewState();
}

class _PassageQuickPreviewState extends State<_PassageQuickPreview> {
  int? _questionCount;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadQuestionCount());
  }

  Future<void> _loadQuestionCount() async {
    final id = widget.passage.id;
    if (id == null || !mounted) return;
    final vms = vmsOf(context);
    try {
      final list = await vms.philIriContent.questions(id);
      if (mounted) setState(() => _questionCount = list.length);
    } catch (_) {
      // Non-blocking enrichment: preview still works offline/without count.
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final dark = theme.brightness == Brightness.dark;
    final p = widget.passage;
    final accent = p.isActive ? _anthologyAccent(colors, p.testType) : colors.onSurfaceVariant;
    final readMin = ((p.wordCount / 130).ceil()).clamp(1, 30);
    final lang = _languageCode(p.language);
    final issueStr = widget.issueNumber.toString().padLeft(2, '0');
    final paragraphs = p.body
        .split('\n')
        .map((line) => line.trim())
        .where((line) => line.isNotEmpty)
        .toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Header strip
        Container(
          padding: const EdgeInsets.fromLTRB(20, 16, 12, 16),
          decoration: BoxDecoration(
            color: accent.withValues(alpha: dark ? 0.09 : 0.06),
            border: Border(
              top: BorderSide(color: accent, width: 3),
              bottom: BorderSide(color: colors.outlineVariant.withValues(alpha: 0.5)),
            ),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          'NO. $issueStr',
                          style: _editorialSerif(
                            theme.textTheme.labelSmall,
                            fontWeight: FontWeight.w700,
                            color: accent,
                          ).copyWith(letterSpacing: 1.0),
                        ),
                        if (widget.testTypeLabel != null)
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                            decoration: BoxDecoration(
                              color: accent.withValues(alpha: dark ? 0.18 : 0.12),
                              borderRadius: BorderRadius.circular(999),
                              border: Border.all(color: accent.withValues(alpha: 0.45)),
                            ),
                            child: Text(
                              widget.testTypeLabel!,
                              style: theme.textTheme.labelSmall?.copyWith(
                                color: accent,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                        if (p.setCode != null)
                          StatusChip('Set ${p.setCode}', tone: StatusTone.neutral, shrink: true),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Icon(widget.topic.icon, size: 15, color: accent),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            [
                              widget.topic.genre,
                              if (p.level != null) 'GRADE ${p.level}',
                            ].join(' · '),
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: accent,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 0.9,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(
                      p.title,
                      style: _editorialSerif(
                        theme.textTheme.headlineSmall,
                        fontWeight: FontWeight.w700,
                        height: 1.2,
                        color: colors.onSurface,
                      ),
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: 'Close preview',
                onPressed: () => Navigator.of(context).pop(),
                icon: const Icon(Icons.close_rounded),
              ),
            ],
          ),
        ),

        // Scrollable excerpt & metadata body
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    StatusChip('${p.wordCount} words', tone: StatusTone.neutral, icon: Icons.notes_rounded, shrink: true),
                    StatusChip('~$readMin min read', tone: StatusTone.neutral, icon: Icons.schedule_rounded, shrink: true),
                    StatusChip(lang, tone: StatusTone.neutral, icon: Icons.translate_rounded, shrink: true),
                    if (_questionCount != null)
                      StatusChip(
                        '$_questionCount ${_questionCount == 1 ? 'Q' : 'Qs'}',
                        tone: StatusTone.good,
                        icon: Icons.quiz_outlined,
                        shrink: true,
                      ),
                  ],
                ),
                if (p.motivation != null && p.motivation!.trim().isNotEmpty) ...[
                  const SizedBox(height: 16),
                  Container(
                    padding: const EdgeInsets.fromLTRB(12, 10, 14, 10),
                    decoration: BoxDecoration(
                      color: colors.primaryContainer.withValues(alpha: 0.25),
                      borderRadius: BorderRadius.circular(BasaRadius.small),
                      border: Border(left: BorderSide(color: accent, width: 3)),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'MOTIVATION QUESTION',
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: accent,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 0.6,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          p.motivation!.trim(),
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: colors.onSurface,
                            fontStyle: FontStyle.italic,
                            height: 1.45,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
                const SizedBox(height: 16),
                Text(
                  'OPENING EXCERPT',
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: colors.onSurfaceVariant,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.9,
                  ),
                ),
                const SizedBox(height: 8),
                if (paragraphs.isEmpty)
                  const EmptyNote('No passage text.', icon: Icons.notes)
                else
                  for (var i = 0; i < paragraphs.length.clamp(0, 3); i++) ...[
                    if (i > 0) const SizedBox(height: 10),
                    Text(
                      paragraphs[i],
                      style: theme.textTheme.bodyMedium?.copyWith(
                        fontSize: 14.5,
                        height: 1.62,
                        color: colors.onSurface,
                      ),
                    ),
                  ],
                if (paragraphs.length > 3) ...[
                  const SizedBox(height: 8),
                  Text(
                    '+ ${paragraphs.length - 3} more ${paragraphs.length - 3 == 1 ? 'paragraph' : 'paragraphs'} in full passage',
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: colors.onSurfaceVariant,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),

        // Footer CTA
        Container(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
          decoration: BoxDecoration(
            color: colors.surfaceContainerLow,
            border: Border(top: BorderSide(color: colors.outlineVariant.withValues(alpha: 0.55))),
          ),
          child: Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: () => Navigator.of(context).pop(),
                  style: OutlinedButton.styleFrom(minimumSize: const Size(0, 42)),
                  child: const Text('Close'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                flex: 2,
                child: FilledButton.icon(
                  onPressed: widget.onOpenPassage,
                  icon: const Icon(Icons.auto_stories_rounded, size: 18),
                  label: const Text('Open passage'),
                  style: FilledButton.styleFrom(minimumSize: const Size(0, 42)),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _RubricCriterionRow extends StatelessWidget {
  final PhilIriRubricCriterion criterion;
  final VoidCallback? onDelete;

  const _RubricCriterionRow({required this.criterion, this.onDelete});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final k = criterion;
    final span = (k.scaleMax - k.scaleMin).clamp(0, 10);

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      child: Row(
        children: [
          LetterBadge('${k.criterionNo}', size: 36),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  k.name,
                  style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      'Scale ${k.scaleMin}–${k.scaleMax}:',
                      style: theme.textTheme.labelSmall?.copyWith(color: colors.onSurfaceVariant),
                    ),
                    for (var v = k.scaleMin; v <= k.scaleMin + span; v++)
                      Container(
                        width: 24,
                        height: 22,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: colors.surfaceContainerHighest,
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          '$v',
                          style: theme.textTheme.labelSmall?.copyWith(
                            fontWeight: FontWeight.w700,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
          if (onDelete != null)
            IconButton(
              tooltip: 'Delete criterion',
              onPressed: onDelete,
              icon: Icon(Icons.delete_outline_rounded, size: 20, color: colors.error),
            ),
        ],
      ),
    );
  }
}

// ---- Level 3: Editorial Story Reader & Comprehension Question Studio ----

class _PassageScreen extends StatefulWidget {
  final PhilIriPassage passage;
  final String collectionName;
  final PhilIriContentEditor? editor;

  const _PassageScreen({
    required this.passage,
    required this.collectionName,
    this.editor,
  });

  @override
  State<_PassageScreen> createState() => _PassageScreenState();
}

class _PassageScreenState extends State<_PassageScreen> {
  int _reload = 0;
  int _questionIndex = 0;
  final ScrollController _storyScrollController = ScrollController();
  final ScrollController _questionScrollController = ScrollController();

  @override
  void dispose() {
    _storyScrollController.dispose();
    _questionScrollController.dispose();
    super.dispose();
  }

  Future<void> _after(Future<bool> change) async {
    if (await change && mounted) setState(() => _reload++);
  }

  String _testTypeLabel(String code) => switch (code.toLowerCase()) {
        'pre' => 'Pretest',
        'mosy' => 'MOSY',
        'post' => 'Posttest',
        _ => code,
      };

  @override
  Widget build(BuildContext context) {
    final p = widget.passage;
    final editor = widget.editor;

    return Scaffold(
      appBar: AppBar(
        title: Text(p.title),
        actions: [
          if (editor != null)
            IconButton(
              tooltip: 'Passage actions',
              icon: const Icon(Icons.more_vert_rounded),
              onPressed: () async {
                final nav = Navigator.of(context);
                if (await editor.passageAction(context, p)) {
                  nav.pop();
                } else if (mounted) {
                  setState(() => _reload++);
                }
              },
            ),
        ],
      ),
      body: LoadView<List<PhilIriQuestion>>(
        where: 'PhilIriContent',
        reloadKey: _reload,
        loadingLabel: 'Loading passage and questions…',
        load: (vms) => vms.philIriContent.questions(p.id!),
        builder: (context, questions, _) {
          final theme = Theme.of(context);
          final colors = theme.colorScheme;
          final safeIndex = questions.isEmpty ? 0 : _questionIndex.clamp(0, questions.length - 1);
          final activeQuestion = questions.isEmpty ? null : questions[safeIndex];
          final paragraphs = p.body
              .split('\n')
              .map((line) => line.trim())
              .where((line) => line.isNotEmpty)
              .toList();

          final readMin = ((p.wordCount / 130).ceil()).clamp(1, 30);
          final isShortStory = p.wordCount <= 90;
          final sentenceMatches = RegExp(r'[.!?]+').allMatches(p.body.trim()).length;
          final sentenceCount = sentenceMatches > 0 ? sentenceMatches : (paragraphs.isEmpty ? 0 : paragraphs.length);

          final hasMotivation = p.motivation != null && p.motivation!.trim().isNotEmpty;

          Widget buildStoryBody({double? minSheetHeight}) => Padding(
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (hasMotivation) ...[
                      Container(
                        padding: const EdgeInsets.fromLTRB(12, 10, 14, 10),
                        decoration: BoxDecoration(
                          color: colors.primaryContainer.withValues(alpha: 0.28),
                          borderRadius: BorderRadius.circular(BasaRadius.small),
                          border: Border(
                            left: BorderSide(color: colors.primary, width: 3),
                          ),
                        ),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Icon(Icons.lightbulb_outline_rounded, size: 16, color: colors.primary),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'MOTIVATION QUESTION',
                                    style: theme.textTheme.labelSmall?.copyWith(
                                      color: colors.primary,
                                      fontWeight: FontWeight.w800,
                                      letterSpacing: 0.5,
                                    ),
                                  ),
                                  const SizedBox(height: 3),
                                  Text(
                                    p.motivation!.trim(),
                                    style: theme.textTheme.bodySmall?.copyWith(
                                      color: colors.onSurface,
                                      fontStyle: FontStyle.italic,
                                      height: 1.45,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 14),
                    ],
                    if (paragraphs.isEmpty)
                      const EmptyNote('No passage text.', icon: Icons.notes)
                    else
                      Container(
                        constraints: minSheetHeight == null
                            ? null
                            : BoxConstraints(minHeight: minSheetHeight),
                        alignment: Alignment.topLeft,
                        padding: EdgeInsets.symmetric(
                          horizontal: isShortStory ? 20 : 18,
                          vertical: isShortStory ? 18 : 16,
                        ),
                        decoration: BoxDecoration(
                          color: colors.surfaceContainer,
                          borderRadius: BorderRadius.circular(BasaRadius.medium),
                          border: Border.all(color: colors.outlineVariant.withValues(alpha: 0.45)),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            for (var i = 0; i < paragraphs.length; i++) ...[
                              if (i > 0) const SizedBox(height: 12),
                              SelectableText(
                                paragraphs[i],
                                style: theme.textTheme.bodyLarge?.copyWith(
                                  fontSize: isShortStory ? 17 : 15.5,
                                  height: isShortStory ? 1.72 : 1.64,
                                  letterSpacing: 0.1,
                                  color: colors.onSurface,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                  ],
                ),
              );

          Widget buildStoryFooter() => Container(
                height: 58,
                padding: const EdgeInsets.symmetric(horizontal: 20),
                decoration: BoxDecoration(
                  color: colors.surfaceContainer,
                  border: Border(top: BorderSide(color: colors.outlineVariant.withValues(alpha: 0.55))),
                ),
                child: Row(
                  children: [
                    Icon(Icons.short_text_rounded, size: 15, color: colors.onSurfaceVariant),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        [
                          '${p.wordCount} words',
                          if (sentenceCount > 0) '$sentenceCount ${sentenceCount == 1 ? 'sentence' : 'sentences'}',
                          '~$readMin min read',
                        ].join(' · '),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.labelMedium?.copyWith(
                          color: colors.onSurfaceVariant,
                          fontWeight: FontWeight.w600,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    StatusChip(
                      p.isActive ? 'Active' : 'Inactive',
                      tone: p.isActive ? StatusTone.good : StatusTone.neutral,
                      shrink: true,
                    ),
                  ],
                ),
              );

          Widget buildStoryCard({double? fixedHeight}) {
            final card = Material(
              color: colors.surfaceContainerLow,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(BasaRadius.large),
                side: BorderSide(color: colors.outlineVariant.withValues(alpha: 0.7)),
              ),
              clipBehavior: Clip.antiAlias,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: fixedHeight != null ? MainAxisSize.max : MainAxisSize.min,
                children: [
                  _PassageBookCover(
                    passage: p,
                    testTypeLabel: p.testType == null ? null : _testTypeLabel(p.testType!),
                    readMinutes: readMin,
                    height: 116,
                    showHeroTitle: true,
                  ),
                  if (fixedHeight != null)
                    Expanded(
                      child: LayoutBuilder(
                        builder: (context, bodyBox) {
                          final minSheet = (bodyBox.maxHeight - 32 - (hasMotivation ? 92 : 0))
                              .clamp(120.0, 320.0);
                          return Scrollbar(
                            controller: _storyScrollController,
                            child: SingleChildScrollView(
                              controller: _storyScrollController,
                              child: buildStoryBody(minSheetHeight: minSheet),
                            ),
                          );
                        },
                      ),
                    )
                  else
                    buildStoryBody(),
                  buildStoryFooter(),
                ],
              ),
            );
            if (fixedHeight == null) return card;
            return SizedBox(height: fixedHeight, child: card);
          }

          Widget buildQuestionHeader() => Container(
                padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 11),
                decoration: BoxDecoration(
                  color: colors.surfaceContainer,
                  border: Border(bottom: BorderSide(color: colors.outlineVariant.withValues(alpha: 0.55))),
                ),
                child: Wrap(
                  spacing: 10,
                  runSpacing: 6,
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.quiz_outlined, size: 17, color: colors.primary),
                        const SizedBox(width: 8),
                        Text(
                          'Questions (${questions.length})',
                          style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w800),
                        ),
                      ],
                    ),
                    if (editor != null)
                      FilledButton.icon(
                        onPressed: () => _after(editor.addQuestion(context, p)),
                        style: FilledButton.styleFrom(
                          backgroundColor: colors.primaryContainer,
                          foregroundColor: colors.onPrimaryContainer,
                          side: BorderSide(color: colors.primary.withValues(alpha: 0.4)),
                          minimumSize: const Size(0, 34),
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                        ),
                        icon: const Icon(Icons.add_rounded, size: 16),
                        label: const Text('Add question'),
                      ),
                  ],
                ),
              );

          Widget buildQuestionBody() => Padding(
                padding: const EdgeInsets.fromLTRB(18, 14, 18, 16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          'Question ${safeIndex + 1} of ${questions.length}',
                          style: theme.textTheme.labelMedium?.copyWith(
                            fontWeight: FontWeight.w800,
                            color: colors.onSurface,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                        Text(
                          'Answer key: ${activeQuestion!.answerKey.toUpperCase()}',
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: colors.tertiary,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(4),
                      child: LinearProgressIndicator(
                        value: (safeIndex + 1) / questions.length,
                        minHeight: 4,
                        backgroundColor: colors.surfaceContainerHighest,
                        color: colors.primary,
                      ),
                    ),
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        for (var i = 0; i < questions.length; i++)
                          _ContentQuestionStepPill(
                            key: ValueKey<String>('content-q-step-${i + 1}'),
                            number: i + 1,
                            active: i == safeIndex,
                            onTap: () => setState(() => _questionIndex = i),
                          ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    Divider(height: 1, color: colors.outlineVariant.withValues(alpha: 0.45)),
                    const SizedBox(height: 14),
                    AnimatedSwitcher(
                      duration: const Duration(milliseconds: 160),
                      child: KeyedSubtree(
                        key: ValueKey<int>(activeQuestion.id ?? safeIndex),
                        child: _QuestionKeyCard(
                          question: activeQuestion,
                          onDelete: editor == null
                              ? null
                              : () => _after(editor.deleteQuestion(context, activeQuestion)),
                        ),
                      ),
                    ),
                  ],
                ),
              );

          Widget buildQuestionFooter() => Container(
                height: 58,
                padding: const EdgeInsets.symmetric(horizontal: 18),
                decoration: BoxDecoration(
                  color: colors.surfaceContainer,
                  border: Border(top: BorderSide(color: colors.outlineVariant.withValues(alpha: 0.55))),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: safeIndex > 0 ? () => setState(() => _questionIndex = safeIndex - 1) : null,
                        icon: const Icon(Icons.arrow_back_rounded, size: 16),
                        label: const Text('Previous'),
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size(0, 38),
                          padding: const EdgeInsets.symmetric(horizontal: 10),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: FilledButton.icon(
                        onPressed: safeIndex + 1 < questions.length
                            ? () => setState(() => _questionIndex = safeIndex + 1)
                            : null,
                        iconAlignment: IconAlignment.end,
                        icon: const Icon(Icons.arrow_forward_rounded, size: 16),
                        label: const Text('Next'),
                        style: FilledButton.styleFrom(
                          backgroundColor: colors.primaryContainer,
                          foregroundColor: colors.onPrimaryContainer,
                          side: BorderSide(color: colors.primary.withValues(alpha: 0.45)),
                          minimumSize: const Size(0, 38),
                          padding: const EdgeInsets.symmetric(horizontal: 10),
                        ),
                      ),
                    ),
                  ],
                ),
              );

          Widget buildQuestionDeck({double? fixedHeight}) {
            final card = Material(
              color: colors.surfaceContainerLow,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(BasaRadius.large),
                side: BorderSide(color: colors.outlineVariant.withValues(alpha: 0.7)),
              ),
              clipBehavior: Clip.antiAlias,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: fixedHeight != null ? MainAxisSize.max : MainAxisSize.min,
                children: [
                  buildQuestionHeader(),
                  if (activeQuestion == null)
                    Expanded(
                      flex: fixedHeight != null ? 1 : 0,
                      child: const Center(
                        child: Padding(
                          padding: EdgeInsets.all(24),
                          child: EmptyNote('No comprehension questions yet.', icon: Icons.quiz_outlined),
                        ),
                      ),
                    )
                  else ...[
                    if (fixedHeight != null)
                      Expanded(
                        child: Scrollbar(
                          controller: _questionScrollController,
                          child: SingleChildScrollView(
                            controller: _questionScrollController,
                            child: buildQuestionBody(),
                          ),
                        ),
                      )
                    else
                      buildQuestionBody(),
                    buildQuestionFooter(),
                  ],
                ],
              ),
            );
            if (fixedHeight == null) return card;
            return SizedBox(height: fixedHeight, child: card);
          }

          return LayoutBuilder(
            builder: (context, constraints) {
              // Desktop: consistent, even-height 2-column book spread (same balanced height across
              // short and long passages; long stories scroll smoothly inside without breaking parity).
              if (constraints.maxWidth >= 920 && constraints.maxHeight >= 480) {
                final spreadHeight = (constraints.maxHeight - 72).clamp(430.0, 520.0);
                return Align(
                  alignment: const Alignment(0, -0.18),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 1140),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (!p.wordCountMatches) ...[
                            NoticeBanner(
                              'Note: the text has ${p.words.length} words; the saved count says ${p.wordCount}.',
                              icon: Icons.warning_amber_outlined,
                            ),
                            const SizedBox(height: 12),
                          ],
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(flex: 56, child: buildStoryCard(fixedHeight: spreadHeight)),
                              const SizedBox(width: 16),
                              Expanded(flex: 44, child: buildQuestionDeck(fixedHeight: spreadHeight)),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              }

              // Phone / compact: concise single-column flow.
              return PageBody(
                maxWidth: 960,
                children: [
                  if (!p.wordCountMatches)
                    NoticeBanner(
                      'Note: the text has ${p.words.length} words; the saved count says ${p.wordCount}.',
                      icon: Icons.warning_amber_outlined,
                    ),
                  buildStoryCard(),
                  buildQuestionDeck(),
                ],
              );
            },
          );
        },
      ),
    );
  }
}

class _ContentQuestionStepPill extends StatelessWidget {
  final int number;
  final bool active;
  final VoidCallback onTap;

  const _ContentQuestionStepPill({
    super.key,
    required this.number,
    required this.active,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Material(
      color: active ? colors.primary : colors.surfaceContainerLowest,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: BorderSide(
          color: active ? colors.primary : colors.outlineVariant.withValues(alpha: 0.75),
          width: active ? 1.5 : 1,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
          child: Text(
            '$number',
            style: theme.textTheme.labelMedium?.copyWith(
              color: active ? colors.onPrimary : colors.onSurfaceVariant,
              fontWeight: FontWeight.w800,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ),
      ),
    );
  }
}

class _QuestionKeyCard extends StatelessWidget {
  final PhilIriQuestion question;
  final VoidCallback? onDelete;

  const _QuestionKeyCard({required this.question, this.onDelete});

  String? _typeLabel(PhilIriQuestionType? t) => switch (t) {
        PhilIriQuestionType.literal => 'Literal',
        PhilIriQuestionType.inferential => 'Inferential',
        PhilIriQuestionType.critical => 'Critical',
        null => null,
      };

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final q = question;
    final typeLabel = _typeLabel(q.questionType);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                color: colors.primaryContainer,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Text(
                'Q${q.questionNo}',
                style: theme.textTheme.labelSmall?.copyWith(
                  color: colors.onPrimaryContainer,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            if (typeLabel != null) ...[
              const SizedBox(width: 6),
              StatusChip(typeLabel, tone: StatusTone.neutral, shrink: true),
            ],
            const Spacer(),
            if (onDelete != null)
              IconButton(
                tooltip: 'Delete question',
                visualDensity: VisualDensity.compact,
                onPressed: onDelete,
                icon: Icon(Icons.delete_outline_rounded, size: 18, color: colors.error),
              ),
          ],
        ),
        const SizedBox(height: 10),
        Text(
          q.prompt,
          style: theme.textTheme.titleMedium?.copyWith(
            fontWeight: FontWeight.w700,
            height: 1.4,
          ),
        ),
        const SizedBox(height: 12),
        for (var i = 0; i < q.choices.length; i++) ...[
          if (i > 0) const SizedBox(height: 8),
          () {
            final letter = String.fromCharCode(97 + i);
            final isKey = letter == q.answerKey.toLowerCase();
            return Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                color: isKey ? colors.tertiary.withValues(alpha: 0.14) : colors.surfaceContainer,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: isKey ? colors.tertiary.withValues(alpha: 0.65) : colors.outlineVariant.withValues(alpha: 0.45),
                ),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 24,
                    height: 24,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: isKey ? colors.tertiary : colors.surfaceContainerHighest,
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(
                      letter.toUpperCase(),
                      style: theme.textTheme.labelSmall?.copyWith(
                        fontWeight: FontWeight.w800,
                        color: isKey ? colors.onTertiary : colors.onSurfaceVariant,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      q.choices[i],
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: isKey ? colors.onSurface : colors.onSurfaceVariant,
                        fontWeight: isKey ? FontWeight.w700 : FontWeight.w400,
                        height: 1.35,
                      ),
                    ),
                  ),
                  if (isKey) ...[
                    const SizedBox(width: 8),
                    Icon(Icons.check_circle_rounded, size: 18, color: colors.tertiary),
                  ],
                ],
              ),
            );
          }(),
        ],
      ],
    );
  }
}

// ---- Generative Illustrated Book Covers (100% offline, theme-harmonized) ----

enum _BookCoverMotif { waves, orbital, arches, sunbeams }

class _BookCoverPalette {
  final Color bgStart;
  final Color bgEnd;
  final Color accent;
  final Color ink;
  final _BookCoverMotif motif;

  const _BookCoverPalette({
    required this.bgStart,
    required this.bgEnd,
    required this.accent,
    required this.ink,
    required this.motif,
  });

  static _BookCoverPalette forSeed(ColorScheme cs, Brightness brightness, int seed, {bool inactive = false}) {
    final dark = brightness == Brightness.dark;
    if (inactive) {
      return _BookCoverPalette(
        bgStart: cs.surfaceContainerHigh,
        bgEnd: cs.surfaceContainerHighest,
        accent: cs.onSurfaceVariant,
        ink: cs.onSurfaceVariant,
        motif: _BookCoverMotif.values[seed.abs() % _BookCoverMotif.values.length],
      );
    }

    // Six distinct, curated editorial book-cover palettes derived strictly from
    // the active ColorScheme so both light & dark modes stay harmonized.
    final variant = seed.abs() % 6;
    final motif = _BookCoverMotif.values[(seed.abs() ~/ 3) % _BookCoverMotif.values.length];

    if (dark) {
      return switch (variant) {
        // 0: Deep Emerald Botanical
        0 => _BookCoverPalette(
            bgStart: Color.lerp(cs.primaryContainer, cs.surface, 0.15)!,
            bgEnd: Color.lerp(cs.primary, cs.surface, 0.72)!,
            accent: cs.primary,
            ink: cs.onPrimaryContainer,
            motif: motif,
          ),
        // 1: Terracotta Storyteller
        1 => _BookCoverPalette(
            bgStart: Color.lerp(cs.secondaryContainer, cs.surface, 0.12)!,
            bgEnd: Color.lerp(cs.secondary, cs.surface, 0.75)!,
            accent: cs.secondary,
            ink: cs.onSecondaryContainer,
            motif: motif,
          ),
        // 2: Ocean Teal Lagoon
        2 => _BookCoverPalette(
            bgStart: Color.lerp(cs.tertiary, cs.surface, 0.72)!,
            bgEnd: Color.lerp(cs.primaryContainer, cs.surface, 0.25)!,
            accent: cs.tertiary,
            ink: cs.onSurface,
            motif: motif,
          ),
        // 3: Twilight Amber & Pine
        3 => _BookCoverPalette(
            bgStart: Color.lerp(cs.primaryContainer, cs.secondaryContainer, 0.45)!,
            bgEnd: Color.lerp(cs.surfaceContainerHighest, cs.primaryContainer, 0.4)!,
            accent: Color.lerp(cs.primary, cs.secondary, 0.45)!,
            ink: cs.onSurface,
            motif: motif,
          ),
        // 4: Deep Mint Horizon
        4 => _BookCoverPalette(
            bgStart: Color.lerp(cs.surfaceContainerHighest, cs.tertiary, 0.22)!,
            bgEnd: Color.lerp(cs.primaryContainer, cs.surface, 0.18)!,
            accent: cs.primary,
            ink: cs.onPrimaryContainer,
            motif: motif,
          ),
        // 5: Warm Dusk Clay
        _ => _BookCoverPalette(
            bgStart: Color.lerp(cs.secondaryContainer, cs.primaryContainer, 0.35)!,
            bgEnd: Color.lerp(cs.secondary, cs.surface, 0.78)!,
            accent: cs.secondary,
            ink: cs.onSecondaryContainer,
            motif: motif,
          ),
      };
    }

    // Light mode: rich editorial book covers (warm paper-and-ink tones).
    return switch (variant) {
      0 => _BookCoverPalette(
          bgStart: Color.lerp(cs.primaryContainer, cs.primary, 0.14)!,
          bgEnd: Color.lerp(cs.primaryContainer, cs.surface, 0.25)!,
          accent: cs.primary,
          ink: cs.onPrimaryContainer,
          motif: motif,
        ),
      1 => _BookCoverPalette(
          bgStart: Color.lerp(cs.secondaryContainer, cs.secondary, 0.12)!,
          bgEnd: Color.lerp(cs.secondaryContainer, cs.surface, 0.3)!,
          accent: cs.secondary,
          ink: cs.onSecondaryContainer,
          motif: motif,
        ),
      2 => _BookCoverPalette(
          bgStart: Color.lerp(cs.tertiary, cs.surface, 0.80)!,
          bgEnd: Color.lerp(cs.primaryContainer, cs.surface, 0.25)!,
          accent: cs.tertiary,
          ink: cs.onPrimaryContainer,
          motif: motif,
        ),
      3 => _BookCoverPalette(
          bgStart: Color.lerp(cs.primaryContainer, cs.secondaryContainer, 0.5)!,
          bgEnd: Color.lerp(cs.surfaceContainerHigh, cs.primaryContainer, 0.45)!,
          accent: cs.primary,
          ink: cs.onSurface,
          motif: motif,
        ),
      4 => _BookCoverPalette(
          bgStart: Color.lerp(cs.primary, cs.surface, 0.78)!,
          bgEnd: Color.lerp(cs.tertiary, cs.surface, 0.86)!,
          accent: cs.primary,
          ink: cs.onPrimaryContainer,
          motif: motif,
        ),
      _ => _BookCoverPalette(
          bgStart: Color.lerp(cs.secondaryContainer, cs.surface, 0.18)!,
          bgEnd: Color.lerp(cs.primaryContainer, cs.surface, 0.45)!,
          accent: cs.secondary,
          ink: cs.onSecondaryContainer,
          motif: motif,
        ),
    };
  }
}

int _coverSeed(String title, int? grade) {
  var hash = (grade ?? 3) * 31;
  for (final code in title.codeUnits) {
    hash = (hash * 37 + code) & 0x7fffffff;
  }
  return hash;
}

IconData _passageCoverIcon(String title, String body) {
  final haystack = '$title ${body.length > 140 ? body.substring(0, 140) : body}'.toLowerCase();
  bool hasAny(List<String> words) => words.any(haystack.contains);

  if (hasAny(['robot', 'ai ', 'artificial intelligence', 'computer', 'tech', 'tesla', 'machine'])) {
    return Icons.smart_toy_outlined;
  }
  if (hasAny(['coral', 'reef', 'ocean', 'sea', 'river', 'water', 'fish', 'boat', 'island', 'beach'])) {
    return Icons.water_rounded;
  }
  if (hasAny(['planet', 'asteroid', 'solar', 'space', 'star', 'sky', 'moon', 'flying rocks', 'comet'])) {
    return Icons.public_rounded;
  }
  if (hasAny(['jeepney', 'bus', 'car', 'train', 'trip', 'travel', 'road', 'driver'])) {
    return Icons.directions_bus_outlined;
  }
  if (hasAny(['dream', 'sleep', 'night', 'nap', 'bed', 'moonlight'])) {
    return Icons.nights_stay_outlined;
  }
  if (hasAny(['social media', 'communication', 'phone', 'internet', 'message', 'online'])) {
    return Icons.forum_outlined;
  }
  if (hasAny(['cat', 'dog', 'pet', 'lizard', 'gecko', 'bird', 'heron', 'duck', 'animal', 'frog', 'butterfly'])) {
    return Icons.pets_rounded;
  }
  if (hasAny(['tree', 'leaf', 'leaves', 'garden', 'plant', 'flower', 'forest', 'farm', 'mango', 'seed'])) {
    return Icons.eco_outlined;
  }
  if (hasAny(['school', 'education', 'university', 'professor', 'teacher', 'class', 'study', 'learn'])) {
    return Icons.school_outlined;
  }
  if (hasAny(['good deed', 'kind', 'help', 'friend', 'family', 'mother', 'father', 'love', 'care'])) {
    return Icons.volunteer_activism_outlined;
  }
  if (hasAny(['sun', 'hot day', 'weather', 'rain', 'wind', 'storm'])) {
    return Icons.wb_sunny_outlined;
  }
  return Icons.auto_stories_rounded;
}

/// Vertical mini booklet cover thumbnail used on the Library Shelf (Level 1).
class _MiniBookletCover extends StatelessWidget {
  final String title;
  final String? gradeSpan;
  final bool active;
  final bool prescribed;

  const _MiniBookletCover({
    required this.title,
    required this.gradeSpan,
    required this.active,
    required this.prescribed,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = _BookCoverPalette.forSeed(
      theme.colorScheme,
      theme.brightness,
      _coverSeed(title, prescribed ? 4 : 7),
      inactive: !active,
    );

    return Container(
      width: 72,
      height: 98,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: palette.accent.withValues(alpha: active ? 0.45 : 0.2)),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [palette.bgStart, palette.bgEnd],
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: Stack(
        children: [
          Positioned.fill(
            child: CustomPaint(
              painter: _BookCoverPainter(palette: palette, compact: true),
            ),
          ),
          // Bookbinding spine crease
          Positioned(
            left: 0,
            top: 0,
            bottom: 0,
            width: 8,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.14),
                border: Border(right: BorderSide(color: Colors.white.withValues(alpha: 0.12), width: 1)),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 8, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  active ? Icons.auto_stories_rounded : Icons.visibility_off_outlined,
                  size: 20,
                  color: palette.accent,
                ),
                const Spacer(),
                if (gradeSpan != null)
                  Text(
                    gradeSpan!.replaceAll('Grades ', 'G').replaceAll('Grade ', 'G'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.labelMedium?.copyWith(
                      fontWeight: FontWeight.w900,
                      color: palette.ink,
                    ),
                  )
                else
                  Text(
                    'BOOK',
                    style: theme.textTheme.labelSmall?.copyWith(
                      fontWeight: FontWeight.w800,
                      color: palette.ink,
                      letterSpacing: 0.6,
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Illustrated story cover used on Passage Catalog Cards (Level 2) and as the
/// Story Reader Hero Banner (Level 3). Ready to swap in a backend image later
/// while keeping this generative cover as an instant offline-first artwork.
class _PassageBookCover extends StatelessWidget {
  final PhilIriPassage passage;
  final String? testTypeLabel;
  final int readMinutes;
  final double height;
  final bool showHeroTitle;

  const _PassageBookCover({
    required this.passage,
    required this.testTypeLabel,
    required this.readMinutes,
    required this.height,
    this.showHeroTitle = false,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final p = passage;
    final palette = _BookCoverPalette.forSeed(
      colors,
      theme.brightness,
      _coverSeed(p.title, p.level),
      inactive: !p.isActive,
    );
    final emblem = _passageCoverIcon(p.title, p.body);
    final pillBg = colors.surface.withValues(alpha: theme.brightness == Brightness.dark ? 0.62 : 0.84);

    Widget badge(String text, {Color? fg, IconData? icon}) => Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          decoration: BoxDecoration(
            color: pillBg,
            borderRadius: BorderRadius.circular(999),
            border: Border.all(color: palette.accent.withValues(alpha: 0.25)),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (icon != null) ...[
                Icon(icon, size: 12, color: fg ?? colors.onSurface),
                const SizedBox(width: 4),
              ],
              Text(
                text,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.labelSmall?.copyWith(
                  color: fg ?? colors.onSurface,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 0.2,
                ),
              ),
            ],
          ),
        );

    return SizedBox(
      height: height,
      child: Stack(
        fit: StackFit.expand,
        children: [
          // Base editorial gradient
          DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [palette.bgStart, palette.bgEnd],
              ),
            ),
          ),
          // Procedural storybook vector motif
          CustomPaint(
            painter: _BookCoverPainter(palette: palette),
          ),
          // Left bookbinding spine crease
          Positioned(
            left: 0,
            top: 0,
            bottom: 0,
            width: 11,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: theme.brightness == Brightness.dark ? 0.24 : 0.08),
                border: Border(
                  right: BorderSide(
                    color: Colors.white.withValues(alpha: theme.brightness == Brightness.dark ? 0.1 : 0.35),
                    width: 1,
                  ),
                ),
              ),
            ),
          ),
          // Topic-aware center/right illustration medallion
          Positioned(
            right: showHeroTitle ? 18 : 18,
            bottom: showHeroTitle ? 14 : 14,
            child: Container(
              width: showHeroTitle ? 50 : 56,
              height: showHeroTitle ? 50 : 56,
              decoration: BoxDecoration(
                color: pillBg,
                shape: BoxShape.circle,
                border: Border.all(color: palette.accent.withValues(alpha: 0.45), width: 1.5),
              ),
              alignment: Alignment.center,
              child: Icon(
                emblem,
                size: showHeroTitle ? 24 : 26,
                color: palette.accent,
              ),
            ),
          ),
          // Overlay metadata & optional hero title
          Padding(
            padding: EdgeInsets.fromLTRB(22, showHeroTitle ? 10 : 12, 14, showHeroTitle ? 10 : 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  children: [
                    if (p.level != null) badge('Grade ${p.level}', fg: palette.accent),
                    if (p.setCode != null) badge('Set ${p.setCode}'),
                    if (testTypeLabel != null) badge(testTypeLabel!),
                    if (showHeroTitle) badge('${p.wordCount} words · ~$readMinutes min'),
                    if (!p.isActive) badge('Inactive', fg: colors.error, icon: Icons.visibility_off_outlined),
                  ],
                ),
                if (showHeroTitle)
                  Padding(
                    padding: const EdgeInsets.only(right: 68),
                    child: Text(
                      p.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w900,
                        color: palette.ink,
                        height: 1.2,
                      ),
                    ),
                  )
                else
                  Padding(
                    padding: const EdgeInsets.only(right: 72),
                    child: Text(
                      p.level != null ? 'GRADE ${p.level} READER' : 'READING PASSAGE',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: palette.ink.withValues(alpha: 0.8),
                        fontWeight: FontWeight.w800,
                        letterSpacing: 1.1,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _BookCoverPainter extends CustomPainter {
  final _BookCoverPalette palette;
  final bool compact;

  const _BookCoverPainter({required this.palette, this.compact = false});

  @override
  void paint(Canvas canvas, Size size) {
    final softFill = Paint()
      ..color = palette.accent.withValues(alpha: compact ? 0.16 : 0.13)
      ..style = PaintingStyle.fill;
    final linePaint = Paint()
      ..color = palette.accent.withValues(alpha: compact ? 0.24 : 0.20)
      ..style = PaintingStyle.stroke
      ..strokeWidth = compact ? 1.0 : 1.4;

    switch (palette.motif) {
      case _BookCoverMotif.waves:
        final backWave = Path()
          ..moveTo(0, size.height * 0.62)
          ..quadraticBezierTo(size.width * 0.28, size.height * 0.38, size.width * 0.58, size.height * 0.60)
          ..quadraticBezierTo(size.width * 0.82, size.height * 0.78, size.width, size.height * 0.48)
          ..lineTo(size.width, size.height)
          ..lineTo(0, size.height)
          ..close();
        canvas.drawPath(backWave, softFill);

        final frontWave = Path()
          ..moveTo(0, size.height * 0.82)
          ..quadraticBezierTo(size.width * 0.35, size.height * 0.58, size.width * 0.72, size.height * 0.80)
          ..quadraticBezierTo(size.width * 0.88, size.height * 0.90, size.width, size.height * 0.74);
        canvas.drawPath(frontWave, linePaint);

      case _BookCoverMotif.orbital:
        final center = Offset(size.width * 0.82, size.height * 0.36);
        canvas.drawCircle(center, size.height * 0.48, softFill);
        canvas.drawCircle(center, size.height * 0.66, linePaint);
        canvas.drawCircle(center, size.height * 0.90, linePaint);
        canvas.drawCircle(Offset(size.width * 0.25, size.height * 0.78), compact ? 4 : 6, softFill);

      case _BookCoverMotif.arches:
        final archW = size.width * 0.36;
        final rect1 = Rect.fromLTWH(size.width * 0.54, size.height * 0.22, archW, size.height * 1.1);
        final rect2 = Rect.fromLTWH(size.width * 0.74, size.height * 0.42, archW, size.height * 0.95);
        canvas.drawRRect(RRect.fromRectAndRadius(rect1, Radius.circular(archW / 2)), softFill);
        canvas.drawRRect(RRect.fromRectAndRadius(rect2, Radius.circular(archW / 2)), linePaint);

      case _BookCoverMotif.sunbeams:
        final origin = Offset(size.width * 0.86, size.height * 0.16);
        canvas.drawCircle(origin, size.height * 0.32, softFill);
        for (var i = 0; i < 5; i++) {
          final dy = size.height * (0.25 + i * 0.20);
          canvas.drawLine(origin, Offset(size.width * 0.15, dy), linePaint);
        }
    }
  }

  @override
  bool shouldRepaint(covariant _BookCoverPainter oldDelegate) =>
      oldDelegate.palette.bgStart != palette.bgStart ||
      oldDelegate.palette.accent != palette.accent ||
      oldDelegate.palette.motif != palette.motif ||
      oldDelegate.compact != compact;
}
