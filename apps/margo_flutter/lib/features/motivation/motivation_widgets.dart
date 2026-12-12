import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:timezone/timezone.dart' as tz;

import '../../app/widgets.dart';
import '../../app/theme.dart';
import '../../data/models.dart';
import '../../data/motivation.dart';
import '../../data/repository.dart';
import '../../sync/controller.dart';
import 'review_dialog.dart';

Future<void> _settings(BuildContext context, {bool goal = false}) =>
    showDialog<void>(
      context: context,
      builder: (_) => _MotivationSettings(goal: goal),
    );

class WeeklyRhythm extends ConsumerWidget {
  const WeeklyRhythm({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(sessionProvider).requireValue.motivation!;
    final count = state['weekly_days'] as int;
    final goal = state['weekly_goal'] as int;
    final theme = Theme.of(context);
    return TextButton(
      key: const Key('weekly-rhythm'),
      style: TextButton.styleFrom(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
      ),
      onPressed: () => _settings(context, goal: true),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Flexible(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  '$count из $goal дней',
                  style: theme.textTheme.labelLarge?.copyWith(
                    color: theme.colorScheme.primary,
                  ),
                ),
                Text(
                  count >= goal ? 'Ритм недели найден' : 'Ваш ритм на неделю',
                  style: theme.textTheme.bodySmall,
                ),
              ],
            ),
          ),
          const SizedBox(width: 7),
          const Icon(Icons.chevron_right, size: 17),
        ],
      ),
    );
  }
}

class MotivationToday extends ConsumerWidget {
  const MotivationToday({super.key, required this.article});
  final Widget article;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final data = ref.watch(sessionProvider).requireValue;
    final state = data.motivation!;
    final active = state['active_expedition'] as Json?;
    final theme = Theme.of(context);
    final now = tz.TZDateTime.now(
      tz.getLocation(data.profile!['timezone'] as String),
    );
    final id = (data.today?['article'] as Json?)?['id'];
    final read =
        id != null && data.interaction(id as String)['read_at'] != null;
    final steps = jsonList(active?['steps']);
    final upcoming = steps
        .where(
          (step) =>
              step['article_id'] != id &&
              step['read'] != true &&
              step['known'] != true,
        )
        .firstOrNull;
    final currentIndex = steps.indexWhere((step) => step['article_id'] == id);
    final teaser = upcoming == null
        ? null
        : currentIndex >= 0 && steps.indexOf(upcoming) == currentIndex + 1
        ? upcoming['transition'] ?? upcoming['hook']
        : upcoming['hook'];
    final reviews = jsonList(state['reviews']);
    final question =
        reviews.where((question) => question['due'] == true).firstOrNull ??
        reviews
            .where(
              (question) =>
                  read &&
                  question['article_id'] == id &&
                  question['version'] == 0,
            )
            .firstOrNull;
    final support = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (read) ...[
          const SizedBox(height: 24),
          Semantics(
            liveRegion: true,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  Icons.check_circle_outline,
                  size: 20,
                  color: theme.colorScheme.tertiary,
                ),
                const SizedBox(width: 10),
                const Expanded(
                  child: Text('Открытие сохранено. На сегодня достаточно.'),
                ),
              ],
            ),
          ),
        ],
        if (question != null) ...[
          const SizedBox(height: 24),
          _RecallPrompt(
            key: ValueKey('${question['id']}:${question['version']}'),
            question: question,
          ),
        ],
        if (active != null && active['completed'] == active['total']) ...[
          const Divider(height: 40),
          Text('Экспедиция завершена', style: theme.textTheme.headlineMedium),
          const SizedBox(height: 8),
          const Text(
            'Все открытия остались в вашей коллекции. Продолжить можно в своём ритме.',
          ),
          const SizedBox(height: 12),
          Align(
            alignment: Alignment.centerLeft,
            child: OutlinedButton(
              onPressed: () => _settings(context),
              child: const Text('Выбрать следующую экспедицию'),
            ),
          ),
        ] else if (upcoming != null && active?['available'] != false) ...[
          const Divider(height: 40),
          Text(
            'ДАЛЬШЕ В ЭКСПЕДИЦИИ',
            style: theme.textTheme.labelSmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 10),
          Text(
            upcoming['title'] as String,
            style: theme.textTheme.headlineMedium?.copyWith(height: 1.1),
          ),
          if (teaser is String) ...[
            const SizedBox(height: 8),
            Text(teaser, style: theme.textTheme.bodyLarge),
          ],
          const SizedBox(height: 9),
          Text(
            data.isDemo
                ? 'Это пример следующего открытия. Автоматические выпуски доступны с аккаунтом.'
                : read
                ? 'Следующий выпуск откроется завтра. Ваше место в маршруте сохранится.'
                : 'Продолжим после сегодняшнего открытия, в следующий день чтения.',
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ],
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 16,
          runSpacing: 4,
          children: [
            Text(
              DateFormat('EEEE, d MMMM', 'ru').format(now),
              style: theme.textTheme.labelLarge?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const WeeklyRhythm(),
          ],
        ),
        const Divider(height: 28),
        LayoutBuilder(
          builder: (context, constraints) {
            final wide =
                constraints.maxWidth >= 1000 &&
                MediaQuery.textScalerOf(context).scale(16) <= 21;
            final story = Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [article, support],
            );
            final rail = _ExpeditionRail(data: data);
            return wide
                ? Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(child: story),
                      const SizedBox(width: 36),
                      Container(
                        width: 270,
                        padding: const EdgeInsets.only(left: 26),
                        decoration: BoxDecoration(
                          border: Border(
                            left: BorderSide(color: theme.dividerColor),
                          ),
                        ),
                        child: rail,
                      ),
                    ],
                  )
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [story, const Divider(height: 48), rail],
                  );
          },
        ),
      ],
    );
  }
}

class _ExpeditionRail extends StatelessWidget {
  const _ExpeditionRail({required this.data});
  final AppData data;
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final active = data.motivation!['active_expedition'] as Json?;
    final available = jsonList(data.motivation!['expeditions'])
        .any((route) => route['available'] == true);
    if (active == null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('ВАША ЭКСПЕДИЦИЯ', style: theme.textTheme.labelSmall),
          const SizedBox(height: 12),
          Text(
            'Открытия складываются в путь',
            style: theme.textTheme.headlineMedium?.copyWith(height: 1.05),
          ),
          const SizedBox(height: 12),
          Text(
            available ? 'Выберите историю, которую хочется продолжить.' : 'На выбранном языке экспедиции пока готовятся. Статья дня доступна в обычном режиме.',
          ),
          if (available) ...[
            const SizedBox(height: 20),
            FilledButton(
              onPressed: () => _settings(context),
              child: const Text('Выбрать экспедицию'),
            ),
          ],
        ],
      );
    }
    final steps = jsonList(active['steps']);
    final todayId = (data.today?['article'] as Json?)?['id'];
    final todayIsStop = steps.any((step) => step['article_id'] == todayId);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'ВАША ЭКСПЕДИЦИЯ',
          style: theme.textTheme.labelSmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 12),
        Text(
          active['title'] as String,
          style: theme.textTheme.headlineMedium?.copyWith(height: 1.07),
        ),
        const SizedBox(height: 12),
        Text(
          '${active['completed']} из ${active['total']} открытий',
          style: theme.textTheme.bodySmall,
        ),
        const SizedBox(height: 10),
        LinearProgressIndicator(
          value: (active['completed'] as int) / (active['total'] as int),
          minHeight: 3,
          backgroundColor: theme.colorScheme.surfaceContainer,
          color: theme.colorScheme.tertiary,
        ),
        const SizedBox(height: 16),
        if (!todayIsStop && data.today != null)
          const Padding(
            padding: EdgeInsets.only(bottom: 16),
            child: Text(
              'Сегодняшний выпуск остаётся с вами. Экспедиция начнётся со следующего нового открытия.',
            ),
          ),
        if (active['available'] != true)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Text(
              'Часть материалов временно недоступна. Можно выбрать другой маршрут.',
              style: TextStyle(color: theme.colorScheme.error),
            ),
          ),
        for (var index = 0; index < steps.length; index++)
          _RouteStep(
            step: steps[index],
            index: index,
            current: steps[index]['article_id'] == todayId,
            data: data,
          ),
        const Divider(height: 30),
        TextButton(
          onPressed: () => _settings(context),
          child: const Align(
            alignment: Alignment.centerLeft,
            child: Text('Сменить экспедицию'),
          ),
        ),
        TextButton.icon(
          onPressed: () => context.go('/statistics'),
          icon: const Icon(Icons.arrow_forward, size: 16),
          label: const Text('Ваша коллекция'),
        ),
      ],
    );
  }
}

class _RouteStep extends StatelessWidget {
  const _RouteStep({
    required this.step,
    required this.index,
    required this.current,
    required this.data,
  });
  final Json step;
  final int index;
  final bool current;
  final AppData data;
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final read = step['read'] == true;
    final known = step['known'] == true;
    final loaded = data.articles.any(
      (article) => article['id'] == step['article_id'],
    );
    final canOpen = loaded && (read || current);
    return Semantics(
      selected: current,
      child: TextButton(
        style: TextButton.styleFrom(
          alignment: Alignment.centerLeft,
          padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 0),
        ),
        onPressed: canOpen
            ? () => context.go('/article/${step['article_id']}')
            : null,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 27,
              height: 27,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: read ? theme.colorScheme.tertiary : null,
                border: read
                    ? null
                    : Border.all(
                        color: current
                            ? theme.colorScheme.tertiary
                            : theme.dividerColor,
                      ),
                borderRadius: BorderRadius.circular(3),
              ),
              child: read
                  ? Icon(
                      Icons.check,
                      size: 16,
                      color: theme.colorScheme.surface,
                    )
                  : Text('${index + 1}', style: theme.textTheme.labelSmall),
            ),
            const SizedBox(width: 11),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    step['title'] as String,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      fontWeight: current ? FontWeight.w700 : FontWeight.w400,
                      color: current || read
                          ? theme.colorScheme.onSurface
                          : theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                  if (known)
                    Text('Уже знакомо', style: theme.textTheme.bodySmall)
                  else if (current)
                    Text(
                      read ? 'Сегодня прочитано' : 'Сегодня',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.tertiary,
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _RecallPrompt extends ConsumerStatefulWidget {
  const _RecallPrompt({super.key, required this.question});
  final Json question;
  @override
  ConsumerState<_RecallPrompt> createState() => _RecallPromptState();
}

class _RecallPromptState extends ConsumerState<_RecallPrompt> {
  bool busy = false;
  Future<void> defer() async {
    setState(() => busy = true);
    await runUi(
      context,
      () => ref
          .read(sessionProvider.notifier)
          .motivate('defer', targetId: widget.question['id'] as String),
    );
    if (mounted) setState(() => busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.all(22),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainer,
        border: Border(
          left: BorderSide(color: theme.colorScheme.tertiary, width: 3),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            widget.question['due'] == true
                ? 'Вернуться к знакомой мысли'
                : 'Один вопрос к открытию',
            style: theme.textTheme.titleLarge,
          ),
          const SizedBox(height: 8),
          Text(
            widget.question['article_title'] as String,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 14),
          Wrap(
            spacing: 10,
            runSpacing: 8,
            children: [
              OutlinedButton(
                onPressed: busy
                    ? null
                    : () => showRecall(context, widget.question),
                child: const Text('Вспомнить'),
              ),
              TextButton(
                onPressed: busy ? null : defer,
                child: const Text('На сегодня хватит'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _MotivationSettings extends ConsumerStatefulWidget {
  const _MotivationSettings({required this.goal});
  final bool goal;
  @override
  ConsumerState<_MotivationSettings> createState() =>
      _MotivationSettingsState();
}

class _MotivationSettingsState extends ConsumerState<_MotivationSettings> {
  Object? selected;
  bool busy = false;
  String? error;
  @override
  void initState() {
    super.initState();
    final motivation = ref.read(sessionProvider).requireValue.motivation!;
    selected = widget.goal
        ? motivation['weekly_goal']
        : (motivation['active_expedition'] as Json?)?['id'];
  }

  Future<void> save() async {
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await ref
          .read(sessionProvider.notifier)
          .motivate(
            widget.goal ? 'goal' : 'start_expedition',
            targetId: widget.goal ? null : selected as String,
            value: widget.goal ? selected as int : null,
          );
      if (mounted) Navigator.pop(context);
    } catch (e) {
      if (mounted) {
        setState(() {
          error = apiError(e);
          busy = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final routes = jsonList(
      ref.watch(sessionProvider).requireValue.motivation!['expeditions'],
    );
    return AlertDialog(
      shape: editionControlShape,
      title: Text(widget.goal ? 'Ваш ритм' : 'Выберите экспедицию'),
      content: SizedBox(
        width: 480,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                widget.goal
                    ? 'Небольшая цель для себя. Пропуски ничего не обнуляют.'
                    : 'Каждый выпуск — часть одной истории. Уже прочитанное останется с вами.',
              ),
              const SizedBox(height: 22),
              if (widget.goal)
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: [
                    for (final days in [2, 3, 4, 5])
                      OutlinedButton(
                        key: Key('goal-$days'),
                        style: OutlinedButton.styleFrom(
                          backgroundColor: selected == days
                              ? theme.colorScheme.surfaceContainer
                              : null,
                          side: BorderSide(
                            color: selected == days
                                ? theme.colorScheme.primary
                                : theme.dividerColor,
                          ),
                        ),
                        onPressed: busy
                            ? null
                            : () => setState(() => selected = days),
                        child: Text('$days'),
                      ),
                  ],
                )
              else
                for (final route in routes) ...[
                  const Divider(height: 1),
                  ListTile(
                    contentPadding: const EdgeInsets.symmetric(vertical: 8),
                    enabled: route['available'] == true && !busy,
                    selected: selected == route['id'],
                    title: Text(
                      route['title'] as String,
                      style: theme.textTheme.titleLarge,
                    ),
                    subtitle: Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Text(
                        '${route['description']}\n${route['completed']} из ${route['total']} открытий${route['available'] == true ? '' : ' · Пока недоступно'}',
                      ),
                    ),
                    trailing: selected == route['id']
                        ? const Icon(Icons.check, size: 20)
                        : null,
                    onTap: () => setState(() => selected = route['id']),
                  ),
                ],
              if (error != null)
                Padding(
                  padding: const EdgeInsets.only(top: 16),
                  child: Text(
                    error!,
                    style: TextStyle(color: theme.colorScheme.error),
                  ),
                ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: busy ? null : () => Navigator.pop(context),
          child: const Text('Отмена'),
        ),
        FilledButton(
          onPressed: busy || selected == null ? null : save,
          child: Text(
            busy
                ? 'Сохраняем…'
                : widget.goal
                ? 'Сохранить ритм'
                : 'Продолжить путь',
          ),
        ),
      ],
    );
  }
}

class MotivationCollection extends ConsumerWidget {
  const MotivationCollection({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(sessionProvider).requireValue.motivation;
    if (state == null || state['supported'] != true) {
      return const SizedBox.shrink();
    }
    final theme = Theme.of(context);
    final routes = jsonList(state['expeditions'])
        .where((route) => route['enrolled'] == true)
        .toList();
    final reviews = jsonList(state['reviews']);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Divider(height: 38),
        Text('Коллекция экспедиций', style: theme.textTheme.titleLarge),
        const SizedBox(height: 12),
        if (routes.isEmpty)
          const Text(
            'Первая экспедиция ещё впереди. Выберите историю, которую хочется продолжить.',
          ),
        for (final route in routes)
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(route['title'] as String),
            subtitle: Text(
              route['completed_at'] != null
                  ? 'Завершена · ${route['total']} открытий'
                  : '${route['completed']} из ${route['total']} открытий',
            ),
            trailing: route['completed_at'] != null
                ? Icon(
                    Icons.check_circle_outline,
                    color: theme.colorScheme.tertiary,
                  )
                : null,
            onTap: () => _settings(context),
          ),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton(
            onPressed: () => _settings(context),
            child: const Text('Выбрать экспедицию'),
          ),
        ),
        if (reviews.isNotEmpty) ...[
          const Divider(height: 30),
          Text('Вернуться к открытиям', style: theme.textTheme.titleLarge),
          const SizedBox(height: 10),
          for (final question in reviews)
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(question['article_title'] as String),
              subtitle: Text(
                question['due'] == true
                    ? 'Можно освежить в памяти'
                    : 'Вопрос доступен в любое время',
              ),
              trailing: const Icon(Icons.arrow_forward, size: 18),
              onTap: () => showRecall(context, question),
            ),
        ],
      ],
    );
  }
}
