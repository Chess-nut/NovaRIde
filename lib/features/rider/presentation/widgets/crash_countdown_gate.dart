import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:novaride/shared/models/models.dart' show kCrashCountdown;

import '../../../../app/di.dart';
import '../../../../core/errors/failure.dart';
import '../../../../core/utils/app_logger.dart';
import '../../../../shared/theme.dart';
import '../../../../shared/widgets/nova_kit.dart';
import '../../domain/entities/rider_alert.dart';
import '../providers/rider_alerts_provider.dart';
import 'sos_countdown.dart' show kSosHotline, sosCallerProvider;

/// The false-positive countdown (FIRMWARE_CONTRACT.md §3.8).
///
/// Wraps every screen of the app. When the helmet raises a crash for this
/// rider, it covers the screen with a countdown and one action: *I'm OK*.
/// Cancelling inside the countdown calls the alert off; doing nothing lets
/// it escalate to the dispatcher when the countdown runs out.
///
/// **The countdown can only suppress.** Escalation does not depend on
/// anything here: the rules stop accepting a cancel 15 s after the alert's
/// server timestamp, and the console shows it as open from then on. If this
/// widget never runs — app closed, phone broken — the alert goes through.
///
/// **It is shown only while the app is open and in the foreground.** A
/// backgrounded app's listener may be stopped by the OS, and then nothing
/// is shown and the alert escalates. Keeping it alive in the background
/// needs an Android foreground service, which is future work.
///
/// The countdown is timed against the phone's clock, which on a phone with
/// network time is within a second of the server's.
///
/// **What the rider sees** is R3 in the v2 redesign: a full-screen 15 s
/// ring, an 88 dp *I'm OK*, and *Get help now*. Get help now calls
/// [kSosHotline] straight away; the crash alert itself still escalates on
/// the server's clock, as it would have anyway. When the countdown runs
/// out with no answer, the phone also calls [kSosHotline] if
/// [kCallHotlineAfterCrash] is on — the redesign's "then calls 122".
class CrashCountdownGate extends ConsumerStatefulWidget {
  const CrashCountdownGate({super.key, required this.child});

  final Widget child;

  @override
  ConsumerState<CrashCountdownGate> createState() => _CrashCountdownGateState();
}

enum _Phase {
  counting,
  cancelling,
  cancelled,
  escalated,
  takenUp,
  failed,

  /// The rider tapped Get help now.
  helpRequested,
}

/// Whether the phone calls [kSosHotline] when a crash countdown runs out
/// unanswered while the app is open, as an SOS does.
///
/// The v2 redesign's crash screen promises it ("…then calls 122"); its
/// design notes list it as a question for the team. One switch, so the
/// team's answer is a one-line change.
const bool kCallHotlineAfterCrash = true;

/// How long after a cancelled alert's arrival the rules accept a late
/// stand-down (isRiderStandDown).
const _standDownWindow = Duration(seconds: 90);

/// A cancel that does not come back in this long is reported as not
/// reaching NovaRide. Firestore may still deliver it, but if it arrives
/// after the countdown the rules refuse it, so "the dispatcher has it" is
/// the true thing to say.
const _cancelTimeout = Duration(seconds: 8);

class _CrashCountdownGateState extends ConsumerState<CrashCountdownGate> {
  RiderAlert? _active;
  _Phase _phase = _Phase.counting;
  Timer? _ticker;
  final _dismissed = <String>{};

  /// The last alert this rider cancelled, for the late stand-down.
  RiderAlert? _lastCancelled;
  bool _standingDown = false;

  /// Alerts the hotline has already been called for, so one crash never
  /// rings it twice.
  final _calledFor = <String>{};

  @override
  void initState() {
    super.initState();
    ref.listenManual(
      riderAlertsProvider,
      (_, next) => _onAlerts(next.value ?? const []),
      fireImmediately: true,
    );
    ref.listenManual(
      linkedRiderProvider,
      (_, next) => _onRider(next.value),
      fireImmediately: true,
    );
  }

  @override
  void dispose() {
    _ticker?.cancel();
    super.dispose();
  }

  void _onAlerts(List<RiderAlert> alerts) {
    final active = _active;
    if (active != null) {
      // A dispatcher acknowledged it during the countdown: help is coming,
      // and the rules no longer accept a cancel.
      final now = alerts.where((a) => a.id == active.id).firstOrNull;
      if (_phase == _Phase.counting &&
          now != null &&
          now.status != RiderAlertStatus.pending &&
          now.status != RiderAlertStatus.cancelled) {
        _settle(_Phase.takenUp);
      }
      return;
    }

    final clock = DateTime.now();
    for (final a in alerts) {
      final ends = a.countdownEndsAt;
      if (ends == null || !ends.isAfter(clock) || _dismissed.contains(a.id)) {
        continue;
      }
      setState(() {
        _active = a;
        _phase = _Phase.counting;
      });
      _ticker?.cancel();
      _ticker = Timer.periodic(
        const Duration(milliseconds: 250),
        (_) => _tick(),
      );
      return;
    }
  }

  void _tick() {
    final ends = _active?.countdownEndsAt;
    if (_phase != _Phase.counting || ends == null) return;
    if (!ends.isAfter(DateTime.now())) {
      _settle(_Phase.escalated);
      if (kCallHotlineAfterCrash) _callHotline(once: true);
    } else {
      setState(() {});
    }
  }

  void _settle(_Phase phase) {
    _ticker?.cancel();
    if (mounted) setState(() => _phase = phase);
  }

  Future<void> _cancel() async {
    final alert = _active;
    final rider = ref.read(linkedRiderProvider).value;
    if (alert == null || rider == null || _phase != _Phase.counting) return;
    setState(() => _phase = _Phase.cancelling);
    try {
      await ref
          .read(riderAlertRepositoryProvider)
          .cancelPendingCrash(
            alertId: alert.id,
            riderId: rider.riderId,
            standDown: rider.status == 'emergency',
          )
          .timeout(_cancelTimeout);
      _lastCancelled = alert;
      _settle(_Phase.cancelled);
    } on Failure catch (failure) {
      AppLogger.w(
        'countdown: cancel of ${alert.id} refused: ${failure.message}',
      );
      _settle(_Phase.failed);
    } on TimeoutException {
      AppLogger.w('countdown: cancel of ${alert.id} timed out');
      _settle(_Phase.failed);
    }
  }

  /// Get help now: call the hotline at once. The alert escalates on the
  /// server's clock regardless, so nothing else needs sending.
  void _getHelp() {
    if (_phase != _Phase.counting) return;
    _settle(_Phase.helpRequested);
    _callHotline(once: true);
  }

  void _callHotline({bool once = false}) {
    final id = _active?.id;
    if (once && id != null && !_calledFor.add(id)) return;
    final call = ref.read(sosCallerProvider);
    unawaited(
      call(kSosHotline).catchError((Object e, StackTrace s) {
        AppLogger.w('Calling $kSosHotline failed', error: e, stackTrace: s);
        if (mounted) {
          ScaffoldMessenger.maybeOf(context)?.showSnackBar(
            const SnackBar(
              content: Text('Couldn\'t start the call. Dial $kSosHotline.'),
            ),
          );
        }
      }),
    );
  }

  /// The helmet's emergency write can land after the cancel. If it does,
  /// and nothing else critical is live for this rider, stand down — once.
  Future<void> _onRider(LinkedRider? rider) async {
    // Signed out, or unlinked, mid-countdown: it is no longer theirs to
    // answer, and the alert escalates on its own.
    if (rider == null && _active != null && mounted) {
      _ticker?.cancel();
      setState(() => _active = null);
    }
    final cancelled = _lastCancelled;
    if (rider == null || cancelled == null || _standingDown) return;
    if (rider.status != 'emergency') return;
    final arrived = cancelled.timestamp;
    if (arrived == null ||
        !arrived.add(_standDownWindow).isAfter(DateTime.now())) {
      return;
    }
    final alerts = ref.read(riderAlertsProvider).value ?? const [];
    final otherLive = alerts.any(
      (a) => a.id != cancelled.id && a.isCritical && a.isLive,
    );
    if (otherLive) return;

    _standingDown = true;
    try {
      await ref
          .read(riderAlertRepositoryProvider)
          .standDown(riderId: rider.riderId, alertId: cancelled.id);
    } on Failure catch (failure) {
      AppLogger.w('countdown: late stand-down refused: ${failure.message}');
    } finally {
      _standingDown = false;
      _lastCancelled = null;
    }
  }

  void _dismiss() {
    setState(() {
      if (_active != null) _dismissed.add(_active!.id);
      _active = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final active = _active;
    return Stack(
      children: [
        widget.child,
        if (active != null)
          Positioned.fill(child: _buildOverlay(context, active)),
      ],
    );
  }

  Widget _buildOverlay(BuildContext context, RiderAlert alert) {
    final ends = alert.countdownEndsAt;
    final total = kCrashCountdown.inMilliseconds;
    final leftMs = ends == null
        ? 0
        : ends.difference(DateTime.now()).inMilliseconds.clamp(0, total);
    final remaining = (leftMs / 1000).ceil();
    final counting = _phase == _Phase.counting || _phase == _Phase.cancelling;
    final at = alert.timestamp;

    final Widget body;
    if (counting) {
      body = Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Center(
            child: KitIconCircle(
              glyph: NovaGlyph.triangleAlert,
              color: NovaColors.red,
              size: 64,
              iconSize: 32,
            ),
          ),
          const SizedBox(height: 16),
          Semantics(
            header: true,
            child: const Text(
              'Crash detected',
              textAlign: TextAlign.center,
              style: KitText.headlineL,
            ),
          ),
          const SizedBox(height: 16),
          Text(
            at == null
                ? 'Your helmet felt a hard impact.'
                : 'Your helmet felt a hard impact at ${kitClock(at)}.',
            textAlign: TextAlign.center,
            style: KitText.bodyL.copyWith(color: NovaColors.secondaryText),
          ),
          const SizedBox(height: 16),
          Center(
            child: KitCountdownRing(
              seconds: remaining,
              fraction: leftMs / total,
              caption: 'seconds left',
              numberKey: const ValueKey('countdown-seconds'),
              semanticLabel: 'Crash detected. $remaining seconds left to '
                  'say you are OK.',
            ),
          ),
          const SizedBox(height: 16),
          const Text(
            kCallHotlineAfterCrash
                ? 'If you don’t answer, NovaRide alerts dispatch and your '
                      'guardians, then calls $kSosHotline.'
                : 'If you don’t answer, NovaRide alerts dispatch and your '
                      'guardians.',
            textAlign: TextAlign.center,
            style: KitText.bodyM,
          ),
          const SizedBox(height: 16),
          const Spacer(),
          KitButton(
            kind: KitButtonKind.safe,
            icon: NovaGlyph.check,
            label: 'I’m OK',
            height: 88,
            busy: _phase == _Phase.cancelling,
            onPressed: _cancel,
          ),
          const SizedBox(height: 16),
          KitButton(
            kind: KitButtonKind.emergencyOutline,
            label: 'Get help now',
            onPressed: _phase == _Phase.counting ? _getHelp : null,
          ),
        ],
      );
    } else {
      final calling = kCallHotlineAfterCrash || _phase == _Phase.helpRequested;
      final (KitTone tone, NovaGlyph glyph, String headline, String text) =
          switch (_phase) {
            _Phase.cancelled => (
              KitTone.safe,
              NovaGlyph.checkCircle,
              'Alert cancelled',
              'Nobody has been dispatched. Ride safe.',
            ),
            _Phase.helpRequested => (
              KitTone.critical,
              NovaGlyph.phone,
              'Getting you help',
              'Your phone is calling $kSosHotline. NovaRide dispatch and your '
                  'guardians get your crash alert when the countdown ends.',
            ),
            _Phase.takenUp => (
              KitTone.critical,
              NovaGlyph.shield,
              'A dispatcher is responding',
              'Help is being arranged. Keep your phone with you; they may '
                  'call.',
            ),
            _Phase.failed => (
              KitTone.warning,
              NovaGlyph.triangleAlert,
              'The alert could not be cancelled',
              'It may have been too late, or the phone could not reach '
                  'NovaRide. The dispatcher has the alert and may call you.',
            ),
            _ => (
              KitTone.critical,
              NovaGlyph.alertCircle,
              'The dispatcher has been alerted',
              calling
                  ? 'Your phone is calling $kSosHotline. Help is being '
                        'arranged; keep your phone with you.'
                  : 'Help is being arranged. Keep your phone with you; they '
                        'may call.',
            ),
          };
      final offerCall = _phase != _Phase.cancelled;

      body = Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Spacer(),
          Center(
            child: KitIconCircle(
              glyph: glyph,
              color: tone.color,
              size: 64,
              iconSize: 32,
            ),
          ),
          const SizedBox(height: 16),
          Semantics(
            liveRegion: true,
            child: Text(
              headline,
              textAlign: TextAlign.center,
              style: KitText.headlineL,
            ),
          ),
          const SizedBox(height: 16),
          Text(
            text,
            textAlign: TextAlign.center,
            style: KitText.bodyL.copyWith(color: NovaColors.secondaryText),
          ),
          const SizedBox(height: 16),
          const Spacer(),
          if (offerCall) ...[
            KitButton(
              kind: KitButtonKind.emergencyOutline,
              icon: NovaGlyph.phone,
              label: calling || _calledFor.contains(alert.id)
                  ? 'Call $kSosHotline again'
                  : 'Call $kSosHotline',
              onPressed: _callHotline,
            ),
            const SizedBox(height: 16),
          ],
          KitButton(
            kind: KitButtonKind.secondary,
            label: 'Close',
            onPressed: _dismiss,
          ),
        ],
      );
    }

    return Material(
      color: NovaColors.background,
      child: SafeArea(
        child: CustomScrollView(
          slivers: [
            SliverFillRemaining(
              hasScrollBody: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 24, 16, 24),
                child: body,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
