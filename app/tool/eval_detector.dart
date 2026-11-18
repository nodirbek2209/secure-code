// Runs Secure Code's built-in detector on a JSONL benchmark and writes predictions.
//   dart run tool/eval_detector.dart test/data/pii_benchmark.jsonl out.jsonl
import 'dart:convert';
import 'dart:io';

import 'package:secure_code/gateway/detectors.dart';
import 'package:secure_code/gateway/policy.dart';

void main(List<String> args) {
  final detector = Detector(Policy.defaults().detectorConfig);
  final out = File(args[1]).openWrite();
  final sw = Stopwatch();
  for (final line in File(args[0]).readAsLinesSync()) {
    if (line.trim().isEmpty) continue;
    final c = jsonDecode(line) as Map<String, dynamic>;
    sw
      ..reset()
      ..start();
    final found = detector.detect(c['text'] as String);
    sw.stop();
    out.writeln(jsonEncode({
      'id': c['id'],
      'ms': sw.elapsedMicroseconds / 1000,
      'spans': [for (final f in found) {'type': f.type, 'start': f.start, 'end': f.end}],
    }));
  }
  out.close();
}
