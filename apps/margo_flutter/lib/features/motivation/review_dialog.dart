import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/models.dart';
import '../../data/repository.dart';
import '../../sync/controller.dart';
import '../../app/theme.dart';
import '../daily_article/article_screen.dart';

Future<void> showRecall(BuildContext context, Json question) =>
    showDialog<void>(
      context: context,
      builder: (_) => _RecallDialog(question: question),
    );

class _RecallDialog extends ConsumerStatefulWidget {
  const _RecallDialog({required this.question});
  final Json question;
  @override
  ConsumerState<_RecallDialog> createState() => _RecallDialogState();
}

class _RecallDialogState extends ConsumerState<_RecallDialog> {
  int? selected;
  bool busy = false, submitted = false;
  String? error;

  Future<void> save({bool defer = false}) async {
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await ref
          .read(sessionProvider.notifier)
          .motivate(
            defer ? 'defer' : 'answer',
            targetId: widget.question['id'] as String,
            value: defer ? null : selected,
          );
      if (!mounted) return;
      if (defer) {
        Navigator.pop(context);
        return;
      }
      setState(() => submitted = true);
    } catch (e) {
      if (mounted) setState(() => error = apiError(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final question = widget.question;
    final article = ref
        .watch(sessionProvider)
        .requireValue
        .articles
        .where((a) => a['id'] == question['article_id'] && a['reading'] != null)
        .firstOrNull;
    final choices = (question['choices'] as List).cast<String>();
    final correct = question['correct_index'] as int;
    return Dialog(
      shape: editionControlShape,
      insetPadding: const EdgeInsets.all(16),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 560),
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      question['demo'] == true
                          ? 'Пример вопроса'
                          : 'Вспомнить открытие',
                      style: theme.textTheme.labelLarge,
                    ),
                  ),
                  IconButton(
                    tooltip: 'Закрыть вопрос',
                    onPressed: busy ? null : () => Navigator.pop(context),
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
              Flexible(
                child: SingleChildScrollView(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const SizedBox(height: 8),
                      Text(
                        question['article_title'] as String,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                      if (article != null)
                        Align(
                          alignment: Alignment.centerLeft,
                          child: TextButton(
                            onPressed: () =>
                                openArticleReader(context, article),
                            child: const Text('Перечитать выпуск'),
                          ),
                        ),
                      const SizedBox(height: 14),
                      Text(
                        question['prompt'] as String,
                        style: theme.textTheme.headlineMedium?.copyWith(
                          height: 1.1,
                        ),
                      ),
                      const SizedBox(height: 24),
                      for (var index = 0; index < choices.length; index++)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 10),
                          child: OutlinedButton(
                            style: OutlinedButton.styleFrom(
                              alignment: Alignment.centerLeft,
                              backgroundColor:
                                  selected == index ||
                                      (submitted && index == correct)
                                  ? colors.surfaceContainer
                                  : null,
                              side: BorderSide(
                                color: submitted && index == correct
                                    ? colors.tertiary
                                    : submitted && index == selected
                                    ? colors.error
                                    : selected == index
                                    ? colors.primary
                                    : colors.outlineVariant,
                              ),
                            ),
                            onPressed: busy || submitted
                                ? null
                                : () => setState(() => selected = index),
                            child: Row(
                              children: [
                                SizedBox(
                                  width: 24,
                                  child:
                                      submitted &&
                                          (index == correct ||
                                              index == selected)
                                      ? Icon(
                                          index == correct
                                              ? Icons.check
                                              : Icons.close,
                                          size: 18,
                                          color: index == correct
                                              ? colors.tertiary
                                              : colors.error,
                                        )
                                      : Text(
                                          '${index + 1}',
                                          style: theme.textTheme.labelMedium,
                                        ),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Text(
                                    choices[index],
                                    style: TextStyle(color: colors.onSurface),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      if (submitted) ...[
                        const SizedBox(height: 12),
                        Semantics(
                          liveRegion: true,
                          child: Text(
                            selected == correct
                                ? 'Всё верно'
                                : 'Теперь вспомнили',
                            style: theme.textTheme.titleLarge,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(question['explanation'] as String),
                        const SizedBox(height: 12),
                        Text(
                          'Вернёмся к этой мысли через ${(question['repetitions'] as int? ?? 0) == 0 ? '3 дня' : '7 дней'}.',
                          style: theme.textTheme.bodySmall,
                        ),
                      ],
                      if (error != null)
                        Padding(
                          padding: const EdgeInsets.only(top: 12),
                          child: Text(
                            error!,
                            style: TextStyle(color: colors.error),
                          ),
                        ),
                      const SizedBox(height: 22),
                      if (submitted)
                        FilledButton(
                          onPressed: () => Navigator.pop(context),
                          child: const Text('Готово'),
                        )
                      else ...[
                        FilledButton(
                          onPressed: busy || selected == null ? null : save,
                          child: Text(busy ? 'Сохраняем…' : 'Проверить'),
                        ),
                        const SizedBox(height: 6),
                        TextButton(
                          onPressed: busy ? null : () => save(defer: true),
                          child: const Text('Отложить'),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
