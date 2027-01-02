/// Shared Solipsism → Prismatic evaluator (matrix / Fill In / save / Optimize).
library;

import 'package:destiny2_domain/destiny2_domain.dart';
import 'package:test/test.dart';

void main() {
  group('evaluateSolipsismPrismatic', () {
    test('Prismatic Solipsism is OK (no hard block, no soft warning)', () {
      final prismatic = evaluateSolipsismPrismatic(
        exoticName: 'Solipsism',
        subclassKey: 'prismatic',
      );
      expect(prismatic.isHardBlocked, isFalse);
      expect(prismatic.hardBlocks, isEmpty);
      expect(prismatic.softWarnings, isEmpty);
    });

    test('known non-Prismatic Solipsism is a hard block', () {
      final invalid = evaluateSolipsismPrismatic(
        exoticName: 'Solipsism',
        subclassKey: 'strand',
      );
      expect(invalid.isHardBlocked, isTrue);
      expect(
        invalid.hardBlocks.single.code,
        DomainFailureCodes.solipsismRequiresPrismatic,
      );
      expect(invalid.softWarnings, isEmpty);
    });

    test('unknown/empty Solipsism is soft-only (save allowed)', () {
      final empty = evaluateSolipsismPrismatic(
        exoticName: 'Solipsism',
        subclassKey: '',
      );
      expect(empty.isHardBlocked, isFalse);
      expect(empty.hardBlocks, isEmpty);
      expect(
        empty.softWarnings.single.code,
        DomainFailureCodes.solipsismSubclassUnstated,
      );

      final unrecognized = evaluateSolipsismPrismatic(
        exoticName: 'Solipsism',
        subclassKey: 'not-a-subclass',
      );
      expect(unrecognized.isHardBlocked, isFalse);
      expect(unrecognized.hardBlocks, isEmpty);
      expect(
        unrecognized.softWarnings.single.code,
        DomainFailureCodes.solipsismSubclassUnstated,
      );

      final notStated = evaluateSolipsismPrismatic(
        exoticName: 'Solipsism',
        subclassKey: 'Not Stated',
      );
      expect(notStated.isHardBlocked, isFalse);
      expect(notStated.hardBlocks, isEmpty);
      expect(
        notStated.softWarnings.single.code,
        DomainFailureCodes.solipsismSubclassUnstated,
      );
    });

    test('non-Solipsism exotic is unaffected', () {
      final aeon = evaluateSolipsismPrismatic(
        exoticName: 'Aeon Soul',
        subclassKey: 'solar',
      );
      expect(aeon.isHardBlocked, isFalse);
      expect(aeon.hardBlocks, isEmpty);
      expect(aeon.softWarnings, isEmpty);
    });

    test('null/blank exotic name is unaffected', () {
      final missing = evaluateSolipsismPrismatic(
        exoticName: null,
        subclassKey: 'solar',
      );
      expect(missing.isHardBlocked, isFalse);
      expect(missing.hardBlocks, isEmpty);
      expect(missing.softWarnings, isEmpty);
    });

    test(
      'AUDIT-20261231-BUG-35 recognizes real Destiny 2 subclass tree names',
      () {
        for (final nonPrismatic in const [
          'Dawnblade',
          'Voidwalker',
          'Stormcaller',
          'Shadebinder',
          'Broodweaver',
          'Solar Warlock',
          'Void Warlock',
          'Arcstrider',
          'Sunbreaker',
        ]) {
          final eval = evaluateSolipsismPrismatic(
            exoticName: 'Solipsism',
            subclassKey: nonPrismatic,
          );
          expect(
            eval.isHardBlocked,
            isTrue,
            reason: '$nonPrismatic must hard-block Solipsism (DBR-SUB-011)',
          );
          expect(
            eval.hardBlocks.single.code,
            DomainFailureCodes.solipsismRequiresPrismatic,
          );
          expect(eval.softWarnings, isEmpty);
        }

        for (final prismatic in const [
          'Prismatic Warlock',
          'Prismatic',
          'prismatic warlock',
        ]) {
          final eval = evaluateSolipsismPrismatic(
            exoticName: 'Solipsism',
            subclassKey: prismatic,
          );
          expect(
            eval.isHardBlocked,
            isFalse,
            reason: '$prismatic must allow Solipsism',
          );
          expect(
            eval.softWarnings,
            isEmpty,
            reason: '$prismatic must not emit false needsReview warning',
          );
        }
      },
    );
  });
}
