import 'dart:convert';
import 'dart:io';

import 'package:cryptography/cryptography.dart';
import 'package:docradar/core/archive/auto_router/ai_document_router.dart';
import 'package:docradar/core/documents/smart_renamer.dart';
import 'package:docradar/data/models.dart';
import 'package:docradar/features/dossiers/domain/inspection_checklist.dart';
import 'package:docradar/services/destruction_act_service.dart';
import 'package:docradar/services/sync/sync_remote_store.dart';
import 'package:docradar/services/update_models.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/repo_harness.dart';

void main() {
  group('Ed25519 UpdateSignatureVerifier', () {
    test('signs, verifies and rejects tampered manifest payload', () async {
      final algorithm = Ed25519();
      final keyPair = await algorithm.newKeyPair();
      final pubKey = await keyPair.extractPublicKey();

      final files = {
        'windows': UpdateFileSpec(
          fileName: 'DocRadar-Windows-2.0.0.zip',
          sha256: 'a' * 64,
          sizeBytes: 1024,
        ),
      };
      final manifest = UpdateManifest(
        version: '2.0.0',
        buildNumber: 22,
        files: files,
      );
      final sig = await UpdateSignatureVerifier.signManifest(
        manifest,
        keyPair: keyPair,
      );
      final signed = UpdateManifest(
        version: manifest.version,
        buildNumber: manifest.buildNumber,
        files: manifest.files,
        ed25519Signature: sig,
      );
      expect(
        await UpdateSignatureVerifier.verifyManifest(
          signed,
          publicKeyBytes: pubKey.bytes,
        ),
        isTrue,
      );

      final tampered = UpdateManifest(
        version: '2.0.1',
        buildNumber: 23,
        files: manifest.files,
        ed25519Signature: sig,
      );
      expect(
        await UpdateSignatureVerifier.verifyManifest(
          tampered,
          publicKeyBytes: pubKey.bytes,
        ),
        isFalse,
      );
    });
  });

  group('WebDavSyncStore.runDiagnostic', () {
    test('runs PROPFIND -> MKCOL -> PUT/GET -> DELETE against local server', () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      final storage = <String, List<int>>{};
      server.listen((req) async {
        final path = req.uri.path;
        if (req.method == 'PROPFIND') {
          req.response
            ..statusCode = 207
            ..headers.contentType = ContentType('application', 'xml')
            ..write(
              '<?xml version="1.0"?><d:multistatus xmlns:d="DAV:"><d:response><d:href>$path</d:href><d:propstat><d:prop><d:resourcetype><d:collection/></d:resourcetype></d:prop><d:status>HTTP/1.1 200 OK</d:status></d:propstat></d:response></d:multistatus>',
            );
        } else if (req.method == 'MKCOL') {
          req.response.statusCode = 201;
        } else if (req.method == 'PUT') {
          final chunks = <int>[];
          await for (final c in req) {
            chunks.addAll(c);
          }
          storage[path] = chunks;
          req.response.statusCode = 201;
        } else if (req.method == 'GET') {
          final data = storage[path];
          if (data == null) {
            req.response.statusCode = 404;
          } else {
            req.response
              ..statusCode = 200
              ..add(data);
          }
        } else if (req.method == 'DELETE') {
          storage.remove(path);
          req.response.statusCode = 204;
        } else {
          req.response.statusCode = 200;
        }
        await req.response.close();
      });
      try {
        final store = WebDavSyncStore(
          url: 'http://127.0.0.1:${server.port}/dav',
          user: '',
          password: '',
          folder: 'docradar-sync',
        );
        final report = await store.runDiagnostic();
        expect(report.ok, isTrue, reason: report.steps.map((s) => '${s.name}: ${s.message}').join('; '));
        expect(report.steps.length, greaterThanOrEqualTo(4));
      } finally {
        await server.close(force: true);
      }
    });
  });

  group('AiDocumentRouter Ollama pull & offline RAG', () {
    test('pullOllamaModel calls /api/pull and askDocuments filters cited_ids', () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      String? lastPath;
      String? lastUserPrompt;
      server.listen((req) async {
        lastPath = req.uri.path;
        final body = await utf8.decoder.bind(req).join();
        if (req.uri.path == '/api/pull') {
          req.response
            ..statusCode = 200
            ..write('{"status":"success"}');
        } else if (req.uri.path == '/api/chat') {
          final parsed = jsonDecode(body) as Map<String, dynamic>;
          final msgs = (parsed['messages'] as List).cast<Map<String, dynamic>>();
          lastUserPrompt = msgs.last['content']?.toString();
          final reply = jsonEncode({
            'message': {
              'content': jsonEncode({
                'answer': 'Срок устранения — 15 дней.',
                'cited_ids': ['doc-1', 'hallucinated-999'],
              }),
            },
          });
          req.response
            ..statusCode = 200
            ..headers.contentType = ContentType.json
            ..write(reply);
        } else {
          req.response.statusCode = 404;
        }
        await req.response.close();
      });
      try {
        final router = AiDocumentRouter();
        final cfg = AiRoutingConfig(
          mode: 'local',
          localPreset: 'ollama',
          baseUrl: 'http://127.0.0.1:${server.port}',
          model: 'qwen2.5:3b',
          redactPii: true,
        );
        final pulled = await router.pullOllamaModel(cfg, 'qwen2.5:3b');
        expect(pulled.ok, isTrue);
        expect(lastPath, '/api/pull');

        final qa = await router.askDocuments(
          config: cfg,
          question: 'Какой срок для ИНН 7701234567?',
          contexts: const [
            (
              id: 'doc-1',
              title: 'Предписание МЧС',
              snippet: 'ИНН 7701234567. Устранить в течение 15 дней.',
            ),
          ],
        );
        expect(qa, isNotNull);
        expect(qa!.answer, contains('15 дней'));
        expect(qa.citedIds, ['doc-1']);
        expect(lastUserPrompt, isNot(contains('7701234567')));
      } finally {
        await server.close(force: true);
      }
    });
  });

  group('InspectionChecklist, SmartRenamer & DestructionActService', () {
    test('evaluates checklist, formats template and builds PDF & CSV', () async {
      final harness = await openTestRepo();
      try {
        final doc1 = await harness.repo.createDocument(
          DocumentDraft(
            docType: 'prescription',
            title: 'Предписание МЧС по ПБ',
            docNumber: '42',
            issuer: 'МЧС России',
            category: 'Пожарная безопасность',
            ownerName: 'Иванов И.И.',
            issueDate: DateTime(2025, 3, 10),
            dueDate: DateTime(2099, 1, 1),
            retentionUntil: DateTime(2020, 1, 1),
          ),
        );
        final doc2 = await harness.repo.createDocument(
          DocumentDraft(
            docType: 'standard',
            title: 'Приказ о назначении ответственного за ПБ',
            issueDate: DateTime(2025, 2, 1),
          ),
        );
        final views = await harness.repo.loadAllViews(includeDeleted: false);
        expect(views.map((v) => v.id), containsAll([doc1.id, doc2.id]));

        final mchs = InspectionChecklist.builtIn.first;
        final eval = mchs.evaluate(views);
        expect(eval.okCount, greaterThanOrEqualTo(2));
        expect(eval.missingCount, greaterThanOrEqualTo(1));
        expect(eval.matchedDocumentIds, contains(doc1.id));

        final v1 = views.firstWhere((v) => v.id == doc1.id);
        final renamed = SmartRenamer.format(
          v1,
          '{year}-{month} · {doc_type} · {issuer} №{doc_number}',
        );
        expect(renamed, contains('2025-03'));
        expect(renamed, contains('Предписание'));
        expect(renamed, contains('42'));

        final v2 = views.firstWhere((v) => v.id == doc2.id);
        final cleanEmpty = SmartRenamer.format(
          v2,
          '{doc_type} №{doc_number} ({issuer})',
        );
        expect(cleanEmpty, isNot(contains('()')));
        expect(cleanEmpty, isNot(contains('№')));

        final fontFile = File('assets/fonts/Roboto-Regular.ttf');
        final pdfBytes = await DestructionActService.buildPdf(
          views,
          ttfFontBytes: fontFile.existsSync()
              ? fontFile.readAsBytesSync()
              : null,
          organization: 'ООО Тест',
          actNumber: '2026-01',
        );
        expect(pdfBytes.length, greaterThan(500));
        expect(ascii.decode(pdfBytes.take(4).toList()), '%PDF');

        final csv = DestructionActService.buildCsv(views);
        expect(csv, contains('Предписание МЧС'));
      } finally {
        await harness.dispose();
      }
    });
  });
}
