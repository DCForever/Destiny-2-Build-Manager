import 'dart:convert';
import 'dart:io';

import 'package:destiny2_domain/destiny2_domain.dart';
import 'package:test/test.dart';

void main() {
  group('Solipsism flag', () {
    test('flags Solipsism off Prismatic only', () {
      expect(
        isSolipsismNotPrismatic(exoticName: 'Solipsism', subclassKey: 'solar'),
        isTrue,
      );
      expect(
        isSolipsismNotPrismatic(exoticName: ' solipsism ', subclassKey: 'Strand'),
        isTrue,
      );
      expect(
        isSolipsismNotPrismatic(
          exoticName: 'Solipsism',
          subclassKey: 'prismatic',
        ),
        isFalse,
      );
      expect(
        isSolipsismNotPrismatic(exoticName: 'Aeon Soul', subclassKey: 'solar'),
        isFalse,
      );
      // Daniel, Dec 21, 2026 12:59 PM ET: Solipsism + unknown/empty subclass
      // is flagged for review (was isFalse / silent OK on main).
      expect(
        isSolipsismNotPrismatic(
          exoticName: 'Solipsism',
          subclassKey: 'not-a-subclass',
        ),
        isTrue,
      );
      expect(
        isSolipsismNotPrismatic(exoticName: 'Solipsism', subclassKey: ''),
        isTrue,
      );
    });

    test('resolveSolipsismPrismatic three-way outcomes', () {
      expect(
        resolveSolipsismPrismatic(
          exoticName: 'Solipsism',
          subclassKey: 'prismatic',
        ),
        SolipsismPrismaticStatus.ok,
      );
      expect(
        resolveSolipsismPrismatic(
          exoticName: 'Solipsism',
          subclassKey: 'solar',
        ),
        SolipsismPrismaticStatus.invalid,
      );
      expect(
        resolveSolipsismPrismatic(
          exoticName: 'Solipsism',
          subclassKey: '',
        ),
        SolipsismPrismaticStatus.needsReview,
      );
      expect(
        resolveSolipsismPrismatic(
          exoticName: 'Solipsism',
          subclassKey: 'not-a-subclass',
        ),
        SolipsismPrismaticStatus.needsReview,
      );
      expect(
        resolveSolipsismPrismatic(
          exoticName: 'Aeon Soul',
          subclassKey: 'solar',
        ),
        SolipsismPrismaticStatus.ok,
      );
      expect(
        resolveSolipsismPrismatic(
          exoticName: 'Aeon Soul',
          subclassKey: '',
        ),
        SolipsismPrismaticStatus.ok,
      );
    });
  });

  group('exotic filter', () {
    late List<WarlockMatrixBuild> builds;

    setUp(() {
      builds = _loadFixture();
    });

    test('null filter returns every build in the fixture', () {
      expect(filterWarlockBuildsByExotic(builds, null), builds);
      expect(filterWarlockBuildsByExotic(builds, '  '), builds);
    });

    test('filters to the exotic name present in the data', () {
      final aeon = filterWarlockBuildsByExotic(builds, 'Aeon Soul');
      expect(aeon.map((build) => build.name), [
        'Aeon solar sample',
        'Aeon void sample',
      ]);
      expect(aeon.every((build) => !build.solipsismNotPrismatic), isTrue);
    });

    test('unknown exotic matches nothing', () {
      expect(filterWarlockBuildsByExotic(builds, 'Sunbracers'), isEmpty);
    });

    test('exotic picker lists only names that have builds', () {
      expect(exoticNamesIn(builds), [
        'Aeon Soul',
        'Necrotic Grip',
        'Solipsism',
        'Sunshot',
      ]);
    });

    test('Solipsism on Solar is flagged and Prismatic is not', () {
      final rows = filterWarlockBuildsByExotic(builds, 'Solipsism');
      final flagged = rows.where((build) => build.solipsismNotPrismatic);
      // Solar = invalid; combo (empty subclass) = needsReview — both flagged.
      expect(flagged.map((build) => build.name), [
        'Solipsism solar mismatch',
        'Solipsism combo sample',
      ]);
      expect(
        rows.where((build) => build.name == 'Solipsism prismatic sample').single
            .solipsismNotPrismatic,
        isFalse,
      );
      final combo =
          rows.where((build) => build.name == 'Solipsism combo sample').single;
      expect(combo.subclassKey, '');
      expect(combo.subclassRecognized, isFalse);
      // Daniel Dec 21: empty subclass on Solipsism is flagged (needs review).
      expect(combo.solipsismNotPrismatic, isTrue);
      expect(combo.solipsismPrismaticStatus, SolipsismPrismaticStatus.needsReview);
      expect(
        rows
            .where((build) => build.name == 'Solipsism solar mismatch')
            .single
            .solipsismPrismaticStatus,
        SolipsismPrismaticStatus.invalid,
      );
      expect(warlockSubclassLabel('solar'), 'Solar');
    });

    test('weapon cells are listed under the weapon exotic', () {
      final sunshot = filterWarlockBuildsByExotic(builds, 'Sunshot');
      expect(sunshot.map((build) => build.name), ['Sunshot solar sample']);
      expect(sunshot.single.subclassKey, 'solar');
    });
  });

  test('parser skips removed builds and keeps overflow rows', () {
    final parsed = parseWarlockMatrix({
      'exotics': {
        'Solipsism': {
          'prismatic': {
            'builds': [
              {
                'name': 'Main',
                'dim': 'https://dim.gg/syn-main/Main',
              },
            ],
            'overflow_builds': [
              {'name': 'Overflow', 'creator': 'Author'},
            ],
          },
          'removed_builds': [
            {'name': 'Removed'},
          ],
          'combos': {
            'combos': {
              'Inmost + Synthoceps': {
                'builds': [
                  {'name': 'Combo', 'subclass': 'Solar'},
                ],
              },
              'Empty': {'status': 'none found'},
            },
          },
        },
      },
      'weapons': {
        'cells': {
          'Sunshot': {
            'solar': [
              {
                'name': 'Weapon row',
                'creator': 'Author',
                'dim': 'https://dim.gg/syn-weapon/Weapon-row',
              },
            ],
          },
        },
      },
    });

    expect(parsed.map((build) => build.name), [
      'Main',
      'Overflow',
      'Combo',
      'Weapon row',
    ]);
    expect(parsed[2].subclassKey, 'solar');
    expect(parsed[2].subclassRecognized, isTrue);
    expect(parsed[2].solipsismNotPrismatic, isTrue);
    expect(parsed.last.creator, 'Author');
    expect(parsed.map((build) => build.name), isNot(contains('Removed')));
    expect(parsed.first.dimLink, 'https://dim.gg/syn-main/Main');
    expect(parsed.first.isWeaponExotic, isFalse);
    expect(parsed.last.isWeaponExotic, isTrue);
    expect(parsed.last.dimLink, 'https://dim.gg/syn-weapon/Weapon-row');
  });

  test('parser carries valid matrix IDs and replacement links from all rows', () {
    final parsed = parseWarlockMatrix({
      'exotics': {
        'Aeon Soul': {
          'solar': {
            'builds': [
              {'name': 'Main', 'build_id': ' wlk-0001 '},
              {'name': 'Missing ID', 'build_id': 1},
            ],
            'overflow_builds': [
              {
                'name': 'Overflow',
                'build_id': 'wlk-0002',
                'possible_replacement_for': ' wlk-0001 ',
              },
            ],
          },
          'combos': {
            'combos': {
              'Synthetic': {
                'builds': [
                  {'name': 'Combo', 'build_id': 'wlk-0003'},
                ],
              },
            },
          },
        },
      },
      'weapons': {
        'cells': {
          'Sunshot': {
            'solar': [
              {
                'name': 'Weapon',
                'build_id': 'wlk-0004',
                'possible_replacement_for': 123,
              },
            ],
          },
        },
      },
    });

    expect(parsed.map((row) => row.buildId), [
      'wlk-0001',
      null,
      'wlk-0002',
      'wlk-0003',
      'wlk-0004',
    ]);
    expect(parsed[2].possibleReplacementFor, 'wlk-0001');
    expect(parsed[4].possibleReplacementFor, isNull);
  });

  test('parser treats malformed matrix IDs as missing', () {
    final parsed = parseWarlockMatrix({
      'exotics': {
        'Aeon Soul': {
          'solar': {
            'builds': [
              {
                'name': 'Malformed',
                'build_id': 'wlk-123',
                'possible_replacement_for': ' WLK-0001 ',
              },
            ],
          },
        },
      },
    });

    expect(parsed.single.buildId, isNull);
    expect(parsed.single.possibleReplacementFor, isNull);
  });

  test('fixture Aeon solar sample keeps a synthetic dim link', () {
    final builds = _loadFixture();
    final aeon = builds.firstWhere((b) => b.name == 'Aeon solar sample');
    expect(aeon.dimLink, contains('dim.gg/syn-aeon-solar'));
    expect(aeon.isWeaponExotic, isFalse);
    expect(aeon.armorSetProposal, '4pc Seventh Seraph');
  });

  test('fixture carries armor_set_proposal including no strong fit', () {
    final builds = _loadFixture();
    final necrotic =
        builds.firstWhere((b) => b.name == 'Necrotic strand sample');
    expect(
      necrotic.armorSetProposal,
      "2pc CODA + 2pc Apostate's Blade (alt: 4pc CODA)",
    );
    final prism =
        builds.firstWhere((b) => b.name == 'Solipsism prismatic sample');
    expect(prism.armorSetProposal, 'no strong fit');
    final missing = builds.firstWhere((b) => b.name == 'Aeon void sample');
    expect(missing.armorSetProposal, isNull);
  });

  test('missing and unrecognized combo subclasses stay unresolved', () {
    final parsed = parseWarlockMatrix({
      'exotics': {
        'Solipsism': {
          'combos': {
            'combos': {
              'Missing': {
                'builds': [
                  {'name': 'Missing subclass'},
                ],
              },
              'Unknown': {
                'builds': [
                  {'name': 'Unknown subclass', 'subclass': 'Not Stated'},
                ],
              },
            },
          },
        },
      },
    });
    final missing = parsed.singleWhere((b) => b.name == 'Missing subclass');
    final unknown = parsed.singleWhere((b) => b.name == 'Unknown subclass');
    expect(missing.subclassKey, '');
    expect(missing.subclassRecognized, isFalse);
    // Daniel Dec 21: unknown/empty Solipsism subclass is flagged, not silent OK.
    expect(missing.solipsismNotPrismatic, isTrue);
    expect(unknown.subclassKey, 'Not Stated');
    expect(unknown.subclassKey, isNot('prismatic'));
    expect(unknown.subclassKey, isNot('solar'));
    expect(unknown.subclassRecognized, isFalse);
    expect(unknown.solipsismNotPrismatic, isTrue);
  });

  test('parser reads loop, does, note, and youtubeUrl and nulls blanks', () {
    final rows = parseWarlockMatrix({
      'exotics': {
        'Boots of the Assembler': {
          'solar': {
            'builds': [
              {
                'name': 'Assembler Support',
                'creator': 'M4 Brian',
                'dim': 'https://dim.gg/fc5dmnq/Solar',
                'youtube': ' https://www.youtube.com/watch?v=hUYGgtZImNM ',
                'loop': " Heal allies with Lumina's Noble Rounds. ",
                'does': ' Support build with overshields. ',
                'note': ' Uses Lumina, Well of Radiance ',
              },
              {
                'name': 'Blank Fields',
                'loop': '   ',
                'does': '',
                'note': 42,
              },
            ],
          },
        },
      },
    });
    final populated = rows.firstWhere((b) => b.name == 'Assembler Support');
    expect(populated.loop, "Heal allies with Lumina's Noble Rounds.");
    expect(populated.does, 'Support build with overshields.');
    expect(populated.note, 'Uses Lumina, Well of Radiance');
    expect(
      populated.youtubeUrl,
      'https://www.youtube.com/watch?v=hUYGgtZImNM',
    );
    final blank = rows.firstWhere((b) => b.name == 'Blank Fields');
    expect(blank.loop, isNull);
    expect(blank.does, isNull);
    expect(blank.note, isNull);
    expect(blank.youtubeUrl, isNull);
  });

  group('creator_claims', () {
    test('skeptic_non_list_creator_claims_yield_empty_not_load_failure', () {
      final rows = parseWarlockMatrix({
        'exotics': {
          'Aeon Soul': {
            'solar': {
              'builds': [
                {
                  'name': 'Bad claims shape',
                  'creator_claims': 'not-a-list',
                },
                {
                  'name': 'Missing claims key',
                },
              ],
            },
          },
        },
      });
      expect(
        rows.map((r) => r.name).toList(),
        ['Bad claims shape', 'Missing claims key'],
      );
      expect(rows[0].creatorClaims, isEmpty);
      expect(rows[1].creatorClaims, isEmpty);
      expect(rows[0].creatorClaims, isNot(hasLength(1)));
    });

    test('skeptic_malformed_claim_items_are_skipped_not_fatal', () {
      final rows = parseWarlockMatrix({
        'exotics': {
          'Aeon Soul': {
            'solar': {
              'builds': [
                {
                  'name': 'Mixed claims',
                  'creator_claims': [
                    'string-item',
                    42,
                    null,
                    {
                      'text': 'kept',
                      'date': '2026-07-01',
                      'activity': '',
                      'metric_type': 'kills',
                      'value': '10',
                      'unit': 'kills',
                      'quote': 'ok',
                      'video_url': 'https://www.youtube.com/watch?v=exampleOk',
                    },
                    {
                      'text': 99,
                      'date': true,
                      'activity': null,
                    },
                  ],
                },
              ],
            },
          },
        },
      });
      final build = rows.single;
      expect(build.creatorClaims, hasLength(2));
      expect(build.creatorClaims.first.text, 'kept');
      expect(build.creatorClaims.first.activity, '');
      expect(build.creatorClaims.last.text, '');
      expect(build.creatorClaims.last.date, '');
      expect(build.creatorClaims.last.activity, '');
      expect(build.creatorClaims, isNot(hasLength(5)));
    });

    test('skeptic_duplicate_filings_stay_separate_entries', () {
      final rows = parseWarlockMatrix({
        'exotics': {
          'Geomag Stabilizers': {
            'arc': {
              'builds': [
                {
                  'name': 'Dup filing',
                  'dim': 'https://dim.gg/syn-dup/Dup-filing',
                  'creator_claims': [
                    {
                      'text': 'same claim',
                      'date': '2026-08-01',
                      'activity': '',
                      'metric_type': 'kills',
                      'value': '1',
                      'unit': 'kills',
                      'quote': 'q',
                      'video_url': 'https://www.youtube.com/watch?v=exampleDup',
                    },
                  ],
                },
              ],
            },
          },
        },
        'weapons': {
          'cells': {
            'Riskrunner': {
              'arc': [
                {
                  'name': 'Dup filing',
                  'dim': 'https://dim.gg/syn-dup/Dup-filing',
                  'creator_claims': [
                    {
                      'text': 'same claim',
                      'date': '2026-08-01',
                      'activity': '',
                      'metric_type': 'kills',
                      'value': '1',
                      'unit': 'kills',
                      'quote': 'q',
                      'video_url': 'https://www.youtube.com/watch?v=exampleDup',
                    },
                  ],
                },
              ],
            },
          },
        },
      });
      expect(
        rows.map((r) => '${r.exoticName}:${r.isWeaponExotic}').toList(),
        ['Geomag Stabilizers:false', 'Riskrunner:true'],
      );
      expect(rows[0].creatorClaims, hasLength(1));
      expect(rows[1].creatorClaims, hasLength(1));
      expect(rows, isNot(hasLength(1)));
    });

    test('skeptic_frozen_fixture_counts_13_claims_10_builds_16_entries', () {
      final file = File(_creatorClaimsFixturePath());
      final decoded = jsonDecode(file.readAsStringSync());
      final rows = parseWarlockMatrix(decoded);

      expect(rows, hasLength(16));

      final shareIds = <String>{};
      for (final row in rows) {
        final link = row.dimLink ?? '';
        expect(link, contains('dim.gg/syn-claim-'));
        shareIds.add(_dimShareId(link));
      }
      expect(shareIds, hasLength(10));

      final uniqueClaims = <String>{};
      var claimOccurrences = 0;
      for (final row in rows) {
        for (final claim in row.creatorClaims) {
          claimOccurrences += 1;
          uniqueClaims.add(
            '${claim.text}|${claim.date}|${claim.quote}',
          );
        }
      }
      expect(uniqueClaims, hasLength(13));
      // Duplicate filings repeat claims; total occurrences exceed unique count.
      expect(claimOccurrences, greaterThan(13));
      expect(rows, isNot(hasLength(10)));
      expect(uniqueClaims, isNot(hasLength(16)));
    });
  });
}

List<WarlockMatrixBuild> _loadFixture() {
  final file = File(_fixturePath());
  final decoded = jsonDecode(file.readAsStringSync());
  return parseWarlockMatrix(decoded);
}

String _fixturePath() {
  var dir = Directory.current;
  for (var i = 0; i < 8; i++) {
    final candidate = File(
      '${dir.path}/packages/domain/test/fixtures/warlock_matrix_min.json',
    );
    if (candidate.existsSync()) return candidate.path;
    final parent = dir.parent;
    if (parent.path == dir.path) break;
    dir = parent;
  }
  throw StateError(
    'warlock matrix fixture not found from ${Directory.current.path}',
  );
}

String _creatorClaimsFixturePath() {
  var dir = Directory.current;
  for (var i = 0; i < 8; i++) {
    final candidate = File(
      '${dir.path}/packages/domain/test/fixtures/warlock_matrix_creator_claims.json',
    );
    if (candidate.existsSync()) return candidate.path;
    final parent = dir.parent;
    if (parent.path == dir.path) break;
    dir = parent;
  }
  throw StateError(
    'creator claims fixture not found from ${Directory.current.path}',
  );
}

/// Share id segment from a synthetic `https://dim.gg/<id>/…` link.
String _dimShareId(String dimLink) {
  final uri = Uri.parse(dimLink);
  if (uri.pathSegments.isEmpty) {
    throw FormatException('dim link missing share id: $dimLink');
  }
  return uri.pathSegments.first;
}
