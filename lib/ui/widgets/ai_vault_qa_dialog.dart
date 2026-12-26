import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../app/scope.dart';

Future<void> showAiVaultQaDialog(
  BuildContext context, {
  required List<({String id, String title, String snippet})> contexts,
  String? heading,
}) async {
  await showDialog<void>(
    context: context,
    builder: (_) => AiVaultQaDialog(
      contexts: contexts,
      heading: heading,
    ),
  );
}

/// Local AI Vault Q&A (offline RAG) dialog. Uses the configured Local AI
/// (Ollama / LM Studio / llama.cpp) or HTTPS AI API with automatic PII
/// redaction, returning answers with clickable source document chips.
class AiVaultQaDialog extends StatefulWidget {
  const AiVaultQaDialog({
    super.key,
    required this.contexts,
    this.heading,
  });

  final List<({String id, String title, String snippet})> contexts;
  final String? heading;

  @override
  State<AiVaultQaDialog> createState() => _AiVaultQaDialogState();
}

class _AiVaultQaDialogState extends State<AiVaultQaDialog> {
  final _questionCtrl = TextEditingController();
  bool _busy = false;
  String? _answer;
  List<String> _citedIds = const [];
  String? _error;

  static const _quickPrompts = [
    'Дай краткую выжимку документов',
    'Какие сроки, даты и штрафы указаны?',
    'Перечисли ключевые обязанности и требования',
    'Какие риски или противоречия есть?',
  ];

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
    final cfg = controller.currentAiRoutingConfig;
    if (!cfg.isEnabled) {
      setState(() {
        _error = 'ИИ выключен. Включите локальный ИИ (Ollama/LM Studio) или HTTPS API в разделе «Автосортировка и правила».';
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
        _error = 'Не удалось получить ответ от ИИ. Проверьте доступность модели и адрес сервера.';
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
        width: 640,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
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
              if (_answer != null) ...[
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
