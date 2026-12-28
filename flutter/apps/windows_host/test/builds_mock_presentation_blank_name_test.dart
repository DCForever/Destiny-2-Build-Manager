import 'package:destiny2_windows_host/builds_mock/builds_mock_models.dart';
import 'package:destiny2_windows_host/builds_mock/builds_mock_presentation.dart';
import 'package:flutter_test/flutter_test.dart';

/// Armor / Weapons presentation rows must never emit a blank item name
/// (empty / whitespace → Missing / Not in DIM link). New UI detail still
/// uses [buildsMockArmorRows] / [buildsMockWeaponRows].
void main() {
  MockBuild blankNameBuild() {
    return const MockBuild(
      id: 'blank_names',
      name: 'Blank names',
      subclass: 'Void',
      exoticArmor: '',
      exoticWeapon: '',
      slots: [
        MockSlotAssignment(
          slot: 'helmet',
          setId: 'set_a',
          pieceName: '',
          filledIn: true,
        ),
        MockSlotAssignment(
          slot: 'arms',
          setId: 'set_a',
          pieceName: '   ',
          filledIn: true,
        ),
        MockSlotAssignment(
          slot: 'chest',
          setId: 'set_a',
          pieceName: 'Real Chest',
        ),
        MockSlotAssignment(
          slot: 'primary',
          setId: 'weapon',
          pieceName: '',
          filledIn: true,
        ),
        MockSlotAssignment(
          slot: 'special',
          setId: 'weapon',
          pieceName: '  \t  ',
        ),
        MockSlotAssignment(
          slot: 'heavy',
          setId: 'weapon',
          pieceName: 'Real Heavy',
        ),
      ],
      loop: 'loop',
      artifact: MockArtifact(name: '—', season: '—'),
      setBonuses: [],
      stats: [],
    );
  }

  test('buildsMockArmorRows never emits blank itemName', () {
    final rows = buildsMockArmorRows(build: blankNameBuild());
    expect(rows, isNotEmpty);
    for (final row in rows) {
      expect(row.itemName.trim(), isNotEmpty, reason: row.slotLabel);
    }
    expect(
      rows.singleWhere((r) => r.slotLabel == 'Helmet').itemName,
      'Missing',
    );
    expect(
      rows.singleWhere((r) => r.slotLabel == 'Gauntlets').itemName,
      'Missing',
    );
    expect(
      rows.singleWhere((r) => r.slotLabel == 'Chest').itemName,
      'Real Chest',
    );
  });

  test('buildsMockWeaponRows never emits blank itemName', () {
    final rows = buildsMockWeaponRows(build: blankNameBuild());
    expect(rows, hasLength(3));
    for (final row in rows) {
      expect(row.itemName.trim(), isNotEmpty, reason: row.slotLabel);
    }
    expect(
      rows.singleWhere((r) => r.slotLabel == 'Kinetic').itemName,
      'Not in DIM link',
    );
    expect(
      rows.singleWhere((r) => r.slotLabel == 'Energy').itemName,
      'Not in DIM link',
    );
    expect(
      rows.singleWhere((r) => r.slotLabel == 'Power').itemName,
      'Real Heavy',
    );
  });
}
