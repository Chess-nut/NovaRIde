// A helmet crash must not fall off the rider's status when the firmware
// moves `safetyEvent` on to "Rider check alert…". The crash survives as an
// unconfirmed helmet event (the gpsLogs upload); for 15 minutes, until an
// operator opens or dismisses it, it keeps the rider at Emergency.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:novaride/admin/data/browser_storage.dart';
import 'package:novaride/admin/data/browser_storage_stub.dart' as storage;
import 'package:novaride/admin/state/fleet_controller.dart';
import 'package:novaride/admin/widgets/helmet_event_tile.dart';
import 'package:novaride/shared/models/models.dart';

import 'support/scripted_fleet_repository.dart';

final _rider = Rider(
  id: 'R-001',
  fullName: 'Ana Cruz',
  helmetId: 'tracker-001',
  phone: '0917',
  status: RiderStatus.idle,
);

/// Heard just now, standing still, and past the crash state already.
HelmetTelemetry _helmet() {
  final now = DateTime.now();
  return HelmetTelemetry(
    riderId: 'R-001',
    deviceId: 'tracker-001',
    speedKmh: 0,
    batteryPct: null,
    gpsFix: true,
    lat: 14.6091,
    lng: 121.0223,
    fixAt: now,
    lastUpdate: now,
    online: true,
    safetyEvent: 'Rider check alert: no movement',
  );
}

HelmetEvent _event({
  Duration ago = const Duration(minutes: 5),
  HelmetEventKind kind = HelmetEventKind.emergencyUpload,
  String deviceId = 'tracker-001',
  String? riderId,
}) {
  final at = DateTime.now().subtract(ago);
  return HelmetEvent(
    id: '${deviceId}_${at.millisecondsSinceEpoch}',
    deviceId: deviceId,
    kind: kind,
    at: at,
    detail: 'crash upload',
    riderId: riderId,
  );
}

late ScriptedFleetRepository _repo;

FleetController _fleet(List<HelmetEvent> events, {List<AlertEvent>? alerts}) {
  _repo = ScriptedFleetRepository();
  final fleet = FleetController(_repo);
  addTearDown(fleet.dispose);
  _repo.riders.add([_rider]);
  _repo.telemetry.add([_helmet()]);
  _repo.alerts.add(alerts ?? const []);
  _repo.events.add(events);
  return fleet;
}

void main() {
  setUp(DismissedHelmetEvents.clear);
  tearDown(DismissedHelmetEvents.clear);

  test('the window is fifteen minutes', () {
    expect(
      FleetController.helmetCrashEmergencyFor,
      const Duration(minutes: 15),
    );
  });

  group('an unconfirmed helmet crash', () {
    test('keeps the rider at Emergency after safetyEvent moved on', () {
      final fleet = _fleet([_event()]);
      expect(fleet.telemetryFor('R-001')!.reportsCrash, isFalse);
      expect(fleet.effectiveStatusFor('R-001'), RiderStatus.emergency);
    });

    test('matches by device id when the event carries no rider', () {
      final fleet = _fleet([_event(deviceId: 'TRACKER-001')]);
      expect(fleet.effectiveStatusFor('R-001'), RiderStatus.emergency);
    });

    test('stops counting at fifteen minutes', () {
      final fleet = _fleet([_event(ago: const Duration(minutes: 16))]);
      expect(fleet.effectiveStatusFor('R-001'), RiderStatus.idle);
      // The same event, judged at a later clock, ages out too.
      final fresh = _fleet([_event()]);
      expect(
        fresh.effectiveStatusOf(
          _rider,
          now: DateTime.now().add(const Duration(minutes: 11)),
        ),
        isNot(RiderStatus.emergency),
      );
    });

    test('a rider check or alcohol event alone is not a crash', () {
      final fleet = _fleet([
        _event(kind: HelmetEventKind.riderCheck),
        _event(kind: HelmetEventKind.alcohol, ago: const Duration(minutes: 1)),
      ]);
      expect(fleet.effectiveStatusFor('R-001'), RiderStatus.idle);
    });

    test('another helmet\'s crash is not this rider\'s', () {
      final fleet = _fleet([_event(deviceId: 'tracker-002')]);
      expect(fleet.effectiveStatusFor('R-001'), RiderStatus.idle);
    });

    test('once opened and resolved, it no longer holds the rider', () {
      final e = _event();
      final fleet = _fleet(
        [e],
        alerts: [
          AlertEvent(
            id: e.id,
            riderId: 'R-001',
            riderName: 'Ana Cruz',
            type: AlertType.crash,
            lat: null,
            lng: null,
            address: '',
            timestamp: e.at,
            status: AlertStatus.resolved,
          ),
        ],
      );
      expect(fleet.helmetEvents, isEmpty);
      expect(fleet.effectiveStatusFor('R-001'), RiderStatus.idle);
    });
  });

  group('dismiss', () {
    test('needs a reason, and keeps only its first line', () {
      final e = _event();
      final fleet = _fleet([e]);
      expect(
        () => fleet.dismissHelmetEvent(e, reason: '   ', actor: 'Op'),
        throwsArgumentError,
      );
      expect(fleet.effectiveStatusFor('R-001'), RiderStatus.emergency);

      fleet.dismissHelmetEvent(
        e,
        reason: 'Bench helmet knocked over\nsecond line',
        actor: 'Op Ana',
      );
      expect(fleet.dismissalOf(e.id)!.reason, 'Bench helmet knocked over');
      expect(fleet.dismissalOf(e.id)!.actorName, 'Op Ana');
    });

    test('hides the event and stands the rider down on this console', () {
      final e = _event();
      final fleet = _fleet([e]);
      fleet.dismissHelmetEvent(e, reason: 'Bench test', actor: 'Op');
      expect(fleet.helmetEvents, isEmpty);
      expect(fleet.effectiveStatusFor('R-001'), RiderStatus.idle);
      expect(_repo.writes, isEmpty, reason: 'recorded nowhere but here');
      expect(_repo.opened, isEmpty);
    });

    test('survives a reload of the page (browser storage)', () {
      final e = _event();
      _fleet([e]).dismissHelmetEvent(e, reason: 'Bench test', actor: 'Op');
      final reloaded = _fleet([e]);
      expect(reloaded.helmetEvents, isEmpty);
      expect(reloaded.dismissalOf(e.id)?.reason, 'Bench test');
    });

    test('malformed storage is an empty list, not a crash', () {
      const key = 'novaride.console.dismissedHelmetEvents';
      for (final junk in ['{not json', '[1,2]', '{"e1": {"reason": 3}}']) {
        storage.write(key, junk);
        expect(DismissedHelmetEvents.load(), isEmpty, reason: junk);
      }
      final e = _event();
      storage.write(key, '{broken');
      expect(_fleet([e]).effectiveStatusFor('R-001'), RiderStatus.emergency);
    });

    testWidgets('the tile offers Dismiss when given a handler', (tester) async {
      var tapped = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: HelmetEventTile(event: _event(), onDismiss: () => tapped++),
          ),
        ),
      );
      await tester.tap(find.text('Dismiss'));
      expect(tapped, 1);
    });
  });
}
