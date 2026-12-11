/// The SOS button's countdown: 10 seconds to cancel an accidental press,
/// then an SOS alert to NovaRide operations and the rider's guardians.
///
/// **How it reaches them.** The alert is one document in `alerts/`. The
/// operations console and the guardian app already listen there, so it
/// appears on the console's board and on the guardian's Home and Alerts
/// while their app is open. There are no push notifications yet: those
/// need Cloud Functions and Firebase Cloud Messaging.
///
/// **Why the countdown is on the phone.** A helmet crash counts down on the
/// server, so a phone broken in the crash cannot stop the alert. Here the
/// rider is holding the phone and pressed the button themself, so nothing
/// is written until the 10 seconds are up, and Cancel simply never sends.
///
/// **Then it calls [kSosHotline].** As soon as the countdown ends the alert
/// is sent and the phone calls the hotline straight away — the alert keeps
/// sending while the call is up. On Android the call is placed directly
/// (the first time, Android asks the rider to allow phone calls); if that
/// is refused, and on the web, the dialer opens with the number ready.
///
/// **Honest outcomes.** "Sent" only once the server has it. Without a
/// connection the alert stays queued and Firestore sends it on reconnect,
/// and the screen says so. An account not linked to a roster entry cannot
/// raise an alert at all, and the screen says that too, without calling —
/// no countdown has run, so the press may have been an accident. Every
/// outcome offers the call again.
///
/// **What the rider sees** (R4 and R5 in the v2 redesign): a ring counting
/// down from 10 with what will happen and Send now / Cancel SOS; then
/// "SOS active" with a live checklist of what has actually happened —
/// dispatch alerted, guardians alerted, the call started, the dispatcher's
/// response from the alert's own status — and where the helmet is.
/// "I'm safe — close" only closes the screen: the alert stays open until
/// a dispatcher, who can reach the rider, resolves it.
library;

import 'dart:async';

import 'package:flutter/foundation.dart' show defaultTargetPlatform, kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_phone_direct_caller/flutter_phone_direct_caller.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import 'package:novaride/app/di.dart';
import 'package:novaride/core/errors/failure.dart';
import 'package:novaride/core/utils/app_logger.dart';
import 'package:novaride/core/utils/coordinates.dart';
import 'package:novaride/shared/theme.dart';
import 'package:novaride/shared/widgets/nova_kit.dart';

import '../../../guardian/domain/entities/guardian_link.dart';
import '../../domain/entities/rider_alert.dart';
import '../providers/emergency_contacts_provider.dart';

import '../providers/helmet_telemetry_provider.dart';
import '../providers/rider_alerts_provider.dart';

/// How long the rider has to cancel.
const Duration kSosCountdown = Duration(seconds: 10);

/// How long to wait for the server before saying "not confirmed yet".
const Duration kSosConfirmWithin = Duration(seconds: 15);

/// The number the phone calls once the SOS goes out: the Quezon City
/// helpline. Change it here to point every SOS somewhere else.
const String kSosHotline = '122';

/// Places a call to a number. A provider so tests can watch it instead of
/// reaching for a phone.
typedef SosCaller = Future<void> Function(String number);

final sosCallerProvider = Provider<SosCaller>((ref) => placePhoneCall);

/// A direct call on Android; the dialer with the number filled in when
/// that is not possible (permission refused, the web, iOS).
Future<void> placePhoneCall(String number) async {
  if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
    try {
      final placed = await FlutterPhoneDirectCaller.callNumber(number);
      if (placed == true) return;
    } on PlatformException catch (e, s) {
      AppLogger.w('Direct call failed, opening the dialer', error: e, stackTrace: s);
    }
  }
  final opened = await launchUrl(Uri.parse('tel:$number'));
  if (!opened) throw StateError('No app could dial $number');
}

/// Opens the countdown over everything.
Future<void> showSosCountdown(BuildContext context) {
  return showGeneralDialog<void>(
    context: context,
    barrierDismissible: false,
    barrierColor: NovaColors.background,
    pageBuilder: (_, _, _) => const SosCountdownScreen(),
  );
}

enum _Phase { counting, sending, sent, queued, failed, notLinked }

/// Where the automatic call to [kSosHotline] is. The phone app takes over
/// once it starts, so "started" is as far as the app can know.
enum _Call { notYet, connecting, started, failed }

class SosCountdownScreen extends ConsumerStatefulWidget {
  const SosCountdownScreen({super.key});

  @override
  ConsumerState<SosCountdownScreen> createState() => _SosCountdownState();
}

class _SosCountdownState extends ConsumerState<SosCountdownScreen> {
  Timer? _ticker;
  int _left = kSosCountdown.inSeconds;
  _Phase _phase = _Phase.counting;
  bool _called = false;
  _Call _call = _Call.notYet;

  /// The alert, once [RiderAlertRepository.sendSos] has returned its id.
  String? _alertId;

  /// When the server confirmed the alert (by the phone's clock).
  DateTime? _sentAt;
  DateTime? _callStartedAt;

  /// The position sent with the alert, if the helmet had one.
  double? _lat;
  double? _lng;

  @override
  void initState() {
    super.initState();
    // Known to be unlinked: say so now, not after ten seconds.
    final linked = ref.read(linkedRiderProvider);
    if (linked.hasValue && linked.value == null) {
      _phase = _Phase.notLinked;
      return;
    }
    HapticFeedback.heavyImpact();
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) => _tick());
  }

  @override
  void dispose() {
    _ticker?.cancel();
    super.dispose();
  }

  void _tick() {
    if (!mounted) return;
    if (_left <= 1) {
      _send();
      return;
    }
    HapticFeedback.mediumImpact();
    setState(() => _left--);
  }

  // A void seam: the buttons never hold the Future.
  void _send() {
    _ticker?.cancel();
    if (_phase != _Phase.counting && _phase != _Phase.failed) return;
    unawaited(
      _deliver().catchError((Object e, StackTrace s) {
        AppLogger.e('SOS send threw', error: e, stackTrace: s);
        if (mounted) setState(() => _phase = _Phase.failed);
      }),
    );
  }

  Future<void> _deliver() async {
    final rider = ref.read(linkedRiderProvider).value;
    if (rider == null) {
      setState(() => _phase = _Phase.notLinked);
      return;
    }
    final t = ref.read(helmetTelemetryProvider).value;
    setState(() {
      _phase = _Phase.sending;
      _left = 0;
      _lat = t?.lat;
      _lng = t?.lng;
    });
    HapticFeedback.heavyImpact();

    final send = ref
        .read(riderAlertRepositoryProvider)
        .sendSos(
          rider: rider,
          lat: t?.lat,
          lng: t?.lng,
          fixAt: t?.positionAt,
        );
    // The alert is on its way; now the call. Only once per SOS — a retry
    // after a failed send does not ring the hotline a second time.
    if (!_called) {
      _called = true;
      _callHotline();
    }
    try {
      final id = await send.timeout(kSosConfirmWithin);
      if (!mounted) return;
      setState(() {
        _alertId = id;
        _sentAt = DateTime.now();
        _phase = _Phase.sent;
      });
    } on TimeoutException {
      // Still queued: Firestore sends it once the phone is back online.
      if (!mounted) return;
      setState(() => _phase = _Phase.queued);
      unawaited(
        send
            .then((id) {
              if (mounted) {
                setState(() {
                  _alertId = id;
                  _sentAt = DateTime.now();
                  _phase = _Phase.sent;
                });
              }
            })
            .catchError((Object e, StackTrace s) {
              AppLogger.e('Queued SOS failed', error: e, stackTrace: s);
              if (mounted) setState(() => _phase = _Phase.failed);
            }),
      );
    } on Failure catch (e, s) {
      AppLogger.e('SOS refused: ${e.message}', error: e, stackTrace: s);
      if (!mounted) return;
      setState(() => _phase = _Phase.failed);
    }
  }

  void _cancel() {
    _ticker?.cancel();
    Navigator.of(context).pop();
  }

  /// Leaves the screen. The SOS stays open at dispatch: only a dispatcher
  /// can close it, once they have reached the rider.
  void _close() => Navigator.of(context).pop();

  void _callHotline() {
    final call = ref.read(sosCallerProvider);
    setState(() => _call = _Call.connecting);
    unawaited(
      call(kSosHotline)
          .then((_) {
            if (mounted) {
              setState(() {
                _call = _Call.started;
                _callStartedAt = DateTime.now();
              });
            }
          })
          .catchError((Object e, StackTrace s) {
            AppLogger.w('Calling $kSosHotline failed', error: e, stackTrace: s);
            if (!mounted) return;
            setState(() => _call = _Call.failed);
            ScaffoldMessenger.maybeOf(context)?.showSnackBar(
              const SnackBar(
                content: Text('Couldn\'t start the call. Dial $kSosHotline.'),
              ),
            );
          }),
    );
  }

  @override
  Widget build(BuildContext context) {
    final guardians = ref.watch(riderGuardiansProvider).value ??
        const <GuardianLink>[];
    final names = [
      for (final g in guardians)
        if (kitFirstName(g.guardianName).isNotEmpty)
          kitFirstName(g.guardianName),
    ];
    final guardianNames = names.isEmpty
        ? null
        : names.length > 3
        ? kitJoin([...names.take(2), '${names.length - 2} more'])
        : kitJoin(names);

    final Widget body = switch (_phase) {
      _Phase.counting => _Counting(
        left: _left,
        guardianNames: guardianNames,
        onCancel: _cancel,
        onSendNow: _send,
      ),
      _Phase.sending || _Phase.sent || _Phase.queued => _Active(
        phase: _phase,
        guardianNames: guardianNames,
        call: _call,
        sentAt: _sentAt,
        callStartedAt: _callStartedAt,
        alertId: _alertId,
        lat: _lat,
        lng: _lng,
        onCall: _callHotline,
        onClose: _close,
      ),
      _Phase.failed => _Outcome(
        glyph: NovaGlyph.alertCircle,
        tone: KitTone.critical,
        title: 'SOS didn\'t go through',
        body:
            'NovaRide couldn\'t send your alert. Try again — the call to '
            '$kSosHotline has already started.',
        onRetry: _send,
        onCall: _callHotline,
        onClose: _close,
      ),
      _Phase.notLinked => _Outcome(
        glyph: NovaGlyph.shield,
        tone: KitTone.warning,
        title: 'SOS can\'t reach dispatch yet',
        body:
            'Your account isn\'t linked to a NovaRide rider profile, so '
            'there is no one to alert. Ask operations to link it. If you '
            'need help now, call $kSosHotline.',
        onCall: _callHotline,
        onClose: _close,
      ),
    };

    return PopScope(
      // Back during the countdown is a cancel; while sending it is not.
      canPop: _phase != _Phase.sending,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) _ticker?.cancel();
      },
      child: Material(
        color: NovaColors.background,
        child: SafeArea(
          child: CustomScrollView(
            slivers: [
              SliverFillRemaining(hasScrollBody: false, child: body),
            ],
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// R4 · the countdown
// ---------------------------------------------------------------------------

/// "Sending SOS in", the ring, what will happen, Send now and Cancel SOS.
class _Counting extends StatelessWidget {
  const _Counting({
    required this.left,
    required this.guardianNames,
    required this.onCancel,
    required this.onSendNow,
  });

  final int left;
  final String? guardianNames;
  final VoidCallback onCancel;
  final VoidCallback onSendNow;

  @override
  Widget build(BuildContext context) {
    final total = kSosCountdown.inSeconds;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 24, 16, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            header: true,
            child: const Text(
              'Sending SOS in',
              textAlign: TextAlign.center,
              style: KitText.headlineL,
            ),
          ),
          const SizedBox(height: 16),
          Center(
            child: KitCountdownRing(
              seconds: left,
              fraction: left / total,
              caption: 'seconds',
              numberKey: const ValueKey('sos-seconds'),
              semanticLabel: 'Sending SOS in $left seconds',
            ),
          ),
          const SizedBox(height: 16),
          KitCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Then NovaRide will',
                  style: KitText.labelM.copyWith(
                    color: NovaColors.secondaryText,
                  ),
                ),
                const SizedBox(height: 14),
                const _Step(glyph: NovaGlyph.shield, text: 'Alert NovaRide dispatch'),
                if (guardianNames != null) ...[
                  const SizedBox(height: 14),
                  _Step(glyph: NovaGlyph.user, text: 'Alert $guardianNames'),
                ],
                const SizedBox(height: 14),
                const _Step(glyph: NovaGlyph.phone, text: 'Call $kSosHotline'),
              ],
            ),
          ),
          const SizedBox(height: 16),
          const Spacer(),
          KitButton(
            kind: KitButtonKind.emergency,
            label: 'Send now',
            onPressed: onSendNow,
          ),
          const SizedBox(height: 16),
          KitButton(
            kind: KitButtonKind.secondary,
            label: 'Cancel SOS',
            height: 72,
            onPressed: onCancel,
          ),
        ],
      ),
    );
  }
}

class _Step extends StatelessWidget {
  const _Step({required this.glyph, required this.text});

  final NovaGlyph glyph;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        KitIconCircle(glyph: glyph, color: NovaColors.red),
        const SizedBox(width: 12),
        Expanded(child: Text(text, style: KitText.titleM)),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// R5 · SOS active
// ---------------------------------------------------------------------------

/// After the countdown: what has actually happened, where the rider is,
/// and the call again.
class _Active extends ConsumerWidget {
  const _Active({
    required this.phase,
    required this.guardianNames,
    required this.call,
    required this.sentAt,
    required this.callStartedAt,
    required this.alertId,
    required this.lat,
    required this.lng,
    required this.onCall,
    required this.onClose,
  });

  final _Phase phase;
  final String? guardianNames;
  final _Call call;
  final DateTime? sentAt;
  final DateTime? callStartedAt;
  final String? alertId;
  final double? lat;
  final double? lng;
  final VoidCallback onCall;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final now = ref.watch(helmetClockProvider).value ?? DateTime.now();
    final telemetry = ref.watch(helmetTelemetryProvider).value;
    RiderAlert? alert;
    for (final a in ref.watch(riderAlertsProvider).value ?? const <RiderAlert>[]) {
      if (a.id == alertId) alert = a;
    }
    final hasPosition = lat != null && lng != null;
    final sent = phase == _Phase.sent;
    final sentTime = sentAt == null ? null : kitClock(sentAt!);

    final (KitTone tone, NovaGlyph glyph, String title, String subtitle) =
        switch (phase) {
          _Phase.queued => (
            KitTone.warning,
            NovaGlyph.triangleAlert,
            'Not confirmed yet',
            'No connection. Your SOS is saved and sends as soon as you\'re '
                'back online.',
          ),
          _Phase.sent => (
            KitTone.critical,
            NovaGlyph.alertCircle,
            'SOS active',
            'Sent at ${sentTime ?? 'just now'} · '
                '${hasPosition ? 'sharing your location' : 'no GPS fix to share'}',
          ),
          _ => (
            KitTone.critical,
            NovaGlyph.alertCircle,
            'Sending SOS…',
            'Alerting NovaRide dispatch and your guardians.',
          ),
        };

    Widget delivery(String done, String pending) => switch (phase) {
      _Phase.sent => KitCheckRow(
        glyph: NovaGlyph.checkCircle,
        color: NovaColors.green,
        text: done,
        time: sentTime,
      ),
      _Phase.queued => KitCheckRow(
        glyph: NovaGlyph.clock,
        color: NovaColors.amber,
        text: pending,
        pill: const KitStatusPill(label: 'Queued', tone: KitTone.warning),
      ),
      _ => KitCheckRow(
        glyph: NovaGlyph.loader,
        color: NovaColors.cyan,
        text: pending,
        pill: const KitStatusPill(label: 'Sending', tone: KitTone.action),
      ),
    };

    final callRow = switch (call) {
      _Call.started => KitCheckRow(
        glyph: NovaGlyph.checkCircle,
        color: NovaColors.green,
        text: 'Call to $kSosHotline started',
        time: callStartedAt == null ? null : kitClock(callStartedAt!),
      ),
      _Call.failed => const KitCheckRow(
        glyph: NovaGlyph.triangleAlert,
        color: NovaColors.amber,
        text: 'Couldn\'t start the call',
        pill: KitStatusPill(label: 'Dial $kSosHotline', tone: KitTone.warning),
      ),
      _Call.connecting => const KitCheckRow(
        glyph: NovaGlyph.loader,
        color: NovaColors.cyan,
        text: 'Calling $kSosHotline',
        pill: KitStatusPill(label: 'Connecting', tone: KitTone.action),
      ),
      _Call.notYet => const KitCheckRow(
        glyph: NovaGlyph.circle,
        color: NovaColors.offline,
        text: 'Call $kSosHotline',
        pill: KitStatusPill(label: 'Next', tone: KitTone.offline),
      ),
    };

    final dispatcherRow = switch (sent ? alert?.status : null) {
      RiderAlertStatus.acknowledged => const KitCheckRow(
        glyph: NovaGlyph.checkCircle,
        color: NovaColors.green,
        text: 'Seen by dispatch',
        pill: KitStatusPill(label: 'Seen', tone: KitTone.action),
      ),
      RiderAlertStatus.dispatched => const KitCheckRow(
        glyph: NovaGlyph.checkCircle,
        color: NovaColors.green,
        text: 'Help is on the way',
        pill: KitStatusPill(label: 'Dispatched', tone: KitTone.action),
      ),
      RiderAlertStatus.resolved => const KitCheckRow(
        glyph: NovaGlyph.checkCircle,
        color: NovaColors.green,
        text: 'Dispatch closed your SOS',
        pill: KitStatusPill(label: 'Resolved', tone: KitTone.safe),
      ),
      _ => const KitCheckRow(
        glyph: NovaGlyph.circle,
        color: NovaColors.offline,
        text: 'Dispatcher response',
        pill: KitStatusPill(label: 'Waiting', tone: KitTone.offline),
      ),
    };

    final fixAt = telemetry?.positionAt;
    final locationDetail = !hasPosition
        ? 'Dispatch sees your position once the helmet has a GPS fix.'
        : fixAt == null
        ? 'The helmet reports every 30 s'
        : 'The helmet reports every 30 s · last fix ${kitAgo(fixAt, now)}';

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          KitStatusBand(tone: tone, glyph: glyph, title: title, subtitle: subtitle),
          const SizedBox(height: 16),
          KitCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Semantics(
                  header: true,
                  child: const Text('What’s happening', style: KitText.titleM),
                ),
                const SizedBox(height: 14),
                delivery('NovaRide dispatch alerted', 'NovaRide dispatch'),
                if (guardianNames != null) ...[
                  const SizedBox(height: 14),
                  delivery('$guardianNames alerted', guardianNames!),
                ],
                const SizedBox(height: 14),
                callRow,
                const SizedBox(height: 14),
                dispatcherRow,
              ],
            ),
          ),
          const SizedBox(height: 16),
          KitCard(
            child: Row(
              children: [
                const KitIconCircle(
                  glyph: NovaGlyph.mapPin,
                  color: NovaColors.cyan,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        hasPosition
                            ? '${formatLatitude(lat!)}, ${formatLongitude(lng!)}'
                            : 'No GPS fix to share',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: KitText.titleM,
                      ),
                      const SizedBox(height: 2),
                      Text(locationDetail, style: KitText.bodyM),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          const Text(
            'If you can, move somewhere safe and keep your phone with you. '
            'Dispatch closes the SOS once they’ve reached you.',
            style: KitText.bodyM,
          ),
          const SizedBox(height: 16),
          const Spacer(),
          KitButton(
            kind: KitButtonKind.emergencyOutline,
            icon: NovaGlyph.phone,
            label: 'Call $kSosHotline again',
            onPressed: onCall,
          ),
          const SizedBox(height: 16),
          KitButton(
            kind: KitButtonKind.secondary,
            label: 'I’m safe — close',
            onPressed: phase == _Phase.sending ? null : onClose,
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Outcomes that need the rider to act
// ---------------------------------------------------------------------------

/// What went wrong, and what the rider can do next.
class _Outcome extends StatelessWidget {
  const _Outcome({
    required this.glyph,
    required this.tone,
    required this.title,
    required this.body,
    this.onRetry,
    this.onCall,
    this.onClose,
  });

  final NovaGlyph glyph;
  final KitTone tone;
  final String title;
  final String body;
  final VoidCallback? onRetry;
  final VoidCallback? onCall;
  final VoidCallback? onClose;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 24, 16, 24),
      child: Column(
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
              title,
              textAlign: TextAlign.center,
              style: KitText.headlineL,
            ),
          ),
          const SizedBox(height: 16),
          Text(
            body,
            textAlign: TextAlign.center,
            style: KitText.bodyL.copyWith(color: NovaColors.secondaryText),
          ),
          const SizedBox(height: 16),
          const Spacer(),
          if (onRetry != null) ...[
            KitButton(
              kind: KitButtonKind.emergency,
              label: 'Try again',
              onPressed: onRetry,
            ),
            const SizedBox(height: 16),
          ],
          if (onCall != null) ...[
            KitButton(
              kind: KitButtonKind.emergencyOutline,
              icon: NovaGlyph.phone,
              label: 'Call $kSosHotline',
              onPressed: onCall,
            ),
            const SizedBox(height: 16),
          ],
          if (onClose != null)
            KitButton(
              kind: KitButtonKind.ghost,
              label: 'Close',
              height: 48,
              onPressed: onClose,
            ),
        ],
      ),
    );
  }
}
