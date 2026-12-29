import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';

import '../domain/gps_test_meter.dart';

enum GpsAccess {
  granted,

  /// Refused, but the phone may ask again.
  denied,

  /// Refused for good: only the phone's settings can change it.
  blocked,

  /// Allowed with an approximate location, which cannot measure a run.
  approximate,

  /// Location is switched off for the whole phone.
  off,
  unavailable,
}

abstract class GpsSource {
  /// False where a test cannot be measured (web and desktop).
  bool get supported;

  /// Asks for permission if the phone has not decided yet.
  Future<GpsAccess> requestAccess();

  /// Positions about once a second, also with the screen locked, until the
  /// listener cancels. Listen only after access is granted.
  Stream<GpsFix> get fixes;

  /// Opens the settings page that can fix [access].
  Future<void> openSettings(GpsAccess access);
}

class PhoneGpsSource implements GpsSource {
  const PhoneGpsSource();

  @override
  bool get supported =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.iOS ||
          defaultTargetPlatform == TargetPlatform.android);

  @override
  Future<GpsAccess> requestAccess() async {
    if (!supported) return GpsAccess.unavailable;
    try {
      if (!await Geolocator.isLocationServiceEnabled()) return GpsAccess.off;
      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
      if (permission == LocationPermission.deniedForever) return GpsAccess.blocked;
      if (permission != LocationPermission.whileInUse &&
          permission != LocationPermission.always) {
        return GpsAccess.denied;
      }
      final accuracy = await Geolocator.getLocationAccuracy();
      return accuracy == LocationAccuracyStatus.reduced
          ? GpsAccess.approximate
          : GpsAccess.granted;
    } on Exception {
      return GpsAccess.unavailable;
    }
  }

  @override
  Stream<GpsFix> get fixes => Geolocator.getPositionStream(
    locationSettings: defaultTargetPlatform == TargetPlatform.iOS
        ? AppleSettings(
            accuracy: LocationAccuracy.bestForNavigation,
            activityType: ActivityType.fitness,
            // Started in the open app, so "While Using" permission is enough
            // to go on with the screen locked. iOS shows its blue indicator.
            allowBackgroundLocationUpdates: true,
            showBackgroundLocationIndicator: true,
          )
        : AndroidSettings(
            accuracy: LocationAccuracy.best,
            intervalDuration: const Duration(seconds: 1),
            // A foreground service keeps measuring with the screen locked.
            foregroundNotificationConfig: const ForegroundNotificationConfig(
              notificationTitle: 'Fitness test',
              notificationText: 'Measuring your distance with GPS',
              notificationChannelName: 'Fitness test',
              notificationIcon: AndroidResource(name: 'ic_workout_notification'),
              enableWakeLock: true,
              setOngoing: true,
            ),
          ),
  ).map(
    (position) => GpsFix(
      time: position.timestamp,
      latitude: position.latitude,
      longitude: position.longitude,
      accuracyM: position.hasAccuracy ? position.accuracy : double.infinity,
    ),
  );

  @override
  Future<void> openSettings(GpsAccess access) async {
    if (access == GpsAccess.off) {
      await Geolocator.openLocationSettings();
    } else {
      await Geolocator.openAppSettings();
    }
  }
}

final gpsSourceProvider = Provider<GpsSource>((ref) => const PhoneGpsSource());

/// Tells the runner the test is over: a vibration, and a notification with
/// sound when notifications are already allowed. It never asks for permission.
final testFinishAlertProvider = Provider<Future<void> Function()>(
  (ref) => _alertTestFinished,
);

Future<void> _alertTestFinished() async {
  try {
    await HapticFeedback.vibrate();
    await FlutterLocalNotificationsPlugin().show(
      id: 7102,
      title: 'Fitness test finished',
      body: 'You can slow down now. Open the app to see your result.',
      notificationDetails: const NotificationDetails(
        android: AndroidNotificationDetails(
          'fitness_tests',
          'Fitness test results',
          channelDescription: 'Tells you when a fitness test is over',
          importance: Importance.high,
          priority: Priority.high,
        ),
        iOS: DarwinNotificationDetails(presentSound: true),
      ),
    );
  } catch (_) {
    // Only a cue: the result is on the screen either way.
  }
}
