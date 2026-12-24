import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../data/game_repository.dart';
import '../../../data/providers.dart';
import '../../today/domain/readiness.dart';
import '../../today/domain/usual.dart';
import '../domain/game.dart';
import '../domain/ozzie_advice.dart';

/// The user's Ozzie in today's mood, the same on every tab. Null until both
/// the game and today's data have loaded, and without a connection.
final ozzieProvider = Provider<GameState?>((ref) {
  final game = ref.watch(gameProvider).value;
  final today = ref.watch(todayDataProvider).value;
  if (game == null || today == null) return null;
  return withReadiness(game, assessReadiness(calculateUsual(today.rows, today.today)));
});

/// Whether Ozzie gives tips outside Play, kept on this device. Null until the
/// saved choice is read, so a hidden Ozzie never flashes up.
final ozzieTipsProvider = NotifierProvider<OzzieTips, bool?>(OzzieTips.new);

class OzzieTips extends Notifier<bool?> {
  static const _key = 'ozzie_tips';

  @override
  bool? build() {
    unawaited(_restore());
    return null;
  }

  Future<void> _restore() async {
    bool? saved;
    try {
      saved = (await SharedPreferences.getInstance()).getBool(_key);
    } catch (_) {
      // No storage (tests, some web contexts): the choice lasts this session.
    }
    if (ref.mounted) state ??= saved ?? true;
  }

  Future<void> set(bool value) async {
    state = value;
    try {
      await (await SharedPreferences.getInstance()).setBool(_key, value);
    } catch (_) {}
  }
}
