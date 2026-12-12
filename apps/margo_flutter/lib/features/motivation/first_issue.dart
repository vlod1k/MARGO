import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/theme.dart';
import '../../data/models.dart';
import '../../data/motivation.dart';
import '../../data/repository.dart';
import '../../sync/controller.dart';

class FirstIssueChoice extends ConsumerStatefulWidget {
  const FirstIssueChoice({super.key});

  @override
  ConsumerState<FirstIssueChoice> createState() => _FirstIssueChoiceState();
}

class _FirstIssueChoiceState extends ConsumerState<FirstIssueChoice> {
  bool busy = false;
  String? error;

  Future<void> choose(String? id) async {
    if (busy) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await ref
          .read(sessionProvider.notifier)
          .motivate(
            id == null ? 'choose_personal' : 'start_expedition',
            targetId: id,
          );
    } catch (e) {
      error = apiError(e);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Widget routeRow(Json route, bool wide) {
    final theme = Theme.of(context);
    final first = route['next_article'] ?? jsonList(route['steps']).first;
    final count = route['total'];
    final info = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '$count ${count == 1
              ? 'остановка'
              : count < 5
              ? 'остановки'
              : 'остановок'}',
          style: theme.textTheme.labelLarge?.copyWith(
            color: theme.colorScheme.primary,
          ),
        ),
        const SizedBox(height: 6),
        Text(route['title'], style: theme.textTheme.titleLarge),
        const SizedBox(height: 6),
        Text(
          first['hook'] ?? 'Первый выпуск — ${first['title']}',
          style: theme.textTheme.bodyMedium,
        ),
      ],
    );
    final start = Semantics(
      label: route['title'],
      child: OutlinedButton.icon(
        style: OutlinedButton.styleFrom(minimumSize: const Size(110, 44)),
        onPressed: busy ? null : () => choose(route['id']),
        label: const Text('Начать'),
        icon: const Icon(Icons.arrow_forward, size: 18),
        iconAlignment: IconAlignment.end,
      ),
    );
    return wide
        ? Row(
            children: [
              Expanded(child: info),
              const SizedBox(width: 20),
              start,
            ],
          )
        : Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [info, const SizedBox(height: 12), start],
          );
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(sessionProvider).requireValue.motivation!;
    final routes = jsonList(
      state['expeditions'],
    ).where((r) => r['available'] == true && jsonList(r['steps']).isNotEmpty);
    final theme = Theme.of(context);
    final queued = state['choice_queued'] == true;
    final wide =
        MediaQuery.sizeOf(context).width >= 640 &&
        MediaQuery.textScalerOf(context).scale(16) <= 21;
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: editionReadingWidth),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('ПЕРВЫЙ ВЫПУСК', style: theme.textTheme.labelSmall),
            const SizedBox(height: 8),
            Text(
              queued
                  ? 'Выбор сохранён'
                  : routes.isEmpty
                  ? 'Начните с ваших интересов'
                  : 'С чего начнём?',
              style: theme.textTheme.headlineLarge,
            ),
            const SizedBox(height: 10),
            if (queued) ...[
              Text(
                state['active_expedition']?['title'] ?? 'Пока без экспедиции',
                style: theme.textTheme.titleLarge,
              ),
              const SizedBox(height: 12),
              const Text(
                'Когда появится связь с сервером, здесь откроется первый выпуск.',
              ),
            ] else ...[
              Text(
                routes.isEmpty
                    ? 'На выбранном языке пока нет экспедиций. Подберём выпуск по вашим интересам.'
                    : 'Выберите экспедицию, чтобы каждый день открывать одну новую тему на маршруте.',
              ),
              for (final route in routes) ...[
                const Divider(height: 36),
                routeRow(route, wide),
              ],
              const Divider(height: 36),
              if (error != null)
                Semantics(
                  liveRegion: true,
                  child: Text(
                    error!,
                    style: TextStyle(color: theme.colorScheme.error),
                  ),
                ),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton(
                  onPressed: busy ? null : () => choose(null),
                  child: const Text('Пока без экспедиции'),
                ),
              ),
              if (busy) const LinearProgressIndicator(),
            ],
          ],
        ),
      ),
    );
  }
}
