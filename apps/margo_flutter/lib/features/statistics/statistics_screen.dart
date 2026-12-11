import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:timezone/timezone.dart' as tz;

import '../daily_article/article_screen.dart';
import '../../data/models.dart';
import '../../sync/controller.dart';
import '../../data/motivation.dart';
import '../motivation/motivation_widgets.dart';

String _dateKey(DateTime date) => DateFormat('yyyy-MM-dd').format(date);

class StatisticsScreen extends ConsumerStatefulWidget {
  const StatisticsScreen({super.key});

  @override
  ConsumerState<StatisticsScreen> createState() => _StatisticsScreenState();
}

class _StatisticsScreenState extends ConsumerState<StatisticsScreen> {
  int periodOffset = 0;
  DateTime? selectedDay;
  final dateDetailKey = GlobalKey();

  @override
  Widget build(BuildContext context) {
    final data = ref.watch(sessionProvider).requireValue;
    final location = tz.getLocation(data.profile!['timezone'] as String);
    final now = tz.TZDateTime.now(location);
    final today = DateTime(now.year, now.month, now.day);
    final todayKey = _dateKey(today);
    final currentEdition = DateTime.tryParse(
      data.today?['date'] as String? ?? '',
    );
    final selected = selectedDay ?? currentEdition ?? today;
    final counts = <String, int>{};
    final readsByDay = <String, List<Json>>{};
    final articles = {
      for (final article in data.articles) article['id']: article,
    };
    final editions = <String, Json>{
      for (final entry in data.history)
        if (entry['date'] is String && entry['article'] is Json)
          entry['date'] as String: entry['article'] as Json,
    };
    final todayArticle = data.today?['article'];
    if (currentEdition != null && todayArticle is Json) {
      editions[_dateKey(currentEdition)] = todayArticle;
    }
    final read = data.interactions
        .where((entry) => entry['read_at'] != null)
        .toList();
    final readDates = <String>{};
    for (final entry in read) {
      final date = DateTime.tryParse(entry['read_at'] as String);
      final article = articles[entry['article_id']];
      if (date != null) {
        final event = jsonList(data.motivation?['reading_events'])
            .where((event) => event['article_id'] == entry['article_id'])
            .firstOrNull;
        final key =
            event?['local_date'] as String? ??
            _dateKey(tz.TZDateTime.from(date, location));
        readDates.add(key);
        if (article != null) (readsByDay[key] ??= []).add(article);
      }
      if (article != null) {
        for (final topic in (article['topics'] as Map).keys.cast<String>()) {
          counts.update(topic, (n) => n + 1, ifAbsent: () => 1);
        }
      }
    }
    final compact = MediaQuery.sizeOf(context).height <= 520;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final dark = theme.brightness == Brightness.dark;
    final availableColor = dark
        ? const Color(0xff405459)
        : const Color(0xffd7e1d8);
    final readColor = dark ? const Color(0xff79b5a0) : const Color(0xff4a7869);
    final key = _dateKey(selected);
    final edition = editions[key];
    final detailArticles = <Json>[
      ?edition,
      ...?readsByDay[key]?.where((article) => article['id'] != edition?['id']),
    ];
    final detail = Container(
      key: dateDetailKey,
      width: double.infinity,
      padding: const EdgeInsets.all(18),
      color: colors.surfaceContainer,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            DateFormat.yMMMMd('ru').format(selected),
            style: theme.textTheme.titleLarge,
          ),
          const SizedBox(height: 12),
          if (detailArticles.isEmpty) const Text('Выпуска нет'),
          for (final article in detailArticles)
            Material(
              color: Colors.transparent,
              child: ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(article['title'] as String),
                subtitle: Text(
                  [
                    data.interaction(article['id'] as String)['read_at'] == null
                        ? 'Доступно'
                        : 'Прочитано',
                    for (final topic in (article['topics'] as Map).keys.take(1))
                      topicNames[topic] ?? topic.toString(),
                  ].join(' · '),
                ),
                trailing: const Icon(Icons.arrow_forward),
                onTap: () => openArticleReader(context, article),
              ),
            ),
        ],
      ),
    );
    final calendar = LayoutBuilder(
      builder: (context, constraints) {
        final weeks = MediaQuery.sizeOf(context).width > 800 ? 14 : 8;
        final monday = DateTime(
          today.year,
          today.month,
          today.day - today.weekday + 1 - 7 * periodOffset * weeks,
        );
        DateTime at(int index) => DateTime(
          monday.year,
          monday.month,
          monday.day - (weeks - 1) * 7 + index,
        );
        final first = at(0);
        final last = at(weeks * 7 - 1);
        final hasEditions = [...editions.keys, ...readDates].any(
          (key) =>
              key.compareTo(_dateKey(first)) >= 0 &&
              key.compareTo(_dateKey(last)) <= 0,
        );
        final gap = compact || constraints.maxWidth < 370 ? 3.0 : 4.0;
        final tile = ((constraints.maxWidth - 34 - gap * (weeks - 1)) / weeks)
            .clamp(8.0, compact ? 16.0 : 34.0);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              spacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                IconButton(
                  tooltip: 'Предыдущий период',
                  onPressed: () => setState(() {
                    periodOffset++;
                    selectedDay = at(-1);
                  }),
                  icon: const Icon(Icons.chevron_left),
                ),
                Text(
                  '${DateFormat.MMMd('ru').format(first)} — ${DateFormat.MMMd('ru').format(last)}',
                ),
                IconButton(
                  tooltip: 'Следующий период',
                  onPressed: periodOffset == 0
                      ? null
                      : () => setState(() {
                          periodOffset--;
                          selectedDay = periodOffset == 0
                              ? null
                              : at(weeks * 7);
                        }),
                  icon: const Icon(Icons.chevron_right),
                ),
              ],
            ),
            if (periodOffset != 0)
              TextButton(
                onPressed: () => setState(() {
                  periodOffset = 0;
                  selectedDay = null;
                }),
                child: const Text('К текущему периоду'),
              ),
            if (!hasEditions)
              const Padding(
                padding: EdgeInsets.only(bottom: 8),
                child: Text('В этом периоде выпусков нет.'),
              ),
            for (var day = 0; day < 7; day++)
              Padding(
                padding: EdgeInsets.only(bottom: gap),
                child: Row(
                  children: [
                    SizedBox(
                      width: 34,
                      child: Text(
                        const ['Пн', 'Вт', 'Ср', 'Чт', 'Пт', 'Сб', 'Вс'][day],
                        style: theme.textTheme.labelSmall?.copyWith(
                          letterSpacing: 0,
                        ),
                      ),
                    ),
                    for (var week = 0; week < weeks; week++) ...[
                      if (week != 0) SizedBox(width: gap),
                      Builder(
                        builder: (context) {
                          final date = at(week * 7 + day);
                          final dateKey = _dateKey(date);
                          final article = editions[dateKey];
                          final done =
                              readDates.contains(dateKey) ||
                              (article != null &&
                                  data.interaction(
                                        article['id'] as String,
                                      )['read_at'] !=
                                      null);
                          final available = article != null;
                          final status = done
                              ? 'Прочитано'
                              : available
                              ? 'Доступно'
                              : 'Выпуска нет';
                          return Semantics(
                            button: true,
                            selected: dateKey == key,
                            label:
                                '${DateFormat.yMMMMd('ru').format(date)}, $status',
                            child: Tooltip(
                              excludeFromSemantics: true,
                              message:
                                  '${DateFormat.MMMd('ru').format(date)} · $status',
                              child: Material(
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(2),
                                  side: dateKey == key
                                      ? BorderSide(
                                          color: colors.tertiary,
                                          width: 2,
                                        )
                                      : BorderSide.none,
                                ),
                                color: done
                                    ? readColor
                                    : available
                                    ? availableColor
                                    : colors.surfaceContainer,
                                clipBehavior: Clip.antiAlias,
                                child: InkWell(
                                  onTap: () {
                                    setState(() => selectedDay = date);
                                    if (MediaQuery.sizeOf(context).width >=
                                        640) {
                                      return;
                                    }
                                    WidgetsBinding.instance
                                        .addPostFrameCallback((_) {
                                          final target =
                                              dateDetailKey.currentContext;
                                          if (target != null) {
                                            Scrollable.ensureVisible(
                                              target,
                                              alignmentPolicy:
                                                  ScrollPositionAlignmentPolicy
                                                      .keepVisibleAtEnd,
                                            );
                                          }
                                        });
                                  },
                                  child: SizedBox(
                                    width: tile,
                                    height: tile,
                                    child: Center(
                                      child: dateKey == todayKey
                                          ? Icon(
                                              Icons.circle,
                                              size: 5,
                                              color: done && !dark
                                                  ? Colors.white
                                                  : colors.onSurface,
                                            )
                                          : null,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          );
                        },
                      ),
                    ],
                  ],
                ),
              ),
            SizedBox(height: compact ? 5 : 10),
            Wrap(
              spacing: 14,
              runSpacing: 6,
              children: [
                for (final entry in [
                  (availableColor, 'Доступно'),
                  (readColor, 'Прочитано'),
                  (colors.surfaceContainer, 'Выпуска нет'),
                ])
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      SizedBox.square(
                        dimension: 11,
                        child: ColoredBox(color: entry.$1),
                      ),
                      const SizedBox(width: 6),
                      Text(entry.$2, style: theme.textTheme.bodySmall),
                    ],
                  ),
              ],
            ),
          ],
        );
      },
    );
    final heading = Text(
      'Хроника',
      style: compact
          ? theme.textTheme.headlineMedium
          : theme.textTheme.headlineLarge,
    );
    final totals = Wrap(
      spacing: 24,
      runSpacing: 8,
      children: [
        Text('${read.length} · прочитано'),
        Text('${counts.length} · направлений'),
        Text('${readDates.length} · дней чтения'),
      ],
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (compact && MediaQuery.sizeOf(context).width >= 690)
          Row(
            children: [
              heading,
              const SizedBox(width: 24),
              Expanded(child: totals),
            ],
          )
        else ...[
          heading,
          SizedBox(height: compact ? 6 : 18),
          totals,
        ],
        Divider(height: compact ? 14 : 32),
        LayoutBuilder(
          builder: (context, size) => size.maxWidth >= (compact ? 640 : 820)
              ? Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(flex: 3, child: calendar),
                    const SizedBox(width: 24),
                    Expanded(flex: 2, child: detail),
                  ],
                )
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [calendar, const SizedBox(height: 20), detail],
                ),
        ),
        const MotivationCollection(),
        const Divider(height: 38),
        Text('Горизонты знаний', style: theme.textTheme.titleLarge),
        const SizedBox(height: 14),
        if (counts.isEmpty)
          const Text(
            'Прочитайте первую статью, чтобы увидеть статистику по темам.',
          ),
        for (final entry in counts.entries)
          Padding(
            padding: const EdgeInsets.only(bottom: 16),
            child: Column(
              children: [
                Row(
                  children: [
                    Expanded(child: Text(topicNames[entry.key] ?? entry.key)),
                    Text('${entry.value}'),
                  ],
                ),
                const SizedBox(height: 8),
                LinearProgressIndicator(
                  value: entry.value / read.length,
                  minHeight: 4,
                  color: colors.tertiary,
                  backgroundColor: colors.surfaceContainer,
                ),
              ],
            ),
          ),
      ],
    );
  }
}
