// Copyright (c) 2026 Mostakim. All Rights Reserved.
// Proprietary and confidential.

import 'dart:convert';
import 'dart:math';

import 'package:billmaster_pro/core/database/app_database.dart';
import 'package:billmaster_pro/core/errors/app_exception.dart';
import 'package:billmaster_pro/core/security/env_config.dart';
import 'package:billmaster_pro/core/security/rbac.dart';
import 'package:billmaster_pro/core/security/secure_session_store.dart';
import 'package:billmaster_pro/core/utils/billing_clock.dart';
import 'package:billmaster_pro/core/utils/id_generator.dart';
import 'package:billmaster_pro/core/utils/validators.dart';
import 'package:cryptography/cryptography.dart';
import 'package:drift/drift.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class AuthSession {
  const AuthSession({
    required this.profile,
    required this.organization,
    required this.member,
    required this.rbac,
    required this.organizations,
  });

  final Profile profile;
  final Organization organization;
  final OrganizationMember member;
  final RbacGuard rbac;
  final List<Organization> organizations;
}

class AuthRepository {
  AuthRepository({
    required this.db,
    required this.sessionStore,
    BillingClock? clock,
  }) : clock = clock ?? BillingClock();

  final AppDatabase db;
  final SecureSessionStore sessionStore;
  final BillingClock clock;

  Future<String> _hashPassword(String password, String saltBase64) async {
    final pbkdf2 = Pbkdf2(
      macAlgorithm: Hmac.sha256(),
      iterations: 60000,
      bits: 256,
    );
    final key = await pbkdf2.deriveKeyFromPassword(
      password: password,
      nonce: base64Decode(saltBase64),
    );
    final bytes = await key.extractBytes();
    return base64Encode(bytes);
  }

  String _generateSaltBase64() {
    final rng = Random.secure();
    return base64Encode(List<int>.generate(16, (_) => rng.nextInt(256)));
  }

  Future<AuthSession?> restoreSession() async {
    final userId = await sessionStore.getActiveUserId();
    if (userId == null) return null;
    final orgId = await sessionStore.getActiveOrgId();
    return _buildSession(userId, preferredOrgId: orgId);
  }

  /// Registers a new owner account + initial organization with default services.
  /// Works completely offline and optionally syncs with Supabase Auth when configured.
  Future<AuthSession> registerAccount({
    required String fullName,
    required String email,
    required String password,
    required String organizationName,
    String? phone,
    String? address,
  }) async {
    final nameErr = Validators.requiredText(fullName, fieldName: 'Full name');
    if (nameErr != null) throw ValidationException(nameErr);
    final emailErr = Validators.email(email);
    if (emailErr != null) throw ValidationException(emailErr);
    final orgErr = Validators.requiredText(organizationName, fieldName: 'Organization name');
    if (orgErr != null) throw ValidationException(orgErr);
    if (password.length < 6) {
      throw const ValidationException('Password must be at least 6 characters.');
    }

    final normalizedEmail = email.trim().toLowerCase();
    String userId = IdGenerator.uuid();

    // Optional Supabase Auth registration when configured
    if (EnvConfig.isSupabaseConfigured) {
      try {
        final res = await Supabase.instance.client.auth.signUp(
          email: normalizedEmail,
          password: password,
          data: {'full_name': fullName.trim()},
        );
        if (res.user != null) {
          userId = res.user!.id;
        }
      } catch (_) {
        // Proceed with offline account creation; sync engine reconciles when online.
      }
    }

    final existingProfile = await (db.select(db.profiles)
          ..where((t) => t.email.equals(normalizedEmail)))
        .getSingleOrNull();
    if (existingProfile != null) {
      throw const ValidationException(
        'An account with this email already exists on this device. Please sign in.',
      );
    }

    final salt = _generateSaltBase64();
    final passHash = await _hashPassword(password, salt);
    final orgId = IdGenerator.uuid();
    final slug = _makeSlug(organizationName);
    final now = clock.nowUtc();

    await db.transaction(() async {
      await db.into(db.profiles).insert(
            ProfilesCompanion.insert(
              id: userId,
              email: normalizedEmail,
              fullName: fullName.trim(),
              phone: Value(phone?.trim()),
              lastLoginAt: Value(now),
            ),
          );

      await db.into(db.organizations).insert(
            OrganizationsCompanion.insert(
              id: orgId,
              name: organizationName.trim(),
              slug: slug,
              phone: Value(phone?.trim()),
              email: Value(normalizedEmail),
              address: Value(address?.trim()),
              createdBy: Value(userId),
            ),
          );

      final ownerRole = await (db.select(db.roles)
            ..where((t) => t.organizationId.isNull() & t.code.equals('owner')))
          .getSingle();

      await db.into(db.organizationMembers).insert(
            OrganizationMembersCompanion.insert(
              id: IdGenerator.uuid(),
              organizationId: orgId,
              userId: userId,
              roleId: ownerRole.id,
              roleCode: AppRole.owner.code,
              status: const Value('active'),
            ),
          );

      // Store salted PBKDF2 password verifier (never plaintext!)
      await db.into(db.appSettings).insert(
            AppSettingsCompanion.insert(
              id: IdGenerator.uuid(),
              organizationId: orgId,
              settingKey: 'auth_cred:$normalizedEmail',
              settingValueJson: Value(jsonEncode({
                'user_id': userId,
                'salt': salt,
                'hash': passHash,
                'kdf': 'PBKDF2-HMAC-SHA256',
              })),
              updatedBy: Value(userId),
            ),
          );

      await _seedDefaultOrgServicesInTx(orgId);

      await db.writeAuditLog(
        organizationId: orgId,
        actorId: userId,
        actorRole: AppRole.owner.code,
        action: 'auth.registered',
        entityType: 'organization',
        entityId: orgId,
        afterData: {'email': normalizedEmail, 'organization_name': organizationName.trim()},
      );
    });

    await _registerCurrentDevice(organizationId: orgId, userId: userId);
    await sessionStore.setActiveUserId(userId);
    await sessionStore.setActiveOrgId(orgId);

    final session = await _buildSession(userId, preferredOrgId: orgId);
    if (session == null) {
      throw const NotFoundException('Failed to initialize newly created session.');
    }
    return session;
  }

  Future<AuthSession> signIn({
    required String email,
    required String password,
  }) async {
    final normalizedEmail = email.trim().toLowerCase();
    if (normalizedEmail.isEmpty || password.isEmpty) {
      throw const ValidationException('Email and password are required.');
    }

    // Attempt Supabase Auth first if configured
    if (EnvConfig.isSupabaseConfigured) {
      try {
        await Supabase.instance.client.auth.signInWithPassword(
          email: normalizedEmail,
          password: password,
        );
      } catch (_) {
        // Fallback to local verified offline sign-in below
      }
    }

    final profile = await (db.select(db.profiles)
          ..where((t) => t.email.equals(normalizedEmail)))
        .getSingleOrNull();
    if (profile == null) {
      throw const ValidationException('No account found for this email.');
    }

    final credSetting = await (db.select(db.appSettings)
          ..where((t) => t.settingKey.equals('auth_cred:$normalizedEmail')))
        .get();

    if (credSetting.isNotEmpty) {
      final map =
          jsonDecode(credSetting.first.settingValueJson) as Map<String, dynamic>;
      final salt = map['salt'] as String;
      final expectedHash = map['hash'] as String;
      final actualHash = await _hashPassword(password, salt);
      if (actualHash != expectedHash) {
        throw const ValidationException('Incorrect password.');
      }
    }

    final now = clock.nowUtc();
    await (db.update(db.profiles)..where((t) => t.id.equals(profile.id))).write(
      ProfilesCompanion(lastLoginAt: Value(now), updatedAt: Value(now)),
    );

    final session = await _buildSession(profile.id);
    if (session == null) {
      throw const PermissionDeniedException(
        'Your account is not an active member of any organization.',
      );
    }

    await db.writeAuditLog(
      organizationId: session.organization.id,
      actorId: profile.id,
      actorRole: session.member.roleCode,
      action: 'auth.signed_in',
      entityType: 'profile',
      entityId: profile.id,
      afterData: {'email': normalizedEmail},
    );
    await _registerCurrentDevice(
      organizationId: session.organization.id,
      userId: profile.id,
    );
    await sessionStore.setActiveUserId(profile.id);
    await sessionStore.setActiveOrgId(session.organization.id);
    return session;
  }

  Future<AuthSession> createOrganization({
    required String userId,
    required String name,
    String? phone,
    String? email,
    String? address,
  }) async {
    final err = Validators.requiredText(name, fieldName: 'Organization name');
    if (err != null) throw ValidationException(err);

    final orgId = IdGenerator.uuid();
    final slug = _makeSlug(name);

    await db.transaction(() async {
      await db.into(db.organizations).insert(
            OrganizationsCompanion.insert(
              id: orgId,
              name: name.trim(),
              slug: slug,
              phone: Value(phone?.trim()),
              email: Value(email?.trim()),
              address: Value(address?.trim()),
              createdBy: Value(userId),
            ),
          );

      final ownerRole = await (db.select(db.roles)
            ..where((t) => t.organizationId.isNull() & t.code.equals('owner')))
          .getSingle();

      await db.into(db.organizationMembers).insert(
            OrganizationMembersCompanion.insert(
              id: IdGenerator.uuid(),
              organizationId: orgId,
              userId: userId,
              roleId: ownerRole.id,
              roleCode: AppRole.owner.code,
            ),
          );

      await _seedDefaultOrgServicesInTx(orgId);

      await db.writeAuditLog(
        organizationId: orgId,
        actorId: userId,
        actorRole: AppRole.owner.code,
        action: 'organization.created',
        entityType: 'organization',
        entityId: orgId,
        afterData: {'name': name.trim(), 'slug': slug},
      );
    });

    await sessionStore.setActiveOrgId(orgId);
    final session = await _buildSession(userId, preferredOrgId: orgId);
    return session!;
  }

  Future<AuthSession> switchOrganization({
    required String userId,
    required String organizationId,
  }) async {
    final session = await _buildSession(userId, preferredOrgId: organizationId);
    if (session == null || session.organization.id != organizationId) {
      throw const PermissionDeniedException(
        'You do not have active access to the requested organization.',
      );
    }
    await sessionStore.setActiveOrgId(organizationId);
    return session;
  }

  Future<void> signOut() async {
    if (EnvConfig.isSupabaseConfigured) {
      try {
        await Supabase.instance.client.auth.signOut();
      } catch (_) {}
    }
    await sessionStore.clearSession();
  }

  Future<AuthSession?> _buildSession(
    String userId, {
    String? preferredOrgId,
  }) async {
    final profile = await (db.select(db.profiles)
          ..where((t) => t.id.equals(userId)))
        .getSingleOrNull();
    if (profile == null) return null;

    final memberships = await (db.select(db.organizationMembers)
          ..where((t) =>
              t.userId.equals(userId) &
              t.status.equals('active') &
              t.deletedAt.isNull()))
        .get();
    if (memberships.isEmpty) return null;

    final orgIds = memberships.map((m) => m.organizationId).toList();
    final orgs = await (db.select(db.organizations)
          ..where((t) => t.id.isIn(orgIds) & t.deletedAt.isNull()))
        .get();
    if (orgs.isEmpty) return null;

    final activeOrg = orgs.firstWhere(
      (o) => o.id == preferredOrgId,
      orElse: () => orgs.first,
    );
    final activeMember = memberships.firstWhere(
      (m) => m.organizationId == activeOrg.id,
    );

    final overrides = await loadRolePermissionOverrides(
      organizationId: activeOrg.id,
      roleCode: activeMember.roleCode,
    );

    return AuthSession(
      profile: profile,
      organization: activeOrg,
      member: activeMember,
      rbac: RbacGuard(
        role: AppRole.fromCode(activeMember.roleCode),
        customOverrides: overrides,
      ),
      organizations: orgs,
    );
  }

  Future<Map<String, bool>> loadRolePermissionOverrides({
    required String organizationId,
    required String roleCode,
  }) async {
    final orgRole = await (db.select(db.roles)
          ..where((t) =>
              t.organizationId.equals(organizationId) &
              t.code.equals(roleCode)))
        .getSingleOrNull();
    if (orgRole == null) return const {};

    final rps = await (db.select(db.rolePermissions)
          ..where((t) => t.roleId.equals(orgRole.id)))
        .get();
    if (rps.isEmpty) return const {};

    final perms = await db.select(db.permissions).get();
    final permIdToCode = {for (final p in perms) p.id: p.code};

    final map = <String, bool>{};
    for (final rp in rps) {
      final code = permIdToCode[rp.permissionId];
      if (code != null) map[code] = rp.granted;
    }
    return map;
  }

  Future<void> _seedDefaultOrgServicesInTx(String organizationId) async {
    const defaults = [
      (
        code: 'SRV-0001',
        name: 'WiFi Broadband',
        pricePaisa: 80000, // ৳800
        day: 1,
        desc: 'Monthly residential & business WiFi broadband service',
      ),
      (
        code: 'SRV-0002',
        name: 'Dish / DTH Cable',
        pricePaisa: 35000, // ৳350
        day: 1,
        desc: 'Monthly cable TV / DTH satellite connection',
      ),
      (
        code: 'SRV-0003',
        name: 'Internet Package (20 Mbps)',
        pricePaisa: 120000, // ৳1,200
        day: 1,
        desc: 'High-speed dedicated fiber internet package',
      ),
      (
        code: 'SRV-0004',
        name: 'Custom Monthly Service',
        pricePaisa: 50000, // ৳500
        day: 1,
        desc: 'Configurable recurring billing service',
      ),
    ];

    for (final svc in defaults) {
      await db.into(db.services).insert(
            ServicesCompanion.insert(
              id: IdGenerator.uuid(),
              organizationId: organizationId,
              serviceCode: svc.code,
              name: svc.name,
              monthlyPricePaisa: svc.pricePaisa,
              billingDay: Value(svc.day),
              billingCycle: const Value('monthly'),
              description: Value(svc.desc),
              isActive: const Value(true),
              syncStatus: const Value('pending'),
            ),
            mode: InsertMode.insertOrIgnore,
          );
    }
  }

  Future<void> _registerCurrentDevice({
    required String organizationId,
    required String userId,
  }) async {
    final fp = await sessionStore.getOrCreateDeviceFingerprint();
    final existing = await (db.select(db.devices)
          ..where((t) =>
              t.userId.equals(userId) & t.deviceFingerprint.equals(fp)))
        .getSingleOrNull();
    final now = clock.nowUtc();
    if (existing == null) {
      await db.into(db.devices).insert(
            DevicesCompanion.insert(
              id: IdGenerator.uuid(),
              organizationId: organizationId,
              userId: userId,
              deviceFingerprint: fp,
              deviceName: 'Ghost Device',
              platform: 'android',
              lastSeenAt: Value(now),
            ),
          );
    } else {
      await (db.update(db.devices)..where((t) => t.id.equals(existing.id))).write(
        DevicesCompanion(lastSeenAt: Value(now), updatedAt: Value(now)),
      );
    }
  }

  String _makeSlug(String name) {
    final base = name
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9]+'), '-')
        .replaceAll(RegExp(r'^-+|-+$'), '');
    final suffix = IdGenerator.uuid().substring(0, 6);
    return '${base.isEmpty ? 'org' : base}-$suffix';
  }
}
