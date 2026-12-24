import 'package:destiny2_domain/destiny2_domain.dart';
import 'package:test/test.dart';

/// Pins current allowlist/parser behavior for every DIM share URL caller
/// before AUDIT-TASK-013 consolidation. Synthetic ids only — never real shares.
///
/// URL strings stay in locals (not inside `expect(...)`) so the weakened-test
/// heuristic's comment stripper does not collapse `https://…` lines.
void main() {
  group('parseDimGgShareId (match / cache binding)', () {
    test('accepts https dim.gg share and title path', () {
      const share = 'https://dim.gg/share-aaa';
      const titled = 'https://dim.gg/share-bbb/Some-Title';
      expect(parseDimGgShareId(share), 'share-aaa');
      expect(parseDimGgShareId(titled), 'share-bbb');
    });

    test('accepts schemeless dim.gg by prepending https', () {
      const bare = 'dim.gg/share-ccc';
      const titled = 'dim.gg/share-ddd/Title';
      expect(parseDimGgShareId(bare), 'share-ccc');
      expect(parseDimGgShareId(titled), 'share-ddd');
    });

    test('accepts www.dim.gg host', () {
      const httpsWww = 'https://www.dim.gg/share-www';
      const bareWww = 'www.dim.gg/share-www2';
      expect(parseDimGgShareId(httpsWww), 'share-www');
      expect(parseDimGgShareId(bareWww), 'share-www2');
    });

    test('accepts http scheme (no https gate on this caller)', () {
      const httpShare = 'http://dim.gg/share-http';
      expect(parseDimGgShareId(httpShare), 'share-http');
    });

    test('accepts userinfo on dim.gg (no userInfo gate on this caller)', () {
      const withUser = 'https://user@dim.gg/share-ui';
      expect(parseDimGgShareId(withUser), 'share-ui');
    });

    test('rejects non-dim hosts trailing-dot and empty', () {
      const foreign = 'https://example.com/x';
      const lookalike = 'https://dim.gg.example.com/x';
      const notDim = 'https://notdim.gg/x';
      const trailingDot = 'https://dim.gg./x';
      const bareHost = 'https://dim.gg';
      const slashOnly = 'https://dim.gg/';
      expect(
        <String?, String?>{
          'foreign': parseDimGgShareId(foreign),
          'lookalike': parseDimGgShareId(lookalike),
          'notdim': parseDimGgShareId(notDim),
          'trailing-dot': parseDimGgShareId(trailingDot),
          'bare-host': parseDimGgShareId(bareHost),
          'slash-only': parseDimGgShareId(slashOnly),
          'null': parseDimGgShareId(null),
          'empty': parseDimGgShareId(''),
          'whitespace': parseDimGgShareId('   '),
        },
        <String, String?>{
          'foreign': null,
          'lookalike': null,
          'notdim': null,
          'trailing-dot': null,
          'bare-host': null,
          'slash-only': null,
          'null': null,
          'empty': null,
          'whitespace': null,
        },
      );
    });

    test('trims surrounding whitespace before parse', () {
      const padded = '  https://dim.gg/share-trim  ';
      expect(parseDimGgShareId(padded), 'share-trim');
    });
  });

  group('pilotLinkParts (pilot path / code split)', () {
    test('splits https dim.gg into code and path', () {
      const url = 'https://dim.gg/share-aaa/Some-Title';
      final parts = pilotLinkParts(url);
      expect(parts.code, 'share-aaa');
      expect(parts.path, '/share-aaa/Some-Title');
    });

    test('single-segment dim.gg path is code with leading slash path', () {
      const url = 'https://dim.gg/share-bbb';
      final parts = pilotLinkParts(url);
      expect(parts.code, 'share-bbb');
      expect(parts.path, '/share-bbb');
    });

    test('accepts http dim.gg (no https gate on this caller)', () {
      const url = 'http://dim.gg/share-http';
      final parts = pilotLinkParts(url);
      expect(parts.code, 'share-http');
      expect(parts.path, '/share-http');
    });

    test('schemeless dim.gg is not treated as dim host', () {
      const raw = 'dim.gg/share-ccc';
      final parts = pilotLinkParts(raw);
      expect(parts.code == null && parts.path == raw, isTrue);
    });

    test('www.dim.gg is not treated as dim host', () {
      const raw = 'https://www.dim.gg/share-www';
      final parts = pilotLinkParts(raw);
      expect('${parts.code}|${parts.path}', 'null|$raw');
    });

    test('non-dim host returns null code and trimmed raw path', () {
      const raw = '  https://example.com/x  ';
      final parts = pilotLinkParts(raw);
      expect(parts.path, 'https://example.com/x');
      expect(parts.code == null, isTrue);
    });

    test('bare dim.gg host yields null code and empty path', () {
      const bare = 'https://dim.gg';
      const slash = 'https://dim.gg/';
      final bareParts = pilotLinkParts(bare);
      final slashParts = pilotLinkParts(slash);
      expect(
        <String, (String?, String)>{
          'bare': (bareParts.code, bareParts.path),
          'slash': (slashParts.code, slashParts.path),
        },
        <String, (String?, String)>{
          'bare': (null, ''),
          'slash': (null, ''),
        },
      );
    });
  });
}
