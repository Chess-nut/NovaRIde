import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:novaride/shared/theme.dart';
import 'package:novaride/shared/widgets/nova_kit.dart';

import '../../../guardian/domain/entities/guardian_link.dart';
import '../providers/emergency_contacts_provider.dart';
import '../providers/helmet_telemetry_provider.dart';
import '../providers/rider_alerts_provider.dart';
import '../widgets/nova_bottom_nav_bar.dart';
import '../widgets/rider_helmet_view.dart';
import '../widgets/sos_countdown.dart';
import 'notification_feed_page.dart';
import 'profile/emergency_contacts_page.dart';

/// The rider's Home, read in a glance from a handlebar mount (R1 and R2 in
/// the v2 redesign):
///
/// * one status band that says whether the helmet is connected, offline,
///   or has detected alcohol — tap it for the Helmet tab;
/// * the current speed at 112 px, only while the helmet is live and its
///   fix is current;
/// * the three sensors in plain words;
/// * who an SOS reaches, and the SOS button in thumb reach above the nav
///   bar.
///
/// Battery, hardware and signal tiles stay gone (the helmet sends no
/// battery level and a hard-coded signal), and so does the trip's
/// distance and duration: nothing records a trip.
class HomePage extends ConsumerWidget {
  const HomePage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final now = ref.watch(helmetClockProvider).value ?? DateTime.now();
    final helmet = RiderHelmetView.from(ref.watch(helmetTelemetryProvider), now);

    void openHelmet() => NovaBottomNavBar.switchTab(context, 1);

    return Scaffold(
      backgroundColor: NovaColors.background,
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            const _Header(),
            Expanded(
              child: CustomScrollView(
                slivers: [
                  SliverPadding(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                    sliver: SliverFillRemaining(
                      hasScrollBody: false,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          _HelmetBand(
                            helmet: helmet,
                            onOpen: openHelmet,
                            onRetry: () =>
                                ref.invalidate(helmetTelemetryProvider),
                          ),
                          const SizedBox(height: 16),
                          _SpeedCard(helmet: helmet),
                          const SizedBox(height: 16),
                          _SensorsCard(helmet: helmet),
                          const SizedBox(height: 16),
                          const Spacer(),
                          const _WhoGetsAlerted(),
                          const SizedBox(height: 16),
                          KitSosButton(
                            subtitle: helmet.live
                                ? 'Tap to start a 10-second countdown'
                                : 'Works without the helmet',
                            semanticLabel:
                                'SOS. Alerts NovaRide dispatch and your '
                                'guardians, then calls $kSosHotline, after a '
                                '10 second countdown you can cancel.',
                            onPressed: () => showSosCountdown(context),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
      bottomNavigationBar: const NovaBottomNavBar(selectedIndex: 0),
    );
  }
}

// ---------------------------------------------------------------------------
// Header
// ---------------------------------------------------------------------------

class _Header extends StatelessWidget {
  const _Header();

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 4, 8, 4),
      child: Row(
        children: [
          Expanded(
            child: Semantics(
              header: true,
              child: const Text('NovaRide', style: KitText.headlineM),
            ),
          ),
          KitIconButton(
            glyph: NovaGlyph.bell,
            tooltip: 'Notifications',
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => const NotificationFeedPage(),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Helmet status
// ---------------------------------------------------------------------------

/// The one band that says the most important true thing about the helmet.
class _HelmetBand extends StatelessWidget {
  const _HelmetBand({
    required this.helmet,
    required this.onOpen,
    required this.onRetry,
  });

  final RiderHelmetView helmet;
  final VoidCallback onOpen;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final heard = helmet.lastHeard;
    final (KitTone tone, NovaGlyph glyph, String title, String subtitle) =
        switch (helmet.phase) {
          RiderHelmetPhase.connecting => (
            KitTone.offline,
            NovaGlyph.loader,
            'Connecting…',
            'Looking for your helmet\'s latest report.',
          ),
          RiderHelmetPhase.error => (
            KitTone.warning,
            NovaGlyph.triangleAlert,
            'Can\'t reach helmet data',
            '${helmet.errorMessage ?? 'Check your connection.'} Tap to retry.',
          ),
          RiderHelmetPhase.missing => (
            KitTone.offline,
            NovaGlyph.triangleAlert,
            'No helmet yet',
            'No helmet has reported yet. Turn it on and check its Wi‑Fi.',
          ),
          RiderHelmetPhase.reporting when helmet.alcoholAlert => (
            KitTone.warning,
            NovaGlyph.droplets,
            'Alcohol detected',
            'Please don\'t ride. The helmet\'s breath reading is above its '
                'threshold.',
          ),
          RiderHelmetPhase.reporting when helmet.live => (
            KitTone.safe,
            NovaGlyph.shieldCheck,
            'Helmet connected',
            helmet.telemetry?.accelerometerReady == false
                ? 'Crash sensor isn\'t ready · ${heard ?? 'just now'}'
                : 'Crash detection is on · ${heard ?? 'just now'}',
          ),
          RiderHelmetPhase.reporting => (
            KitTone.warning,
            NovaGlyph.triangleAlert,
            'Helmet offline',
            '${heard == null ? 'No report time.' : 'Last heard $heard.'} '
                'Crash alerts can\'t reach dispatch until it reconnects.',
          ),
        };

    final error = helmet.phase == RiderHelmetPhase.error;
    return KitStatusBand(
      tone: tone,
      glyph: glyph,
      title: title,
      subtitle: subtitle,
      onTap: error ? onRetry : onOpen,
      semanticHint: error ? 'Retries' : 'Opens Helmet',
    );
  }
}

// ---------------------------------------------------------------------------
// Current speed
// ---------------------------------------------------------------------------

/// Where "Current trip" was. 112 px so it reads from a handlebar mount.
class _SpeedCard extends StatelessWidget {
  const _SpeedCard({required this.helmet});

  final RiderHelmetView helmet;

  @override
  Widget build(BuildContext context) {
    final speed = helmet.currentSpeedKmph;
    final (String? placeholder, String note) = !helmet.live
        ? ('Not live', 'Speed shows while the helmet is live')
        : speed == null
        ? ('No GPS fix', 'The helmet needs a clear view of the sky')
        : (null, 'From the helmet\'s GPS');

    return KitCard(
      padding: const EdgeInsets.all(20),
      child: Semantics(
        liveRegion: true,
        label: speed == null
            ? 'Current speed: $placeholder. $note'
            : 'Current speed ${speed.toStringAsFixed(0)} kilometres per hour',
        excludeSemantics: true,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Current speed',
              style: KitText.labelM.copyWith(color: NovaColors.secondaryText),
            ),
            if (speed == null)
              Text(
                placeholder!,
                style: KitText.headlineL.copyWith(
                  color: NovaColors.secondaryText,
                ),
              )
            else
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.baseline,
                  textBaseline: TextBaseline.alphabetic,
                  children: [
                    Text(
                      speed.toStringAsFixed(0),
                      style: KitText.displaySpeed,
                    ),
                    const SizedBox(width: 8),
                    Text(
                      'km/h',
                      style: KitText.headlineM.copyWith(
                        color: NovaColors.secondaryText,
                      ),
                    ),
                  ],
                ),
              ),
            Text(note, style: KitText.bodyM),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Sensors
// ---------------------------------------------------------------------------

/// Crash sensor, alcohol and location, in plain words.
class _SensorsCard extends StatelessWidget {
  const _SensorsCard({required this.helmet});

  final RiderHelmetView helmet;

  @override
  Widget build(BuildContext context) {
    return KitCard(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: _Sensor(
              glyph: NovaGlyph.activity,
              name: 'Crash sensor',
              reading: helmet.crashSensor,
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: _Sensor(
              glyph: NovaGlyph.droplets,
              name: 'Alcohol',
              reading: helmet.alcohol,
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: _Sensor(
              glyph: NovaGlyph.mapPin,
              name: 'Location',
              reading: helmet.location,
            ),
          ),
        ],
      ),
    );
  }
}

class _Sensor extends StatelessWidget {
  const _Sensor({
    required this.glyph,
    required this.name,
    required this.reading,
  });

  final NovaGlyph glyph;
  final String name;
  final KitReading reading;

  @override
  Widget build(BuildContext context) {
    final color = reading.tone.color;
    return MergeSemantics(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          NovaIcon(glyph, size: 22, color: color),
          const SizedBox(height: 6),
          Text(name, style: KitText.labelM),
          const SizedBox(height: 6),
          Text(reading.label, style: KitText.bodyM.copyWith(color: color)),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Who gets alerted
// ---------------------------------------------------------------------------

/// "SOS alerts dispatch, Maria and Rosa, then calls 122" — from the
/// rider's real guardians. Opens Emergency contacts.
class _WhoGetsAlerted extends ConsumerWidget {
  const _WhoGetsAlerted();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final guardians = ref.watch(riderGuardiansProvider).value ??
        const <GuardianLink>[];
    final linked = ref.watch(linkedRiderProvider);
    final names = [
      for (final g in guardians)
        if (kitFirstName(g.guardianName).isNotEmpty)
          kitFirstName(g.guardianName),
    ];

    final String text;
    if (linked.hasValue && linked.value == null) {
      // No roster link: an SOS has no one at NovaRide to reach.
      text = 'Your account isn\'t linked to dispatch yet. SOS calls '
          '$kSosHotline.';
    } else if (names.isEmpty) {
      text = 'SOS alerts dispatch, then calls $kSosHotline. Add a guardian.';
    } else if (names.length == 1) {
      text = 'SOS alerts dispatch and ${names.first}, then calls '
          '$kSosHotline';
    } else {
      final shown = names.length > 3
          ? [...names.take(2), '${names.length - 2} more']
          : names;
      text = 'SOS alerts dispatch, ${kitJoin(shown)}, then calls '
          '$kSosHotline';
    }

    return Semantics(
      button: true,
      hint: 'Opens Emergency contacts',
      child: KitCard(
        radius: 16,
        padding: const EdgeInsets.fromLTRB(16, 12, 12, 12),
        onTap: () => Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => const EmergencyContactsPage(),
          ),
        ),
        child: Row(
          children: [
            const NovaIcon(NovaGlyph.user, color: NovaColors.secondaryText),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                text,
                style: KitText.bodyM.copyWith(color: NovaColors.primaryText),
              ),
            ),
            const SizedBox(width: 12),
            const NovaIcon(
              NovaGlyph.chevronRight,
              color: NovaColors.secondaryText,
            ),
          ],
        ),
      ),
    );
  }
}
