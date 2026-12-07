import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show defaultTargetPlatform, kIsWeb;
import 'package:package_info_plus/package_info_plus.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'avatar_catalog.dart';
import 'file_api.dart';
import 'offline_cache.dart';

/// Where a "Forgot password?" reset email's link sends the browser —
/// Supabase's web SDK auto-detects the recovery token in that page's URL
/// and fires `AuthChangeEvent.passwordRecovery` (see
/// `SupabaseAuthService.passwordRecoveryEvents`), which `main.dart` uses
/// to show `ResetPasswordPage` instead of the normal signed-in app shell.
/// Must have no "www." — only the bare domain is configured in DNS/Hostinger.
const String kPasswordResetRedirectUrl =
    'https://calendar.bongabong.gov.ph/';

/// The per-admin permissions a superadmin can switch on or off for each
/// Admin account (from the LGU-admin portal). Stored in
/// `profiles.admin_permissions`; a key that's missing counts as ON, so a
/// new admin starts with everything until the superadmin turns something
/// off. Only meaningful for role 'admin' — a superadmin always has all of
/// them, and nobody else has any.
abstract final class AdminPermission {
  /// Post (and edit) Public events, which everyone sees.
  static const String publicEvents = 'public_events';

  /// Create groups, give groups the Verified badge, and take over an
  /// abandoned group's ownership.
  static const String manageGroups = 'manage_groups';

  /// Add/remove the quick-pick venues offered in Add Event.
  static const String locations = 'locations';

  static const List<String> all = [publicEvents, manageGroups, locations];
}

/// Account roles, lowest to highest:
/// - 'citizen' — default; self-registers in the app.
/// - 'lgu_member' — LGU staff; registers via the LGU-admin web portal and
///   needs superadmin approval. Can create groups and post Group events.
/// - 'admin' — in-app administrators: everything an LGU member can do,
///   plus whatever [AdminPermission]s the superadmin has left on (Public
///   events, managing groups, event locations) and chat moderation. No
///   access to the web portal.
/// - 'superadmin' — the system owner: the ONLY role allowed into the
///   LGU-admin web portal (accounts, admins, backups, monitoring,
///   categories). In the app they have every admin power.
///
/// Not to be confused with a GROUP's 'admin'/'member' standing
/// (`GroupMember.role`), which is per group and unrelated to this.
class AppUserProfile {
  const AppUserProfile({
    required this.id,
    required this.email,
    this.displayName,
    this.department,
    this.phoneNumber,
    this.streetAddress,
    this.barangay,
    this.city,
    this.bio,
    this.avatarUrl,
    this.role = 'citizen',
    this.lguRequestStatus,
    this.isKioskAccount = false,
    this.calendarGroupFilterIds = const [],
    this.filterTabOrder = const [],
    this.adminPermissions = const {},
  });

  final String id;
  final String email;
  final String? displayName;
  final String? department;
  final String? phoneNumber;
  final String? streetAddress;
  final String? barangay;
  final String? city;
  final String? bio;
  final String? avatarUrl;

  /// Server-assigned; see the class doc. Never sent back to the server —
  /// [toJson] deliberately omits it, since the "save your own profile"
  /// path must never be able to grant a role. Changing it requires the
  /// request_lgu_status/respond_to_lgu_application RPCs (see
  /// AppAuthService.requestLguStatus) or direct superadmin action.
  final String role;

  /// null (never applied) | 'pending' | 'approved' | 'rejected'.
  final String? lguRequestStatus;

  /// Superadmin-designated (via the LGU-admin portal's All Users table,
  /// admin_set_kiosk_account) — controls whether this account sees the
  /// "Enable Kiosk Mode" entry point. Not a permission: it doesn't grant
  /// or restrict anything server-side, so — like [role] — it's never sent
  /// back on a self-save.
  final bool isKioskAccount;

  /// Which of this account's groups currently show as "Shared" events on
  /// the Calendar tab's Group filter — synced per-account (like theme/
  /// language) rather than a device-local setting, so it follows the user
  /// across devices. Saved via its own dedicated
  /// `AppAuthService.saveCalendarGroupFilter` rather than the generic
  /// profile [toJson] save, since filter taps happen far more often than
  /// profile edits.
  final List<String> calendarGroupFilterIds;

  /// The user's own order for the Calendar/Feed filter tabs ('all',
  /// 'public', 'shared', 'personal', 'cal:<id>'), set by long-press
  /// dragging a tab. Empty = default order. Saved via
  /// `AppAuthService.saveFilterTabOrder`, like [calendarGroupFilterIds].
  final List<String> filterTabOrder;

  /// Which [AdminPermission]s the superadmin has switched on/off for this
  /// account (only used when [role] is 'admin'). Server-assigned like
  /// [role] — never sent back on a self-save.
  final Map<String, bool> adminPermissions;

  bool get isLguMember => role == 'lgu_member';
  bool get isAdmin => role == 'admin';
  bool get isSuperadmin => role == 'superadmin';

  /// Admin or superadmin — the in-app administrator powers that aren't a
  /// per-admin toggle (e.g. moderating event chats).
  bool get isStaffAdmin => isAdmin || isSuperadmin;

  /// Whether this account holds [permission] (an [AdminPermission] key) —
  /// mirrors the server's has_admin_permission(), which is what actually
  /// enforces it.
  bool hasAdminPermission(String permission) {
    if (isSuperadmin) return true;
    if (!isAdmin) return false;
    return adminPermissions[permission] ?? true;
  }

  bool get canCreatePublicEvents => hasAdminPermission(AdminPermission.publicEvents);
  bool get canCreateGroupEvents => isLguMember || isStaffAdmin;
  bool get canCreateGroups => isLguMember || hasAdminPermission(AdminPermission.manageGroups);

  /// Verified badge and the ownership-takeover fallback on groups.
  bool get canManageGroups => hasAdminPermission(AdminPermission.manageGroups);
  bool get canManageLocations => hasAdminPermission(AdminPermission.locations);

  String get initials {
    final source =
        (displayName?.trim().isNotEmpty == true ? displayName : email)?.trim();
    if (source == null || source.isEmpty) {
      return 'B';
    }

    final parts =
        source.split(RegExp(r'\s+')).where((part) => part.isNotEmpty).toList();
    if (parts.isEmpty) {
      return source.substring(0, 1).toUpperCase();
    }

    if (parts.length == 1) {
      return parts.first.substring(0, 1).toUpperCase();
    }

    return '${parts.first.substring(0, 1)}${parts.last.substring(0, 1)}'
        .toUpperCase();
  }

  factory AppUserProfile.fromJson(Map<String, dynamic> json) {
    return AppUserProfile(
      id: json['id'] as String,
      email: json['email'] as String,
      displayName: json['display_name'] as String?,
      department: json['department'] as String?,
      phoneNumber: json['phone_number'] as String?,
      streetAddress: json['street_address'] as String?,
      barangay: json['barangay'] as String?,
      city: json['city'] as String?,
      bio: json['bio'] as String?,
      avatarUrl: json['avatar_url'] as String?,
      role: json['role'] as String? ?? 'citizen',
      lguRequestStatus: json['lgu_request_status'] as String?,
      isKioskAccount: json['is_kiosk_account'] as bool? ?? false,
      calendarGroupFilterIds:
          (json['calendar_group_filter_ids'] as List<dynamic>?)
                  ?.map((id) => id as String)
                  .toList() ??
              const [],
      filterTabOrder: (json['filter_tab_order'] as List<dynamic>?)
              ?.map((value) => value as String)
              .toList() ??
          const [],
      adminPermissions: _readAdminPermissions(json['admin_permissions']),
    );
  }

  static Map<String, bool> _readAdminPermissions(Object? value) {
    if (value is! Map) return const {};
    return {
      for (final entry in value.entries)
        if (entry.value is bool) entry.key as String: entry.value as bool,
    };
  }

  /// Deliberately omits [role]/[lguRequestStatus]/[adminPermissions] — this is what the
  /// generic "save your own profile" upsert sends, and that path must
  /// never be able to write a role. The server-side trigger
  /// (guard_profile_role_columns) enforces this too, but not sending the
  /// columns at all is the first line of defense.
  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'email': email,
      'display_name': displayName,
      'department': department,
      'phone_number': phoneNumber,
      'street_address': streetAddress,
      'barangay': barangay,
      'city': city,
      'bio': bio,
      'avatar_url': avatarUrl,
    };
  }
}

abstract class AppAuthService {
  Stream<bool> authStateChanges();

  /// Emits whenever the underlying auth session enters Supabase's
  /// password-recovery state — i.e. a "Forgot password?" reset link was
  /// just opened (see [kPasswordResetRedirectUrl]) — so the caller can
  /// show a "set new password" screen instead of routing to the normal
  /// signed-in app the way [authStateChanges] otherwise would (a recovery
  /// session still counts as "signed in" there).
  Stream<void> get passwordRecoveryEvents;

  /// Sends a "reset your password" email to [email] via Supabase Auth —
  /// the link inside points at [kPasswordResetRedirectUrl]. Always
  /// resolves the same way regardless of whether [email] belongs to a
  /// real account, so this can never be used to probe which emails are
  /// registered.
  Future<void> sendPasswordResetEmail(String email);

  bool get isSignedIn;
  AppUserProfile? get currentUser;
  Future<void> signIn({required String email, required String password});
  Future<void> signUp({
    required String email,
    required String password,
    String? displayName,
    String? department,
  });
  Future<void> updateDisplayName(String displayName);

  /// Changes the signed-in user's sign-in email. Supabase emails a
  /// confirmation link to the *new* address — the change only takes effect
  /// once that's clicked, so [currentUser]'s email may briefly lag behind
  /// what was just submitted here.
  Future<void> updateEmail(String newEmail);

  /// Changes the signed-in user's password immediately — unlike
  /// [updateEmail], there's no confirmation step.
  Future<void> updatePassword(String newPassword);

  /// Sets the signed-in user's profile picture: a built-in picture's asset
  /// path (`lib/avatar_catalog.dart`, e.g. `assets/avatars/animal/animal_01.png`)
  /// or the link of a superadmin-added preset (see [listAvatarPresets]).
  Future<void> updateAvatar(String assetPath);

  /// Profile pictures the superadmin added to the Anime / Animal / Person
  /// choices from the portal (stored on Hostinger), on top of the built-in
  /// ones.
  Future<List<AvatarOption>> listAvatarPresets();

  /// Uploads the user's own photo (already cropped square and resized by
  /// the app) to the Hostinger file API, which sets it as their profile
  /// picture. Returns the photo's link.
  Future<String> uploadProfilePhoto(Uint8List jpegBytes);

  /// Deletes the user's previously uploaded photo file after they switch
  /// back to a preset picture — best effort.
  Future<void> deleteUploadedPhoto();

  /// Raw `theme_mode`/`ui_style`/`language`/`display_mode`/
  /// `reminder_preference`/`calendar_cell_style` values from the signed-in
  /// user's profile (mirrors `ThemeMode`/`UiStyle`/`Locale`/`DisplayMode`/
  /// `ReminderPreference`/`CalendarCellStyle` `.name`s/codes), or null if
  /// unavailable — lets a chosen appearance/language/display-size/reminder/
  /// calendar-cell setting follow the user across devices.
  Future<
      ({
        String themeMode,
        String uiStyle,
        String language,
        String displayMode,
        String reminderPreference,
        String calendarCellStyle
      })?> fetchPreferences();
  Future<void> savePreferences({
    required String themeMode,
    required String uiStyle,
    required String language,
    required String displayMode,
    required String reminderPreference,
    required String calendarCellStyle,
  });

  /// Persists the Calendar tab's Group filter selection (see
  /// [AppUserProfile.calendarGroupFilterIds]) — a dedicated call rather
  /// than folded into [savePreferences], since filter taps happen far
  /// more often than appearance changes.
  Future<void> saveCalendarGroupFilter(List<String> groupIds);

  /// Persists [AppUserProfile.filterTabOrder].
  Future<void> saveFilterTabOrder(List<String> order);

  /// Confirms [passcode] against the signed-in kiosk account's stored
  /// exit passcode (see `verify_kiosk_passcode` — the passcode itself is
  /// never sent back to the client). Returns `false` on an ordinary
  /// mismatch; throws only for the locked-out case (too many recent wrong
  /// attempts), which the caller should treat as a distinct error state
  /// rather than just "wrong code".
  Future<bool> verifyKioskPasscode(String passcode);

  /// Self-service passcode change — verifies [currentPasscode] server-side
  /// before applying [newPasscode] (throws on mismatch), since a 4-digit
  /// passcode has no session-based guarantee the way a real password
  /// change does.
  Future<void> setKioskPasscode({
    required String currentPasscode,
    required String newPasscode,
  });

  /// Tells the server which app this is (android / windows / web) and its
  /// version, so the superadmin's portal can show who needs to update.
  /// Best effort: never throws.
  Future<void> reportAppVersion();

  Future<void> signOut();
  Future<void> dispose();
}

class SupabaseAuthService implements AppAuthService {
  SupabaseAuthService(this._client);

  final SupabaseClient _client;

  @override
  Stream<bool> authStateChanges() {
    return _client.auth.onAuthStateChange.map((state) => state.session != null);
  }

  @override
  Stream<void> get passwordRecoveryEvents => _client.auth.onAuthStateChange
      .where((state) => state.event == AuthChangeEvent.passwordRecovery)
      .map((_) {});

  @override
  Future<void> sendPasswordResetEmail(String email) async {
    await _client.auth
        .resetPasswordForEmail(email, redirectTo: kPasswordResetRedirectUrl);
  }

  @override
  bool get isSignedIn => _client.auth.currentSession != null;

  @override
  AppUserProfile? get currentUser {
    final user = _client.auth.currentUser;
    if (user == null) {
      return null;
    }

    return AppUserProfile(
      id: user.id,
      email: user.email ?? '',
      displayName: user.userMetadata?['display_name'] as String?,
      department: user.userMetadata?['department'] as String?,
      avatarUrl: user.userMetadata?['avatar_url'] as String?,
    );
  }

  /// The saved profile lets the app open offline with the person's real
  /// role (an LGU member still sees Group events and the Groups tab) instead
  /// of the role-less sign-in details.
  final OfflineCache _offline = OfflineCache();

  Future<AppUserProfile?> fetchUserProfile() async {
    final user = _client.auth.currentUser;
    if (user == null) {
      return null;
    }
    try {
      final response =
          await _client.from('profiles').select().eq('id', user.id).single();
      unawaited(_offline.writeJson(offlineCacheName('profile', user.id), response));
      return AppUserProfile.fromJson(response);
    } catch (e) {
      // Offline: the profile saved last time. Otherwise (e.g. the profile
      // doesn't exist yet) the basic profile from sign-in.
      final saved = await _offline.readJson(offlineCacheName('profile', user.id));
      if (saved is Map) {
        try {
          return AppUserProfile.fromJson(Map<String, dynamic>.from(saved));
        } catch (_) {}
      }
      return currentUser;
    }
  }

  Future<void> createOrUpdateProfile(AppUserProfile profile) async {
    try {
      await _client.from('profiles').upsert(
            profile.toJson(),
            onConflict: 'id',
          );

      // Keep auth metadata in sync so currentUser reflects the latest
      // name/department without an extra profile fetch.
      if (_client.auth.currentUser != null) {
        await _client.auth.updateUser(
          UserAttributes(
            data: {
              'display_name': profile.displayName,
              'department': profile.department,
            },
          ),
        );
      }
    } catch (e) {
      print('Error saving profile: $e');
      rethrow;
    }
  }

  @override
  Future<void> signIn({required String email, required String password}) async {
    await _client.auth.signInWithPassword(
      email: email,
      password: password,
    );
  }

  @override
  Future<void> signUp({
    required String email,
    required String password,
    String? displayName,
    String? department,
  }) async {
    final metadata = <String, dynamic>{
      if (displayName != null && displayName.isNotEmpty)
        'display_name': displayName,
      if (department != null && department.isNotEmpty) 'department': department,
    };

    final response = await _client.auth.signUp(
      email: email,
      password: password,
      data: metadata.isEmpty ? null : metadata,
    );

    // Create profile entry
    if (response.user != null) {
      await createOrUpdateProfile(
        AppUserProfile(
          id: response.user!.id,
          email: email,
          displayName: displayName,
          department: department,
        ),
      );
    }
  }

  @override
  Future<void> updateDisplayName(String displayName) async {
    final user = _client.auth.currentUser;
    if (user == null) return;

    // Update auth metadata
    await _client.auth.updateUser(
      UserAttributes(
        data: {'display_name': displayName},
      ),
    );

    // Update profiles table
    await createOrUpdateProfile(
      AppUserProfile(
        id: user.id,
        email: user.email ?? '',
        displayName: displayName,
      ),
    );
  }

  @override
  Future<void> updateEmail(String newEmail) async {
    await _client.auth.updateUser(UserAttributes(email: newEmail));
  }

  @override
  Future<void> updatePassword(String newPassword) async {
    await _client.auth.updateUser(UserAttributes(password: newPassword));
  }

  @override
  Future<void> updateAvatar(String assetPath) async {
    final user = _client.auth.currentUser;
    if (user == null) return;

    // Carry the rest of the current profile forward — createOrUpdateProfile
    // upserts the whole row, so building an AppUserProfile with only
    // avatarUrl set would null out name/department/bio/etc.
    final current = await fetchUserProfile();
    final base =
        current ?? AppUserProfile(id: user.id, email: user.email ?? '');

    await createOrUpdateProfile(
      AppUserProfile(
        id: base.id,
        email: base.email,
        displayName: base.displayName,
        department: base.department,
        phoneNumber: base.phoneNumber,
        streetAddress: base.streetAddress,
        barangay: base.barangay,
        city: base.city,
        bio: base.bio,
        avatarUrl: assetPath,
      ),
    );
  }

  late final FileApi _fileApi = FileApi(accessToken: () => _client.auth.currentSession?.accessToken);

  @override
  Future<List<AvatarOption>> listAvatarPresets() async {
    final rows = await _client.from('avatar_presets').select('url, category').order('sort_order').order('created_at');
    return [
      for (final row in rows)
        if (AvatarCategory.fromKey(row['category'] as String?) case final category?)
          AvatarOption(assetPath: row['url'] as String, category: category),
    ];
  }

  @override
  Future<String> uploadProfilePhoto(Uint8List jpegBytes) => _fileApi.uploadProfilePhoto(jpegBytes);

  @override
  Future<void> deleteUploadedPhoto() => _fileApi.deleteOwnPhoto();

  @override
  Future<
      ({
        String themeMode,
        String uiStyle,
        String language,
        String displayMode,
        String reminderPreference,
        String calendarCellStyle
      })?> fetchPreferences() async {
    final user = _client.auth.currentUser;
    if (user == null) return null;

    try {
      final row = await _client
          .from('profiles')
          .select(
              'theme_mode, ui_style, language, display_mode, reminder_preference, '
              'calendar_cell_style')
          .eq('id', user.id)
          .maybeSingle();
      final mode = row?['theme_mode'] as String?;
      final style = row?['ui_style'] as String?;
      final language = row?['language'] as String?;
      final displayMode = row?['display_mode'] as String?;
      final reminderPreference = row?['reminder_preference'] as String?;
      final calendarCellStyle = row?['calendar_cell_style'] as String?;
      if (mode == null ||
          style == null ||
          language == null ||
          displayMode == null ||
          reminderPreference == null ||
          calendarCellStyle == null) {
        return null;
      }
      return (
        themeMode: mode,
        uiStyle: style,
        language: language,
        displayMode: displayMode,
        reminderPreference: reminderPreference,
        calendarCellStyle: calendarCellStyle,
      );
    } catch (_) {
      return null;
    }
  }

  @override
  Future<void> savePreferences({
    required String themeMode,
    required String uiStyle,
    required String language,
    required String displayMode,
    required String reminderPreference,
    required String calendarCellStyle,
  }) async {
    final user = _client.auth.currentUser;
    if (user == null) return;

    // A targeted update (not upsert) so this never clobbers other profile
    // fields when only appearance/language/display-size/reminders/
    // calendar-cell style changed.
    await _client.from('profiles').update({
      'theme_mode': themeMode,
      'ui_style': uiStyle,
      'language': language,
      'display_mode': displayMode,
      'reminder_preference': reminderPreference,
      'calendar_cell_style': calendarCellStyle,
    }).eq('id', user.id);
  }

  @override
  Future<void> saveCalendarGroupFilter(List<String> groupIds) async {
    final user = _client.auth.currentUser;
    if (user == null) return;
    await _client
        .from('profiles')
        .update({'calendar_group_filter_ids': groupIds}).eq('id', user.id);
  }

  @override
  Future<void> saveFilterTabOrder(List<String> order) async {
    final user = _client.auth.currentUser;
    if (user == null) return;
    await _client.from('profiles').update({'filter_tab_order': order}).eq('id', user.id);
  }

  @override
  Future<bool> verifyKioskPasscode(String passcode) async {
    final result = await _client.rpc(
      'verify_kiosk_passcode',
      params: {'p_passcode': passcode},
    );
    return result as bool;
  }

  @override
  Future<void> setKioskPasscode({
    required String currentPasscode,
    required String newPasscode,
  }) async {
    await _client.rpc('set_own_kiosk_passcode', params: {
      'p_current': currentPasscode,
      'p_new': newPasscode,
    });
  }

  @override
  Future<void> reportAppVersion() async {
    if (_client.auth.currentUser == null) return;
    try {
      final info = await PackageInfo.fromPlatform();
      await _client.rpc('record_app_session', params: {
        'p_platform': kIsWeb ? 'web' : defaultTargetPlatform.name.toLowerCase(),
        'p_version': info.version,
        'p_build': int.tryParse(info.buildNumber),
      });
    } catch (_) {
      // Offline, or the server side isn't set up yet: next launch tries again.
    }
  }

  @override
  Future<void> signOut() async {
    // Nothing of this account stays on the device: its saved events
    // (including group and personal ones), calendars, and profile.
    await _offline.clear();
    await _client.auth.signOut();
  }

  @override
  Future<void> dispose() async {}
}

class MemoryAuthService implements AppAuthService {
  MemoryAuthService._(this._signedIn, this._currentUser) {
    _controller.add(_signedIn);
  }

  /// [role] defaults to 'admin' (with every [AdminPermission] on) so the
  /// existing test suite (written before roles existed, and mostly not
  /// about permissions) keeps exercising the full in-app feature set
  /// unmodified — pass 'citizen'/'lgu_member'/'superadmin', or switch
  /// individual [adminPermissions] off, for tests that specifically cover
  /// role restrictions.
  factory MemoryAuthService.signedIn({
    String role = 'admin',
    bool isKioskAccount = false,
    Map<String, bool> adminPermissions = const {},
  }) {
    return MemoryAuthService._(
      true,
      AppUserProfile(
        id: 'mock-user-id',
        email: 'user@example.com',
        displayName: 'Barangay Officer',
        department: "Mayor's Office",
        role: role,
        isKioskAccount: isKioskAccount,
        adminPermissions: adminPermissions,
      ),
    );
  }

  factory MemoryAuthService.signedOut() {
    return MemoryAuthService._(false, null);
  }

  final StreamController<bool> _controller = StreamController<bool>.broadcast();
  final StreamController<void> _recoveryController =
      StreamController<void>.broadcast();
  bool _signedIn;
  AppUserProfile? _currentUser;
  String? _themeMode;
  String? _uiStyle;
  String? _language;
  String? _displayMode;
  String? _reminderPreference;
  String? _calendarCellStyle;
  String _kioskPasscode = '0000';

  @override
  Stream<bool> authStateChanges() async* {
    yield _signedIn;
    yield* _controller.stream;
  }

  @override
  Stream<void> get passwordRecoveryEvents => _recoveryController.stream;

  /// Test-only hook to simulate a "Forgot password?" reset link's
  /// AuthChangeEvent.passwordRecovery firing (see main.dart's
  /// _BarangayCalendarAppState, which listens for this to show
  /// ResetPasswordPage) — nothing in [MemoryAuthService] triggers this on
  /// its own, unlike [SupabaseAuthService] reacting to a real URL.
  void simulatePasswordRecovery() => _recoveryController.add(null);

  /// Test double — records the call for assertions rather than sending a
  /// real email.
  String? lastPasswordResetEmail;

  @override
  Future<void> sendPasswordResetEmail(String email) async {
    lastPasswordResetEmail = email;
  }

  @override
  bool get isSignedIn => _signedIn;

  @override
  AppUserProfile? get currentUser => _currentUser;

  @override
  Future<void> signIn({required String email, required String password}) async {
    _signedIn = true;
    _currentUser = AppUserProfile(
        id: 'mock-user-id', email: email, displayName: email.split('@').first);
    _controller.add(true);
  }

  @override
  Future<void> signUp({
    required String email,
    required String password,
    String? displayName,
    String? department,
  }) async {
    _signedIn = true;
    _currentUser = AppUserProfile(
      id: 'mock-user-id',
      email: email,
      displayName: displayName?.isNotEmpty == true
          ? displayName
          : email.split('@').first,
      department: department,
    );
    _controller.add(true);
  }

  @override
  Future<void> updateDisplayName(String displayName) async {
    final current = _currentUser;
    if (current == null) {
      return;
    }
    _currentUser = AppUserProfile(
      id: current.id,
      email: current.email,
      displayName: displayName,
      department: current.department,
      phoneNumber: current.phoneNumber,
      streetAddress: current.streetAddress,
      barangay: current.barangay,
      city: current.city,
      bio: current.bio,
      avatarUrl: current.avatarUrl,
      role: current.role,
      lguRequestStatus: current.lguRequestStatus,
      isKioskAccount: current.isKioskAccount,
      calendarGroupFilterIds: current.calendarGroupFilterIds,
      filterTabOrder: current.filterTabOrder,
      adminPermissions: current.adminPermissions,
    );
    _controller.add(true);
  }

  @override
  Future<void> updateEmail(String newEmail) async {
    final current = _currentUser;
    if (current == null) return;
    _currentUser = AppUserProfile(
      id: current.id,
      email: newEmail,
      displayName: current.displayName,
      department: current.department,
      phoneNumber: current.phoneNumber,
      streetAddress: current.streetAddress,
      barangay: current.barangay,
      city: current.city,
      bio: current.bio,
      avatarUrl: current.avatarUrl,
      role: current.role,
      lguRequestStatus: current.lguRequestStatus,
      isKioskAccount: current.isKioskAccount,
      calendarGroupFilterIds: current.calendarGroupFilterIds,
      filterTabOrder: current.filterTabOrder,
      adminPermissions: current.adminPermissions,
    );
  }

  @override
  Future<void> updatePassword(String newPassword) async {
    // No real backend in this test double — accepted as a no-op.
  }

  @override
  Future<void> updateAvatar(String assetPath) async {
    final current = _currentUser;
    if (current == null) return;
    _currentUser = AppUserProfile(
      id: current.id,
      email: current.email,
      displayName: current.displayName,
      department: current.department,
      phoneNumber: current.phoneNumber,
      streetAddress: current.streetAddress,
      barangay: current.barangay,
      city: current.city,
      bio: current.bio,
      avatarUrl: assetPath,
      role: current.role,
      lguRequestStatus: current.lguRequestStatus,
      isKioskAccount: current.isKioskAccount,
      calendarGroupFilterIds: current.calendarGroupFilterIds,
      filterTabOrder: current.filterTabOrder,
      adminPermissions: current.adminPermissions,
    );
    _controller.add(true);
  }

  /// Superadmin-added presets (see [listAvatarPresets]) — empty unless a
  /// test adds some.
  final List<AvatarOption> avatarPresets = [];

  /// How many photos [uploadProfilePhoto] received (for tests).
  int uploadedPhotoCount = 0;

  @override
  Future<List<AvatarOption>> listAvatarPresets() async => List.of(avatarPresets);

  @override
  Future<String> uploadProfilePhoto(Uint8List jpegBytes) async {
    uploadedPhotoCount++;
    final url = 'https://example.invalid/media/avatars/users/${_currentUser?.id ?? 'user'}-$uploadedPhotoCount.jpg';
    await updateAvatar(url);
    return url;
  }

  @override
  Future<void> deleteUploadedPhoto() async {}

  @override
  Future<
      ({
        String themeMode,
        String uiStyle,
        String language,
        String displayMode,
        String reminderPreference,
        String calendarCellStyle
      })?> fetchPreferences() async {
    final mode = _themeMode;
    final style = _uiStyle;
    final language = _language;
    final displayMode = _displayMode;
    final reminderPreference = _reminderPreference;
    final calendarCellStyle = _calendarCellStyle;
    if (mode == null ||
        style == null ||
        language == null ||
        displayMode == null ||
        reminderPreference == null ||
        calendarCellStyle == null) {
      return null;
    }
    return (
      themeMode: mode,
      uiStyle: style,
      language: language,
      displayMode: displayMode,
      reminderPreference: reminderPreference,
      calendarCellStyle: calendarCellStyle,
    );
  }

  @override
  Future<void> savePreferences({
    required String themeMode,
    required String uiStyle,
    required String language,
    required String displayMode,
    required String reminderPreference,
    required String calendarCellStyle,
  }) async {
    _themeMode = themeMode;
    _uiStyle = uiStyle;
    _language = language;
    _displayMode = displayMode;
    _reminderPreference = reminderPreference;
    _calendarCellStyle = calendarCellStyle;
  }

  @override
  Future<void> saveCalendarGroupFilter(List<String> groupIds) async {
    final current = _currentUser;
    if (current == null) return;
    _currentUser = AppUserProfile(
      id: current.id,
      email: current.email,
      displayName: current.displayName,
      department: current.department,
      phoneNumber: current.phoneNumber,
      streetAddress: current.streetAddress,
      barangay: current.barangay,
      city: current.city,
      bio: current.bio,
      avatarUrl: current.avatarUrl,
      role: current.role,
      lguRequestStatus: current.lguRequestStatus,
      isKioskAccount: current.isKioskAccount,
      calendarGroupFilterIds: groupIds,
      filterTabOrder: current.filterTabOrder,
      adminPermissions: current.adminPermissions,
    );
  }

  @override
  Future<void> saveFilterTabOrder(List<String> order) async {
    final current = _currentUser;
    if (current == null) return;
    _currentUser = AppUserProfile(
      id: current.id,
      email: current.email,
      displayName: current.displayName,
      department: current.department,
      phoneNumber: current.phoneNumber,
      streetAddress: current.streetAddress,
      barangay: current.barangay,
      city: current.city,
      bio: current.bio,
      avatarUrl: current.avatarUrl,
      role: current.role,
      lguRequestStatus: current.lguRequestStatus,
      isKioskAccount: current.isKioskAccount,
      calendarGroupFilterIds: current.calendarGroupFilterIds,
      filterTabOrder: order,
      adminPermissions: current.adminPermissions,
    );
  }

  @override
  Future<bool> verifyKioskPasscode(String passcode) async =>
      passcode == _kioskPasscode;

  @override
  Future<void> setKioskPasscode({
    required String currentPasscode,
    required String newPasscode,
  }) async {
    if (currentPasscode != _kioskPasscode) {
      throw Exception('Current passcode is incorrect');
    }
    _kioskPasscode = newPasscode;
  }

  @override
  Future<void> reportAppVersion() async {}

  @override
  Future<void> signOut() async {
    _signedIn = false;
    _currentUser = null;
    _controller.add(false);
  }

  @override
  Future<void> dispose() async {
    await _controller.close();
    await _recoveryController.close();
  }
}
