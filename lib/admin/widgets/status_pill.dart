import 'dart:async';

import 'package:flutter/material.dart';
import 'package:novaride/shared/models/models.dart';
import 'package:novaride/shared/theme.dart';

/// Small rounded chip used for rider status and alert status.
class StatusPill extends StatelessWidget {
  final String label;
  final Color color;

  const StatusPill({super.key, required this.label, required this.color});

  /// Pill for a rider's live status.
  factory StatusPill.rider(RiderStatus status) {
    return StatusPill(label: status.label, color: colorForRider(status));
  }

  /// Pill for where an alert sits in the dispatch workflow.
  factory StatusPill.alert(AlertStatus status) {
    return StatusPill(label: status.label, color: colorForAlert(status));
  }

  static Color colorForRider(RiderStatus status) => switch (status) {
    RiderStatus.riding => NovaColors.green,
    RiderStatus.idle => NovaColors.cyan,
    RiderStatus.offline => NovaColors.secondaryText,
    RiderStatus.emergency => NovaColors.red,
  };

  static Color colorForAlert(AlertStatus status) => switch (status) {
    AlertStatus.pending => NovaColors.amber,
    AlertStatus.open => NovaColors.red,
    AlertStatus.acknowledged => NovaColors.cyan,
    AlertStatus.dispatched => NovaColors.pink,
    AlertStatus.resolved => NovaColors.green,
    AlertStatus.cancelled => NovaColors.secondaryText,
  };

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.15),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: color.withValues(alpha: 0.4)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.circle, size: 7, color: color),
          const SizedBox(width: 6),
          // Flexible so a narrow table column shrinks the pill instead of
          // overflowing it.
          Flexible(
            child: Text(
              label,
              overflow: TextOverflow.ellipsis,
              softWrap: false,
              style: TextStyle(
                color: color,
                fontSize: 11,
                fontWeight: FontWeight.w600,
                letterSpacing: 0.3,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// [StatusPill.alert] for one alert, except that a crash still inside its
/// false-positive countdown reads "Pending — rider can cancel (12 s)" and
/// counts down live. Never "Open": until [kCrashCountdown] runs out the
/// rider may still call it off. When it runs out the controller re-labels
/// the alert open (`FleetController._applyCountdown`), so this pill only
/// has to tick.
class AlertStatusPill extends StatefulWidget {
  final AlertEvent alert;

  const AlertStatusPill(this.alert, {super.key});

  /// Whole seconds left on [alert]'s countdown at [now], never negative.
  static int secondsLeft(AlertEvent alert, DateTime now) {
    final left = alert.timestamp.add(kCrashCountdown).difference(now);
    if (left.isNegative) return 0;
    // Round up: "1 s" until the last moment, never "0 s" while cancellable.
    return (left.inMilliseconds / 1000).ceil();
  }

  static String pendingLabel(int seconds) =>
      'Pending — rider can cancel ($seconds s)';

  @override
  State<AlertStatusPill> createState() => _AlertStatusPillState();
}

class _AlertStatusPillState extends State<AlertStatusPill> {
  Timer? _ticker;

  @override
  void initState() {
    super.initState();
    _syncTicker();
  }

  @override
  void didUpdateWidget(AlertStatusPill oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncTicker();
  }

  void _syncTicker() {
    final pending = widget.alert.status == AlertStatus.pending;
    if (pending && _ticker == null) {
      _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
        if (mounted) setState(() {});
      });
    } else if (!pending) {
      _ticker?.cancel();
      _ticker = null;
    }
  }

  @override
  void dispose() {
    _ticker?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final alert = widget.alert;
    if (alert.status != AlertStatus.pending) {
      return StatusPill.alert(alert.status);
    }
    return StatusPill(
      label: AlertStatusPill.pendingLabel(
        AlertStatusPill.secondsLeft(alert, DateTime.now()),
      ),
      color: StatusPill.colorForAlert(AlertStatus.pending),
    );
  }
}
