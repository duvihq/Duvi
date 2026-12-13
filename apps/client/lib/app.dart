import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import 'features/assessment/assessment_screen.dart';

final _router = GoRouter(
  routes: [
    GoRoute(
      path: '/',
      builder: (context, state) => const AssessmentScreen(),
    ),
  ],
);

class DuviApp extends StatelessWidget {
  const DuviApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp.router(
      title: 'Duvi',
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF1D4ED8)),
        useMaterial3: true,
      ),
      routerConfig: _router,
    );
  }
}
