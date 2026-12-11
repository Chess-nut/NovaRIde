import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:novaride/shared/theme.dart';
import 'package:novaride/shared/widgets/nova_kit.dart';

import '../../domain/entities/rider_alert.dart';
import '../providers/rider_alerts_provider.dart';
import '../widgets/nova_bottom_nav_bar.dart';

/// The History tab (R9 in the v2 redesign): the rider's real alerts from
/// `alerts/`, this month's counts, a filter, and the list grouped by day.
///
/// Replaces the old Alerts and Analytics tabs. Each row says what
/// happened, when, and where it stands in words: "you tapped I'm OK",
/// "seen by dispatch". Alcohol is amber, so red only ever means a crash or
/// an SOS.
class HistoryPage extends ConsumerStatefulWidget {
  const HistoryPage({super.key});

  @override
  ConsumerState<HistoryPage> createState() => _HistoryPageState();
}

enum _Filter {
  all('All', null),
  crash('Crash', 'crash'),
  sos('SOS', 'sos'),
  alcohol('Alcohol', 'alcoholWarning');

  const _Filter(this.label, this.type);

  final String label;
  final String? type;
}

class _HistoryPageState extends ConsumerState<HistoryPage> {
  _Filter _filter = _Filter.all;

  @override
  Widget build(BuildContext context) {
    final linked = ref.watch(linkedRiderProvider);
    final alertsAsync = ref.watch(riderAlertsProvider);
    final alerts = alertsAsync.value ?? const <RiderAlert>[];
    final now = DateTime.now();
    final shown = _filter.type == null
        ? alerts
        : alerts.where((a) => a.type == _filter.type).toList();

    final List<Widget> body;
    if (linked.hasValue && linked.value == null) {
      body = [
        const _Notice(
          tone: KitTone.offline,
          glyph: NovaGlyph.shield,
          title: 'Not linked to dispatch yet',
          text: 'Your account isn\'t linked to a NovaRide rider profile, so '
              'there are no alerts to show. Ask operations to link it.',
        ),
      ];
    } else if (linked.hasError || alertsAsync.hasError) {
      body = [
        _Notice(
          tone: KitTone.warning,
          glyph: NovaGlyph.triangleAlert,
          title: 'Couldn\'t load your alerts',
          text: 'Check your connection and try again.',
          onRetry: () {
            ref.invalidate(linkedRiderProvider);
            ref.invalidate(riderAlertsProvider);
          },
        ),
      ];
    } else if (!alertsAsync.hasValue || linked.isLoading) {
      body = const [
        Padding(
          padding: EdgeInsets.symmetric(vertical: 48),
          child: Center(child: CircularProgressIndicator()),
        ),
      ];
    } else {
      body = [
        _ThisMonth(alerts: alerts, now: now),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final f in _Filter.values)
              KitChip(
                label: f.label,
                selected: f == _filter,
                onTap: () => setState(() => _filter = f),
              ),
          ],
        ),
        const SizedBox(height: 12),
        if (shown.isEmpty)
          _Notice(
            tone: KitTone.safe,
            glyph: NovaGlyph.shieldCheck,
            title: alerts.isEmpty ? 'No alerts yet' : 'Nothing here',
            text: alerts.isEmpty
                ? 'Crashes, SOS alerts and alcohol warnings will show here.'
                : 'No ${_filter.label.toLowerCase()} alerts in your recent '
                      'history.',
          )
        else
          ..._grouped(shown, now),
      ];
    }

    return Scaffold(
      backgroundColor: NovaColors.background,
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            const KitTopBar(
              title: 'History',
              subtitle: 'Alerts from your helmet and the app',
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                children: body,
              ),
            ),
          ],
        ),
      ),
      bottomNavigationBar: const NovaBottomNavBar(selectedIndex: 2),
    );
  }

  /// "Today", "Yesterday", "Dec 2" — each with its card of alerts.
  List<Widget> _grouped(List<RiderAlert> alerts, DateTime now) {
    final groups = <String, List<RiderAlert>>{};
    for (final a in alerts) {
      groups.putIfAbsent(_dayLabel(a.timestamp, now), () => []).add(a);
    }
    return [
      for (final MapEntry(key: label, value: items) in groups.entries) ...[
        Semantics(
          header: true,
          child: Text(
            label,
            style: KitText.labelM.copyWith(color: NovaColors.secondaryText),
          ),
        ),
        const SizedBox(height: 12),
        KitCard(
          padding: const EdgeInsets.all(12),
          child: Column(
            children: [
              for (var i = 0; i < items.length; i++) ...[
                if (i > 0) ...[
                  const SizedBox(height: 4),
                  const KitDivider(),
                  const SizedBox(height: 4),
                ],
                HistoryAlertRow(alert: items[i]),
              ],
            ],
          ),
        ),
        const SizedBox(height: 12),
      ],
    ];
  }

  static String _dayLabel(DateTime? at, DateTime now) {
    if (at == null) return 'Just now';
    final t = at.toLocal();
    final days = DateTime(now.year, now.month, now.day)
        .difference(DateTime(t.year, t.month, t.day))
        .inDays;
    if (days <= 0) return 'Today';
    if (days == 1) return 'Yesterday';
    return kitShortDate(t);
  }
}

/// Counts of this calendar month's crash, SOS and alcohol alerts.
class _ThisMonth extends StatelessWidget {
  const _ThisMonth({required this.alerts, required this.now});

  final List<RiderAlert> alerts;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    int count(String type) => alerts.where((a) {
      final t = a.timestamp?.toLocal();
      return a.type == type &&
          t != null &&
          t.year == now.year &&
          t.month == now.month;
    }).length;

    final cells = [
      (count('crash'), 'Crash alert'),
      (count('sos'), 'SOS alert'),
      (count('alcoholWarning'), 'Alcohol alert'),
    ];

    return KitCard(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final (n, label) in cells)
            Expanded(
              child: Semantics(
                label: '$n ${label.toLowerCase()}${n == 1 ? '' : 's'} this month',
                excludeSemantics: true,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('$n', style: KitText.headlineL),
                    Text(
                      n == 1 ? label : '${label}s',
                      style: KitText.bodyM,
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// One alert: what happened, when and what came of it, and its status.
class HistoryAlertRow extends StatelessWidget {
  const HistoryAlertRow({super.key, required this.alert});

  final RiderAlert alert;

  @override
  Widget build(BuildContext context) {
    final (NovaGlyph glyph, KitTone tone, String title) = switch (alert.type) {
      'crash' => (NovaGlyph.triangleAlert, KitTone.critical, 'Crash detected'),
      'sos' => (NovaGlyph.alertCircle, KitTone.critical, 'SOS sent'),
      'alcoholWarning' => (
        NovaGlyph.droplets,
        KitTone.warning,
        'Alcohol detected',
      ),
      'lowBattery' => (NovaGlyph.gauge, KitTone.warning, 'Low battery'),
      _ => (NovaGlyph.bell, KitTone.offline, 'Alert'),
    };
    final (String pill, KitTone pillTone, String outcome) = historyStatus(alert);
    final at = alert.timestamp;
    final when = at == null ? 'Time not recorded yet' : kitClock(at);

    return MergeSemantics(
      child: KitListRow(
        verticalPadding: 6,
        leading: KitIconCircle(glyph: glyph, color: tone.color),
        title: title,
        subtitle: outcome.isEmpty ? when : '$when · $outcome',
        trailing: KitStatusPill(label: pill, tone: pillTone),
      ),
    );
  }
}

/// The pill and the words for where an alert stands.
(String, KitTone, String) historyStatus(RiderAlert alert) {
  final warning = alert.type == 'alcoholWarning' || alert.type == 'lowBattery';
  return switch (alert.status) {
    RiderAlertStatus.pending => (
      'Countdown',
      KitTone.critical,
      'waiting for I\'m OK',
    ),
    RiderAlertStatus.open when warning => (
      'Warning',
      KitTone.warning,
      'sent to dispatch',
    ),
    RiderAlertStatus.open => ('Open', KitTone.critical, 'waiting for dispatch'),
    RiderAlertStatus.acknowledged => (
      'Seen',
      KitTone.action,
      'seen by dispatch',
    ),
    RiderAlertStatus.dispatched => (
      'Help sent',
      KitTone.action,
      'dispatch sent help',
    ),
    RiderAlertStatus.resolved => ('Resolved', KitTone.safe, ''),
    RiderAlertStatus.cancelled => (
      'Cancelled',
      KitTone.offline,
      'you tapped I\'m OK',
    ),
    RiderAlertStatus.unknown => ('Unknown', KitTone.offline, ''),
  };
}

class _Notice extends StatelessWidget {
  const _Notice({
    required this.tone,
    required this.glyph,
    required this.title,
    required this.text,
    this.onRetry,
  });

  final KitTone tone;
  final NovaGlyph glyph;
  final String title;
  final String text;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    return KitCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          KitListRow(
            leading: KitIconCircle(glyph: glyph, color: tone.color),
            title: title,
            subtitle: text,
          ),
          if (onRetry != null) ...[
            const SizedBox(height: 12),
            KitButton(
              kind: KitButtonKind.secondary,
              label: 'Retry',
              onPressed: onRetry,
            ),
          ],
        ],
      ),
    );
  }
}
