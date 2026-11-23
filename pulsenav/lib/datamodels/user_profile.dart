import 'json_helpers.dart';
import 'model_support.dart';

enum VisionHearingProfile {
  deafblindTotal,
  deafblindResidualVision,
  caregiverHelper,
  hackathonJudge,
}

class UserProfile {
  static const int displayNameMaxLength = 100;

  final String uid;
  final String? displayName; // max 100 characters
  final bool isAnonymous;
  final VisionHearingProfile visionHearingProfile;
  final String? pairedCaregiverUid;
  final bool onboardingDrillCompleted;
  final DateTime createdAt; // UTC
  final DateTime lastActiveAt; // UTC

  const UserProfile({
    required this.uid,
    this.displayName,
    this.isAnonymous = true,
    this.visionHearingProfile = VisionHearingProfile.deafblindTotal,
    this.pairedCaregiverUid,
    this.onboardingDrillCompleted = false,
    required this.createdAt,
    required this.lastActiveAt,
  });

  factory UserProfile.fromJson(Map<String, dynamic> json) {
    final name = json['displayName'];
    final caregiver = json['pairedCaregiverUid'];
    return UserProfile(
      uid: readString(json['uid'], fallback: ''),
      displayName: name is String
          ? readString(name, fallback: '', maxLength: displayNameMaxLength)
          : null,
      isAnonymous: readBool(json['isAnonymous'], fallback: true),
      visionHearingProfile: readEnum(json['visionHearingProfile'],
          VisionHearingProfile.values, VisionHearingProfile.deafblindTotal),
      pairedCaregiverUid: caregiver is String ? caregiver : null,
      onboardingDrillCompleted:
          readBool(json['onboardingDrillCompleted'], fallback: false),
      createdAt: readUtcTime(json['createdAt']),
      lastActiveAt: readUtcTime(json['lastActiveAt']),
    );
  }

  Map<String, dynamic> toJson() => {
        'uid': uid,
        'displayName': displayName,
        'isAnonymous': isAnonymous,
        'visionHearingProfile': visionHearingProfile.name,
        'pairedCaregiverUid': pairedCaregiverUid,
        'onboardingDrillCompleted': onboardingDrillCompleted,
        'createdAt': isoUtc(createdAt),
        'lastActiveAt': isoUtc(lastActiveAt),
      };

  /// Pass an explicit `null` for [displayName] or [pairedCaregiverUid] to clear it.
  UserProfile copyWith({
    String? uid,
    Object? displayName = kUnset,
    bool? isAnonymous,
    VisionHearingProfile? visionHearingProfile,
    Object? pairedCaregiverUid = kUnset,
    bool? onboardingDrillCompleted,
    DateTime? createdAt,
    DateTime? lastActiveAt,
  }) {
    final name = identical(displayName, kUnset)
        ? this.displayName
        : displayName as String?;
    return UserProfile(
      uid: uid ?? this.uid,
      displayName: name != null && name.length > displayNameMaxLength
          ? name.substring(0, displayNameMaxLength)
          : name,
      isAnonymous: isAnonymous ?? this.isAnonymous,
      visionHearingProfile: visionHearingProfile ?? this.visionHearingProfile,
      pairedCaregiverUid: identical(pairedCaregiverUid, kUnset)
          ? this.pairedCaregiverUid
          : pairedCaregiverUid as String?,
      onboardingDrillCompleted:
          onboardingDrillCompleted ?? this.onboardingDrillCompleted,
      createdAt: createdAt ?? this.createdAt,
      lastActiveAt: lastActiveAt ?? this.lastActiveAt,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is UserProfile &&
      other.uid == uid &&
      other.displayName == displayName &&
      other.isAnonymous == isAnonymous &&
      other.visionHearingProfile == visionHearingProfile &&
      other.pairedCaregiverUid == pairedCaregiverUid &&
      other.onboardingDrillCompleted == onboardingDrillCompleted &&
      other.createdAt == createdAt &&
      other.lastActiveAt == lastActiveAt;

  @override
  int get hashCode => Object.hash(
        uid,
        displayName,
        isAnonymous,
        visionHearingProfile,
        pairedCaregiverUid,
        onboardingDrillCompleted,
        createdAt,
        lastActiveAt,
      );

  @override
  String toString() => 'UserProfile(${toJson()})';
}
