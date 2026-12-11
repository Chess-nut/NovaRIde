/// What the rider screens can honestly say about the helmet right now.
///
/// Home and Helmet read the same stream and must never disagree, so the
/// reading lives here once: the phase of the stream, whether the helmet is
/// live, and — for each sensor — a word, a status colour and a sentence.
///
/// The rules carried over from the first Home screen:
///
/// * a missing `online` or `lastSeen` is not live — there is no telling,
///   and the firmware never writes `online: false`, so freshness decides;
/// * speed only while the helmet is live and its fix is current;
/// * a position older than a couple of minutes is "Last known", never
///   passed off as where the rider is;
/// * a reading the helmet did not send is "No reading", never zero.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:novaride/core/errors/firebase_failure_mapper.dart';
import 'package:novaride/shared/widgets/nova_kit.dart';

import '../../domain/entities/helmet_telemetry.dart';
import '../providers/helmet_telemetry_provider.dart';

enum RiderHelmetPhase {
  /// No snapshot yet.
  connecting,

  /// The stream failed; the screen says why and offers Retry.
  error,

  /// The snapshot arrived and there is nothing at that device id.
  missing,

  /// The helmet's node, live or stale. Its fields may still be absent.
  reporting,
}

/// A status in words: "Working", "No reading".
typedef KitReading = ({String label, KitTone tone, String detail});

class RiderHelmetView {
  const RiderHelmetView(
    this.phase, {
    this.telemetry,
    this.live = false,
    this.errorMessage,
    this.now,
  });

  factory RiderHelmetView.from(
    AsyncValue<HelmetTelemetry?> async,
    DateTime now,
  ) {
    // A retry after an error keeps the old error while it loads; show that
    // as connecting rather than as the failure it is recovering from.
    if (async.hasError && !async.isLoading) {
      return RiderHelmetView(
        RiderHelmetPhase.error,
        errorMessage: messageFor(async.error!),
        now: now,
      );
    }
    if (async.hasValue && !async.hasError) {
      final telemetry = async.value;
      if (telemetry == null) {
        return RiderHelmetView(RiderHelmetPhase.missing, now: now);
      }
      return RiderHelmetView(
        RiderHelmetPhase.reporting,
        telemetry: telemetry,
        now: now,
        live:
            telemetry.online == true &&
            telemetry.isFresh(now, helmetStaleAfter),
      );
    }
    return RiderHelmetView(RiderHelmetPhase.connecting, now: now);
  }

  final RiderHelmetPhase phase;
  final HelmetTelemetry? telemetry;

  /// Says it is online, and wrote within [helmetStaleAfter].
  final bool live;
  final String? errorMessage;

  /// The clock this view was read at.
  final DateTime? now;

  bool get reporting => phase == RiderHelmetPhase.reporting;

  /// Reporting, but not within [helmetStaleAfter].
  bool get stale => reporting && !live;

  /// Live, and the helmet's own threshold says the rider has been drinking.
  bool get alcoholAlert => live && telemetry?.alcoholAlert == true;

  /// The helmet's speed, only while it is live and its fix is current.
  double? get currentSpeedKmph {
    final at = now;
    return live && at != null ? telemetry?.currentSpeedKmph(at) : null;
  }

  bool get hasPosition => telemetry?.lat != null && telemetry?.lng != null;

  /// A usable position taken in the last couple of minutes, while live.
  bool get hasCurrentFix {
    final at = now;
    return live && at != null && telemetry?.hasCurrentFix(at) == true;
  }

  /// "5 s ago" for the helmet's last write, or null.
  String? get lastHeard {
    final seen = telemetry?.lastSeen;
    final at = now;
    return seen == null || at == null ? null : kitAgo(seen, at);
  }

  /// "Wi‑Fi" or "Cellular", from what the helmet says it is on.
  String? get connection {
    final ip = telemetry?.ip;
    if (ip == null) return null;
    return ip == 'cellular' ? 'Cellular' : 'Wi‑Fi';
  }

  /// What every sensor says while the helmet is not reporting live.
  KitReading _notLive(String liveDetail) => switch (phase) {
    RiderHelmetPhase.connecting => (
      label: 'Connecting…',
      tone: KitTone.offline,
      detail: 'Waiting for the helmet\'s first report',
    ),
    RiderHelmetPhase.error => (
      label: 'Error',
      tone: KitTone.warning,
      detail: errorMessage ?? 'Can\'t reach helmet data',
    ),
    RiderHelmetPhase.missing => (
      label: 'No helmet',
      tone: KitTone.offline,
      detail: 'No helmet has reported yet',
    ),
    RiderHelmetPhase.reporting => (
      label: 'No reading',
      tone: KitTone.offline,
      detail: liveDetail,
    ),
  };

  /// The impact switch and motion sensor that detect a crash.
  KitReading get crashSensor {
    if (!live) return _notLive('Shows while the helmet is live');
    final t = telemetry!;
    if (t.accelerometerReady == false) {
      return (
        label: 'Not ready',
        tone: KitTone.warning,
        detail: 'The motion sensor says it isn\'t ready',
      );
    }
    if (t.impactG == null) {
      return (
        label: 'No reading',
        tone: KitTone.offline,
        detail: 'The helmet sent no crash-sensor reading',
      );
    }
    return (
      label: 'Working',
      tone: KitTone.safe,
      detail: t.sw420Active == null
          ? 'Motion sensor reporting'
          : 'Impact switch and motion sensor both reporting',
    );
  }

  /// The MQ-3 breath sensor in the mouth vent.
  KitReading get alcohol {
    if (!live) return _notLive('Shows while the helmet is live');
    final t = telemetry!;
    if (t.alcoholAlert == true) {
      return (
        label: 'Detected',
        tone: KitTone.warning,
        detail: 'Above the helmet\'s threshold. Please don\'t ride.',
      );
    }
    // A verdict with no reading behind it is not "sober".
    if (t.alcoholRelativeIndex == null) {
      return (
        label: 'No reading',
        tone: KitTone.offline,
        detail: 'The helmet sent no breath reading',
      );
    }
    if (t.alcoholAlert == false) {
      return (
        label: 'None detected',
        tone: KitTone.safe,
        detail: 'Breath sensor in the mouth vent',
      );
    }
    return (
      label: 'No verdict',
      tone: KitTone.offline,
      detail: 'The helmet sent a reading but no verdict',
    );
  }

  /// The helmet's GPS fix.
  KitReading get location {
    final t = telemetry;
    final at = now;
    final taken = t?.positionAt;
    if (hasCurrentFix) {
      return (
        label: 'Live fix',
        tone: KitTone.safe,
        detail: taken == null || at == null
            ? 'Position fixed'
            : 'Position fixed ${kitAgo(taken, at)}',
      );
    }
    if (taken != null) {
      return (
        label: 'Last known',
        tone: KitTone.offline,
        detail: at == null ? 'An older position' : 'Last fix ${kitAgo(taken, at)}',
      );
    }
    if (!reporting) return _notLive('');
    // No position on the node at all is not "no fix": some builds write
    // the fix elsewhere, so there is simply nothing to say.
    if (t?.lat == null || t?.lng == null) {
      return (
        label: 'No reading',
        tone: KitTone.offline,
        detail: live
            ? 'The helmet sent no position'
            : 'Shows while the helmet is live',
      );
    }
    return (
      label: 'No fix',
      tone: KitTone.warning,
      detail: 'Searching for satellites. The helmet needs a clear view of '
          'the sky.',
    );
  }

  /// The helmet's link to NovaRide.
  KitReading get link {
    final heard = lastHeard;
    if (live) {
      final via = connection;
      return (
        label: 'Live',
        tone: KitTone.safe,
        detail: switch (via) {
          'Cellular' => 'Cellular · reports every 60 s',
          'Wi‑Fi' => 'Wi‑Fi · reports every 30 s',
          _ => 'Reports every 30–60 s',
        },
      );
    }
    if (stale) {
      return (
        label: 'Offline',
        tone: KitTone.warning,
        detail: heard == null ? 'No report time' : 'Last report $heard',
      );
    }
    return _notLive('');
  }
}
