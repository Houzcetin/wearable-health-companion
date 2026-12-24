import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../data/heart_rate_repository.dart';

/// "Just now", "14 min ago", "3 h 40 min ago" or "2 days ago".
String timeAgo(DateTime at, DateTime now) {
  final minutes = now.difference(at).inMinutes;
  if (minutes < 1) return 'Just now';
  if (minutes < 60) return '$minutes min ago';
  final hours = minutes ~/ 60;
  if (hours < 24) return minutes % 60 == 0 ? '$hours h ago' : '$hours h ${minutes % 60} min ago';
  final days = hours ~/ 24;
  return days == 1 ? '1 day ago' : '$days days ago';
}

/// "20:06", or "yesterday 23:10" when [at] is on another local day.
String clockTime(DateTime at, DateTime now) {
  final local = at.toLocal(), today = now.toLocal();
  final time = DateFormat('HH:mm').format(local);
  return local.day == today.day && local.month == today.month ? time : 'yesterday $time';
}

/// Rebuilds every minute with the current time, so "14 min ago" stays true
/// while a screen is open.
class EveryMinute extends ConsumerStatefulWidget {
  const EveryMinute({super.key, required this.builder});
  final Widget Function(BuildContext context, DateTime now) builder;
  @override
  ConsumerState<EveryMinute> createState() => _EveryMinuteState();
}

class _EveryMinuteState extends ConsumerState<EveryMinute> {
  late final Timer _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(minutes: 1), (_) => setState(() {}));
  }

  @override
  void dispose() {
    _timer.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(context, ref.watch(nowProvider)());
}
