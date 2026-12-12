import 'package:timezone/timezone.dart' as tz;

import 'models.dart';

String dayKey(DateTime date) =>
    '${date.year}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';

List<Json> jsonList(dynamic value) => (value as List? ?? []).cast<Json>();

bool supportsAction(Json? state, String action) {
  if (state?['supported'] != true) return false;
  final capabilities = state!['capabilities'] as List? ?? const [];
  return switch (action) {
    'visit_expedition' => capabilities.contains('expedition_visits'),
    'choose_personal' => capabilities.contains('initial_route_choice'),
    _ => true,
  };
}

tz.Location _location(Json snapshot, [String? name]) => tz.getLocation(
  name ?? snapshot['profile']?['timezone'] as String? ?? 'Europe/Moscow',
);

String _scheduled(
  Json snapshot,
  DateTime instant,
  int days, {
  bool midnight = false,
  String? zone,
}) {
  final location = _location(snapshot, zone);
  final local = tz.TZDateTime.from(instant, location);
  return tz.TZDateTime(
    location,
    local.year,
    local.month,
    local.day + days,
    midnight ? 0 : local.hour,
    midnight ? 0 : local.minute,
    midnight ? 0 : local.second,
  ).toUtc().toIso8601String();
}

/// Rebuild derived progress from persisted events, including when a week changes
/// while offline. The caller owns a copy of the snapshot.
void refreshMotivation(Json snapshot, {DateTime? instant}) {
  final state = snapshot['motivation'] as Json?;
  if (state == null) return;
  instant ??= DateTime.now().toUtc();
  final location = _location(snapshot);
  final local = tz.TZDateTime.from(instant, location);
  final monday = tz.TZDateTime(
    location,
    local.year,
    local.month,
    local.day - local.weekday + 1,
  );
  final end = tz.TZDateTime(
    location,
    monday.year,
    monday.month,
    monday.day + 7,
  );
  final events = jsonList(state['reading_events']);
  final readIds = events.map((event) => event['article_id']).toSet();
  final knownIds = jsonList(snapshot['interactions'])
      .where((interaction) => interaction['feedback'] == 'known')
      .map((interaction) => interaction['article_id'])
      .toSet();
  state['week_start'] = dayKey(monday);
  state['weekly_days'] = events
      .map((event) => event['local_date'] as String)
      .where(
        (day) =>
            day.compareTo(dayKey(monday)) >= 0 &&
            day.compareTo(dayKey(end)) < 0,
      )
      .toSet()
      .length;
  final routes = jsonList(state['expeditions']);
  for (final route in routes) {
    final steps = jsonList(route['steps']);
    for (final step in steps) {
      step['read'] = readIds.contains(step['article_id']);
      step['known'] = knownIds.contains(step['article_id']);
    }
    route['completed'] = steps
        .where((step) => step['read'] == true || step['known'] == true)
        .length;
    route['next_article'] = steps
        .where((step) => step['read'] != true && step['known'] != true)
        .firstOrNull;
    if (route['enrolled'] == true) {
      route['completed_at'] = route['completed'] == route['total']
          ? route['completed_at'] ?? instant.toUtc().toIso8601String()
          : null;
    }
  }
  final activeId = (state['active_expedition'] as Json?)?['id'];
  state['active_expedition'] = routes
      .where((route) => route['id'] == activeId)
      .firstOrNull;
  final reviews = jsonList(state['reviews'])
      .where((review) => readIds.contains(review['article_id']))
      .toList();
  for (final question in jsonList(state['questions'])) {
    if (!readIds.contains(question['article_id']) ||
        reviews.any((review) => review['id'] == question['id'])) {
      continue;
    }
    final event = events.firstWhere(
      (event) => event['article_id'] == question['article_id'],
    );
    reviews.add({
      ...question,
      'answer': null,
      'answered_at': null,
      'repetitions': 0,
      'version': 0,
      'due_at': _scheduled(
        snapshot,
        DateTime.parse(event['read_at'] as String),
        3,
        zone: event['timezone'] as String?,
      ),
    });
  }
  for (final review in reviews) {
    review['due'] = !DateTime.parse(review['due_at'] as String)
        .isAfter(instant);
  }
  reviews.sort(
    (a, b) => (a['due_at'] as String).compareTo(b['due_at'] as String),
  );
  state['reviews'] = reviews;
}

void overlayReading(Json snapshot, Json operation, Json interaction) {
  final state = snapshot['motivation'] as Json?;
  if (state == null) return;
  final id = operation['article_id'];
  final events = jsonList(state['reading_events']).toList();
  if (operation['value'] == true) {
    if (!events.any((event) => event['article_id'] == id)) {
      final instant = DateTime.parse(interaction['read_at'] as String);
      final zone =
          operation['read_timezone'] as String? ??
          snapshot['profile']?['timezone'] as String? ??
          'Europe/Moscow';
      events.add({
        'article_id': id,
        'read_at': instant.toUtc().toIso8601String(),
        'local_date': dayKey(
          tz.TZDateTime.from(instant, _location(snapshot, zone)),
        ),
        'timezone': zone,
      });
    }
  } else {
    events.removeWhere((event) => event['article_id'] == id);
  }
  state['reading_events'] = events;
  refreshMotivation(snapshot);
}

void overlayMotivation(Json snapshot, Json operation) {
  final state = snapshot['motivation'] as Json?;
  // Login restores the outbox over a profile-only snapshot. Keep the operation
  // queued; its optimistic display can wait for a supported server snapshot.
  if (state == null || state['supported'] != true) return;
  final action = operation['action'];
  if (action == 'visit_expedition' ||
      !supportsAction(state, action as String)) {
    return;
  }
  final version = operation['base_version'] as int;
  final versions = state['versions'] as Json;
  if (action == 'goal' ||
      action == 'start_expedition' ||
      action == 'choose_personal') {
    final field = action == 'goal' ? 'goal' : 'expedition';
    if ((versions[field] as int? ?? 0) > version) return;
    if (action == 'goal') {
      state['weekly_goal'] = operation['value'];
    } else if (action == 'start_expedition') {
      final route = jsonList(state['expeditions'])
          .where((route) => route['id'] == operation['target_id'])
          .firstOrNull;
      if (route == null) return;
      route['enrolled'] = true;
      route['started_at'] ??= operation['occurred_at'];
      state['active_expedition'] = route;
    }
    if (field == 'expedition' && state['initial_choice_pending'] == true) {
      state['choice_queued'] = true;
    }
    versions[field] = version + 1;
  } else {
    final review = jsonList(state['reviews'])
        .where((review) => review['id'] == operation['target_id'])
        .firstOrNull;
    if (review == null) return;
    if ((review['version'] as int? ?? 0) > version) return;
    final instant = DateTime.parse(operation['occurred_at'] as String);
    if (action == 'answer') {
      final repetitions = review['repetitions'] as int? ?? 0;
      review['answer'] = operation['value'];
      review['answered_at'] = operation['occurred_at'];
      review['repetitions'] = repetitions + 1;
      review['due_at'] = _scheduled(
        snapshot,
        instant,
        repetitions == 0 ? 3 : 7,
        zone: operation['timezone'] as String?,
      );
    } else {
      review['due_at'] = _scheduled(
        snapshot,
        instant,
        1,
        midnight: true,
        zone: operation['timezone'] as String?,
      );
    }
    review['version'] = version + 1;
  }
  refreshMotivation(snapshot);
}

Json ensureDemoMotivation(Json snapshot, List<Json> articles) {
  if (snapshot['motivation'] != null) return snapshot;
  final route = <String, dynamic>{
    'id': 'demo-discoveries',
    'title': 'Четыре открытия MARGO',
    'description': 'Демонстрационная экспедиция по встроенным карточкам.',
    'completed': 0,
    'total': articles.length,
    'available': true,
    'enrolled': true,
    'started_at': DateTime.now().toUtc().toIso8601String(),
    'steps': [
      for (final article in articles)
        {
          'article_id': article['id'],
          'title': article['title'],
          'hook': article['reading']?['hook'] ?? article['summary'],
          'available': true,
          'read': false,
        },
    ],
  };
  snapshot['motivation'] = <String, dynamic>{
    'supported': true,
    'weekly_goal': 3,
    'weekly_days': 0,
    'reading_events': [],
    'versions': {'goal': 0, 'expedition': 0},
    'active_expedition': route,
    'expeditions': [route],
    'reviews': [],
    'questions': [
      {
        'id': 'demo-antikythera',
        'article_id': 'antikythera',
        'article_title': articles.first['title'],
        'prompt': 'Что предсказывал Антикитерский механизм?',
        'choices': [
          'Движение небесных тел',
          'Извержения вулканов',
          'Изменения уровня моря',
        ],
        'correct_index': 0,
        'explanation': 'Бронзовые шестерёнки механизма помогали предсказывать движение небесных тел.',
        'source': articles.first['url'],
        'demo': true,
      },
    ],
  };
  for (final interaction in jsonList(snapshot['interactions'])) {
    if (interaction['read_at'] == null) continue;
    overlayReading(snapshot, {
      'article_id': interaction['article_id'],
      'value': true,
    }, interaction);
  }
  refreshMotivation(snapshot);
  return snapshot;
}
