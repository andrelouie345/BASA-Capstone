// lib/ui/admin/phil_iri_finalize_screen.dart
// Finalize Phil-IRI (docs/handoff/screens/phil-iri.md): Round Sign-Off &
// Closure Ledger for admins and coordinators. Previews every learner's live
// readiness in the selected Grade 4–10 section and round BEFORE sealing:
// completed sessions lock permanently with the school's current thresholds,
// in-progress sessions stay open, and already-finalized sessions are skipped.
// Admin build only.
import 'package:flutter/material.dart';

import '../../core/models/phil_iri_assessment.dart';
import '../../core/models/school.dart';
import '../../core/models/section.dart';
import '../../core/models/student.dart';
import '../common/screen_kit.dart';
import '../dashboard/dashboard_bento.dart' show schoolHierarchyPath;
import '../phil_iri/gst_screen.dart' show philIriGrade;
import '../phil_iri/session_screen.dart';
import '../theme/basa_theme.dart';

enum _ReadinessState { readyToLock, inProgress, finalized, notStarted }

enum _LedgerFilter { all, readyToLock, inProgress, finalized, notStarted }

class _WorkspaceData {
  final List<School> schools;
  final List<String> years;
  final String? activeYear;
  final List<Section> yearSections;

  const _WorkspaceData({
    required this.schools,
    required this.years,
    required this.activeYear,
    required this.yearSections,
  });
}

class _SectionRoundData {
  final List<Student> students;
  final List<PhilIriAssessment> sessions;

  const _SectionRoundData({required this.students, required this.sessions});
}

class _LedgerEntry {
  final int studentId;
  final String displayName;
  final String lrn;
  final PhilIriAssessment? latestSession;
  final int attemptCount;
  final _ReadinessState state;

  const _LedgerEntry({
    required this.studentId,
    required this.displayName,
    required this.lrn,
    required this.latestSession,
    required this.attemptCount,
    required this.state,
  });
}

class _ClosureReceipt {
  final String sectionLabel;
  final PhilIriRound round;
  final int finalizedNow;
  final int alreadyFinalized;
  final int stillInProgress;

  const _ClosureReceipt({
    required this.sectionLabel,
    required this.round,
    required this.finalizedNow,
    required this.alreadyFinalized,
    required this.stillInProgress,
  });
}

class PhilIriFinalizeScreen extends StatefulWidget {
  const PhilIriFinalizeScreen({super.key});

  @override
  State<PhilIriFinalizeScreen> createState() => _PhilIriFinalizeScreenState();
}

class _PhilIriFinalizeScreenState extends State<PhilIriFinalizeScreen> {
  static int? _rememberedSectionId;
  static const List<int> _pageSizes = [10, 20, 50];

  int _workspaceReload = 0;
  int _roundReload = 0;
  String? _year;
  int? _selectedSectionId;
  PhilIriRound _round = PhilIriRound.values.first;
  _LedgerFilter _filter = _LedgerFilter.all;
  String _search = '';
  int _rowsPerPage = 10;
  int _page = 0;
  bool _busy = false;
  int? _lockingAssessmentId;
  _ClosureReceipt? _receipt;

  final TextEditingController _searchController = TextEditingController();
  final ScrollController _ledgerScrollController = ScrollController();
  final ScrollController _dossierScrollController = ScrollController();

  @override
  void initState() {
    super.initState();
    _selectedSectionId = _rememberedSectionId;
  }

  @override
  void dispose() {
    _searchController.dispose();
    _ledgerScrollController.dispose();
    _dossierScrollController.dispose();
    super.dispose();
  }

  int _compareSections(Section a, Section b) {
    final gA = int.tryParse(a.gradeLevel) ?? 99;
    final gB = int.tryParse(b.gradeLevel) ?? 99;
    if (gA != gB) return gA.compareTo(gB);
    return a.sectionName.toLowerCase().compareTo(b.sectionName.toLowerCase());
  }

  String _learnerName(Student s) {
    final mi = (s.middleName?.trim().isNotEmpty ?? false) ? ' ${s.middleName!.trim()[0]}.' : '';
    return '${s.lastName}, ${s.firstName}$mi';
  }

  String _sectionShortLabel(Section s) => 'Grade ${s.gradeLevel} · ${s.sectionName}';

  String _formatDate(String? raw) {
    if (raw == null || raw.trim().isEmpty) return 'No date';
    final d = DateTime.tryParse(raw.trim());
    if (d == null) return raw.trim();
    const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
    return '${months[d.month - 1]} ${d.day}, ${d.year}';
  }

  String _schoolEyebrow(School? school) {
    if (school == null) return 'PHIL-IRI · ROUND SIGN-OFF';
    final path = schoolHierarchyPath(school).trim();
    final name = school.schoolName.trim();
    final joined = path.isEmpty ? name : (path.toLowerCase().contains(name.toLowerCase()) ? path : '$path › $name');
    return '${joined.toUpperCase()} · ROUND SIGN-OFF';
  }

  List<_LedgerEntry> _buildLedger(List<Student> students, List<PhilIriAssessment> sessions) {
    final latestByStudent = <int, PhilIriAssessment>{};
    final attemptsByStudent = <int, int>{};
    for (final s in sessions) {
      attemptsByStudent[s.studentId] = (attemptsByStudent[s.studentId] ?? 0) + 1;
      final prev = latestByStudent[s.studentId];
      if (prev == null || (s.attemptNo ?? 0) > (prev.attemptNo ?? 0)) {
        latestByStudent[s.studentId] = s;
      }
    }

    final seen = <int>{};
    final entries = <_LedgerEntry>[];

    _ReadinessState stateOf(PhilIriAssessment? latest) {
      if (latest == null) return _ReadinessState.notStarted;
      return switch (latest.status) {
        PhilIriStatus.completed => _ReadinessState.readyToLock,
        PhilIriStatus.inProgress => _ReadinessState.inProgress,
        PhilIriStatus.finalized => _ReadinessState.finalized,
      };
    }

    for (final st in students) {
      final id = st.id;
      if (id == null) continue;
      seen.add(id);
      final latest = latestByStudent[id];
      entries.add(
        _LedgerEntry(
          studentId: id,
          displayName: _learnerName(st),
          lrn: st.lrn,
          latestSession: latest,
          attemptCount: attemptsByStudent[id] ?? 0,
          state: stateOf(latest),
        ),
      );
    }

    // Include any session whose learner is no longer in the active roster.
    for (final e in latestByStudent.entries) {
      if (seen.contains(e.key)) continue;
      entries.add(
        _LedgerEntry(
          studentId: e.key,
          displayName: 'Learner #${e.key}',
          lrn: '—',
          latestSession: e.value,
          attemptCount: attemptsByStudent[e.key] ?? 1,
          state: stateOf(e.value),
        ),
      );
    }

    int stateOrder(_ReadinessState s) => switch (s) {
          _ReadinessState.readyToLock => 0,
          _ReadinessState.inProgress => 1,
          _ReadinessState.finalized => 2,
          _ReadinessState.notStarted => 3,
        };

    entries.sort((a, b) {
      final c = stateOrder(a.state).compareTo(stateOrder(b.state));
      if (c != 0) return c;
      return a.displayName.toLowerCase().compareTo(b.displayName.toLowerCase());
    });
    return entries;
  }

  Future<void> _finalizeRound(Section section, int readyCount, int inProgressCount) async {
    if (_busy || readyCount <= 0) return;
    final sessionWord = readyCount == 1 ? 'completed session' : 'completed sessions';
    final openNote = inProgressCount > 0
        ? '\n\n$inProgressCount in-progress ${inProgressCount == 1 ? 'session' : 'sessions'} will remain open.'
        : '';

    final ok = await confirm(
      context,
      title: 'Finalize ${_round.label} for ${_sectionShortLabel(section)}?',
      body: 'This will permanently lock $readyCount $sessionWord with the school\'s current Phil-IRI thresholds. '
          'Locked sessions can no longer be edited.$openNote',
      action: 'Finalize $readyCount',
    );
    if (!ok || !mounted) return;

    final vm = vmsOf(context).philIri;
    setState(() => _busy = true);
    final closure = await runAction(
      context,
      () => vm.finalizeRound(
        sectionId: section.id!,
        schoolYear: section.schoolYear,
        round: _round,
      ),
      where: 'PhilIriFinalize',
    );
    if (!mounted) return;
    setState(() {
      _busy = false;
      if (closure != null) {
        _receipt = _ClosureReceipt(
          sectionLabel: _sectionShortLabel(section),
          round: _round,
          finalizedNow: closure.finalized.length,
          alreadyFinalized: closure.alreadyFinalized.length,
          stillInProgress: closure.stillInProgress.length,
        );
        _roundReload++;
      }
    });
  }

  Future<void> _finalizeSingle(_LedgerEntry entry) async {
    final s = entry.latestSession;
    if (s == null || s.id == null || _busy || _lockingAssessmentId != null) return;
    final ok = await confirm(
      context,
      title: 'Lock ${entry.displayName}\'s ${_round.label} session?',
      body: 'This completed session will be permanently finalized with the school\'s current thresholds.',
      action: 'Lock session',
    );
    if (!ok || !mounted) return;

    final vm = vmsOf(context).philIri;
    setState(() => _lockingAssessmentId = s.id);
    final saved = await runAction(
      context,
      () => vm.finalize(s.id!),
      done: '${entry.displayName} finalized.',
      where: 'PhilIriFinalize',
    );
    if (!mounted) return;
    setState(() {
      _lockingAssessmentId = null;
      if (saved != null) _roundReload++;
    });
  }

  Future<void> _openSession(int assessmentId) async {
    await Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => PhilIriSessionScreen(assessmentId: assessmentId)),
    );
    if (mounted) setState(() => _roundReload++);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Finalize Phil-IRI'),
        actions: [
          IconButton(
            tooltip: 'Refresh',
            icon: const Icon(Icons.refresh_rounded),
            onPressed: () => setState(() {
              _workspaceReload++;
              _roundReload++;
            }),
          ),
        ],
      ),
      body: PageBody(
        maxWidth: 1220,
        children: [
          LoadView<_WorkspaceData>(
            where: 'PhilIriFinalize',
            reloadKey: '$_year-$_workspaceReload',
            loadingLabel: 'Loading Grade 4–10 sections…',
            load: (vms) async {
              final allSections = (await vms.section.localSections()).where(philIriGrade).toList();
              List<School> schools = const [];
              try {
                schools = await vms.school.localSchools();
              } catch (_) {}

              final years = allSections.map((s) => s.schoolYear).toSet().toList()
                ..sort((a, b) => b.compareTo(a));
              final activeYear = (_year != null && years.contains(_year))
                  ? _year
                  : (years.isEmpty ? null : years.first);

              final yearSections = [
                for (final s in allSections)
                  if (activeYear == null || s.schoolYear == activeYear) s,
              ]..sort(_compareSections);

              return _WorkspaceData(
                schools: schools,
                years: years,
                activeYear: activeYear,
                yearSections: yearSections,
              );
            },
            builder: (context, ws, _) {
              if (ws.yearSections.isEmpty) {
                return Material(
                  color: colors.surfaceContainerLow,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(BasaRadius.large),
                    side: BorderSide(color: colors.outlineVariant.withValues(alpha: 0.7)),
                  ),
                  child: const Padding(
                    padding: EdgeInsets.all(32),
                    child: EmptyNote(
                      'No Grade 4–10 sections are available on this device yet.',
                      icon: Icons.class_outlined,
                    ),
                  ),
                );
              }

              final activeSection = ws.yearSections.where((s) => s.id == _selectedSectionId).firstOrNull ??
                  ws.yearSections.first;
              _rememberedSectionId = activeSection.id;

              final schoolById = {for (final sc in ws.schools) if (sc.id != null) sc.id!: sc};
              final school = schoolById[activeSection.schoolId] ??
                  (ws.schools.isNotEmpty ? ws.schools.first : null);

              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // 1. Borderless Sign-Off Masthead + Scope Selectors
                  LayoutBuilder(
                    builder: (context, constraints) {
                      final compact = constraints.maxWidth < 780;
                      final heading = Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            _schoolEyebrow(school),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: colors.primary,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 0.9,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            'Finalize Phil-IRI Round',
                            style: (compact ? theme.textTheme.headlineSmall : theme.textTheme.headlineMedium)
                                ?.copyWith(fontWeight: FontWeight.w800, letterSpacing: -0.3),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            'Review completed sessions and seal the round with your school\'s current scoring thresholds.',
                            style: theme.textTheme.bodyMedium?.copyWith(color: colors.onSurfaceVariant),
                          ),
                        ],
                      );

                      final pickers = Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          if (ws.years.length > 1)
                            _ScopeMenuPill<String>(
                              icon: Icons.calendar_today_outlined,
                              label: 'SY ${ws.activeYear}',
                              value: ws.activeYear!,
                              options: ws.years,
                              optionLabel: (y) => 'SY $y',
                              onChanged: (y) => setState(() {
                                _year = y;
                                _selectedSectionId = null;
                                _receipt = null;
                                _page = 0;
                              }),
                            )
                          else if (ws.activeYear != null)
                            StatusChip('SY ${ws.activeYear}', tone: StatusTone.neutral, shrink: true),
                          _ScopeMenuPill<Section>(
                            icon: Icons.class_outlined,
                            label: _sectionShortLabel(activeSection),
                            value: activeSection,
                            options: ws.yearSections,
                            optionLabel: (s) => '${_sectionShortLabel(s)} (${s.schoolYear})',
                            onChanged: (s) {
                              _rememberedSectionId = s.id;
                              setState(() {
                                _selectedSectionId = s.id;
                                _receipt = null;
                                _filter = _LedgerFilter.all;
                                _page = 0;
                              });
                            },
                          ),
                        ],
                      );

                      if (compact) {
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            heading,
                            const SizedBox(height: 12),
                            pickers,
                          ],
                        );
                      }
                      return Row(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Expanded(child: heading),
                          const SizedBox(width: 16),
                          pickers,
                        ],
                      );
                    },
                  ),

                  const SizedBox(height: 14),

                  // 2. 5-Round Segmented Step Strip (BOSY · MOSY #1–#3 · EOSY)
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Container(
                      padding: const EdgeInsets.all(4),
                      decoration: BoxDecoration(
                        color: colors.surfaceContainerLow,
                        borderRadius: BorderRadius.circular(BasaRadius.medium),
                        border: Border.all(color: colors.outlineVariant.withValues(alpha: 0.7)),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          for (var i = 0; i < PhilIriRound.values.length; i++) ...[
                            if (i > 0) const SizedBox(width: 4),
                            _RoundStepPill(
                              label: PhilIriRound.values[i].label,
                              active: _round == PhilIriRound.values[i],
                              onTap: () => setState(() {
                                _round = PhilIriRound.values[i];
                                _receipt = null;
                                _filter = _LedgerFilter.all;
                                _page = 0;
                              }),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),

                  const SizedBox(height: 16),

                  // 3. Live Readiness Ledger + Round Sign-Off Dossier
                  LoadView<_SectionRoundData>(
                    where: 'PhilIriFinalize.round',
                    reloadKey: '${activeSection.id}-${_round.name}-$_roundReload',
                    loadingLabel: 'Loading ${_round.label} readiness…',
                    load: (vms) async {
                      final students = await vms.student.localStudents(activeSection.id!);
                      await vms.philIri.loadForSection(
                        activeSection.id!,
                        schoolYear: activeSection.schoolYear,
                        round: _round,
                      );
                      return _SectionRoundData(
                        students: students,
                        sessions: List.of(vms.philIri.assessments),
                      );
                    },
                    builder: (context, roundData, _) {
                      final ledger = _buildLedger(roundData.students, roundData.sessions);
                      final readyCount = ledger.where((e) => e.state == _ReadinessState.readyToLock).length;
                      final inProgressCount = ledger.where((e) => e.state == _ReadinessState.inProgress).length;
                      final finalizedCount = ledger.where((e) => e.state == _ReadinessState.finalized).length;
                      final notStartedCount = ledger.where((e) => e.state == _ReadinessState.notStarted).length;

                      final filtered = [
                        for (final e in ledger)
                          if ((_filter == _LedgerFilter.all ||
                                  (_filter == _LedgerFilter.readyToLock && e.state == _ReadinessState.readyToLock) ||
                                  (_filter == _LedgerFilter.inProgress && e.state == _ReadinessState.inProgress) ||
                                  (_filter == _LedgerFilter.finalized && e.state == _ReadinessState.finalized) ||
                                  (_filter == _LedgerFilter.notStarted && e.state == _ReadinessState.notStarted)) &&
                              matchesSearch(_search, [e.displayName, e.lrn]))
                            e,
                      ];

                      final totalPages = filtered.isEmpty ? 1 : ((filtered.length - 1) ~/ _rowsPerPage) + 1;
                      final safePage = _page.clamp(0, totalPages - 1);
                      final startIdx = safePage * _rowsPerPage;
                      final endIdx = (startIdx + _rowsPerPage).clamp(0, filtered.length);
                      final pageEntries = filtered.isEmpty
                          ? const <_LedgerEntry>[]
                          : filtered.sublist(startIdx, endIdx);

                      final allLocked = ledger.isNotEmpty &&
                          readyCount == 0 &&
                          inProgressCount == 0 &&
                          finalizedCount > 0 &&
                          notStartedCount == 0;

                      final sealAccent = readyCount > 0
                          ? colors.primary
                          : allLocked
                              ? colors.tertiary
                              : colors.onSurfaceVariant;

                      Widget buildSignOffDossier({double? fixedHeight}) {
                        final body = Padding(
                          padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                'PRE-FLIGHT IMPACT',
                                style: theme.textTheme.labelSmall?.copyWith(
                                  color: colors.onSurfaceVariant,
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: 0.8,
                                ),
                              ),
                              const SizedBox(height: 10),
                              _ImpactCheckRow(
                                icon: Icons.lock_open_rounded,
                                color: colors.primary,
                                count: readyCount,
                                title: readyCount == 1 ? 'session ready to lock' : 'sessions ready to lock',
                                subtitle: 'Frozen permanently with current thresholds',
                              ),
                              const SizedBox(height: 10),
                              Divider(height: 1, color: colors.outlineVariant.withValues(alpha: 0.35)),
                              const SizedBox(height: 10),
                              _ImpactCheckRow(
                                icon: Icons.pending_outlined,
                                color: colors.secondary,
                                count: inProgressCount,
                                title: inProgressCount == 1 ? 'session stays open' : 'sessions stay open',
                                subtitle: 'In-progress attempts are never locked early',
                              ),
                              const SizedBox(height: 10),
                              Divider(height: 1, color: colors.outlineVariant.withValues(alpha: 0.35)),
                              const SizedBox(height: 10),
                              _ImpactCheckRow(
                                icon: Icons.lock_rounded,
                                color: colors.tertiary,
                                count: finalizedCount,
                                title: 'already finalized',
                                subtitle: 'Previously sealed sessions are skipped',
                              ),
                              if (notStartedCount > 0) ...[
                                const SizedBox(height: 10),
                                Divider(height: 1, color: colors.outlineVariant.withValues(alpha: 0.35)),
                                const SizedBox(height: 10),
                                _ImpactCheckRow(
                                  icon: Icons.radio_button_unchecked,
                                  color: colors.onSurfaceVariant,
                                  count: notStartedCount,
                                  title: notStartedCount == 1 ? 'learner not started' : 'learners not started',
                                  subtitle: 'No ${_round.label} session recorded yet',
                                ),
                              ],
                              if (readyCount == 0) ...[
                                const SizedBox(height: 16),
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                                  decoration: BoxDecoration(
                                    color: colors.surfaceContainer,
                                    borderRadius: BorderRadius.circular(BasaRadius.small),
                                    border: Border.all(color: colors.outlineVariant.withValues(alpha: 0.45)),
                                  ),
                                  child: Text(
                                    allLocked
                                        ? 'Every learner in ${_sectionShortLabel(activeSection)} is finalized for ${_round.label}.'
                                        : finalizedCount > 0 && inProgressCount == 0
                                            ? 'All completed sessions in ${_round.label} are already locked.'
                                            : inProgressCount > 0
                                                ? 'Finish in-progress sessions first before finalizing ${_round.label}.'
                                                : 'No completed ${_round.label} sessions are ready to finalize yet.',
                                    style: theme.textTheme.bodySmall?.copyWith(color: colors.onSurfaceVariant),
                                  ),
                                ),
                              ],
                              if (_receipt != null &&
                                  _receipt!.round == _round &&
                                  _receipt!.sectionLabel == _sectionShortLabel(activeSection)) ...[
                                const SizedBox(height: 14),
                                Container(
                                  padding: const EdgeInsets.all(14),
                                  decoration: BoxDecoration(
                                    color: colors.tertiary.withValues(alpha: 0.12),
                                    borderRadius: BorderRadius.circular(BasaRadius.medium),
                                    border: Border.all(color: colors.tertiary.withValues(alpha: 0.45)),
                                  ),
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Row(
                                        children: [
                                          Icon(Icons.check_circle_rounded, size: 18, color: colors.tertiary),
                                          const SizedBox(width: 8),
                                          Expanded(
                                            child: Text(
                                              'Round closure recorded',
                                              style: theme.textTheme.labelLarge?.copyWith(
                                                color: colors.tertiary,
                                                fontWeight: FontWeight.w800,
                                              ),
                                            ),
                                          ),
                                          IconButton(
                                            tooltip: 'Dismiss receipt',
                                            visualDensity: VisualDensity.compact,
                                            padding: EdgeInsets.zero,
                                            constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
                                            onPressed: () => setState(() => _receipt = null),
                                            icon: Icon(Icons.close_rounded, size: 16, color: colors.onSurfaceVariant),
                                          ),
                                        ],
                                      ),
                                      const SizedBox(height: 6),
                                      Text(
                                        'Finalized now: ${_receipt!.finalizedNow} · '
                                        'Already locked: ${_receipt!.alreadyFinalized} · '
                                        'Left open: ${_receipt!.stillInProgress}',
                                        style: theme.textTheme.bodySmall?.copyWith(
                                          color: colors.onSurface,
                                          fontWeight: FontWeight.w600,
                                          fontFeatures: const [FontFeature.tabularFigures()],
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ],
                          ),
                        );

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
                              // Matching Tinted Header Bar
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 13),
                                decoration: BoxDecoration(
                                  color: colors.surfaceContainer,
                                  border: Border(bottom: BorderSide(color: colors.outlineVariant.withValues(alpha: 0.55))),
                                ),
                                child: Row(
                                  children: [
                                    Container(
                                      width: 34,
                                      height: 34,
                                      alignment: Alignment.center,
                                      decoration: BoxDecoration(
                                        color: sealAccent.withValues(alpha: 0.16),
                                        borderRadius: BorderRadius.circular(9),
                                      ),
                                      child: Icon(
                                        allLocked
                                            ? Icons.verified_outlined
                                            : readyCount > 0
                                                ? Icons.lock_open_rounded
                                                : Icons.lock_outline_rounded,
                                        size: 18,
                                        color: sealAccent,
                                      ),
                                    ),
                                    const SizedBox(width: 11),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            '${_round.label} Sign-Off Dossier',
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w800),
                                          ),
                                          Text(
                                            '${_sectionShortLabel(activeSection)} · SY ${activeSection.schoolYear}',
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: theme.textTheme.labelSmall?.copyWith(color: colors.onSurfaceVariant),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                              ),

                              if (_busy) const LinearProgressIndicator(minHeight: 2),

                              if (fixedHeight != null)
                                Expanded(
                                  child: Scrollbar(
                                    controller: _dossierScrollController,
                                    child: SingleChildScrollView(
                                      controller: _dossierScrollController,
                                      child: body,
                                    ),
                                  ),
                                )
                              else
                                body,

                              // Matching 60px Tinted Footer Bar
                              Container(
                                height: 60,
                                padding: const EdgeInsets.symmetric(horizontal: 18),
                                decoration: BoxDecoration(
                                  color: colors.surfaceContainer,
                                  border: Border(top: BorderSide(color: colors.outlineVariant.withValues(alpha: 0.55))),
                                ),
                                alignment: Alignment.center,
                                child: SizedBox(
                                  width: double.infinity,
                                  child: FilledButton.icon(
                                    onPressed: !_busy && readyCount > 0
                                        ? () => _finalizeRound(activeSection, readyCount, inProgressCount)
                                        : null,
                                    icon: Icon(
                                      readyCount > 0 ? Icons.lock_outline_rounded : Icons.task_alt_rounded,
                                      size: 17,
                                    ),
                                    label: Text(
                                      readyCount > 0
                                          ? 'Finalize $readyCount ${readyCount == 1 ? 'session' : 'sessions'}'
                                          : 'Finalize ${_round.label} round',
                                    ),
                                    style: FilledButton.styleFrom(minimumSize: const Size(0, 40)),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        );

                        if (fixedHeight == null) return card;
                        return SizedBox(height: fixedHeight, child: card);
                      }

                      Widget buildLedgerPanel({double? fixedHeight}) {
                        final rowsContent = ledger.isEmpty
                            ? const Padding(
                                padding: EdgeInsets.all(28),
                                child: EmptyNote(
                                  'No learners enrolled in this section yet.',
                                  icon: Icons.groups_outlined,
                                ),
                              )
                            : filtered.isEmpty
                                ? Padding(
                                    padding: const EdgeInsets.all(28),
                                    child: Column(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        const EmptyNote(
                                          'No learners match the current filter.',
                                          icon: Icons.filter_list_off_rounded,
                                        ),
                                        OutlinedButton(
                                          onPressed: () {
                                            _searchController.clear();
                                            setState(() {
                                              _search = '';
                                              _filter = _LedgerFilter.all;
                                              _page = 0;
                                            });
                                          },
                                          child: const Text('Show all learners'),
                                        ),
                                      ],
                                    ),
                                  )
                                : Column(
                                    crossAxisAlignment: CrossAxisAlignment.stretch,
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      for (var i = 0; i < pageEntries.length; i++) ...[
                                        if (i > 0)
                                          Divider(height: 1, color: colors.outlineVariant.withValues(alpha: 0.35)),
                                        _LedgerRowTile(
                                          entry: pageEntries[i],
                                          dateLabel: pageEntries[i].latestSession == null
                                              ? null
                                              : _formatDate(pageEntries[i].latestSession!.assessedAt),
                                          locking: _lockingAssessmentId != null &&
                                              _lockingAssessmentId == pageEntries[i].latestSession?.id,
                                          onOpen: pageEntries[i].latestSession?.id == null
                                              ? null
                                              : () => _openSession(pageEntries[i].latestSession!.id!),
                                          onLock: pageEntries[i].state == _ReadinessState.readyToLock
                                              ? () => _finalizeSingle(pageEntries[i])
                                              : null,
                                        ),
                                      ],
                                    ],
                                  );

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
                              // Matching Tinted Header Bar
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 13),
                                decoration: BoxDecoration(
                                  color: colors.surfaceContainer,
                                  border: Border(bottom: BorderSide(color: colors.outlineVariant.withValues(alpha: 0.55))),
                                ),
                                child: Row(
                                  children: [
                                    Container(
                                      width: 34,
                                      height: 34,
                                      alignment: Alignment.center,
                                      decoration: BoxDecoration(
                                        color: colors.primaryContainer.withValues(alpha: 0.7),
                                        borderRadius: BorderRadius.circular(9),
                                      ),
                                      child: Icon(Icons.fact_check_outlined, size: 18, color: colors.onPrimaryContainer),
                                    ),
                                    const SizedBox(width: 11),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            'Learner Readiness Ledger (${ledger.length})',
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w800),
                                          ),
                                          Text(
                                            'Click any learner with a session to inspect before sealing',
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: theme.textTheme.labelSmall?.copyWith(color: colors.onSurfaceVariant),
                                          ),
                                        ],
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    StatusChip(
                                      ledger.isEmpty
                                          ? '0% locked'
                                          : '${((finalizedCount / ledger.length) * 100).round()}% locked',
                                      tone: finalizedCount == ledger.length && ledger.isNotEmpty
                                          ? StatusTone.good
                                          : StatusTone.neutral,
                                      shrink: true,
                                    ),
                                  ],
                                ),
                              ),

                              // Progress bar + Filter & Search Toolbar
                              Padding(
                                padding: const EdgeInsets.fromLTRB(18, 12, 18, 12),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.stretch,
                                  children: [
                                    ClipRRect(
                                      borderRadius: BorderRadius.circular(999),
                                      child: SizedBox(
                                        height: 8,
                                        child: ledger.isEmpty
                                            ? ColoredBox(color: colors.surfaceContainerHighest)
                                            : Row(
                                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                                children: [
                                                  if (finalizedCount > 0)
                                                    Expanded(
                                                      flex: finalizedCount,
                                                      child: Tooltip(
                                                        message: 'Already locked: $finalizedCount',
                                                        child: ColoredBox(color: colors.tertiary),
                                                      ),
                                                    ),
                                                  if (readyCount > 0)
                                                    Expanded(
                                                      flex: readyCount,
                                                      child: Tooltip(
                                                        message: 'Ready to lock: $readyCount',
                                                        child: ColoredBox(color: colors.primary),
                                                      ),
                                                    ),
                                                  if (inProgressCount > 0)
                                                    Expanded(
                                                      flex: inProgressCount,
                                                      child: Tooltip(
                                                        message: 'In progress: $inProgressCount',
                                                        child: ColoredBox(color: colors.secondary),
                                                      ),
                                                    ),
                                                  if (notStartedCount > 0)
                                                    Expanded(
                                                      flex: notStartedCount,
                                                      child: Tooltip(
                                                        message: 'Not started: $notStartedCount',
                                                        child: ColoredBox(color: colors.surfaceContainerHighest),
                                                      ),
                                                    ),
                                                ],
                                              ),
                                      ),
                                    ),
                                    const SizedBox(height: 10),
                                    Wrap(
                                      spacing: 8,
                                      runSpacing: 8,
                                      alignment: WrapAlignment.spaceBetween,
                                      crossAxisAlignment: WrapCrossAlignment.center,
                                      children: [
                                        Wrap(
                                          spacing: 6,
                                          runSpacing: 6,
                                          children: [
                                            _LedgerFilterChip(
                                              label: 'All (${ledger.length})',
                                              active: _filter == _LedgerFilter.all,
                                              onTap: () => setState(() {
                                                _filter = _LedgerFilter.all;
                                                _page = 0;
                                              }),
                                            ),
                                            _LedgerFilterChip(
                                              label: 'Ready ($readyCount)',
                                              active: _filter == _LedgerFilter.readyToLock,
                                              accent: colors.primary,
                                              onTap: () => setState(() {
                                                _filter = _LedgerFilter.readyToLock;
                                                _page = 0;
                                              }),
                                            ),
                                            _LedgerFilterChip(
                                              label: 'In progress ($inProgressCount)',
                                              active: _filter == _LedgerFilter.inProgress,
                                              accent: colors.secondary,
                                              onTap: () => setState(() {
                                                _filter = _LedgerFilter.inProgress;
                                                _page = 0;
                                              }),
                                            ),
                                            _LedgerFilterChip(
                                              label: 'Locked ($finalizedCount)',
                                              active: _filter == _LedgerFilter.finalized,
                                              accent: colors.tertiary,
                                              onTap: () => setState(() {
                                                _filter = _LedgerFilter.finalized;
                                                _page = 0;
                                              }),
                                            ),
                                            if (notStartedCount > 0)
                                              _LedgerFilterChip(
                                                label: 'Not started ($notStartedCount)',
                                                active: _filter == _LedgerFilter.notStarted,
                                                onTap: () => setState(() {
                                                  _filter = _LedgerFilter.notStarted;
                                                  _page = 0;
                                                }),
                                              ),
                                          ],
                                        ),
                                        ConstrainedBox(
                                          constraints: const BoxConstraints(maxWidth: 220),
                                          child: SizedBox(
                                            height: 34,
                                            child: TextField(
                                              controller: _searchController,
                                              onChanged: (v) => setState(() {
                                                _search = v;
                                                _page = 0;
                                              }),
                                              style: theme.textTheme.bodySmall,
                                              decoration: InputDecoration(
                                                isDense: true,
                                                filled: true,
                                                fillColor: colors.surfaceContainer,
                                                contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                                                prefixIcon: const Icon(Icons.search_rounded, size: 15),
                                                prefixIconConstraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                                                hintText: 'Search learner or LRN…',
                                                suffixIcon: _search.isEmpty
                                                    ? null
                                                    : IconButton(
                                                        tooltip: 'Clear search',
                                                        padding: EdgeInsets.zero,
                                                        constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
                                                        icon: const Icon(Icons.close_rounded, size: 15),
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
                                        ),
                                      ],
                                    ),
                                  ],
                                ),
                              ),

                              Divider(height: 1, color: colors.outlineVariant.withValues(alpha: 0.55)),

                              // Scrollable rows inside fixed desktop height (or natural height on phone)
                              if (fixedHeight != null)
                                Expanded(
                                  child: Scrollbar(
                                    controller: _ledgerScrollController,
                                    child: SingleChildScrollView(
                                      controller: _ledgerScrollController,
                                      child: rowsContent,
                                    ),
                                  ),
                                )
                              else
                                rowsContent,

                              // Matching 60px Tinted Footer Bar
                              Container(
                                constraints: BoxConstraints(minHeight: fixedHeight != null ? 60 : 52),
                                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                                decoration: BoxDecoration(
                                  color: colors.surfaceContainer,
                                  border: Border(top: BorderSide(color: colors.outlineVariant.withValues(alpha: 0.55))),
                                ),
                                child: Wrap(
                                  spacing: 12,
                                  runSpacing: 8,
                                  alignment: WrapAlignment.spaceBetween,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  children: [
                                    Text(
                                      filtered.isEmpty
                                          ? '0 learners'
                                          : 'Showing ${startIdx + 1}–$endIdx of ${filtered.length} learners',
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
                                            onPressed: () =>
                                                controller.isOpen ? controller.close() : controller.open(),
                                            style: OutlinedButton.styleFrom(
                                              minimumSize: const Size(0, 32),
                                              padding: const EdgeInsets.symmetric(horizontal: 9),
                                            ),
                                            child: Row(
                                              mainAxisSize: MainAxisSize.min,
                                              children: [
                                                Text('$_rowsPerPage / pg'),
                                                const SizedBox(width: 2),
                                                const Icon(Icons.keyboard_arrow_down_rounded, size: 15),
                                              ],
                                            ),
                                          ),
                                        ),
                                        OutlinedButton.icon(
                                          onPressed: safePage > 0 ? () => setState(() => _page = safePage - 1) : null,
                                          icon: const Icon(Icons.chevron_left_rounded, size: 17),
                                          label: const Text('Prev'),
                                          style: OutlinedButton.styleFrom(
                                            minimumSize: const Size(0, 32),
                                            padding: const EdgeInsets.symmetric(horizontal: 9),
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
                                          onPressed: safePage + 1 < totalPages
                                              ? () => setState(() => _page = safePage + 1)
                                              : null,
                                          style: OutlinedButton.styleFrom(
                                            minimumSize: const Size(0, 32),
                                            padding: const EdgeInsets.symmetric(horizontal: 9),
                                          ),
                                          child: const Row(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              Text('Next'),
                                              SizedBox(width: 2),
                                              Icon(Icons.chevron_right_rounded, size: 17),
                                            ],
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

                        if (fixedHeight == null) return card;
                        return SizedBox(height: fixedHeight, child: card);
                      }

                      return LayoutBuilder(
                        builder: (context, box) {
                          if (box.maxWidth >= 920) {
                            const panelHeight = 520.0;
                            return Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Expanded(flex: 64, child: buildLedgerPanel(fixedHeight: panelHeight)),
                                const SizedBox(width: 16),
                                Expanded(flex: 36, child: buildSignOffDossier(fixedHeight: panelHeight)),
                              ],
                            );
                          }
                          return Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              buildSignOffDossier(),
                              const SizedBox(height: 16),
                              buildLedgerPanel(),
                            ],
                          );
                        },
                      );
                    },
                  ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}

class _ScopeMenuPill<T> extends StatelessWidget {
  final IconData icon;
  final String label;
  final T value;
  final List<T> options;
  final String Function(T) optionLabel;
  final ValueChanged<T> onChanged;

  const _ScopeMenuPill({
    required this.icon,
    required this.label,
    required this.value,
    required this.options,
    required this.optionLabel,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return MenuAnchor(
      style: MenuStyle(
        maximumSize: const WidgetStatePropertyAll(Size(300, 320)),
        shape: WidgetStatePropertyAll(
          RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(BasaRadius.medium),
            side: BorderSide(color: colors.outlineVariant.withValues(alpha: 0.7)),
          ),
        ),
      ),
      menuChildren: [
        for (final opt in options)
          MenuItemButton(
            leadingIcon: Icon(
              opt == value ? Icons.check_rounded : Icons.circle_outlined,
              size: 16,
              color: opt == value ? colors.primary : colors.onSurfaceVariant.withValues(alpha: 0.4),
            ),
            onPressed: () => onChanged(opt),
            child: Text(
              optionLabel(opt),
              style: TextStyle(fontWeight: opt == value ? FontWeight.w700 : FontWeight.w500),
            ),
          ),
      ],
      builder: (context, controller, _) => OutlinedButton(
        onPressed: () => controller.isOpen ? controller.close() : controller.open(),
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(0, 40),
          padding: const EdgeInsets.symmetric(horizontal: 12),
          backgroundColor: colors.surfaceContainerLow,
          foregroundColor: colors.onSurface,
          side: BorderSide(
            color: controller.isOpen ? colors.primary : colors.outlineVariant.withValues(alpha: 0.75),
          ),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(BasaRadius.medium)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 16, color: colors.primary),
            const SizedBox(width: 7),
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.labelLarge?.copyWith(fontWeight: FontWeight.w700),
              ),
            ),
            const SizedBox(width: 4),
            Icon(
              controller.isOpen ? Icons.keyboard_arrow_up_rounded : Icons.keyboard_arrow_down_rounded,
              size: 18,
              color: colors.onSurfaceVariant,
            ),
          ],
        ),
      ),
    );
  }
}

class _RoundStepPill extends StatelessWidget {
  final String label;
  final bool active;
  final VoidCallback onTap;

  const _RoundStepPill({required this.label, required this.active, required this.onTap});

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
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          child: Text(
            label,
            style: theme.textTheme.labelMedium?.copyWith(
              color: active ? colors.onPrimaryContainer : colors.onSurfaceVariant,
              fontWeight: active ? FontWeight.w800 : FontWeight.w600,
            ),
          ),
        ),
      ),
    );
  }
}

class _ImpactCheckRow extends StatelessWidget {
  final IconData icon;
  final Color color;
  final int count;
  final String title;
  final String subtitle;

  const _ImpactCheckRow({
    required this.icon,
    required this.color,
    required this.count,
    required this.title,
    required this.subtitle,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 32,
          height: 32,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: color.withValues(alpha: count > 0 ? 0.16 : 0.07),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Icon(icon, size: 16, color: count > 0 ? color : colors.onSurfaceVariant),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '$count $title',
                style: theme.textTheme.bodyMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                  color: count > 0 ? colors.onSurface : colors.onSurfaceVariant,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
              Text(
                subtitle,
                style: theme.textTheme.bodySmall?.copyWith(color: colors.onSurfaceVariant),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _LedgerFilterChip extends StatelessWidget {
  final String label;
  final bool active;
  final Color? accent;
  final VoidCallback onTap;

  const _LedgerFilterChip({
    required this.label,
    required this.active,
    required this.onTap,
    this.accent,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final tint = accent ?? colors.primary;
    return Material(
      color: active ? tint.withValues(alpha: 0.18) : colors.surfaceContainer,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(999),
        side: BorderSide(
          color: active ? tint.withValues(alpha: 0.6) : colors.outlineVariant.withValues(alpha: 0.55),
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
          child: Text(
            label,
            style: theme.textTheme.labelSmall?.copyWith(
              color: active ? tint : colors.onSurfaceVariant,
              fontWeight: active ? FontWeight.w800 : FontWeight.w600,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ),
      ),
    );
  }
}

class _LedgerRowTile extends StatelessWidget {
  final _LedgerEntry entry;
  final String? dateLabel;
  final bool locking;
  final VoidCallback? onOpen;
  final VoidCallback? onLock;

  const _LedgerRowTile({
    required this.entry,
    required this.dateLabel,
    required this.locking,
    required this.onOpen,
    required this.onLock,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    final (icon, accent, badgeLabel, tone) = switch (entry.state) {
      _ReadinessState.readyToLock => (
          Icons.lock_open_rounded,
          colors.primary,
          'Ready to lock',
          StatusTone.good,
        ),
      _ReadinessState.inProgress => (
          Icons.pending_outlined,
          colors.secondary,
          'Stays open',
          StatusTone.warn,
        ),
      _ReadinessState.finalized => (
          Icons.lock_rounded,
          colors.tertiary,
          'Locked',
          StatusTone.good,
        ),
      _ReadinessState.notStarted => (
          Icons.radio_button_unchecked,
          colors.onSurfaceVariant,
          'No session',
          StatusTone.neutral,
        ),
    };

    final metaParts = <String>[
      'LRN ${entry.lrn}',
      if (dateLabel != null) dateLabel!,
      if (entry.attemptCount > 1) '${entry.attemptCount} attempts',
    ];

    return InkWell(
      onTap: onOpen,
      child: DecoratedBox(
        decoration: BoxDecoration(
          border: Border(left: BorderSide(color: accent.withValues(alpha: 0.75), width: 3)),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          child: Row(
            children: [
              Container(
                width: 34,
                height: 34,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(9),
                ),
                child: Icon(icon, size: 17, color: accent),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      entry.displayName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      metaParts.join(' · '),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colors.onSurfaceVariant,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              if (onLock != null)
                FilledButton.icon(
                  onPressed: locking ? null : onLock,
                  style: FilledButton.styleFrom(
                    backgroundColor: colors.primaryContainer,
                    foregroundColor: colors.onPrimaryContainer,
                    side: BorderSide(color: colors.primary.withValues(alpha: 0.45)),
                    minimumSize: const Size(0, 32),
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                  ),
                  icon: locking
                      ? const SizedBox(width: 13, height: 13, child: CircularProgressIndicator(strokeWidth: 2))
                      : const Icon(Icons.lock_outline_rounded, size: 14),
                  label: const Text('Lock'),
                )
              else
                StatusChip(badgeLabel, tone: tone, shrink: true),
              if (onOpen != null) ...[
                const SizedBox(width: 6),
                Icon(Icons.chevron_right_rounded, size: 18, color: colors.onSurfaceVariant),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
