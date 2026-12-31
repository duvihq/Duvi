import 'video_catalog.dart';
import 'video_models.dart';

VideoLesson restoreLesson(VideoLesson lesson, Object? raw) {
  if (raw
      case {
        'focus': final String name,
        'feedback': final String purpose,
        'version': final int version,
      }
      when version >= 2 && version <= 1000000) {
    final focus = lesson.focuses.where((item) => item.name == name).firstOrNull;
    final feedback = VideoFeedbackKind.values
        .where((item) => item.name == purpose)
        .firstOrNull;
    if (focus != null && feedback != null) {
      return adaptLessonDeterministically(
        current: lesson,
        path: (feedback: feedback, focus: focus),
        restoredVersion: version,
      );
    }
  }
  return lesson;
}

Map<String, Object> saveLessonPaths(Iterable<VideoLesson> lessons) => {
  for (final lesson in lessons)
    if (lesson.path case final path?)
      lesson.id: {
        'feedback': path.feedback.name,
        'focus': path.focus.name,
        'version': lesson.version,
      },
};
