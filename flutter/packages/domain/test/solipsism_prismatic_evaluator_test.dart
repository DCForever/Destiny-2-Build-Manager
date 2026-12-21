/// Shared Solipsism → Prismatic evaluator (matrix / Fill In / save / Optimize).
library;

import 'package:destiny2_domain/destiny2_domain.dart';
import 'package:test/test.dart';

void main() {
  group('evaluateSolipsismPrismatic', () {
    test('Prismatic Solipsism is OK (no hard block, no soft warning)', () {
      final r = evaluateSolipsismPrismatic(
        exoticName: 'Solipsism',
        subclassKey: 'prismatic',
      );
      expect(r.hardBlocks, isEmpty);
      expect(r.softWarnings, isEmpty);
      expect(r.isHardBlocked, isFalse);
    });

    test('known non-Prismatic Solipsism is a hard block', () {
      final r = evaluateSolipsismPrismatic(
        exoticName: 'Solipsism',
        subclassKey: 'strand',
      );
      expect(r.isHardBlocked, isTrue);
      expect(
        r.hardBlocks.single.code,
        DomainFailureCodes.solipsismRequiresPrismatic,
      );
      expect(r.softWarnings, isEmpty);
    });

    test('unknown/empty Solipsism is soft-only (save allowed)', () {
      for (final key in ['', 'not-a-subclass', 'Not Stated']) {
        final r = evaluateSolipsismPrismatic(
          exoticName: 'Solipsism',
          subclassKey: key,
        );
        expect(r.isHardBlocked, isFalse, reason: 'subclass="$key"');
        expect(r.hardBlocks, isEmpty, reason: 'subclass="$key"');
        expect(
          r.softWarnings.single.code,
          DomainFailureCodes.solipsismSubclassUnstated,
          reason: 'subclass="$key"',
        );
      }
    });

    test('non-Solipsism exotic is unaffected', () {
      final r = evaluateSolipsismPrismatic(
        exoticName: 'Aeon Soul',
        subclassKey: 'solar',
      );
      expect(r.hardBlocks, isEmpty);
      expect(r.softWarnings, isEmpty);
    });

    test('null/blank exotic name is unaffected', () {
      final r = evaluateSolipsismPrismatic(
        exoticName: null,
        subclassKey: 'solar',
      );
      expect(r.hardBlocks, isEmpty);
      expect(r.softWarnings, isEmpty);
    });
  });
}
