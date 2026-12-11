// The rider's Emergency contacts (R6 and R7 in the v2 redesign): the
// invite card, guardians in the app, and saved phone contacts with the
// add-contact sheet.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:novaride/features/auth/domain/entities/user_role.dart';
import 'package:novaride/features/auth/presentation/providers/auth_state.dart';
import 'package:novaride/features/guardian/domain/entities/guardian_link.dart';
import 'package:novaride/features/rider/domain/entities/emergency_contact.dart';
import 'package:novaride/features/rider/presentation/pages/profile/emergency_contacts_page.dart';

import 'support/fake_emergency_contact_repository.dart';
import 'support/fake_guardian_link_repository.dart';
import 'support/mobile_app.dart';

final _rider = AuthState.signedIn(profileFor(UserRole.rider, uid: 'uid-rider'));

const _maria = GuardianLink(
  guardianUid: 'uid-g1',
  riderUid: 'uid-rider',
  guardianName: 'Maria Santos',
  relationship: 'Parent',
);

const _lola = EmergencyContact(
  id: 'c1',
  name: 'Lola Remedios',
  relationship: 'Grandparent',
  phone: '09171234567',
);

Future<void> _open(
  WidgetTester tester, {
  FakeGuardianLinkRepository? links,
  FakeEmergencyContactRepository? contacts,
}) async {
  await pumpMobileApp(
    tester,
    auth: _rider,
    guardianLinks: links,
    emergencyContacts: contacts,
  );
  // The Profile tab in the bottom bar.
  await tester.tap(find.text('Profile').last);
  await tester.pumpAndSettle();
  await tester.tap(find.text('Emergency contacts'));
  await tester.pumpAndSettle();
}

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

void main() {
  silenceAppLogger();

  group('phone numbers', () {
    test('any way of writing a PH mobile reads as the same ten digits', () {
      for (final raw in [
        '09171234567',
        '0917 123 4567',
        '+63 917 123 4567',
        '639171234567',
        '917 123 4567',
      ]) {
        expect(phMobileDigits(raw), '9171234567', reason: raw);
      }
      expect(phMobileDigits('12345'), isNull);
      expect(phMobileDigits('0281234567'), isNull, reason: 'a landline');
    });

    test('shows as +63 917 123 4567, or as saved when not a mobile', () {
      expect(formatPhPhone('09171234567'), '+63 917 123 4567');
      expect(formatPhPhone('(02) 8123 4567'), '(02) 8123 4567');
    });
  });

  testWidgets('starts empty and says what each section is for',
      (tester) async {
    await _open(tester);

    expect(find.text('Who NovaRide alerts in a crash or SOS'), findsOneWidget);
    expect(find.text('Make an invite code'), findsOneWidget);
    expect(find.text('Guardians'), findsOneWidget);
    expect(find.text('In the app · 0'), findsOneWidget);
    expect(find.text('No guardians yet'), findsOneWidget);
    await tester.ensureVisible(find.text('No phone contacts'));
    expect(find.text('No phone contacts'), findsOneWidget);
    expect(find.textContaining('Nothing texts them automatically'),
        findsOneWidget);
    // The old page opened with the four developers as "Sibling".
    expect(find.textContaining('Legarde'), findsNothing);
  });

  testWidgets('lists the guardians who follow this rider', (tester) async {
    await _open(tester, links: FakeGuardianLinkRepository(guardians: const [_maria]));

    expect(find.text('Maria Santos'), findsOneWidget);
    expect(find.text('MS'), findsOneWidget);
    expect(find.text('Parent · gets alerts and live location'), findsOneWidget);
    expect(find.text('In the app · 1'), findsOneWidget);
  });

  testWidgets('removes a guardian from the three-dot menu, after a confirmation',
      (tester) async {
    final links = FakeGuardianLinkRepository(guardians: const [_maria]);
    await _open(tester, links: links);

    await _tap(tester, find.byTooltip('Options for Maria Santos'));
    await _tap(tester, find.text('Remove'));
    expect(find.text('Remove Maria Santos?'), findsOneWidget);
    await _tap(tester, find.text('Remove'));

    expect(links.calls, contains('unlink:uid-g1'));
    expect(find.text('Maria Santos'), findsNothing);
  });

  testWidgets('makes an invite code and shows it with the time left',
      (tester) async {
    final semantics = tester.ensureSemantics();
    final links = FakeGuardianLinkRepository();
    await _open(tester, links: links);

    await _tap(tester, find.text('Make an invite code'));

    expect(links.calls, contains('createInvite:uid-rider|Test Person'));
    expect(find.bySemanticsLabel('Invite code K 7 P 2 Q M'), findsOneWidget);
    expect(find.text('K7P 2QM'), findsOneWidget);
    expect(find.textContaining('Expires in'), findsOneWidget);
    expect(find.byTooltip('Copy code'), findsOneWidget);
    expect(find.text('Share invite code'), findsOneWidget);

    await _tap(tester, find.text('Cancel code'));
    expect(links.calls, contains('cancelInvite:K7P2QM'));
    expect(find.text('Make an invite code'), findsOneWidget);
    semantics.dispose();
  });

  testWidgets('saves a phone contact with +63 and a relationship chip',
      (tester) async {
    final contacts = FakeEmergencyContactRepository();
    await _open(tester, contacts: contacts);

    await _tap(tester, find.text('Add phone contact'));
    // The sheet's two fields, in order: name, phone. Relationship is chips.
    final fields = find.byType(TextFormField);
    expect(fields, findsNWidgets(2));
    expect(find.text('+63'), findsOneWidget);
    await tester.enterText(fields.at(0), 'Lola Remedios');
    await tester.enterText(fields.at(1), '0917 123 4567');
    await _tap(tester, find.text('Parent'));
    await _tap(tester, find.text('Save contact'));

    expect(contacts.calls, contains('add:Lola Remedios|Parent|+639171234567'));
    await tester.ensureVisible(find.text('Lola Remedios'));
    expect(find.text('Parent · +63 917 123 4567'), findsOneWidget);
  });

  testWidgets('the sheet says what is missing and saves nothing',
      (tester) async {
    final contacts = FakeEmergencyContactRepository();
    await _open(tester, contacts: contacts);

    await _tap(tester, find.text('Add phone contact'));
    await _tap(tester, find.text('Save contact'));

    expect(find.text('Enter their name.'), findsOneWidget);
    expect(find.text('Enter their mobile number.'), findsOneWidget);
    expect(find.text('Choose how you know them.'), findsOneWidget);
    expect(contacts.calls, isEmpty);
  });

  testWidgets('lists saved phone contacts, older saves included',
      (tester) async {
    await _open(
      tester,
      contacts: FakeEmergencyContactRepository(contacts: const [_lola]),
    );
    await tester.ensureVisible(find.text('Lola Remedios'));
    expect(find.text('Grandparent · +63 917 123 4567'), findsOneWidget);
    expect(find.text('Saved numbers · 1'), findsOneWidget);
  });

  testWidgets('editing keeps a relationship that is not one of the chips',
      (tester) async {
    final contacts = FakeEmergencyContactRepository(contacts: const [_lola]);
    await _open(tester, contacts: contacts);

    await _tap(tester, find.byTooltip('Options for Lola Remedios'));
    await _tap(tester, find.text('Edit'));
    expect(find.text('Edit contact'), findsOneWidget);
    expect(find.text('917 123 4567'), findsOneWidget);
    await _tap(tester, find.text('Save changes'));

    expect(contacts.calls, contains('update:c1'));
    await tester.ensureVisible(find.text('Lola Remedios'));
    expect(find.text('Grandparent · +63 917 123 4567'), findsOneWidget);
  });
}
