import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:novaride/core/utils/coordinates.dart';
import 'package:novaride/shared/theme.dart';
import 'package:novaride/shared/widgets/nova_kit.dart';

import '../../domain/entities/helmet_telemetry.dart';
import '../providers/helmet_telemetry_provider.dart';

/// "Technical details" from the Helmet tab: every raw field the helmet
/// writes, for testing and the capstone demo.
///
/// These are what the v2 redesign moved off the rider's main screens —
/// g-force, ADC counts, satellites. A field the helmet did not send shows
/// as a dash, never as zero.
class HelmetDetailsPage extends ConsumerWidget {
  const HelmetDetailsPage({super.key});

  static const _dash = '—';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final now = ref.watch(helmetClockProvider).value ?? DateTime.now();
    final async = ref.watch(helmetTelemetryProvider);
    final t = async.value;
    final deviceId = ref.watch(helmetDeviceIdProvider);

    String n(num? v, [int digits = 2, String unit = '']) =>
        v == null ? _dash : '${v.toStringAsFixed(digits)}$unit';
    String b(bool? v, String yes, String no) =>
        v == null ? _dash : (v ? yes : no);
    String s(String? v) => v == null || v.isEmpty ? _dash : v;

    final sections = <(String, List<(String, String)>)>[
      (
        'Helmet',
        [
          ('Device', t?.deviceId ?? deviceId),
          (
            'Last report',
            t?.lastSeen == null ? _dash : kitAgo(t!.lastSeen!, now),
          ),
          ('Says online', b(t?.online, 'Yes', 'No')),
          ('Network', s(t?.ip)),
          ('Cellular data', b(t?.cellularDataReady, 'Ready', 'Not ready')),
        ],
      ),
      (
        'Crash sensors',
        [
          ('Accelerometer', b(t?.accelerometerReady, 'Ready', 'Not ready')),
          ('Acceleration', n(t?.accelMagnitudeG, 3, ' g')),
          ('X · Y · Z', _xyz(t)),
          ('Impact switch (SW-420)', b(t?.sw420Active, 'Triggered', 'Quiet')),
          ('Tilt', n(t?.tiltDegrees, 1, '°')),
          ('Orientation', s(t?.orientation)),
          ('Safety event', s(t?.safetyEvent)),
        ],
      ),
      (
        'Alcohol sensor (MQ-3)',
        [
          ('Raw ADC count', t?.mq3Raw?.toString() ?? _dash),
          ('Voltage', n(t?.mq3Voltage, 3, ' V')),
          ('Relative index', n(t?.alcoholRelativeIndex, 0)),
          ('Over threshold', b(t?.alcoholAlert, 'Yes', 'No')),
        ],
      ),
      (
        'GPS',
        [
          ('Latitude', t?.lat == null ? _dash : formatLatitude(t!.lat!)),
          ('Longitude', t?.lng == null ? _dash : formatLongitude(t!.lng!)),
          ('Speed', n(t?.speedKmph, 1, ' km/h')),
          ('Altitude', n(t?.altitudeM, 1, ' m')),
          ('Satellites', t?.satellites?.toString() ?? _dash),
          ('Fix age when sent', t?.gpsAgeMs == null ? _dash : '${t!.gpsAgeMs} ms'),
          ('Valid NMEA sentences', t?.gpsValidSentences?.toString() ?? _dash),
          ('NMEA characters', t?.gpsNmeaChars?.toString() ?? _dash),
        ],
      ),
    ];

    return Scaffold(
      backgroundColor: NovaColors.background,
      body: SafeArea(
        child: Column(
          children: [
            KitTopBar(
              title: 'Technical details',
              subtitle: async.hasError
                  ? 'Can\'t reach helmet data'
                  : 'Raw readings from $deviceId',
              showBack: true,
            ),
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final (title, rows) in sections) ...[
                    KitSectionHeader(title),
                    const SizedBox(height: 12),
                    KitCard(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 4,
                      ),
                      child: Column(
                        children: [
                          for (var i = 0; i < rows.length; i++) ...[
                            if (i > 0) const KitDivider(),
                            _Row(label: rows[i].$1, value: rows[i].$2),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),
                  ],
                ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  static String _xyz(HelmetTelemetry? t) {
    final x = t?.accelXG, y = t?.accelYG, z = t?.accelZG;
    if (x == null && y == null && z == null) return _dash;
    String f(double? v) => v == null ? _dash : v.toStringAsFixed(2);
    return '${f(x)} · ${f(y)} · ${f(z)} g';
  }
}

class _Row extends StatelessWidget {
  const _Row({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return MergeSemantics(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: Text(label, style: KitText.bodyM)),
            const SizedBox(width: 12),
            Flexible(
              child: Text(
                value,
                textAlign: TextAlign.right,
                style: KitText.labelM,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
