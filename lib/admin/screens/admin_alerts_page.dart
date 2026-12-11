import 'package:flutter/material.dart';
import 'package:novaride/admin/console_format.dart';
import 'package:novaride/admin/data/fleet_repository.dart';
import 'package:novaride/admin/state/admin_session.dart';
import 'package:novaride/admin/state/alert_incidents.dart';
import 'package:novaride/admin/state/fleet_scope.dart';
import 'package:novaride/admin/state/fleet_controller.dart';
import 'package:novaride/admin/widgets/alert_feed_tile.dart';
import 'package:novaride/admin/widgets/alert_source_tag.dart';
import 'package:novaride/admin/widgets/filter_controls.dart';
import 'package:novaride/admin/widgets/helmet_event_tile.dart';
import 'package:novaride/admin/widgets/kpi_card.dart';
import 'package:novaride/admin/widgets/status_pill.dart';
import 'package:novaride/shared/models/models.dart';
import 'package:novaride/shared/theme.dart';

enum _AlertSort { newest, oldest, priority }

extension _AlertSortLabel on _AlertSort {
  String get label => switch (this) {
    _AlertSort.newest => 'Newest',
    _AlertSort.oldest => 'Oldest',
    _AlertSort.priority => 'Priority',
  };
}

/// Alert triage — where the console stops being a monitor and becomes a
/// response tool.
///
/// The research problem is time-to-response, so this page is built around
/// moving an alert through open → acknowledged → dispatched → resolved and
/// recording who did it. Filters exist because an operator with forty alerts
/// on the board needs the three that matter.
class AdminAlertsPage extends StatefulWidget {
  /// Search text pushed in by a cross-tab jump (the roster's "View alerts").
  final String? prefillQuery;

  /// Alert to open straight away, pushed in by the map's "View on Alerts
  /// page". Clears the filters so the alert is in the list beside its
  /// detail panel.
  final String? prefillAlertId;

  /// Bumped by the shell on every jump so requesting the same rider twice
  /// still re-applies the filter.
  final int prefillToken;

  const AdminAlertsPage({
    super.key,
    this.prefillQuery,
    this.prefillAlertId,
    this.prefillToken = 0,
  });

  @override
  State<AdminAlertsPage> createState() => _AdminAlertsPageState();
}

class _AdminAlertsPageState extends State<AdminAlertsPage> {
  /// Matches the dashboard's breakpoint: below this the detail panel stops
  /// sitting beside the list and reflows above it in one scrolling column.
  static const _stackBreakpoint = 1100.0;

  /// Below this page height the wide layout's fixed parts — KPI row, filter
  /// bar, list-card header — leave no room for the queue itself, so the
  /// page scrolls as a whole instead. A 720p projector minus browser chrome
  /// is about 570 and stays on the wide layout.
  static const _minWideHeight = 480.0;

  final TextEditingController _searchController = TextEditingController();

  /// Empty means "no filter" rather than "match nothing" — an empty set is
  /// the natural state and avoids seeding every enum value up front.
  final Set<AlertStatus> _statusFilter = {};
  final Set<AlertType> _typeFilter = {};

  String _query = '';
  _AlertSort _sort = _AlertSort.newest;
  String? _selectedId;

  /// Helmet-reported events that pass the filters, refreshed every build.
  List<HelmetEvent> _visibleEvents = const [];

  @override
  void initState() {
    super.initState();
    _applyPrefill();
  }

  @override
  void didUpdateWidget(AdminAlertsPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.prefillToken != oldWidget.prefillToken) _applyPrefill();
  }

  /// A jump replaces the search text and clears the chips, so the operator
  /// lands on every alert for that rider rather than an accidental
  /// intersection with filters they left set earlier.
  void _applyPrefill() {
    final alertId = widget.prefillAlertId;
    if (alertId != null && alertId.isNotEmpty) {
      _searchController.clear();
      _query = '';
      _statusFilter.clear();
      _typeFilter.clear();
      _selectedId = alertId;
      return;
    }
    final query = widget.prefillQuery;
    if (query == null || query.isEmpty) return;

    _searchController.text = query;
    _query = query.trim().toLowerCase();
    _statusFilter.clear();
    _typeFilter.clear();
    _selectedId = null;
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final fleet = FleetScope.of(context);

    return ListenableBuilder(
      listenable: fleet,
      builder: (context, _) {
        // Repeated SOS presses from one rider are one row (groupIncidents).
        final visible = groupIncidents(
          _applyFilters(fleet),
          window: FleetController.sameIncidentWindow,
        );
        _visibleEvents = _filterHelmetEvents(fleet);

        // The selection survives the simulation ageing an alert off the
        // board, so resolve the id every build instead of holding the object.
        // Grouped over every alert, not just the filtered ones, so the
        // panel lists all of an incident's presses whatever the filters.
        final selectedId = _selectedId;
        final selected = selectedId == null
            ? null
            : groupIncidents(
                fleet.alerts,
                window: FleetController.sameIncidentWindow,
              ).where((i) => i.contains(selectedId)).firstOrNull;

        return LayoutBuilder(
          builder: (context, constraints) {
            // Too narrow for two panes, or too short for a fixed-height
            // column: either way the whole page scrolls.
            final stacked =
                constraints.maxWidth < _stackBreakpoint ||
                constraints.maxHeight < _minWideHeight;
            // The KPI row is sized to the width the cards actually get —
            // inside this padding. Sizing them to the outer width left the
            // fifth card 32px short of fitting, so it wrapped onto a second
            // row at every width and took 170px from the queue below.
            final contentWidth = constraints.maxWidth - 32;
            return Padding(
              padding: const EdgeInsets.all(16),
              child: stacked
                  ? _buildStacked(fleet, visible, selected, contentWidth)
                  : _buildWide(fleet, visible, selected, contentWidth),
            );
          },
        );
      },
    );
  }

  // ----------------------------------------------------------------- layout

  Widget _buildWide(
    FleetController fleet,
    List<AlertIncident> visible,
    AlertIncident? selected,
    double width,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _buildKpiRow(fleet, width),
        const SizedBox(height: 12),
        _buildFilterBar(),
        const SizedBox(height: 12),
        Expanded(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(child: _buildListCard(visible, scrollable: true)),
              if (selected != null) ...[
                const SizedBox(width: 12),
                SizedBox(
                  width: 380,
                  child: SingleChildScrollView(
                    child: _AlertDetailPanel(
                      incident: selected,
                      fleet: fleet,
                      role: AdminSessionScope.of(context).role,
                      onClose: () => setState(() => _selectedId = null),
                      onAcknowledge: () => _acknowledge(fleet, selected),
                      onDispatch: () => _promptDispatch(fleet, selected),
                      onResolve: () => _resolve(fleet, selected),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildStacked(
    FleetController fleet,
    List<AlertIncident> visible,
    AlertIncident? selected,
    double width,
  ) {
    return SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _buildKpiRow(fleet, width),
          const SizedBox(height: 12),
          _buildFilterBar(),
          const SizedBox(height: 12),
          if (selected != null) ...[
            _AlertDetailPanel(
              incident: selected,
              fleet: fleet,
              role: AdminSessionScope.of(context).role,
              onClose: () => setState(() => _selectedId = null),
              onAcknowledge: () => _acknowledge(fleet, selected),
              onDispatch: () => _promptDispatch(fleet, selected),
              onResolve: () => _resolve(fleet, selected),
            ),
            const SizedBox(height: 12),
          ],
          _buildListCard(visible, scrollable: false),
        ],
      ),
    );
  }

  // -------------------------------------------------------------------- KPIs

  Widget _buildKpiRow(FleetController fleet, double width) {
    final counts = {for (final s in AlertStatus.values) s: 0};
    for (final a in fleet.alerts) {
      counts[a.status] = counts[a.status]! + 1;
    }

    final now = DateTime.now();
    final resolvedToday = fleet.alerts.where((a) {
      final at = a.reachedAt(AlertStatus.resolved);
      return at != null &&
          at.year == now.year &&
          at.month == now.month &&
          at.day == now.day;
    }).length;

    final cards = <Widget>[
      KpiCard(
        label: 'Open',
        value: '${counts[AlertStatus.open]}',
        caption: '${fleet.openCriticalCount} critical active',
        icon: Icons.error_outline,
        accent: NovaColors.red,
        alarmed: counts[AlertStatus.open]! > 0,
      ),
      KpiCard(
        label: 'Acknowledged',
        value: '${counts[AlertStatus.acknowledged]}',
        caption: 'operator has the call',
        icon: Icons.visibility_outlined,
        accent: NovaColors.cyan,
      ),
      KpiCard(
        label: 'Dispatched',
        value: '${counts[AlertStatus.dispatched]}',
        caption: 'responders en route',
        icon: Icons.local_shipping_outlined,
        accent: NovaColors.pink,
      ),
      KpiCard(
        label: 'Resolved Today',
        value: '$resolvedToday',
        caption: 'closed this session',
        icon: Icons.check_circle_outline,
        accent: NovaColors.green,
      ),
      KpiCard(
        label: 'Avg. Response',
        value: formatDuration(fleet.averageAcknowledgeTime),
        caption: 'alert → acknowledged',
        icon: Icons.timer_outlined,
        accent: NovaColors.amber,
      ),
    ];

    final perRow = kpiCardsPerRow(width);
    const spacing = 10.0;
    final cardWidth = (width - spacing * (perRow - 1)) / perRow;

    return Wrap(
      spacing: spacing,
      runSpacing: spacing,
      children: [
        for (final card in cards) SizedBox(width: cardWidth, child: card),
      ],
    );
  }

  // ------------------------------------------------------------- filter bar

  Widget _buildFilterBar() {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: NovaColors.card,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: NovaColors.cardBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 10,
            runSpacing: 10,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              SizedBox(width: 260, child: _buildSearchField()),
              _buildSortControl(),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              const FilterGroupLabel('STATUS'),
              for (final status in AlertStatus.values)
                FilterChipButton(
                  label: status.label,
                  color: StatusPill.colorForAlert(status),
                  selected: _statusFilter.contains(status),
                  onTap: () => setState(() {
                    _statusFilter.contains(status)
                        ? _statusFilter.remove(status)
                        : _statusFilter.add(status);
                  }),
                ),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              const FilterGroupLabel('TYPE'),
              for (final type in AlertType.values)
                FilterChipButton(
                  label: type.label,
                  color: AlertFeedTile.colorFor(type),
                  selected: _typeFilter.contains(type),
                  onTap: () => setState(() {
                    _typeFilter.contains(type)
                        ? _typeFilter.remove(type)
                        : _typeFilter.add(type);
                  }),
                ),
              if (_statusFilter.isNotEmpty ||
                  _typeFilter.isNotEmpty ||
                  _query.isNotEmpty)
                FilterChipButton(
                  label: 'Clear filters',
                  color: NovaColors.secondaryText,
                  selected: false,
                  onTap: () => setState(() {
                    _statusFilter.clear();
                    _typeFilter.clear();
                    _searchController.clear();
                    _query = '';
                  }),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildSearchField() {
    return TextField(
      controller: _searchController,
      onChanged: (value) => setState(() => _query = value.trim().toLowerCase()),
      style: const TextStyle(color: NovaColors.primaryText, fontSize: 13),
      decoration: InputDecoration(
        isDense: true,
        hintText: 'Rider, helmet ID, alert ID, address',
        hintStyle: const TextStyle(
          color: NovaColors.secondaryText,
          fontSize: 12.5,
        ),
        prefixIcon: const Icon(
          Icons.search,
          size: 18,
          color: NovaColors.secondaryText,
        ),
        filled: true,
        fillColor: NovaColors.background,
        contentPadding: const EdgeInsets.symmetric(
          vertical: 12,
          horizontal: 12,
        ),
        border: _searchBorder(NovaColors.cardBorder),
        enabledBorder: _searchBorder(NovaColors.cardBorder),
        focusedBorder: _searchBorder(NovaColors.cyan),
      ),
    );
  }

  OutlineInputBorder _searchBorder(Color color) => OutlineInputBorder(
    borderRadius: BorderRadius.circular(10),
    borderSide: BorderSide(color: color),
  );

  Widget _buildSortControl() {
    return PopupMenuButton<_AlertSort>(
      initialValue: _sort,
      color: NovaColors.card,
      tooltip: 'Sort alerts',
      onSelected: (value) => setState(() => _sort = value),
      itemBuilder: (context) => [
        for (final option in _AlertSort.values)
          PopupMenuItem(
            value: option,
            child: Text(
              option.label,
              style: const TextStyle(
                color: NovaColors.primaryText,
                fontSize: 13,
              ),
            ),
          ),
      ],
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
        decoration: BoxDecoration(
          color: NovaColors.background,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: NovaColors.cardBorder),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Icons.swap_vert,
              size: 16,
              color: NovaColors.secondaryText,
            ),
            const SizedBox(width: 7),
            Text(
              'Sort: ${_sort.label}',
              style: const TextStyle(
                color: NovaColors.primaryText,
                fontSize: 12.5,
              ),
            ),
          ],
        ),
      ),
    );
  }

  // -------------------------------------------------------------- alert list

  Widget _buildListCard(
    List<AlertIncident> visible, {
    required bool scrollable,
  }) {
    final header = Row(
      children: [
        const Text(
          'Alert queue',
          style: TextStyle(
            color: NovaColors.primaryText,
            fontSize: 15,
            fontWeight: FontWeight.w700,
          ),
        ),
        const Spacer(),
        Text(
          '${visible.length} shown',
          style: const TextStyle(color: NovaColors.secondaryText, fontSize: 12),
        ),
      ],
    );

    // Helmet-reported events lead the queue: they are the ones nobody has
    // looked at yet. They are not alerts and are not counted as such.
    final events = _visibleEvents;
    final rows = <Widget Function()>[
      if (events.isNotEmpty) () => _eventsHeader(events.length),
      for (final e in events) () => _eventTileFor(e),
      for (final incident in visible) () => _tileFor(incident),
    ];

    final Widget body;
    if (visible.isEmpty && events.isEmpty) {
      body = const _EmptyState();
    } else if (scrollable) {
      body = ListView.builder(
        padding: const EdgeInsets.only(top: 4),
        itemCount: rows.length,
        itemBuilder: (context, i) => rows[i](),
      );
    } else {
      body = Column(children: [for (final row in rows) row()]);
    }

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: NovaColors.card,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: NovaColors.cardBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: scrollable ? MainAxisSize.max : MainAxisSize.min,
        children: [
          header,
          const SizedBox(height: 12),
          if (scrollable) Expanded(child: body) else body,
        ],
      ),
    );
  }

  Widget _tileFor(AlertIncident incident) {
    final selected = _selectedId != null && incident.contains(_selectedId!);
    return AlertFeedTile(
      key: ValueKey(incident.id),
      alert: incident.display,
      count: incident.count,
      selected: selected,
      onTap: () => setState(() => _selectedId = selected ? null : incident.id),
    );
  }

  Widget _eventsHeader(int count) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Text(
      '${kUnconfirmedFromHelmet.toUpperCase()} · $count',
      style: const TextStyle(
        color: NovaColors.amber,
        fontSize: 10,
        fontWeight: FontWeight.w700,
        letterSpacing: 0.9,
      ),
    ),
  );

  /// Super Admins and dispatchers may open an event; a viewer, or an event
  /// from a helmet nobody is paired to, gets the reason instead.
  Widget _eventTileFor(HelmetEvent event) {
    final fleet = FleetScope.of(context);
    final role = AdminSessionScope.of(context).role;
    final String? reason;
    if (!role.canActOnAlerts) {
      reason = 'Read-only — ${role.label} cannot open alerts.';
    } else if (event.riderId == null) {
      reason = 'No rider is paired to ${event.deviceId}, so it cannot be '
          'opened as an alert.';
    } else if (!fleet.canOpenHelmetEvents) {
      reason = 'This data source cannot open helmet events.';
    } else {
      reason = null;
    }
    return HelmetEventTile(
      key: ValueKey('event-${event.id}'),
      event: event,
      onOpen: reason == null ? () => _openHelmetEvent(fleet, event) : null,
      disabledReason: reason,
      // Anyone who may act on alerts may dismiss, paired rider or not.
      onDismiss: role.canActOnAlerts
          ? () => _dismissHelmetEvent(fleet, event)
          : null,
    );
  }

  /// Asks for the one-line reason, then hides the event on this console.
  Future<void> _dismissHelmetEvent(
    FleetController fleet,
    HelmetEvent event,
  ) async {
    final reason = await showDialog<String>(
      context: context,
      builder: (_) => _DismissEventDialog(event: event),
    );
    if (reason == null || !mounted) return;
    fleet.dismissHelmetEvent(
      event,
      reason: reason,
      actor: AdminSessionScope.of(context).name,
    );
  }

  Future<void> _openHelmetEvent(FleetController fleet, HelmetEvent event) {
    return _run(() async {
      final id = await fleet.openHelmetEventAsAlert(
        event,
        actor: AdminSessionScope.of(context).name,
      );
      if (mounted) setState(() => _selectedId = id);
    });
  }

  /// Events match the same search and type chips as alerts. They have no
  /// workflow status, so any status chip leaves them out.
  List<HelmetEvent> _filterHelmetEvents(FleetController fleet) {
    if (_statusFilter.isNotEmpty) return const [];
    return [
      for (final e in fleet.helmetEvents)
        if ((_typeFilter.isEmpty || _typeFilter.contains(e.kind.alertType)) &&
            (_query.isEmpty ||
                [
                  e.riderName ?? '',
                  e.riderId ?? '',
                  e.deviceId,
                  e.id,
                  e.detail,
                ].join(' ').toLowerCase().contains(_query)))
          e,
    ];
  }

  // ----------------------------------------------------------- filter + sort

  List<AlertEvent> _applyFilters(FleetController fleet) {
    final matches = fleet.alerts.where((alert) {
      // A crash its rider cancelled is over: off the board unless the
      // operator asks for it with the "Cancelled by rider" chip. Reports
      // still lists it.
      if (alert.status == AlertStatus.cancelled &&
          !_statusFilter.contains(AlertStatus.cancelled)) {
        return false;
      }
      if (_statusFilter.isNotEmpty && !_statusFilter.contains(alert.status)) {
        return false;
      }
      if (_typeFilter.isNotEmpty && !_typeFilter.contains(alert.type)) {
        return false;
      }
      if (_query.isEmpty) return true;

      final helmetId = fleet.riderFor(alert.riderId)?.helmetId ?? '';
      final haystack = [
        alert.riderName,
        helmetId,
        alert.id,
        alert.address,
      ].join(' ').toLowerCase();
      return haystack.contains(_query);
    }).toList();

    matches.sort(switch (_sort) {
      _AlertSort.newest => (a, b) => b.timestamp.compareTo(a.timestamp),
      _AlertSort.oldest => (a, b) => a.timestamp.compareTo(b.timestamp),
      // Critical first; ties keep newest-first so the freshest crash leads.
      _AlertSort.priority => (a, b) {
        final byPriority = FleetController.priorityOf(
          a,
        ).index.compareTo(FleetController.priorityOf(b).index);
        if (byPriority != 0) return byPriority;
        return b.timestamp.compareTo(a.timestamp);
      },
    });

    return matches;
  }

  // ---------------------------------------------------------------- actions

  /// Every mutation goes through here: the controller rejects an illegal
  /// transition with a descriptive [StateError], and the operator sees why
  /// instead of watching a button do nothing. A store that refuses the write
  /// after the rule check passed arrives as a [FleetWriteException] whose
  /// message was written for the operator. Anything else is a bug, not a
  /// message: it is logged with its stack and the operator gets one fixed
  /// sentence — never the exception's own text, which would put a provider
  /// error code or a document path on screen.
  Future<void> _run(Future<void> Function() action) async {
    try {
      await action();
    } on StateError catch (error) {
      _toast(error.message);
    } on FleetWriteException catch (error) {
      _toast(error.message);
    } catch (error, stack) {
      debugPrint('AdminAlertsPage: alert action threw $error\n$stack');
      _toast(
        'The change was not saved. Try again, and tell a Super Admin if it '
        'keeps happening.',
      );
    }
  }

  void _toast(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: NovaColors.red,
        behavior: SnackBarBehavior.floating,
        duration: const Duration(seconds: 4),
      ),
    );
  }

  /// The ids a lifecycle step to [target] applies to: every member of the
  /// incident at the incident's own (least advanced) status. A member
  /// already past it is left alone. When the incident itself cannot take
  /// the step, the least advanced member is returned anyway, so the
  /// controller's refusal reaches the operator instead of a silent no-op.
  static List<String> _stepTargets(AlertIncident incident, AlertStatus target) {
    final at = incident.status;
    final ids = [
      for (final m in incident.members)
        if (m.status == at && m.status.canTransitionTo(target)) m.id,
    ];
    if (ids.isNotEmpty) return ids;
    return [incident.members.firstWhere((m) => m.status == at).id];
  }

  void _acknowledge(FleetController fleet, AlertIncident incident) {
    final actor = AdminSessionScope.of(context).name;
    _run(() async {
      for (final id in _stepTargets(incident, AlertStatus.acknowledged)) {
        await fleet.acknowledgeAlert(id, actor: actor);
      }
    });
  }

  void _resolve(FleetController fleet, AlertIncident incident) {
    final actor = AdminSessionScope.of(context).name;
    _run(() async {
      for (final id in _stepTargets(incident, AlertStatus.resolved)) {
        await fleet.resolveAlert(id, actor: actor);
      }
    });
  }

  Future<void> _promptDispatch(
    FleetController fleet,
    AlertIncident incident,
  ) async {
    final result = await showDialog<_DispatchChoice>(
      context: context,
      builder: (_) => _DispatchDialog(alert: incident.display),
    );
    if (result == null || !mounted) return;

    final actor = AdminSessionScope.of(context).name;
    _run(() async {
      for (final id in _stepTargets(incident, AlertStatus.dispatched)) {
        await fleet.dispatchAlert(
          id,
          actor: actor,
          responder: result.responder,
          note: result.note,
        );
      }
    });
  }
}

// ---------------------------------------------------------------- detail pane

/// Everything an operator needs to act on one alert: who and where, what the
/// helmet was reporting, what has been done so far, and what can be done next.
class _AlertDetailPanel extends StatelessWidget {
  /// The alert, or the repeated SOS presses shown as one incident.
  final AlertIncident incident;
  final FleetController fleet;

  /// The incident's first alert, with the incident's status.
  AlertEvent get alert => incident.display;

  /// Decides whether the lifecycle actions are live or read-only.
  final AdminRole role;

  final VoidCallback onClose;
  final VoidCallback onAcknowledge;
  final VoidCallback onDispatch;
  final VoidCallback onResolve;

  const _AlertDetailPanel({
    required this.incident,
    required this.fleet,
    required this.role,
    required this.onClose,
    required this.onAcknowledge,
    required this.onDispatch,
    required this.onResolve,
  });

  @override
  Widget build(BuildContext context) {
    final rider = fleet.riderFor(alert.riderId);
    final telemetry = fleet.telemetryFor(alert.riderId);
    final district = FleetController.districtOf(alert);
    final lastKnown = alert.lastKnownFix;

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: NovaColors.card,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: NovaColors.cardBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          _buildHeader(),
          const SizedBox(height: 14),
          _section('RIDER'),
          _row('Name', rider?.fullName ?? alert.riderName),
          _row('Rider ID', alert.riderId),
          _row('Helmet ID', rider?.helmetId ?? 'unassigned'),
          _row('Phone', rider?.phone ?? '—'),
          if (rider != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: StatusPill.rider(fleet.effectiveStatusOf(rider)),
            ),
          const SizedBox(height: 14),
          _section('TELEMETRY SNAPSHOT'),
          if (telemetry == null)
            _muted('No helmet telemetry for this rider.')
          else ...[
            _row(
              'Speed',
              telemetry.speedLabel,
              valueColor: telemetry.speedKmh == null
                  ? NovaColors.secondaryText
                  : null,
            ),
            _row(
              'Battery',
              // The RTDB firmware sends no battery level.
              telemetry.batteryPct == null
                  ? 'Not reported'
                  : telemetry.batteryLabel,
              valueColor: telemetry.batteryPct == null
                  ? NovaColors.secondaryText
                  : null,
            ),
            _row(
              'Alcohol',
              telemetry.alcoholLabel,
              valueColor: switch (telemetry.alcoholDetected) {
                true => NovaColors.amber,
                false => null,
                null => NovaColors.secondaryText,
              },
            ),
            _row('GPS fix', telemetry.gpsFix ? 'Locked' : 'No fix'),
          ],
          const SizedBox(height: 14),
          _section('LOCATION'),
          _row('Location', alert.address),
          if (alert.positionAgeLabel != null)
            Padding(
              padding: const EdgeInsets.only(left: 92, bottom: 5),
              child: AlertPositionAge(alert, fontSize: 12),
            ),
          _row(
            'District',
            district?.name ?? (alert.hasPosition ? kOutsideCoverage : '—'),
          ),
          _row(
            'Coordinates',
            alert.hasPosition
                ? '${alert.lat!.toStringAsFixed(5)}, '
                      '${alert.lng!.toStringAsFixed(5)}'
                : 'Not reported with the alert',
            valueColor: alert.hasPosition ? null : NovaColors.secondaryText,
          ),
          if (!alert.hasPosition && lastKnown != null)
            _row(
              'Last known',
              '${lastKnown.lat.toStringAsFixed(5)}, '
                  '${lastKnown.lng.toStringAsFixed(5)} · '
                  '${lastKnown.source.label} · ${formatManila(lastKnown.at)}',
              valueColor: NovaColors.amber,
            ),
          if (incident.isGroup) ...[
            const SizedBox(height: 14),
            _section('SOS PRESSED ${incident.count} TIMES'),
            for (final m in incident.members)
              _row(formatClock(m.timestamp), '${m.id} · ${m.status.label}'),
            _muted(
              'Shown as one incident. Each press is still its own record; '
              'actions here apply to every press at the incident\'s status.',
            ),
          ],
          const SizedBox(height: 14),
          _section('RESPONSE TIMELINE'),
          _AlertTimeline(alert: alert),
          const SizedBox(height: 14),
          _section('ACTIONS'),
          _buildActions(),
        ],
      ),
    );
  }

  Widget _buildHeader() {
    final color = AlertFeedTile.colorFor(alert.type);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 34,
          height: 34,
          decoration: BoxDecoration(
            color: color.withValues(alpha: 0.15),
            borderRadius: BorderRadius.circular(9),
          ),
          child: Icon(
            AlertFeedTile.iconFor(alert.type),
            color: color,
            size: 18,
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                alert.type.label,
                style: TextStyle(
                  color: color,
                  fontSize: 15,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 3),
              Text(
                '${alert.id} · raised ${formatClock(alert.timestamp)}',
                style: const TextStyle(
                  color: NovaColors.secondaryText,
                  fontSize: 11,
                ),
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  AlertStatusPill(alert),
                  AlertSourceTag(alert.source),
                ],
              ),
            ],
          ),
        ),
        IconButton(
          onPressed: onClose,
          tooltip: 'Close panel',
          icon: const Icon(
            Icons.close,
            size: 18,
            color: NovaColors.secondaryText,
          ),
        ),
      ],
    );
  }

  /// All three lifecycle actions stay tappable, with the legal next step
  /// filled and the rest muted. Attempting an out-of-order action surfaces
  /// the controller's rejection in a SnackBar — the protocol is enforced and
  /// visible, rather than hidden behind a disabled button.
  Widget _buildActions() {
    if (alert.status == AlertStatus.resolved) {
      return _muted('This incident is closed. No further action available.');
    }

    // Read-only roles see the workflow but cannot drive it, so the console
    // still explains what would happen next.
    final allowed = role.canActOnAlerts;

    final buttons = Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        _ActionButton(
          label: 'Acknowledge',
          icon: Icons.visibility_outlined,
          color: NovaColors.cyan,
          primary:
              allowed && alert.status.canTransitionTo(AlertStatus.acknowledged),
          enabled: allowed,
          onPressed: onAcknowledge,
        ),
        _ActionButton(
          label: 'Dispatch',
          icon: Icons.local_shipping_outlined,
          color: NovaColors.pink,
          primary:
              allowed && alert.status.canTransitionTo(AlertStatus.dispatched),
          enabled: allowed,
          onPressed: onDispatch,
        ),
        _ActionButton(
          label: 'Resolve',
          icon: Icons.check_circle_outline,
          color: NovaColors.green,
          primary:
              allowed && alert.status.canTransitionTo(AlertStatus.resolved),
          enabled: allowed,
          onPressed: onResolve,
        ),
      ],
    );

    if (allowed) return buttons;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Tooltip(message: role.restrictionMessage, child: buttons),
        const SizedBox(height: 8),
        Row(
          children: [
            const Icon(Icons.lock_outline, size: 13, color: NovaColors.amber),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                'Read-only — ${role.label} cannot act on alerts.',
                style: const TextStyle(color: NovaColors.amber, fontSize: 11.5),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _section(String title) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Text(
      title,
      style: const TextStyle(
        color: NovaColors.secondaryText,
        fontSize: 10,
        fontWeight: FontWeight.w700,
        letterSpacing: 0.9,
      ),
    ),
  );

  Widget _row(String label, String value, {Color? valueColor}) => Padding(
    padding: const EdgeInsets.only(bottom: 5),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 92,
          child: Text(
            label,
            style: const TextStyle(
              color: NovaColors.secondaryText,
              fontSize: 12,
            ),
          ),
        ),
        Expanded(
          child: Text(
            value,
            style: TextStyle(
              color: valueColor ?? NovaColors.primaryText,
              fontSize: 12.5,
              fontWeight: valueColor == null
                  ? FontWeight.w400
                  : FontWeight.w700,
            ),
          ),
        ),
      ],
    ),
  );

  Widget _muted(String text) => Text(
    text,
    style: const TextStyle(color: NovaColors.secondaryText, fontSize: 12),
  );
}

/// Vertical audit trail. The first node is the alert firing itself — it has
/// no [AlertAction] behind it, but a timeline that starts at "acknowledged"
/// hides the number that matters most.
class _AlertTimeline extends StatelessWidget {
  final AlertEvent alert;

  const _AlertTimeline({required this.alert});

  @override
  Widget build(BuildContext context) {
    final nodes = <Widget>[
      _node(
        color: AlertFeedTile.colorFor(alert.type),
        title: 'Alert raised',
        subtitle: 'Helmet ${alert.type.label.toLowerCase()}',
        at: alert.timestamp,
        isLast: alert.history.isEmpty,
      ),
    ];

    for (var i = 0; i < alert.history.length; i++) {
      final action = alert.history[i];
      final elapsed = action.at.difference(alert.timestamp);
      final detail = <String>[
        action.actorName,
        if (action.responder != null) action.responder!.label,
        '+${formatDuration(elapsed)}',
      ].join(' · ');

      nodes.add(
        _node(
          color: StatusPill.colorForAlert(action.toStatus),
          title: action.toStatus.label,
          subtitle: detail,
          note: action.note,
          at: action.at,
          isLast: i == alert.history.length - 1,
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: nodes,
    );
  }

  Widget _node({
    required Color color,
    required String title,
    required String subtitle,
    required DateTime at,
    required bool isLast,
    String? note,
  }) {
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Column(
            children: [
              Container(
                width: 10,
                height: 10,
                margin: const EdgeInsets.only(top: 3),
                decoration: BoxDecoration(color: color, shape: BoxShape.circle),
              ),
              if (!isLast)
                Expanded(
                  child: Container(width: 1.5, color: NovaColors.cardBorder),
                ),
            ],
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Padding(
              padding: EdgeInsets.only(bottom: isLast ? 0 : 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          title,
                          style: const TextStyle(
                            color: NovaColors.primaryText,
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      Text(
                        formatClock(at),
                        style: const TextStyle(
                          color: NovaColors.secondaryText,
                          fontSize: 10.5,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    style: const TextStyle(
                      color: NovaColors.secondaryText,
                      fontSize: 11.5,
                    ),
                  ),
                  if (note != null && note.isNotEmpty) ...[
                    const SizedBox(height: 3),
                    Text(
                      '“$note”',
                      style: const TextStyle(
                        color: NovaColors.primaryText,
                        fontSize: 11.5,
                        fontStyle: FontStyle.italic,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// -------------------------------------------------------------- dispatch flow

class _DispatchChoice {
  final ResponderType responder;
  final String? note;
  const _DispatchChoice(this.responder, this.note);
}

class _DispatchDialog extends StatefulWidget {
  final AlertEvent alert;

  const _DispatchDialog({required this.alert});

  @override
  State<_DispatchDialog> createState() => _DispatchDialogState();
}

class _DispatchDialogState extends State<_DispatchDialog> {
  ResponderType _responder = ResponderType.medical;
  final TextEditingController _noteController = TextEditingController();

  @override
  void dispose() {
    _noteController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: NovaColors.card,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: const BorderSide(color: NovaColors.cardBorder),
      ),
      title: Text(
        'Dispatch responder — ${widget.alert.id}',
        style: const TextStyle(
          color: NovaColors.primaryText,
          fontSize: 15,
          fontWeight: FontWeight.w700,
        ),
      ),
      content: SizedBox(
        width: 360,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              '${widget.alert.riderName} · ${widget.alert.address}',
              style: const TextStyle(
                color: NovaColors.secondaryText,
                fontSize: 12,
              ),
            ),
            const SizedBox(height: 14),
            const Text(
              'RESPONDER',
              style: TextStyle(
                color: NovaColors.secondaryText,
                fontSize: 10,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.9,
              ),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final responder in ResponderType.values)
                  FilterChipButton(
                    label: responder.label,
                    color: NovaColors.pink,
                    selected: _responder == responder,
                    onTap: () => setState(() => _responder = responder),
                  ),
              ],
            ),
            const SizedBox(height: 14),
            TextField(
              controller: _noteController,
              maxLines: 2,
              style: const TextStyle(
                color: NovaColors.primaryText,
                fontSize: 13,
              ),
              decoration: InputDecoration(
                isDense: true,
                hintText: 'Optional note for the audit trail',
                hintStyle: const TextStyle(
                  color: NovaColors.secondaryText,
                  fontSize: 12.5,
                ),
                filled: true,
                fillColor: NovaColors.background,
                contentPadding: const EdgeInsets.all(12),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(10),
                  borderSide: const BorderSide(color: NovaColors.cardBorder),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(10),
                  borderSide: const BorderSide(color: NovaColors.cardBorder),
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(10),
                  borderSide: const BorderSide(color: NovaColors.cyan),
                ),
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text(
            'Cancel',
            style: TextStyle(color: NovaColors.secondaryText),
          ),
        ),
        ElevatedButton(
          onPressed: () {
            final note = _noteController.text.trim();
            Navigator.of(
              context,
            ).pop(_DispatchChoice(_responder, note.isEmpty ? null : note));
          },
          style: ElevatedButton.styleFrom(
            backgroundColor: NovaColors.pink,
            foregroundColor: Colors.white,
            elevation: 0,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(10),
            ),
          ),
          child: const Text('Dispatch'),
        ),
      ],
    );
  }
}

// ------------------------------------------------------------- small widgets

class _ActionButton extends StatelessWidget {
  final String label;
  final IconData icon;
  final Color color;

  /// True when this is the legal next step — filled instead of outlined.
  final bool primary;

  /// False for a read-only role: the button renders but does nothing.
  final bool enabled;

  final VoidCallback onPressed;

  const _ActionButton({
    required this.label,
    required this.icon,
    required this.color,
    required this.primary,
    required this.onPressed,
    this.enabled = true,
  });

  @override
  Widget build(BuildContext context) {
    return Opacity(
      opacity: enabled ? 1 : 0.45,
      child: Material(
        color: primary ? color : Colors.transparent,
        borderRadius: BorderRadius.circular(10),
        child: InkWell(
          onTap: enabled ? onPressed : null,
          borderRadius: BorderRadius.circular(10),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                color: primary ? color : NovaColors.cardBorder,
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  icon,
                  size: 15,
                  color: primary ? Colors.black : NovaColors.secondaryText,
                ),
                const SizedBox(width: 7),
                Text(
                  label,
                  style: TextStyle(
                    color: primary ? Colors.black : NovaColors.secondaryText,
                    fontSize: 12.5,
                    fontWeight: primary ? FontWeight.w700 : FontWeight.w500,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// "No alerts match these filters."
///
/// In the wide layout this sits in an [Expanded] slot whose height is
/// whatever the KPI row and filter bar left over — on a short viewport that
/// can be less than the message needs. Given a bounded height it centres
/// itself when there is room and scrolls when there is not, so it never
/// overflows; in the stacked layout, where the whole page scrolls and the
/// height is unbounded, it simply takes its natural size.
class _EmptyState extends StatelessWidget {
  const _EmptyState();

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        if (!constraints.hasBoundedHeight) return _content();
        return SingleChildScrollView(
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: constraints.maxHeight),
            child: Center(child: _content()),
          ),
        );
      },
    );
  }

  Widget _content() {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 52,
            height: 52,
            decoration: BoxDecoration(
              color: NovaColors.background,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: NovaColors.cardBorder),
            ),
            child: const Icon(
              Icons.filter_alt_off_outlined,
              color: NovaColors.secondaryText,
              size: 24,
            ),
          ),
          const SizedBox(height: 14),
          const Text(
            'No alerts match these filters',
            style: TextStyle(
              color: NovaColors.primaryText,
              fontSize: 14,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 5),
          const Text(
            'Clear a status or type chip, or widen the search.',
            style: TextStyle(color: NovaColors.secondaryText, fontSize: 12),
          ),
        ],
      ),
    );
  }
}

/// The required one-line reason for dismissing a helmet event. Says plainly
/// that the dismissal stays on this browser, so nobody mistakes it for a
/// recorded decision.
class _DismissEventDialog extends StatefulWidget {
  final HelmetEvent event;

  const _DismissEventDialog({required this.event});

  @override
  State<_DismissEventDialog> createState() => _DismissEventDialogState();
}

class _DismissEventDialogState extends State<_DismissEventDialog> {
  final _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  bool get _valid => _controller.text.trim().isNotEmpty;

  void _submit() {
    if (_valid) Navigator.of(context).pop(_controller.text.trim());
  }

  @override
  Widget build(BuildContext context) {
    final event = widget.event;
    return AlertDialog(
      backgroundColor: NovaColors.card,
      title: Text(
        'Dismiss ${event.kind.label.toLowerCase()}?',
        style: const TextStyle(color: NovaColors.primaryText, fontSize: 16),
      ),
      content: SizedBox(
        width: 420,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '${event.riderName ?? event.riderId ?? 'No rider paired'} · '
              '${event.deviceId} · ${formatManila(event.at)}',
              style: const TextStyle(
                color: NovaColors.secondaryText,
                fontSize: 12,
              ),
            ),
            const SizedBox(height: 10),
            const Text(
              'It is hidden on this browser only and recorded nowhere else. '
              'Other consoles still see it. If this is a real incident, open '
              'it as an alert instead.',
              style: TextStyle(color: NovaColors.amber, fontSize: 12),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _controller,
              autofocus: true,
              maxLines: 1,
              maxLength: 120,
              style: const TextStyle(color: NovaColors.primaryText),
              decoration: const InputDecoration(
                labelText: 'Reason (required)',
                hintText: 'e.g. Bench helmet knocked over during testing',
              ),
              onChanged: (_) => setState(() {}),
              onSubmitted: (_) => _submit(),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _valid ? _submit : null,
          child: const Text('Dismiss'),
        ),
      ],
    );
  }
}
