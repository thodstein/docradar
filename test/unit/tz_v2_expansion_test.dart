import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:docradar/core/ai/ai_document_workflows.dart';
import 'package:docradar/core/ai/ai_orchestrator.dart';
import 'package:docradar/core/ai/ai_privacy_gate.dart';
import 'package:docradar/core/ai/reversible_pii_redactor.dart';
import 'package:docradar/core/archive/asn_service.dart';
import 'package:docradar/core/crypto/e2ee_v2.dart';
import 'package:docradar/core/database/app_database.dart';
import 'package:docradar/core/omnicore/omnicore_sdk.dart';
import 'package:docradar/core/power/power_models.dart';
import 'package:docradar/core/power/power_scheduler_service.dart';
import 'package:docradar/core/search/fuzzy_bm25_index.dart';
import 'package:docradar/core/telegram/tg_bridge_models.dart';
import 'package:docradar/core/telegram/tg_bridge_service.dart';
import 'package:docradar/data/models.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import '../support/repo_harness.dart';

class _FakeTgTransport implements TgBridgeTransport {
  final List<({TgTopicType topic, String fileName, Uint8List bytes})> sent = [];
  int? floodWaitOnce;

  @override
  Future<TgSendResult> sendEncryptedBlob({
    required TgTopicType topic,
    required String pseudonymizedFileName,
    required Uint8List cipherBytes,
  }) async {
    if (floodWaitOnce != null) {
      final w = floodWaitOnce!;
      floodWaitOnce = null;
      return TgSendResult(ok: false, floodWaitSeconds: w);
    }
    sent.add((
      topic: topic,
      fileName: pseudonymizedFileName,
      bytes: cipherBytes,
    ));
    return const TgSendResult(ok: true);
  }
}

void main() {
  group('OmniCore SDK Manifest', () {
    test('serializes docradar manifest contract with strict air-gap default', () {
      const m = OmniCoreManifest();
      final json = m.toJson();
      expect(json['module_id'], 'docradar');
      expect(json['crypto_namespace'], 'docradar');
      expect(json['privacy_default'], 'AIRGAPPED_LOCAL_ONLY');
      expect(
        json['telegram_topics'],
        containsAll([
          '#dr_sync_delta',
          '#dr_blobs_inbox',
          '#dr_on_demand',
          '#dr_control',
          '#dr_ai_brief',
        ]),
      );
      expect(json['hot_folders'], contains('Входящие_Сканы'));
    });

    test('falls back cleanly to standalone mode when host pipe is absent', () async {
      final client = OmniCoreClient(
        pipePath: r'\\.\pipe\docradar_nonexistent_test_pipe_9999',
      );
      final st = await client.probeAndRegister();
      expect(st.mode, OmniCoreMode.standaloneFallback);
      expect(st.isAttached, isFalse);
    });
  });

  group('Drift v5 -> v6 additive migration', () {
    test('creates all 8 TZ v2.0 tables and asn_number without data loss', () async {
      final dir = Directory.systemTemp.createTempSync('docradar_v6_mig_');
      addTearDown(() {
        try {
          dir.deleteSync(recursive: true);
        } catch (_) {}
      });
      final file = File(p.join(dir.path, 'vault.db'));
      var db = AppDatabase(NativeDatabase(file));
      expect(db.schemaVersion, 6);
      await db.customStatement(
        "INSERT INTO workspaces (id, name, hlc_updated_at, origin_device_id, updated_at) "
        "VALUES ('ws1', 'Работа', 'h1', 'dev1', 1)",
      );
      await db.customStatement(
        "INSERT INTO documents (id, workspace_id, doc_type, title, hlc_updated_at, origin_device_id, created_at, updated_at) "
        "VALUES ('d1', 'ws1', 'standard', 'Важный договор', 'h1', 'dev1', 1, 1)",
      );
      // Simulate a v5 database missing the new tables.
      for (final tbl in const [
        'ai_rag_messages',
        'ai_rag_sessions',
        'ai_document_insights',
        'ai_privacy_rules',
        'ai_providers',
        'tg_bridge_queue',
        'power_events_log',
        'power_schedules',
      ]) {
        await db.customStatement('DROP TABLE IF EXISTS $tbl');
      }
      await db.customStatement('PRAGMA user_version = 5');
      await db.close();

      db = AppDatabase(NativeDatabase(file));
      addTearDown(db.close);
      final tables = (await db
              .customSelect("SELECT name FROM sqlite_master WHERE type='table'")
              .get())
          .map((r) => r.data['name'] as String)
          .toSet();
      expect(
        tables,
        containsAll([
          'power_schedules',
          'power_events_log',
          'tg_bridge_queue',
          'ai_providers',
          'ai_privacy_rules',
          'ai_document_insights',
          'ai_rag_sessions',
          'ai_rag_messages',
        ]),
      );
      final doc = await (db.select(db.documents)
            ..where((t) => t.id.equals('d1')))
          .getSingle();
      expect(doc.title, 'Важный договор');
      expect(doc.asnNumber, isNull);
    });
  });

  group('P1 Autonomous Power Scheduler', () {
    test('computes next wake, enforces BatteryGuard, UserActivityGuard and cap', () async {
      final db = AppDatabase.memory();
      addTearDown(db.close);
      final svc = PowerSchedulerService(db: db);

      final sched = await svc.saveSchedule(
        triggerMode: PowerTriggerMode.interval,
        cronOrTimeExpression: '4',
        activeDurationMinutes: 60,
        completionPolicy: PowerCompletionPolicy.waitTasksWithCap,
        targetPowerState: TargetPowerState.hibernate,
      );
      final now = DateTime.utc(2026, 12, 29, 9, 0);
      expect(
        PowerSchedulerService.computeNextWakeUtc(sched, now),
        DateTime.utc(2026, 12, 29, 13, 0),
      );

      final weekday = await svc.saveSchedule(
        triggerMode: PowerTriggerMode.dailyWeekdays,
        cronOrTimeExpression: '08:55',
      );
      expect(
        PowerSchedulerService.computeNextWakeUtc(weekday, now),
        isNotNull,
      );

      await svc.startWindow(sched, nowUtc: now);
      expect(svc.window.active, isTrue);

      // Still inside active window.
      final d0 = await svc.evaluateTick(
        nowUtc: now.add(const Duration(minutes: 30)),
        batteryOverride: const BatteryStatus(
          hasBattery: true,
          onAcPower: true,
          percent: 80,
        ),
      );
      expect(d0.action, PowerTickAction.none);

      // Expired window + background tasks -> held inside 30 min overrun cap.
      final d1 = await svc.evaluateTick(
        nowUtc: now.add(const Duration(minutes: 70)),
        hasBackgroundTasks: true,
        batteryOverride: const BatteryStatus(
          hasBattery: true,
          onAcPower: true,
          percent: 80,
        ),
      );
      expect(d1.action, PowerTickAction.none);

      // Expired window + active user -> 60s countdown warning.
      final d2 = await svc.evaluateTick(
        nowUtc: now.add(const Duration(minutes: 95)),
        hasBackgroundTasks: false,
        idleOverride: const Duration(seconds: 20),
        batteryOverride: const BatteryStatus(
          hasBattery: true,
          onAcPower: true,
          percent: 80,
        ),
      );
      expect(d2.action, PowerTickAction.countdownWarning);
      expect(d2.countdownSeconds, 60);

      // 61s later with no cancel -> enters target power state.
      final d3 = await svc.evaluateTick(
        nowUtc: now.add(const Duration(minutes: 96, seconds: 1)),
        idleOverride: const Duration(seconds: 20),
        batteryOverride: const BatteryStatus(
          hasBattery: true,
          onAcPower: true,
          percent: 80,
        ),
      );
      expect(d3.action, PowerTickAction.enterPowerState);
      expect(d3.targetState, TargetPowerState.hibernate);

      // BatteryGuard < 20% off AC -> immediate S4 regardless of window state.
      await svc.startWindow(sched, nowUtc: now);
      final d4 = await svc.evaluateTick(
        nowUtc: now.add(const Duration(minutes: 5)),
        batteryOverride: const BatteryStatus(
          hasBattery: true,
          onAcPower: false,
          percent: 14,
        ),
      );
      expect(d4.action, PowerTickAction.batteryEmergencyHibernate);
      expect(d4.targetState, TargetPowerState.hibernate);

      final events = await svc.recentEvents();
      expect(
        events.map((e) => e.eventType),
        containsAll(['WAKE_TRIGGERED', 'SLEEP_EXECUTED', 'BATTERY_LOW']),
      );
    });
  });

  group('P1 Autonomous Power Scheduler auto-trigger', () {
    test('isDue fires for time-of-day, one-shot and interval schedules', () async {
      final db = AppDatabase.memory();
      addTearDown(db.close);
      final svc = PowerSchedulerService(db: db);
      final oneShot = await svc.saveSchedule(
        triggerMode: PowerTriggerMode.oneShot,
        cronOrTimeExpression: '2030-01-01T10:00:00Z',
      );
      final before = DateTime.utc(2030, 1, 1, 9, 59, 30);
      final after = DateTime.utc(2030, 1, 1, 10, 0, 10);
      expect(
        PowerSchedulerService.isDue(
          oneShot,
          lastCheckUtc: before.subtract(const Duration(seconds: 30)),
          nowUtc: before,
        ),
        isFalse,
      );
      expect(
        PowerSchedulerService.isDue(oneShot, lastCheckUtc: before, nowUtc: after),
        isTrue,
      );

      final interval = await svc.saveSchedule(
        triggerMode: PowerTriggerMode.interval,
        cronOrTimeExpression: '2',
      );
      final start = DateTime.utc(2030, 1, 1, 8);
      expect(
        PowerSchedulerService.isDue(
          interval,
          lastCheckUtc: start,
          nowUtc: start.add(const Duration(hours: 1, minutes: 59)),
          lastStartUtc: start,
        ),
        isFalse,
      );
      expect(
        PowerSchedulerService.isDue(
          interval,
          lastCheckUtc: start,
          nowUtc: start.add(const Duration(hours: 2)),
          lastStartUtc: start,
        ),
        isTrue,
      );
      final disabled = await svc.saveSchedule(
        triggerMode: PowerTriggerMode.oneShot,
        cronOrTimeExpression: '2030-01-01T10:00:00Z',
        isEnabled: false,
      );
      expect(
        PowerSchedulerService.isDue(
          disabled,
          lastCheckUtc: before,
          nowUtc: after,
        ),
        isFalse,
      );
    });
  });

  group('P2 Hardened E2EE v2', () {
    test('XChaCha20-Poly1305 pads to 64 KiB, round-trips and rejects tamper', () async {
      final key = Uint8List.fromList(List<int>.generate(32, (i) => i + 11));
      final plain = Uint8List.fromList(utf8.encode('Секретный скан PDF'));
      final cipher = await E2eeV2Engine.encryptTgPayload(plain, key);
      // [24B nonce][16B tag][exact multiple of 64 KiB]
      expect((cipher.length - 40) % E2eeV2Engine.blockSize, 0);
      expect(await E2eeV2Engine.decryptTgPayload(cipher, key), plain);

      final tampered = Uint8List.fromList(cipher)..[cipher.length - 1] ^= 0xFF;
      expect(
        () => E2eeV2Engine.decryptTgPayload(tampered, key),
        throwsA(anything),
      );

      final masked = E2eeV2Engine.pseudonymizeBlobName('doc-123', key);
      expect(masked, matches(RegExp(r'^dr_[0-9a-f]{24}\.bin$')));
      expect(masked, isNot(contains('doc-123')));
    });

    test('Ed25519 SignedControlPacket & AntiReplayVerifier block replay/skew', () async {
      final seed = Uint8List.fromList(List<int>.generate(32, (i) => 255 - i));
      final kp = await E2eeV2Engine.deriveControlKeyPair(seed);
      final pub = await kp.extractPublicKey();
      final verifier = AntiReplayVerifier();
      final now = DateTime.utc(2026, 12, 29, 12, 0);

      final pkt1 = await E2eeV2Engine.signControlCommand(
        command: 'sleep',
        seqNo: 1,
        keyPair: kp,
        timestampUtc: now,
      );
      expect((await verifier.verify(pkt1, publicKey: pub, nowUtc: now)).ok, isTrue);

      // Replay with same seqNo is rejected.
      final replay = await verifier.verify(pkt1, publicKey: pub, nowUtc: now);
      expect(replay.ok, isFalse);
      expect(replay.reason, 'replay_detected');

      // Clock skew > 300s is rejected.
      final stale = await E2eeV2Engine.signControlCommand(
        command: 'wake',
        seqNo: 2,
        keyPair: kp,
        timestampUtc: now.subtract(const Duration(seconds: 600)),
      );
      final skewRes = await verifier.verify(stale, publicKey: pub, nowUtc: now);
      expect(skewRes.ok, isFalse);
      expect(skewRes.reason, 'timestamp_skew_exceeded');
    });

    test('K_AI_SECRETS encrypt/decrypt and Zeroize scrub buffers', () async {
      final key = Uint8List.fromList(List<int>.generate(32, (i) => i * 3 + 1));
      final enc = await E2eeV2Engine.encryptAiSecret('AIzaSySecretKey', key);
      expect(await E2eeV2Engine.decryptAiSecret(enc, key), 'AIzaSySecretKey');
      Zeroize.bytes(key);
      expect(key.every((b) => b == 0), isTrue);
    });
  });

  group('P3 Telegram E2EE Bridge', () {
    test('chunks payloads, handles FLOOD_WAIT and sends pseudonymized blobs', () async {
      final data = Uint8List.fromList(List<int>.generate(5000, (i) => i % 256));
      final chunks = TgChunker.split(
        data,
        transferId: 't1',
        maxChunkBytes: 1200,
      );
      expect(chunks.length, 5);
      expect(TgChunker.reassemble(chunks.reversed.toList()), data);

      final db = AppDatabase.memory();
      addTearDown(db.close);
      final bridge = TgBridgeService(db: db);
      final key = Uint8List.fromList(List<int>.generate(32, (i) => i + 7));
      final salt = Uint8List.fromList(utf8.encode('vault-salt'));

      await bridge.enqueuePayload(
        topic: TgTopicType.blobInbox,
        plainBytes: utf8.encode('Конфиденциальный акт МЧС'),
        tgPayloadKey32: key,
        fileNameSalt: salt,
      );
      expect((await bridge.stats()).pending, 1);

      final transport = _FakeTgTransport()..floodWaitOnce = 3;
      final r1 = await bridge.flushQueue(
        transport: transport,
        fileNameSalt: salt,
      );
      expect(r1.deferred, 1);
      expect(r1.sent, 0);

      // Next flush succeeds only after wait window expires.
      bridge.rateLimiter.handleFloodWait(
        TgTopicType.blobInbox,
        1,
        nowUtc: DateTime.now().toUtc().subtract(const Duration(seconds: 5)),
      );
      final r2 = await bridge.flushQueue(
        transport: transport,
        fileNameSalt: salt,
      );
      expect(r2.sent, 1);
      expect(transport.sent.single.fileName, matches(RegExp(r'^dr_[0-9a-f]{24}\.bin$')));
      expect(
        utf8.decode(transport.sent.single.bytes, allowMalformed: true),
        isNot(contains('МЧС')),
      );
    });
  });

  group('P4 ASN, QR separators & Fuzzy BM25', () {
    test('assigns sequential ASN, builds separator PDF and splits batches', () async {
      final h = await openTestRepo();
      addTearDown(h.dispose);
      final d1 = await h.repo.createDocument(
        const DocumentDraft(docType: 'standard', title: 'Акт 1'),
      );
      final d2 = await h.repo.createDocument(
        const DocumentDraft(docType: 'standard', title: 'Акт 2'),
      );
      expect(await AsnService.assignNextAsn(h.db, d1.id), 1);
      expect(await AsnService.assignNextAsn(h.db, d2.id), 2);
      expect(AsnService.formatAsn(2), 'ASN-0002');
      expect(AsnService.isSeparatorQr('DOCRADAR:SEPARATOR'), isTrue);
      expect(AsnService.parseAsnFromQr('DOCRADAR:ASN:0042'), 42);

      final batches = AsnService.splitBatchBySeparators<String>(
        ['p1', 'p2', 'SEP', 'p3', 'SEP', 'p4'],
        (s) => s == 'SEP',
      );
      expect(batches, [
        ['p1', 'p2'],
        ['p3'],
        ['p4'],
      ]);

      final pdf = await AsnService.buildQrSeparatorPdf(startAsn: 10, count: 2);
      expect(ascii.decode(pdf.take(4).toList()), '%PDF');
    });

    test('FuzzyBm25Index matches OCR typos with ASN and page number', () {
      final idx = FuzzyBm25Index.build(const [
        FuzzySearchDocument(
          id: 'doc-mchs',
          title: 'Предписание МЧС № 42',
          asnNumber: 42,
          pages: [
            'Титульный лист объекта защиты',
            'Выявлены нарушения пожарной безопасности, срок устранения 15 дней.',
          ],
        ),
        FuzzySearchDocument(
          id: 'doc-car',
          title: 'Полис ОСАГО',
          asnNumber: 7,
          pages: ['Страхование автомобиля на 1 год.'],
        ),
      ]);
      // Typo: "предлисание" instead of "предписание", "нарушеня"
      final hits = idx.search('предлисание нарушеня');
      expect(hits, isNotEmpty);
      expect(hits.first.documentId, 'doc-mchs');
      expect(hits.first.asnNumber, 42);
    });
  });

  group('P5 Hybrid AI Orchestrator, Privacy Gate & PII Redactor', () {
    test('ReversiblePiiRedactor masks Russian PII and losslessly rehydrates', () {
      const sample =
          'Договор с ООО «АльфаСтрой», директор Иванов Иван Иванович, '
          'ИНН 7701234567, СНИЛС 123-456-789 01, тел. +7 (999) 123-45-67, '
          'email test@example.ru, код проекта СЕКРЕТ-99.';
      final session = ReversiblePiiRedactor.redact(
        sample,
        customTerms: const ['СЕКРЕТ-99'],
      );
      expect(session.redactedText, isNot(contains('Иванов Иван Иванович')));
      expect(session.redactedText, isNot(contains('ООО «АльфаСтрой»')));
      expect(session.redactedText, isNot(contains('7701234567')));
      expect(session.redactedText, isNot(contains('123-456-789 01')));
      expect(session.redactedText, isNot(contains('test@example.ru')));
      expect(session.redactedText, isNot(contains('СЕКРЕТ-99')));
      expect(session.replacementCount, greaterThanOrEqualTo(6));

      expect(session.rehydrate(session.redactedText), sample);
      session.zeroize();
      expect(session.replacementCount, 0);
    });

    test('AIRGAPPED_LOCAL_ONLY blocks cloud providers with 0 HTTP calls', () async {
      final h = await openTestRepo();
      addTearDown(h.dispose);
      final aiKey = Uint8List.fromList(List<int>.generate(32, (i) => i + 3));
      var httpCalls = 0;
      final orch = AiOrchestrator(
        db: h.db,
        aiSecretsKeyProvider: () => aiKey,
        httpPost: (uri, headers, body, timeout) async {
          httpCalls++;
          return (status: 200, body: '{}');
        },
      );
      await orch.saveProvider(
        name: 'Gemini Cloud',
        providerType: 'gemini_free',
        endpointOrBotUsername: 'https://generativelanguage.googleapis.com/v1beta',
        modelId: 'gemini-2.0-flash',
        apiKeyPlaintext: 'fake-key',
        allowRedactedCloud: true,
        priorityOrder: 1,
      );

      await expectLater(
        orch.complete(
          tier: AiPrivacyTier.airgappedLocalOnly,
          systemPrompt: 'sys',
          userPrompt: 'Секретный текст',
        ),
        throwsA(isA<SecurityBreachException>()),
      );
      expect(httpCalls, 0);
    });

    test('Gemini 429 fails over to Groq with PII redaction and workflows persist', () async {
      final h = await openTestRepo();
      addTearDown(h.dispose);
      final aiKey = Uint8List.fromList(List<int>.generate(32, (i) => i + 9));
      final calledHosts = <String>[];
      final orch = AiOrchestrator(
        db: h.db,
        aiSecretsKeyProvider: () => aiKey,
        httpPost: (uri, headers, body, timeout) async {
          calledHosts.add(uri.host);
          if (uri.host.contains('googleapis')) {
            return (status: 429, body: '{"error":"rate_limit"}');
          }
          // Verify PII was redacted before leaving to Groq.
          expect(body, isNot(contains('Иванов Иван Иванович')));
          final reply = jsonEncode({
            'choices': [
              {
                'message': {
                  'content': jsonEncode({
                    'summary_ru': 'Предписание для [ФИО_1].',
                    'deadlines': [
                      {
                        'label': 'Устранить нарушения',
                        'kind': 'preclusive',
                        'date_iso': '2027-02-01',
                      },
                    ],
                    'risks': [
                      {
                        'severity': 'high',
                        'clause': 'ст. 20.4 КоАП',
                        'description': 'Штраф за нарушение ПБ',
                      },
                    ],
                  }),
                },
              },
            ],
          });
          return (status: 200, body: reply);
        },
      );
      await orch.saveProvider(
        name: 'Gemini',
        providerType: 'gemini_free',
        endpointOrBotUsername: 'https://generativelanguage.googleapis.com/v1beta',
        modelId: 'gemini-2.0-flash',
        apiKeyPlaintext: 'k1',
        allowRedactedCloud: true,
        priorityOrder: 10,
      );
      await orch.saveProvider(
        name: 'Groq',
        providerType: 'openai_compat',
        endpointOrBotUsername: 'https://api.groq.com/openai/v1',
        modelId: 'llama-3.3-70b-versatile',
        apiKeyPlaintext: 'k2',
        allowRedactedCloud: true,
        priorityOrder: 20,
      );

      final gate = AiPrivacyGate(db: h.db);
      final doc = await h.repo.createDocument(
        const DocumentDraft(docType: 'prescription', title: 'Предписание МЧС'),
      );
      await gate.setRule(
        scopeType: 'DOCUMENT',
        scopeId: doc.id,
        tier: AiPrivacyTier.piiRedactedCloud,
      );

      final wf = AiDocumentWorkflows(
        db: h.db,
        orchestrator: orch,
        privacyGate: gate,
      );
      final insight = await wf.inspectDocument(
        view: doc,
        ocrText: 'Ответственный: Иванов Иван Иванович. Устранить нарушения.',
      );
      expect(calledHosts, ['generativelanguage.googleapis.com', 'api.groq.com']);
      expect(insight.summaryRu, contains('Иванов Иван Иванович'));
      expect(insight.extractedDeadlinesJson, contains('preclusive'));
      expect(insight.extractedRisksJson, contains('20.4'));
    });

    test('Persistent RAG chat stores session/messages and cites ASN & page', () async {
      final h = await openTestRepo();
      addTearDown(h.dispose);
      final aiKey = Uint8List.fromList(List<int>.generate(32, (i) => i + 5));
      final orch = AiOrchestrator(
        db: h.db,
        aiSecretsKeyProvider: () => aiKey,
        httpPost: (uri, headers, body, timeout) async {
          final reply = jsonEncode({
            'message': {
              'content': jsonEncode({
                'answer': 'Согласно ASN-0001, стр. 2 срок составляет 10 дней.',
                'cited': [
                  {'doc_id': (await h.repo.loadAllViews()).first.id, 'page': 2},
                ],
              }),
            },
          });
          return (status: 200, body: reply);
        },
      );
      await orch.saveProvider(
        name: 'Local Ollama',
        providerType: 'local_ollama',
        endpointOrBotUsername: 'http://127.0.0.1:11434',
        modelId: 'qwen2.5:7b',
        priorityOrder: 1,
      );
      final doc = await h.repo.createDocument(
        const DocumentDraft(docType: 'prescription', title: 'Акт проверки'),
      );
      await AsnService.assignNextAsn(h.db, doc.id);
      final reloaded = (await h.repo.loadAllViews()).first;

      final wf = AiDocumentWorkflows(
        db: h.db,
        orchestrator: orch,
        privacyGate: AiPrivacyGate(db: h.db),
      );
      final res = await wf.askRagChat(
        question: 'Какой срок в акте проверки?',
        docs: [reloaded],
        readOcr: (_) async => 'Обложка\fСрок устранения 10 дней.',
      );
      expect(res.citations.single.asnNumber, 1);
      expect(res.citations.single.pageNumber, 2);
      expect((await wf.listRagSessions()).length, 1);
      expect((await wf.loadRagMessages(res.sessionId)).length, 2);
    });
  });
}
