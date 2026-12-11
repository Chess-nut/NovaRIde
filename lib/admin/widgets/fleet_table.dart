import 'package:flutter/material.dart';
import 'package:novaride/admin/widgets/status_pill.dart';
import 'package:novaride/shared/models/models.dart';
import 'package:novaride/shared/theme.dart';

/// Live fleet telemetry table.
///
/// Emergency rows are tinted red with a NovaColors.red border, and alcohol
/// the helmet has detected is shown in amber.
///
/// Telemetry is passed in rather than read from the mock statics, so the
/// table shows the same live values as the map beside it.
class FleetTable extends StatelessWidget {
  final List<Rider> riders;
  final List<HelmetTelemetry> telemetry;

  /// Helmets reporting with no rider assigned, listed after the riders.
  final List<HelmetTelemetry> unassigned;

  /// Shared with the map through the controller — clicking a row and clicking
  /// a dot are the same action.
  final String? selectedRiderId;

  /// The status each row shows. Rider Monitoring passes the controller's
  /// effective status (from the helmet); without it, the stored one.
  final RiderStatus Function(Rider rider)? statusOf;
  final ValueChanged<String>? onSelect;

  const FleetTable({
    super.key,
    required this.riders,
    required this.telemetry,
    this.unassigned = const [],
    this.selectedRiderId,
    this.onSelect,
    this.statusOf,
  });

  static const _columns = <_Col>[
    _Col('RIDER', 3),
    _Col('HELMET ID', 2),
    _Col('SPEED', 2),
    _Col('ALCOHOL', 2),
    _Col('BATTERY', 2),
    _Col('GPS', 1),
    _Col('STATUS', 3),
  ];

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildHeader(),
        const Divider(height: 1, color: NovaColors.cardBorder),
        ...riders.map(_buildRow),
        ...unassigned.map(_buildUnassignedRow),
      ],
    );
  }

  Widget _buildHeader() {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      child: Row(
        children: [
          for (final col in _columns)
            Expanded(
              flex: col.flex,
              child: Text(
                col.label,
                style: const TextStyle(
                  color: NovaColors.secondaryText,
                  fontSize: 10,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.8,
                ),
              ),
            ),
        ],
      ),
    );
  }

  HelmetTelemetry? _telemetryFor(String riderId) {
    for (final t in telemetry) {
      if (t.riderId == riderId) return t;
    }
    return null;
  }

  Widget _buildRow(Rider rider) {
    final t = _telemetryFor(rider.id);
    final status = statusOf?.call(rider) ?? rider.status;
    final isEmergency = status == RiderStatus.emergency;
    final selected = rider.id == selectedRiderId;

    // Selection outranks the emergency tint so the operator never loses track
    // of which row they drilled into.
    final Border border;
    if (selected) {
      border = Border.all(color: NovaColors.cyan, width: 1.5);
    } else if (isEmergency) {
      border = Border.all(color: NovaColors.red.withValues(alpha: 0.55));
    } else {
      border = const Border(
        bottom: BorderSide(color: NovaColors.cardBorder, width: 0.5),
      );
    }

    final row = Container(
      margin: const EdgeInsets.only(bottom: 1),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
      decoration: BoxDecoration(
        color: selected
            ? NovaColors.cyan.withValues(alpha: 0.10)
            : isEmergency
            ? NovaColors.red.withValues(alpha: 0.10)
            : Colors.transparent,
        border: border,
        borderRadius: (isEmergency || selected)
            ? BorderRadius.circular(8)
            : null,
      ),
      child: Row(
        children: [
          Expanded(
            flex: _columns[0].flex,
            child: Text(
              rider.fullName,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: isEmergency ? NovaColors.red : NovaColors.primaryText,
                fontSize: 13,
                fontWeight: isEmergency ? FontWeight.w700 : FontWeight.w500,
              ),
            ),
          ),
          Expanded(
            flex: _columns[1].flex,
            child: _cell(rider.helmetId, color: NovaColors.secondaryText),
          ),
          ..._readingCells(t),
          Expanded(
            flex: _columns[6].flex,
            child: Align(
              alignment: Alignment.centerLeft,
              child: StatusPill.rider(status),
            ),
          ),
        ],
      ),
    );

    if (onSelect == null) return row;

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: () => onSelect!(rider.id),
        borderRadius: BorderRadius.circular(8),
        child: row,
      ),
    );
  }

  /// Speed, alcohol, battery and GPS. A reading the helmet did not send is a
  /// dash in grey — never 0 in the normal colour.
  List<Widget> _readingCells(HelmetTelemetry? t) {
    final alcohol = t?.alcoholDetected;
    final battery = t?.batteryPct;
    final gpsFix = t?.gpsFix ?? false;
    return [
      Expanded(
        flex: _columns[2].flex,
        child: _cell(
          t?.speedLabel ?? TelemetryReadout.missing,
          color: t?.speedKmh == null
              ? NovaColors.secondaryText
              : NovaColors.primaryText,
        ),
      ),
      Expanded(
        flex: _columns[3].flex,
        child: _cell(
          t?.alcoholLabel ?? 'Not measured',
          color: switch (alcohol) {
            true => NovaColors.amber,
            false => NovaColors.primaryText,
            null => NovaColors.secondaryText,
          },
          bold: alcohol == true,
        ),
      ),
      Expanded(
        flex: _columns[4].flex,
        child: _cell(
          // No reading at all is a dash; a helmet that reports but sends no
          // battery level (the RTDB firmware) says so.
          t == null
              ? TelemetryReadout.missing
              : battery == null
              ? 'Not reported'
              : t.batteryLabel,
          color: battery == null
              ? NovaColors.secondaryText
              : (t!.batteryLow ? NovaColors.amber : NovaColors.primaryText),
        ),
      ),
      Expanded(
        flex: _columns[5].flex,
        child: Icon(
          gpsFix ? Icons.gps_fixed : Icons.gps_off,
          size: 15,
          color: gpsFix ? NovaColors.green : NovaColors.secondaryText,
        ),
      ),
    ];
  }

  /// A helmet reporting with nobody assigned: its readings, its device id,
  /// and "Unassigned" where a rider's name and status would be.
  Widget _buildUnassignedRow(HelmetTelemetry t) {
    final deviceId = t.deviceId ?? '';
    final selected = deviceId.isNotEmpty && deviceId == selectedRiderId;
    final row = Container(
      margin: const EdgeInsets.only(bottom: 1),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
      decoration: BoxDecoration(
        color: selected
            ? NovaColors.cyan.withValues(alpha: 0.10)
            : Colors.transparent,
        border: selected
            ? Border.all(color: NovaColors.cyan, width: 1.5)
            : const Border(
                bottom: BorderSide(color: NovaColors.cardBorder, width: 0.5),
              ),
        borderRadius: selected ? BorderRadius.circular(8) : null,
      ),
      child: Row(
        children: [
          Expanded(
            flex: _columns[0].flex,
            child: _cell('Unassigned device', color: NovaColors.secondaryText),
          ),
          Expanded(
            flex: _columns[1].flex,
            child: _cell(deviceId, color: NovaColors.secondaryText),
          ),
          ..._readingCells(t),
          Expanded(
            flex: _columns[6].flex,
            child: Align(
              alignment: Alignment.centerLeft,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: NovaColors.cardBorder),
                ),
                child: const Text(
                  'NO RIDER',
                  style: TextStyle(
                    color: NovaColors.secondaryText,
                    fontSize: 10,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.6,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );

    if (onSelect == null || deviceId.isEmpty) return row;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: () => onSelect!(deviceId),
        borderRadius: BorderRadius.circular(8),
        child: row,
      ),
    );
  }

  Widget _cell(
    String text, {
    Color color = NovaColors.primaryText,
    bool bold = false,
  }) {
    return Text(
      text,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(
        color: color,
        fontSize: 13,
        fontWeight: bold ? FontWeight.w700 : FontWeight.w400,
      ),
    );
  }
}

class _Col {
  final String label;
  final int flex;
  const _Col(this.label, this.flex);
}
