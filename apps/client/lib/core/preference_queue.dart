import 'dart:async';

import 'package:shared_preferences/shared_preferences.dart';

final _tails = Expando<Future<void>>();

/// SharedPreferences.reload replaces the whole in-memory cache, including
/// keys owned by other features. Serialize reloads and writes per cache.
/// Enqueue a complete read/modify/write once, without nesting calls.
Future<T> withPreferenceCache<T>(
  SharedPreferences cache,
  Future<T> Function(SharedPreferences cache) operation,
) async {
  final previous = _tails[cache];
  final ticket = Completer<void>();
  _tails[cache] = ticket.future;
  try {
    if (previous != null) await previous;
    return await operation(cache);
  } finally {
    if (identical(_tails[cache], ticket.future)) _tails[cache] = null;
    ticket.complete();
  }
}
