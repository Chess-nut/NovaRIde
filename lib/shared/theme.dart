import 'package:flutter/material.dart';

/// Color palette used across the NovaRide rider app and admin dashboard.
/// Single source of truth — keeping these in one place makes it easy to
/// re-theme later and keeps the two entrypoints visually consistent.
///
/// The v2 mobile redesign (Figma "NovaRide · v2 Redesign") kept this
/// classic dark look and named its tokens after these colours. Its one
/// rule: colour means status. Cyan is for things you press, green for
/// working / "I'm OK", amber for attention with nobody hurt, red for crash
/// and SOS only, grey for no reading, cancelled or closed.
class NovaColors {
  // ---- surfaces ------------------------------------------------------------

  /// `bg` — the page.
  static const background = Color(0xFF0A0E1A);

  /// `surface` — cards, the nav bar, sheets.
  static const card = Color(0xFF12172A);

  /// `border` — a card's hairline.
  static const cardBorder = Color(0xFF1E2438);

  /// `surface-2` — wells inside a card (the invite code, an input) and
  /// the secondary button; also the divider between list rows.
  static const surface2 = Color(0xFF1A2036);

  /// `border-strong` — an input's or chip's outline.
  static const borderStrong = Color(0xFF2E3754);

  // ---- text ----------------------------------------------------------------

  static const primaryText = Colors.white;

  /// `text-2`. Raised from #8993A8 in the v2 redesign so supporting copy
  /// still reads in daylight on a handlebar mount.
  static const secondaryText = Color(0xFFA6B0C3);

  // ---- status --------------------------------------------------------------

  /// `safe` — working, connected, "I'm OK".
  static const green = Color(0xFF3DDC97);

  /// `action` — things you press that are not emergencies.
  static const cyan = Color(0xFF4CC9F0);

  static const pink = Color(0xFFEF476F);

  /// `critical` — crash and SOS only.
  static const red = Color(0xFFFF3B5C);

  /// `critical-fill` — the filled emergency button. Darker than [red] so
  /// white text on it passes 4.5:1.
  static const criticalFill = Color(0xFFD91F45);

  /// `warning` — needs attention, nobody hurt (offline, alcohol). Also a
  /// chart accent in the admin dashboard.
  static const amber = Color(0xFFFFB020);

  /// `offline` — no reading, cancelled, closed. The old secondary text.
  static const offline = Color(0xFF8993A8);

  /// `on-action` — text and icons on a cyan button.
  static const onAction = Color(0xFF04161F);

  /// `on-status` — text and icons on a green button.
  static const onStatus = Color(0xFF0A0E1A);

  /// `text/tint` — the white circle behind the SOS button's icon.
  static const textTint = Color(0x2EFFFFFF);

  /// Behind a bottom sheet.
  static const scrim = Color(0x9E000000);

  /// Chart series accent — used by the admin dashboard panels.
  static const purple = Color(0xFF9B5DE5);

  /// `<status>/tint` — a status colour's fill behind its icon or pill.
  static Color tint(Color status) => status.withAlpha(0x24);

  /// `<status>/line` — a status band's outline.
  static Color line(Color status) => status.withAlpha(0x73);
}
