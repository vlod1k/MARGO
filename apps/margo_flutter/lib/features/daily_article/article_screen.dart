import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:timezone/timezone.dart' as tz;
import 'package:url_launcher/url_launcher.dart';
import 'package:go_router/go_router.dart';

import '../../app/theme.dart';
import '../../app/widgets.dart';
import '../../data/models.dart';
import '../../sync/controller.dart';
import '../../data/motivation.dart';
import '../motivation/motivation_widgets.dart';
import '../motivation/first_issue.dart';

bool _isSaturn(Json? article) => (article?['title'] as String? ?? '')
    .toLowerCase()
    .contains(RegExp(r'сатурн|saturn'));

bool hasArticleIllustration(Json? article) =>
    article?['id'] == 'antikythera' ||
    _isSaturn(article) ||
    _commonsThumbnail(article) != null;

String? _commonsThumbnail(Json? article) {
  final url = article?['image_url'];
  if (url is! String) return null;
  final uri = Uri.tryParse(url);
  if (uri == null ||
      uri.scheme != 'https' ||
      !const {
        'upload.wikimedia.org',
        'thumb.wikimedia.org',
      }.contains(uri.host) ||
      !uri.path.startsWith('/wikipedia/commons/')) {
    return null;
  }
  return url;
}

Future<void> openArticleReader(BuildContext context, Json article) {
  final reading = article['reading'] as Json?;
  return showDialog<void>(
    context: context,
    barrierColor: const Color(0xb5101b20),
    builder: (context) => Dialog(
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.all(Radius.circular(8)),
      ),
      insetPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: editionReadingWidth),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      reading == null
                          ? '${article['minutes']} мин чтения · Википедия'
                          : '${reading['minutes']} мин чтения · MARGO',
                    ),
                  ),
                  IconButton(
                    tooltip: 'Закрыть статью',
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
            ),
            const Divider(height: 1),
            Flexible(
              child: SelectionArea(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(20),
                  child: reading == null
                      ? ArticleView(article: article)
                      : _Reading(article, reading),
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

class _Reading extends ConsumerWidget {
  const _Reading(this.article, this.reading);
  final Json article, reading;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final id = article['id'] as String;
    final read =
        ref.watch(sessionProvider).requireValue.interaction(id)['read_at'] !=
        null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          article['title'] as String,
          style: theme.textTheme.headlineLarge?.copyWith(
            fontSize: 36,
            height: 1.07,
          ),
        ),
        for (final paragraph in reading['paragraphs'] as List) ...[
          const SizedBox(height: 18),
          Text(
            paragraph as String,
            style: theme.textTheme.bodyLarge?.copyWith(
              height: 1.6,
              fontSize: 17,
            ),
          ),
        ],
        const Divider(height: 36),
        Text(
          reading['takeaway'] as String,
          style: theme.textTheme.titleLarge?.copyWith(
            height: 1.35,
            color: theme.colorScheme.tertiary,
          ),
        ),
        const SizedBox(height: 20),
        if (!read)
          FilledButton(
            onPressed: () async {
              await runUi(context, () async {
                await ref.read(sessionProvider.notifier).act(id, 'read', true);
                if (context.mounted) Navigator.pop(context);
              });
            },
            child: const Text('Отметить прочитанным'),
          )
        else
          const Text('Выпуск прочитан'),
        const Divider(height: 36),
        Text('Источники', style: theme.textTheme.labelLarge),
        for (final source in jsonList(reading['sources']))
          _SourceLink(
            label: source['label'] as String,
            url: source['url'] as String,
          ),
        _SourceLink(
          label: 'Подробнее в Википедии',
          url: article['url'] as String,
        ),
      ],
    );
  }
}

class TodayScreen extends ConsumerWidget {
  const TodayScreen({super.key, this.tools});

  final Widget? tools;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final data = ref.watch(sessionProvider).asData!.value;
    if (data.motivation?['initial_choice_pending'] == true) {
      return const FirstIssueChoice();
    }
    final today = data.today;
    if (today == null) {
      final empty = data.snapshot['catalog_empty'] as Map?;
      final exhausted = empty != null;
      final blocked =
          (data.motivation?['active_expedition'] as Json?)?['available'] ==
          false;
      final language = empty?['language'] == 'en' ? 'английском' : 'русском';
      final inventory = empty?['inventory'] as Map?;
      final content = Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _EditionMasthead(label: 'Статья дня', tools: tools),
          const SizedBox(height: 20),
          Card(
            shape: editionControlShape.copyWith(
              side: BorderSide(color: Theme.of(context).dividerColor),
            ),
            child: Padding(
              padding: EdgeInsets.all(
                MediaQuery.sizeOf(context).width < 600 ? 22 : 36,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    blocked
                        ? 'Материал экспедиции временно недоступен'
                        : exhausted
                        ? (empty['code'] == 'catalog_empty'
                              ? 'Каталог ещё наполняется'
                              : 'Вы просмотрели все доступные статьи')
                        : 'Загрузите первую статью',
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                  const SizedBox(height: 12),
                  Text(
                    blocked
                        ? 'Пройденные открытия сохранены. Можно проверить доступность позже или выбрать другую экспедицию.'
                        : exhausted
                        ? 'Новых статей на $language языке пока нет. Проверьте обновления позже или откройте сохранённые материалы.'
                        : 'Подключитесь к серверу и синхронизируйте приложение. Ранее загруженные карточки доступны в библиотеке.',
                  ),
                  if (inventory != null) ...[
                    const SizedBox(height: 12),
                    for (final entry in inventory.entries)
                      Text(
                        '${entry.key == 'ru' ? 'Русский' : 'Английский'}: новых ${entry.value['remaining']}, всего ${entry.value['available']}',
                      ),
                  ],
                  const SizedBox(height: 20),
                  FilledButton(
                    style: FilledButton.styleFrom(shape: editionControlShape),
                    onPressed: () =>
                        ref.read(sessionProvider.notifier).refresh(),
                    child: const Text('Проверить статью дня'),
                  ),
                  if (exhausted) ...[
                    const SizedBox(height: 12),
                    TextButton(
                      onPressed: () => context.go('/library'),
                      child: const Text('Открыть библиотеку'),
                    ),
                    TextButton(
                      onPressed: () => context.go('/profile'),
                      child: const Text('Выбрать язык в профиле'),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ],
      );
      return data.motivation?['supported'] == true
          ? MotivationToday(article: content)
          : content;
    }
    final location = tz.getLocation(data.profile!['timezone'] as String);
    final now = tz.TZDateTime.now(location);
    final actual =
        '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
    final stale = today['date'] != actual && today['continuing'] != true;
    final readDays = <String>{
      for (final interaction in data.interactions)
        if (DateTime.tryParse(interaction['read_at'] as String? ?? '')
            case final DateTime timestamp)
          DateFormat('yyyy-MM-dd')
              .format(tz.TZDateTime.from(timestamp, location)),
    };
    if (data.motivation?['supported'] == true) {
      final article = today['article'] as Json;
      final route = data.motivation!['active_expedition'] as Json?;
      final steps = jsonList(route?['steps']);
      final index = steps.indexWhere(
        (step) => step['article_id'] == article['id'],
      );
      return MotivationToday(
        article: ArticleView(
          article: article,
          explanation: today['explanation'] as String,
          date: today['date'] as String,
          stale: stale,
          tools: tools,
          combined: true,
          expeditionLabel: index >= 0
              ? 'Открытие ${index + 1} из ${steps.length}'
              : null,
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ArticleView(
          article: today['article'] as Json,
          explanation: today['explanation'] as String,
          date: today['date'] as String,
          stale: stale,
          discovery: today['mode'] == 'discovery',
          tools: tools,
        ),
        const Divider(height: 34),
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          spacing: 12,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(
              readDays.isEmpty
                  ? 'Первое открытие ещё впереди'
                  : 'Дней чтения: ${readDays.length}',
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
            TextButton.icon(
              onPressed: () => context.go('/statistics'),
              icon: const Icon(Icons.arrow_forward, size: 16),
              label: const Text('В хронику'),
            ),
          ],
        ),
      ],
    );
  }
}

class ArticleScreen extends ConsumerWidget {
  final String id;
  const ArticleScreen({super.key, required this.id});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final articles = ref.watch(sessionProvider).asData!.value.articles;
    final article = articles.where((a) => a['id'] == id).firstOrNull;
    return article == null
        ? const Text(
            'Карточка не загружена на это устройство. Синхронизируйте библиотеку.',
          )
        : ArticleView(article: article);
  }
}

class ArticleView extends ConsumerWidget {
  const ArticleView({
    super.key,
    required this.article,
    this.explanation,
    this.date,
    this.stale = false,
    this.discovery = false,
    this.tools,
    this.combined = false,
    this.expeditionLabel,
  });

  final Json article;
  final String? explanation, date;
  final bool stale, discovery;
  final Widget? tools;
  final bool combined;
  final String? expeditionLabel;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final data = ref.watch(sessionProvider).requireValue;
    final id = article['id'] as String;
    final interaction = data.interaction(id);
    Future<void> act(String field, dynamic value) => runUi(
      context,
      () => ref.read(sessionProvider.notifier).act(id, field, value),
    );
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final muted = theme.textTheme.bodyMedium?.copyWith(
      color: colors.onSurfaceVariant,
    );
    final parsedDate = DateTime.tryParse(date ?? '');
    final locale = Localizations.localeOf(context).toString();
    final dateLabel = parsedDate == null
        ? date
        : date == null || parsedDate.year != DateTime.now().year
        ? DateFormat.yMMMMd(locale).format(parsedDate)
        : DateFormat.MMMMd(locale).format(parsedDate);
    final reading = article['reading'] as Json?;
    final readingTime = reading == null
        ? '${article['minutes']} мин · Википедия'
        : '${reading['minutes']} мин чтения · MARGO';
    final topics = (article['topics'] as Map).keys.map(
      (topic) => topicNames[topic] ?? topic,
    );
    final illustrated = hasArticleIllustration(article);
    final attribution = article['attribution'] as Map?;
    final articleUrl = article['url'] as String;
    final source = attribution?['source'] as String?;
    final saved = interaction['saved'] == true;
    final read = interaction['read_at'] != null;
    final textScale = MediaQuery.textScalerOf(context).scale(16) / 16;

    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final outerWidth = MediaQuery.sizeOf(context).width;
        final spread =
            date != null &&
            illustrated &&
            (combined ? width >= 720 : outerWidth > 900) &&
            textScale <= 1.25;
        final medium =
            date != null &&
            illustrated &&
            !spread &&
            width >= 570 &&
            textScale <= 1.25;
        final actionPadding = EdgeInsets.symmetric(
          horizontal: width < 370 ? 10 : 16,
          vertical: 10,
        );
        final open = FilledButton(
          style: FilledButton.styleFrom(
            shape: editionControlShape,
            padding: actionPadding,
            minimumSize: const Size(0, 46),
            visualDensity: VisualDensity.standard,
            tapTargetSize: MaterialTapTargetSize.padded,
          ),
          onPressed: () => reading == null
              ? _openExternal(context, articleUrl)
              : openArticleReader(context, article),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(
                child: Text(
                  reading != null
                      ? (read ? 'Перечитать выпуск' : 'Читать выпуск')
                      : 'Читать в Википедии',
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const SizedBox(width: 8),
              Icon(
                reading == null ? Icons.open_in_new : Icons.arrow_forward,
                size: 16,
              ),
            ],
          ),
        );
        final save = Semantics(
          toggled: saved,
          child: OutlinedButton.icon(
            style: OutlinedButton.styleFrom(
              shape: editionControlShape,
              padding: actionPadding,
              minimumSize: const Size(0, 46),
              side: BorderSide(color: saved ? colors.tertiary : colors.outline),
              backgroundColor: saved ? colors.surfaceContainer : null,
              foregroundColor: saved ? colors.tertiary : null,
              visualDensity: VisualDensity.standard,
              tapTargetSize: MaterialTapTargetSize.padded,
            ),
            onPressed: () => act('saved', !saved),
            icon: Icon(
              saved ? Icons.bookmark : Icons.bookmark_border,
              size: 18,
            ),
            label: Text(saved ? 'Сохранено' : 'Сохранить'),
          ),
        );
        final titleText = article['title'] as String;
        final lastSpace = titleText.lastIndexOf(' ');
        final headingSize = combined
            ? (width * .084).clamp(43.0, 76.0)
            : (outerWidth * .0605).clamp(43.0, 96.0);
        final title = Semantics(
          header: true,
          child: Text.rich(
            TextSpan(
              text: date != null && lastSpace > 0
                  ? titleText.substring(0, lastSpace + 1)
                  : titleText,
              children: [
                if (date != null && lastSpace > 0)
                  TextSpan(
                    text: titleText.substring(lastSpace + 1),
                    style: TextStyle(
                      color: colors.tertiary,
                      fontStyle: FontStyle.italic,
                    ),
                  ),
              ],
            ),
            style: theme.textTheme.headlineLarge?.copyWith(
              fontSize: date == null ? 40 : headingSize,
              height: 1.0,
              letterSpacing: date == null ? -1 : -headingSize * .049,
            ),
          ),
        );
        final introduction = Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              (reading?['hook'] ?? article['summary']) as String,
              style: theme.textTheme.bodyLarge?.copyWith(
                color: colors.onSurfaceVariant,
                fontSize: 17,
                height: 1.55,
                letterSpacing: .05,
              ),
            ),
            if (stale) ...[
              const SizedBox(height: 12),
              Text('Новая статья появится после синхронизации.', style: muted),
            ],
            const SizedBox(height: 22),
            Wrap(spacing: 10, runSpacing: 8, children: [open, save]),
          ],
        );
        final imageUrl = _commonsThumbnail(article);
        final saturn = _isSaturn(article);
        final figure =
            imageUrl != null &&
                article['id'] != 'antikythera' &&
                (!saturn || !const {'Сатурн', 'Saturn'}.contains(titleText))
            ? _CommonsFigure(
                url: imageUrl,
                title: titleText,
                attribution: attribution?['image'] as Map?,
              )
            : _EditionFigure(saturn: saturn);
        final contextNotes = Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (topics.isNotEmpty) ...[
              Text.rich(
                TextSpan(
                  children: [
                    const TextSpan(
                      text: 'Темы  ',
                      style: TextStyle(fontWeight: FontWeight.w700),
                    ),
                    TextSpan(text: topics.join(' · ')),
                  ],
                ),
                style: muted,
              ),
            ],
          ],
        );
        final response = Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ExpansionPanelList.radio(
              elevation: 0,
              dividerColor: theme.dividerColor,
              expandedHeaderPadding: EdgeInsets.zero,
              animationDuration: MediaQuery.disableAnimationsOf(context)
                  ? Duration.zero
                  : const Duration(milliseconds: 180),
              children: [
                if (explanation != null)
                  ExpansionPanelRadio(
                    value: 'reason',
                    canTapOnHeader: true,
                    headerBuilder: (_, _) => const Align(
                      alignment: Alignment.centerLeft,
                      child: _SectionTitle('Почему эта статья?'),
                    ),
                    body: Align(
                      alignment: Alignment.centerLeft,
                      child: Padding(
                        padding: const EdgeInsets.only(bottom: 12),
                        child: Text(
                          explanation!.replaceAll('THOTH', 'MARGO'),
                          style: muted,
                        ),
                      ),
                    ),
                  ),
                ExpansionPanelRadio(
                  value: 'rating',
                  canTapOnHeader: true,
                  headerBuilder: (_, _) => const Align(
                    alignment: Alignment.centerLeft,
                    child: _SectionTitle('Оценить статью'),
                  ),
                  body: Align(
                    alignment: Alignment.centerLeft,
                    child: Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: _FeedbackChoices(
                        current: interaction['feedback'] as String?,
                        onChange: (value) => act('feedback', value),
                      ),
                    ),
                  ),
                ),
              ],
            ),
            Semantics(
              toggled: read,
              child: TextButton.icon(
                style: TextButton.styleFrom(
                  minimumSize: const Size(0, 44),
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  visualDensity: VisualDensity.standard,
                  foregroundColor: read ? colors.tertiary : null,
                ),
                onPressed: () => act('read', !read),
                icon: Icon(
                  read ? Icons.check_circle : Icons.done_all,
                  size: 18,
                ),
                label: Text(
                  read ? 'Снять отметку «Прочитано»' : 'Я прочитал(а) статью',
                ),
              ),
            ),
          ],
        );

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (dateLabel != null) ...[
              _EditionMasthead(
                label: stale
                    ? 'Последняя загруженная статья'
                    : expeditionLabel ?? 'Статья дня',
                metadata: [
                  if (!combined) dateLabel,
                  readingTime,
                  if (discovery) 'Новые горизонты',
                ],
                tools: tools,
              ),
              SizedBox(height: spread ? 25 : 21),
            ],
            if (spread)
              _EditionSpread(
                left: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [title, const SizedBox(height: 20), introduction],
                ),
                right: figure,
              )
            else ...[
              title,
              const SizedBox(height: 18),
              if (medium)
                _EditionSpread(left: figure, right: introduction)
              else if (combined && illustrated) ...[
                introduction,
                const SizedBox(height: 24),
                figure,
              ] else ...[
                if (illustrated) ...[figure, const SizedBox(height: 18)],
                introduction,
              ],
            ],
            const SizedBox(height: 27),
            const Divider(height: 1),
            const SizedBox(height: 17),
            if (topics.isEmpty)
              response
            else if (spread)
              _EditionSpread(left: contextNotes, right: response)
            else ...[
              contextNotes,
              const SizedBox(height: 16),
              const Divider(height: 1),
              const SizedBox(height: 16),
              response,
            ],
            const Divider(height: 28),
            Text(
              (reading != null
                      ? 'Авторский выпуск MARGO. Источники указаны в конце текста.'
                      : attribution?['notice'] as String? ??
                            'Источник — Википедия.')
                  .replaceAll('THOTH', 'MARGO'),
              style: muted,
            ),
            Wrap(
              spacing: 14,
              children: [
                if (reading != null)
                  _SourceLink(label: 'Подробнее в Википедии', url: articleUrl),
                if (source != null && source != articleUrl)
                  _SourceLink(label: 'Источник', url: source),
                if (attribution?['history'] case final String history)
                  _SourceLink(label: 'Авторы и история', url: history),
                if (attribution?['license'] case final String license)
                  _SourceLink(label: 'Лицензия статьи', url: license),
              ],
            ),
          ],
        );
      },
    );
  }
}

class _EditionMasthead extends StatelessWidget {
  const _EditionMasthead({
    required this.label,
    this.metadata = const [],
    this.tools,
  });

  final String label;
  final List<String> metadata;
  final Widget? tools;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: theme.dividerColor)),
      ),
      child: Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Row(
          children: [
            Expanded(
              child: Wrap(
                spacing: 12,
                runSpacing: 5,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(
                    label,
                    style: theme.textTheme.labelMedium?.copyWith(
                      color: colors.tertiary,
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      letterSpacing: .65,
                    ),
                  ),
                  if (metadata.isNotEmpty)
                    Text(
                      metadata.join(' · '),
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                ],
              ),
            ),
            if (tools != null) ...[const SizedBox(width: 12), tools!],
          ],
        ),
      ),
    );
  }
}

class _EditionSpread extends StatelessWidget {
  const _EditionSpread({required this.left, required this.right});

  final Widget left, right;

  @override
  Widget build(BuildContext context) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Expanded(flex: 6, child: left),
      const SizedBox(width: 40),
      Expanded(flex: 5, child: right),
    ],
  );
}

class _EditionFigure extends StatelessWidget {
  const _EditionFigure({required this.saturn});
  final bool saturn;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      DecoratedBox(
        decoration: BoxDecoration(
          color: Theme.of(context).brightness == Brightness.dark
              ? const Color(0xff2b4248)
              : const Color(0xffd4e1d9),
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(0, 0, 7, 7),
          child: ClipPath(
            clipper: const _CoverCut(),
            child: AspectRatio(
              aspectRatio: saturn ? 4 / 3 : 786 / 435,
              child: saturn
                  ? Image.asset(
                      'assets/saturn-cassini.jpg',
                      fit: BoxFit.cover,
                      semanticLabel:
                          'Сатурн и его кольца на снимке зонда «Кассини»',
                    )
                  : const MechanismPhoto(),
            ),
          ),
        ),
      ),
      const SizedBox(height: 8),
      Text(
        saturn ? 'Сатурн и его кольца' : 'Фрагменты антикитерского механизма',
        style: TextStyle(
          color: Theme.of(context).colorScheme.onSurfaceVariant,
          fontSize: 13.5,
          height: 1.4,
        ),
      ),
      if (saturn)
        const _SourceLink(
          label: 'Фото NASA/JPL/Space Science Institute',
          url: 'https://photojournal.jpl.nasa.gov/catalog/PIA06077',
        )
      else
        const Wrap(
          spacing: 14,
          children: [
            _SourceLink(
              label: 'Фото Therese Clutario',
              url: 'https://commons.wikimedia.org/wiki/File:Fragments_of_the_Antikythera_Mechanism.jpg',
            ),
            _SourceLink(
              label: 'CC BY 2.0',
              url: 'https://creativecommons.org/licenses/by/2.0/',
            ),
          ],
        ),
    ],
  );
}

class _CommonsFigure extends StatelessWidget {
  const _CommonsFigure({
    required this.url,
    required this.title,
    this.attribution,
  });

  final String url;
  final String title;
  final Map? attribution;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final credit = attribution?['credit'] as String?;
    final source = attribution?['source'] as String?;
    final license = attribution?['license'] as String?;
    final licenseName = attribution?['license_name'] as String?;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        AspectRatio(
          aspectRatio: 3 / 2,
          child: ColoredBox(
            color: theme.colorScheme.surfaceContainer,
            child: Image.network(
              url,
              fit: BoxFit.contain,
              semanticLabel: 'Иллюстрация к статье «$title»',
              errorBuilder: (context, error, stack) => Center(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Text(
                    'Не удалось загрузить иллюстрацию',
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
        if (source != null || license != null)
          Wrap(
            spacing: 14,
            children: [
              if (source != null)
                _SourceLink(
                  label: credit?.isNotEmpty == true
                      ? credit!
                      : 'Wikimedia Commons',
                  url: source,
                ),
              if (license != null)
                _SourceLink(
                  label: licenseName ?? 'Лицензия изображения',
                  url: license,
                ),
            ],
          ),
      ],
    );
  }
}

class _CoverCut extends CustomClipper<Path> {
  const _CoverCut();

  @override
  Path getClip(Size size) => Path()
    ..moveTo(22, 0)
    ..lineTo(size.width, 0)
    ..lineTo(size.width, size.height)
    ..lineTo(0, size.height)
    ..lineTo(0, 22)
    ..close();

  @override
  bool shouldReclip(_CoverCut oldClipper) => false;
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Semantics(
    header: true,
    child: Text(
      text,
      style: Theme.of(context).textTheme.titleMedium
          ?.copyWith(fontWeight: FontWeight.w700),
    ),
  );
}

class _FeedbackChoices extends StatelessWidget {
  const _FeedbackChoices({required this.current, required this.onChange});

  final String? current;
  final ValueChanged<String?> onChange;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return LayoutBuilder(
      builder: (context, constraints) {
        final columns =
            constraints.maxWidth >= MediaQuery.textScalerOf(context).scale(300)
            ? 2
            : 1;
        final width = (constraints.maxWidth - (columns - 1) * 8) / columns;
        return Wrap(
          spacing: 8,
          children: [
            for (final entry in feedbackNames.entries)
              SizedBox(
                width: width,
                child: Semantics(
                  toggled: current == entry.key,
                  child: TextButton.icon(
                    style: TextButton.styleFrom(
                      alignment: Alignment.centerLeft,
                      shape: editionControlShape,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 6,
                      ),
                      minimumSize: const Size(0, 44),
                      visualDensity: VisualDensity.standard,
                      foregroundColor: current == entry.key
                          ? colors.tertiary
                          : colors.onSurface,
                      backgroundColor: current == entry.key
                          ? colors.surfaceContainer
                          : null,
                    ),
                    onPressed: () =>
                        onChange(current == entry.key ? null : entry.key),
                    icon: Icon(
                      current == entry.key
                          ? Icons.check_circle
                          : Icons.radio_button_unchecked,
                      color: current == entry.key
                          ? colors.tertiary
                          : colors.outline,
                      size: 16,
                    ),
                    label: Text(entry.value),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

class _SourceLink extends StatelessWidget {
  const _SourceLink({required this.label, required this.url});

  final String label, url;

  @override
  Widget build(BuildContext context) => TextButton(
    style: TextButton.styleFrom(
      foregroundColor: Theme.of(context).colorScheme.onSurfaceVariant,
      minimumSize: const Size(0, 44),
      padding: EdgeInsets.zero,
      visualDensity: VisualDensity.standard,
    ),
    onPressed: () => _openExternal(context, url),
    child: Text(
      label,
      style: TextStyle(
        fontSize: 12.5,
        fontWeight: FontWeight.w500,
        decoration: TextDecoration.underline,
        decorationThickness: 1,
        decorationColor: Theme.of(context).colorScheme.onSurfaceVariant
            .withValues(alpha: .45),
      ),
    ),
  );
}

Future<void> _openExternal(BuildContext context, String url) async {
  await runUi(context, () async {
    final opened = await launchUrl(
      Uri.parse(url),
      mode: LaunchMode.externalApplication,
    );
    if (!opened && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Не удалось открыть браузер.')),
      );
    }
  });
}
