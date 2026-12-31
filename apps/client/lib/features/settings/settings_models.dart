import 'dart:typed_data';

typedef Json = Map<String, Object?>;

enum AccountRole { student, guardian }

enum ConsentDecision { granted, withdrawn }

class SettingsProblem implements Exception {
  const SettingsProblem(this.code);

  final String code;
}

class IdentityPolicy {
  const IdentityPolicy({
    required this.roles,
    required this.guardianConsentAge,
    required this.consentVersion,
    required this.inviteMinutes,
    required this.retentionDays,
  });

  factory IdentityPolicy.fromJson(Json json) => IdentityPolicy(
    roles: (json['roles']! as List<Object?>)
        .map((role) => AccountRole.values.byName(role! as String))
        .toSet(),
    guardianConsentAge: json['guardian_consent_age']! as int,
    consentVersion: json['consent_version']! as String,
    inviteMinutes: json['guardian_invite_minutes']! as int,
    retentionDays: json['identity_retention_days']! as int,
  );

  final Set<AccountRole> roles;
  final int guardianConsentAge, inviteMinutes, retentionDays;
  final String consentVersion;
}

class GuardianLink {
  const GuardianLink(this.id, this.boundAt);

  factory GuardianLink.fromJson(Json json) => GuardianLink(
    json['binding_id']! as String,
    DateTime.parse(json['bound_at']! as String),
  );

  final String id;
  final DateTime boundAt;
}

class GuardianInvite {
  const GuardianInvite(this.code, this.expiresAt);

  factory GuardianInvite.fromJson(Json json) => GuardianInvite(
    json['code']! as String,
    DateTime.parse(json['expires_at']! as String),
  );

  final String code;
  final DateTime expiresAt;
}

class ConsentEntry {
  const ConsentEntry(this.version, this.role, this.decision, this.recordedAt);

  factory ConsentEntry.fromJson(Json json) => ConsentEntry(
    json['version']! as String,
    AccountRole.values.byName(json['role']! as String),
    ConsentDecision.values.byName(json['decision']! as String),
    DateTime.parse(json['recorded_at']! as String),
  );

  final String version;
  final AccountRole role;
  final ConsentDecision decision;
  final DateTime recordedAt;
}

class StudentProfile {
  const StudentProfile({
    required this.displayName,
    required this.birthdate,
    required this.expiresAt,
    required this.guardians,
    required this.invitationExpiresAt,
    required this.consentRole,
    required this.consentCurrent,
    required this.consent,
  });

  factory StudentProfile.fromJson(Json json) => StudentProfile(
    displayName: json['display_name']! as String,
    birthdate: DateTime.parse(json['birthdate']! as String),
    expiresAt: DateTime.parse(json['expires_at']! as String),
    guardians: (json['guardians']! as List<Object?>)
        .map((entry) => GuardianLink.fromJson(entry! as Json))
        .toList(),
    invitationExpiresAt: switch (json['invitation_expires_at']) {
      final String value => DateTime.parse(value),
      _ => null,
    },
    consentRole: AccountRole.values.byName(
      json['consent_required_from']! as String,
    ),
    consentCurrent: json['consent_current']! as bool,
    consent: (json['consent']! as List<Object?>)
        .map((entry) => ConsentEntry.fromJson(entry! as Json))
        .toList(),
  );

  final String displayName;
  final DateTime birthdate, expiresAt;
  final DateTime? invitationExpiresAt;
  final List<GuardianLink> guardians;
  final AccountRole consentRole;
  final bool consentCurrent;
  final List<ConsentEntry> consent;
}

class LinkedStudent {
  const LinkedStudent(
    this.link,
    this.displayName,
    this.consentRequired,
    this.consent,
  );

  factory LinkedStudent.fromJson(Json json) => LinkedStudent(
    GuardianLink.fromJson(json['link']! as Json),
    json['display_name']! as String,
    json['consent_required']! as bool,
    (json['consent']! as List<Object?>)
        .map((entry) => ConsentEntry.fromJson(entry! as Json))
        .toList(),
  );

  final GuardianLink link;
  final String displayName;
  final bool consentRequired;
  final List<ConsentEntry> consent;
}

class DeviceSignIn {
  const DeviceSignIn({
    required this.deviceCode,
    required this.userCode,
    required this.verificationUri,
    required this.expiresAt,
    required this.interval,
  });

  final String deviceCode, userCode;
  final Uri verificationUri;
  final DateTime expiresAt;
  final Duration interval;
}

abstract interface class SettingsSignIn {
  Future<DeviceSignIn> start();
  Future<String?> finish(DeviceSignIn signIn, bool Function() active);
}

abstract interface class IdentityAccount {
  Future<IdentityPolicy> policy();
  Future<StudentProfile?> profile();
  Future<StudentProfile> saveProfile(String displayName);
  Future<GuardianInvite> createInvite();
  Future<void> cancelInvite();
  Future<void> revokeGuardian(String bindingId);
  Future<void> acceptInvite(String code);
  Future<List<LinkedStudent>> linkedStudents();
  Future<void> revokeStudent(String bindingId);
  Future<void> studentConsent(String version, ConsentDecision decision);
  Future<void> guardianConsent(
    String bindingId,
    String version,
    ConsentDecision decision,
  );
  Future<Uint8List> exportIdentity();
  Future<void> deleteIdentity();
}
