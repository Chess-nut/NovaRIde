// Who raised an alert and how old its position is: the rider-app SOS
// (lib/features/rider/.../firestore_rider_alert_repository.dart sendSos)
// sends `source: 'rider-app'` and the helmet's last fix with
// `locationFixAt`. Also: an open rider-app SOS makes the rider an
// emergency, and repeated SOS presses are one incident on the board.

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:novaride/admin/data/firestore_fleet_repository.dart';
import 'package:novaride/admin/state/alert_incidents.dart';
import 'package:novaride/admin/state/fleet_controller.dart';
import 'package:novaride/admin/widgets/alert_feed_tile.dart';
import 'package:novaride/shared/models/models.dart';

import 'support/scripted_fleet_repository.dart';

final _t0 = DateTime(2026, 11, 7, 20, 56);

AlertEvent _sos(
  String id, {
  String riderId = 'R-001',
  required DateTime at,
  AlertStatus status = AlertStatus.open,
  AlertType type = AlertType.sos,
  List<AlertAction> history = const [],
}) => AlertEvent(
  id: id,
  riderId: riderId,
  riderName: 'Rider $riderId',
  type: type,
  lat: null,
  lng: null,
  address: '',
  timestamp: at,
  status: status,
  source: AlertSource.riderApp,
  history: history,
);

void main() {
  group('source', () {
    test('maps every stored spelling', () {
      expect(AlertSource.parse('rider-app'), AlertSource.riderApp);
      expect(AlertSource.parse('helmet-rtdb'), AlertSource.console);
      expect(
        AlertSource.parse(FirestoreFleetRepository.helmetAlertSource),
        AlertSource.console,
      );
      expect(AlertSource.parse('helmet'), AlertSource.helmet);
      expect(AlertSource.parse('Helmet_Service'), AlertSource.helmet);
      expect(AlertSource.parse(null), AlertSource.unknown);
      expect(AlertSource.parse('carrier-pigeon'), AlertSource.unknown);
    });

    test('labels say who raised it', () {
      expect(AlertSource.helmet.label, 'Helmet');
      expect(AlertSource.riderApp.label, 'Rider app SOS');
      expect(AlertSource.console.label, 'Opened by operator');
    });
  });

  group('parsing the rider-app SOS document', () {
    Map<String, dynamic> doc({bool withLocation = true, Duration? fixAge}) => {
      'riderId': 'R-001',
      'riderName': 'Ana Cruz',
      'deviceId': 'tracker-001',
      'type': 'sos',
      'severity': 'high',
      'status': 'open',
      'source': 'rider-app',
      'timestamp': Timestamp.fromDate(_t0),
      if (withLocation) 'location': const GeoPoint(14.6091, 121.0223),
      if (withLocation)
        'locationFixAt': Timestamp.fromDate(
          _t0.subtract(fixAge ?? const Duration(minutes: 3)),
        ),
    };

    test('reads source, position and when the position was taken', () {
      final a = FirestoreFleetRepository.alertFromDocument('S1', doc())!;
      expect(a.source, AlertSource.riderApp);
      expect(a.type, AlertType.sos);
      expect(a.deviceId, 'tracker-001');
      expect(a.lat, 14.6091);
      expect(a.locationFixAt, _t0.subtract(const Duration(minutes: 3)));
      expect(a.positionAge, const Duration(minutes: 3));
      expect(a.positionAgeLabel, 'Helmet position from 3 min before the SOS');
      expect(a.positionIsStale, isFalse);
    });

    test('a fix over ten minutes old is flagged stale', () {
      final a = FirestoreFleetRepository.alertFromDocument(
        'S1',
        doc(fixAge: const Duration(minutes: 12)),
      )!;
      expect(a.positionAgeLabel, 'Helmet position from 12 min before the SOS');
      expect(a.positionIsStale, isTrue);
      expect(kStalePositionAfter, const Duration(minutes: 10));
    });

    test('no location: no age, and the board says Location unavailable', () {
      final a = FirestoreFleetRepository.alertFromDocument(
        'S1',
        doc(withLocation: false),
      )!;
      expect(a.locationFixAt, isNull);
      expect(a.positionAgeLabel, isNull);

      final repo = ScriptedFleetRepository();
      final fleet = FleetController(repo);
      addTearDown(fleet.dispose);
      repo.riders.add([_rider()]);
      repo.telemetry.add(const []);
      repo.alerts.add([a]);
      expect(fleet.alerts.single.address, 'Location unavailable');
    });

    test('an older alert with no source reads as unknown', () {
      final a = FirestoreFleetRepository.alertFromDocument('S1', {
        'riderId': 'R-001',
        'type': 'crash',
        'status': 'open',
        'timestamp': Timestamp.fromDate(_t0),
      })!;
      expect(a.source, AlertSource.unknown);
    });
  });

  test('an open rider-app SOS makes the rider an emergency', () {
    final repo = ScriptedFleetRepository();
    final fleet = FleetController(repo);
    addTearDown(fleet.dispose);
    repo.riders.add([_rider()]);
    repo.telemetry.add(const []);
    repo.alerts.add([_sos('S1', at: DateTime.now())]);
    expect(fleet.effectiveStatusFor('R-001'), RiderStatus.emergency);

    // ...and stops being one once resolved.
    repo.alerts.add([
      _sos('S1', at: DateTime.now(), status: AlertStatus.resolved),
    ]);
    expect(fleet.effectiveStatusFor('R-001'), isNot(RiderStatus.emergency));
  });

  group('repeated SOS presses', () {
    const window = FleetController.sameIncidentWindow;

    test('two from one rider within the window are one incident', () {
      final incidents = groupIncidents([
        _sos('S2', at: _t0.add(const Duration(minutes: 2))),
        _sos('S1', at: _t0),
      ], window: window);
      expect(incidents, hasLength(1));
      expect(incidents.single.count, 2);
      expect(incidents.single.first.id, 'S1', reason: 'oldest press leads');
      expect(incidents.single.contains('S2'), isTrue);
    });

    test('outside the window, from another rider, or not SOS: separate', () {
      expect(
        groupIncidents([
          _sos('S1', at: _t0),
          _sos('S2', at: _t0.add(window + const Duration(seconds: 1))),
        ], window: window),
        hasLength(2),
      );
      expect(
        groupIncidents([
          _sos('S1', at: _t0),
          _sos('S2', riderId: 'R-002', at: _t0.add(const Duration(minutes: 1))),
        ], window: window),
        hasLength(2),
      );
      expect(
        groupIncidents([
          _sos('C1', type: AlertType.crash, at: _t0),
          _sos(
            'C2',
            type: AlertType.crash,
            at: _t0.add(const Duration(minutes: 1)),
          ),
        ], window: window),
        hasLength(2),
      );
    });

    test('a press after the first was resolved is a new incident', () {
      final resolved = _sos(
        'S1',
        at: _t0,
        status: AlertStatus.resolved,
        history: [
          AlertAction(
            toStatus: AlertStatus.resolved,
            actorName: 'Op',
            at: _t0.add(const Duration(minutes: 1)),
          ),
        ],
      );
      expect(
        groupIncidents([
          resolved,
          _sos('S2', at: _t0.add(const Duration(minutes: 2))),
        ], window: window),
        hasLength(2),
      );
    });

    test('the incident shows its least advanced status', () {
      final i = groupIncidents([
        _sos('S1', at: _t0, status: AlertStatus.acknowledged),
        _sos('S2', at: _t0.add(const Duration(minutes: 1))),
      ], window: window).single;
      expect(i.status, AlertStatus.open);
      expect(i.display.id, 'S1');
      expect(i.display.status, AlertStatus.open);
    });

    test('the controller keeps both documents', () {
      final repo = ScriptedFleetRepository();
      final fleet = FleetController(repo);
      addTearDown(fleet.dispose);
      repo.riders.add([_rider()]);
      repo.telemetry.add(const []);
      repo.alerts.add([
        _sos('S1', at: DateTime.now().subtract(const Duration(minutes: 1))),
        _sos('S2', at: DateTime.now()),
      ]);
      expect(fleet.alerts.map((a) => a.id), ['S1', 'S2']);
      expect(repo.writes, isEmpty);
    });
  });

  testWidgets('an alert row shows its source, count and position age', (
    tester,
  ) async {
    final alert = AlertEvent(
      id: 'S1',
      riderId: 'R-001',
      riderName: 'Ana Cruz',
      type: AlertType.sos,
      lat: 14.6,
      lng: 121.0,
      address: 'Near Sampaloc',
      timestamp: _t0,
      status: AlertStatus.open,
      source: AlertSource.riderApp,
      locationFixAt: _t0.subtract(const Duration(minutes: 14)),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: AlertFeedTile(alert: alert, count: 2)),
      ),
    );
    expect(find.text('Rider app SOS'), findsOneWidget);
    expect(find.text('SOS Triggered · pressed 2 times'), findsOneWidget);
    expect(
      find.text('Helmet position from 14 min before the SOS'),
      findsOneWidget,
    );
    expect(find.byIcon(Icons.warning_amber_rounded), findsOneWidget);
  });
}

Rider _rider() => Rider(
  id: 'R-001',
  fullName: 'Rider R-001',
  helmetId: 'tracker-001',
  phone: '0917',
  status: RiderStatus.idle,
);
