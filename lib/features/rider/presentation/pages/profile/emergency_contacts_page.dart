import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import 'package:novaride/app/di.dart';
import 'package:novaride/core/errors/failure.dart';
import 'package:novaride/core/utils/initials.dart';
import 'package:novaride/shared/theme.dart';
import 'package:novaride/shared/widgets/nova_kit.dart';

import '../../../../auth/presentation/providers/auth_state.dart';
import '../../../../guardian/domain/entities/guardian_link.dart';
import '../../../domain/entities/emergency_contact.dart';
import '../../providers/emergency_contacts_provider.dart';
import '../../widgets/sos_countdown.dart' show kSosHotline;

/// "Emergency contacts" — who NovaRide alerts in a crash or SOS (R6 and R7
/// in the v2 redesign). One dark screen, two kinds of people:
///
/// * **Guardians in the app.** Family members with their own NovaRide
///   guardian account. The rider makes an invite code; the guardian types
///   it within 15 minutes; from then on they see this rider's alerts and
///   live location. Either side can end it.
/// * **Phone contacts.** People without the app, saved to
///   `riderProfiles/{uid}/emergencyContacts`, where dispatch can read them
///   to call these people during an incident. Nothing texts them
///   automatically, and the page says so.
///
/// Three-dot menus replace the old 24 px edit/delete pairs, and the add
/// form is a bottom sheet with relationship chips.
class EmergencyContactsPage extends ConsumerStatefulWidget {
  const EmergencyContactsPage({super.key});

  @override
  ConsumerState<EmergencyContactsPage> createState() =>
      _EmergencyContactsPageState();
}

class _EmergencyContactsPageState extends ConsumerState<EmergencyContactsPage> {
  bool _creatingInvite = false;

  String? get _uid => ref.read(authStateProvider).profile?.uid;

  void _toast(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  // ------------------------------------------------------------ invites

  Future<void> _createInvite() async {
    final profile = ref.read(authStateProvider).profile;
    if (profile == null || _creatingInvite) return;
    setState(() => _creatingInvite = true);
    try {
      await ref.read(guardianLinkRepositoryProvider).createInvite(
            riderUid: profile.uid,
            riderName: profile.displayName,
          );
    } on Failure catch (failure) {
      if (mounted) _toast(failure.message);
    } finally {
      if (mounted) setState(() => _creatingInvite = false);
    }
  }

  Future<void> _cancelInvite(GuardianInvite invite) async {
    try {
      await ref.read(guardianLinkRepositoryProvider).cancelInvite(invite.code);
    } on Failure catch (failure) {
      if (mounted) _toast(failure.message);
    }
  }

  Future<void> _copyCode(GuardianInvite invite) async {
    await Clipboard.setData(ClipboardData(text: invite.code));
    if (mounted) _toast('Code copied');
  }

  /// Opens a text message with the code in it. Where nothing can send a
  /// text (a browser, mostly), the message is copied instead.
  Future<void> _shareCode(GuardianInvite invite, DateTime now) async {
    final minutes = invite.remaining(now).inMinutes.clamp(1, 15);
    final message =
        'Be my guardian on NovaRide: install the app, sign up as Family / '
        'Emergency Contact, and enter code ${formatInviteCode(invite.code)}. '
        'It works for the next $minutes min.';
    var opened = false;
    try {
      opened = await launchUrl(
        Uri.parse('sms:?body=${Uri.encodeComponent(message)}'),
        mode: LaunchMode.externalApplication,
      );
    } catch (_) {
      opened = false;
    }
    if (opened || !mounted) return;
    await Clipboard.setData(ClipboardData(text: message));
    if (mounted) _toast('Message copied. Paste it to send.');
  }

  // ---------------------------------------------------------- guardians

  Future<void> _removeGuardian(GuardianLink link) async {
    final name = link.guardianName.isEmpty ? 'this guardian' : link.guardianName;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: NovaColors.card,
        title: Text('Remove $name?', style: KitText.headlineM),
        content: const Text(
          'They\'ll stop seeing your alerts and location. To follow you '
          'again they\'ll need a new code from you.',
          style: KitText.bodyM,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            style: TextButton.styleFrom(foregroundColor: NovaColors.cyan),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            style: TextButton.styleFrom(foregroundColor: NovaColors.red),
            child: const Text('Remove'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      await ref.read(guardianLinkRepositoryProvider).unlink(link.guardianUid);
      if (mounted) _toast('$name removed');
    } on Failure catch (failure) {
      if (mounted) _toast(failure.message);
    }
  }

  // ----------------------------------------------------- phone contacts

  Future<void> _deleteContact(EmergencyContact contact) async {
    final uid = _uid;
    if (uid == null) return;
    final repo = ref.read(emergencyContactRepositoryProvider);
    try {
      await repo.delete(uid, contact.id);
    } on Failure catch (failure) {
      if (mounted) _toast(failure.message);
      return;
    }
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text('${contact.name} removed'),
          action: SnackBarAction(
            label: 'Undo',
            onPressed: () => repo.add(uid, contact),
          ),
        ),
      );
  }

  void _openContactSheet({EmergencyContact? existing}) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: NovaColors.card,
      barrierColor: NovaColors.scrim,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (_) => _ContactSheet(existing: existing),
    );
  }

  // --------------------------------------------------------------- build

  @override
  Widget build(BuildContext context) {
    final guardiansAsync = ref.watch(riderGuardiansProvider);
    final invitesAsync = ref.watch(riderInvitesProvider);
    final contactsAsync = ref.watch(emergencyContactsProvider);
    final now = ref.watch(inviteClockProvider).value ?? DateTime.now();

    final guardians = guardiansAsync.value ?? const <GuardianLink>[];
    final contacts = contactsAsync.value ?? const <EmergencyContact>[];
    final liveInvite = _newestLive(invitesAsync.value, now);

    return Scaffold(
      backgroundColor: NovaColors.background,
      body: SafeArea(
        child: Column(
          children: [
            const KitTopBar(
              title: 'Emergency contacts',
              subtitle: 'Who NovaRide alerts in a crash or SOS',
              showBack: true,
            ),
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _InviteCard(
                    invite: liveInvite,
                    now: now,
                    creating: _creatingInvite,
                    onCreate: _createInvite,
                    onCopy: _copyCode,
                    onShare: (invite) => _shareCode(invite, now),
                    onCancel: _cancelInvite,
                  ),

                  // -------------------------------------------- guardians
                  const SizedBox(height: 12),
                  KitSectionHeader(
                    'Guardians',
                    trailing: 'In the app · ${guardians.length}',
                  ),
                  const SizedBox(height: 12),
                  if (guardiansAsync.hasError)
                    const _EmptyCard(
                      title: 'Couldn\'t load your guardians',
                      text: 'Check your connection and open this screen '
                          'again.',
                    )
                  else if (guardians.isEmpty)
                    const _EmptyCard(
                      title: 'No guardians yet',
                      text: 'Share your invite code with family who have the '
                          'NovaRide app.',
                    )
                  else
                    _PeopleCard(
                      rows: [
                        for (final link in guardians)
                          _PersonRow(
                            name: link.guardianName.isEmpty
                                ? 'Guardian'
                                : link.guardianName,
                            detail: link.relationship.isEmpty
                                ? 'Gets alerts and live location'
                                : '${link.relationship} · gets alerts and '
                                      'live location',
                            inApp: true,
                            actions: [
                              _MenuAction(
                                'Remove',
                                () => _removeGuardian(link),
                                destructive: true,
                              ),
                            ],
                          ),
                      ],
                    ),

                  // --------------------------------------- phone contacts
                  const SizedBox(height: 12),
                  KitSectionHeader(
                    'Phone contacts',
                    trailing: 'Saved numbers · ${contacts.length}',
                  ),
                  const SizedBox(height: 12),
                  if (contactsAsync.hasError)
                    const _EmptyCard(
                      title: 'Couldn\'t load your phone contacts',
                      text: 'Check your connection and open this screen '
                          'again.',
                    )
                  else if (contacts.isEmpty)
                    const _EmptyCard(
                      title: 'No phone contacts',
                      text: 'Add someone who doesn\'t use the app, like a '
                          'grandparent.',
                    )
                  else
                    _PeopleCard(
                      rows: [
                        for (final contact in contacts)
                          _PersonRow(
                            name: contact.name,
                            detail: contact.relationship.isEmpty
                                ? formatPhPhone(contact.phone)
                                : '${contact.relationship} · '
                                      '${formatPhPhone(contact.phone)}',
                            inApp: false,
                            actions: [
                              _MenuAction(
                                'Edit',
                                () => _openContactSheet(existing: contact),
                              ),
                              _MenuAction(
                                'Remove',
                                () => _deleteContact(contact),
                                destructive: true,
                              ),
                            ],
                          ),
                      ],
                    ),
                  const SizedBox(height: 8),
                  const Text(
                    'Dispatch can see these numbers and call them during an '
                    'incident. Nothing texts them automatically.',
                    style: KitText.bodyM,
                  ),
                  const SizedBox(height: 12),
                  KitButton(
                    kind: KitButtonKind.secondary,
                    icon: NovaGlyph.userPlus,
                    label: 'Add phone contact',
                    height: 52,
                    onPressed: () => _openContactSheet(),
                  ),
                  const SizedBox(height: 12),
                  const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 4),
                    child: Row(
                      children: [
                        NovaIcon(
                          NovaGlyph.phone,
                          size: 20,
                          color: NovaColors.secondaryText,
                        ),
                        SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            '$kSosHotline is called automatically after an '
                            'SOS. You don’t need to add it.',
                            style: KitText.bodyM,
                          ),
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
    );
  }
}

GuardianInvite? _newestLive(List<GuardianInvite>? invites, DateTime now) {
  for (final invite in invites ?? const <GuardianInvite>[]) {
    if (!invite.isExpired(now)) return invite;
  }
  return null;
}

String _mmss(Duration d) {
  final m = d.inMinutes;
  final s = d.inSeconds % 60;
  return '$m:${s.toString().padLeft(2, '0')}';
}

// ---------------------------------------------------------------------------
// Phone numbers
// ---------------------------------------------------------------------------

/// The ten digits after +63 in a Philippine mobile number ("9171234567"),
/// from anything a person might type or an older save might hold:
/// "0917 123 4567", "+63 917 123 4567", "639171234567". Null when it is
/// not a mobile number.
String? phMobileDigits(String raw) {
  var digits = raw.replaceAll(RegExp(r'\D'), '');
  if (digits.startsWith('63') && digits.length == 12) {
    digits = digits.substring(2);
  } else if (digits.startsWith('0') && digits.length == 11) {
    digits = digits.substring(1);
  }
  return RegExp(r'^9\d{9}$').hasMatch(digits) ? digits : null;
}

/// "+63 917 555 0142", or the number as saved when it is not a Philippine
/// mobile.
String formatPhPhone(String raw) {
  final d = phMobileDigits(raw);
  if (d == null) return raw;
  return '+63 ${d.substring(0, 3)} ${d.substring(3, 6)} ${d.substring(6)}';
}

// ---------------------------------------------------------------------------
// Invite
// ---------------------------------------------------------------------------

/// The live code with Copy and Share, or a button to make one. Codes work
/// for 15 minutes, so the time left is always shown.
class _InviteCard extends StatelessWidget {
  const _InviteCard({
    required this.invite,
    required this.now,
    required this.creating,
    required this.onCreate,
    required this.onCopy,
    required this.onShare,
    required this.onCancel,
  });

  final GuardianInvite? invite;
  final DateTime now;
  final bool creating;
  final VoidCallback onCreate;
  final ValueChanged<GuardianInvite> onCopy;
  final ValueChanged<GuardianInvite> onShare;
  final ValueChanged<GuardianInvite> onCancel;

  @override
  Widget build(BuildContext context) {
    final code = invite;
    return KitCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            header: true,
            child: const Text('Invite a guardian', style: KitText.titleM),
          ),
          const SizedBox(height: 12),
          Text(
            code == null
                ? 'Guardians get your alerts and live location in their '
                      'NovaRide app. Make a code for them to join with.'
                : 'Guardians get your alerts and live location in their '
                      'NovaRide app. They join with this code:',
            style: KitText.bodyM,
          ),
          const SizedBox(height: 12),
          if (code != null) ...[
            Container(
              padding: const EdgeInsets.fromLTRB(16, 4, 4, 4),
              decoration: BoxDecoration(
                color: NovaColors.surface2,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Semantics(
                      label: 'Invite code ${code.code.split('').join(' ')}',
                      excludeSemantics: true,
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: Text(
                          formatInviteCode(code.code),
                          style: KitText.code,
                        ),
                      ),
                    ),
                  ),
                  KitIconButton(
                    glyph: NovaGlyph.copy,
                    tooltip: 'Copy code',
                    color: NovaColors.cyan,
                    onPressed: () => onCopy(code),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 4),
            Row(
              children: [
                const NovaIcon(
                  NovaGlyph.clock,
                  size: 18,
                  color: NovaColors.secondaryText,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Expires in ${_mmss(code.remaining(now))}',
                    style: KitText.bodyM,
                  ),
                ),
                TextButton(
                  onPressed: () => onCancel(code),
                  style: TextButton.styleFrom(
                    foregroundColor: NovaColors.secondaryText,
                    minimumSize: const Size(48, 48),
                  ),
                  child: const Text('Cancel code'),
                ),
              ],
            ),
            const SizedBox(height: 4),
            KitButton(
              kind: KitButtonKind.primary,
              icon: NovaGlyph.share,
              label: 'Share invite code',
              height: 52,
              onPressed: () => onShare(code),
            ),
          ] else
            KitButton(
              kind: KitButtonKind.primary,
              icon: NovaGlyph.userPlus,
              label: 'Make an invite code',
              height: 52,
              busy: creating,
              onPressed: onCreate,
            ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// People
// ---------------------------------------------------------------------------

class _MenuAction {
  const _MenuAction(this.label, this.onSelected, {this.destructive = false});

  final String label;
  final VoidCallback onSelected;
  final bool destructive;
}

/// A card of people with a divider between them.
class _PeopleCard extends StatelessWidget {
  const _PeopleCard({required this.rows});

  final List<_PersonRow> rows;

  @override
  Widget build(BuildContext context) {
    return KitCard(
      padding: const EdgeInsets.all(12),
      child: Column(
        children: [
          for (var i = 0; i < rows.length; i++) ...[
            if (i > 0) ...[
              const SizedBox(height: 4),
              const KitDivider(),
              const SizedBox(height: 4),
            ],
            rows[i],
          ],
        ],
      ),
    );
  }
}

/// Initials, name, what they get or their number, and a three-dot menu.
class _PersonRow extends StatelessWidget {
  const _PersonRow({
    required this.name,
    required this.detail,
    required this.inApp,
    required this.actions,
  });

  final String name;
  final String detail;

  /// A guardian in the app (cyan) rather than a saved number (grey).
  final bool inApp;
  final List<_MenuAction> actions;

  @override
  Widget build(BuildContext context) {
    final color = inApp ? NovaColors.cyan : NovaColors.offline;
    final initials = initialsFrom(name);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          ExcludeSemantics(
            child: Container(
              width: 44,
              height: 44,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: NovaColors.tint(color),
                shape: BoxShape.circle,
              ),
              child: initials.isEmpty
                  ? NovaIcon(NovaGlyph.user, size: 20, color: color)
                  : Text(initials, style: KitText.labelL.copyWith(color: color)),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: MergeSemantics(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(name, style: KitText.titleM),
                  const SizedBox(height: 2),
                  Text(detail, style: KitText.bodyM),
                ],
              ),
            ),
          ),
          PopupMenuButton<int>(
            tooltip: 'Options for $name',
            color: NovaColors.surface2,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
              side: const BorderSide(color: NovaColors.borderStrong),
            ),
            constraints: const BoxConstraints(minWidth: 160),
            onSelected: (i) => actions[i].onSelected(),
            itemBuilder: (_) => [
              for (var i = 0; i < actions.length; i++)
                PopupMenuItem<int>(
                  value: i,
                  height: 48,
                  child: Text(
                    actions[i].label,
                    style: KitText.bodyL.copyWith(
                      color: actions[i].destructive
                          ? NovaColors.red
                          : NovaColors.primaryText,
                    ),
                  ),
                ),
            ],
            child: const SizedBox.square(
              dimension: 48,
              child: Center(
                child: NovaIcon(
                  NovaGlyph.moreVertical,
                  color: NovaColors.primaryText,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _EmptyCard extends StatelessWidget {
  const _EmptyCard({required this.title, required this.text});

  final String title;
  final String text;

  @override
  Widget build(BuildContext context) {
    return KitCard(
      child: MergeSemantics(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: KitText.labelL),
            const SizedBox(height: 2),
            Text(text, style: KitText.bodyM),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// R7 · Add or edit a phone contact
// ---------------------------------------------------------------------------

/// The relationships a phone contact can be, as chips.
const List<String> kContactRelationships = [
  'Parent',
  'Spouse',
  'Sibling',
  'Friend',
  'Other',
];

class _ContactSheet extends ConsumerStatefulWidget {
  const _ContactSheet({this.existing});

  final EmergencyContact? existing;

  @override
  ConsumerState<_ContactSheet> createState() => _ContactSheetState();
}

class _ContactSheetState extends ConsumerState<_ContactSheet> {
  final _formKey = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.existing?.name ?? '');
  late final _phone = TextEditingController(
    text: _spaced(phMobileDigits(widget.existing?.phone ?? '') ??
        widget.existing?.phone ??
        ''),
  );
  late String? _relationship = _chipFor(widget.existing?.relationship);
  bool _saving = false;
  bool _showRelationshipError = false;
  String? _error;

  /// The saved relationship's chip; anything not on the list is Other.
  static String? _chipFor(String? saved) {
    if (saved == null || saved.trim().isEmpty) return null;
    for (final r in kContactRelationships) {
      if (r.toLowerCase() == saved.trim().toLowerCase()) return r;
    }
    return 'Other';
  }

  /// "9171234567" → "917 123 4567".
  static String _spaced(String digits) => RegExp(r'^9\d{9}$').hasMatch(digits)
      ? '${digits.substring(0, 3)} ${digits.substring(3, 6)} ${digits.substring(6)}'
      : digits;

  @override
  void dispose() {
    _name.dispose();
    _phone.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final formOk = _formKey.currentState!.validate();
    setState(() => _showRelationshipError = _relationship == null);
    if (_saving || !formOk || _relationship == null) return;
    final uid = ref.read(authStateProvider).profile?.uid;
    if (uid == null) return;

    // Keep a saved relationship that is not on the chip list ("Grandparent")
    // unless the rider picked a different chip.
    final saved = widget.existing?.relationship.trim() ?? '';
    final relationship = _relationship == 'Other' && _chipFor(saved) == 'Other'
        ? saved
        : _relationship!;

    final repo = ref.read(emergencyContactRepositoryProvider);
    final contact = EmergencyContact(
      id: widget.existing?.id ?? '',
      name: _name.text.trim(),
      relationship: relationship,
      phone: '+63${phMobileDigits(_phone.text)!}',
    );
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      if (widget.existing == null) {
        await repo.add(uid, contact);
      } else {
        await repo.update(uid, contact);
      }
      if (mounted) Navigator.of(context).pop();
    } on Failure catch (failure) {
      if (mounted) setState(() => _error = failure.message);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  InputDecoration _decoration({String? hint, Widget? prefix}) {
    OutlineInputBorder border(Color color, [double width = 1]) =>
        OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: color, width: width),
        );
    return InputDecoration(
      hintText: hint,
      hintStyle: KitText.bodyL.copyWith(color: NovaColors.secondaryText),
      filled: true,
      fillColor: NovaColors.surface2,
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
      prefixIcon: prefix,
      prefixIconConstraints: const BoxConstraints(minHeight: 56),
      counterText: '',
      errorStyle: KitText.labelS.copyWith(color: NovaColors.red),
      enabledBorder: border(NovaColors.borderStrong),
      focusedBorder: border(NovaColors.cyan, 1.5),
      errorBorder: border(NovaColors.red),
      focusedErrorBorder: border(NovaColors.red, 1.5),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isNew = widget.existing == null;
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
        child: Form(
          key: _formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  width: 36,
                  height: 4,
                  decoration: BoxDecoration(
                    color: NovaColors.borderStrong,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              const SizedBox(height: 14),
              Semantics(
                header: true,
                child: Text(
                  isNew ? 'Add phone contact' : 'Edit contact',
                  style: KitText.headlineM,
                ),
              ),
              const SizedBox(height: 14),
              const Text('Full name', style: KitText.labelM),
              const SizedBox(height: 6),
              TextFormField(
                controller: _name,
                autofocus: isNew,
                maxLength: 80,
                textCapitalization: TextCapitalization.words,
                textInputAction: TextInputAction.next,
                style: KitText.bodyL,
                cursorColor: NovaColors.cyan,
                decoration: _decoration(hint: 'e.g. Pedro Reyes'),
                validator: (v) =>
                    (v == null || v.trim().isEmpty) ? 'Enter their name.' : null,
              ),
              const SizedBox(height: 14),
              const Text('Phone number', style: KitText.labelM),
              const SizedBox(height: 6),
              TextFormField(
                controller: _phone,
                keyboardType: TextInputType.phone,
                textInputAction: TextInputAction.done,
                style: KitText.bodyL,
                cursorColor: NovaColors.cyan,
                inputFormatters: [
                  FilteringTextInputFormatter.allow(RegExp(r'[\d\s+]')),
                ],
                decoration: _decoration(
                  hint: '917 555 0142',
                  prefix: const Padding(
                    padding: EdgeInsets.only(left: 16, right: 10),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text('+63', style: KitText.bodyL),
                        SizedBox(width: 10),
                        SizedBox(
                          width: 1,
                          height: 24,
                          child: ColoredBox(color: NovaColors.borderStrong),
                        ),
                      ],
                    ),
                  ),
                ),
                validator: (v) => (v == null || v.trim().isEmpty)
                    ? 'Enter their mobile number.'
                    : phMobileDigits(v) == null
                    ? 'Enter a mobile number like 917 555 0142.'
                    : null,
                onFieldSubmitted: (_) => _save(),
              ),
              const SizedBox(height: 14),
              const Text('Relationship', style: KitText.labelM),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final r in kContactRelationships)
                    KitChip(
                      label: r,
                      selected: _relationship == r,
                      onTap: () => setState(() {
                        _relationship = r;
                        _showRelationshipError = false;
                      }),
                    ),
                ],
              ),
              if (_showRelationshipError) ...[
                const SizedBox(height: 6),
                Text(
                  'Choose how you know them.',
                  style: KitText.labelS.copyWith(color: NovaColors.red),
                ),
              ],
              if (_error != null) ...[
                const SizedBox(height: 14),
                Text(_error!, style: KitText.bodyM.copyWith(color: NovaColors.red)),
              ],
              const SizedBox(height: 14),
              KitButton(
                kind: KitButtonKind.primary,
                label: isNew ? 'Save contact' : 'Save changes',
                busy: _saving,
                onPressed: _save,
              ),
              const SizedBox(height: 14),
              KitButton(
                kind: KitButtonKind.ghost,
                label: 'Cancel',
                height: 48,
                onPressed: () => Navigator.of(context).pop(),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
