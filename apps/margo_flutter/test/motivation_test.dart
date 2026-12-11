import 'package:flutter_test/flutter_test.dart';
import 'package:margo/data/models.dart';
import 'package:margo/data/repository.dart';
import 'package:timezone/data/latest.dart' as tz;

Json motivationSnapshot() {
  final route = <String, dynamic>{
    'id': 'journey',
    'title': 'Маршрут',
    'description': 'Два открытия',
    'completed': 0,
    'total': 2,
    'available': true,
    'enrolled': true,
    'steps': [
      {'article_id': 'a', 'title': 'Первый', 'read': false, 'available': true},
      {'article_id': 'b', 'title': 'Второй', 'read': false, 'available': true},
    ],
  };
  return {
    'profile': {'id': 'reader', 'timezone': 'Europe/Moscow'},
    'articles': [],
    'interactions': [],
    'history': [],
    'motivation': {
      'supported': true,
      'weekly_goal': 3,
      'weekly_days': 0,
      'reading_events': [],
      'versions': {'goal': 0, 'expedition': 0},
      'expeditions': [route],
      'active_expedition': route,
      'questions': [
        {
          'id': 'q',
          'article_id': 'a',
          'article_title': 'Первый',
          'prompt': 'Какой вариант?',
          'choices': ['Первый', 'Второй'],
          'correct_index': 0,
          'explanation': 'Пояснение',
          'source': 'https://example.com/a',
        },
      ],
      'reviews': [],
    },
  };
}

Json readingOperation({bool value = true, int version = 0}) => {
  'article_id': 'a',
  'field': 'read',
  'value': value,
  'base_version': version,
  'read_at': DateTime.now().toUtc().toIso8601String(),
  'read_timezone': 'Europe/Moscow',
};

void main() {
  setUpAll(tz.initializeTimeZones);
  test(
    'offline reading immediately updates route and one distinct reading day',
    () {
      final initial = motivationSnapshot();
      final first = MargoRepository.overlay(initial, readingOperation());
      final state = first['motivation'] as Json;
      expect(state['weekly_days'], 1);
      expect(state['active_expedition']['completed'], 1);
      expect(state['active_expedition']['next_article']['article_id'], 'b');
      expect((state['reviews'] as List).single['article_id'], 'a');
      final repeated = MargoRepository.overlay(
        first,
        readingOperation(version: 1),
      );
      expect(repeated['motivation']['reading_events'], hasLength(1));
      expect(repeated['motivation']['weekly_days'], 1);
      expect(initial['motivation']['weekly_days'], 0);
    },
  );

  test('optional answer updates recall without adding days or stops', () {
    final read = MargoRepository.overlay(
      motivationSnapshot(),
      readingOperation(),
    );
    final next = MargoRepository.overlay(read, {
      'kind': 'motivation',
      'action': 'answer',
      'target_id': 'q',
      'value': 1,
      'base_version': 0,
      'occurred_at': DateTime.now().toUtc().toIso8601String(),
      'timezone': 'Europe/Moscow',
    });
    final state = next['motivation'] as Json;
    expect(state['weekly_days'], 1);
    expect(state['active_expedition']['completed'], 1);
    expect(state['reviews'][0]['answer'], 1);
    expect(state['reviews'][0]['repetitions'], 1);
    expect(state['reviews'][0]['version'], 1);
    expect(next['interactions'], hasLength(1));
  });

  test('changing rhythm preserves the journal and does not create an article interaction', () {
    final read = MargoRepository.overlay(
      motivationSnapshot(),
      readingOperation(),
    );
    final next = MargoRepository.overlay(read, {
      'kind': 'motivation',
      'action': 'goal',
      'value': 5,
      'base_version': 0,
      'occurred_at': DateTime.now().toUtc().toIso8601String(),
    });
    expect(next['motivation']['weekly_goal'], 5);
    expect(next['motivation']['versions']['goal'], 1);
    expect(next['motivation']['reading_events'], hasLength(1));
    expect(next['interactions'], hasLength(1));
  });

  test(
    'explicit unread corrects the route and removes its optional recall',
    () {
      final read = MargoRepository.overlay(
        motivationSnapshot(),
        readingOperation(),
      );
      final next = MargoRepository.overlay(
        read,
        readingOperation(value: false, version: 1),
      );
      expect(next['motivation']['weekly_days'], 0);
      expect(next['motivation']['active_expedition']['completed'], 0);
      expect(next['motivation']['reviews'], isEmpty);
    },
  );
}
