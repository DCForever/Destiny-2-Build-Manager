import 'package:destiny2_db/destiny2_db.dart';
import 'package:test/test.dart';

/// Columns that must not appear in [buildsIdentityRebuildKeepIfPresent].
///
/// Every entry is either hardcoded into `CREATE TABLE builds_identity_mig`
/// (always copied on rebuild) or intentionally dropped/recomputed. A new
/// builds column that belongs in neither this set nor the keep map must turn
/// the sync test red — add it to the keep map (preferred for user data) or
/// document the omit here with a reason.
const _intentionallyOmittedFromKeepIfPresent = <String>{
  // --- Hardcoded into CREATE TABLE builds_identity_mig (always copied) ---
  'id',
  'user_id',
  'name',
  'class_name',
  'subclass',
  'exotic_armor_hash', // rebuilt nullable (NOT NULL dropped)
  'exotic_armor_name',
  'exotic_weapon_hash',
  'exotic_weapon_name',
  'pinned_super',
  'created_at',
  'updated_at',
  // --- Intentionally dropped/recomputed (none today) ---
  // Add here only with a comment explaining why user data is safe to lose.
};

void main() {
  test(
    'every builds column is in keepIfPresent or intentional omit',
    () async {
      final db = AppDatabase.memory();
      addTearDown(db.close);
      // Touch connection so createAll / ensure* run.
      await db.customSelect('SELECT 1', readsFrom: {}).get();

      final driftColumns =
          db.builds.$columns.map((c) => c.name).toSet();
      final lateColumns =
          (lateColumnsByTable['builds'] ?? const <String>[]).toSet();
      final expected = {...driftColumns, ...lateColumns};

      final keep = buildsIdentityRebuildKeepIfPresent.keys.toSet();
      const omit = _intentionallyOmittedFromKeepIfPresent;

      final overlap = keep.intersection(omit);
      expect(
        overlap,
        isEmpty,
        reason:
            'columns cannot be both keepIfPresent and intentional omit: $overlap',
      );

      final uncovered = expected.difference(keep).difference(omit);
      expect(
        uncovered,
        isEmpty,
        reason:
            'builds columns missing from keepIfPresent and intentional omit '
            '(add to buildsIdentityRebuildKeepIfPresent or document omit): '
            '$uncovered',
      );

      final keepNotInSchema = keep.difference(expected);
      expect(
        keepNotInSchema,
        isEmpty,
        reason:
            'keepIfPresent names not in Drift builds / lateColumnsByTable: '
            '$keepNotInSchema',
      );

      final omitNotInSchema = omit.difference(expected);
      expect(
        omitNotInSchema,
        isEmpty,
        reason:
            'intentional omit names not in Drift builds / lateColumnsByTable: '
            '$omitNotInSchema',
      );
    },
  );
}
