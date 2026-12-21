/// Solipsism → Prismatic save-gate outcomes (Daniel Dec 7 + Dec 21 2026).
///
/// Known non-Prismatic = invalid (blocks save). Unknown/empty = flagged for
/// review but save is allowed. Prismatic = OK. Non-Solipsism unaffected.
library;

import 'package:destiny2_app/destiny2_app.dart';
import 'package:destiny2_domain/destiny2_domain.dart';
import 'package:test/test.dart';

void main() {
  group('assertBuildIdentityHardGates Solipsism', () {
    const synergy = [
      SynergyTypeDesignation(type: SynergyType('melee'), subType: 'Base'),
    ];

    test('Solipsism + known non-Prismatic blocks save', () async {
      await expectLater(
        () => assertBuildIdentityHardGates(
          synergyTypes: synergy,
          subclass: const SubclassKit(name: 'Solar'),
          exoticArmorName: 'Solipsism',
        ),
        throwsA(
          isA<UseCaseException>().having(
            (e) => e.message.toLowerCase(),
            'message',
            contains('solipsism'),
          ),
        ),
      );
    });

    test('Solipsism + Prismatic allows save', () async {
      await assertBuildIdentityHardGates(
        synergyTypes: synergy,
        subclass: const SubclassKit(name: 'Prismatic'),
        exoticArmorName: 'Solipsism',
      );
    });

    test('Solipsism + empty subclass allows save (flagged, not blocked)',
        () async {
      await assertBuildIdentityHardGates(
        synergyTypes: synergy,
        subclass: const SubclassKit(name: ''),
        exoticArmorName: 'Solipsism',
      );
    });

    test('Solipsism + unknown subclass allows save (flagged, not blocked)',
        () async {
      await assertBuildIdentityHardGates(
        synergyTypes: synergy,
        subclass: const SubclassKit(name: 'Not Stated'),
        exoticArmorName: 'Solipsism',
      );
    });

    test('non-Solipsism exotic + Solar allows save', () async {
      await assertBuildIdentityHardGates(
        synergyTypes: synergy,
        subclass: const SubclassKit(name: 'Solar'),
        exoticArmorName: 'Aeon Soul',
      );
    });
  });
}
