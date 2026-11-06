import 'dart:convert';

import 'package:novaride/admin/data/browser_storage_stub.dart'
    if (dart.library.js_interop) 'package:novaride/admin/data/browser_storage_web.dart'
    as platform;

/// The last email that signed in, kept in the browser's local storage when
/// the operator asks for it.
///
/// The address only — never the password, never a role. It exists so a
/// returning operator lands on the password field instead of retyping an
/// institutional address, which is the same convenience real operations
/// tools offer and nothing more. Storage is per browser profile: a different
/// machine, or a cleared profile, starts blank.
///
/// On the web this is `window.localStorage`, reached through `dart:js_interop`
/// so the project takes no package for it. Anywhere else — the VM that runs
/// `flutter test` — it is an in-memory map, so the checkbox behaves the same
/// under test and nothing here ever needs mocking.
class RememberedEmail {
  const RememberedEmail._();

  static const _key = 'novaride.console.rememberedEmail';

  /// The saved address, or null when none is saved.
  static String? load() {
    final email = platform.read(_key)?.trim();
    return (email == null || email.isEmpty) ? null : email;
  }

  static void save(String email) => platform.write(_key, email.trim());

  static void clear() => platform.remove(_key);
}

/// Why an operator dismissed one helmet event, on this browser.
class HelmetEventDismissal {
  final String reason;
  final String actorName;
  final DateTime at;

  const HelmetEventDismissal({
    required this.reason,
    required this.actorName,
    required this.at,
  });
}

/// Helmet events an operator dismissed on this console, by event id.
///
/// A dismissal is deliberately local: it is kept in this browser's
/// `localStorage` and recorded nowhere else — not in Firestore, not seen by
/// any other console. It exists so an operator who has checked a helmet
/// crash event (the bench helmet knocked off a desk, say) can stop it
/// holding the rider at Emergency on *their* screen. It is not an audit
/// record, and it cannot hide anything from another operator. A real
/// incident is opened as an alert instead, which is recorded.
///
/// Every read is guarded: unreadable or malformed storage is an empty map,
/// never an exception, so a broken entry cannot take the board down.
class DismissedHelmetEvents {
  const DismissedHelmetEvents._();

  static const _key = 'novaride.console.dismissedHelmetEvents';

  /// Oldest entries are dropped past this, so storage cannot grow forever.
  static const maxEntries = 200;

  static Map<String, HelmetEventDismissal> load() {
    try {
      final raw = platform.read(_key);
      if (raw == null || raw.isEmpty) return {};
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return {};
      final out = <String, HelmetEventDismissal>{};
      for (final MapEntry(:key, :value) in decoded.entries) {
        if (key is! String || value is! Map) continue;
        final reason = value['reason'];
        final actor = value['actor'];
        final at = value['at'];
        if (reason is! String || at is! int) continue;
        out[key] = HelmetEventDismissal(
          reason: reason,
          actorName: actor is String ? actor : 'Unknown operator',
          at: DateTime.fromMillisecondsSinceEpoch(at),
        );
      }
      return out;
    } catch (_) {
      // Malformed JSON from an older build or a hand edit: start clean.
      return {};
    }
  }

  static void save(Map<String, HelmetEventDismissal> dismissals) {
    try {
      final newest = dismissals.entries.toList()
        ..sort((a, b) => b.value.at.compareTo(a.value.at));
      platform.write(
        _key,
        jsonEncode({
          for (final e in newest.take(maxEntries))
            e.key: {
              'reason': e.value.reason,
              'actor': e.value.actorName,
              'at': e.value.at.millisecondsSinceEpoch,
            },
        }),
      );
    } catch (_) {
      // The dismissal still holds for this page load; it just won't survive
      // a reload.
    }
  }

  static void clear() {
    try {
      platform.remove(_key);
    } catch (_) {
      // Nothing to clear from storage that cannot be reached.
    }
  }
}
