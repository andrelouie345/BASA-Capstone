// lib/ui/dashboard/reminders_screen.dart
// Reminders (docs/handoff/screens/dashboard.md, M1-06 & M1-13):
// Electric Calm bento-grid layout for coordinator/admin and tutor reminders:
// compact top-right school-year picker, equal-height 4-card KPI strip,
// category tabs with live counts, section/class dropdown, instrument filter,
// live search, 2-column desktop bento notice cards with target-tick progress
// bars, expandable learner pills, and 6-per-page pagination.
import 'package:flutter/material.dart';

import '../../core/models/aral_class.dart';
import '../../core/models/assessment_calendar.dart' show CalendarInstrument;
import '../../core/models/report_setting.dart' show thresholdPercent;
import '../../core/models/school.dart';
import '../../core/models/section.dart';
import '../../viewmodels/nla_report_viewmodel.dart' show progressPercent;
import '../../viewmodels/reminder_viewmodel.dart';
import '../aral/classes_screen.dart';
import '../common/pickers.dart';
import '../common/screen_kit.dart';
import '../common/signed_in_user.dart';
import '../theme/basa_theme.dart';
import 'dashboard_bento.dart';

/// Category tabs for Coordinator / Admin reminders.
enum CoordReminderCategory {
  all('All', Icons.dashboard_customize_outlined),
  roundDeadlines('Round Deadlines', Icons.event_note_outlined),
  waitingForClass('Waiting for Class', Icons.hourglass_top_rounded),
  classNotices('Class Notices', Icons.groups_outlined),
  noImprovement('No Improvement', Icons.trending_down_rounded);

  final String label;
  final IconData icon;
  const CoordReminderCategory(this.label, this.icon);
}

/// Category tabs for Tutor reminders.
enum TutorReminderCategory {
  all('All', Icons.dashboard_customize_outlined),
  assessments('Assessments', Icons.fact_check_outlined),
  checkinsIrip('Check-ins & IRIP', Icons.checklist_rounded),
  classActivity('Class Activity', Icons.hourglass_empty_rounded),
  noImprovement('No Improvement', Icons.trending_down_rounded);

  final String label;
  final IconData icon;
  const TutorReminderCategory(this.label, this.icon);
}

enum ReminderSortOrder {
  mostLearners('Most learners'),
  className('Class name');

  final String label;
  const ReminderSortOrder(this.label);
}

const List<String> kReminderInstrumentFilters = ['All', 'CRLA', 'Phil-IRI', 'ARAL'];
const String _allTargetsOption = 'All sections & classes';

class RemindersScreen extends StatefulWidget {
  const RemindersScreen({super.key});

  @override
  State<RemindersScreen> createState() => _RemindersScreenState();
}

class _RemindersScreenState extends State<RemindersScreen> {
  String? _year;
  int _reload = 0;

  @override
  Widget build(BuildContext context) {
    final me = vmsOf(context).auth.currentUser;
    final coordinator = me != null && isAdminOrCoordinator(me);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Reminders'),
        actions: [
          if (_year != null)
            IconButton(
              tooltip: 'Refresh reminders',
              icon: const Icon(Icons.refresh_rounded),
              onPressed: () => setState(() => _reload++),
            ),
        ],
      ),
      body: PageBody(
        maxWidth: 1220,
        children: [
          _RemindersTopHeader(
            userName: me?.fullName,
            roleTitle: coordinator ? 'Assessment & ARAL Alerts' : 'Tutor Reminders & Alerts',
            year: _year,
            onYearChanged: (y) => setState(() => _year = y),
          ),
          if (_year != null && me != null)
            coordinator
                ? LoadView<({List<SchoolReminders> schools, Map<int, School> schoolMap})>(
                    where: 'RemindersScreen',
                    reloadKey: '$_year-$_reload',
                    loadingLabel: 'Loading reminders and ARAL notices…',
                    load: (vms) async {
                      final schools = await vms.reminders.coordinatorReminders(me.schoolId, _year!);
                      Map<int, School> map = const {};
                      try {
                        map = {
                          for (final s in await vms.school.localSchools())
                            if (s.id != null) s.id!: s,
                        };
                      } catch (_) {}
                      return (schools: schools, schoolMap: map);
                    },
                    builder: (context, data, _) => _CoordinatorRemindersView(
                      schools: data.schools,
                      schoolMap: data.schoolMap,
                      year: _year!,
                    ),
                  )
                : LoadView<TutorReminders>(
                    where: 'RemindersScreen.tutor',
                    reloadKey: '$_year-$_reload',
                    loadingLabel: 'Loading your reminders…',
                    load: (vms) => vms.reminders.tutorReminders(me.id, _year!),
                    builder: (context, t, _) => _TutorRemindersView(reminders: t),
                  )
          else if (_year == null)
            const EmptyNote('Pick a school year to see its reminders.', icon: Icons.notifications_none),
        ],
      ),
    );
  }
}

// ---- Top Header (Title + compact top-right School year picker) ----

class _RemindersTopHeader extends StatelessWidget {
  final String? userName;
  final String roleTitle;
  final String? year;
  final ValueChanged<String?> onYearChanged;

  const _RemindersTopHeader({
    required this.userName,
    required this.roleTitle,
    required this.year,
    required this.onYearChanged,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final subtitle = userName == null || userName!.trim().isEmpty ? roleTitle : '$roleTitle · $userName';
    return LayoutBuilder(
      builder: (context, c) {
        final picker = SizedBox(
          width: c.maxWidth >= 520 ? 210 : c.maxWidth,
          child: SchoolYearPicker(value: year, onChanged: onYearChanged),
        );
        if (c.maxWidth < 520) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                subtitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.labelLarge?.copyWith(color: colors.onSurfaceVariant),
              ),
              const SizedBox(height: 8),
              picker,
            ],
          );
        }
        return Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Expanded(
              child: Text(
                subtitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.titleMedium?.copyWith(color: colors.onSurfaceVariant),
              ),
            ),
            const SizedBox(width: 12),
            picker,
          ],
        );
      },
    );
  }
}

// ---- Normalized Notice Entry Model for Coordinator View ----

class _CoordNoticeEntry {
  final int schoolId;
  final String schoolName;
  final String hierarchy;
  final CoordReminderCategory category;
  final String instrumentLabel; // 'CRLA', 'Phil-IRI', or 'ARAL'
  final String badgeText;
  final StatusTone tone;
  final IconData icon;
  final String title;
  final String message;
  final double? doneThreshold;
  final List<SectionCompletion> belowSections;
  final List<ReminderLearner> learners;
  final AralClass? aralClass;
  final List<String> targetLabels; // section or class labels for dropdown filtering

  const _CoordNoticeEntry({
    required this.schoolId,
    required this.schoolName,
    required this.hierarchy,
    required this.category,
    required this.instrumentLabel,
    required this.badgeText,
    required this.tone,
    required this.icon,
    required this.title,
    required this.message,
    this.doneThreshold,
    this.belowSections = const [],
    this.learners = const [],
    this.aralClass,
    this.targetLabels = const [],
  });
}

String _sectionCleanLabel(Section s) => 'Grade ${s.gradeLevel} · ${s.sectionName}';
String _aralClassCleanLabel(AralClass c) => '${c.className} · Grade ${c.gradeLevel}';

/// Strips redundant leading `Class "<name>": ` or `Class "<name>" ` from a message
/// when the card title already displays the class name.
String _cleanClassMessage(String message, AralClass? aralClass) {
  if (aralClass == null) return message;
  final code = RegExp.escape(aralClass.className);
  final colonPrefix = RegExp('^Class\\s+"$code"\\s*:\\s*', caseSensitive: false);
  final match = colonPrefix.firstMatch(message);
  if (match != null) {
    final rest = message.substring(match.end).trim();
    if (rest.isNotEmpty) {
      return '${rest[0].toUpperCase()}${rest.substring(1)}';
    }
  }
  return message;
}

/// Counts how many learners in [learners] have `Same`, `Down`, or `Check-in` reasons,
/// returning a concise triage subtitle for No Improvement notices.
({int same, int down, int checkin, String subtitle}) _noImprovementTriage(
  List<ReminderLearner> learners,
  String fallbackMessage,
  AralClass? aralClass,
) {
  var same = 0;
  var down = 0;
  var checkin = 0;
  for (final l in learners) {
    final lower = [for (final r in l.reasons) r.toLowerCase()];
    final hasDown = lower.any((r) => r.startsWith('down'));
    final hasSame = lower.any((r) => r.startsWith('same'));
    final hasCheckin = lower.any((r) => r.startsWith('check-in'));
    if (hasDown) {
      down++;
    } else if (hasSame) {
      same++;
    } else if (hasCheckin) {
      checkin++;
    }
  }
  final parts = <String>[
    if (same > 0) '$same same',
    if (down > 0) '$down down',
    if (checkin > 0) '$checkin check-in',
  ];
  final cleanMsg = _cleanClassMessage(fallbackMessage, aralClass);
  final breakdown = parts.join(' · ');
  final subtitle = breakdown.isEmpty ? cleanMsg : '$breakdown · $cleanMsg';
  return (same: same, down: down, checkin: checkin, subtitle: subtitle);
}

// ---- Coordinator / Admin Reminders View ----

class _CoordinatorRemindersView extends StatefulWidget {
  final List<SchoolReminders> schools;
  final Map<int, School> schoolMap;
  final String year;

  const _CoordinatorRemindersView({
    required this.schools,
    required this.schoolMap,
    required this.year,
  });

  @override
  State<_CoordinatorRemindersView> createState() => _CoordinatorRemindersViewState();
}

class _CoordinatorRemindersViewState extends State<_CoordinatorRemindersView> {
  static const _pageSize = 6;
  CoordReminderCategory _category = CoordReminderCategory.all;
  String _instrument = 'All';
  String _targetFilter = _allTargetsOption;
  String _searchQuery = '';
  ReminderSortOrder _sortOrder = ReminderSortOrder.mostLearners;
  final Set<CoordReminderCategory> _collapsedCategories = {};
  int _page = 0;

  List<_CoordNoticeEntry> _buildAllEntries() {
    final out = <_CoordNoticeEntry>[];
    for (final s in widget.schools) {
      final schoolObj = widget.schoolMap[s.schoolId];
      final hierarchy = schoolObj == null ? '' : schoolHierarchyPath(schoolObj);

      for (final r in s.reminders) {
        final instLabel = r.instrument == CalendarInstrument.crla ? 'CRLA' : 'Phil-IRI';
        final (badge, tone, icon) = switch (r.kind) {
          ReminderKind.overdue => ('OVERDUE · ${r.days}D AGO', StatusTone.bad, Icons.warning_amber_rounded),
          ReminderKind.inProgress => (
            r.days == 0 ? 'CLOSES TODAY' : '${r.days} DAYS LEFT',
            r.days <= 14 ? StatusTone.bad : StatusTone.warn,
            Icons.event_note_outlined,
          ),
          ReminderKind.headsUp => ('OPENS IN ${r.days}D', StatusTone.neutral, Icons.upcoming_outlined),
        };
        final sectionTargets = [for (final b in r.below) _sectionCleanLabel(b.section)];
        out.add(
          _CoordNoticeEntry(
            schoolId: s.schoolId,
            schoolName: s.schoolName,
            hierarchy: hierarchy,
            category: CoordReminderCategory.roundDeadlines,
            instrumentLabel: instLabel,
            badgeText: badge,
            tone: tone,
            icon: icon,
            title: r.roundName,
            message: r.message,
            doneThreshold: r.doneThreshold,
            belowSections: r.below,
            targetLabels: sectionTargets,
          ),
        );
      }

      for (final n in s.aral) {
        final triage = n.kind == AralClassNoticeKind.noImprovement
            ? _noImprovementTriage(n.learners, n.message, n.aralClass)
            : null;
        final (cat, badge, tone, icon, title, msg) = switch (n.kind) {
          AralClassNoticeKind.noImprovement => (
            CoordReminderCategory.noImprovement,
            '${n.learners.length} flagged',
            StatusTone.bad,
            Icons.trending_down_rounded,
            n.aralClass != null ? _aralClassCleanLabel(n.aralClass!) : 'ARAL No Improvement',
            triage?.subtitle ?? _cleanClassMessage(n.message, n.aralClass),
          ),
          AralClassNoticeKind.waiting => (
            CoordReminderCategory.waitingForClass,
            '${n.learners.length} waiting',
            StatusTone.warn,
            Icons.hourglass_top_rounded,
            'Unplaced ARAL Learners',
            n.message,
          ),
          AralClassNoticeKind.noTutor => (
            CoordReminderCategory.classNotices,
            'NO TUTOR',
            StatusTone.bad,
            Icons.person_off_outlined,
            n.aralClass != null ? _aralClassCleanLabel(n.aralClass!) : 'ARAL Class Without Tutor',
            _cleanClassMessage(n.message, n.aralClass),
          ),
          AralClassNoticeKind.overMax => (
            CoordReminderCategory.classNotices,
            'OVER MAX',
            StatusTone.warn,
            Icons.group_add_outlined,
            n.aralClass != null ? _aralClassCleanLabel(n.aralClass!) : 'ARAL Class Over Maximum',
            _cleanClassMessage(n.message, n.aralClass),
          ),
          AralClassNoticeKind.underMin => (
            CoordReminderCategory.classNotices,
            'BELOW MIN',
            StatusTone.warn,
            Icons.group_remove_outlined,
            n.aralClass != null ? _aralClassCleanLabel(n.aralClass!) : 'ARAL Class Below Minimum',
            _cleanClassMessage(n.message, n.aralClass),
          ),
          AralClassNoticeKind.fewSessionsThisWeek => (
            CoordReminderCategory.classNotices,
            'LOW SESSIONS',
            StatusTone.warn,
            Icons.event_busy_outlined,
            n.aralClass != null ? _aralClassCleanLabel(n.aralClass!) : 'ARAL Weekly Sessions Below Target',
            _cleanClassMessage(n.message, n.aralClass),
          ),
          AralClassNoticeKind.programMismatch => (
            CoordReminderCategory.classNotices,
            'PROGRAM CHECK',
            StatusTone.warn,
            Icons.swap_horiz_rounded,
            'ARAL Program Mismatch',
            n.message,
          ),
          AralClassNoticeKind.otherGrade => (
            CoordReminderCategory.classNotices,
            'GRADE CHECK',
            StatusTone.warn,
            Icons.grade_outlined,
            'ARAL Cross-Grade Placement',
            n.message,
          ),
        };
        final targets = <String>[
          if (n.aralClass != null) _aralClassCleanLabel(n.aralClass!),
        ];
        out.add(
          _CoordNoticeEntry(
            schoolId: s.schoolId,
            schoolName: s.schoolName,
            hierarchy: hierarchy,
            category: cat,
            instrumentLabel: 'ARAL',
            badgeText: badge,
            tone: tone,
            icon: icon,
            title: title,
            message: msg,
            learners: n.learners,
            aralClass: n.aralClass,
            targetLabels: targets,
          ),
        );
      }
    }
    return out;
  }

  List<_CoordNoticeEntry> _sortEntries(List<_CoordNoticeEntry> list) {
    final sorted = [...list];
    sorted.sort((a, b) {
      final catCmp = a.category.index.compareTo(b.category.index);
      if (catCmp != 0) return catCmp;
      if (_sortOrder == ReminderSortOrder.mostLearners) {
        final countA = a.learners.isNotEmpty ? a.learners.length : a.belowSections.length;
        final countB = b.learners.isNotEmpty ? b.learners.length : b.belowSections.length;
        if (countA != countB) return countB.compareTo(countA);
        final downA = a.learners.where((l) => l.reasons.any((r) => r.toLowerCase().startsWith('down'))).length;
        final downB = b.learners.where((l) => l.reasons.any((r) => r.toLowerCase().startsWith('down'))).length;
        if (downA != downB) return downB.compareTo(downA);
      }
      return a.title.compareTo(b.title);
    });
    return sorted;
  }

  @override
  Widget build(BuildContext context) {
    final schools = widget.schools;
    if (schools.isEmpty) {
      return const EmptyNote('No reminders.', icon: Icons.notifications_none);
    }

    final allEntries = _buildAllEntries();
    final roundEntries = allEntries.where((e) => e.category == CoordReminderCategory.roundDeadlines).toList();
    final waitingEntries = allEntries.where((e) => e.category == CoordReminderCategory.waitingForClass).toList();
    final classEntries = allEntries.where((e) => e.category == CoordReminderCategory.classNotices).toList();
    final noImpEntries = allEntries.where((e) => e.category == CoordReminderCategory.noImprovement).toList();

    final sectionsBelowCount = roundEntries.fold<int>(0, (n, e) => n + e.belowSections.length);
    final waitingLearnersCount = waitingEntries.fold<int>(0, (n, e) => n + e.learners.length);
    final noImpLearnersCount = noImpEntries.fold<int>(0, (n, e) => n + e.learners.length);

    // Distinct section & ARAL class options for the dropdown.
    final distinctTargets = <String>{
      for (final e in allEntries) ...e.targetLabels,
    }.toList()..sort();
    final dropdownItems = <String>[_allTargetsOption, ...distinctTargets];
    final activeTarget = dropdownItems.contains(_targetFilter) ? _targetFilter : _allTargetsOption;

    int countForCategory(CoordReminderCategory c) => switch (c) {
      CoordReminderCategory.all => allEntries.length,
      CoordReminderCategory.roundDeadlines => roundEntries.length,
      CoordReminderCategory.waitingForClass => waitingEntries.length,
      CoordReminderCategory.classNotices => classEntries.length,
      CoordReminderCategory.noImprovement => noImpEntries.length,
    };

    final filtered = _sortEntries([
      for (final e in allEntries)
        if ((_category == CoordReminderCategory.all || e.category == _category) &&
            (_instrument == 'All' || e.instrumentLabel == _instrument) &&
            (activeTarget == _allTargetsOption || e.targetLabels.contains(activeTarget)) &&
            matchesSearch(_searchQuery, [
              e.schoolName,
              e.hierarchy,
              e.title,
              e.message,
              e.badgeText,
              ...e.targetLabels,
              for (final b in e.belowSections) '${b.section.gradeLevel} - ${b.section.sectionName}',
              for (final l in e.learners) ...[l.name, l.lrn, ...l.reasons],
              if (e.aralClass != null) e.aralClass!.className,
            ]))
          e,
    ]);

    final totalPages = filtered.isEmpty ? 1 : ((filtered.length - 1) ~/ _pageSize) + 1;
    final page = _page.clamp(0, totalPages - 1);
    final pageEntries = filtered.skip(page * _pageSize).take(_pageSize).toList();
    final pageGroups = <CoordReminderCategory, List<_CoordNoticeEntry>>{};
    for (final e in pageEntries) {
      (pageGroups[e.category] ??= []).add(e);
    }

    final singleSchool = schools.length == 1 ? schools.first : null;
    final singleSchoolModel = singleSchool == null ? null : widget.schoolMap[singleSchool.schoolId];
    final singleHierarchy = singleSchoolModel == null ? '' : schoolHierarchyPath(singleSchoolModel);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (singleSchool != null) ...[
          _IdentityBanner(
            title: singleSchool.schoolName,
            hierarchy: singleHierarchy,
            subtitle: 'Done target ${thresholdPercent(singleSchool.doneThreshold)} · School year ${widget.year}',
            trailingCount: allEntries.length,
          ),
          const SizedBox(height: 12),
        ] else ...[
          _IdentityBanner(
            title: 'Regional Reminders Overview',
            hierarchy: '${_plural(schools.length, 'school')} on this device',
            subtitle: 'School year ${widget.year}',
            trailingCount: allEntries.length,
          ),
          const SizedBox(height: 12),
        ],
        BentoGrid(
          desktopColumns: 4,
          tabletColumns: 2,
          phoneColumns: 1,
          children: [
            BentoKpiTile(
              surface: BentoSurface.hero,
              eyebrow: 'Total active alerts',
              value: '${allEntries.length}',
              subtitle: schools.length == 1
                  ? singleSchool!.schoolName
                  : 'Across ${_plural(schools.length, 'school')}',
              icon: Icons.notifications_active_outlined,
            ),
            BentoKpiTile(
              eyebrow: 'Round deadlines',
              value: '${roundEntries.length}',
              subtitle: sectionsBelowCount > 0
                  ? '${_plural(sectionsBelowCount, 'section')} below target'
                  : 'All scheduled sections on track',
              icon: Icons.event_note_outlined,
            ),
            BentoKpiTile(
              eyebrow: 'ARAL class & placement',
              value: '${waitingEntries.length + classEntries.length}',
              subtitle: waitingLearnersCount > 0
                  ? '${_plural(waitingLearnersCount, 'learner')} waiting for a class'
                  : _plural(classEntries.length, 'class notice'),
              icon: Icons.groups_outlined,
            ),
            BentoKpiTile(
              eyebrow: 'No improvement alerts',
              value: '${noImpEntries.length}',
              subtitle: noImpLearnersCount > 0
                  ? '${_plural(noImpLearnersCount, 'learner')} flagged across classes'
                  : 'No learners flagged right now',
              icon: Icons.trending_down_rounded,
            ),
          ],
        ),
        const SizedBox(height: 14),
        _RemindersFilterToolbar<CoordReminderCategory>(
          categories: CoordReminderCategory.values,
          selectedCategory: _category,
          categoryLabel: (c) => c.label,
          categoryIcon: (c) => c.icon,
          categoryCount: countForCategory,
          onCategorySelected: (c) => setState(() {
            _category = c;
            _page = 0;
          }),
          targetItems: dropdownItems,
          selectedTarget: activeTarget,
          onTargetChanged: (v) => setState(() {
            _targetFilter = v ?? _allTargetsOption;
            _page = 0;
          }),
          selectedInstrument: _instrument,
          onInstrumentChanged: (inst) => setState(() {
            _instrument = inst;
            _page = 0;
          }),
          selectedSort: _sortOrder,
          onSortChanged: (s) => setState(() {
            _sortOrder = s;
            _page = 0;
          }),
          onSearchChanged: (q) => setState(() {
            _searchQuery = q;
            _page = 0;
          }),
        ),
        const SizedBox(height: 14),
        if (allEntries.isEmpty)
          BentoCard(
            child: const _AllClearBanner('Nothing needs attention right now.'),
          )
        else if (filtered.isEmpty)
          BentoCard(
            child: const _QuietNote('No reminders or notices match your current filters.'),
          )
        else ...[
          for (var gIdx = 0; gIdx < pageGroups.entries.length; gIdx++) ...[
            if (gIdx > 0) const SizedBox(height: 16),
            Builder(
              builder: (context) {
                final groupEntry = pageGroups.entries.elementAt(gIdx);
                final cat = groupEntry.key;
                final items = groupEntry.value;
                final totalInCat = filtered.where((e) => e.category == cat).length;
                final learnersInCat = filtered
                    .where((e) => e.category == cat)
                    .fold<int>(0, (n, e) => n + e.learners.length);
                final collapsed = _collapsedCategories.contains(cat);
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _CollapsibleCategoryHeader(
                      icon: cat.icon,
                      title: cat.label,
                      countLabel: learnersInCat > 0
                          ? '${_plural(totalInCat, 'notice')} · ${_plural(learnersInCat, 'learner')}'
                          : _plural(totalInCat, 'notice'),
                      collapsed: collapsed,
                      onToggle: () => setState(() {
                        if (collapsed) {
                          _collapsedCategories.remove(cat);
                        } else {
                          _collapsedCategories.add(cat);
                        }
                      }),
                    ),
                    if (!collapsed) ...[
                      const SizedBox(height: 10),
                      BentoGrid(
                        desktopColumns: 2,
                        tabletColumns: 1,
                        phoneColumns: 1,
                        children: [
                          for (final entry in items)
                            _ModernNoticeCard(
                              schoolName: schools.length > 1 ? entry.schoolName : null,
                              instrumentLabel: entry.instrumentLabel,
                              showInstrumentChip: entry.category == CoordReminderCategory.roundDeadlines,
                              badgeText: entry.badgeText,
                              tone: entry.tone,
                              icon: entry.icon,
                              title: entry.title,
                              message: entry.message,
                              doneThreshold: entry.doneThreshold,
                              belowSections: entry.belowSections,
                              activeSectionFilter: activeTarget == _allTargetsOption ? null : activeTarget,
                              learners: entry.learners,
                              aralClass: entry.aralClass,
                            ),
                        ],
                      ),
                    ],
                  ],
                );
              },
            ),
          ],
          if (totalPages > 1) ...[
            const SizedBox(height: 14),
            _RemindersPaginationBar(
              currentPage: page,
              totalPages: totalPages,
              totalItems: filtered.length,
              pageSize: _pageSize,
              onPageChanged: (p) => setState(() => _page = p),
            ),
          ],
        ],
      ],
    );
  }
}

// ---- Tutor Reminders View ----

class _TutorRemindersView extends StatefulWidget {
  final TutorReminders reminders;
  const _TutorRemindersView({required this.reminders});

  @override
  State<_TutorRemindersView> createState() => _TutorRemindersViewState();
}

class _TutorRemindersViewState extends State<_TutorRemindersView> {
  static const _pageSize = 6;
  TutorReminderCategory _category = TutorReminderCategory.all;
  String _instrument = 'All';
  String _targetFilter = _allTargetsOption;
  String _searchQuery = '';
  ReminderSortOrder _sortOrder = ReminderSortOrder.mostLearners;
  final Set<TutorReminderCategory> _collapsedCategories = {};
  int _page = 0;

  TutorReminderCategory _catOf(TutorReminderKind k) => switch (k) {
    TutorReminderKind.overdueAssessment ||
    TutorReminderKind.openAssessment ||
    TutorReminderKind.noGst => TutorReminderCategory.assessments,
    TutorReminderKind.checkinDue || TutorReminderKind.noIrip => TutorReminderCategory.checkinsIrip,
    TutorReminderKind.noSessionLately || TutorReminderKind.fewSessionsThisWeek => TutorReminderCategory.classActivity,
    TutorReminderKind.noImprovement => TutorReminderCategory.noImprovement,
  };

  String _instOf(TutorReminder r) {
    if (r.instrument == CalendarInstrument.crla) return 'CRLA';
    if (r.instrument == CalendarInstrument.philIri) return 'Phil-IRI';
    return 'ARAL';
  }

  List<String> _targetsOf(TutorReminder r) => [
    if (r.section != null) _sectionCleanLabel(r.section!),
    if (r.aralClass != null) _aralClassCleanLabel(r.aralClass!),
  ];

  (String badge, StatusTone tone, IconData icon, String title, String message) _metaOf(TutorReminder r) {
    final triage = r.kind == TutorReminderKind.noImprovement
        ? _noImprovementTriage(r.learners, r.message, r.aralClass)
        : null;
    return switch (r.kind) {
      TutorReminderKind.overdueAssessment => (
        r.days != null ? 'OVERDUE · ${r.days}D' : 'OVERDUE',
        StatusTone.bad,
        Icons.warning_amber_rounded,
        r.section != null
            ? _sectionCleanLabel(r.section!)
            : r.aralClass != null
            ? _aralClassCleanLabel(r.aralClass!)
            : 'Overdue Assessment',
        _cleanClassMessage(r.message, r.aralClass),
      ),
      TutorReminderKind.noImprovement => (
        '${r.learners.length} flagged',
        StatusTone.bad,
        Icons.trending_down_rounded,
        r.aralClass != null ? _aralClassCleanLabel(r.aralClass!) : 'ARAL No Improvement',
        triage?.subtitle ?? _cleanClassMessage(r.message, r.aralClass),
      ),
      TutorReminderKind.checkinDue => (
        r.checkpoint != null ? 'CHECK-IN #${r.checkpoint}' : 'CHECK-IN DUE',
        StatusTone.warn,
        Icons.checklist_rounded,
        r.aralClass != null ? _aralClassCleanLabel(r.aralClass!) : 'ARAL Check-in Due',
        _cleanClassMessage(r.message, r.aralClass),
      ),
      TutorReminderKind.openAssessment => (
        r.days == 0 ? 'CLOSES TODAY' : '${r.days ?? ''}D LEFT'.trim(),
        StatusTone.warn,
        Icons.fact_check_outlined,
        r.section != null
            ? _sectionCleanLabel(r.section!)
            : r.aralClass != null
            ? _aralClassCleanLabel(r.aralClass!)
            : 'Open Assessment Round',
        _cleanClassMessage(r.message, r.aralClass),
      ),
      TutorReminderKind.noGst => (
        'MISSING GST',
        StatusTone.warn,
        Icons.assignment_late_outlined,
        r.section != null ? _sectionCleanLabel(r.section!) : 'Phil-IRI Missing GST',
        r.message,
      ),
      TutorReminderKind.noIrip => (
        '${r.learners.length} missing IRIP',
        StatusTone.warn,
        Icons.flag_outlined,
        'ARAL Missing IRIP Plan',
        r.message,
      ),
      TutorReminderKind.noSessionLately => (
        'IDLE CLASS',
        StatusTone.warn,
        Icons.hourglass_empty_rounded,
        r.aralClass != null ? _aralClassCleanLabel(r.aralClass!) : 'Idle ARAL Class',
        _cleanClassMessage(r.message, r.aralClass),
      ),
      TutorReminderKind.fewSessionsThisWeek => (
        'LOW SESSIONS',
        StatusTone.warn,
        Icons.event_busy_outlined,
        r.aralClass != null ? _aralClassCleanLabel(r.aralClass!) : 'Low Weekly Sessions',
        _cleanClassMessage(r.message, r.aralClass),
      ),
    };
  }

  List<TutorReminder> _sortTutorReminders(List<TutorReminder> list) {
    final sorted = [...list];
    sorted.sort((a, b) {
      final catCmp = _catOf(a.kind).index.compareTo(_catOf(b.kind).index);
      if (catCmp != 0) return catCmp;
      if (_sortOrder == ReminderSortOrder.mostLearners) {
        if (a.learners.length != b.learners.length) {
          return b.learners.length.compareTo(a.learners.length);
        }
        final downA = a.learners.where((l) => l.reasons.any((r) => r.toLowerCase().startsWith('down'))).length;
        final downB = b.learners.where((l) => l.reasons.any((r) => r.toLowerCase().startsWith('down'))).length;
        if (downA != downB) return downB.compareTo(downA);
      }
      final titleA = a.aralClass?.className ?? a.section?.sectionName ?? a.message;
      final titleB = b.aralClass?.className ?? b.section?.sectionName ?? b.message;
      return titleA.compareTo(titleB);
    });
    return sorted;
  }

  @override
  Widget build(BuildContext context) {
    final t = widget.reminders;
    final all = t.reminders;

    final assessmentItems = all.where((r) => _catOf(r.kind) == TutorReminderCategory.assessments).toList();
    final checkinIripItems = all.where((r) => _catOf(r.kind) == TutorReminderCategory.checkinsIrip).toList();
    final activityItems = all.where((r) => _catOf(r.kind) == TutorReminderCategory.classActivity).toList();
    final noImpItems = all.where((r) => _catOf(r.kind) == TutorReminderCategory.noImprovement).toList();
    final noImpLearners = noImpItems.fold<int>(0, (n, r) => n + r.learners.length);

    final distinctTargets = <String>{
      for (final r in all) ..._targetsOf(r),
    }.toList()..sort();
    final dropdownItems = <String>[_allTargetsOption, ...distinctTargets];
    final activeTarget = dropdownItems.contains(_targetFilter) ? _targetFilter : _allTargetsOption;

    int countForCategory(TutorReminderCategory c) => switch (c) {
      TutorReminderCategory.all => all.length,
      TutorReminderCategory.assessments => assessmentItems.length,
      TutorReminderCategory.checkinsIrip => checkinIripItems.length,
      TutorReminderCategory.classActivity => activityItems.length,
      TutorReminderCategory.noImprovement => noImpItems.length,
    };

    final filtered = _sortTutorReminders([
      for (final r in all)
        if ((_category == TutorReminderCategory.all || _catOf(r.kind) == _category) &&
            (_instrument == 'All' || _instOf(r) == _instrument) &&
            (activeTarget == _allTargetsOption || _targetsOf(r).contains(activeTarget)) &&
            matchesSearch(_searchQuery, [
              r.message,
              ..._targetsOf(r),
              if (r.aralClass != null) r.aralClass!.className,
              for (final l in r.learners) ...[l.name, l.lrn, ...l.reasons],
            ]))
          r,
    ]);

    final totalPages = filtered.isEmpty ? 1 : ((filtered.length - 1) ~/ _pageSize) + 1;
    final page = _page.clamp(0, totalPages - 1);
    final pageItems = filtered.skip(page * _pageSize).take(_pageSize).toList();
    final pageGroups = <TutorReminderCategory, List<TutorReminder>>{};
    for (final r in pageItems) {
      (pageGroups[_catOf(r.kind)] ??= []).add(r);
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        BentoGrid(
          desktopColumns: 4,
          tabletColumns: 2,
          phoneColumns: 1,
          children: [
            BentoKpiTile(
              surface: BentoSurface.hero,
              eyebrow: 'Total active alerts',
              value: '${all.length}',
              subtitle: all.isEmpty ? 'All caught up' : 'Across your sections & ARAL classes',
              icon: Icons.notifications_active_outlined,
            ),
            BentoKpiTile(
              eyebrow: 'Assessments & check-ins',
              value: '${assessmentItems.length + checkinIripItems.length}',
              subtitle: '${_plural(assessmentItems.length, 'assessment')} · ${_plural(checkinIripItems.length, 'check-in/IRIP')}',
              icon: Icons.fact_check_outlined,
            ),
            BentoKpiTile(
              eyebrow: 'No improvement alerts',
              value: '${noImpItems.length}',
              subtitle: noImpLearners > 0
                  ? '${_plural(noImpLearners, 'learner')} flagged across classes'
                  : 'No learners flagged right now',
              icon: Icons.trending_down_rounded,
            ),
            BentoKpiTile(
              eyebrow: 'Sessions held',
              value: '${t.sessionsHeld}',
              subtitle: t.lastSession == null ? 'No session logged yet' : 'Last session: ${t.lastSession}',
              icon: Icons.event_available_outlined,
            ),
          ],
        ),
        const SizedBox(height: 14),
        _RemindersFilterToolbar<TutorReminderCategory>(
          categories: TutorReminderCategory.values,
          selectedCategory: _category,
          categoryLabel: (c) => c.label,
          categoryIcon: (c) => c.icon,
          categoryCount: countForCategory,
          onCategorySelected: (c) => setState(() {
            _category = c;
            _page = 0;
          }),
          targetItems: dropdownItems,
          selectedTarget: activeTarget,
          onTargetChanged: (v) => setState(() {
            _targetFilter = v ?? _allTargetsOption;
            _page = 0;
          }),
          selectedInstrument: _instrument,
          onInstrumentChanged: (inst) => setState(() {
            _instrument = inst;
            _page = 0;
          }),
          selectedSort: _sortOrder,
          onSortChanged: (s) => setState(() {
            _sortOrder = s;
            _page = 0;
          }),
          onSearchChanged: (q) => setState(() {
            _searchQuery = q;
            _page = 0;
          }),
        ),
        const SizedBox(height: 14),
        if (all.isEmpty)
          BentoCard(
            child: const _AllClearBanner('Nothing needs your attention right now.'),
          )
        else if (filtered.isEmpty)
          BentoCard(
            child: const _QuietNote('No reminders match your current filters.'),
          )
        else ...[
          for (var gIdx = 0; gIdx < pageGroups.entries.length; gIdx++) ...[
            if (gIdx > 0) const SizedBox(height: 16),
            Builder(
              builder: (context) {
                final groupEntry = pageGroups.entries.elementAt(gIdx);
                final cat = groupEntry.key;
                final items = groupEntry.value;
                final totalInCat = filtered.where((r) => _catOf(r.kind) == cat).length;
                final learnersInCat = filtered
                    .where((r) => _catOf(r.kind) == cat)
                    .fold<int>(0, (n, r) => n + r.learners.length);
                final collapsed = _collapsedCategories.contains(cat);
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _CollapsibleCategoryHeader(
                      icon: cat.icon,
                      title: cat.label,
                      countLabel: learnersInCat > 0
                          ? '${_plural(totalInCat, 'notice')} · ${_plural(learnersInCat, 'learner')}'
                          : _plural(totalInCat, 'notice'),
                      collapsed: collapsed,
                      onToggle: () => setState(() {
                        if (collapsed) {
                          _collapsedCategories.remove(cat);
                        } else {
                          _collapsedCategories.add(cat);
                        }
                      }),
                    ),
                    if (!collapsed) ...[
                      const SizedBox(height: 10),
                      BentoGrid(
                        desktopColumns: 2,
                        tabletColumns: 1,
                        phoneColumns: 1,
                        children: [
                          for (final r in items)
                            Builder(
                              builder: (context) {
                                final (badge, tone, icon, title, msg) = _metaOf(r);
                                return _ModernNoticeCard(
                                  instrumentLabel: _instOf(r),
                                  showInstrumentChip: _catOf(r.kind) == TutorReminderCategory.assessments,
                                  badgeText: badge,
                                  tone: tone,
                                  icon: icon,
                                  title: title,
                                  message: msg,
                                  learners: r.learners,
                                  aralClass: r.aralClass,
                                );
                              },
                            ),
                        ],
                      ),
                    ],
                  ],
                );
              },
            ),
          ],
          if (totalPages > 1) ...[
            const SizedBox(height: 14),
            _RemindersPaginationBar(
              currentPage: page,
              totalPages: totalPages,
              totalItems: filtered.length,
              pageSize: _pageSize,
              onPageChanged: (p) => setState(() => _page = p),
            ),
          ],
        ],
      ],
    );
  }
}

// ---- Shared Identity Banner, Filter Toolbar, Modern Notice Card & Pagination ----

class _IdentityBanner extends StatelessWidget {
  final String title;
  final String hierarchy;
  final String subtitle;
  final int trailingCount;

  const _IdentityBanner({
    required this.title,
    required this.hierarchy,
    required this.subtitle,
    required this.trailingCount,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        const IconBadge(Icons.school_outlined, size: 38),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (hierarchy.isNotEmpty)
                Text(
                  hierarchy.toUpperCase(),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: colors.primary,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.7,
                  ),
                ),
              Text(title, style: theme.textTheme.titleLarge, maxLines: 2, overflow: TextOverflow.ellipsis),
              Text(subtitle, style: theme.textTheme.bodySmall?.copyWith(color: colors.onSurfaceVariant)),
            ],
          ),
        ),
        const SizedBox(width: 8),
        trailingCount == 0
            ? const StatusChip('ALL CLEAR', tone: StatusTone.good, icon: Icons.check)
            : StatusChip('$trailingCount active', tone: StatusTone.warn, icon: Icons.notifications_active_outlined),
      ],
    );
  }
}

class _RemindersFilterToolbar<T> extends StatelessWidget {
  final List<T> categories;
  final T selectedCategory;
  final String Function(T) categoryLabel;
  final IconData Function(T) categoryIcon;
  final int Function(T) categoryCount;
  final ValueChanged<T> onCategorySelected;

  final List<String> targetItems;
  final String selectedTarget;
  final ValueChanged<String?> onTargetChanged;

  final String selectedInstrument;
  final ValueChanged<String> onInstrumentChanged;
  final ReminderSortOrder selectedSort;
  final ValueChanged<ReminderSortOrder> onSortChanged;
  final ValueChanged<String> onSearchChanged;

  const _RemindersFilterToolbar({
    required this.categories,
    required this.selectedCategory,
    required this.categoryLabel,
    required this.categoryIcon,
    required this.categoryCount,
    required this.onCategorySelected,
    required this.targetItems,
    required this.selectedTarget,
    required this.onTargetChanged,
    required this.selectedInstrument,
    required this.onInstrumentChanged,
    required this.selectedSort,
    required this.onSortChanged,
    required this.onSearchChanged,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: colors.surfaceContainerLowest,
        borderRadius: BorderRadius.circular(BasaRadius.large),
        border: Border.all(color: colors.outlineVariant.withValues(alpha: 0.75)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final cat in categories)
                _CategoryFilterChip(
                  key: ValueKey<Object?>(cat),
                  label: categoryLabel(cat),
                  icon: categoryIcon(cat),
                  count: categoryCount(cat),
                  selected: cat == selectedCategory,
                  onTap: () => onCategorySelected(cat),
                ),
            ],
          ),
          const SizedBox(height: 12),
          LayoutBuilder(
            builder: (context, c) {
              final wide = c.maxWidth >= 780;
              final dropdown = SizedBox(
                width: wide ? 310 : c.maxWidth,
                child: DropdownButtonFormField<String>(
                  key: ValueKey<String>(selectedTarget),
                  initialValue: targetItems.contains(selectedTarget) ? selectedTarget : _allTargetsOption,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: 'Section or ARAL class',
                    prefixIcon: Icon(Icons.filter_list_rounded, size: 18),
                  ),
                  items: [
                    for (final item in targetItems)
                      DropdownMenuItem<String>(
                        value: item,
                        child: Text(
                          item,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                  ],
                  onChanged: (v) {
                    if (v != null) onTargetChanged(v);
                  },
                ),
              );
              final search = SearchField(
                label: 'Search section, ARAL class code, learner name or LRN',
                onChanged: onSearchChanged,
              );
              final instAndSortChips = Wrap(
                spacing: 16,
                runSpacing: 8,
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Wrap(
                    spacing: 4,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Padding(
                        padding: const EdgeInsets.only(right: 4),
                        child: Text(
                          'Program:',
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: colors.onSurfaceVariant,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      for (final inst in kReminderInstrumentFilters)
                        ChoiceChip(
                          label: Text(inst),
                          selected: selectedInstrument == inst,
                          visualDensity: VisualDensity.compact,
                          onSelected: (_) => onInstrumentChanged(inst),
                        ),
                    ],
                  ),
                  Wrap(
                    spacing: 4,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Padding(
                        padding: const EdgeInsets.only(right: 4),
                        child: Text(
                          'Sort:',
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: colors.onSurfaceVariant,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      for (final s in ReminderSortOrder.values)
                        ChoiceChip(
                          label: Text(s.label),
                          selected: selectedSort == s,
                          visualDensity: VisualDensity.compact,
                          onSelected: (_) => onSortChanged(s),
                        ),
                    ],
                  ),
                ],
              );

              if (!wide) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    dropdown,
                    const SizedBox(height: 10),
                    search,
                    const SizedBox(height: 10),
                    instAndSortChips,
                  ],
                );
              }
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      dropdown,
                      const SizedBox(width: 12),
                      Expanded(child: search),
                    ],
                  ),
                  const SizedBox(height: 10),
                  instAndSortChips,
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}

class _CollapsibleCategoryHeader extends StatelessWidget {
  final IconData icon;
  final String title;
  final String countLabel;
  final bool collapsed;
  final VoidCallback onToggle;

  const _CollapsibleCategoryHeader({
    required this.icon,
    required this.title,
    required this.countLabel,
    required this.collapsed,
    required this.onToggle,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Material(
      color: colors.surfaceContainerLow,
      borderRadius: BorderRadius.circular(BasaRadius.medium),
      child: InkWell(
        borderRadius: BorderRadius.circular(BasaRadius.medium),
        onTap: onToggle,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          child: Row(
            children: [
              Icon(icon, size: 18, color: colors.primary),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  title,
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.2,
                  ),
                ),
              ),
              Text(
                countLabel,
                style: theme.textTheme.labelMedium?.copyWith(
                  color: colors.onSurfaceVariant,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(width: 6),
              Icon(
                collapsed ? Icons.keyboard_arrow_down_rounded : Icons.keyboard_arrow_up_rounded,
                size: 20,
                color: colors.onSurfaceVariant,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CategoryFilterChip extends StatelessWidget {
  final String label;
  final IconData icon;
  final int count;
  final bool selected;
  final VoidCallback onTap;

  const _CategoryFilterChip({
    super.key,
    required this.label,
    required this.icon,
    required this.count,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final bg = selected ? colors.primary : colors.surfaceContainerLow;
    final fg = selected ? colors.onPrimary : colors.onSurface;
    return Material(
      color: bg,
      borderRadius: BorderRadius.circular(BasaRadius.medium),
      child: InkWell(
        borderRadius: BorderRadius.circular(BasaRadius.medium),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 16, color: fg),
              const SizedBox(width: 6),
              Text(
                label,
                style: theme.textTheme.labelLarge?.copyWith(
                  color: fg,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
                ),
              ),
              const SizedBox(width: 6),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                decoration: BoxDecoration(
                  color: selected ? colors.onPrimary.withValues(alpha: 0.22) : colors.surfaceContainerHighest,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  '$count',
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: selected ? colors.onPrimary : colors.onSurfaceVariant,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ModernNoticeCard extends StatefulWidget {
  final String? schoolName;
  final String instrumentLabel;
  final bool showInstrumentChip;
  final String badgeText;
  final StatusTone tone;
  final IconData icon;
  final String title;
  final String message;
  final double? doneThreshold;
  final List<SectionCompletion> belowSections;
  final String? activeSectionFilter;
  final List<ReminderLearner> learners;
  final AralClass? aralClass;

  const _ModernNoticeCard({
    this.schoolName,
    required this.instrumentLabel,
    this.showInstrumentChip = false,
    required this.badgeText,
    required this.tone,
    required this.icon,
    required this.title,
    required this.message,
    this.doneThreshold,
    this.belowSections = const [],
    this.activeSectionFilter,
    this.learners = const [],
    this.aralClass,
  });

  @override
  State<_ModernNoticeCard> createState() => _ModernNoticeCardState();
}

class _ModernNoticeCardState extends State<_ModernNoticeCard> {
  static const _initialLearnerCap = 2;
  bool _showAllLearners = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final (accentColor, iconBg, iconFg) = switch (widget.tone) {
      StatusTone.bad => (colors.error, colors.error.withValues(alpha: 0.12), colors.error),
      StatusTone.warn => (colors.secondary, colors.secondary.withValues(alpha: 0.14), colors.secondary),
      StatusTone.good => (colors.tertiary, colors.tertiary.withValues(alpha: 0.14), colors.tertiary),
      StatusTone.neutral => (colors.primary, colors.primaryContainer, colors.onPrimaryContainer),
    };

    final shownSections = widget.activeSectionFilter == null
        ? widget.belowSections
        : [
            for (final b in widget.belowSections)
              if (_sectionCleanLabel(b.section) == widget.activeSectionFilter) b,
          ];
    final effectiveSections = shownSections.isEmpty ? widget.belowSections : shownSections;

    final totalLearners = widget.learners.length;
    final visibleLearners = _showAllLearners || totalLearners <= _initialLearnerCap
        ? widget.learners
        : widget.learners.take(_initialLearnerCap).toList();
    final hiddenLearners = totalLearners - visibleLearners.length;
    final hasLearnerToggle = hiddenLearners > 0 || (_showAllLearners && totalLearners > _initialLearnerCap);
    final hasOpenClass = widget.aralClass?.id != null;
    final hasFooter = hasLearnerToggle || hasOpenClass;

    return Container(
      decoration: BoxDecoration(
        color: colors.surfaceContainerLowest,
        borderRadius: BorderRadius.circular(BasaRadius.large),
        border: Border.all(
          color: colors.outlineVariant.withValues(alpha: 0.75),
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(width: 4, color: accentColor),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                mainAxisSize: MainAxisSize.min,
                children: [
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            IconBadge(widget.icon, size: 34, background: iconBg, foreground: iconFg),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Wrap(
                                    spacing: 6,
                                    runSpacing: 4,
                                    crossAxisAlignment: WrapCrossAlignment.center,
                                    children: [
                                      if (widget.schoolName != null)
                                        Text(
                                          widget.schoolName!.toUpperCase(),
                                          style: theme.textTheme.labelSmall?.copyWith(
                                            color: colors.primary,
                                            fontWeight: FontWeight.w800,
                                            letterSpacing: 0.6,
                                          ),
                                        ),
                                      if (widget.showInstrumentChip)
                                        StatusChip(widget.instrumentLabel, tone: StatusTone.neutral, shrink: true),
                                      StatusChip(widget.badgeText, tone: widget.tone, shrink: true),
                                    ],
                                  ),
                                  const SizedBox(height: 6),
                                  Text(
                                    widget.title,
                                    style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Text(
                          widget.message,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: colors.onSurfaceVariant,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                        if (effectiveSections.isNotEmpty) ...[
                          const SizedBox(height: 12),
                          Container(
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: colors.surfaceContainerLow,
                              borderRadius: BorderRadius.circular(BasaRadius.medium),
                              border: Border.all(color: colors.outlineVariant.withValues(alpha: 0.5)),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                for (var i = 0; i < effectiveSections.length; i++) ...[
                                  if (i > 0) const SizedBox(height: 10),
                                  _SectionDeadlineRow(
                                    completion: effectiveSections[i],
                                    doneThreshold: widget.doneThreshold ?? 0.85,
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ],
                        if (visibleLearners.isNotEmpty) ...[
                          const SizedBox(height: 12),
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              for (var i = 0; i < visibleLearners.length; i++) ...[
                                if (i > 0) const SizedBox(height: 8),
                                _ModernLearnerTile(
                                  learner: visibleLearners[i],
                                  showLrn: _showAllLearners || visibleLearners[i].reasons.isEmpty,
                                ),
                              ],
                            ],
                          ),
                        ],
                      ],
                    ),
                    if (hasFooter)
                      Padding(
                        padding: const EdgeInsets.only(top: 12),
                        child: Wrap(
                          spacing: 8,
                          runSpacing: 6,
                          alignment: WrapAlignment.spaceBetween,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            if (hasLearnerToggle)
                              ActionChip(
                                avatar: Icon(
                                  hiddenLearners > 0 ? Icons.expand_more_rounded : Icons.expand_less_rounded,
                                  size: 16,
                                  color: colors.primary,
                                ),
                                label: Text(
                                  hiddenLearners > 0
                                      ? '+$hiddenLearners more ${hiddenLearners == 1 ? 'learner' : 'learners'}'
                                      : 'Show less',
                                ),
                                visualDensity: VisualDensity.compact,
                                onPressed: () => setState(() => _showAllLearners = !_showAllLearners),
                              )
                            else
                              const SizedBox.shrink(),
                            if (hasOpenClass)
                              TextButton.icon(
                                onPressed: () => Navigator.of(context).push(
                                  MaterialPageRoute(builder: (_) => AralClassScreen(classId: widget.aralClass!.id!)),
                                ),
                                icon: const Text('Open class'),
                                label: const Icon(Icons.arrow_forward_rounded, size: 15),
                                style: TextButton.styleFrom(
                                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                                  visualDensity: VisualDensity.compact,
                                ),
                              ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ],
        ),
    );
  }
}

/// Clean section completion row without redundant `(2026-2027)` year repetition,
/// right-aligning `assessed / enrolled · pct%` above [TargetProgressBar].
class _SectionDeadlineRow extends StatelessWidget {
  final SectionCompletion completion;
  final double doneThreshold;

  const _SectionDeadlineRow({required this.completion, required this.doneThreshold});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final share = completion.enrolled == 0 ? 0.0 : completion.share;
    final pct = progressPercent(share);
    final reached = share >= doneThreshold;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                _sectionCleanLabel(completion.section),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.labelLarge?.copyWith(fontWeight: FontWeight.w600),
              ),
            ),
            const SizedBox(width: 8),
            Text(
              '${completion.assessed} / ${completion.enrolled} · $pct%',
              style: theme.textTheme.labelMedium?.copyWith(
                color: reached ? colors.tertiary : colors.onSurfaceVariant,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
        const SizedBox(height: 5),
        TargetProgressBar(value: share, target: doneThreshold, reached: reached),
      ],
    );
  }
}

class _ModernLearnerTile extends StatelessWidget {
  final ReminderLearner learner;
  final bool showLrn;
  const _ModernLearnerTile({required this.learner, this.showLrn = false});

  static final RegExp _roundReasonPattern = RegExp(
    r'^(Same|Down)\s+since\s+([^:]+):\s*(.+?)\s*->\s*(.+?)\s*\(([^)]+)\)$',
    caseSensitive: false,
  );

  static ({String? statusLabel, StatusTone tone, String summary}) _parseReasons(List<String> reasons) {
    if (reasons.isEmpty) {
      return (statusLabel: null, tone: StatusTone.neutral, summary: '');
    }
    String? statusLabel;
    StatusTone tone = StatusTone.warn;
    final parts = <String>[];

    for (final raw in reasons) {
      final trimmed = raw.trim();
      final m = _roundReasonPattern.firstMatch(trimmed);
      if (m != null) {
        final dir = m.group(1)!;
        final startRound = m.group(2)!.trim();
        final startProf = m.group(3)!.trim();
        final latestProf = m.group(4)!.trim();
        final latestRound = m.group(5)!.trim();
        final isDown = dir.toLowerCase() == 'down';
        statusLabel = isDown ? 'Down' : 'Same';
        if (isDown) tone = StatusTone.bad;
        if (!isDown && startProf.toLowerCase() == latestProf.toLowerCase()) {
          parts.add('Stayed at $latestProf · $startRound–$latestRound');
        } else {
          parts.add('$startProf → $latestProf · $startRound–$latestRound');
        }
      } else {
        statusLabel ??= trimmed.toLowerCase().startsWith('check-in') ? 'Check-in' : 'Flagged';
        parts.add(trimmed.replaceAll(' -> ', ' → ').replaceAll('->', '→'));
      }
    }
    return (statusLabel: statusLabel, tone: tone, summary: parts.join(' · '));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final hasReasons = learner.reasons.isNotEmpty;
    final parsed = _parseReasons(learner.reasons);

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: colors.surfaceContainerLow,
        borderRadius: BorderRadius.circular(BasaRadius.small),
        border: Border.all(color: colors.outlineVariant.withValues(alpha: 0.65)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  learner.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: colors.onSurface,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              if (showLrn && learner.lrn.isNotEmpty) ...[
                const SizedBox(width: 8),
                Text(
                  'LRN ${learner.lrn}',
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: colors.onSurfaceVariant,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ],
              if (parsed.statusLabel != null) ...[
                const SizedBox(width: 8),
                StatusChip(parsed.statusLabel!, tone: parsed.tone, shrink: true),
              ],
            ],
          ),
          if (hasReasons && parsed.summary.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                parsed.summary,
                style: theme.textTheme.labelSmall?.copyWith(
                  color: colors.onSurfaceVariant,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _RemindersPaginationBar extends StatelessWidget {
  final int currentPage;
  final int totalPages;
  final int totalItems;
  final int pageSize;
  final ValueChanged<int> onPageChanged;

  const _RemindersPaginationBar({
    required this.currentPage,
    required this.totalPages,
    required this.totalItems,
    required this.pageSize,
    required this.onPageChanged,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final start = currentPage * pageSize + 1;
    final end = ((currentPage + 1) * pageSize).clamp(1, totalItems);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: colors.surfaceContainerLowest,
        borderRadius: BorderRadius.circular(BasaRadius.medium),
        border: Border.all(color: colors.outlineVariant.withValues(alpha: 0.65)),
      ),
      child: Wrap(
        spacing: 12,
        runSpacing: 8,
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Text(
            'Showing $start–$end of $totalItems notices (Page ${currentPage + 1} of $totalPages)',
            style: theme.textTheme.bodySmall?.copyWith(color: colors.onSurfaceVariant),
          ),
          Wrap(
            spacing: 8,
            children: [
              OutlinedButton.icon(
                onPressed: currentPage > 0 ? () => onPageChanged(currentPage - 1) : null,
                icon: const Icon(Icons.chevron_left_rounded, size: 18),
                label: const Text('Previous'),
              ),
              OutlinedButton.icon(
                onPressed: currentPage + 1 < totalPages ? () => onPageChanged(currentPage + 1) : null,
                icon: const Icon(Icons.chevron_right_rounded, size: 18),
                label: const Text('Next'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _AllClearBanner extends StatelessWidget {
  final String text;
  const _AllClearBanner(this.text);

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Row(
      children: [
        Icon(Icons.check_circle_outline, size: 22, color: colors.tertiary),
        const SizedBox(width: 10),
        Expanded(child: Text(text, style: TextStyle(color: colors.onSurfaceVariant))),
      ],
    );
  }
}

class _QuietNote extends StatelessWidget {
  final String text;
  const _QuietNote(this.text);

  @override
  Widget build(BuildContext context) => Text(
    text,
    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
      color: Theme.of(context).colorScheme.onSurfaceVariant,
    ),
  );
}

String _plural(int n, String singular, [String? plural]) => '$n ${n == 1 ? singular : (plural ?? '${singular}s')}';
