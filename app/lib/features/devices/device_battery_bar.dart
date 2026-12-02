import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../core/theme.dart';
import '../../data/device_repository.dart';

/// Battery of the paired Fitbit, like the Google Health app shows it.
/// [DeviceBatteryBar.compact] is a pill in the Today header and hides itself
/// when there is no device; [DeviceBatteryBar.detail] goes in the Settings
/// Google Health card and explains how to make the battery appear.
class DeviceBatteryBar extends ConsumerWidget {
  const DeviceBatteryBar.compact({super.key, this.now}) : detail = false;
  const DeviceBatteryBar.detail({super.key, this.now}) : detail = true;

  final bool detail;

  /// Clock for "Synced 12 min ago"; tests pass a fixed time.
  final DateTime Function()? now;

  static const noDeviceText =
      'Battery shows after the next sync. If it does not appear, reconnect '
      'Google Health with Manage connection to allow device info.';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final device = ref.watch(pairedDeviceProvider).value;
    if (device == null) {
      if (!detail || ref.watch(pairedDeviceProvider).isLoading) {
        return const SizedBox.shrink();
      }
      return Padding(
        padding: const EdgeInsets.only(top: AppSpace.l),
        child: Text(
          noDeviceText,
          key: const Key('device-battery-empty'),
          style: Theme.of(context).textTheme.bodySmall?.copyWith(
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ),
      );
    }
    final at = (now ?? DateTime.now)();
    if (!detail) return _BatteryPill(device: device, now: at);
    return Padding(
      padding: const EdgeInsets.only(top: AppSpace.l),
      child: _BatteryContent(device: device, detail: true, now: at),
    );
  }
}

/// Spoken summary, e.g. "Fitbit Air battery 72 percent, synced 12 minutes ago".
String batteryLabel(PairedDevice device, DateTime now) {
  final level = device.batteryLevel;
  final spoken = level != null
      ? '$level percent'
      : (device.batteryStatus?.name ?? 'unknown');
  final ago = device.lastSyncTime == null
      ? 'last sync unknown'
      : syncedAgo(device.lastSyncTime, now)
          .replaceFirst('Synced', 'synced')
          .replaceFirst(' min ', ' minutes ');
  return '${device.displayName} battery $spoken, $ago';
}

String batteryText(PairedDevice device) => device.batteryLevel != null
    ? '${device.batteryLevel}%'
    : switch (device.batteryStatus) {
        BatteryStatus.high => 'High',
        BatteryStatus.medium => 'Medium',
        BatteryStatus.low => 'Low',
        BatteryStatus.empty => 'Empty',
        null => '—',
      };

/// The Today header pill: tracker icon and battery, like Google Health.
/// Tapping it opens Settings, where the detail lives.
class _BatteryPill extends StatelessWidget {
  const _BatteryPill({required this.device, required this.now});
  final PairedDevice device;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final fill = device.batteryFill;
    final low = fill != null && fill < 20;
    return Semantics(
      button: true,
      label: batteryLabel(device, now),
      excludeSemantics: true,
      child: Material(
        key: const Key('device-battery-pill'),
        color: scheme.surfaceContainerHigh,
        shape: const StadiumBorder(),
        child: InkWell(
          customBorder: const StadiumBorder(),
          onTap: () => GoRouter.maybeOf(context)?.go('/settings'),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 6, 14, 6),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.watch_outlined,
                  size: 18,
                  color: low ? scheme.error : scheme.onSurfaceVariant,
                ),
                const SizedBox(width: 6),
                Text(
                  batteryText(device),
                  key: const Key('device-battery-percent'),
                  style: theme.textTheme.labelLarge?.copyWith(
                    fontWeight: FontWeight.w500,
                    color: low ? scheme.error : scheme.onSurface,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Bar colour: calm at 50% and above, a warning from 20%, an alert below.
Color batteryColor(int fill, ColorScheme scheme) {
  if (fill >= 50) return scheme.primary;
  if (fill >= 20) return AppColors.points;
  return scheme.error;
}

String syncedAgo(DateTime? time, DateTime now) {
  if (time == null) return 'Last sync unknown';
  final minutes = now.difference(time).inMinutes;
  if (minutes < 1) return 'Synced just now';
  if (minutes < 60) return 'Synced $minutes min ago';
  final hours = minutes ~/ 60;
  if (hours < 24) return 'Synced $hours h ago';
  final days = hours ~/ 24;
  return 'Synced $days ${days == 1 ? 'day' : 'days'} ago';
}

class _BatteryContent extends StatelessWidget {
  const _BatteryContent({
    required this.device,
    required this.detail,
    required this.now,
  });

  final PairedDevice device;
  final bool detail;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final fill = device.batteryFill;
    final color = fill == null ? scheme.outline : batteryColor(fill, scheme);
    final percent = batteryText(device);
    final ago = syncedAgo(device.lastSyncTime, now);
    return Semantics(
      container: true,
      label: batteryLabel(device, now),
      child: ExcludeSemantics(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(
                  _batteryIcon(fill),
                  key: const Key('device-battery-icon'),
                  size: 20,
                  color: color,
                ),
                const SizedBox(width: AppSpace.s),
                Expanded(
                  child: Text(
                    device.displayName,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      fontWeight: FontWeight.w500,
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                Text(
                  percent,
                  key: const Key('device-battery-percent'),
                  style: theme.textTheme.bodyMedium?.copyWith(
                    fontWeight: FontWeight.w500,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppSpace.s),
            ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(
                key: const Key('device-battery-bar'),
                value: (fill ?? 0) / 100,
                minHeight: 6,
                color: color,
                backgroundColor: scheme.surfaceContainerHighest,
              ),
            ),
            const SizedBox(height: AppSpace.xs),
            Text(
              detail && device.lastSyncTime != null
                  ? '$ago · ${DateFormat('MMM d, h:mm a', 'en_US').format(device.lastSyncTime!.toLocal())}'
                  : ago,
              style: theme.textTheme.bodySmall?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }

  static IconData _batteryIcon(int? fill) {
    if (fill == null) return Icons.battery_unknown_outlined;
    if (fill >= 90) return Icons.battery_full;
    if (fill >= 50) return Icons.battery_5_bar;
    if (fill >= 20) return Icons.battery_3_bar;
    return Icons.battery_alert;
  }
}
