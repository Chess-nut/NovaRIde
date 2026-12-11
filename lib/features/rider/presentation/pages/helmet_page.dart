import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import 'package:novaride/core/utils/coordinates.dart';
import 'package:novaride/shared/theme.dart';
import 'package:novaride/shared/widgets/nova_kit.dart';

import '../../domain/entities/helmet_telemetry.dart';
import '../providers/helmet_telemetry_provider.dart';
import '../widgets/nova_bottom_nav_bar.dart';
import '../widgets/rider_helmet_view.dart';
import 'gps_map_page.dart';
import 'helmet_details_page.dart';

/// The Helmet tab (R8 in the v2 redesign). Replaces the old Live
/// Monitoring and Location Tracker screens.
///
/// Four safety checks in words — crash detection, alcohol, GPS and the
/// connection — then where the helmet is, then "Technical details" for
/// the raw readings (g-force, ADC counts, satellites) that used to sit on
/// the rider's main screens. Same reading of the helmet as Home.
class HelmetPage extends ConsumerWidget {
  const HelmetPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final now = ref.watch(helmetClockProvider).value ?? DateTime.now();
    final helmet = RiderHelmetView.from(ref.watch(helmetTelemetryProvider), now);

    return Scaffold(
      backgroundColor: NovaColors.background,
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            KitTopBar(title: 'Helmet', subtitle: _summary(helmet)),
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _SafetyChecks(helmet: helmet),
                    if (helmet.phase == RiderHelmetPhase.error) ...[
                      const SizedBox(height: 12),
                      KitButton(
                        kind: KitButtonKind.secondary,
                        label: 'Retry',
                        onPressed: () => ref.invalidate(helmetTelemetryProvider),
                      ),
                    ],
                    const SizedBox(height: 16),
                    _LocationCard(helmet: helmet),
                    const SizedBox(height: 16),
                    KitCard(
                      onTap: () => Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => const HelmetDetailsPage(),
                        ),
                      ),
                      child: const Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text('Technical details', style: KitText.labelL),
                                SizedBox(height: 2),
                                Text(
                                  'Raw sensor readings for testing and demos',
                                  style: KitText.bodyM,
                                ),
                              ],
                            ),
                          ),
                          SizedBox(width: 12),
                          NovaIcon(
                            NovaGlyph.chevronRight,
                            color: NovaColors.secondaryText,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
      bottomNavigationBar: const NovaBottomNavBar(selectedIndex: 1),
    );
  }

  /// "All checks passing · last report 5 s ago".
  static String _summary(RiderHelmetView helmet) {
    final heard = helmet.lastHeard;
    final report = heard == null ? '' : ' · last report $heard';
    switch (helmet.phase) {
      case RiderHelmetPhase.connecting:
        return 'Connecting…';
      case RiderHelmetPhase.error:
        return helmet.errorMessage ?? 'Can\'t reach helmet data';
      case RiderHelmetPhase.missing:
        return 'No helmet has reported yet';
      case RiderHelmetPhase.reporting when !helmet.live:
        return 'Offline$report';
      case RiderHelmetPhase.reporting:
        final failing = [
          helmet.crashSensor,
          helmet.alcohol,
          helmet.location,
          helmet.link,
        ].where((r) => r.tone != KitTone.safe).length;
        return failing == 0
            ? 'All checks passing$report'
            : '$failing ${failing == 1 ? 'check needs' : 'checks need'} '
                  'attention$report';
    }
  }
}

// ---------------------------------------------------------------------------
// Safety checks
// ---------------------------------------------------------------------------

class _SafetyChecks extends StatelessWidget {
  const _SafetyChecks({required this.helmet});

  final RiderHelmetView helmet;

  @override
  Widget build(BuildContext context) {
    final alcohol = helmet.alcohol;
    final gps = helmet.location;
    final rows = [
      (NovaGlyph.activity, 'Crash detection', helmet.crashSensor, null),
      (
        NovaGlyph.droplets,
        'Alcohol',
        alcohol,
        alcohol.label == 'None detected' ? 'None' : null,
      ),
      (
        NovaGlyph.mapPin,
        'GPS',
        gps,
        gps.label == 'Live fix' ? 'Fixed' : null,
      ),
      (NovaGlyph.satellite, 'Connection', helmet.link, null),
    ];

    return KitCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            header: true,
            child: const Text('Safety checks', style: KitText.titleM),
          ),
          for (var i = 0; i < rows.length; i++) ...[
            const SizedBox(height: 12),
            if (i > 0) ...[const KitDivider(), const SizedBox(height: 12)],
            MergeSemantics(
              child: KitListRow(
                leading: KitIconCircle(
                  glyph: rows[i].$1,
                  color: rows[i].$3.tone.color,
                ),
                title: rows[i].$2,
                subtitle: rows[i].$3.detail.isEmpty ? null : rows[i].$3.detail,
                trailing: KitStatusPill(
                  label: rows[i].$4 ?? rows[i].$3.label,
                  tone: rows[i].$3.tone,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Location
// ---------------------------------------------------------------------------

class _LocationCard extends StatelessWidget {
  const _LocationCard({required this.helmet});

  final RiderHelmetView helmet;

  @override
  Widget build(BuildContext context) {
    final t = helmet.telemetry;
    final now = helmet.now ?? DateTime.now();
    final taken = t?.positionAt;
    final has = helmet.hasPosition;
    final link = _mapLink(t);

    final String title;
    final String detail;
    if (!has) {
      title = 'No location yet';
      detail = 'The helmet needs a GPS fix. Its antenna has to see the sky.';
    } else {
      title = '${formatLatitude(t!.lat!)}, ${formatLongitude(t.lng!)}';
      final when = taken == null
          ? 'Fix time unknown'
          : helmet.hasCurrentFix
          ? 'Fixed ${kitAgo(taken, now)}'
          : 'Last known · ${kitAgo(taken, now)}';
      final sats = t.satellites;
      detail = sats == null || !helmet.live ? when : '$when · $sats satellites';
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
            height: 112,
            lat: t?.lat,
            lng: t?.lng,
            pinColor: helmet.hasCurrentFix ? NovaColors.cyan : NovaColors.offline,
            semanticLabel: has
                ? 'Your helmet\'s position on a map. Opens the full map.'
                : 'Map with no position yet. Opens the full map.',
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute<void>(builder: (_) => const GpsMapPage()),
            ),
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
                      : () => _openMap(context, Uri.parse(link)),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  static String? _mapLink(HelmetTelemetry? t) {
    if (t == null) return null;
    final url = t.mapsUrl;
    if (url != null && url.startsWith('https://')) return url;
    final lat = t.lat, lng = t.lng;
    if (lat == null || lng == null) return null;
    return 'https://maps.google.com/?q=$lat,$lng';
  }

  static Future<void> _openMap(BuildContext context, Uri url) async {
    var opened = false;
    try {
      opened = await launchUrl(url, mode: LaunchMode.externalApplication);
    } catch (_) {
      opened = false;
    }
    if (!opened && context.mounted) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(content: Text('Couldn\'t open a maps app.')),
        );
    }
  }
}
