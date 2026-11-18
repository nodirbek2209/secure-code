import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:secure_code/gateway/audit.dart';
import 'package:secure_code/gateway/detectors.dart';
import 'package:secure_code/gateway/masker.dart';
import 'package:secure_code/gateway/policy.dart';
import 'package:secure_code/agent/agent.dart';
import 'package:secure_code/agent/anthropic_api.dart';
import 'package:secure_code/agent/tools.dart';
import 'package:secure_code/gateway/gateway.dart';
import 'package:secure_code/gateway/stream_restorer.dart';

List<String> types(String text, [DetectorConfig cfg = const DetectorConfig()]) => Detector(cfg).detect(text).map((f) => f.type).toList();

void main() {
  group('detector', () {
    test('proposal example', () {
      final f = Detector(const DetectorConfig())
          .detect('Customer Ali Karimov, card 8600 1234 5678 9012, reports an error. Our DB password is P@ssw0rd!.');
      final byType = {for (final x in f) x.type: x.value};
      expect(byType['PERSON'], 'Ali Karimov');
      expect(byType['PASSWORD'], 'P@ssw0rd!');
      // 8600 1234 5678 9012 fails Luhn; a valid card is detected:
      expect(types('card 4111 1111 1111 1111'), ['CARD']);
      expect(types('card 4111 1111 1111 1112'), isEmpty);
    });

    test('secrets in code', () {
      expect(
        types('DB_URL = "postgres://admin:S3cr3t!x@db.corp.local:5432/bank"', const DetectorConfig(internalDomains: ['corp.local'])),
        containsAll(['PASSWORD', 'INTERNAL_HOST']),
      );
      expect(types('key = "sk-ant-api03-abcdefghijklmnopqrstuvwxyz0123"'), contains('API_KEY'));
      expect(types('AWS_KEY=AKIAIOSFODNN7EXAMPLE'), contains('API_KEY'));
      expect(types('-----BEGIN RSA PRIVATE KEY-----\nMIIabc\n-----END RSA PRIVATE KEY-----'), ['PRIVATE_KEY']);
    });

    test('code references are not secrets', () {
      expect(types('password = os.environ["DB_PASSWORD"]'), isEmpty);
      expect(types('const password = process.env.DB_PASSWORD;'), isEmpty);
      expect(types('def login(username, password):\n    return check(password)'), isEmpty);
      expect(types('version 1.2.3.4 and uuid 123e4567-e89b-12d3-a456-426614174000'), isEmpty);
    });

    test('IBAN, phone, IP, passport, Russian/Uzbek names', () {
      expect(types('IBAN GB82 WEST 1234 5698 7654 32'), ['IBAN']);
      expect(types('call +998 90 123 45 67'), ['PHONE']);
      expect(types('server 10.20.30.40 and 8.8.8.8'), ['INTERNAL_IP']);
      expect(types('passport AA1234567'), ['PASSPORT']);
      expect(Detector(const DetectorConfig()).detect('клиент Иван Петров жалуется').single.value, 'Иван Петров');
      expect(Detector(const DetectorConfig()).detect('mijoz Aziz Rahimov').single.value, 'Aziz Rahimov');
    });

    test('keywords and allowlist', () {
      expect(types('Project Falcon launch', const DetectorConfig(keywords: ['Project Falcon'])), ['KEYWORD']);
      expect(types('mail noreply@anthropic.com', const DetectorConfig(allowlist: ['noreply@anthropic.com'])), isEmpty);
    });
  });

  group('masking', () {
    test('consistent reversible placeholders', () {
      final vault = Vault();
      final m = Masker(Policy.defaults(), vault);
      final r = MaskReport();
      final a = m.maskText('mail ali@bank.uz and again ali@bank.uz', r);
      expect(a, 'mail [EMAIL_1] and again [EMAIL_1]');
      expect(vault.restore('reply to [EMAIL_1]'), 'reply to ali@bank.uz');
      expect(r.counts['EMAIL'], 2);
    });

    test('block and redact actions', () {
      final p = Policy.defaults().copyWith(actions: {...Policy.defaults().actions, 'CARD': PolicyAction.block});
      final r = MaskReport();
      final m = Masker(p, Vault());
      m.maskText('card 4111111111111111', r);
      expect(r.blocked, isTrue);
      final r2 = MaskReport();
      expect(m.maskText('-----BEGIN PRIVATE KEY-----\nx\n-----END PRIVATE KEY-----', r2), '[REDACTED_PRIVATE_KEY]');
    });

    test('json body: masks content, keeps protocol fields and thinking', () {
      final m = Masker(Policy.defaults(), Vault());
      final body = {
        'model': 'claude-x',
        'messages': [
          {
            'role': 'user',
            'content': [
              {'type': 'text', 'text': 'email ali@bank.uz'},
              {'type': 'tool_result', 'tool_use_id': 'toolu_1', 'content': 'pwd: hunter22'},
            ],
          },
          {
            'role': 'assistant',
            'content': [
              {'type': 'thinking', 'thinking': 'ali@bank.uz', 'signature': 'sig'},
            ],
          },
        ],
      };
      final out = jsonEncode(m.maskJson(body, MaskReport()));
      expect(out, contains('[EMAIL_1]'));
      expect(out, contains('[PASSWORD_1]'));
      expect(out, contains('"thinking":"ali@bank.uz"'));
      expect(out, contains('toolu_1'));
    });
  });

  group('streaming', () {
    test('placeholder split across chunks', () {
      final v = Vault()..placeholderFor('PERSON', 'Ali Karimov');
      final r = StreamRestorer(v);
      final out = ['Hello [PER', 'SON_', '1], how', ' are [x] you'].map(r.push).join() + r.flush();
      expect(out, 'Hello Ali Karimov, how are [x] you');
    });

    test('json escaping inside tool input', () {
      final v = Vault()..placeholderFor('PASSWORD', 'p"a\\ss');
      final r = StreamRestorer(v, jsonEscaped: true);
      final out = r.push('{"pw": "[PASS') + r.push('WORD_1]"}') + r.flush();
      expect(jsonDecode(out), {'pw': 'p"a\\ss'});
    });
  });

  test('audit hash chain detects tampering', () async {
    final dir = await Directory.systemTemp.createTemp('audit');
    final log = AuditLog(File('${dir.path}/audit.jsonl'));
    for (var i = 0; i < 3; i++) {
      await log.append(
        user: 'u',
        endpoint: '/v1/messages',
        model: 'm',
        counts: {'EMAIL': i},
        actions: {'EMAIL': 'mask'},
        blocked: false,
        status: 200,
      );
    }
    expect(await log.verify(), -1);
    final lines = await log.file.readAsLines();
    lines[1] = lines[1].replaceFirst('"EMAIL":1', '"EMAIL":0');
    await log.file.writeAsString('${lines.join('\n')}\n');
    expect(await log.verify(), 1);
    await dir.delete(recursive: true);
  });

  test('end to end: built-in agent masks requests, restores tool input and answer', () async {
    final providerSaw = <Map<String, dynamic>>[];
    final fake = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    fake.listen((req) async {
      expect(req.headers.value('x-api-key'), 'real-key');
      expect(req.headers.value('anthropic-version'), '2026-10-21');
      final body = jsonDecode(await utf8.decoder.bind(req).join()) as Map<String, dynamic>;
      providerSaw.add(body);
      req.response.headers.contentType = ContentType('text', 'event-stream');
      void ev(Map<String, dynamic> j) => req.response.write('event: ${j['type']}\ndata: ${jsonEncode(j)}\n\n');
      ev({
        'type': 'message_start',
        'message': {
          'usage': {'input_tokens': 100},
        },
      });
      if (providerSaw.length == 1) {
        // First turn: ask to write a file using the placeholders it was given.
        final json = jsonEncode({'path': 'note.txt', 'content': 'Call [PERSON_1] at [EMAIL_1]'});
        ev({
          'type': 'content_block_start',
          'index': 0,
          'content_block': {'type': 'tool_use', 'id': 'toolu_1', 'name': 'write_file', 'input': {}},
        });
        ev({
          'type': 'content_block_delta',
          'index': 0,
          'delta': {'type': 'input_json_delta', 'partial_json': json.substring(0, 30)},
        });
        ev({
          'type': 'content_block_delta',
          'index': 0,
          'delta': {'type': 'input_json_delta', 'partial_json': json.substring(30)},
        });
        ev({'type': 'content_block_stop', 'index': 0});
        ev({
          'type': 'message_delta',
          'delta': {'stop_reason': 'tool_use'},
          'usage': {'output_tokens': 20},
        });
      } else {
        ev({
          'type': 'content_block_start',
          'index': 0,
          'content_block': {'type': 'text', 'text': ''},
        });
        ev({
          'type': 'content_block_delta',
          'index': 0,
          'delta': {'type': 'text_delta', 'text': 'Saved a note for [PER'},
        });
        ev({
          'type': 'content_block_delta',
          'index': 0,
          'delta': {'type': 'text_delta', 'text': 'SON_1].'},
        });
        ev({'type': 'content_block_stop', 'index': 0});
        ev({
          'type': 'message_delta',
          'delta': {'stop_reason': 'end_turn'},
          'usage': {'output_tokens': 5},
        });
      }
      ev({'type': 'message_stop'});
      await req.response.close();
    });

    final dir = await Directory.systemTemp.createTemp('agent');
    final gw = SecurityGateway(policy: Policy.defaults(), audit: AuditLog(File('${dir.path}/a.jsonl')));
    final events = <AgentEvent>[];
    final agent = Agent(
      api: AnthropicApi(apiKey: 'real-key', baseUrl: 'http://127.0.0.1:${fake.port}'),
      gateway: gw,
      tools: ToolSet(dir.path),
      emit: events.add,
      approve: (_, _) async => true,
    );
    await agent.run('Customer Ali Karimov (ali.karimov@bank.uz) asked for a callback.');

    final all = jsonEncode(providerSaw);
    expect(all, isNot(contains('Ali Karimov')));
    expect(all, isNot(contains('ali.karimov@bank.uz')));
    expect(all, contains('[PERSON_1]'));
    // The file on disk has the REAL values.
    expect(await File('${dir.path}/note.txt').readAsString(), 'Call Ali Karimov at ali.karimov@bank.uz');
    // The tool result sent back is masked again.
    final toolResult = jsonEncode((providerSaw[1]['messages'] as List).last);
    expect(toolResult, contains('tool_result'));
    expect(toolResult, isNot(contains('ali.karimov')));
    // The user sees the restored answer.
    final text = events.whereType<TextUpdate>().last.text;
    expect(text, 'Saved a note for Ali Karimov.');
    expect(gw.audit.events.length, 2);
    expect(await gw.audit.verify(), -1);

    await fake.close(force: true);
    await dir.delete(recursive: true);
  });

  group('tools', () {
    test('path confinement and deny list', () async {
      final dir = await Directory.systemTemp.createTemp('tools');
      await File('${dir.path}/.env').writeAsString('SECRET=1');
      await File('${dir.path}/a.dart').writeAsString('void main() {}\n');
      final t = ToolSet(dir.path);
      expect((await t.run('read_file', {'path': '.env'})).isError, isTrue);
      expect((await t.run('read_file', {'path': '../../etc/passwd'})).isError, isTrue);
      expect((await t.run('read_file', {'path': 'a.dart'})).text, contains('void main'));
      expect((await t.run('glob', {'pattern': '*.dart'})).text, 'a.dart');
      expect((await t.run('grep', {'pattern': 'main'})).text, 'a.dart:1: void main() {}');
      expect((await t.run('edit_file', {'path': 'a.dart', 'old_string': 'main', 'new_string': 'run'})).isError, isFalse);
      expect(await File('${dir.path}/a.dart').readAsString(), 'void run() {}\n');
      final bash = await t.run('bash', {'command': Platform.isWindows ? 'echo hi' : 'echo hi && pwd'});
      expect(bash.text, contains('hi'));
      await dir.delete(recursive: true);
    });

    test('glob translation', () {
      expect(ToolSet.globToRegExp('**/*.{ts,tsx}').hasMatch('src/a/b.tsx'), isTrue);
      expect(ToolSet.globToRegExp('**/*.dart').hasMatch('main.dart'), isTrue);
      expect(ToolSet.globToRegExp('src/*.dart').hasMatch('src/x/y.dart'), isFalse);
    });
  });
}
