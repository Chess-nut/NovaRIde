import 'package:novaride/shared/models/models.dart';

/// One row on an alert list: an alert, or several SOS presses that are the
/// same emergency.
///
/// A rider who presses SOS, sees nothing happen and presses again has one
/// emergency, not two. Showing two rows splits the operator's attention
/// and double-counts the incident, so [groupIncidents] folds them into one
/// row with a count. Both documents stay in Firestore untouched: grouping
/// is display only, and every lifecycle action on the row is applied to
/// each member that can take it.
class AlertIncident {
  /// Oldest first. Never empty.
  final List<AlertEvent> members;

  AlertIncident(this.members) : assert(members.isNotEmpty);

  /// The first press: where the incident started, and what the response
  /// time is measured from.
  AlertEvent get first => members.first;

  /// The newest press, for "latest at".
  AlertEvent get latest => members.last;

  int get count => members.length;

  bool get isGroup => members.length > 1;

  String get id => first.id;

  /// The least advanced member's status — what still needs doing. Two
  /// presses where only the first was acknowledged is still "open".
  AlertStatus get status {
    var lowest = first.status;
    for (final m in members) {
      if (_rank(m.status) < _rank(lowest)) lowest = m.status;
    }
    return lowest;
  }

  /// [first], carrying [status] — what a list tile renders.
  AlertEvent get display =>
      status == first.status ? first : first.copyWith(status: status);

  bool contains(String alertId) => members.any((m) => m.id == alertId);

  /// Lifecycle order; a cancelled member is as finished as a resolved one.
  static int _rank(AlertStatus s) => switch (s) {
    AlertStatus.pending => 0,
    AlertStatus.open => 1,
    AlertStatus.acknowledged => 2,
    AlertStatus.dispatched => 3,
    AlertStatus.resolved => 4,
    AlertStatus.cancelled => 4,
  };
}

/// Groups [alerts] into incidents, keeping the order of [alerts]: an
/// incident sits where the first of its members appears in [alerts], so a
/// newest-first list shows it at its newest press.
///
/// Two SOS alerts are one incident when they are from the same rider, the
/// later arrived within [window] of the incident's **first** press (not of
/// the previous one, so a rider pressing every few minutes for an hour is
/// not one endless incident), and the earlier was still active when the
/// later arrived. An SOS after the operator resolved the first is a new
/// emergency and gets its own row. Other alert types are never grouped.
List<AlertIncident> groupIncidents(
  Iterable<AlertEvent> alerts, {
  required Duration window,
}) {
  final list = alerts.toList();
  final chronological = [...list]
    ..sort((a, b) => a.timestamp.compareTo(b.timestamp));

  // Incident membership by alert id, built oldest first.
  final incidentOf = <String, List<AlertEvent>>{};
  final openByRider = <String, List<AlertEvent>>{};
  for (final a in chronological) {
    if (a.type != AlertType.sos || a.riderId.isEmpty) {
      incidentOf[a.id] = [a];
      continue;
    }
    final current = openByRider[a.riderId];
    if (current != null &&
        a.timestamp.difference(current.first.timestamp) <= window &&
        _stillActiveAt(current.last, a.timestamp)) {
      current.add(a);
      incidentOf[a.id] = current;
    } else {
      final fresh = [a];
      openByRider[a.riderId] = fresh;
      incidentOf[a.id] = fresh;
    }
  }

  final seen = <List<AlertEvent>>{};
  return [
    for (final a in list)
      if (seen.add(incidentOf[a.id]!)) AlertIncident(incidentOf[a.id]!),
  ];
}

/// [alert] had not been closed by [at]: neither resolved nor cancelled, or
/// closed only afterwards.
bool _stillActiveAt(AlertEvent alert, DateTime at) {
  if (alert.status.isActive) return true;
  final closedAt =
      alert.reachedAt(AlertStatus.resolved) ??
      alert.reachedAt(AlertStatus.cancelled);
  return closedAt != null && closedAt.isAfter(at);
}
