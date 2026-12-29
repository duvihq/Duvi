import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import 'core/domain/study_plan.dart';
import 'features/byok/byok_screen.dart';
import 'features/concepts/concept_screen.dart';
import 'features/desk/desk.dart';
import 'features/desk/plan.dart';
import 'features/desk/study_calendar.dart';
import 'features/desk/study_controller.dart';
import 'features/lesson/lesson.dart';
import 'features/paper/capture.dart';
import 'features/paper/results.dart';
import 'features/planner/planner_screen.dart';
import 'features/quiz/quiz_history_screen.dart';
import 'features/quiz/quiz_screen.dart';
import 'features/reference/reference.dart';
import 'features/settings/settings_screen.dart';
import 'features/video/video_screen.dart';
import 'ui/progress_notice.dart';
import 'ui/studio.dart';

final _router = GoRouter(
  routes: [
    GoRoute(
      path: '/',
      builder: (context, state) => const PlannerScreen(),
      routes: [
        GoRoute(
          path: 'videos',
          builder: (_, state) => VideoStudioScreen(
            initialLessonId: state.uri.queryParameters['lesson'],
            review: state.uri.queryParameters['review'] == '1',
          ),
        ),
        GoRoute(path: 'capture', builder: (_, _) => const Capture()),
        GoRoute(
          path: 'capture/sample',
          builder: (_, _) => const Capture(sample: true),
        ),
        GoRoute(path: 'byok', builder: (_, _) => const ByokScreen()),
        GoRoute(path: 'plan', builder: (_, _) => const PlanScreen()),
        GoRoute(path: 'desk', builder: (_, _) => const Desk()),
        GoRoute(path: 'reference', builder: (_, _) => const Reference()),
        GoRoute(path: 'concepts', builder: (_, _) => const ConceptLibrary()),
        GoRoute(
          path: 'concepts/:slug',
          builder: (_, state) => ConceptScreen(state.pathParameters['slug']!),
        ),
        GoRoute(path: 'diagnosis', builder: (_, _) => const Results()),
        GoRoute(path: 'school', builder: (_, _) => const School()),
        GoRoute(
          path: 'lesson/model',
          builder: (_, _) => const Lesson(StudyTask.repair, model: true),
        ),
        for (final task in [
          StudyTask.review,
          StudyTask.repair,
          StudyTask.preview,
        ])
          GoRoute(path: 'lesson/${task.name}', builder: (_, _) => Lesson(task)),
        GoRoute(
          path: 'quiz',
          builder: (_, state) => Consumer(
            builder: (_, ref, _) => QuizScreen(
              historyStore: ref.watch(quizHistoryProvider),
              onComplete: ref.read(studyProvider.notifier).grade,
              onHistoryCleared: ref
                  .read(studyProvider.notifier)
                  .dropClearedQuiz,
              entry: state.uri.queryParameters['start'] == '1'
                  ? QuizEntry.firstQuestion
                  : QuizEntry.intro,
            ),
          ),
        ),
        GoRoute(
          path: 'history',
          builder: (context, state) => Consumer(
            builder: (context, ref, _) => QuizHistoryScreen(
              historyStore: ref.watch(quizHistoryProvider),
              onHistoryCleared: ref
                  .read(studyProvider.notifier)
                  .dropClearedQuiz,
            ),
          ),
        ),
        GoRoute(path: 'settings', builder: (_, _) => const SettingsRoute()),
      ],
    ),
  ],
);

class DuviApp extends StatelessWidget {
  const DuviApp({super.key});

  @override
  Widget build(BuildContext context) {
    return StudyCalendar(
      child: MaterialApp.router(
        title: 'Duvi',
        theme: studioTheme(),
        debugShowCheckedModeBanner: false,
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        supportedLocales: const [Locale('zh', 'CN')],
        builder: (_, child) => ProgressNotice(child: child!),
        routerConfig: _router,
      ),
    );
  }
}
