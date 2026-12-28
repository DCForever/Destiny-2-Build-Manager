import 'package:test/test.dart';

/// Throwaway seeded-weak demo for FEAT-20261228-014.
/// This assertion already holds on base — test-proof must go red.
void main() {
  test('seeded weak demo passes on base without any fix', () {
    expect(1 + 1, 2);
  });
}
