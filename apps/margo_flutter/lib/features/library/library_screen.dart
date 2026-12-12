import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../app/widgets.dart';
import '../../data/models.dart';
import '../../sync/controller.dart';
import '../daily_article/article_screen.dart';

class LibraryScreen extends ConsumerStatefulWidget {
  const LibraryScreen({super.key, this.scrollController});

  final ScrollController? scrollController;
  @override
  ConsumerState<LibraryScreen> createState() => _LibraryScreenState();
}

class _LibraryScreenState extends ConsumerState<LibraryScreen> {
  String search = '', filter = 'all', topic = 'all';
  final searchController = TextEditingController();
  final savedFilterFocus = FocusNode();

  @override
  void dispose() {
    searchController.dispose();
    savedFilterFocus.dispose();
    super.dispose();
  }

  Future<void> readArticle(Json article) async {
    await openArticleReader(context, article);
    if (!mounted || filter != 'saved') return;
    final data = ref.read(sessionProvider).asData?.value;
    if (data?.interaction(article['id'] as String)['saved'] == true) return;
    savedFilterFocus.requestFocus();
    final target = savedFilterFocus.context;
    if (target != null && target.mounted) {
      await Scrollable.ensureVisible(
        target,
        alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtStart,
      );
    }
  }

  Widget articleRow(Json article, AppData data, DateTime? date) {
    final theme = Theme.of(context);
    final id = article['id'] as String;
    final interaction = data.interaction(id);
    final saved = interaction['saved'] == true;
    final topics = (article['topics'] as Map).keys;
    final metadata = [
      if (date != null) DateFormat.MMMd('ru').format(date),
      if (topics.isNotEmpty)
        topicNames[topics.first] ?? topics.first.toString(),
      '${(article['reading'] as Map?)?['minutes'] ?? article['minutes']} мин',
      if (interaction['read_at'] != null) 'Прочитано',
    ];
    return Column(
      key: ValueKey(id),
      children: [
        const Divider(height: 1),
        Row(
          children: [
            Expanded(
              child: InkWell(
                onTap: () => readArticle(article),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 15),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        article['title'] as String,
                        style: theme.textTheme.titleLarge,
                      ),
                      const SizedBox(height: 6),
                      Text(
                        metadata.join(' · '),
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            IconButton(
              tooltip: saved ? 'Убрать из сохранённого' : 'Сохранить',
              isSelected: saved,
              onPressed: () => runUi(
                context,
                () =>
                    ref.read(sessionProvider.notifier).act(id, 'saved', !saved),
              ),
              icon: const Icon(Icons.bookmark_outline),
              selectedIcon: Icon(
                Icons.bookmark,
                color: theme.colorScheme.tertiary,
              ),
            ),
          ],
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final data = ref.watch(sessionProvider).asData!.value;
    final articles = data.articles.where((a) {
      final i = data.interaction(a['id'] as String);
      return (filter != 'saved' || i['saved'] == true) &&
          (filter != 'read' || i['read_at'] != null) &&
          (topic == 'all' || (a['topics'] as Map).containsKey(topic)) &&
          (a['title'] as String).toLowerCase().contains(search.toLowerCase());
    }).toList();
    final dates = <String, DateTime>{};
    for (final entry in data.history) {
      final date = DateTime.tryParse(entry['date'] as String? ?? '');
      final id = (entry['article'] as Map?)?['id'] as String?;
      if (date != null && id != null && (dates[id]?.isBefore(date) ?? true)) {
        dates[id] = date;
      }
    }
    articles.sort((left, right) {
      final a = dates[left['id']];
      final b = dates[right['id']];
      if (a == null) return b == null ? 0 : 1;
      return b == null ? -1 : b.compareTo(a);
    });
    final groups = <String, List<Json>>{};
    for (final article in articles) {
      final date = dates[article['id']];
      final key = date == null
          ? 'Без даты'
          : DateFormat.yMMMM('ru').format(date);
      (groups[key] ??= []).add(article);
    }
    final header = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Semantics(
          header: true,
          child: Text(
            'Библиотека',
            style: Theme.of(context).textTheme.headlineLarge,
          ),
        ),
        const SizedBox(height: 24),
      ],
    );
    final toolbar = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children:
              {'all': 'Архив', 'saved': 'Сохранённые', 'read': 'Прочитанное'}
                  .entries
                  .map(
                    (e) => ChoiceChip(
                      focusNode: e.key == 'saved' ? savedFilterFocus : null,
                      label: Text(e.value),
                      selected: filter == e.key,
                      onSelected: (_) => setState(() => filter = e.key),
                    ),
                  )
                  .toList(),
        ),
        const SizedBox(height: 20),
        LayoutBuilder(
          builder: (context, size) => Wrap(
            spacing: 15,
            runSpacing: 15,
            children: [
              SizedBox(
                width: size.maxWidth < 600
                    ? size.maxWidth
                    : size.maxWidth * .55,
                child: TextField(
                  controller: searchController,
                  decoration: InputDecoration(
                    prefixIcon: const Icon(Icons.search),
                    suffixIcon: search.isEmpty
                        ? null
                        : IconButton(
                            tooltip: 'Очистить поиск',
                            icon: const Icon(Icons.close),
                            onPressed: () {
                              searchController.clear();
                              setState(() => search = '');
                            },
                          ),
                    hintText: 'Найти открытие',
                  ),
                  onChanged: (v) => setState(() => search = v),
                ),
              ),
              SizedBox(
                width: size.maxWidth < 600 ? size.maxWidth : size.maxWidth * .4,
                child: DropdownButtonFormField<String>(
                  initialValue: topic,
                  decoration: const InputDecoration(labelText: 'Направление'),
                  isExpanded: true,
                  items: [
                    const DropdownMenuItem(
                      value: 'all',
                      child: Text('Все темы'),
                    ),
                    ...topicNames.entries.map(
                      (e) =>
                          DropdownMenuItem(value: e.key, child: Text(e.value)),
                    ),
                  ],
                  onChanged: (v) => setState(() => topic = v!),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 26),
      ],
    );
    final results = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (articles.isEmpty)
          ColoredBox(
            color: Theme.of(context).colorScheme.surfaceContainer,
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Text(
                filter == 'saved' && search.isEmpty && topic == 'all'
                    ? 'Здесь появятся сохранённые статьи.'
                    : 'Статьи не найдены. Попробуйте изменить поиск или фильтры.',
              ),
            ),
          )
        else
          for (final group in groups.entries) ...[
            const SizedBox(height: 14),
            Text(group.key, style: Theme.of(context).textTheme.labelLarge),
            const SizedBox(height: 10),
            for (final article in group.value)
              articleRow(article, data, dates[article['id']]),
          ],
      ],
    );
    if (widget.scrollController == null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [header, toolbar, results],
      );
    }

    final width = MediaQuery.sizeOf(context).width;
    final gutter = width >= 900
        ? 64.0
        : width <= 360
        ? 16.0
        : 22.0;
    final edge = ((width - 990) / 2).clamp(gutter, double.infinity);
    return SelectionArea(
      child: CustomScrollView(
        controller: widget.scrollController,
        slivers: [
          SliverPadding(
            padding: EdgeInsets.fromLTRB(edge, 20, edge, 0),
            sliver: SliverToBoxAdapter(child: header),
          ),
          if (MediaQuery.sizeOf(context).height > 540)
            PinnedHeaderSliver(
              child: ColoredBox(
                color: Theme.of(context).scaffoldBackgroundColor,
                child: Padding(
                  padding: EdgeInsets.symmetric(horizontal: edge),
                  child: toolbar,
                ),
              ),
            )
          else
            SliverPadding(
              padding: EdgeInsets.symmetric(horizontal: edge),
              sliver: SliverToBoxAdapter(child: toolbar),
            ),
          SliverPadding(
            padding: EdgeInsets.fromLTRB(edge, 0, edge, 24),
            sliver: SliverToBoxAdapter(child: results),
          ),
        ],
      ),
    );
  }
}
