// A fleet repository whose every stream a test drives by hand, synchronously.
// Same shape as the private one in fleet_live_data_test.dart, shared so the
// alert-source, helmet-crash and clock tests can use it.

import 'dart:async';

import 'package:novaride/admin/data/fleet_repository.dart';
import 'package:novaride/shared/models/models.dart';

/// A repository whose every stream the test drives by hand, synchronously.
class ScriptedFleetRepository implements FleetRepository, HelmetFeed {
  final riders = StreamController<List<Rider>>.broadcast(sync: true);
  final telemetry = StreamController<List<HelmetTelemetry>>.broadcast(
    sync: true,
  );
  final alerts = StreamController<List<AlertEvent>>.broadcast(sync: true);
  final history = StreamController<Map<String, List<HelmetFix>>>.broadcast(
    sync: true,
  );
  final events = StreamController<List<HelmetEvent>>.broadcast(sync: true);
  final rtdb = StreamController<RtdbLink>.broadcast(sync: true);

  final writes = <String>[];
  final opened = <String>[];

  @override
  FleetSource get source => FleetSource.firestore;
  @override
  Stream<List<Rider>> watchRiders() => riders.stream;
  @override
  Stream<List<HelmetTelemetry>> watchTelemetry() => telemetry.stream;
  @override
  Stream<List<AlertEvent>> watchAlerts() => alerts.stream;
  @override
  Stream<FleetConnection> watchConnection() =>
      Stream.value(FleetConnection.connected);
  @override
  Stream<RtdbLink> watchRtdbLink() => rtdb.stream;
  @override
  Stream<Map<String, List<HelmetFix>>> watchFixHistory() => history.stream;
  @override
  Stream<List<HelmetEvent>> watchHelmetEvents() => events.stream;

  @override
  Future<String> openHelmetEventAsAlert(
    HelmetEvent event, {
    required String actorName,
  }) async {
    opened.add('${event.id} by $actorName');
    return event.id;
  }

  @override
  Future<Rider> addRider(Rider rider) async => rider;
  @override
  Future<void> updateRider(Rider rider) async => writes.add('update');
  @override
  Future<void> setRiderActive(String riderId, bool active) async =>
      writes.add('active');
  @override
  Future<String> linkAppAccount(String riderId, String username) async => '';
  @override
  Future<void> unlinkAppAccount(String riderId) async {}
  @override
  Future<void> setRiderStatus(String riderId, RiderStatus status) async =>
      writes.add('status $riderId ${status.name}');
  @override
  Future<void> transitionAlert(String alertId, AlertAction action) async =>
      writes.add('transition');
  @override
  void dispose() {
    riders.close();
    telemetry.close();
    alerts.close();
    history.close();
    events.close();
    rtdb.close();
  }
}
