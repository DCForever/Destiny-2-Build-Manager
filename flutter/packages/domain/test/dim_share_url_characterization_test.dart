import 'package:destiny2_domain/destiny2_domain.dart';
import 'package:test/test.dart';

/// Pins current allowlist/parser behavior for every DIM share URL caller
/// before AUDIT-TASK-013 consolidation. Synthetic ids only — never real shares.
void main() {
  group('parseDimGgShareId (match / cache binding)', () {
    test('accepts https dim.gg share and title path', () {
      expect(parseDimGgShareId('https://dim.gg/share-aaa'), 'share-aaa');
      expect(
        parseDimGgShareId('https://dim.gg/share-bbb/Some-Title'),
        'share-bbb',
      );
    });

    test('accepts schemeless dim.gg by prepending https', () {
      expect(parseDimGgShareId('dim.gg/share-ccc'), 'share-ccc');
      expect(parseDimGgShareId('dim.gg/share-ddd/Title'), 'share-ddd');
    });

    test('accepts www.dim.gg host', () {
      expect(parseDimGgShareId('https://www.dim.gg/share-www'), 'share-www');
      expect(parseDimGgShareId('www.dim.gg/share-www2'), 'share-www2');
    });

    test('accepts http scheme (no https gate on this caller)', () {
      expect(parseDimGgShareId('http://dim.gg/share-http'), 'share-http');
    });

    test('accepts userinfo on dim.gg (no userInfo gate on this caller)', () {
      expect(parseDimGgShareId('https://user@dim.gg/share-ui'), 'share-ui');
    });

    test('rejects non-dim hosts trailing-dot and empty', () {
      expect(parseDimGgShareId('https://example.com/x'), isNull);
      expect(parseDimGgShareId('https://dim.gg.example.com/x'), isNull);
      expect(parseDimGgShareId('https://notdim.gg/x'), isNull);
      expect(parseDimGgShareId('https://dim.gg./x'), isNull);
      expect(parseDimGgShareId('https://dim.gg'), isNull);
      expect(parseDimGgShareId('https://dim.gg/'), isNull);
      expect(parseDimGgShareId(null), isNull);
      expect(parseDimGgShareId(''), isNull);
      expect(parseDimGgShareId('   '), isNull);
    });

    test('trims surrounding whitespace before parse', () {
      expect(parseDimGgShareId('  https://dim.gg/share-trim  '), 'share-trim');
    });
  });

  group('pilotLinkParts (pilot path / code split)', () {
    test('splits https dim.gg into code and path', () {
      final parts = pilotLinkParts('https://dim.gg/share-aaa/Some-Title');
      expect(parts.code, 'share-aaa');
      expect(parts.path, '/share-aaa/Some-Title');
    });

    test('single-segment dim.gg path is code with leading slash path', () {
      final parts = pilotLinkParts('https://dim.gg/share-bbb');
      expect(parts.code, 'share-bbb');
      expect(parts.path, '/share-bbb');
    });

    test('accepts http dim.gg (no https gate on this caller)', () {
      final parts = pilotLinkParts('http://dim.gg/share-http');
      expect(parts.code, 'share-http');
      expect(parts.path, '/share-http');
    });

    test('schemeless dim.gg is not treated as dim host', () {
      final raw = 'dim.gg/share-ccc';
      final parts = pilotLinkParts(raw);
      expect(parts.code, isNull);
      expect(parts.path, raw);
    });

    test('www.dim.gg is not treated as dim host', () {
      final raw = 'https://www.dim.gg/share-www';
      final parts = pilotLinkParts(raw);
      expect(parts.code, isNull);
      expect(parts.path, raw);
    });

    test('non-dim host returns null code and trimmed raw path', () {
      final raw = '  https://example.com/x  ';
      final parts = pilotLinkParts(raw);
      expect(parts.code, isNull);
      expect(parts.path, 'https://example.com/x');
    });

    test('bare dim.gg host yields null code and empty path', () {
      final parts = pilotLinkParts('https://dim.gg');
      expect(parts.code, isNull);
      expect(parts.path, '');
      final slash = pilotLinkParts('https://dim.gg/');
      expect(slash.code, isNull);
      expect(slash.path, '');
    });
  });
}
