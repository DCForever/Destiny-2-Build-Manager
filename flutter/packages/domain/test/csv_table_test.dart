import 'package:destiny2_domain/destiny2_domain.dart';
import 'package:test/test.dart';

void main() {
  test('CSV rejects an unclosed quote', () {
    expect(
      () => parseCsvTable('"unterminated'),
      throwsFormatException,
    );
  });

  test('CSV keeps quoted commas, quotes, and newlines', () {
    const csv = 'a,b,c,d,notes\n'
        'armor,Solipsism,prismatic,"Name, ""quoted""",'
        '"Does: alpha\nLoop: beta\nUses: x"\n'
        'armor,Other,solar,Decoy,notes\n';
    final rows = parseCsvTable(csv);
    expect(rows[1][3], 'Name, "quoted"');
    expect(rows[1].last, contains('Loop: beta'));
  });
}
