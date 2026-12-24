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

    Future<void> runSolipsismGate({
      required String subclassName,
      required String exoticArmorName,
    }) {
      return assertBuildIdentityHardGates(
        synergyTypes: synergy,
        subclass: SubclassKit(name: subclassName),
        exoticArmorName: exoticArmorName,
      );
    }

    test('Solipsism + known non-Prismatic blocks save', () async {
      await expectLater(
        () => runSolipsismGate(subclassName: 'Solar', exoticArmorName: 'Solipsism'),
        throwsA(
          isA<UseCaseException>()
              .having(
                (e) => e.code,
                'code',
                UseCaseErrorCode.solipsismRequiresPrismatic,
              )
              .having(
                (e) => e.message.toLowerCase(),
                'message',
                contains('solipsism'),
              ),
        ),
      );
    });

    test('Solipsism + Prismatic allows save', () async {
      await expectLater(runSolipsismGate(subclassName: 'Prismatic', exoticArmorName: 'Solipsism'), completes);
    });

    test('Solipsism + empty subclass allows save (flagged, not blocked)',
        () async {
      await expectLater(runSolipsismGate(subclassName: '', exoticArmorName: 'Solipsism'), completes);
    });

    test('Solipsism + unknown subclass allows save (flagged, not blocked)',
        () async {
      await expectLater(runSolipsismGate(subclassName: 'Not Stated', exoticArmorName: 'Solipsism'), completes);
    });

    test('non-Solipsism exotic + Solar allows save', () async {
      await expectLater(runSolipsismGate(subclassName: 'Solar', exoticArmorName: 'Aeon Soul'), completes);
    });
  });
}
