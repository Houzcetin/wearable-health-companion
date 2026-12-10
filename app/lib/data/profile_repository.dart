import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// When the coach moved to its current model provider (back to Claude after a
/// trial on Gemini). Coach consent given before this does not count: people
/// must read the current disclosure and agree again. The server checks the same
/// time (COACH_CONSENT_SINCE).
final coachConsentSince = DateTime.utc(2026, 12, 3, 16, 30);

class Profile {
  const Profile({
    required this.userId,
    required this.timezone,
    this.displayName,
    this.healthConsentAt,
    this.coachConsentAt,
    this.birthYear,
    this.sex,
  });
  factory Profile.fromJson(Map<String, dynamic> json) => Profile(
    userId: json['user_id'] as String,
    timezone: json['timezone'] as String,
    displayName: json['display_name'] as String?,
    healthConsentAt: json['health_consent_at'] == null
        ? null
        : DateTime.parse(json['health_consent_at'] as String),
    coachConsentAt: json['coach_consent_at'] == null
        ? null
        : DateTime.parse(json['coach_consent_at'] as String),
    birthYear: (json['birth_year'] as num?)?.toInt(),
    sex: Sex.fromName(json['sex'] as String?),
  );
  final String userId;
  final String timezone;
  final String? displayName;
  final DateTime? healthConsentAt, coachConsentAt;

  /// Optional; only used to estimate cardio fitness when Fitbit has no value.
  final int? birthYear;

  /// Optional; only used to compare cardio fitness with norms for age and sex.
  final Sex? sex;

  /// Coach consent that covers the current provider.
  bool get hasCoachConsent =>
      coachConsentAt != null && !coachConsentAt!.isBefore(coachConsentSince);
  bool get hasHealthConsent => healthConsentAt != null;
}

abstract class ProfileRepository {
  /// Reads the trigger-created row and updates only timezone, if needed.
  Future<Profile> fetchProfile(String userId);
  Future<void> grantHealthConsent(String userId);
  Future<void> grantCoachConsent(String userId);

  /// Sets or, with null, clears the optional birth year.
  Future<void> setBirthYear(String userId, int? year);

  /// Sets or, with null, clears the optional sex.
  Future<void> setSex(String userId, Sex? sex);
}

/// The sexes published VO2 max norms are split by; stored by [name].
enum Sex {
  female('Female'),
  male('Male');

  const Sex(this.label);
  final String label;

  static Sex? fromName(String? name) =>
      values.where((sex) => sex.name == name).firstOrNull;
}

/// Birth years the database accepts (people aged about 11 to 126).
const minBirthYear = 1900, maxBirthYear = 2015;

class SupabaseProfileRepository implements ProfileRepository {
  SupabaseProfileRepository(
    this._client, {
    Future<String> Function()? deviceTimezone,
  }) : _deviceTimezone = deviceTimezone ?? _localTimezone;
  final SupabaseClient _client;
  final Future<String> Function() _deviceTimezone;

  static Future<String> _localTimezone() async =>
      (await FlutterTimezone.getLocalTimezone()).identifier;

  @override
  Future<Profile> fetchProfile(String userId) async {
    final row = await _client
        .from('profiles')
        .select(
          'user_id,display_name,timezone,health_consent_at,coach_consent_at,'
          'birth_year,sex',
        )
        .eq('user_id', userId)
        .single();
    final timezone = await _deviceTimezone();
    if (timezone.isNotEmpty && timezone != row['timezone']) {
      try {
        await _client
            .from('profiles')
            .update({'timezone': timezone})
            .eq('user_id', userId);
        row['timezone'] = timezone;
      } catch (_) {
        // Keep the stored timezone and allow onboarding to continue.
      }
    }
    return Profile.fromJson(row);
  }

  @override
  Future<void> grantHealthConsent(String userId) => _client
      .from('consent_events')
      .insert({'user_id': userId, 'kind': 'health_data', 'granted': true});

  @override
  Future<void> grantCoachConsent(String userId) => _client
      .from('consent_events')
      .insert({'user_id': userId, 'kind': 'ai_coach', 'granted': true});

  @override
  Future<void> setBirthYear(String userId, int? year) async {
    if (year != null && (year < minBirthYear || year > maxBirthYear)) {
      throw ArgumentError.value(year, 'year');
    }
    await _client
        .from('profiles')
        .update({'birth_year': year})
        .eq('user_id', userId);
  }

  @override
  Future<void> setSex(String userId, Sex? sex) => _client
      .from('profiles')
      .update({'sex': sex?.name})
      .eq('user_id', userId);
}
