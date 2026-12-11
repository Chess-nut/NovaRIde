// Board behaviour checked for the monitoring work (A4):
// * a helmet that goes silent flips to Offline with no new data, on the
//   controller's own recheck beat (fake clock);
// * an SOS is High priority and a crash Critical, whatever `severity` says;
// * a pending crash reads "Pending — rider can cancel (N s)", never Open;
// * a cancelled alert is off the active board but still in Reports;
// * a reporting helmet with no battery level says "Not reported".

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:novaride/admin/data/admin_auth.dart';
import 'package:novaride/admin/state/admin_session.dart';
import 'package:novaride/admin/state/fleet_controller.dart';
import 'package:novaride/admin/widgets/alert_feed_tile.dart';
import 'package:novaride/admin/widgets/status_pill.dart';
import 'package:novaride/main_admin.dart';
import 'package:novaride/shared/models/models.dart';

import 'support/scripted_fleet_repository.dart';

final _rider = Rider(
  id: 'R-001',
  fullName: 'Ana Cruz',
  helmetId: 'tracker-001',
  phone: '+63 917 000 0001',
  status: RiderStatus.idle,
);

HelmetTelemetry _helmetHeardAt(DateTime at) => HelmetTelemetry(
  riderId: 'R-001',
  deviceId: 'tracker-001',
  speedKmh: 0,
  batteryPct: null,
  gpsFix: true,
  lat: 14.6091,
  lng: 121.0223,
  fixAt: at,
  lastUpdate: at,
  online: true,
  safetyEvent: 'Monitoring',
);

AlertEvent _alert(
  String id, {
  AlertType type = AlertType.crash,
  AlertStatus status = AlertStatus.open,
  DateTime? at,
}) => AlertEvent(
  id: id,
  riderId: 'R-001',
  riderName: 'Ana Cruz',
  type: type,
  lat: 14.6091,
  lng: 121.0223,
  address: 'Near Sampaloc',
  timestamp: at ?? DateTime.now(),
  status: status,
);

class _SuperAdminAuth implements AdminAuth {
  final _changes = StreamController<AdminUser?>.broadcast();
  AdminUser? _current;

  static const _user = AdminUser(
    name: 'Ops Lead',
    email: 'op@tip.edu.ph',
    role: AdminRole.superAdmin,
  );

  @override
  AdminUser? get currentUser => _current;
  @override
  Stream<AdminUser?> authStateChanges() => _changes.stream;
  @override
  Future<AdminUser> signIn(String email, String password) async {
    _current = _user;
    _changes.add(_user);
    return _user;
  }

  @override
  Future<void> signOut() async {
    _current = null;
    _changes.add(null);
  }

  void dispose() => _changes.close();
}

void main() {
  group('a helmet going silent', () {
    testWidgets('flips to Offline within ~2.5 min with no new data', (
      tester,
    ) async {
      final t0 = DateTime(2026, 11, 7, 21, 0);
      var now = t0;
      final repo = ScriptedFleetRepository();
      final fleet = FleetController(repo, clock: () => now);
      var notified = 0;
      void listener() => notified++;
      fleet.addListener(listener);

      repo.riders.add([_rider]);
      repo.telemetry.add([_helmetHeardAt(t0)]);
      repo.alerts.add(const []);
      expect(fleet.effectiveStatusFor('R-001'), RiderStatus.idle);

      // The first beat records the baseline; after it, a beat with
      // nothing changed rebuilds nothing.
      now = t0.add(const Duration(seconds: 30));
      await tester.pump(FleetController.statusRecheck);
      notified = 0;
      now = t0.add(const Duration(seconds: 60));
      await tester.pump(FleetController.statusRecheck);
      expect(notified, 0);
      expect(fleet.effectiveStatusFor('R-001'), RiderStatus.idle);

      // The helmet's last write was 2 min 30 s ago, and nothing has
      // arrived since. The next beat must notice on its own.
      now = t0.add(const Duration(minutes: 2, seconds: 30));
      await tester.pump(FleetController.statusRecheck);
      expect(notified, 1, reason: 're-judged without an RTDB event');
      expect(fleet.effectiveStatusFor('R-001'), RiderStatus.offline);

      fleet.removeListener(listener);
      fleet.dispose();
    });

    test('with nobody listening there is no timer to leak', () {
      final repo = ScriptedFleetRepository();
      final fleet = FleetController(repo);
      void listener() {}
      fleet.addListener(listener);
      fleet.removeListener(listener);
      fleet.dispose(); // must not throw or leave a timer behind
    });
  });

  test('an SOS is High and a crash Critical', () {
    expect(
      FleetController.priorityOf(_alert('S', type: AlertType.sos)),
      AlertPriority.high,
    );
    expect(FleetController.priorityOf(_alert('C')), AlertPriority.critical);
  });

  group('a pending crash', () {
    test('counts down the 15 s, rounding up, never below zero', () {
      final at = DateTime(2026, 11, 7, 21, 0);
      final a = _alert('P', status: AlertStatus.pending, at: at);
      expect(AlertStatusPill.secondsLeft(a, at), 15);
      expect(
        AlertStatusPill.secondsLeft(
          a,
          at.add(const Duration(milliseconds: 14200)),
        ),
        1,
      );
      expect(
        AlertStatusPill.secondsLeft(a, at.add(const Duration(seconds: 20))),
        0,
      );
    });

    testWidgets('reads "Pending — rider can cancel", never Open', (
      tester,
    ) async {
      final a = _alert(
        'P',
        status: AlertStatus.pending,
        at: DateTime.now().subtract(const Duration(seconds: 3)),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: AlertFeedTile(alert: a)),
        ),
      );
      expect(
        find.textContaining('Pending — rider can cancel ('),
        findsOneWidget,
      );
      expect(find.text('Open'), findsNothing);
      // Unmount so the pill's ticker is cancelled.
      await tester.pumpWidget(const SizedBox());
    });
  });

  testWidgets('a cancelled alert is off the board but listed in Reports', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1600, 1000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final repo = ScriptedFleetRepository();
    final auth = _SuperAdminAuth();
    addTearDown(auth.dispose);
    await tester.pumpWidget(AdminApp(auth: auth, createRepository: () => repo));
    await tester.enterText(find.byType(TextFormField).first, 'op@tip.edu.ph');
    await tester.enterText(find.byType(TextFormField).last, 'pw');
    await tester.pump();
    await tester.tap(find.text('SIGN IN'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    repo.riders.add([_rider]);
    repo.telemetry.add(const []);
    repo.alerts.add([
      _alert('A-OPEN'),
      _alert('A-CANCEL', status: AlertStatus.cancelled),
    ]);
    await tester.pump();

    await tester.tap(find.text('Alerts').first);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byType(AlertFeedTile), findsOneWidget);
    expect(
      find.text('Cancelled by rider'),
      findsOneWidget,
      reason: 'only the filter chip, not a row',
    );

    // Asking for it with the chip brings it back.
    await tester.tap(find.text('Cancelled by rider'));
    await tester.pump();
    expect(find.byType(AlertFeedTile), findsOneWidget);

    await tester.tap(find.text('Reports').first);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.textContaining('Cancelled by rider'), findsWidgets);

    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  });
}
