import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../app/scope.dart';
import '../../core/ai/ai_document_workflows.dart';
import '../../core/database/app_database.dart';

Future<void> showAiVaultQaDialog(
  BuildContext context, {
  required List<({String id, String title, String snippet})> contexts,
  String? heading,
  bool preferPersistentRag = true,
}) async {
  await showDialog<void>(
    context: context,
    builder: (_) => AiVaultQaDialog(
      contexts: contexts,
      heading: heading,
      preferPersistentRag: preferPersistentRag,
    ),
  );
}

/// Local AI Vault Q&A dialog supporting two seamless modes:
/// - **Persistent RAG chat** (`ai_rag_sessions` / `ai_rag_messages` backed by
///   `FuzzyBm25Index`, `AiPrivacyGate`, `ReversiblePiiRedactor` and clickable
///   `[ASN-xxxx, стр. N]` citation chips) when any `AiOrchestrator` provider is
///   configured;
/// - **Quick single-turn question** via the legacy `AiDocumentRouter` config.
class AiVaultQaDialog extends StatefulWidget {
  const AiVaultQaDialog({
    super.key,
    required this.contexts,
    this.heading,
    this.preferPersistentRag = true,
  });

  final List<({String id, String title, String snippet})> contexts;
  final String? heading;
  final bool preferPersistentRag;

  @override
  State<AiVaultQaDialog> createState() => _AiVaultQaDialogState();
}

class _AiVaultQaDialogState extends State<AiVaultQaDialog> {
  final _questionCtrl = TextEditingController();
  bool _loaded = false;
  bool _busy = false;
  bool _hasOrchestrator = false;
  bool _ragMode = false;

  // Quick mode state
  String? _answer;
  List<String> _citedIds = const [];

  // Persistent RAG mode state
  List<AiRagSessionRow> _sessions = const [];
  String? _activeSessionId;
  List<AiRagMessageRow> _messages = const [];

  String? _error;

  static const _quickPrompts = [
    'Дай краткую выжимку документов',
    'Какие сроки, даты и штрафы указаны?',
    'Перечисли ключевые обязанности и требования',
    'Какие риски или противоречия есть?',
  ];

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_loaded) {
      _loaded = true;
      _init();
    }
  }

  Future<void> _init() async {
    final c = AppScope.read(context);
    if (!c.isUnlocked) return;
    final providers = await c.listAiProviders();
    final hasEnabled = providers.any((p) => p.isEnabled == 1);
    final sessions = await c.listRagSessions();
    List<AiRagMessageRow> msgs = const [];
    final initialSession = sessions.isNotEmpty ? sessions.first.id : null;
    if (initialSession != null) {
      msgs = await c.loadRagMessages(initialSession);
    }
    if (!mounted) return;
    setState(() {
      _hasOrchestrator = hasEnabled;
      _ragMode =
          hasEnabled && (widget.preferPersistentRag || widget.contexts.isEmpty);
      _sessions = sessions;
      _activeSessionId = initialSession;
      _messages = msgs;
    });
  }

  Future<void> _selectSession(String? id) async {
    final c = AppScope.read(context);
    final msgs = id == null ? const <AiRagMessageRow>[] : await c.loadRagMessages(id);
    if (!mounted) return;
    setState(() {
      _activeSessionId = id;
      _messages = msgs;
      _error = null;
    });
  }

  Future<void> _deleteActiveSession() async {
    final id = _activeSessionId;
    if (id == null) return;
    final c = AppScope.read(context);
    await c.deleteRagSession(id);
    final sessions = await c.listRagSessions();
    if (!mounted) return;
    final nextId = sessions.isNotEmpty ? sessions.first.id : null;
    final msgs = nextId == null
        ? const <AiRagMessageRow>[]
        : await c.loadRagMessages(nextId);
    if (!mounted) return;
    setState(() {
      _sessions = sessions;
      _activeSessionId = nextId;
      _messages = msgs;
    });
  }

  @override
  void dispose() {
    _questionCtrl.dispose();
    super.dispose();
  }

  Future<void> _ask([String? preset]) async {
    final q = (preset ?? _questionCtrl.text).trim();
    if (q.isEmpty || _busy) return;
    if (preset != null) _questionCtrl.text = preset;
    final controller = AppScope.read(context);

    if (_ragMode) {
      setState(() {
        _busy = true;
        _error = null;
      });
      try {
        final res = await controller.sendRagMessage(
          sessionId: _activeSessionId,
          question: q,
        );
        final sessions = await controller.listRagSessions();
        final msgs = await controller.loadRagMessages(res.sessionId);
        if (!mounted) return;
        _questionCtrl.clear();
        setState(() {
          _busy = false;
          _sessions = sessions;
          _activeSessionId = res.sessionId;
          _messages = msgs;
        });
      } catch (e) {
        if (!mounted) return;
        setState(() {
          _busy = false;
          _error = '$e';
        });
      }
      return;
    }

    final cfg = controller.currentAiRoutingConfig;
    if (!cfg.isEnabled) {
      setState(() {
        _error =
            'ИИ выключен. Включите локальный ИИ (Ollama/LM Studio) или добавьте провайдера в «Гибридный AI-оркестратор» в разделе «Автосортировка и правила».';
      });
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
      _answer = null;
      _citedIds = const [];
    });
    final res = await controller.aiRouter.askDocuments(
      config: cfg,
      question: q,
      contexts: widget.contexts,
    );
    if (!mounted) return;
    setState(() {
      _busy = false;
      if (res == null) {
        _error =
            'Не удалось получить ответ от ИИ. Проверьте доступность модели и адрес сервера.';
      } else {
        _answer = res.answer;
        _citedIds = res.citedIds;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final byId = {for (final c in widget.contexts) c.id: c.title};
    return AlertDialog(
      title: Row(
        children: [
          const Icon(Icons.psychology_outlined),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              widget.heading ?? 'Спросить ИИ по документам',
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
      content: SizedBox(
        width: 680,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              if (_hasOrchestrator) ...[
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    ChoiceChip(
                      key: const Key('ai-qa-mode-rag'),
                      label: const Text('RAG-чат с историей'),
                      selected: _ragMode,
                      onSelected: (_) => setState(() {
                        _ragMode = true;
                        _error = null;
                      }),
                    ),
                    if (widget.contexts.isNotEmpty)
                      ChoiceChip(
                        key: const Key('ai-qa-mode-quick'),
                        label: const Text('Быстрый вопрос'),
                        selected: !_ragMode,
                        onSelected: (_) => setState(() {
                          _ragMode = false;
                          _error = null;
                        }),
                      ),
                  ],
                ),
                const SizedBox(height: 10),
              ],
              if (_ragMode) ...[
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      ActionChip(
                        key: const Key('ai-rag-new-session-btn'),
                        avatar: const Icon(Icons.add_rounded, size: 15),
                        label: const Text('Новый чат'),
                        visualDensity: VisualDensity.compact,
                        onPressed: _busy ? null : () => _selectSession(null),
                      ),
                      const SizedBox(width: 6),
                      for (final s in _sessions.take(10))
                        Padding(
                          padding: const EdgeInsets.only(right: 6),
                          child: ChoiceChip(
                            label: Text(
                              s.title,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontSize: 12),
                            ),
                            selected: _activeSessionId == s.id,
                            visualDensity: VisualDensity.compact,
                            onSelected: _busy
                                ? null
                                : (_) => _selectSession(s.id),
                          ),
                        ),
                      if (_activeSessionId != null)
                        IconButton(
                          tooltip: 'Удалить чат',
                          iconSize: 18,
                          onPressed: _busy ? null : _deleteActiveSession,
                          icon: const Icon(Icons.delete_outline_rounded),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  'Нечёткий BM25-поиск по архиву с соблюдением Privacy Gate (AIRGAPPED_LOCAL_ONLY / PII Redactor) и сохранением истории.',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ] else
                Text(
                  'Контекст: ${widget.contexts.length} док. (текст отправляется с маскированием ПДн согласно настройкам ИИ).',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final p in _quickPrompts)
                    ActionChip(
                      label: Text(p, style: const TextStyle(fontSize: 12)),
                      onPressed: _busy ? null : () => _ask(p),
                    ),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      key: const Key('ai-qa-question-field'),
                      controller: _questionCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Ваш вопрос',
                        hintText: 'Например: какой срок устранения нарушений?',
                        isDense: true,
                      ),
                      onSubmitted: (_) => _ask(),
                    ),
                  ),
                  const SizedBox(width: 8),
                  FilledButton.icon(
                    key: const Key('ai-qa-ask-btn'),
                    onPressed: _busy ? null : _ask,
                    icon: _busy
                        ? const SizedBox(
                            width: 14,
                            height: 14,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.send_rounded, size: 16),
                    label: const Text('Спросить'),
                  ),
                ],
              ),
              if (_error != null) ...[
                const SizedBox(height: 12),
                Text(
                  _error!,
                  style: TextStyle(color: theme.colorScheme.error),
                ),
              ],
              if (_ragMode && _messages.isNotEmpty) ...[
                const SizedBox(height: 12),
                for (final msg in _messages) ...[
                  () {
                    final isUser = msg.senderRole == 'user';
                    final citations = isUser
                        ? const <RagCitation>[]
                        : RagCitation.parseList(msg.citedDocPagesJson);
                    return Container(
                      margin: const EdgeInsets.only(bottom: 8),
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: isUser
                            ? theme.colorScheme.primaryContainer.withValues(
                                alpha: 0.45,
                              )
                            : theme.colorScheme.surfaceContainerLow,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: theme.colorScheme.outlineVariant.withValues(
                            alpha: 0.45,
                          ),
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text(
                            isUser ? 'Вы' : 'DocRadar ИИ',
                            style: theme.textTheme.labelSmall?.copyWith(
                              fontWeight: FontWeight.w700,
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                          const SizedBox(height: 3),
                          SelectableText(
                            msg.contentText,
                            style: theme.textTheme.bodyMedium?.copyWith(
                              height: 1.4,
                            ),
                          ),
                          if (citations.isNotEmpty) ...[
                            const SizedBox(height: 6),
                            Wrap(
                              spacing: 6,
                              runSpacing: 4,
                              children: [
                                for (final cite in citations)
                                  ActionChip(
                                    avatar: const Icon(
                                      Icons.description_outlined,
                                      size: 14,
                                    ),
                                    label: Text(
                                      cite.chipLabel,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(fontSize: 11.5),
                                    ),
                                    visualDensity: VisualDensity.compact,
                                    onPressed: () {
                                      Navigator.pop(context);
                                      context.go('/doc/${cite.documentId}');
                                    },
                                  ),
                              ],
                            ),
                          ],
                        ],
                      ),
                    );
                  }(),
                ],
              ],
              if (!_ragMode && _answer != null) ...[
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: theme.colorScheme.surfaceContainerLow,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: theme.colorScheme.outlineVariant.withValues(
                        alpha: 0.5,
                      ),
                    ),
                  ),
                  child: SelectableText(
                    _answer!,
                    style: theme.textTheme.bodyMedium?.copyWith(height: 1.45),
                  ),
                ),
                if (_citedIds.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Text('Источники:', style: theme.textTheme.labelMedium),
                  const SizedBox(height: 4),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final id in _citedIds)
                        ActionChip(
                          avatar: const Icon(
                            Icons.description_outlined,
                            size: 14,
                          ),
                          label: Text(
                            byId[id] ?? id,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 12),
                          ),
                          onPressed: () {
                            Navigator.pop(context);
                            context.go('/doc/$id');
                          },
                        ),
                    ],
                  ),
                ],
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Закрыть'),
        ),
      ],
    );
  }
}
