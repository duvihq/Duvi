import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app.dart';

void main() {
  LicenseRegistry.addLicense(() async* {
    yield LicenseEntryWithLineBreaks(const [
      'kubai-icons',
    ], await rootBundle.loadString('assets/icons/Kubai-LICENSE.txt'));
    yield LicenseEntryWithLineBreaks(const [
      'Duvi Sans (Noto Sans CJK SC subset)',
    ], await rootBundle.loadString('assets/fonts/OFL.txt'));
  });
  runApp(const ProviderScope(child: DuviApp()));
}
