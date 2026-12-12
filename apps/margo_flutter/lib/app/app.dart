import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../data/models.dart';
import '../data/motivation.dart';
import '../sync/controller.dart';
import '../notifications/notification_adapter.dart';
import '../features/onboarding/auth_screen.dart';
import '../features/daily_article/article_screen.dart';
import '../features/library/library_screen.dart';
import '../features/statistics/statistics_screen.dart';
import '../features/settings/profile_screen.dart';
import 'app_fonts.dart';
import 'theme.dart';
import 'widgets.dart';
import '../updates/app_updates.dart';
import '../updates/update_widgets.dart';

// Keep the dock mounted while the primary destination changes.
Page<void> _tabPage(int section, Widget child) => NoTransitionPage<void>(
  key: const ValueKey('margo-tabs'),
  child: AppShell(section: section, child: child),
);

final appRouter = GoRouter(
  routes: [
    GoRoute(path: '/', pageBuilder: (_, _) => _tabPage(0, const TodayScreen())),
    GoRoute(
      path: '/library',
      pageBuilder: (_, _) => _tabPage(1, const LibraryScreen()),
    ),
    GoRoute(
      path: '/statistics',
      pageBuilder: (_, _) => _tabPage(2, const StatisticsScreen()),
    ),
    GoRoute(
      path: '/profile',
      pageBuilder: (_, _) => _tabPage(3, const ProfileScreen()),
    ),
    GoRoute(
      path: '/onboarding',
      builder: (_, _) =>
          const AppShell(section: 3, child: ProfileScreen(onboarding: true)),
    ),
    GoRoute(
      path: '/article/:id',
      builder: (_, state) => AppShell(
        section: 1,
        child: ArticleScreen(id: state.pathParameters['id']!),
      ),
    ),
  ],
);

class MargoApp extends ConsumerStatefulWidget {
  const MargoApp({super.key});
  @override
  ConsumerState<MargoApp> createState() => _MargoAppState();
}

class _MargoAppState extends ConsumerState<MargoApp>
    with WidgetsBindingObserver {
  AppFont? _displayedFont;
  Timer? _updateTimer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    Future.microtask(() => ref.read(themeProvider.notifier).load());
    if (kReleaseMode) {
      Future.microtask(() => ref.read(appUpdatesProvider).check());
      _updateTimer = Timer.periodic(const Duration(hours: 1), (_) {
        unawaited(ref.read(appUpdatesProvider).check());
      });
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _updateTimer?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      if (kReleaseMode) unawaited(ref.read(appUpdatesProvider).check());
      unawaited(ref.read(sessionProvider.notifier).refresh());
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(sessionProvider, (previous, next) {
      final data = next.asData?.value;
      if (data == null) return;
      notifications.update(data).catchError((Object e) {
        notifications.error = e.toString();
      });
    });
    final font = ref.watch(appFontProvider.select((result) => result.value));
    final fontChanged = font != _displayedFont;
    _displayedFont = font;
    return MaterialApp.router(
      title: 'MARGO',
      debugShowCheckedModeBanner: false,
      theme: margoTheme(
        Brightness.light,
        fontFamily: font?.family,
        headlinesOnly: font?.headlinesOnly ?? false,
      ),
      darkTheme: margoTheme(
        Brightness.dark,
        fontFamily: font?.family,
        headlinesOnly: font?.headlinesOnly ?? false,
      ),
      themeAnimationDuration: fontChanged
          ? Duration.zero
          : kThemeAnimationDuration,
      themeMode: ref.watch(themeProvider),
      routerConfig: appRouter,
      builder: (context, child) => Column(
        children: [
          const UpdateStatus(compact: true),
          Expanded(child: child!),
        ],
      ),
      locale: const Locale('ru'),
      supportedLocales: const [Locale('ru'), Locale('en')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
    );
  }
}

class AppShell extends ConsumerStatefulWidget {
  final int section;
  final Widget child;
  const AppShell({super.key, required this.section, required this.child});
  @override
  ConsumerState<AppShell> createState() => _AppShellState();
}

class _AppShellState extends ConsumerState<AppShell>
    with WidgetsBindingObserver {
  final scroll = ScrollController();
  bool firstSync = false;
  bool _entryPending = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && widget.child is TodayScreen) {
      setState(() => _entryPending = true);
    }
  }

  void _onTodayEntry(AppData data) {
    if (widget.child is! TodayScreen ||
        data.profile?['onboarded'] != true ||
        data.motivation?['initial_choice_pending'] == true ||
        data.isDemo) {
      _entryPending = true;
      return;
    }
    if (!_entryPending) return;
    _entryPending = false;
    if (data.motivation?['active_expedition'] == null ||
        !supportsAction(data.motivation, 'visit_expedition')) {
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted ||
          widget.child is! TodayScreen ||
          WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed ||
          ModalRoute.of(context)?.isCurrent != true) {
        return;
      }
      unawaited(ref.read(sessionProvider.notifier).visitExpedition(data));
    });
  }

  static const paths = ['/', '/library', '/statistics', '/profile'];
  static const labels = ['Сегодня', 'Библиотека', 'Хроника', 'Профиль'];
  static const icons = [
    Icons.wb_sunny_outlined,
    Icons.auto_stories_outlined,
    Icons.bar_chart_outlined,
    Icons.person_outline,
  ];
  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    scroll.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(covariant AppShell oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.section != widget.section) firstSync = false;
    if (oldWidget.child.runtimeType != widget.child.runtimeType &&
        scroll.hasClients) {
      scroll.jumpTo(0);
    }
  }

  void go(int index) => context.go(paths[index]);

  Widget connectionControls(AppData data, {required bool showLabel}) {
    final theme = Theme.of(context);
    final status = data.isDemo
        ? 'Деморежим'
        : data.online
        ? 'В сети'
        : 'Нет связи';
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Tooltip(
          message: data.isDemo
              ? 'Деморежим · без сервера'
              : data.online
              ? 'Синхронизировано'
              : 'Нет связи · доступны загруженные карточки',
          child: Row(
            children: [
              Icon(
                data.isDemo
                    ? Icons.science_outlined
                    : data.online
                    ? Icons.cloud_done_outlined
                    : Icons.cloud_off_outlined,
                size: 18,
                color: theme.colorScheme.onSurfaceVariant,
              ),
              if (showLabel) ...[
                const SizedBox(width: 6),
                Text(status, style: theme.textTheme.bodySmall),
              ],
            ],
          ),
        ),
        if (data.pending > 0)
          Padding(
            padding: const EdgeInsets.only(left: 8),
            child: Text('${data.pending}', style: theme.textTheme.labelSmall),
          ),
        if (!data.isDemo)
          IconButton(
            tooltip: 'Синхронизировать · Ctrl+R',
            onPressed: () => ref.read(sessionProvider.notifier).refresh(),
            icon: const Icon(Icons.sync, size: 20),
          ),
      ],
    );
  }

  Widget body(AppData data, bool wide) {
    final window = MediaQuery.sizeOf(context);
    final narrow = window.width <= 360;
    final gutter = wide
        ? editionWideGutter
        : narrow
        ? 16.0
        : editionMobileGutter;
    final profileName = data.profile!['name'] as String;
    return SafeArea(
      child: Column(
        children: [
          Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(
                maxWidth: editionMaxWidth + 2 * editionWideGutter,
              ),
              child: Padding(
                padding: EdgeInsets.symmetric(horizontal: gutter),
                child: Row(
                  children: [
                    const Expanded(child: Brand(compact: true)),
                    if (widget.child is TodayScreen) ...[
                      const SizedBox(width: 10),
                      Flexible(
                        fit: FlexFit.tight,
                        child: Tooltip(
                          message: profileName,
                          excludeFromSemantics: true,
                          child: Text(
                            profileName,
                            textAlign: TextAlign.end,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: narrow
                                ? Theme.of(context).textTheme.labelMedium
                                : Theme.of(context).textTheme.labelLarge,
                          ),
                        ),
                      ),
                    ],
                    const SizedBox(width: 10),
                    connectionControls(data, showLabel: wide),
                  ],
                ),
              ),
            ),
          ),
          const Divider(height: 1),
          if (data.message != null ||
              (data.isDemo && widget.child is TodayScreen))
            Container(
              width: double.infinity,
              padding: EdgeInsets.symmetric(
                horizontal: wide ? editionWideGutter : editionMobileGutter,
                vertical: 7,
              ),
              color: Theme.of(context).colorScheme.surfaceContainer,
              child: Text(
                data.isDemo
                    ? 'Деморежим · Без аккаунта. Действия сохраняются на устройстве.'
                    : data.message!,
                style: const TextStyle(fontSize: 11),
              ),
            ),
          if (widget.child is LibraryScreen &&
              data.profile?['onboarded'] == true)
            Expanded(child: LibraryScreen(scrollController: scroll))
          else
            Expanded(
              child: SelectionArea(
                child: SingleChildScrollView(
                  controller: scroll,
                  padding: EdgeInsets.fromLTRB(
                    gutter,
                    wide ? 32 : (window.height <= 520 ? 16 : 20),
                    gutter,
                    28,
                  ),
                  child: Align(
                    alignment: Alignment.topCenter,
                    child: ConstrainedBox(
                      constraints: BoxConstraints(
                        maxWidth: switch (widget.child) {
                          TodayScreen() => editionMaxWidth,
                          ArticleScreen() => editionReadingWidth,
                          _ => 990,
                        },
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (widget.child is ArticleScreen)
                            TextButton.icon(
                              onPressed: () =>
                                  context.canPop() ? context.pop() : go(1),
                              icon: const Icon(Icons.arrow_back, size: 17),
                              label: const Text('В библиотеку'),
                            ),
                          if (data.profile!['onboarded'] != true)
                            const ProfileScreen(onboarding: true)
                          else
                            widget.child,
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ref
        .watch(sessionProvider)
        .when(
          loading: () =>
              const Scaffold(body: Center(child: CircularProgressIndicator())),
          error: (error, _) => Scaffold(
            body: Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text('Не удалось открыть локальные данные.'),
                  const SizedBox(height: 15),
                  FilledButton(
                    onPressed: () => ref.invalidate(sessionProvider),
                    child: const Text('Повторить'),
                  ),
                ],
              ),
            ),
          ),
          data: (data) {
            _onTodayEntry(data);
            if (!data.signedIn) return const AuthScreen();
            if (!firstSync) {
              firstSync = true;
              Future.microtask(
                () => ref.read(sessionProvider.notifier).refresh(),
              );
            }
            final wide = MediaQuery.sizeOf(context).width >= 900;
            final scaffold = Scaffold(
              bottomNavigationBar: EditorialDock(
                labels: labels,
                icons: icons,
                selected: widget.section,
                onSelect: go,
              ),
              body: body(data, wide),
            );
            return CallbackShortcuts(
              bindings: {
                for (var i = 0; i < 4; i++)
                  SingleActivator(
                    [
                      LogicalKeyboardKey.digit1,
                      LogicalKeyboardKey.digit2,
                      LogicalKeyboardKey.digit3,
                      LogicalKeyboardKey.digit4,
                    ][i],
                    control: true,
                  ): () =>
                      go(i),
                const SingleActivator(
                  LogicalKeyboardKey.keyR,
                  control: true,
                ): () =>
                    ref.read(sessionProvider.notifier).refresh(),
                const SingleActivator(
                  LogicalKeyboardKey.keyS,
                  control: true,
                ): () {
                  final article = data.today?['article'] as Json?;
                  if (article != null) {
                    ref
                        .read(sessionProvider.notifier)
                        .act(
                          article['id'] as String,
                          'saved',
                          data.interaction(article['id'] as String)['saved'] !=
                              true,
                        );
                  }
                },
              },
              child: Focus(autofocus: true, child: scaffold),
            );
          },
        );
  }
}
