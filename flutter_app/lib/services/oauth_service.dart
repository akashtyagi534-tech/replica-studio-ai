import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:url_launcher/url_launcher.dart';

class OAuthBackendStatus {
  final bool reachable;
  final bool googleOAuthReady;
  final bool githubOAuthReady;
  final bool githubDeviceFlowReady;
  final String githubClientId;
  final bool serverAiReady;

  const OAuthBackendStatus({
    this.reachable = false,
    this.googleOAuthReady = false,
    this.githubOAuthReady = false,
    this.githubDeviceFlowReady = false,
    this.githubClientId = '',
    this.serverAiReady = false,
  });

  factory OAuthBackendStatus.fromJson(Map<String, dynamic> json) => OAuthBackendStatus(
        reachable: true,
        googleOAuthReady: json['google_oauth_ready'] == true,
        githubOAuthReady: json['github_oauth_ready'] == true,
        githubDeviceFlowReady: json['github_device_flow_ready'] == true,
        githubClientId: (json['github_client_id'] ?? '').toString(),
        serverAiReady: json['server_ai_ready'] == true,
      );
}

class OAuthDeepLinkResult {
  final String provider; // 'google' | 'github'
  final bool ok;
  final String error;
  // Google fields
  final String idToken;
  final String email;
  final String name;
  final String picture;
  // GitHub fields
  final String accessToken;
  final String login;

  const OAuthDeepLinkResult({
    required this.provider,
    required this.ok,
    this.error = '',
    this.idToken = '',
    this.email = '',
    this.name = '',
    this.picture = '',
    this.accessToken = '',
    this.login = '',
  });
}

class GitHubDeviceStartResult {
  final String deviceCode;
  final String userCode;
  final String verificationUri;
  final int expiresIn;
  final int interval;

  const GitHubDeviceStartResult({
    required this.deviceCode,
    required this.userCode,
    required this.verificationUri,
    required this.expiresIn,
    required this.interval,
  });
}

class OAuthService {
  static const _channel = MethodChannel('com.kavach.replicastudio/app_picker');
  static const redirectBaseGoogle = 'forgepilot://oauth/google';
  static const redirectBaseGithub = 'forgepilot://oauth/github';

  final StreamController<OAuthDeepLinkResult> _events =
      StreamController<OAuthDeepLinkResult>.broadcast();
  bool _initialized = false;

  Stream<OAuthDeepLinkResult> get onOAuthRedirect => _events.stream;

  String normalizeBase(String rawUrl) {
    final trimmed = rawUrl.trim().replaceAll(RegExp(r'/+$'), '');
    if (trimmed.isEmpty) return '';
    if (!trimmed.startsWith('http://') && !trimmed.startsWith('https://')) {
      return 'https://$trimmed';
    }
    return trimmed;
  }

  /// Parses `forgepilot://oauth/google?...` or `forgepilot://oauth/github?...` URIs cleanly.
  static OAuthDeepLinkResult? parseDeepLinkUri(Uri uri) {
    if (uri.scheme.toLowerCase() != 'forgepilot' || uri.host.toLowerCase() != 'oauth') {
      return null;
    }
    final seg = uri.pathSegments.isNotEmpty ? uri.pathSegments.first.toLowerCase() : '';
    final q = uri.queryParameters;
    final ok = (q['ok'] ?? '1') == '1' && (q['error'] ?? '').isEmpty;
    if (seg == 'google') {
      return OAuthDeepLinkResult(
        provider: 'google',
        ok: ok && (q['id_token'] ?? '').isNotEmpty,
        error: q['error'] ?? '',
        idToken: q['id_token'] ?? '',
        email: q['email'] ?? '',
        name: q['name'] ?? '',
        picture: q['picture'] ?? '',
      );
    }
    if (seg == 'github') {
      return OAuthDeepLinkResult(
        provider: 'github',
        ok: ok && (q['access_token'] ?? '').isNotEmpty,
        error: q['error'] ?? '',
        accessToken: q['access_token'] ?? '',
        login: q['login'] ?? '',
        name: q['name'] ?? '',
        picture: q['avatar_url'] ?? '',
      );
    }
    return null;
  }

  Future<void> initializeListener() async {
    if (_initialized || kIsWeb) return;
    _initialized = true;
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'onDeepLink') {
        final raw = (call.arguments ?? '').toString();
        final uri = Uri.tryParse(raw);
        if (uri != null) {
          final parsed = parseDeepLinkUri(uri);
          if (parsed != null) {
            _events.add(parsed);
          }
        }
      }
    });
    try {
      final initial = await _channel.invokeMethod<String>('getInitialDeepLink');
      if (initial != null && initial.isNotEmpty) {
        final uri = Uri.tryParse(initial);
        if (uri != null) {
          final parsed = parseDeepLinkUri(uri);
          if (parsed != null) {
            _events.add(parsed);
          }
        }
      }
    } catch (_) {
      // Safe on headless VM unit tests or Web
    }
  }

  Future<OAuthBackendStatus> fetchBackendAuthStatus(String backendUrl) async {
    final base = normalizeBase(backendUrl);
    if (base.isEmpty) return const OAuthBackendStatus();
    try {
      final res = await http
          .get(Uri.parse('$base/api/auth/status'))
          .timeout(const Duration(seconds: 7));
      if (res.statusCode == 200) {
        final json = jsonDecode(res.body) as Map<String, dynamic>;
        return OAuthBackendStatus.fromJson(json);
      }
    } catch (_) {}
    return const OAuthBackendStatus();
  }

  Future<void> launchGoogleSignIn({required String backendUrl}) async {
    final base = normalizeBase(backendUrl);
    if (base.isEmpty) {
      throw Exception('Set Backend Proxy Server URL in Vault / OTA before signing in with Google.');
    }
    final redirectTarget = kIsWeb ? Uri.base.toString() : redirectBaseGoogle;
    final uri = Uri.parse(
      '$base/api/auth/google/login?redirect_scheme=${Uri.encodeComponent(redirectTarget)}',
    );
    await launchUrl(uri, mode: LaunchMode.externalApplication);
  }

  Future<void> launchGitHubOAuth({required String backendUrl}) async {
    final base = normalizeBase(backendUrl);
    if (base.isEmpty) {
      throw Exception('Set Backend Server URL or GitHub OAuth Client ID for 1-tap connect.');
    }
    final redirectTarget = kIsWeb ? Uri.base.toString() : redirectBaseGithub;
    final uri = Uri.parse(
      '$base/api/auth/github/login?redirect_scheme=${Uri.encodeComponent(redirectTarget)}',
    );
    await launchUrl(uri, mode: LaunchMode.externalApplication);
  }

  /// GitHub Device Flow fallback (works via backend OR directly against github.com if Client ID is known).
  Future<GitHubDeviceStartResult> startGitHubDeviceFlow({
    required String backendUrl,
    String githubClientId = '',
  }) async {
    final base = normalizeBase(backendUrl);
    final cid = githubClientId.trim();

    if (base.isNotEmpty) {
      try {
        final res = await http
            .post(
              Uri.parse('$base/api/auth/github/device/start'),
              headers: const {'Content-Type': 'application/json'},
              body: jsonEncode({if (cid.isNotEmpty) 'client_id': cid}),
            )
            .timeout(const Duration(seconds: 10));
        if (res.statusCode == 200) {
          final data = jsonDecode(res.body) as Map<String, dynamic>;
          return GitHubDeviceStartResult(
            deviceCode: (data['device_code'] ?? '').toString(),
            userCode: (data['user_code'] ?? '').toString(),
            verificationUri: (data['verification_uri'] ?? 'https://github.com/login/device').toString(),
            expiresIn: (data['expires_in'] as num?)?.toInt() ?? 900,
            interval: (data['interval'] as num?)?.toInt() ?? 5,
          );
        }
      } catch (_) {}
    }

    if (cid.isEmpty) {
      throw Exception('GitHub OAuth requires either Backend URL or GitHub OAuth Client ID.');
    }

    final res = await http
        .post(
          Uri.parse('https://github.com/login/device/code'),
          headers: const {'Accept': 'application/json'},
          body: {'client_id': cid, 'scope': 'repo workflow read:user'},
        )
        .timeout(const Duration(seconds: 12));
    if (res.statusCode != 200) {
      throw Exception('GitHub Device Flow start failed (${res.statusCode}): ${res.body}');
    }
    final data = jsonDecode(res.body) as Map<String, dynamic>;
    if ((data['device_code'] ?? '').toString().isEmpty) {
      throw Exception((data['error_description'] ?? 'Device flow not enabled on OAuth App').toString());
    }
    return GitHubDeviceStartResult(
      deviceCode: (data['device_code'] ?? '').toString(),
      userCode: (data['user_code'] ?? '').toString(),
      verificationUri: (data['verification_uri'] ?? 'https://github.com/login/device').toString(),
      expiresIn: (data['expires_in'] as num?)?.toInt() ?? 900,
      interval: (data['interval'] as num?)?.toInt() ?? 5,
    );
  }

  Future<({bool authorized, String accessToken, String login, String status})> pollGitHubDeviceFlow({
    required String deviceCode,
    required String backendUrl,
    String githubClientId = '',
  }) async {
    final base = normalizeBase(backendUrl);
    final cid = githubClientId.trim();

    if (base.isNotEmpty) {
      try {
        final res = await http
            .post(
              Uri.parse('$base/api/auth/github/device/poll'),
              headers: const {'Content-Type': 'application/json'},
              body: jsonEncode({
                'device_code': deviceCode,
                if (cid.isNotEmpty) 'client_id': cid,
              }),
            )
            .timeout(const Duration(seconds: 10));
        if (res.statusCode == 200) {
          final data = jsonDecode(res.body) as Map<String, dynamic>;
          final st = (data['status'] ?? 'authorization_pending').toString();
          return (
            authorized: st == 'authorized' && (data['access_token'] ?? '').toString().isNotEmpty,
            accessToken: (data['access_token'] ?? '').toString(),
            login: (data['login'] ?? '').toString(),
            status: st,
          );
        }
      } catch (_) {}
    }

    if (cid.isEmpty) {
      return (authorized: false, accessToken: '', login: '', status: 'missing_client_id');
    }

    final res = await http
        .post(
          Uri.parse('https://github.com/login/oauth/access_token'),
          headers: const {'Accept': 'application/json'},
          body: {
            'client_id': cid,
            'device_code': deviceCode,
            'grant_type': 'urn:ietf:params:oauth:grant-type:device_code',
          },
        )
        .timeout(const Duration(seconds: 12));
    if (res.statusCode != 200) {
      return (authorized: false, accessToken: '', login: '', status: 'http_${res.statusCode}');
    }
    final data = jsonDecode(res.body) as Map<String, dynamic>;
    final token = (data['access_token'] ?? '').toString();
    if (token.isEmpty) {
      return (
        authorized: false,
        accessToken: '',
        login: '',
        status: (data['error'] ?? 'authorization_pending').toString(),
      );
    }

    var login = '';
    try {
      final userRes = await http
          .get(
            Uri.parse('https://api.github.com/user'),
            headers: {
              'Authorization': 'Bearer $token',
              'Accept': 'application/vnd.github+json',
              'User-Agent': 'ForgePilotAI/5.3',
            },
          )
          .timeout(const Duration(seconds: 8));
      if (userRes.statusCode == 200) {
        login = ((jsonDecode(userRes.body) as Map<String, dynamic>)['login'] ?? '').toString();
      }
    } catch (_) {}

    return (
      authorized: true,
      accessToken: token,
      login: login,
      status: 'authorized',
    );
  }

  void dispose() {
    _events.close();
  }
}
