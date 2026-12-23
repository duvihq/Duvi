import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app.dart';
import 'core/learning_progress.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  LicenseRegistry.addLicense(() async* {
    yield LicenseEntryWithLineBreaks(const [
      'kubai-icons',
    ], await rootBundle.loadString('assets/icons/Kubai-LICENSE.txt'));
    yield LicenseEntryWithLineBreaks(const [
      'Duvi Sans (Noto Sans CJK SC subset)',
    ], await rootBundle.loadString('assets/fonts/OFL.txt'));
  });
  final progress = await LearningProgress.open();
  runApp(
    ProviderScope(
      overrides: [progressProvider.overrideWithValue(progress)],
      child: const DuviApp(),
    ),
  );
}
