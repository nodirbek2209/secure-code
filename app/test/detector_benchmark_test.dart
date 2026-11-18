// 1000-case regression benchmark for the built-in detector.
// Data: test/data/pii_benchmark.jsonl (scripts/eval/generate_dataset.py).
//
// Per case:
//  - clean texts must produce no findings (no over-masking of code/prose);
//  - structured values (email, phone, card, IBAN, private IP) must always be caught.
// Summary tests pin the known baseline per type so regressions fail CI.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:secure_code/gateway/detectors.dart';
import 'package:secure_code/gateway/policy.dart';

const _mustCatch = {'EMAIL', 'PHONE', 'CARD', 'IBAN', 'IP'};
const _neutral = {'INTERNAL_HOST', 'KEYWORD'};

// Minimum share of gold values protected (≥90% of characters masked), per type.
// Baseline measured 2026-11-18; raise these when the rules improve.
const _floor = {
  'EMAIL': 1.0,
  'PHONE': 1.0,
  'CARD': 1.0,
  'IBAN': 1.0,
  'IP': 1.0,
  'PASSPORT': .70,
  'SECRET': .77,
  'PERSON': .35,
  'OVERALL': .71,
};

bool _protected(Map<String, dynamic> g, List<Finding> found) {
  final start = g['start'] as int, end = g['end'] as int;
  var covered = 0;
  for (var i = start; i < end; i++) {
    if (found.any((f) => f.start <= i && i < f.end)) covered++;
  }
  return covered >= .9 * (end - start);
}

void main() {
  final cases = File('test/data/pii_benchmark.jsonl')
      .readAsLinesSync()
      .where((l) => l.trim().isNotEmpty)
      .map((l) => jsonDecode(l) as Map<String, dynamic>)
      .toList();
  final detector = Detector(Policy.defaults().detectorConfig);
  final hits = <String, List<int>>{}; // type -> [protected, total]

  test('benchmark has 1000 cases', () => expect(cases.length, 1000));

  group('benchmark case', () {
    for (final c in cases) {
      final text = c['text'] as String;
      final gold = (c['spans'] as List).cast<Map<String, dynamic>>();
      test('#${c['id']} ${c['category']}/${c['lang']}', () {
        final found = detector.detect(text);
        if (c['category'] == 'negative') {
          final flagged = found.where((f) => !_neutral.contains(f.type)).toList();
          expect(flagged, isEmpty, reason: 'false alarm on clean text: "$text"');
        }
        for (final g in gold) {
          final ok = _protected(g, found);
          final h = hits.putIfAbsent(g['type'] as String, () => [0, 0]);
          h[0] += ok ? 1 : 0;
          h[1] += 1;
          if (_mustCatch.contains(g['type'])) {
            expect(ok, isTrue, reason: '${g['type']} "${g['value']}" leaked in: "$text"');
          }
        }
      });
    }
  });

  group('baseline', () {
    for (final e in _floor.entries) {
      test('${e.key} protected ≥ ${(e.value * 100).round()}%', () {
        final List<int> h;
        if (e.key == 'OVERALL') {
          h = hits.values.fold([0, 0], (a, b) => [a[0] + b[0], a[1] + b[1]]);
        } else {
          h = hits[e.key]!;
        }
        final rate = h[0] / h[1];
        // ignore: avoid_print
        print('${e.key.padRight(8)} ${(rate * 100).toStringAsFixed(1)}%  (${h[0]}/${h[1]})');
        expect(rate, greaterThanOrEqualTo(e.value));
      });
    }
  });
}
