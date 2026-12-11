import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/constants/app_routes.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/utils/coordinates.dart';
import '../../../../core/widgets/nova_lists.dart';
import '../../../../shared/models/models.dart' show kCrashCountdown;
import '../../../../shared/theme.dart';
import '../../../../shared/widgets/nova_kit.dart';
import '../../../rider/domain/entities/rider_alert.dart';
import '../../../rider/presentation/providers/helmet_telemetry_provider.dart';
import '../../../rider/presentation/widgets/sos_countdown.dart' show kSosHotline;
import '../../domain/entities/guardian_link.dart';
import '../providers/guardian_providers.dart';
import '../widgets/guardian_common.dart';
import 'guardian_connect_view.dart';

/// The guardian's Home (G1 and G2 in the v2 redesign).
///
/// Not linked yet: "Connect to a rider" ([GuardianConnectView]).
///
/// Linked: the rider's name, one status band from the helmet (riding,
/// connected, offline, alcohol), their live location, Call, and this
/// week's safety summary from their alerts.
///
/// A crash or SOS still being worked takes over the whole screen instead:
/// what happened, a checklist of what has actually happened since, where
/// the helmet is, Call the rider and Call 122.
///
/// Nothing here is invented. Speed shows only while the helmet is live;
/// there is no trip duration or battery, because nothing records either.
class GuardianHomePage extends ConsumerWidget {
  const GuardianHomePage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final linkAsync = ref.watch(myGuardianLinkProvider);
    final link = linkAsync.value;
    final alerts = ref.watch(followedAlertsProvider).value ?? const <RiderAlert>[];
    final emergency = link == null ? null : activeEmergencyIn(alerts);

    Widget body;
    if (linkAsync.isLoading && !linkAsync.hasValue) {
      body = const Center(child: CircularProgressIndicator());
    } else if (linkAsync.hasError && link == null) {
      body = Padding(
        padding: const EdgeInsets.all(kRiderGutter),
        child: NovaEmptyState(
          icon: Icons.cloud_off_outlined,
          title: 'Couldn\'t load your rider',
          message: 'Check your connection and try again.',
          action: TextButton(
            onPressed: () => ref.invalidate(myGuardianLinkProvider),
            child: const Text('Retry'),
          ),
        ),
      );
    } else if (link == null) {
      body = const Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          NovaScreenHeader(
            title: 'Connect to a rider',
            subtitle: 'Enter the code the rider shows you',
            showBack: false,
          ),
          Expanded(child: GuardianConnectView()),
        ],
      );
    } else if (emergency != null) {
      body = _EmergencyTakeover(alert: emergency);
    } else {
      body = _Dashboard(link: link);
    }

    return Scaffold(
      backgroundColor:
          link == null ? context.colors.surface : NovaColors.background,
      // The bar keeps clear of the system bar itself; without it, the
      // page has to.
      body: SafeArea(bottom: link == null || emergency != null, child: body),
      // The takeover has no bar: the one thing to do is in front of them.
      bottomNavigationBar: link == null || emergency != null
          ? null
          : const GuardianBottomNavBar(selectedIndex: 0),
    );
  }
}

// ---------------------------------------------------------------------------
// G1 · Home
// ---------------------------------------------------------------------------

class _Dashboard extends ConsumerWidget {
  const _Dashboard({required this.link});

  final GuardianLink link;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final account = ref.watch(followedRiderAccountProvider).value;
    final rosterAsync = ref.watch(followedRosterProvider);
    final alertsAsync = ref.watch(followedAlertsProvider);
    final alerts = alertsAsync.value ?? const <RiderAlert>[];
    final now = ref.watch(helmetClockProvider).value ?? DateTime.now();
    final helmet = GuardianHelmetView.from(ref.watch(helmetTelemetryProvider), now);

    final name = account?.displayName ?? 'Your rider';
    final firstName = account?.firstName ?? 'your rider';
    final phone = account?.phoneNumber;

    return Column(
      children: [
        KitTopBar(title: name, subtitle: 'You’re their guardian'),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
            children: [
              _StatusBand(helmet: helmet, now: now),
              if (rosterAsync.hasValue && rosterAsync.value == null) ...[
                const SizedBox(height: 16),
                KitCard(
                  child: Text(
                    'Operations hasn\'t linked $firstName\'s account to a '
                    'helmet yet, so alerts won\'t show here until they do.',
                    style: KitText.bodyM,
                  ),
                ),
              ],
              const SizedBox(height: 16),
              _LiveLocation(
                helmet: helmet,
                now: now,
                firstName: firstName,
                mapHeight: 184,
                pinSize: 44,
                onOpenMap: () => context.go(AppRoutes.guardianMapPath),
              ),
              const SizedBox(height: 16),
              if (phone != null)
                KitButton(
                  kind: KitButtonKind.primary,
                  icon: NovaGlyph.phone,
                  label: 'Call $firstName',
                  onPressed: () => callNumber(context, phone),
                )
              else
                KitCard(
                  child: Text(
                    '$firstName hasn\'t added a phone number to NovaRide, so '
                    'there\'s no number to call from here.',
                    style: KitText.bodyM,
                  ),
                ),
              const SizedBox(height: 16),
              if (alertsAsync.hasError)
                const KitCard(
                  child: Text(
                    'Couldn\'t load alerts. They\'ll appear once the '
                    'connection is back.',
                    style: KitText.bodyM,
                  ),
                )
              else
                _SafetyThisWeek(alerts: alerts, now: now),
            ],
          ),
        ),
      ],
    );
  }
}

/// The one band that says the most important true thing about the helmet.
class _StatusBand extends StatelessWidget {
  const _StatusBand({required this.helmet, required this.now});

  final GuardianHelmetView helmet;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final t = helmet.telemetry;
    final seen = t?.lastSeen;
    final updated = seen == null ? 'updated just now' : 'updated ${kitAgo(seen, now)}';
    final speed = helmet.speedKmph;

    final (KitTone tone, NovaGlyph glyph, String title, String subtitle) =
        switch (helmet.phase) {
          GuardianHelmetPhase.connecting => (
            KitTone.offline,
            NovaGlyph.loader,
            'Connecting to the helmet…',
            'This takes a moment.',
          ),
          GuardianHelmetPhase.error => (
            KitTone.warning,
            NovaGlyph.triangleAlert,
            'Can\'t reach helmet data',
            helmet.errorMessage ?? 'Check your connection.',
          ),
          GuardianHelmetPhase.missing => (
            KitTone.offline,
            NovaGlyph.triangleAlert,
            'No helmet data yet',
            'The helmet hasn\'t reported since it was set up.',
          ),
          GuardianHelmetPhase.reporting
              when helmet.live && t?.alcoholAlert == true =>
            (
              KitTone.warning,
              NovaGlyph.droplets,
              'Alcohol detected',
              'The helmet\'s breath reading is above its threshold · $updated',
            ),
          GuardianHelmetPhase.reporting when helmet.live => (
            KitTone.safe,
            NovaGlyph.shieldCheck,
            speed != null && speed >= 3
                ? 'Riding · helmet connected'
                : 'Helmet connected · not moving',
            speed == null
                ? 'No GPS fix · $updated'
                : '${speed.toStringAsFixed(0)} km/h · $updated',
          ),
          GuardianHelmetPhase.reporting => (
            KitTone.warning,
            NovaGlyph.triangleAlert,
            'Helmet offline',
            '${seen == null ? 'No report yet.' : 'Last heard ${kitAgo(seen, now)}.'} '
                'It\'s usually off between rides.',
          ),
        };

    return KitStatusBand(
      tone: tone,
      glyph: glyph,
      title: title,
      subtitle: subtitle,
    );
  }
}

/// Crashes, alcohol warnings and SOS alerts in the last seven days.
class _SafetyThisWeek extends StatelessWidget {
  const _SafetyThisWeek({required this.alerts, required this.now});

  final List<RiderAlert> alerts;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final since = now.subtract(const Duration(days: 7));
    final week = alerts
        .where((a) => a.timestamp != null && a.timestamp!.isAfter(since))
        .toList();

    Widget pill(String type, KitTone tone) {
      final hits = week.where((a) => a.type == type).toList();
      if (hits.isEmpty) return const KitStatusPill(label: 'None', tone: KitTone.safe);
      // Newest first, as the provider returns them.
      final latest = hits.first.timestamp!;
      return KitStatusPill(
        label: '${hits.length} · ${kitShortDate(latest)}',
        tone: tone,
      );
    }

    final rows = [
      ('Crashes', pill('crash', KitTone.critical)),
      ('Alcohol warnings', pill('alcoholWarning', KitTone.warning)),
      ('SOS', pill('sos', KitTone.critical)),
    ];

    return KitCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            header: true,
            child: const Text('Safety this week', style: KitText.titleM),
          ),
          for (var i = 0; i < rows.length; i++) ...[
            const SizedBox(height: 10),
            if (i > 0) ...[const KitDivider(), const SizedBox(height: 10)],
            MergeSemantics(
              child: Row(
                children: [
                  Expanded(child: Text(rows[i].$1, style: KitText.bodyL)),
                  const SizedBox(width: 12),
                  rows[i].$2,
                ],
              ),
            ),
          ],
          if (alerts.length >= 20) ...[
            const SizedBox(height: 10),
            const Text('From the latest 20 alerts', style: KitText.bodyM),
          ],
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Live location (G1 and G2)
// ---------------------------------------------------------------------------

class _LiveLocation extends StatelessWidget {
  const _LiveLocation({
    required this.helmet,
    required this.now,
    required this.firstName,
    required this.mapHeight,
    required this.pinSize,
    this.onOpenMap,
    this.emergency = false,
  });

  final GuardianHelmetView helmet;
  final DateTime now;
  final String firstName;
  final double mapHeight;
  final double pinSize;
  final VoidCallback? onOpenMap;
  final bool emergency;

  @override
  Widget build(BuildContext context) {
    final t = helmet.telemetry;
    final has = helmet.hasPosition;
    final taken = t?.positionAt;
    final link = mapLinkFor(t);
    final current = helmet.live && taken != null && t!.hasCurrentFix(now);

    final String title;
    final String detail;
    if (!has) {
      title = 'No location yet';
      detail = 'The helmet needs a GPS fix. Its antenna has to see the sky.';
    } else {
      title = '${formatLatitude(t!.lat!)}, ${formatLongitude(t.lng!)}';
      final ago = taken == null ? null : kitAgo(taken, now);
      detail = emergency
          ? 'Helmet’s last position${ago == null ? '' : ' · $ago'}'
          : ago == null
          ? 'Fix time unknown'
          : current
          ? 'Fixed $ago'
          : 'Last known · $ago';
    }

    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: NovaColors.card,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: NovaColors.cardBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          KitMapPreview(
            height: mapHeight,
            lat: t?.lat,
            lng: t?.lng,
            pinSize: pinSize,
            pinColor: current || emergency ? NovaColors.cyan : NovaColors.offline,
            semanticLabel: has
                ? '$firstName\'s position on a map'
                : 'Map with no position yet',
            onTap: onOpenMap,
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 4, 12),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: KitText.titleM,
                      ),
                      const SizedBox(height: 2),
                      Text(detail, style: KitText.bodyM),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                KitIconButton(
                  glyph: NovaGlyph.externalLink,
                  tooltip: 'Open in Google Maps',
                  color: NovaColors.cyan,
                  onPressed: link == null
                      ? null
                      : () => openExternal(
                          context,
                          Uri.parse(link),
                          failure: 'Couldn\'t open a maps app.',
                        ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// G2 · Crash or SOS takeover
// ---------------------------------------------------------------------------

class _EmergencyTakeover extends ConsumerWidget {
  const _EmergencyTakeover({required this.alert});

  final RiderAlert alert;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final account = ref.watch(followedRiderAccountProvider).value;
    final now = ref.watch(helmetClockProvider).value ?? DateTime.now();
    final helmet = GuardianHelmetView.from(ref.watch(helmetTelemetryProvider), now);
    final firstName = account?.firstName ?? 'Your rider';
    final phone = account?.phoneNumber;

    final isCrash = alert.type == 'crash';
    final pending = alert.status == RiderAlertStatus.pending;
    final at = alert.timestamp;
    final time = at == null ? null : kitClock(at);

    final String title = isCrash
        ? '$firstName may have crashed'
        : '$firstName sent an SOS';
    final String subtitle = isCrash
        ? pending
              ? 'Crash detected${time == null ? '' : ' $time'} · '
                    '$firstName can still say they\'re OK'
              : 'Crash detected${time == null ? '' : ' $time'} · not called '
                    'off in ${kCrashCountdown.inSeconds} s'
        : 'SOS sent${time == null ? '' : ' $time'}';

    // A crash reaches dispatch when its countdown ends; an SOS at once.
    final dispatchAt = at == null
        ? null
        : isCrash
        ? at.add(kCrashCountdown)
        : at;

    final dispatcherRow = switch (alert.status) {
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
      _ => const KitCheckRow(
        glyph: NovaGlyph.circle,
        color: NovaColors.offline,
        text: 'Dispatcher response',
        pill: KitStatusPill(label: 'Waiting', tone: KitTone.offline),
      ),
    };

    return CustomScrollView(
      slivers: [
        SliverFillRemaining(
          hasScrollBody: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                KitStatusBand(
                  tone: KitTone.critical,
                  glyph: NovaGlyph.alertCircle,
                  title: title,
                  subtitle: subtitle,
                ),
                const SizedBox(height: 16),
                KitCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Semantics(
                        header: true,
                        child: const Text(
                          'What’s happening',
                          style: KitText.titleM,
                        ),
                      ),
                      const SizedBox(height: 14),
                      if (pending)
                        KitCheckRow(
                          glyph: NovaGlyph.loader,
                          color: NovaColors.cyan,
                          text: 'Waiting for $firstName to answer',
                          pill: const KitStatusPill(
                            label: 'Countdown',
                            tone: KitTone.action,
                          ),
                        )
                      else
                        KitCheckRow(
                          glyph: NovaGlyph.checkCircle,
                          color: NovaColors.green,
                          text: 'NovaRide dispatch alerted',
                          time: dispatchAt == null ? null : kitClock(dispatchAt),
                        ),
                      const SizedBox(height: 14),
                      KitCheckRow(
                        glyph: NovaGlyph.checkCircle,
                        color: NovaColors.green,
                        text: 'You were alerted',
                        time: time,
                      ),
                      const SizedBox(height: 14),
                      dispatcherRow,
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                _LiveLocation(
                  helmet: helmet,
                  now: now,
                  firstName: firstName,
                  mapHeight: 150,
                  pinSize: 44,
                  emergency: true,
                  onOpenMap: () => context.go(AppRoutes.guardianMapPath),
                ),
                const SizedBox(height: 16),
                const Spacer(),
                if (phone != null)
                  KitButton(
                    kind: KitButtonKind.primary,
                    icon: NovaGlyph.phone,
                    label: 'Call $firstName',
                    onPressed: () => callNumber(context, phone),
                  )
                else
                  Text(
                    '$firstName hasn\'t added a phone number to NovaRide, so '
                    'there\'s no number to call from here.',
                    style: KitText.bodyM,
                  ),
                const SizedBox(height: 16),
                KitButton(
                  kind: KitButtonKind.emergencyOutline,
                  icon: NovaGlyph.phone,
                  label: 'Call $kSosHotline',
                  onPressed: () => callNumber(context, kSosHotline),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
