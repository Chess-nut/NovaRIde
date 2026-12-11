import 'package:flutter/material.dart';
import 'package:novaride/shared/models/models.dart';
import 'package:novaride/shared/theme.dart';

/// "Helmet" / "Rider app SOS" / "Opened by operator" — who put the alert on
/// the board. Shown on every alert row, because an SOS the rider pressed
/// and a crash the helmet sensed call for different first questions: one
/// rider is conscious enough to press a button, the other may not be.
class AlertSourceTag extends StatelessWidget {
  final AlertSource source;

  const AlertSourceTag(this.source, {super.key});

  static Color colorFor(AlertSource source) => switch (source) {
    AlertSource.helmet => NovaColors.cyan,
    AlertSource.riderApp => NovaColors.purple,
    AlertSource.console => NovaColors.green,
    AlertSource.unknown => NovaColors.secondaryText,
  };

  static IconData iconFor(AlertSource source) => switch (source) {
    AlertSource.helmet => Icons.sports_motorsports_outlined,
    AlertSource.riderApp => Icons.phone_android,
    AlertSource.console => Icons.headset_mic_outlined,
    AlertSource.unknown => Icons.help_outline,
  };

  @override
  Widget build(BuildContext context) {
    final color = colorFor(source);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(5),
        border: Border.all(color: color.withValues(alpha: 0.4)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(iconFor(source), size: 11, color: color),
          const SizedBox(width: 4),
          Text(
            source.label,
            style: TextStyle(
              color: color,
              fontSize: 10,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}

/// "Helmet position from 3 min before the SOS", amber with a warning icon
/// once the position is over [kStalePositionAfter] old. Renders nothing
/// for an alert that did not say when its position was taken.
class AlertPositionAge extends StatelessWidget {
  final AlertEvent alert;
  final double fontSize;

  const AlertPositionAge(this.alert, {super.key, this.fontSize = 11});

  @override
  Widget build(BuildContext context) {
    final label = alert.positionAgeLabel;
    if (label == null) return const SizedBox.shrink();
    final stale = alert.positionIsStale;
    final color = stale ? NovaColors.amber : NovaColors.secondaryText;
    return Tooltip(
      message: stale
          ? 'Older than ${kStalePositionAfter.inMinutes} min: the rider may '
                'be far from this point.'
          : 'The rider app sent the helmet\'s last fix with the SOS.',
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            stale ? Icons.warning_amber_rounded : Icons.history,
            size: fontSize + 2,
            color: color,
          ),
          const SizedBox(width: 4),
          Flexible(
            child: Text(
              label,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: color,
                fontSize: fontSize,
                fontWeight: stale ? FontWeight.w700 : FontWeight.w400,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
