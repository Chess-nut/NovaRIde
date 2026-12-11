import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:novaride/admin/data/fleet_geography.dart';
import 'package:novaride/admin/data/fleet_repository.dart';
import 'package:novaride/admin/mock/mock_data.dart';
import 'package:novaride/shared/models/models.dart';

/// In-process stand-in for the cloud store: one mutable copy of the seed
/// data plus the timers that keep it moving.
///
/// Plays the part of the helmets and the backend at once — it jitters
/// telemetry, raises alerts on an irregular beat and flips riders to
/// emergency the way the firmware and a cloud function eventually will.
/// Writes from the controller land here and are echoed straight back out
/// through the same streams, so the console never has to special-case
/// "did my write take".
///
/// Streams deliver synchronously. That keeps the controller's state
/// consistent in the same call that mutated it, which is what the widget
/// and controller tests rely on — and it costs nothing here, since there is
/// no I/O to wait on.
///
/// It is a [HelmetFeed] too, so the simulation exercises the same screens
/// as the live console: helmets carry the full set of readings the RTDB
/// firmware sends (tilt, vibration, alcohol against a threshold, satellites
/// — no battery is ever invented for the live path, but the simulation's
/// seed has one), and an occasional "Unconfirmed — from helmet" event is
/// raised for an operator to open as an alert. There is no Realtime
/// Database, so the RTDB link reports "not configured" and the fix history
/// is whatever the session has seen.
class MockFleetRepository implements FleetRepository, HelmetFeed {
  MockFleetRepository({bool simulate = true}) {
    _riders = List.of(MockData.riders);
    _telemetry = [for (final t in MockData.telemetry) _enrich(t)];
    _alerts = List.of(MockData.alerts);
    if (simulate) {
      _jitterTimer = Timer.periodic(_jitterInterval, (_) => _stepTelemetry());
      _scheduleNextAlert();
    }
  }

  /// The seed's timestamps are relative to when [MockData] was first read;
  /// a simulation started later re-bases them on its own start, so a
  /// helmet seeded "4 s ago" is not already two minutes stale.
  HelmetTelemetry _enrich(HelmetTelemetry seed) {
    final shift = DateTime.now().difference(MockData.seededAt);
    final seen = seed.lastUpdate?.add(shift);
    final helmetId = _riders
        .where((r) => r.id == seed.riderId)
        .map((r) => r.helmetId)
        .firstOrNull;
    final raw = 120 + _rng.nextInt(220);
    return HelmetTelemetry(
      riderId: seed.riderId,
      deviceId: helmetId,
      speedKmh: seed.speedKmh,
      alcoholDetected: seed.alcoholDetected,
      alcoholRawIndex: raw.toDouble(),
      mq3Raw: raw,
      mq3Voltage: raw / 4095 * 3.3,
      alcoholThreshold: _alcoholThreshold,
      accelMagnitudeG: 1 + _signed(0.04),
      accelerometerReady: true,
      accelXG: _signed(0.05),
      accelYG: _signed(0.05),
      accelZG: 1 + _signed(0.03),
      batteryPct: seed.batteryPct,
      gpsFix: seed.gpsFix,
      lat: seed.lat,
      lng: seed.lng,
      lastUpdate: seen,
      online: true,
      ip: '192.168.1.${20 + _rng.nextInt(200)}',
      cellularDataReady: true,
      gpsNmeaChars: 40000 + _rng.nextInt(20000),
      gpsValidSentences: 900 + _rng.nextInt(400),
      sw420Active: (seed.speedKmh ?? 0) > 0,
      tiltDegrees: 2 + _rng.nextDouble() * 6,
      orientation: 'Upright',
      safetyEvent: 'Monitoring',
      satellites: 6 + _rng.nextInt(5),
      altitudeM: 18 + _rng.nextDouble() * 30,
      gpsAgeMs: 400 + _rng.nextInt(1200),
      fixAt: seen,
      positionSource: seed.lat == null ? null : PositionSource.simulation,
    );
  }

  /// The simulated helmets' configured alcohol threshold, in raw counts.
  static const double _alcoholThreshold = 900;

  /// Where simulated helmets may drift: a box around the coverage area, so
  /// a long demo never walks a dot into Manila Bay.
  static const _latMin = 14.53;
  static const _latMax = 14.75;
  static const _lngMin = 120.95;
  static const _lngMax = 121.12;

  static const _jitterInterval = Duration(seconds: 3);

  /// Deltas per jitter tick — small enough to read as drift, not teleporting.
  static const _latJitter = 0.0035;
  static const _lngJitter = 0.0035;
  static const _speedJitter = 3.0;

  /// Cap so the feed never grows unbounded over a long demo session.
  static const maxAlerts = 40;

  final Random _rng = Random();

  late List<Rider> _riders;
  late List<HelmetTelemetry> _telemetry;
  late List<AlertEvent> _alerts;

  final _ridersCtrl = StreamController<List<Rider>>.broadcast(sync: true);
  final _telemetryCtrl = StreamController<List<HelmetTelemetry>>.broadcast(
    sync: true,
  );
  final _alertsCtrl = StreamController<List<AlertEvent>>.broadcast(sync: true);
  final _helmetEventsCtrl = StreamController<List<HelmetEvent>>.broadcast(
    sync: true,
  );
  final List<HelmetEvent> _helmetEvents = [];

  Timer? _jitterTimer;
  Timer? _alertTimer;
  int _nextAlertId = 102;

  @override
  FleetSource get source => FleetSource.simulation;

  // --------------------------------------------------------------- streams

  @override
  Stream<List<Rider>> watchRiders() =>
      _replaying(() => List.unmodifiable(_riders), _ridersCtrl.stream);

  @override
  Stream<List<HelmetTelemetry>> watchTelemetry() =>
      _replaying(() => List.unmodifiable(_telemetry), _telemetryCtrl.stream);

  @override
  Stream<List<AlertEvent>> watchAlerts() =>
      _replaying(() => List.unmodifiable(_alerts), _alertsCtrl.stream);

  /// The simulation has nothing to lose a connection to.
  @override
  Stream<FleetConnection> watchConnection() =>
      _replaying(() => FleetConnection.connected, const Stream.empty());

  /// No Realtime Database behind the simulation.
  @override
  Stream<RtdbLink> watchRtdbLink() =>
      _replaying(() => RtdbLink.notConfigured, const Stream.empty());

  /// No stored history: the controller builds trails from the session.
  @override
  Stream<Map<String, List<HelmetFix>>> watchFixHistory() =>
      _replaying(() => const <String, List<HelmetFix>>{}, const Stream.empty());

  @override
  Stream<List<HelmetEvent>> watchHelmetEvents() => _replaying(
    () => List.unmodifiable(_helmetEvents),
    _helmetEventsCtrl.stream,
  );

  /// Hands a new listener the current value during `listen()`, then forwards
  /// every later emission. Both synchronous, see the class comment.
  Stream<T> _replaying<T>(T Function() current, Stream<T> updates) =>
      _ReplayStream(current, updates);

  void _publishRiders() => _ridersCtrl.add(List.unmodifiable(_riders));
  void _publishTelemetry() => _telemetryCtrl.add(List.unmodifiable(_telemetry));
  void _publishAlerts() => _alertsCtrl.add(List.unmodifiable(_alerts));

  // ---------------------------------------------------------------- writes

  /// Drops the new rider near a random district so the dot is not stacked
  /// on an existing one, and gives them a fix so they are plottable at once.
  /// The suggested id is always free here — one console, no races — so the
  /// rider is saved exactly as given.
  @override
  Future<Rider> addRider(Rider rider) async {
    _riders.add(rider);

    final district = kFleetDistricts[_rng.nextInt(kFleetDistricts.length)];
    final now = DateTime.now();
    _telemetry.add(
      _enrich(
        HelmetTelemetry(
          riderId: rider.id,
          speedKmh: rider.status == RiderStatus.riding
              ? 24 + _rng.nextDouble() * 20
              : 0,
          alcoholDetected: null,
          batteryPct: 80 + _rng.nextInt(20),
          gpsFix: true,
          lat: district.lat + _signed(0.006),
          lng: district.lng + _signed(0.006),
          lastUpdate: now,
        ),
      ).copyWith(lastUpdate: now, fixAt: now),
    );

    _publishRiders();
    _publishTelemetry();
    return rider;
  }

  @override
  Future<void> updateRider(Rider rider) async {
    final index = _riders.indexWhere((r) => r.id == rider.id);
    if (index == -1) return;
    _riders[index] = rider;
    _publishRiders();
  }

  @override
  Future<void> setRiderActive(String riderId, bool active) async {
    final index = _riders.indexWhere((r) => r.id == riderId);
    if (index == -1) return;
    _riders[index] = _riders[index].copyWith(
      isActive: active,
      status: active ? RiderStatus.idle : RiderStatus.offline,
    );
    _publishRiders();
  }

  /// The simulation has no app accounts behind it, so there is nothing to
  /// link to. Saying so beats pretending a link worked.
  @override
  Future<String> linkAppAccount(String riderId, String username) async {
    throw const FleetWriteException(
      'Simulation mode has no app accounts to link. Link riders on the '
      'Firestore console.',
    );
  }

  @override
  Future<void> unlinkAppAccount(String riderId) async {}

  @override
  Future<void> setRiderStatus(String riderId, RiderStatus status) async {
    _setStatus(riderId, status);
    _publishRiders();
  }

  @override
  Future<void> transitionAlert(String alertId, AlertAction action) async {
    final index = _alerts.indexWhere((a) => a.id == alertId);
    if (index == -1) return;
    final alert = _alerts[index];
    _alerts[index] = alert.copyWith(
      status: action.toStatus,
      history: [...alert.history, action],
    );
    _publishAlerts();
  }

  /// Creates the alert under the event's own id, as Firestore would, and
  /// drops the event: in the simulation, opened means handled.
  @override
  Future<String> openHelmetEventAsAlert(
    HelmetEvent event, {
    required String actorName,
  }) async {
    final riderId = event.riderId;
    if (riderId == null) {
      throw FleetWriteException(
        'Helmet ${event.deviceId} is not paired to a rider, and an alert '
        'needs one.',
      );
    }
    if (!_alerts.any((a) => a.id == event.id)) {
      final district = event.hasPosition
          ? districtWithin(event.lat!, event.lng!)
          : null;
      _alerts.insert(
        0,
        AlertEvent(
          id: event.id,
          riderId: riderId,
          riderName: event.riderName ?? _riderFor(riderId)?.fullName ?? '',
          type: event.kind.alertType,
          lat: event.lat,
          lng: event.lng,
          address: district?.address ?? '',
          deviceId: event.deviceId,
          timestamp: DateTime.now(),
          status: AlertStatus.open,
          source: AlertSource.console,
        ),
      );
      if (_alerts.length > maxAlerts) _alerts.removeLast();
    }
    _helmetEvents.removeWhere((e) => e.id == event.id);
    _publishAlerts();
    _helmetEventsCtrl.add(List.unmodifiable(_helmetEvents));
    return event.id;
  }

  // ------------------------------------------------------------ simulation

  /// Nudges every riding helmet a little so the map reads as live, and
  /// keeps every helmet that is not switched off sending its heartbeat —
  /// the console calls a helmet silent for two minutes offline.
  void _stepTelemetry() {
    final now = DateTime.now();

    for (var i = 0; i < _telemetry.length; i++) {
      final t = _telemetry[i];
      final riderId = t.riderId;
      if (riderId == null) continue;
      final status = _riderFor(riderId)?.status;
      if (status == null || status == RiderStatus.offline) continue;

      final (lat, lng, speed) = (t.lat, t.lng, t.speedKmh);
      if (status != RiderStatus.riding ||
          lat == null ||
          lng == null ||
          speed == null) {
        // Standing still with a lock: the fix is as fresh as the heartbeat.
        _telemetry[i] = t.copyWith(
          lastUpdate: now,
          fixAt: lat == null ? null : now,
        );
        continue;
      }

      _telemetry[i] = t.copyWith(
        lat: (lat + _signed(_latJitter)).clamp(_latMin, _latMax).toDouble(),
        lng: (lng + _signed(_lngJitter)).clamp(_lngMin, _lngMax).toDouble(),
        speedKmh: (speed + _signed(_speedJitter)).clamp(8.0, 78.0).toDouble(),
        tiltDegrees: 2 + _rng.nextDouble() * 8,
        sw420Active: true,
        lastUpdate: now,
        fixAt: now,
      );
    }

    _publishTelemetry();
  }

  /// One "Unconfirmed — from helmet" event for a helmet that is reporting,
  /// as the RTDB firmware would raise it: a rider check, an alcohol
  /// threshold crossing or a crash upload. Exposed for tests, like
  /// [debugEmitAlert].
  @visibleForTesting
  void debugEmitHelmetEvent() => _emitHelmetEvent();

  void _emitHelmetEvent() {
    final candidates = [
      for (final t in _telemetry)
        if (t.riderId != null &&
            t.deviceId != null &&
            _riderFor(t.riderId!)?.status != RiderStatus.offline)
          t,
    ];
    if (candidates.isEmpty) return;
    final t = candidates[_rng.nextInt(candidates.length)];
    final now = DateTime.now();
    // A third each: alcohol, rider check, and the crash upload that keeps
    // a rider at Emergency until it is opened or dismissed.
    final kind = const [
      HelmetEventKind.alcohol,
      HelmetEventKind.riderCheck,
      HelmetEventKind.emergencyUpload,
    ][_rng.nextInt(3)];
    _helmetEvents.insert(
      0,
      HelmetEvent(
        id: '${t.deviceId}_${now.millisecondsSinceEpoch}',
        deviceId: t.deviceId!,
        kind: kind,
        at: now,
        detail: switch (kind) {
          HelmetEventKind.alcohol =>
            'Alcohol threshold exceeded · raw 934 · threshold 900',
          HelmetEventKind.emergencyUpload => 'crash: tilt 78° held 12 s',
          _ => 'Rider check alert: posture unchanged',
        },
        riderId: t.riderId,
        riderName: _riderFor(t.riderId!)?.fullName,
        lat: t.lat,
        lng: t.lng,
      ),
    );
    if (_helmetEvents.length > 10) _helmetEvents.removeLast();
    _helmetEventsCtrl.add(List.unmodifiable(_helmetEvents));
  }

  /// Alerts arrive on an irregular 10–14s cadence — a fixed beat reads as fake.
  void _scheduleNextAlert() {
    final delay = Duration(milliseconds: 10000 + _rng.nextInt(4001));
    _alertTimer = Timer(delay, _spawnAlert);
  }

  /// An alert every beat; about one beat in six also brings a helmet-only
  /// event for an operator to open.
  void _spawnAlert() {
    _emitAlert();
    if (_rng.nextDouble() < 0.16) _emitHelmetEvent();
    _scheduleNextAlert();
  }

  /// Spawns one alert without touching the timer.
  ///
  /// Separated from [_spawnAlert] so tests can drive the simulation a step at
  /// a time — calling the timer path directly would reschedule and orphan the
  /// pending timer.
  @visibleForTesting
  void debugEmitAlert() => _emitAlert();

  void _emitAlert() {
    final district = kFleetDistricts[_rng.nextInt(kFleetDistricts.length)];
    final type = _randomType();
    final rider = _alertCandidate();

    if (rider != null) {
      final now = DateTime.now();
      // An SOS comes from the rider app, carrying the helmet's last fix and
      // when it was taken: up to 15 min old, so both the plain and the
      // amber "stale position" labels turn up in the simulation.
      final fromApp = type == AlertType.sos;
      _alerts.insert(
        0,
        AlertEvent(
          id: 'A-${_nextAlertId++}',
          riderId: rider.id,
          riderName: rider.fullName,
          type: type,
          lat: district.lat + _signed(0.006),
          lng: district.lng + _signed(0.006),
          address: district.address,
          timestamp: now,
          status: AlertStatus.open,
          deviceId: rider.helmetId,
          source: fromApp ? AlertSource.riderApp : AlertSource.helmet,
          locationFixAt: fromApp
              ? now.subtract(Duration(seconds: 20 + _rng.nextInt(15 * 60)))
              : null,
        ),
      );
      if (_alerts.length > maxAlerts) _alerts.removeLast();

      // A crash or SOS flips the rider red — that one write is what makes the
      // donut, the map dot and the priority chart all react together.
      if (type.isCritical) _setStatus(rider.id, RiderStatus.emergency);
    }

    _standDownOldestEmergency();
    _publishAlerts();
    _publishRiders();
  }

  /// Anyone but an offline helmet can raise an alert; riding riders are the
  /// likeliest so the map usually has a dot to turn red.
  Rider? _alertCandidate() {
    final riding = _riders
        .where((r) => r.status == RiderStatus.riding)
        .toList();
    if (riding.isNotEmpty && _rng.nextDouble() < 0.7) {
      return riding[_rng.nextInt(riding.length)];
    }
    final available = _riders
        .where((r) => r.status != RiderStatus.offline)
        .toList();
    if (available.isEmpty) return null;
    return available[_rng.nextInt(available.length)];
  }

  /// Weighted so criticals stay the exception, not the norm.
  AlertType _randomType() {
    final roll = _rng.nextDouble();
    if (roll < 0.18) return AlertType.crash;
    if (roll < 0.34) return AlertType.sos;
    if (roll < 0.64) return AlertType.alcoholWarning;
    return AlertType.lowBattery;
  }

  /// Emergencies would otherwise pile up until the whole fleet is red; once
  /// three are open, the first one in fleet order goes back on the road.
  ///
  /// Only riders with no active critical alert are eligible — an alert the
  /// operator is working through owns its rider's status until it is
  /// resolved, so a demo acknowledge/dispatch can never be silently undone by
  /// this timer. Riders qualify again once their alerts are resolved, or once
  /// the [maxAlerts] cap ages them off the board entirely.
  ///
  /// Consequence worth knowing during a demo: if the operator never resolves
  /// anything, emergencies persist rather than self-clearing. Clearing them
  /// is the operator's job as of the response workflow.
  void _standDownOldestEmergency() {
    final emergencies = _riders
        .where((r) => r.status == RiderStatus.emergency)
        .toList();
    if (emergencies.length < 3) return;

    for (final rider in emergencies) {
      final hasActiveAlert = _alerts.any(
        (a) => a.riderId == rider.id && a.type.isCritical && a.status.isActive,
      );
      if (!hasActiveAlert) {
        _setStatus(rider.id, RiderStatus.riding);
        return;
      }
    }
  }

  Rider? _riderFor(String riderId) {
    for (final r in _riders) {
      if (r.id == riderId) return r;
    }
    return null;
  }

  void _setStatus(String riderId, RiderStatus status) {
    final index = _riders.indexWhere((r) => r.id == riderId);
    if (index == -1) return;
    _riders[index] = _riders[index].copyWith(status: status);
  }

  double _signed(double magnitude) => (_rng.nextDouble() * 2 - 1) * magnitude;

  @override
  void dispose() {
    _jitterTimer?.cancel();
    _alertTimer?.cancel();
    _jitterTimer = null;
    _alertTimer = null;
    _ridersCtrl.close();
    _telemetryCtrl.close();
    _alertsCtrl.close();
    _helmetEventsCtrl.close();
  }
}

/// A broadcast stream that delivers [current] to each new listener inside
/// `listen()` itself, before forwarding [updates].
///
/// `Stream.multi` cannot do this: its `onListen` runs inside a guarded
/// callback, so even `addSync` is queued until the next microtask, and the
/// controller would start empty for one turn of the event loop.
class _ReplayStream<T> extends Stream<T> {
  final T Function() _current;
  final Stream<T> _updates;

  _ReplayStream(this._current, this._updates);

  @override
  bool get isBroadcast => true;

  @override
  StreamSubscription<T> listen(
    void Function(T event)? onData, {
    Function? onError,
    void Function()? onDone,
    bool? cancelOnError,
  }) {
    final subscription = _updates.listen(
      onData,
      onError: onError,
      onDone: onDone,
      cancelOnError: cancelOnError,
    );
    onData?.call(_current());
    return subscription;
  }
}
