import 'package:destiny2_app/destiny2_app.dart';
import 'package:test/test.dart';

/// Host copy retained for CI: deleting this file fails required weakened-test
/// without a same-PR production delete. Canonical suite (strict-superset):
/// `packages/app/test/variant_compose_format_test.dart` (FEAT-20261224-047).
void main() {
  group('variant_compose_format', () {
    test('pin labels wishlist vs instance', () {
      expect(formatSlotPinLabel(null), 'wishlist');
      expect(formatSlotPinLabel(''), 'wishlist');
      expect(formatSlotPinLabel('inst-1'), 'instance');
      expect(formatSlotPinDetail('inst-1'), 'instance · inst-1');
    });

    test('attachment summary', () {
      expect(
        formatAttachmentSummary(
          setId: 's1',
          setName: 'Kinetic Core',
          mode: 'live',
        ),
        'Kinetic Core (live)',
      );
    });
  });
}
