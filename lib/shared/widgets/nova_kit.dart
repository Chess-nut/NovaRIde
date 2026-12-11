/// The v2 redesign's component kit ("Kit · Components" in Figma): type
/// styles, buttons, the status pill and band, cards, the top bar, the
/// navigation bar, chips, the countdown ring and the map preview.
///
/// Shared by the rider and guardian screens. Colours come from
/// [NovaColors]; every status shown here has a word next to it, never
/// colour alone, and every touch target is at least 48 × 48.
library;

import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'package:novaride/core/widgets/nova_live_map.dart';
import 'package:novaride/shared/theme.dart';
import 'package:novaride/shared/widgets/nova_icon.dart';

export 'package:novaride/shared/widgets/nova_icon.dart';

// ---------------------------------------------------------------------------
// Type
// ---------------------------------------------------------------------------

/// The Figma text styles, in Roboto (the app's font).
abstract final class KitText {
  /// Display/Speed — the 112 px current speed.
  static const displaySpeed = TextStyle(
    fontSize: 112,
    height: 1,
    fontWeight: FontWeight.w700,
    letterSpacing: -2.24,
    color: NovaColors.primaryText,
  );

  /// Display/Countdown — the number inside the countdown ring.
  static const displayCountdown = TextStyle(
    fontSize: 72,
    height: 1,
    fontWeight: FontWeight.w700,
    letterSpacing: -1.44,
    color: NovaColors.primaryText,
  );

  /// Headline/L.
  static const headlineL = TextStyle(
    fontSize: 28,
    height: 34 / 28,
    fontWeight: FontWeight.w700,
    letterSpacing: -0.14,
    color: NovaColors.primaryText,
  );

  /// Headline/M — screen titles, status bands.
  static const headlineM = TextStyle(
    fontSize: 22,
    height: 28 / 22,
    fontWeight: FontWeight.w700,
    color: NovaColors.primaryText,
  );

  /// Title/M — card titles, names.
  static const titleM = TextStyle(
    fontSize: 17,
    height: 24 / 17,
    fontWeight: FontWeight.w600,
    color: NovaColors.primaryText,
  );

  /// Label/L — button labels, row titles.
  static const labelL = TextStyle(
    fontSize: 16,
    height: 20 / 16,
    fontWeight: FontWeight.w600,
    color: NovaColors.primaryText,
  );

  /// Body/L.
  static const bodyL = TextStyle(
    fontSize: 16,
    height: 24 / 16,
    fontWeight: FontWeight.w400,
    color: NovaColors.primaryText,
  );

  /// Label/M.
  static const labelM = TextStyle(
    fontSize: 14,
    height: 20 / 14,
    fontWeight: FontWeight.w500,
    color: NovaColors.primaryText,
  );

  /// Body/M — supporting copy.
  static const bodyM = TextStyle(
    fontSize: 14,
    height: 20 / 14,
    fontWeight: FontWeight.w400,
    color: NovaColors.secondaryText,
  );

  /// Label/S — pills and nav labels. The smallest text in the app.
  static const labelS = TextStyle(
    fontSize: 12,
    height: 16 / 12,
    fontWeight: FontWeight.w500,
    letterSpacing: 0.024,
    color: NovaColors.secondaryText,
  );

  /// The invite code: Headline/L, spaced out.
  static const code = TextStyle(
    fontSize: 28,
    height: 34 / 28,
    fontWeight: FontWeight.w700,
    letterSpacing: 2.24,
    color: NovaColors.primaryText,
  );
}

// ---------------------------------------------------------------------------
// Status
// ---------------------------------------------------------------------------

/// What a colour means. "Colour means status" is the redesign's rule.
enum KitTone {
  /// Working, connected, "I'm OK".
  safe,

  /// Needs attention, nobody hurt: offline, alcohol.
  warning,

  /// Crash and SOS only.
  critical,

  /// No reading, cancelled, closed.
  offline,

  /// In progress; things you press.
  action;

  Color get color => switch (this) {
    KitTone.safe => NovaColors.green,
    KitTone.warning => NovaColors.amber,
    KitTone.critical => NovaColors.red,
    KitTone.offline => NovaColors.offline,
    KitTone.action => NovaColors.cyan,
  };

  Color get tint => NovaColors.tint(color);
  Color get line => NovaColors.line(color);
}

/// A status in words, with a dot: "Working", "Waiting", "Resolved".
class KitStatusPill extends StatelessWidget {
  const KitStatusPill({super.key, required this.label, required this.tone});

  final String label;
  final KitTone tone;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(10, 6, 12, 6),
      decoration: BoxDecoration(
        color: tone.tint,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 8,
            height: 8,
            decoration: BoxDecoration(color: tone.color, shape: BoxShape.circle),
          ),
          const SizedBox(width: 6),
          Text(label, style: KitText.labelS.copyWith(color: tone.color)),
        ],
      ),
    );
  }
}

/// An icon on a tinted circle.
class KitIconCircle extends StatelessWidget {
  const KitIconCircle({
    super.key,
    required this.glyph,
    required this.color,
    this.size = 40,
    this.iconSize = 20,
    this.background,
  });

  final NovaGlyph glyph;
  final Color color;
  final double size;
  final double iconSize;

  /// Defaults to [color]'s tint.
  final Color? background;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: background ?? NovaColors.tint(color),
        shape: BoxShape.circle,
      ),
      child: NovaIcon(glyph, size: iconSize, color: color),
    );
  }
}

/// The one band at the top of a screen that says the most important true
/// thing: "Helmet connected", "Helmet offline", "SOS active".
class KitStatusBand extends StatelessWidget {
  const KitStatusBand({
    super.key,
    required this.tone,
    required this.glyph,
    required this.title,
    this.subtitle,
    this.onTap,
    this.semanticHint,
  });

  final KitTone tone;
  final NovaGlyph glyph;
  final String title;
  final String? subtitle;

  /// Shows a chevron when set.
  final VoidCallback? onTap;

  /// Read after the band's text, e.g. "Opens Helmet".
  final String? semanticHint;

  @override
  Widget build(BuildContext context) {
    final tap = onTap;
    final content = Padding(
      padding: EdgeInsets.fromLTRB(16, 16, tap == null ? 16 : 12, 16),
      child: Row(
        children: [
          KitIconCircle(
            glyph: glyph,
            color: tone.color,
            size: 52,
            iconSize: 26,
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: KitText.headlineM),
                if (subtitle != null) ...[
                  const SizedBox(height: 2),
                  Text(subtitle!, style: KitText.bodyM),
                ],
              ],
            ),
          ),
          if (tap != null) ...[
            const SizedBox(width: 12),
            const NovaIcon(
              NovaGlyph.chevronRight,
              color: NovaColors.secondaryText,
            ),
          ],
        ],
      ),
    );

    return Semantics(
      liveRegion: true,
      button: tap != null,
      hint: semanticHint,
      child: Container(
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          color: tone.tint,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: tone.line, width: 1.5),
        ),
        child: Material(
          type: MaterialType.transparency,
          child: tap == null ? content : InkWell(onTap: tap, child: content),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Surfaces
// ---------------------------------------------------------------------------

/// The dark card with a hairline border. Tappable when [onTap] is set.
class KitCard extends StatelessWidget {
  const KitCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.radius = 18,
    this.onTap,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final double radius;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final tap = onTap;
    final inner = Padding(padding: padding, child: child);
    return Container(
      width: double.infinity,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: NovaColors.card,
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(color: NovaColors.cardBorder),
      ),
      child: Material(
        type: MaterialType.transparency,
        child: tap == null ? inner : InkWell(onTap: tap, child: inner),
      ),
    );
  }
}

/// The 1 px line between rows inside a card.
class KitDivider extends StatelessWidget {
  const KitDivider({super.key});

  @override
  Widget build(BuildContext context) =>
      const SizedBox(height: 1, width: double.infinity, child: ColoredBox(color: NovaColors.surface2));
}

/// "Guardians · In the app · 2" — a section title with a count or note
/// at the right.
class KitSectionHeader extends StatelessWidget {
  const KitSectionHeader(this.title, {super.key, this.trailing});

  final String title;
  final String? trailing;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Row(
        children: [
          Expanded(
            child: Semantics(
              header: true,
              child: Text(title, style: KitText.titleM),
            ),
          ),
          if (trailing != null)
            Text(
              trailing!,
              style: KitText.labelM.copyWith(color: NovaColors.secondaryText),
            ),
        ],
      ),
    );
  }
}

/// A row inside a card: icon circle, title and subtitle, and a pill or
/// button at the end. Safety checks, history, the guardian list.
class KitListRow extends StatelessWidget {
  const KitListRow({
    super.key,
    required this.leading,
    required this.title,
    this.subtitle,
    this.trailing,
    this.titleStyle = KitText.labelL,
    this.verticalPadding = 0,
  });

  final Widget leading;
  final String title;
  final String? subtitle;
  final Widget? trailing;
  final TextStyle titleStyle;
  final double verticalPadding;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.symmetric(vertical: verticalPadding),
      child: Row(
        children: [
          leading,
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: titleStyle),
                if (subtitle != null) ...[
                  const SizedBox(height: 2),
                  Text(subtitle!, style: KitText.bodyM),
                ],
              ],
            ),
          ),
          if (trailing != null) ...[const SizedBox(width: 12), trailing!],
        ],
      ),
    );
  }
}

/// A line of a "What's happening" checklist: a state icon, what, and a
/// time or pill.
class KitCheckRow extends StatelessWidget {
  const KitCheckRow({
    super.key,
    required this.glyph,
    required this.color,
    required this.text,
    this.time,
    this.pill,
  });

  final NovaGlyph glyph;
  final Color color;
  final String text;
  final String? time;
  final Widget? pill;

  @override
  Widget build(BuildContext context) {
    return MergeSemantics(
      child: Row(
        children: [
          NovaIcon(glyph, color: color),
          const SizedBox(width: 12),
          Expanded(child: Text(text, style: KitText.bodyL)),
          if (time != null) ...[
            const SizedBox(width: 12),
            Text(time!, style: KitText.bodyM),
          ],
          if (pill != null) ...[const SizedBox(width: 12), pill!],
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Buttons
// ---------------------------------------------------------------------------

/// Which button. One action colour (cyan) for everyday actions; red only
/// for SOS, crash and 122; green only for "I'm OK".
enum KitButtonKind { primary, emergency, safe, secondary, emergencyOutline, ghost }

/// The kit's button: 56 tall by default, 72 or 88 for the one main action
/// on a takeover screen.
class KitButton extends StatelessWidget {
  const KitButton({
    super.key,
    required this.kind,
    required this.label,
    required this.onPressed,
    this.icon,
    this.height = 56,
    this.busy = false,
  });

  final KitButtonKind kind;
  final String label;
  final VoidCallback? onPressed;
  final NovaGlyph? icon;
  final double height;

  /// Shows a spinner instead of the icon and ignores taps.
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final (Color? fill, Color fg, BorderSide? side) = switch (kind) {
      KitButtonKind.primary => (NovaColors.cyan, NovaColors.onAction, null),
      KitButtonKind.emergency => (
        NovaColors.criticalFill,
        NovaColors.primaryText,
        null,
      ),
      KitButtonKind.safe => (NovaColors.green, NovaColors.onStatus, null),
      KitButtonKind.secondary => (
        NovaColors.surface2,
        NovaColors.primaryText,
        const BorderSide(color: NovaColors.borderStrong, width: 1.5),
      ),
      KitButtonKind.emergencyOutline => (
        null,
        NovaColors.red,
        const BorderSide(color: NovaColors.red, width: 1.5),
      ),
      KitButtonKind.ghost => (null, NovaColors.cyan, null),
    };
    final enabled = onPressed != null && !busy;
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(16),
      side: side ?? BorderSide.none,
    );

    return Semantics(
      button: true,
      enabled: enabled,
      label: label,
      excludeSemantics: true,
      child: Opacity(
        opacity: onPressed == null ? 0.45 : 1,
        child: SizedBox(
          height: height,
          width: double.infinity,
          child: Material(
            color: fill ?? Colors.transparent,
            shape: shape,
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: enabled ? onPressed : null,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    if (busy)
                      SizedBox.square(
                        dimension: 20,
                        child: CircularProgressIndicator(
                          strokeWidth: 2.5,
                          color: fg,
                        ),
                      )
                    else if (icon != null)
                      NovaIcon(icon!, size: 22, color: fg),
                    if (busy || icon != null) const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: KitText.labelL.copyWith(color: fg),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A 48 × 48 round icon button: copy, more, open map, back.
class KitIconButton extends StatelessWidget {
  const KitIconButton({
    super.key,
    required this.glyph,
    required this.tooltip,
    required this.onPressed,
    this.color = NovaColors.primaryText,
  });

  final NovaGlyph glyph;
  final String tooltip;
  final VoidCallback? onPressed;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return IconButton(
      tooltip: tooltip,
      onPressed: onPressed,
      constraints: const BoxConstraints.tightFor(width: 48, height: 48),
      padding: EdgeInsets.zero,
      icon: NovaIcon(glyph, color: color),
    );
  }
}

/// The wide SOS button that sits in the thumb zone above the nav bar.
class KitSosButton extends StatelessWidget {
  const KitSosButton({
    super.key,
    required this.subtitle,
    required this.onPressed,
    this.semanticLabel,
  });

  final String subtitle;
  final VoidCallback onPressed;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: semanticLabel ?? 'SOS. $subtitle',
      excludeSemantics: true,
      child: Material(
        color: NovaColors.criticalFill,
        borderRadius: BorderRadius.circular(20),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onPressed,
          child: SizedBox(
            height: 80,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 20, 0),
              child: Row(
                children: [
                  const KitIconCircle(
                    glyph: NovaGlyph.alertCircle,
                    color: NovaColors.primaryText,
                    background: NovaColors.textTint,
                    size: 48,
                    iconSize: 28,
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text('SOS', style: KitText.headlineM),
                        const SizedBox(height: 2),
                        Text(
                          subtitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: KitText.bodyM.copyWith(
                            color: NovaColors.primaryText,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A filter or choice chip: outlined, or cyan with a tick when selected.
class KitChip extends StatelessWidget {
  const KitChip({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      excludeSemantics: true,
      child: Material(
        color: selected ? KitTone.action.tint : Colors.transparent,
        shape: StadiumBorder(
          side: BorderSide(
            color: selected ? NovaColors.cyan : NovaColors.borderStrong,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          // 40 tall as drawn; the tap area is padded to 48 by the Wrap's
          // run spacing and the chip's own padding around the label.
          child: Container(
            height: 40,
            constraints: const BoxConstraints(minWidth: 48),
            padding: EdgeInsets.fromLTRB(selected ? 12 : 16, 0, 16, 0),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (selected) ...[
                  const NovaIcon(NovaGlyph.check, size: 18, color: NovaColors.cyan),
                  const SizedBox(width: 6),
                ],
                Text(
                  label,
                  style: KitText.labelM.copyWith(
                    color: selected ? NovaColors.cyan : NovaColors.primaryText,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Bars
// ---------------------------------------------------------------------------

/// Title and subtitle, with a 48 × 48 back target when the page was
/// pushed. Follows system Back.
class KitTopBar extends StatelessWidget {
  const KitTopBar({
    super.key,
    required this.title,
    this.subtitle,
    this.showBack = false,
    this.trailing,
  });

  final String title;
  final String? subtitle;
  final bool showBack;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.fromLTRB(showBack ? 8 : 20, 8, 16, 8),
      child: Row(
        children: [
          if (showBack) ...[
            KitIconButton(
              glyph: NovaGlyph.arrowLeft,
              tooltip: 'Back',
              onPressed: () => Navigator.of(context).maybePop(),
            ),
            const SizedBox(width: 4),
          ],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Semantics(
                  header: true,
                  child: Text(title, style: KitText.headlineM),
                ),
                if (subtitle != null) ...[
                  const SizedBox(height: 2),
                  Text(subtitle!, style: KitText.bodyM),
                ],
              ],
            ),
          ),
          ?trailing,
        ],
      ),
    );
  }
}

/// One destination in a [KitNavBar].
class KitNavItem {
  const KitNavItem(this.glyph, this.label, {this.badge = false, this.tooltip});

  final NovaGlyph glyph;
  final String label;

  /// A red dot on the icon, e.g. an emergency in progress.
  final bool badge;
  final String? tooltip;
}

/// The Material 3 navigation bar as drawn: labels always shown, a cyan
/// pill behind the open tab, 80 dp tall.
class KitNavBar extends StatelessWidget {
  const KitNavBar({
    super.key,
    required this.items,
    required this.selectedIndex,
    required this.onSelected,
  });

  final List<KitNavItem> items;
  final int selectedIndex;
  final ValueChanged<int> onSelected;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: NovaColors.card,
      shape: const Border(top: BorderSide(color: NovaColors.cardBorder)),
      child: SafeArea(
        top: false,
        child: SizedBox(
          height: 79,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var i = 0; i < items.length; i++)
                Expanded(
                  child: _NavDestination(
                    item: items[i],
                    selected: i == selectedIndex,
                    onTap: () => onSelected(i),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _NavDestination extends StatelessWidget {
  const _NavDestination({
    required this.item,
    required this.selected,
    required this.onTap,
  });

  final KitNavItem item;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final color = selected ? NovaColors.cyan : NovaColors.secondaryText;
    Widget icon = NovaIcon(item.glyph, color: color);
    if (item.badge) {
      icon = Badge(
        backgroundColor: NovaColors.red,
        smallSize: 10,
        child: icon,
      );
    }
    return Semantics(
      selected: selected,
      button: true,
      label: item.tooltip ?? item.label,
      excludeSemantics: true,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: Column(
            children: [
              AnimatedContainer(
                duration: const Duration(milliseconds: 150),
                width: 64,
                height: 32,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: selected ? KitTone.action.tint : Colors.transparent,
                  borderRadius: BorderRadius.circular(16),
                ),
                child: icon,
              ),
              const SizedBox(height: 4),
              Text(
                item.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: KitText.labelS.copyWith(color: color),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Countdown ring
// ---------------------------------------------------------------------------

/// The 220 px countdown: a red ring that empties clockwise from the top,
/// the seconds in the middle, and a word under them.
class KitCountdownRing extends StatelessWidget {
  const KitCountdownRing({
    super.key,
    required this.seconds,
    required this.fraction,
    required this.caption,
    this.numberKey,
    this.semanticLabel,
  });

  /// Shown in the middle.
  final int seconds;

  /// How much of the ring is still red, 0–1.
  final double fraction;
  final String caption;

  /// Put on the number's [Text], for tests.
  final Key? numberKey;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      liveRegion: true,
      label: semanticLabel ?? '$seconds $caption',
      excludeSemantics: true,
      child: SizedBox.square(
        dimension: 220,
        child: Stack(
          children: [
            Positioned.fill(
              child: CustomPaint(
                painter: _RingPainter(fraction.clamp(0.0, 1.0)),
              ),
            ),
            Positioned(
              left: 0,
              right: 0,
              top: 62,
              height: 72,
              child: Text(
                '$seconds',
                key: numberKey,
                textAlign: TextAlign.center,
                style: KitText.displayCountdown,
              ),
            ),
            Positioned(
              left: 0,
              right: 0,
              top: 138,
              child: Text(
                caption,
                textAlign: TextAlign.center,
                style: KitText.labelM.copyWith(color: NovaColors.secondaryText),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _RingPainter extends CustomPainter {
  _RingPainter(this.fraction);

  final double fraction;

  static const _thickness = 11.0;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final inset = rect.deflate(_thickness / 2);
    canvas.drawCircle(
      rect.center,
      inset.width / 2,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = _thickness
        ..color = NovaColors.red.withValues(alpha: 0.14),
    );
    if (fraction <= 0) return;
    canvas.drawArc(
      inset,
      -math.pi / 2,
      2 * math.pi * fraction,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = _thickness
        ..strokeCap = StrokeCap.butt
        ..color = NovaColors.red,
    );
  }

  @override
  bool shouldRepaint(_RingPainter old) => old.fraction != fraction;
}

// ---------------------------------------------------------------------------
// Map preview
// ---------------------------------------------------------------------------

/// The pin the redesign draws on a map: a map-pin icon on a cyan circle.
class KitMapPin extends StatelessWidget {
  const KitMapPin({super.key, this.size = 40, this.color = NovaColors.cyan});

  final double size;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return KitIconCircle(
      glyph: NovaGlyph.mapPin,
      color: color,
      size: size,
      iconSize: size / 2,
    );
  }
}

/// "Map preview (OpenStreetMap, dark)": the real street map once the
/// helmet has a position, the drawn street grid before that (and in
/// tests). Still: it scrolls with the page, and [onTap] opens the full map.
class KitMapPreview extends StatelessWidget {
  const KitMapPreview({
    super.key,
    required this.height,
    required this.lat,
    required this.lng,
    required this.semanticLabel,
    this.pinColor = NovaColors.cyan,
    this.pinSize = 40,
    this.onTap,
  });

  final double height;
  final double? lat;
  final double? lng;
  final String semanticLabel;
  final Color pinColor;
  final double pinSize;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final hasPosition = lat != null && lng != null;
    final pin = KitMapPin(size: pinSize, color: pinColor);
    final map = SizedBox(
      height: height,
      width: double.infinity,
      child: NovaLiveMap(
        preview: true,
        zoom: 15,
        lat: lat,
        lng: lng,
        pinColor: pinColor,
        marker: pin,
        semanticLabel: semanticLabel,
        fallback: Semantics(
          label: semanticLabel,
          image: true,
          excludeSemantics: true,
          child: CustomPaint(
            painter: const _StreetGridPainter(),
            child: hasPosition ? Center(child: pin) : null,
          ),
        ),
      ),
    );
    final tap = onTap;
    if (tap == null) return ColoredBox(color: NovaColors.surface2, child: map);
    return Material(
      color: NovaColors.surface2,
      child: InkWell(onTap: tap, child: map),
    );
  }
}

/// The drawn street grid from the Figma map previews: avenues at
/// alternating 61 / 43 px, cross streets every 34 px, and one wider road
/// just under the middle.
class _StreetGridPainter extends CustomPainter {
  const _StreetGridPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final street = Paint()..color = NovaColors.borderStrong;
    final road = Paint()..color = NovaColors.cardBorder;
    var x = 24.0;
    var wide = true;
    while (x < size.width) {
      canvas.drawRect(Rect.fromLTWH(x, 0, 2, size.height), street);
      x += wide ? 61 : 43;
      wide = !wide;
    }
    for (var y = 22.0; y < size.height; y += 34) {
      canvas.drawRect(Rect.fromLTWH(0, y, size.width, 2), street);
    }
    canvas.drawRect(
      Rect.fromLTWH(0, size.height / 2 + 4, size.width, 8),
      road,
    );
  }

  @override
  bool shouldRepaint(_StreetGridPainter old) => false;
}

// ---------------------------------------------------------------------------
// Words
// ---------------------------------------------------------------------------

/// "3:42 PM", in the phone's time zone.
String kitClock(DateTime at) {
  final t = at.toLocal();
  final h = t.hour % 12 == 0 ? 12 : t.hour % 12;
  final m = t.minute.toString().padLeft(2, '0');
  return '$h:$m ${t.hour < 12 ? 'AM' : 'PM'}';
}

/// "Dec 2".
String kitShortDate(DateTime at) {
  const months = [
    'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
    'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
  ];
  final t = at.toLocal();
  return '${months[t.month - 1]} ${t.day}';
}

/// "5 s ago", "4 min ago", "2 h ago". Never in the future.
String kitAgo(DateTime then, DateTime now) {
  final diff = now.difference(then);
  if (diff.isNegative || diff.inSeconds < 5) return 'just now';
  if (diff.inSeconds < 60) return '${diff.inSeconds} s ago';
  if (diff.inMinutes < 60) return '${diff.inMinutes} min ago';
  if (diff.inHours < 24) return '${diff.inHours} h ago';
  return '${diff.inDays} d ago';
}

/// "Maria", "Maria and Rosa", "Maria, Rosa and Ana".
String kitJoin(List<String> names) {
  if (names.isEmpty) return '';
  if (names.length == 1) return names.first;
  return '${names.sublist(0, names.length - 1).join(', ')} and ${names.last}';
}

/// The first word of a name: "Maria Santos" → "Maria".
String kitFirstName(String name) {
  final trimmed = name.trim();
  if (trimmed.isEmpty) return trimmed;
  return trimmed.split(RegExp(r'\s+')).first;
}
