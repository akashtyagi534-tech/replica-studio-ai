import 'dart:async';
import 'dart:convert';

import 'package:archive/archive.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:speech_to_text/speech_to_text.dart';
import 'package:url_launcher/url_launcher.dart';

import 'models/studio_models.dart';
import 'services/api_client.dart';
import 'services/app_picker_service.dart';
import 'services/direct_studio_engine.dart';
import 'services/oauth_service.dart';
import 'services/ota_updater_service.dart';
import 'services/railway_deploy_service.dart';
import 'services/tts_service.dart';
import 'services/vault_storage.dart';
import 'services/wallet_service.dart';
import 'widgets/admin_panel_sheet.dart';
import 'widgets/agent_feed_workspace.dart';
import 'widgets/code_viewer.dart';
import 'widgets/glass_widgets.dart';
import 'widgets/installed_app_picker.dart';
import 'widgets/settings_drawer.dart';
import 'widgets/wallet_sheet.dart';
import 'widgets/web_preview.dart';
import 'widgets/zip_exporter.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const ForgePilotApp());
}

class ForgePilotApp extends StatelessWidget {
  const ForgePilotApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'ForgePilot AI',
      theme: ThemeData(
        useMaterial3: true,
        brightness: Brightness.dark,
        scaffoldBackgroundColor: StudioColors.navyBg,
        colorScheme: const ColorScheme.dark(
          primary: StudioColors.emerald,
          secondary: StudioColors.cyan,
          surface: StudioColors.glassSurface,
          error: StudioColors.danger,
        ),
      ),
      home: const StudioWorkspaceScreen(),
    );
  }
}

class StudioWorkspaceScreen extends StatefulWidget {
  const StudioWorkspaceScreen({super.key});

  @override
  State<StudioWorkspaceScreen> createState() => _StudioWorkspaceScreenState();
}

class _StudioWorkspaceScreenState extends State<StudioWorkspaceScreen>
    with SingleTickerProviderStateMixin {
  final _scaffoldKey = GlobalKey<ScaffoldState>();
  final _vault = VaultStorage();
  final _api = StudioApiClient();
  final _directEngine = DirectStudioEngine();
  final _walletService = WalletService();
  final _appPickerService = AppPickerService();
  final _oauth = OAuthService();
  final _otaUpdater = OtaUpdaterService();
  final _railwayDeploy = RailwayDeployService();
  final _targetCtrl = TextEditingController();
  final _repoCtrl = TextEditingController(text: 'pulse-craft-app');
  final _ghOwnerBarCtrl = TextEditingController(text: 'akashtyagi534-tech');
  final _chatCtrl = TextEditingController();
  final SpeechToText _speech = SpeechToText();
  StreamSubscription<OAuthDeepLinkResult>? _oauthSub;
  Timer? _actionsPollTimer;

  late TabController _tabController;
  StudioVaultSettings _settings = StudioVaultSettings.defaults();
  BackendHealthStatus _health = BackendHealthStatus.offline('Direct Studio');
  RemotePublicConfig _remoteConfig = RemotePublicConfig.defaults();
  WalletState _wallet = const WalletState(
    userId: 'default_device',
    balanceInr: 500,
    freeTrialsLeft: 0,
    totalBuilds: 0,
    buildPriceInr: 10,
    redeemedCodes: [],
    utrRequests: [],
    ledger: [],
  );

  List<SkillStageSpec> _skills = kDefault11Stages;
  String _otaVersion = '5.4.0';
  AppReleaseUpdateInfo? _pendingApkUpdate;
  bool _downloadingUpdate = false;
  double _updateDownloadProgress = 0.0;
  String _updateProgressLabel = '';

  String? _projectId;
  String _selectedPlatform = 'web_fullstack';
  bool _runningAll = false;
  bool _chatSending = false;
  bool _autoSpeak = false;
  bool _usedRealAiInCurrentProject = false;
  bool _showTargetConfigBar = true;
  int _agentCompletedCount = 0;
  String _agentStatusLabel = '';
  bool _pushingGitHub = false;
  bool _exportingZip = false;
  bool _listeningTarget = false;
  bool _listeningChat = false;
  int _previewReloadToken = 0;
  bool _loadingApps = false;
  bool _extractingApk = false;

  List<InstalledAppInfo> _installedApps = [];
  ApkExtractedMetadata? _extractedApkMeta;
  final List<AgentFeedItem> _agentFeed = [];
  List<GeneratedFileItem> _files = [];
  String? _selectedFilePath;
  String _selectedPreviewPath = 'web/index.html';

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 3, vsync: this);
    _bootstrap();
  }

  @override
  void dispose() {
    _actionsPollTimer?.cancel();
    _oauthSub?.cancel();
    _oauth.dispose();
    VoiceReadAloudService.instance.stop();
    _tabController.dispose();
    _targetCtrl.dispose();
    _repoCtrl.dispose();
    _ghOwnerBarCtrl.dispose();
    _chatCtrl.dispose();
    super.dispose();
  }

  Future<void> _saveCredentialsFromUi(
    StudioVaultSettings updated, {
    String? repoNameOverride,
    bool verifyGithubIfNeeded = true,
  }) async {
    var next = updated;
    if (verifyGithubIfNeeded &&
        next.githubToken.trim().isNotEmpty &&
        next.githubOwner.trim().isEmpty) {
      final chk = await _railwayDeploy.validateGitHubToken(next.githubToken);
      if (chk.valid && chk.login.isNotEmpty) {
        next = next.copyWith(githubOwner: chk.login);
      }
    }
    final resolvedRepo = (repoNameOverride ?? _repoCtrl.text).trim().isNotEmpty
        ? (repoNameOverride ?? _repoCtrl.text).trim()
        : next.defaultRepoName;
    final resolvedOwner = next.githubOwner.trim().isNotEmpty
        ? next.githubOwner.trim()
        : (_ghOwnerBarCtrl.text.trim().isNotEmpty
            ? _ghOwnerBarCtrl.text.trim()
            : 'akashtyagi534-tech');
    next = next.copyWith(
      githubOwner: resolvedOwner,
      defaultRepoName: resolvedRepo,
    );
    await _vault.saveSettings(next);
    if (!mounted) return;
    setState(() {
      _settings = next;
      if (_ghOwnerBarCtrl.text.trim() != resolvedOwner) {
        _ghOwnerBarCtrl.text = resolvedOwner;
      }
      if (resolvedRepo.isNotEmpty && _repoCtrl.text.trim() != resolvedRepo) {
        _repoCtrl.text = resolvedRepo;
      }
    });
    await _refreshHealthAndConfig();
    _toast('Credentials saved (@$resolvedOwner / $resolvedRepo)');
  }

  void _onManualBarChanged() {
    final owner = _ghOwnerBarCtrl.text.trim().isEmpty
        ? 'akashtyagi534-tech'
        : _ghOwnerBarCtrl.text.trim();
    final repo = _repoCtrl.text.trim().isEmpty
        ? 'pulse-craft-app'
        : _repoCtrl.text.trim();
    final updated = _settings.copyWith(
      githubOwner: owner,
      defaultRepoName: repo,
    );
    setState(() => _settings = updated);
    _vault.saveSettings(updated);
  }

  String get _effectiveBackendUrl {
    if (_settings.hasBackendUrl) return _settings.backendUrl.trim();
    return _remoteConfig.defaultBackendUrl.trim();
  }

  StudioVaultSettings get _effectiveVault {
    final url = _effectiveBackendUrl;
    if (_settings.hasBackendUrl || url.isEmpty) return _settings;
    return _settings.copyWith(backendUrl: url);
  }

  Future<void> _bootstrap() async {
    try {
      final loaded = await _vault.loadSettings();
      final ota = await _vault.loadOtaSkills();
      final cachedCfg = await _walletService.loadCachedConfig();
      final initialWallet = await _walletService.loadWallet(config: cachedCfg);
      if (!mounted) return;
      setState(() {
        _settings = loaded;
        _ghOwnerBarCtrl.text = loaded.githubOwner.trim().isEmpty
            ? 'akashtyagi534-tech'
            : loaded.githubOwner;
        if (loaded.defaultRepoName.trim().isNotEmpty) {
          _repoCtrl.text = loaded.defaultRepoName.trim();
        }
        _remoteConfig = cachedCfg;
        _wallet = initialWallet;
        if (ota != null) {
          _skills = ota.skills;
          _otaVersion = ota.version;
        }
      });
    } catch (_) {
      // Headless widget tests may not mount full platform channels.
    }
    try {
      await _oauth.initializeListener();
      _oauthSub = _oauth.onOAuthRedirect.listen(_handleOAuthRedirect);
    } catch (_) {
      // Headless widget tests may not register native MethodChannels.
    }
    _loadInstalledAppsQuickStrip();
    await _refreshHealthAndConfig();
    _syncOtaSkills(_effectiveBackendUrl, silent: true);
    _checkForApkUpdate(silent: true);
  }

  Future<void> _handleOAuthRedirect(OAuthDeepLinkResult res) async {
    if (!mounted) return;
    if (!res.ok) {
      _toast(
        '${res.provider == "google" ? "Google" : "GitHub"} login failed: ${res.error.isNotEmpty ? res.error : "cancelled"}',
        isError: true,
      );
      return;
    }

    final turnId = DateTime.now().millisecondsSinceEpoch;
    if (res.provider == 'google') {
      final next = _settings.copyWith(
        googleIdToken: res.idToken,
        googleEmail: res.email,
        googleName: res.name,
        googlePhotoUrl: res.picture,
      );
      await _vault.saveSettings(next);
      if (!mounted) return;
      setState(() {
        _settings = next;
        _tabController.animateTo(0);
        _appendOrUpdateFeedItem(
          AgentFeedItem(
            id: 'oauth_g_$turnId',
            kind: AgentFeedKind.assistant,
            title: 'Google Sign-In Connected',
            provider: 'google_oauth',
            markdown: '### ✅ Signed in with Google\n'
                '- **Account:** `${next.googleEmail.isNotEmpty ? next.googleEmail : next.googleName}`\n'
                '- **AI Mode:** Zero-Key Gemini Cloud Proxy (`/api/ai/generate`) unlocked automatically — no manual API key required!',
            expanded: true,
          ),
        );
      });
      _toast('Signed in with Google (${next.googleEmail})!');
      await _refreshHealthAndConfig();
      return;
    }

    if (res.provider == 'github') {
      var login = res.login.trim();
      if (login.isEmpty && res.accessToken.isNotEmpty) {
        final chk = await _railwayDeploy.validateGitHubToken(res.accessToken);
        if (chk.valid && chk.login.isNotEmpty) login = chk.login;
      }
      final next = _settings.copyWith(
        githubToken: res.accessToken,
        githubOwner: login.isNotEmpty ? login : _settings.githubOwner,
        githubOAuthConnected: true,
      );
      await _vault.saveSettings(next);
      if (!mounted) return;
      setState(() {
        _settings = next;
        _tabController.animateTo(0);
        _appendOrUpdateFeedItem(
          AgentFeedItem(
            id: 'oauth_gh_$turnId',
            kind: AgentFeedKind.assistant,
            title: 'GitHub 1-Tap Connected (@${next.githubOwner})',
            provider: 'github_oauth',
            markdown: '### ✅ GitHub Account Connected via OAuth\n'
                '- **GitHub User:** `@${next.githubOwner}` (`repo`, `workflow` scopes)\n'
                '- Tap **📤 Push Full Project to My GitHub** anytime to auto-create repositories and trigger CI APK builds without manual tokens!',
            expanded: true,
          ),
        );
      });
      _toast('Connected GitHub as @${next.githubOwner}!');
      await _refreshHealthAndConfig();
    }
  }

  Future<void> _signInWithGoogle() async {
    final backend = _effectiveBackendUrl;
    if (backend.isEmpty) {
      await _showMissingBackendUrlDialog('Google Sign-In');
      return;
    }
    try {
      final status = await _oauth.fetchBackendAuthStatus(backend);
      if (!status.reachable) {
        if (!mounted) return;
        _toast('Backend proxy offline at $backend. Verify Backend URL in Vault.', isError: true);
        await _showMissingBackendUrlDialog('Google Sign-In');
        return;
      }
      if (!status.googleOAuthReady) {
        if (!mounted) return;
        _toast('Server GOOGLE_CLIENT_ID is not set yet. Check backend .env or Vault custom key.', isError: true);
        _scaffoldKey.currentState?.openEndDrawer();
        return;
      }
      await _oauth.launchGoogleSignIn(backendUrl: backend);
      if (mounted) _toast('Continue Google Sign-In in browser...');
    } catch (e) {
      if (mounted) _toast('Google Sign-In error: $e', isError: true);
    }
  }

  Future<void> _signOutGoogle() async {
    final next = _settings.copyWith(
      googleIdToken: '',
      googleEmail: '',
      googleName: '',
      googlePhotoUrl: '',
    );
    await _vault.saveSettings(next);
    if (!mounted) return;
    setState(() => _settings = next);
    _toast('Signed out of Google');
  }

  Future<void> _connectGitHub1Tap() async {
    final backend = _effectiveBackendUrl;
    final otaClientId = _settings.githubOAuthClientId.trim().isNotEmpty
        ? _settings.githubOAuthClientId.trim()
        : _remoteConfig.githubClientId.trim();
    try {
      final status = backend.isNotEmpty
          ? await _oauth.fetchBackendAuthStatus(backend)
          : const OAuthBackendStatus(
              reachable: false,
              googleOAuthReady: false,
              githubOAuthReady: false,
              githubDeviceFlowReady: false,
              githubClientId: '',
              serverAiReady: false,
            );

      if (status.reachable && status.githubOAuthReady) {
        await _oauth.launchGitHubOAuth(backendUrl: backend);
        if (mounted) _toast('Authorize GitHub in browser — ForgePilot will auto-connect on return...');
        return;
      }

      final resolvedClientId =
          status.githubClientId.isNotEmpty ? status.githubClientId : otaClientId;
      if ((status.reachable && status.githubDeviceFlowReady) || resolvedClientId.isNotEmpty) {
        await _runGitHubDeviceFlowDialog(
          backendUrl: status.reachable ? backend : '',
          githubClientId: resolvedClientId,
        );
        return;
      }

      if (!mounted) return;
      await _showGitHubSetupChooserDialog();
    } catch (e) {
      if (mounted) _toast('GitHub connect error: $e', isError: true);
    }
  }

  Future<void> _disconnectGitHub() async {
    final next = _settings.copyWith(
      githubToken: '',
      githubOAuthConnected: false,
    );
    await _vault.saveSettings(next);
    if (!mounted) return;
    setState(() => _settings = next);
    _toast('GitHub disconnected');
  }

  Future<void> _showMissingBackendUrlDialog(String featureName) async {
    final urlCtrl = TextEditingController(text: _effectiveBackendUrl);
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: StudioColors.glassSurface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: const BorderSide(color: StudioColors.borderSlate),
        ),
        title: Row(
          children: [
            const Icon(Icons.cloud_outlined, color: StudioColors.cyan, size: 20),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                'Connect Server for $featureName',
                style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800),
              ),
            ),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Enter your ForgePilot Railway / Render Backend URL so Google Sign-In can use the server GEMINI_API_KEY proxy (/api/ai/generate) without any manual API keys.',
              style: TextStyle(color: StudioColors.textMuted, fontSize: 12.5, height: 1.4),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: urlCtrl,
              decoration: const InputDecoration(
                labelText: 'Backend Proxy URL',
                hintText: 'https://your-forgepilot.up.railway.app',
                isDense: true,
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () {
              Navigator.of(ctx).pop();
              _scaffoldKey.currentState?.openEndDrawer();
            },
            child: const Text('Open Vault'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: StudioColors.bluePrimary,
              foregroundColor: Colors.white,
            ),
            onPressed: () async {
              final next = _settings.copyWith(backendUrl: urlCtrl.text.trim());
              await _vault.saveSettings(next);
              if (ctx.mounted) Navigator.of(ctx).pop();
              if (!mounted) return;
              setState(() => _settings = next);
              await _refreshHealthAndConfig();
              if (urlCtrl.text.trim().isNotEmpty) {
                await _signInWithGoogle();
              }
            },
            child: const Text('Save & Continue'),
          ),
        ],
      ),
    );
  }

  Future<void> _showGitHubSetupChooserDialog() async {
    final clientIdCtrl = TextEditingController(
      text: _settings.githubOAuthClientId.trim().isNotEmpty
          ? _settings.githubOAuthClientId
          : _remoteConfig.githubClientId,
    );
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: StudioColors.glassSurface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: const BorderSide(color: StudioColors.borderSlate),
        ),
        title: const Row(
          children: [
            Icon(Icons.hub_rounded, color: StudioColors.cyan, size: 20),
            SizedBox(width: 8),
            Expanded(
              child: Text('Connect GitHub (1-Tap)', style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800)),
            ),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Connect via your ForgePilot Backend URL (OAuth Code Flow) or enter a GitHub OAuth Client ID once for serverless 1-tap Device Login:',
              style: TextStyle(color: StudioColors.textMuted, fontSize: 12, height: 1.4),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: clientIdCtrl,
              decoration: const InputDecoration(
                labelText: 'GitHub OAuth Client ID (for Device Flow)',
                hintText: 'Ov23li...',
                isDense: true,
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () {
              Navigator.of(ctx).pop();
              _openQuickKeysDialog();
            },
            child: const Text('Advanced / PAT'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: StudioColors.bluePrimary,
              foregroundColor: Colors.white,
            ),
            onPressed: () async {
              final cid = clientIdCtrl.text.trim();
              if (cid.isEmpty) {
                Navigator.of(ctx).pop();
                _scaffoldKey.currentState?.openEndDrawer();
                return;
              }
              final next = _settings.copyWith(githubOAuthClientId: cid);
              await _vault.saveSettings(next);
              if (ctx.mounted) Navigator.of(ctx).pop();
              if (!mounted) return;
              setState(() => _settings = next);
              await _runGitHubDeviceFlowDialog(backendUrl: _effectiveBackendUrl, githubClientId: cid);
            },
            child: const Text('Start 1-Tap Login'),
          ),
        ],
      ),
    );
  }

  Future<void> _runGitHubDeviceFlowDialog({
    required String backendUrl,
    required String githubClientId,
  }) async {
    final start = await _oauth.startGitHubDeviceFlow(
      backendUrl: backendUrl,
      githubClientId: githubClientId,
    );
    if (!mounted) return;

    var cancelled = false;
    var statusText = 'Copy code below, tap Open GitHub & approve once — ForgePilot connects automatically.';
    Timer? pollTimer;

    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) {
          pollTimer ??= Timer.periodic(
            Duration(seconds: start.interval.clamp(4, 15)),
            (t) async {
              if (cancelled || !ctx.mounted) {
                t.cancel();
                return;
              }
              try {
                final poll = await _oauth.pollGitHubDeviceFlow(
                  deviceCode: start.deviceCode,
                  backendUrl: backendUrl,
                  githubClientId: githubClientId,
                );
                if (!ctx.mounted || cancelled) return;
                if (poll.authorized && poll.accessToken.isNotEmpty) {
                  t.cancel();
                  var login = poll.login;
                  if (login.isEmpty) {
                    final chk = await _railwayDeploy.validateGitHubToken(poll.accessToken);
                    if (chk.valid && chk.login.isNotEmpty) login = chk.login;
                  }
                  final next = _settings.copyWith(
                    githubToken: poll.accessToken,
                    githubOwner: login.isNotEmpty ? login : _settings.githubOwner,
                    githubOAuthConnected: true,
                  );
                  await _vault.saveSettings(next);
                  if (ctx.mounted) Navigator.of(ctx).pop();
                  if (!mounted) return;
                  setState(() => _settings = next);
                  await _handleOAuthRedirect(
                    OAuthDeepLinkResult(
                      provider: 'github',
                      ok: true,
                      accessToken: poll.accessToken,
                      login: login,
                    ),
                  );
                } else if (poll.status == 'expired_token' || poll.status == 'access_denied') {
                  t.cancel();
                  setDialogState(() => statusText = 'Session ${poll.status}. Close and retry.');
                }
              } catch (_) {}
            },
          );

          return AlertDialog(
            backgroundColor: StudioColors.glassSurface,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
              side: const BorderSide(color: StudioColors.borderSlate),
            ),
            title: const Row(
              children: [
                Icon(Icons.hub_rounded, color: StudioColors.cyan, size: 20),
                SizedBox(width: 8),
                Expanded(
                  child: Text('Authorize GitHub (1-Tap)', style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800)),
                ),
              ],
            ),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(statusText, style: const TextStyle(color: StudioColors.textMuted, fontSize: 12, height: 1.4)),
                const SizedBox(height: 12),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                  decoration: BoxDecoration(
                    color: StudioColors.navyBg,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: StudioColors.cyan.withOpacity(0.55)),
                  ),
                  child: SelectableText(
                    start.userCode,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      color: StudioColors.cyan,
                      fontSize: 22,
                      fontWeight: FontWeight.w900,
                      letterSpacing: 3,
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    TextButton.icon(
                      onPressed: () {
                        Clipboard.setData(ClipboardData(text: start.userCode));
                        _toast('Code ${start.userCode} copied!');
                      },
                      icon: const Icon(Icons.copy_rounded, size: 15),
                      label: const Text('Copy Code'),
                    ),
                    const SizedBox(width: 8),
                    ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: StudioColors.bluePrimary,
                        foregroundColor: Colors.white,
                      ),
                      onPressed: () {
                        Clipboard.setData(ClipboardData(text: start.userCode));
                        _openExternalUrl(start.verificationUri);
                      },
                      icon: const Icon(Icons.open_in_new_rounded, size: 15),
                      label: const Text('Open GitHub'),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                const Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2)),
                    SizedBox(width: 8),
                    Text('Waiting for approval...', style: TextStyle(color: StudioColors.textMuted, fontSize: 11.5)),
                  ],
                ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () {
                  cancelled = true;
                  pollTimer?.cancel();
                  Navigator.of(ctx).pop();
                },
                child: const Text('Cancel'),
              ),
            ],
          );
        },
      ),
    );
    pollTimer?.cancel();
  }

  Future<void> _loadInstalledAppsQuickStrip() async {
    if (kIsWeb) return;
    setState(() => _loadingApps = true);
    try {
      final apps = await _appPickerService.getInstalledApps();
      if (!mounted) return;
      setState(() {
        _installedApps = apps;
        _loadingApps = false;
      });
    } catch (_) {
      if (mounted) setState(() => _loadingApps = false);
    }
  }

  Future<void> _refreshHealthAndConfig() async {
    BackendHealthStatus h;
    final backend = _effectiveBackendUrl;
    if (backend.isNotEmpty) {
      h = await _api.checkHealth(backend);
    } else {
      h = BackendHealthStatus.offline(
        _settings.hasGoogleSession ? 'Google AI Ready' : 'Direct AI Ready',
      );
    }
    try {
      final sync = await _walletService.syncPublicConfig(
        backendUrl: backend,
        otaConfigUrl: _settings.otaConfigUrl,
      );
      if (!mounted) return;
      var updatedSettings = _settings;
      if (!updatedSettings.hasBackendUrl && sync.config.defaultBackendUrl.trim().isNotEmpty) {
        updatedSettings = updatedSettings.copyWith(backendUrl: sync.config.defaultBackendUrl.trim());
        await _vault.saveSettings(updatedSettings);
      }
      if (!mounted) return;
      setState(() {
        _settings = updatedSettings;
        _health = h;
        _remoteConfig = sync.config;
        _wallet = sync.wallet;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _health = h);
    }
  }

  Future<void> _syncOtaSkills(String backendUrl, {bool silent = false}) async {
    try {
      final res = await _otaUpdater.syncLiveSkillsAndConfig(
        backendUrl: backendUrl.trim().isNotEmpty ? backendUrl : _effectiveBackendUrl,
        customOtaUrl: _settings.otaConfigUrl,
        vaultStorage: _vault,
        walletService: _walletService,
      );
      if (res == null || !mounted) {
        if (!silent) _toast('Could not reach OTA manifest right now.', isError: true);
        return;
      }
      var nextSettings = _settings;
      if (res.config != null &&
          !nextSettings.hasBackendUrl &&
          res.config!.defaultBackendUrl.trim().isNotEmpty) {
        nextSettings = nextSettings.copyWith(backendUrl: res.config!.defaultBackendUrl.trim());
        await _vault.saveSettings(nextSettings);
      }
      if (!mounted) return;
      setState(() {
        _settings = nextSettings;
        _skills = res.skills;
        _otaVersion = res.version;
        if (res.config != null) _remoteConfig = res.config!;
      });
      if (!silent) {
        _toast('Synced ${res.skills.length} live skills (v${res.version} via ${res.source})');
      }
    } catch (e) {
      if (!silent) _toast('OTA sync failed: $e', isError: true);
    }
  }

  Future<void> _checkForApkUpdate({bool silent = false}) async {
    try {
      final update = await _otaUpdater.checkForApkUpdate();
      if (!mounted) return;
      setState(() => _pendingApkUpdate = update);
      if (!silent) {
        if (update != null) {
          _toast('New release ${update.tagName} (${update.sizeMbLabel}) available!');
        } else {
          _toast('ForgePilot AI is already on the latest release.');
        }
      }
    } catch (e) {
      if (!silent) _toast('Update check failed: $e', isError: true);
    }
  }

  Future<void> _startInAppApkUpdate() async {
    final release = _pendingApkUpdate;
    if (release == null || _downloadingUpdate) return;
    setState(() {
      _downloadingUpdate = true;
      _updateDownloadProgress = 0.02;
      _updateProgressLabel = 'Starting ${release.tagName} download...';
    });
    try {
      final status = await _otaUpdater.downloadAndInstallUpdate(
        release,
        onProgress: (p, label) {
          if (!mounted) return;
          setState(() {
            _updateDownloadProgress = p;
            _updateProgressLabel = label;
          });
        },
      );
      if (!mounted) return;
      if (status == 'needs_permission') {
        _toast('Enable "Allow from this source" in Android Settings, then tap Update Now again.');
      } else {
        _toast('Installer opened for ${release.tagName}!');
      }
    } catch (e) {
      _toast('Self-update failed: $e', isError: true);
    } finally {
      if (mounted) {
        setState(() {
          _downloadingUpdate = false;
        });
      }
    }
  }

  Future<void> _toggleMic({required bool forChat}) async {
    final currentlyListening = forChat ? _listeningChat : _listeningTarget;
    if (currentlyListening) {
      await _speech.stop();
      setState(() {
        _listeningTarget = false;
        _listeningChat = false;
      });
      return;
    }
    try {
      final available = await _speech.initialize(
        onStatus: (status) {
          if (status == 'done' || status == 'notListening') {
            if (mounted) {
              setState(() {
                _listeningTarget = false;
                _listeningChat = false;
              });
            }
          }
        },
        onError: (_) {
          if (mounted) {
            setState(() {
              _listeningTarget = false;
              _listeningChat = false;
            });
          }
        },
      );
      if (!available) {
        _toast('Microphone speech recognition unavailable on this device.', isError: true);
        return;
      }
      setState(() {
        _listeningChat = forChat;
        _listeningTarget = !forChat;
      });
      await _speech.listen(
        onResult: (result) {
          setState(() {
            if (forChat) {
              _chatCtrl.text = result.recognizedWords;
            } else {
              _targetCtrl.text = result.recognizedWords;
              if (result.finalResult) _autoSuggestRepoName(result.recognizedWords);
            }
            if (result.finalResult) {
              _listeningTarget = false;
              _listeningChat = false;
            }
          });
        },
      );
    } catch (e) {
      setState(() {
        _listeningTarget = false;
        _listeningChat = false;
      });
      _toast('Voice capture error: $e', isError: true);
    }
  }

  Future<void> _selectInstalledAppAndRun(InstalledAppInfo app) async {
    if (_runningAll || _extractingApk) return;
    setState(() => _extractingApk = true);
    try {
      final meta = await _appPickerService.extractApkMetadata(app.packageName);
      if (!mounted) return;
      await _launchBuildFromMetadata(meta);
    } catch (e) {
      _toast('Failed inspecting ${app.appName}: $e', isError: true);
    } finally {
      if (mounted) setState(() => _extractingApk = false);
    }
  }

  Future<void> _pickApkFileAndRun() async {
    if (_runningAll || _extractingApk) return;
    setState(() => _extractingApk = true);
    try {
      final meta = await _appPickerService.pickAndInspectApkFile();
      if (!mounted || meta == null) return;
      await _launchBuildFromMetadata(meta);
    } catch (e) {
      _toast('Failed picking .apk file: $e', isError: true);
    } finally {
      if (mounted) setState(() => _extractingApk = false);
    }
  }

  Future<void> _openInstalledAppPickerModal() async {
    final meta = await showModalBottomSheet<ApkExtractedMetadata>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => InstalledAppPickerSheet(
        pickerService: _appPickerService,
        preloadedApps: _installedApps,
      ),
    );
    if (meta == null || !mounted) return;
    await _launchBuildFromMetadata(meta);
  }

  Future<void> _launchBuildFromMetadata(ApkExtractedMetadata meta) async {
    final slug = meta.appName
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9]+'), '-')
        .replaceAll(RegExp(r'^-+|-+$'), '');
    setState(() {
      _extractedApkMeta = meta;
      _selectedPlatform = 'flutter_android';
      _targetCtrl.text = meta.reconSummary;
      _repoCtrl.text = slug.isEmpty ? 'clean-app-rebuild' : '$slug-pro';
      _tabController.animateTo(0);
    });
    await _runFull11StagePipeline(apkMeta: meta);
  }

  void _openWalletSheet() {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => WalletTopUpSheet(
        walletService: _walletService,
        initialWallet: _wallet,
        config: _remoteConfig,
        backendUrl: _effectiveBackendUrl,
        onWalletUpdated: (updated) {
          if (mounted) setState(() => _wallet = updated);
        },
      ),
    );
  }

  void _openAdminPanel() {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => AdminPanelSheet(
        walletService: _walletService,
        initialConfig: _remoteConfig,
        backendUrl: _effectiveBackendUrl,
        onConfigOrWalletChanged: (cfg, updatedWallet) {
          if (mounted) {
            setState(() {
              _remoteConfig = cfg;
              _wallet = updatedWallet;
            });
          }
        },
      ),
    );
  }

  void _autoSuggestRepoName(String raw) {
    final cleaned = raw
        .trim()
        .toLowerCase()
        .replaceAll(RegExp(r'^https?://(www\.)?'), '')
        .split('/')
        .first
        .replaceAll(RegExp(r'[^a-z0-9]+'), '-')
        .replaceAll(RegExp(r'^-+|-+$'), '');
    if (cleaned.isNotEmpty && (_repoCtrl.text.trim().isEmpty || _repoCtrl.text == 'pulse-craft-app')) {
      _repoCtrl.text = cleaned.length > 28 ? cleaned.substring(0, 28) : cleaned;
    }
  }

  ({String targetUrl, String appIdea}) _parseTargetInput() {
    final raw = _targetCtrl.text.trim();
    final looksLikeUrl = RegExp(r'^(https?://|[a-z0-9-]+\.[a-z]{2,})(/.*)?$', caseSensitive: false)
        .hasMatch(raw);
    if (looksLikeUrl) {
      return (targetUrl: raw, appIdea: 'Clean-room rebuild & upgrade of $raw');
    }
    return (targetUrl: '', appIdea: raw);
  }

  void _appendOrUpdateFeedItem(AgentFeedItem item) {
    final idx = _agentFeed.indexWhere((e) => e.id == item.id);
    if (idx >= 0) {
      _agentFeed[idx] = item;
    } else {
      _agentFeed.add(item);
    }
  }

  Future<void> _runFull11StagePipeline({
    ApkExtractedMetadata? apkMeta,
    bool autoPush = true,
  }) async {
    if (_remoteConfig.killSwitch) {
      _toast('App updates paused by Owner OTA Kill Switch.', isError: true);
      return;
    }
    if (_targetCtrl.text.trim().isEmpty) {
      _toast('Enter a URL, package ID (e.g. com.chess), or app idea.', isError: true);
      return;
    }

    final parsed = _parseTargetInput();
    final runTag = DateTime.now().millisecondsSinceEpoch;
    final usedApk = apkMeta ?? _extractedApkMeta;
    final thoughtCardId = 'thought_$runTag';

    setState(() {
      _runningAll = true;
      _usedRealAiInCurrentProject = false;
      _agentCompletedCount = 0;
      _agentStatusLabel = 'Thinking & inspecting target app...';
      _tabController.animateTo(0);
      _appendOrUpdateFeedItem(
        AgentFeedItem(
          id: 'user_$runTag',
          kind: AgentFeedKind.user,
          title: usedApk != null
              ? '📦 Clone & Upgrade ${usedApk.appName} (${usedApk.packageName})\n${usedApk.activities.length} activities • ${usedApk.endpoints.length} endpoints'
              : _targetCtrl.text.trim(),
        ),
      );
      if (usedApk != null) {
        _appendOrUpdateFeedItem(
          AgentFeedItem(
            id: 'apk_$runTag',
            kind: AgentFeedKind.toolStep,
            title: '📦 APK Extractor — ${usedApk.appName} v${usedApk.versionName}',
            subtitle:
                '${usedApk.activities.length} activities • ${usedApk.permissions.length} permissions • ${usedApk.endpoints.length} endpoints',
            markdown: usedApk.reconSummary,
            status: 'done',
          ),
        );
      }
      _appendOrUpdateFeedItem(
        AgentFeedItem(
          id: thoughtCardId,
          kind: AgentFeedKind.thought,
          title: '💭 Thinking...',
          subtitle: 'Analyzing target & architecting complete Flutter project...',
          markdown: 'Inspecting target context & preparing real AI architecture...',
          status: 'running',
          expanded: true,
        ),
      );
    });

    var generatedOk = false;
    try {
      var finalProvider = 'offline_starter';
      var finalModel = '';
      var beforeAfterMd = '';
      var buildSummary = '';
      final effectiveVault = _effectiveVault;
      final backend = _effectiveBackendUrl;
      final useDirectAntigravity = effectiveVault.toAiKeysPayload().isNotEmpty ||
          !_health.online ||
          backend.isEmpty;

      if (!useDirectAntigravity && _health.online && backend.isNotEmpty) {
        setState(() => _agentStatusLabel = 'Executing via Backend AI Server...');
        final res = await _api.runFullPipeline(
          backendUrl: backend,
          vault: effectiveVault,
          projectId: _projectId,
          targetUrl: parsed.targetUrl,
          appIdea: parsed.appIdea,
          repoName: _repoCtrl.text.trim(),
          platform: _selectedPlatform,
        );
        _applyProjectPayload(res['project'] as Map<String, dynamic>?);
        final stageList = (res['stage_results'] as List?) ?? const [];
        setState(() {
          for (final s in stageList.whereType<Map<String, dynamic>>()) {
            final numStage = (s['stage_number'] as num?)?.toInt() ?? 1;
            final title = (s['stage_title'] ?? 'Stage $numStage').toString();
            final summary = (s['summary'] ?? '').toString();
            final md = (s['markdown_output'] ?? summary).toString();
            final prov = (s['provider_used'] ?? 'backend').toString();
            final dur = (s['duration_ms'] as num?)?.toInt() ?? 0;
            finalProvider = prov;
            _appendOrUpdateFeedItem(
              AgentFeedItem(
                id: 'stage_${runTag}_$numStage',
                kind: AgentFeedKind.toolStep,
                title: '✅ ${_shortStageName(title)}',
                subtitle: summary,
                markdown: md,
                provider: prov,
                status: 'done',
                durationMs: dur,
              ),
            );
          }
          _appendOrUpdateFeedItem(
            AgentFeedItem(
              id: thoughtCardId,
              kind: AgentFeedKind.thought,
              title: '💭 Thought',
              markdown: 'Completed backend generation cleanly.',
              status: 'done',
              expanded: false,
            ),
          );
          _agentCompletedCount = stageList.length;
          _previewReloadToken++;
        });
      } else {
        final agentSw = Stopwatch()..start();
        final res = await _directEngine.runAntigravityAgentBuild(
          vault: effectiveVault,
          targetUrl: parsed.targetUrl,
          appIdea: parsed.appIdea,
          repoName: _repoCtrl.text.trim(),
          platform: _selectedPlatform,
          apkMeta: usedApk,
          onThinkingDelta: (thoughtText, done) {
            if (!mounted) return;
            setState(() {
              _agentStatusLabel = done ? 'Code generation complete' : '💭 Thinking live...';
              _appendOrUpdateFeedItem(
                AgentFeedItem(
                  id: thoughtCardId,
                  kind: AgentFeedKind.thought,
                  title: done ? '💭 Thought' : '💭 Thinking...',
                  subtitle: thoughtText.split('\n').first,
                  markdown: thoughtText,
                  status: done ? 'done' : 'running',
                  durationMs: done ? agentSw.elapsedMilliseconds : 0,
                  expanded: !done ? true : true,
                ),
              );
            });
          },
          onToolBadge: (id, title, subtitle, status,
              {filePath = '', markdown = '', provider = '', durationMs = 0}) {
            if (!mounted) return;
            setState(() {
              if (status == 'done') _agentCompletedCount++;
              _agentStatusLabel = '$title — $subtitle';
              _appendOrUpdateFeedItem(
                AgentFeedItem(
                  id: '${id}_$runTag',
                  kind: AgentFeedKind.toolStep,
                  title: title,
                  subtitle: subtitle,
                  markdown: markdown,
                  provider: provider,
                  status: status,
                  durationMs: durationMs,
                  diffFilePath: filePath,
                ),
              );
            });
          },
          onFilesProgress: (partialFiles) {
            if (!mounted) return;
            setState(() {
              _files = partialFiles;
              _syncSelectedPaths();
              _previewReloadToken++;
            });
          },
        );
        agentSw.stop();
        finalProvider = res.provider;
        finalModel = res.model;
        beforeAfterMd = res.comparisonMarkdown;
        buildSummary = res.summary;
        if (mounted) {
          setState(() {
            _files = res.files;
            _syncSelectedPaths();
            _previewReloadToken++;
          });
        }
      }

      generatedOk = _files.isNotEmpty;
      final usedRealAi = finalProvider != 'on_device_synthesizer' &&
          finalProvider != 'local_pro_engine' &&
          finalProvider != 'offline_starter';
      _usedRealAiInCurrentProject = usedRealAi;

      final fileListMd = _files.map((f) => '- `${f.path}`').join('\n');
      final hasAiAccess = _settings.hasAiAccess;
      final missingGh = _settings.githubToken.trim().isEmpty;

      final reportMd = StringBuffer()
        ..writeln('### 📋 Build Changelog — `${_repoCtrl.text.trim()}`')
        ..writeln('- **Engine Used:** `$finalProvider${finalModel.isNotEmpty ? " ($finalModel)" : ""}`')
        ..writeln('- **Summary:** ${buildSummary.isNotEmpty ? buildSummary : "Generated full project files."}')
        ..writeln('- **Wallet Deducted:** `₹0` (${_remoteConfig.sandboxFreeMode ? "Free Sandbox Mode ON" : "Smart Guard"})')
        ..writeln('')
        ..writeln('**Generated Project Files (${_files.length}):**')
        ..writeln(fileListMd);

      final replyId = 'reply_$runTag';
      if (!mounted) return;
      setState(() {
        if (beforeAfterMd.trim().isNotEmpty) {
          _appendOrUpdateFeedItem(
            AgentFeedItem(
              id: 'compare_$runTag',
              kind: AgentFeedKind.assistant,
              title: '⚡ Before vs After: Why Your Upgraded App Is Better',
              provider: finalProvider,
              markdown: beforeAfterMd,
              expanded: true,
              actionType: 'before_after',
            ),
          );
        }
        _appendOrUpdateFeedItem(
          AgentFeedItem(
            id: replyId,
            kind: AgentFeedKind.assistant,
            title: 'ForgePilot Build Report (${_files.length} files)',
            provider: finalProvider,
            markdown: reportMd.toString(),
            expanded: true,
            actionType: !hasAiAccess ? 'open_settings' : 'none',
            diffFilePath: _files.any((f) => f.path == 'lib/main.dart') ? 'lib/main.dart' : '',
          ),
        );
        if (missingGh && autoPush) {
          _appendOrUpdateFeedItem(
            AgentFeedItem(
              id: 'gh_pat_warn_$runTag',
              kind: AgentFeedKind.warning,
              title: '⚠️ GitHub PAT Missing — Skipping Auto-Push',
              subtitle: 'Add GitHub PAT in ⚙ Keys & Tokens to auto-push & build APK',
              status: 'warning',
              actionType: 'open_settings',
            ),
          );
        }
      });
      if (_autoSpeak) {
        VoiceReadAloudService.instance.speak(replyId, reportMd.toString());
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _appendOrUpdateFeedItem(
            AgentFeedItem(
              id: thoughtCardId,
              kind: AgentFeedKind.thought,
              title: '💭 Thought (Stopped on API Error)',
              markdown: 'Stopped before generating mock files because configured AI call failed:\n$e',
              status: 'done',
              expanded: true,
            ),
          );
          _appendOrUpdateFeedItem(
            AgentFeedItem(
              id: 'err_$runTag',
              kind: AgentFeedKind.warning,
              title: '⚠️ AI Code Generation Failed',
              subtitle: e.toString(),
              markdown: '**Error Details:**\n```\n$e\n```\nCheck your Gemini / DeepSeek API Key in **⚙ Keys & Tokens** and retry.',
              status: 'warning',
              actionType: 'open_settings',
            ),
          );
        });
      }
      _toast('AI generation error: $e', isError: true);
    } finally {
      if (mounted) setState(() => _runningAll = false);
    }

    // 1-Click End-to-End: Automatically push generated repo & poll GitHub Actions for APK!
    if (generatedOk && autoPush && _settings.githubToken.trim().isNotEmpty && mounted) {
      await _pushToGitHub(silentDialog: true);
    }
  }

  String _shortStageName(String raw) => raw.replaceFirst(RegExp(r'^\d+\.\s*'), '');

  Future<bool> _handleInlineCredentialPaste(String msg) async {
    final detected = _railwayDeploy.detectTokensInMessage(msg);
    if (!detected.anyDetected) return false;

    final savedLabels = <String>[];
    var nextSettings = _settings;

    if (detected.geminiKey != null) {
      nextSettings = nextSettings.copyWith(geminiKey: detected.geminiKey);
      savedLabels.add('Gemini API Key');
    }
    if (detected.deepseekKey != null) {
      nextSettings = nextSettings.copyWith(deepseekKey: detected.deepseekKey);
      savedLabels.add('DeepSeek API Key');
    }
    if (detected.anthropicKey != null) {
      nextSettings = nextSettings.copyWith(anthropicKey: detected.anthropicKey);
      savedLabels.add('Anthropic Claude Key');
    }
    if (detected.openaiKey != null) {
      nextSettings = nextSettings.copyWith(openaiKey: detected.openaiKey);
      savedLabels.add('OpenAI Key');
    }
    if (detected.groqKey != null) {
      nextSettings = nextSettings.copyWith(groqKey: detected.groqKey);
      savedLabels.add('Groq Key');
    }
    if (detected.railwayToken != null) {
      nextSettings = nextSettings.copyWith(railwayToken: detected.railwayToken);
      savedLabels.add('Railway Token');
    }

    var ghStatusNote = '';
    if (detected.githubToken != null) {
      final check = await _railwayDeploy.validateGitHubToken(detected.githubToken!);
      nextSettings = nextSettings.copyWith(
        githubToken: detected.githubToken,
        githubOwner: check.valid && check.login.isNotEmpty ? check.login : nextSettings.githubOwner,
      );
      if (check.valid) {
        savedLabels.add('GitHub Token (@${check.login})');
        ghStatusNote = '\n- Verified GitHub user via `GET /user`: **@${check.login}**';
      } else {
        savedLabels.add('GitHub Token (unverified: ${check.error})');
      }
    }

    await _vault.saveSettings(nextSettings);
    if (!mounted) return true;
    final turnId = DateTime.now().millisecondsSinceEpoch;
    final confirmMd = '### 🔐 Credentials Saved Automatically\n'
        '- Saved: ${savedLabels.map((e) => '**$e**').join(', ')}$ghStatusNote\n\n'
        'You can now run **🚀 BUILD & UPGRADE APP** or push directly to GitHub!';
    setState(() {
      _settings = nextSettings;
      _ghOwnerBarCtrl.text = nextSettings.githubOwner;
      _tabController.animateTo(0);
      _appendOrUpdateFeedItem(
        AgentFeedItem(
          id: 'tok_u_$turnId',
          kind: AgentFeedKind.user,
          title: '🔐 Saved pasted token(s)',
        ),
      );
      _appendOrUpdateFeedItem(
        AgentFeedItem(
          id: 'tok_a_$turnId',
          kind: AgentFeedKind.assistant,
          title: 'ForgePilot Vault Updated',
          provider: 'vault_wizard',
          markdown: confirmMd,
          expanded: true,
        ),
      );
    });
    await _refreshHealthAndConfig();
    return true;
  }

  Future<void> _sendBottomChatMessage([String? presetMessage]) async {
    final msg = (presetMessage ?? _chatCtrl.text).trim();
    if (msg.isEmpty || _runningAll || _chatSending) return;

    if (presetMessage == null) _chatCtrl.clear();

    // Auto-detect pasted API / GitHub / Railway tokens in chat input
    if (await _handleInlineCredentialPaste(msg)) {
      return;
    }

    // If no project exists yet (or user asks to build & push a new app), run full pipeline + auto-push!
    final lowerMsg = msg.toLowerCase();
    final wantsPush = lowerMsg.contains('push') &&
        (lowerMsg.contains('github') || lowerMsg.contains('repo') || lowerMsg.contains('apk'));
    if (_files.isEmpty) {
      _targetCtrl.text = msg;
      _autoSuggestRepoName(msg);
      await _runFull11StagePipeline(autoPush: true);
      return;
    }

    final turnId = DateTime.now().millisecondsSinceEpoch;
    final beforeFilesMap = <String, String>{for (final f in _files) f.path: f.content};
    final chatThoughtId = 'chat_thought_$turnId';

    setState(() {
      _chatSending = true;
      _tabController.animateTo(0);
      _appendOrUpdateFeedItem(
        AgentFeedItem(
          id: 'chat_u_$turnId',
          kind: AgentFeedKind.user,
          title: msg,
        ),
      );
      _appendOrUpdateFeedItem(
        AgentFeedItem(
          id: 'chat_t_$turnId',
          kind: AgentFeedKind.toolStep,
          title: 'Applying follow-up changes to project files...',
          status: 'running',
        ),
      );
    });

    try {
      String reply;
      List<String> actions;
      String provider;
      int durationMs;

      final effectiveVault = _effectiveVault;
      final backend = _effectiveBackendUrl;

      if (effectiveVault.toAiKeysPayload().isEmpty && _health.online && backend.isNotEmpty) {
        final res = await _api.sendAgentChat(
          backendUrl: backend,
          message: msg,
          vault: effectiveVault,
          projectId: _projectId,
          files: _files,
        );
        reply = (res['reply'] ?? 'Updated project files.').toString();
        actions = ((res['tool_actions'] as List?) ?? const []).map((e) => e.toString()).toList();
        provider = (res['provider_used'] ?? 'railway').toString();
        durationMs = (res['duration_ms'] as num?)?.toInt() ?? 0;

        final updatedList = ((res['updated_files'] as List?) ?? const [])
            .whereType<Map<String, dynamic>>()
            .map(GeneratedFileItem.fromJson)
            .toList();
        if (updatedList.isNotEmpty) {
          final merged = <String, GeneratedFileItem>{for (final f in _files) f.path: f};
          for (final u in updatedList) {
            merged[u.path] = u;
          }
          _files = merged.values.toList()..sort((a, b) => a.path.compareTo(b.path));
        }
      } else {
        final res = await _directEngine.runFollowUpAgentChat(
          message: msg,
          vault: effectiveVault,
          currentFiles: _files,
          onThoughtChunk: (thoughtText) {
            if (!mounted) return;
            setState(() {
              _appendOrUpdateFeedItem(
                AgentFeedItem(
                  id: chatThoughtId,
                  kind: AgentFeedKind.thought,
                  title: '💭 Thinking...',
                  markdown: thoughtText,
                  status: 'running',
                  expanded: false,
                ),
              );
            });
          },
        );
        reply = res.reply;
        actions = res.toolActions;
        provider = res.providerUsed;
        durationMs = res.durationMs;
        _files = res.updatedFiles;
        if (res.thinking.trim().isNotEmpty && mounted) {
          setState(() {
            _appendOrUpdateFeedItem(
              AgentFeedItem(
                id: chatThoughtId,
                kind: AgentFeedKind.thought,
                title: '💭 Thought',
                markdown: res.thinking.trim(),
                status: 'done',
                expanded: false,
              ),
            );
          });
        }
      }

      // Compute primary file diff for View Code / ± View Diff
      var primaryDiffPath = '';
      var prevContent = '';
      var newContent = '';
      for (final f in _files) {
        final oldC = beforeFilesMap[f.path];
        if (oldC == null || oldC != f.content) {
          primaryDiffPath = f.path;
          prevContent = oldC ?? '';
          newContent = f.content;
          break;
        }
      }

      final noAiAccess = !_settings.hasAiAccess;
      if (provider != 'on_device_synthesizer' && provider != 'local_pro_engine') {
        _usedRealAiInCurrentProject = true;
      }

      final detailedReply = StringBuffer()
        ..writeln(reply)
        ..writeln('')
        ..writeln('**Changes Applied (${actions.length}):**')
        ..writeln(actions.isEmpty ? '- No files modified' : actions.map((a) => '- `$a`').join('\n'));
      if (noAiAccess) {
        detailedReply
          ..writeln('')
          ..writeln(
              '> 💡 Running in offline template mode (`$provider`). Add a **Gemini** or **DeepSeek** key in **⚙ Keys & Tokens** / Vault for live LLM code edits.');
      }

      final replyId = 'chat_a_$turnId';
      if (!mounted) return;
      setState(() {
        _syncSelectedPaths();
        _previewReloadToken++;
        _appendOrUpdateFeedItem(
          AgentFeedItem(
            id: 'chat_t_$turnId',
            kind: AgentFeedKind.toolStep,
            title: '✅ ${actions.isNotEmpty ? actions.first : "Updated project workspace"}',
            subtitle: actions.join(' • '),
            markdown: actions.map((a) => '- $a').join('\n'),
            provider: provider,
            status: 'done',
            durationMs: durationMs,
            diffFilePath: primaryDiffPath,
            previousContent: prevContent,
            newContent: newContent,
          ),
        );
        _appendOrUpdateFeedItem(
          AgentFeedItem(
            id: replyId,
            kind: AgentFeedKind.assistant,
            title: 'ForgePilot Agent Report',
            provider: provider,
            markdown: detailedReply.toString(),
            expanded: true,
            actionType: noAiAccess ? 'open_settings' : 'none',
            diffFilePath: primaryDiffPath,
          ),
        );
      });
      if (_autoSpeak) {
        VoiceReadAloudService.instance.speak(replyId, detailedReply.toString());
      }
      if (wantsPush && mounted) {
        setState(() => _chatSending = false);
        await _pushToGitHub(silentDialog: true);
        return;
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _appendOrUpdateFeedItem(
            AgentFeedItem(
              id: 'chat_t_$turnId',
              kind: AgentFeedKind.warning,
              title: '⚠️ Follow-up edit error',
              subtitle: e.toString(),
              status: 'warning',
            ),
          );
        });
      }
    } finally {
      if (mounted) setState(() => _chatSending = false);
    }
  }

  Future<void> _deployBackendToRailway(String owner, String repo) async {
    if (_settings.railwayToken.trim().isEmpty) {
      _toast('Add your Railway API Token in Vault (or paste UUID token in chat) first.', isError: true);
      _scaffoldKey.currentState?.openEndDrawer();
      return;
    }
    try {
      final res = await _railwayDeploy.deployToRailway(
        railwayToken: _settings.railwayToken,
        githubOwner: owner,
        repoName: repo,
      );
      if (!mounted) return;
      final id = 'railway_${DateTime.now().millisecondsSinceEpoch}';
      final md = '### 🚄 Railway Deployment Provisioned\n'
          '- **Message:** ${res.message}\n'
          '- **Project ID:** `${res.projectId}`\n'
          '- **Dashboard:** ${res.projectUrl}';
      setState(() {
        _appendOrUpdateFeedItem(
          AgentFeedItem(
            id: id,
            kind: AgentFeedKind.assistant,
            title: 'Railway Cloud Deployment Ready',
            provider: 'railway_gql',
            markdown: md,
            expanded: true,
          ),
        );
      });
      _toast('Railway project created!');
      await _openExternalUrl(res.projectUrl);
    } catch (e) {
      _toast('Railway deploy failed: $e', isError: true);
    }
  }

  void _syncSelectedPaths() {
    if (_files.isNotEmpty &&
        (_selectedFilePath == null || !_files.any((f) => f.path == _selectedFilePath))) {
      final htmlFirst = _files.where((f) => f.path.endsWith('.html')).toList();
      _selectedFilePath = htmlFirst.isNotEmpty ? htmlFirst.first.path : _files.first.path;
    }
    final htmlChoices = _files.where((f) => f.path.endsWith('.html')).toList();
    if (htmlChoices.isNotEmpty && !htmlChoices.any((f) => f.path == _selectedPreviewPath)) {
      _selectedPreviewPath = htmlChoices.first.path;
    }
  }

  void _applyProjectPayload(Map<String, dynamic>? proj) {
    if (proj == null) return;
    final filesRaw = (proj['files'] as List?) ?? const [];
    final parsedFiles = filesRaw
        .whereType<Map<String, dynamic>>()
        .map(GeneratedFileItem.fromJson)
        .toList();

    setState(() {
      _projectId = proj['id']?.toString() ?? _projectId;
      if ((proj['repo_name'] ?? '').toString().isNotEmpty) {
        _repoCtrl.text = proj['repo_name'].toString();
      }
      _files = parsedFiles;
      _syncSelectedPaths();
    });
  }

  Future<void> _saveEditedFile(String path, String newContent) async {
    setState(() {
      _files = _files
          .map((f) => f.path == path ? f.copyWith(content: newContent) : f)
          .toList();
      if (path.endsWith('.html')) {
        _selectedPreviewPath = path;
        _previewReloadToken++;
      }
    });
    final backend = _effectiveBackendUrl;
    if (_projectId != null && _health.online && backend.isNotEmpty) {
      try {
        await _api.saveFiles(
          backendUrl: backend,
          projectId: _projectId!,
          files: _files,
        );
        _toast('Saved $path to project workspace');
      } catch (e) {
        _toast('Updated locally (backend sync skipped: $e)');
      }
    } else {
      _toast('Saved edit to $path');
    }
  }

  Future<void> _pushToGitHub({bool silentDialog = false}) async {
    if (_files.isEmpty) {
      _toast('Build an app first so there are project files to push.', isError: true);
      return;
    }
    if (_settings.githubToken.trim().isEmpty) {
      _toast('Enter your GitHub Personal Access Token (ghp_...) and click Save to push.', isError: true);
      await _openQuickKeysDialog();
      if (_settings.githubToken.trim().isEmpty || !mounted) {
        return;
      }
    }
    if (!_remoteConfig.sandboxFreeMode && _usedRealAiInCurrentProject && !_wallet.canBuild) {
      _toast(
        'Insufficient balance for Real-AI GitHub Push (₹${_remoteConfig.buildPriceInr} required). Top up wallet!',
        isError: true,
      );
      _openWalletSheet();
      return;
    }

    final pushTag = DateTime.now().millisecondsSinceEpoch;
    final repoName = _repoCtrl.text.trim().isEmpty ? 'forgepilot-app' : _repoCtrl.text.trim();
    final ownerName = _ghOwnerBarCtrl.text.trim().isEmpty
        ? _settings.githubOwner
        : _ghOwnerBarCtrl.text.trim();
    final pushToolId = 'tool_push_$pushTag';

    setState(() {
      _pushingGitHub = true;
      _agentStatusLabel = '🚀 Pushing to GitHub ($ownerName/$repoName)...';
      _appendOrUpdateFeedItem(
        AgentFeedItem(
          id: pushToolId,
          kind: AgentFeedKind.toolStep,
          title: '🚀 Pushing to GitHub',
          subtitle: 'Creating repo & pushing ${_files.length} files to $ownerName/$repoName...',
          status: 'running',
        ),
      );
    });

    try {
      final res = await _directEngine.pushProjectDirectToGitHub(
        token: _settings.githubToken,
        owner: ownerName,
        repoName: repoName,
        privateRepo: _settings.privateRepo,
        files: _files,
      );

      // Smart Wallet Guard: Charge ONLY after successful Real-AI GitHub Push (and ₹0 in Sandbox Free Mode)
      final prevBalance = _wallet.balanceInr;
      final updatedWallet = await _walletService.chargeForBuild(
        backendUrl: _effectiveBackendUrl,
        usedRealAi: _usedRealAiInCurrentProject,
      );
      final deductedInr = (prevBalance - updatedWallet.balanceInr).clamp(0, prevBalance);

      final owner = (res['owner'] ?? ownerName).toString();
      final repo = (res['repo'] ?? repoName).toString();
      final repoUrl = (res['repo_url'] ?? 'https://github.com/$owner/$repo').toString();
      final actionsUrl = (res['actions_url'] ?? '$repoUrl/actions').toString();
      final releasesUrl = (res['releases_url'] ?? '$repoUrl/releases').toString();
      final sha = (res['commit_sha'] ?? '').toString();
      final injected = ((res['injected_files'] as List?) ?? const []).join(', ');
      final startedAtMs = DateTime.now().millisecondsSinceEpoch.toString();

      final pushReportMd = StringBuffer()
        ..writeln('### 🚀 Pushed to GitHub (`$owner/$repo`)')
        ..writeln('- **Repository:** $repoUrl')
        ..writeln('- **Commit SHA:** `${sha.length > 8 ? sha.substring(0, 8) : sha}`')
        ..writeln('- **Files Pushed:** `${res['files_pushed'] ?? _files.length}`')
        ..writeln(injected.isNotEmpty
            ? '- **Auto-Injected CI:** `$injected`'
            : '- **CI Workflow:** `.github/workflows/build-apk.yml` active')
        ..writeln(
            '- **Wallet Charge:** `₹$deductedInr` (${_remoteConfig.sandboxFreeMode ? "Free Sandbox Mode ON" : (_usedRealAiInCurrentProject ? "AI GitHub Push" : "Template Build Free")})');

      final pushCardId = 'gh_push_$pushTag';
      final waitToolId = 'actions_wait_$pushTag';
      if (!mounted) return;
      setState(() {
        _wallet = updatedWallet;
        _agentStatusLabel = '🏗️ Polling GitHub Actions APK ($owner/$repo)...';
        _tabController.animateTo(0);
        _appendOrUpdateFeedItem(
          AgentFeedItem(
            id: pushToolId,
            kind: AgentFeedKind.toolStep,
            title: '🚀 Pushed to GitHub',
            subtitle: '$owner/$repo (${res['files_pushed'] ?? _files.length} files)',
            markdown: pushReportMd.toString(),
            status: 'done',
          ),
        );
        _appendOrUpdateFeedItem(
          AgentFeedItem(
            id: waitToolId,
            kind: AgentFeedKind.toolStep,
            title: '🏗️ Waiting for GitHub Actions APK',
            subtitle: 'Queued ($owner/$repo) — polling every 10s...',
            status: 'running',
          ),
        );
        _appendOrUpdateFeedItem(
          AgentFeedItem(
            id: pushCardId,
            kind: AgentFeedKind.assistant,
            title: 'GitHub Actions Live APK Builder ($owner/$repo)',
            provider: 'github_ci',
            markdown: pushReportMd.toString(),
            expanded: true,
            actionType: 'github_tracker',
            actionData: {
              'owner': owner,
              'repo': repo,
              'repo_url': repoUrl,
              'actions_url': actionsUrl,
              'releases_url': releasesUrl,
              'status': 'queued',
              'conclusion': '',
              'apk_name': '',
              'apk_url': releasesUrl,
              'started_at_ms': startedAtMs,
            },
          ),
        );
      });
      if (_autoSpeak) {
        VoiceReadAloudService.instance.speak(pushCardId, pushReportMd.toString());
      }
      _startAutoPollingGithubActions(
        cardId: pushCardId,
        waitToolId: waitToolId,
        owner: owner,
        repo: repo,
        startedAtMs: startedAtMs,
      );
      if (!silentDialog) {
        _showGitHubSuccessDialog(res, releasesUrl: releasesUrl);
      } else {
        _toast('Pushed to $owner/$repo! Tracking GitHub Actions APK every 10s...');
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _appendOrUpdateFeedItem(
            AgentFeedItem(
              id: pushToolId,
              kind: AgentFeedKind.warning,
              title: '⚠️ GitHub Push Failed',
              subtitle: e.toString(),
              status: 'warning',
              actionType: 'open_settings',
            ),
          );
        });
      }
      _toast('GitHub push failed: $e', isError: true);
    } finally {
      if (mounted) setState(() => _pushingGitHub = false);
    }
  }

  void _startAutoPollingGithubActions({
    required String cardId,
    required String waitToolId,
    required String owner,
    required String repo,
    required String startedAtMs,
  }) {
    _actionsPollTimer?.cancel();
    var ticks = 0;

    Future<void> pollOnce() async {
      if (!mounted) {
        _actionsPollTimer?.cancel();
        return;
      }
      ticks++;
      final live = await _directEngine.fetchGitHubBuildStatus(
        owner: owner,
        repo: repo,
        token: _settings.githubToken,
      );
      if (!mounted) return;

      final status = live['status'] ?? 'queued';
      final conclusion = live['conclusion'] ?? '';
      final apkName = live['apk_name'] ?? '';
      final apkUrl = live['apk_url'] ?? 'https://github.com/$owner/$repo/releases';
      final releaseTag = live['release_tag'] ?? '';
      final actionsUrl = live['actions_url'] ?? 'https://github.com/$owner/$repo/actions';
      final readyApk = apkName.isNotEmpty;
      final failedBuild = status == 'completed' && conclusion.isNotEmpty && conclusion != 'success';

      setState(() {
        final cardIdx = _agentFeed.indexWhere((e) => e.id == cardId);
        if (cardIdx >= 0) {
          final existing = _agentFeed[cardIdx];
          _agentFeed[cardIdx] = existing.copyWith(
            actionData: {
              ...existing.actionData,
              'status': status,
              'conclusion': conclusion,
              'actions_url': actionsUrl,
              'apk_name': apkName,
              'apk_url': apkUrl,
              'release_tag': releaseTag,
              'started_at_ms': startedAtMs,
            },
          );
        }
        _appendOrUpdateFeedItem(
          AgentFeedItem(
            id: waitToolId,
            kind: failedBuild ? AgentFeedKind.warning : AgentFeedKind.toolStep,
            title: readyApk
                ? '✅ APK Ready: $apkName'
                : (failedBuild ? '⚠️ Actions Build Failed ($conclusion)' : '🏗️ Waiting for GitHub Actions APK'),
            subtitle: readyApk
                ? 'Tap ⬇️ Download Built APK ($releaseTag)'
                : '$status${conclusion.isNotEmpty ? " ($conclusion)" : ""} — check #$ticks',
            status: readyApk ? 'done' : (failedBuild ? 'warning' : 'running'),
          ),
        );
        if (readyApk) {
          _agentStatusLabel = '✅ APK ready: $apkName';
        } else if (failedBuild) {
          _agentStatusLabel = '⚠️ Build $conclusion';
        }
      });

      if (readyApk) {
        _actionsPollTimer?.cancel();
        _toast('🎉 APK built & ready: $apkName');
      } else if (failedBuild || ticks >= 72) {
        _actionsPollTimer?.cancel();
      }
    }

    Future<void>.delayed(const Duration(seconds: 3), pollOnce);
    _actionsPollTimer = Timer.periodic(const Duration(seconds: 10), (_) => pollOnce());
  }

  Future<void> _openExternalUrl(String rawUrl) async {
    final uri = Uri.tryParse(rawUrl.trim());
    if (uri == null) return;
    await launchUrl(uri, mode: LaunchMode.externalApplication);
  }

  void _showGitHubSuccessDialog(Map<String, dynamic> res, {String releasesUrl = ''}) {
    final repoUrl = (res['repo_url'] ?? '').toString();
    final relUrl = releasesUrl.isNotEmpty ? releasesUrl : '$repoUrl/releases';
    final sha = (res['commit_sha'] ?? '').toString();
    final injected = ((res['injected_files'] as List?) ?? const []).join(', ');
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: StudioColors.glassSurface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        title: const Row(
          children: [
            Icon(Icons.rocket_launch_rounded, color: StudioColors.emerald),
            SizedBox(width: 8),
            Text('Pushed to GitHub!', style: TextStyle(fontSize: 17)),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Repo: ${res['owner']}/${res['repo']}',
                style: const TextStyle(color: StudioColors.textPrimary, fontWeight: FontWeight.w600)),
            const SizedBox(height: 6),
            Text('Files pushed: ${res['files_pushed']}',
                style: const TextStyle(color: StudioColors.textMuted, fontSize: 13)),
            if (injected.isNotEmpty) ...[
              const SizedBox(height: 4),
              Text('Auto-injected CI: $injected',
                  style: const TextStyle(color: StudioColors.cyan, fontSize: 12)),
            ],
            const SizedBox(height: 6),
            Text('Commit: ${sha.length > 8 ? sha.substring(0, 8) : sha}',
                style: const TextStyle(fontFamily: 'monospace', fontSize: 12)),
            const SizedBox(height: 10),
            SelectableText(
              repoUrl,
              style: const TextStyle(color: StudioColors.emerald, fontSize: 12),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Close'),
          ),
          OutlinedButton.icon(
            style: OutlinedButton.styleFrom(
              foregroundColor: StudioColors.cyan,
              side: BorderSide(color: StudioColors.cyan.withOpacity(0.5)),
            ),
            onPressed: () => _openExternalUrl(relUrl),
            icon: const Icon(Icons.android_rounded, size: 16),
            label: const Text('Releases / APK'),
          ),
          ElevatedButton.icon(
            style: ElevatedButton.styleFrom(
              backgroundColor: StudioColors.emerald,
              foregroundColor: const Color(0xFF042F2E),
            ),
            onPressed: () => _openExternalUrl(repoUrl),
            icon: const Icon(Icons.open_in_new_rounded, size: 16),
            label: const Text('Open Repo'),
          ),
        ],
      ),
    );
  }

  Future<void> _downloadZip() async {
    if (_files.isEmpty) {
      _toast('Build an app before exporting a ZIP.', isError: true);
      return;
    }
    setState(() => _exportingZip = true);
    try {
      Uint8List bytes;
      final repo = _repoCtrl.text.trim().isEmpty ? 'forgepilot-project' : _repoCtrl.text.trim();
      final backend = _effectiveBackendUrl;
      if (_health.online && backend.isNotEmpty) {
        try {
          bytes = await _api.exportZipBytes(
            backendUrl: backend,
            repoName: repo,
            projectId: _projectId,
            files: _files,
          );
        } catch (_) {
          bytes = _buildZipLocally(repo);
        }
      } else {
        bytes = _buildZipLocally(repo);
      }
      final saved = await saveAndShareZipBytes(bytes, '$repo.zip');
      _toast('ZIP ready: $saved');
    } catch (e) {
      _toast('ZIP export failed: $e', isError: true);
    } finally {
      if (mounted) setState(() => _exportingZip = false);
    }
  }

  Uint8List _buildZipLocally(String repo) {
    final archive = Archive();
    for (final f in _files) {
      final raw = utf8.encode(f.content);
      archive.addFile(ArchiveFile('$repo/${f.path}', raw.length, raw));
    }
    return Uint8List.fromList(ZipEncoder().encode(archive) ?? const []);
  }

  String _activeHtmlForPreview() {
    for (final f in _files) {
      if (f.path == _selectedPreviewPath) return f.content;
    }
    for (final f in _files) {
      if (f.path.endsWith('.html')) return f.content;
    }
    return '''
<!DOCTYPE html>
<html>
<body style="margin:0;background:#0b1020;color:#94a3b8;font-family:sans-serif;display:flex;align-items:center;justify-content:center;height:100vh;text-align:center;padding:24px;">
  <div>
    <h2 style="color:#10b981;margin-bottom:8px;">ForgePilot AI Live Preview</h2>
    <p>Tap BUILD & UPGRADE APP (ALL 11 STAGES) or pick an installed app to preview your interactive upgraded app here.</p>
  </div>
</body>
</html>
''';
  }

  void _toast(String msg, {bool isError = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(msg),
        backgroundColor: isError ? const Color(0xFF7F1D1D) : const Color(0xFF064E3B),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      key: _scaffoldKey,
      endDrawer: VaultSettingsDrawer(
        initialSettings: _settings,
        otaVersion: _otaVersion,
        onSyncOta: _syncOtaSkills,
        onCheckAppUpdate: () => _checkForApkUpdate(),
        onGoogleSignIn: _signInWithGoogle,
        onGoogleSignOut: _signOutGoogle,
        onGitHubConnect: _connectGitHub1Tap,
        onGitHubDisconnect: _disconnectGitHub,
        onOpenAdminPanel: _openAdminPanel,
        onSave: (updated) async {
          await _saveCredentialsFromUi(
            updated,
            repoNameOverride: updated.defaultRepoName,
            verifyGithubIfNeeded: false,
          );
        },
      ),
      body: Container(
        color: StudioColors.navyBg,
        child: SafeArea(
          child: Column(
            children: [
              _buildTopHeader(),
              _buildTelemetryStrip(),
              if (_pendingApkUpdate != null) _buildApkUpdateBanner(),
              if (_remoteConfig.otaBannerText.trim().isNotEmpty) _buildOtaBanner(),
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 4, 12, 6),
                child: Column(
                  children: [
                    _buildWorkspaceTabs(),
                    if (_showTargetConfigBar) ...[
                      const SizedBox(height: 6),
                      _buildCompactTargetConfigBar(),
                    ],
                    if (_installedApps.isNotEmpty) ...[
                      const SizedBox(height: 6),
                      _buildCompactInstalledAppsStrip(),
                    ],
                  ],
                ),
              ),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: TabBarView(
                    controller: _tabController,
                    children: [
                      AgentFeedWorkspace(
                        feedItems: _agentFeed,
                        vaultSettings: _settings,
                        activeTargetLabel: _extractedApkMeta?.appName.isNotEmpty == true
                            ? _extractedApkMeta!.appName
                            : _targetCtrl.text.trim(),
                        activeRepoName: _repoCtrl.text.trim(),
                        isRunning: _runningAll,
                        completedStages: _agentCompletedCount,
                        totalStages: _skills.length,
                        activeStatusLabel: _agentStatusLabel,
                        onToggleExpanded: (id) {
                          setState(() {
                            final idx = _agentFeed.indexWhere((e) => e.id == id);
                            if (idx >= 0) {
                              _agentFeed[idx] =
                                  _agentFeed[idx].copyWith(expanded: !_agentFeed[idx].expanded);
                            }
                          });
                        },
                        onQuickPrompt: (prompt) {
                          _targetCtrl.text = prompt;
                          _autoSuggestRepoName(prompt);
                          _runFull11StagePipeline();
                        },
                        onOpenSettings: () => _scaffoldKey.currentState?.openEndDrawer(),
                        onQuickPasteKeys: _openQuickKeysDialog,
                        onRunUpgradePipeline: () => _runFull11StagePipeline(),
                        onOpenUrl: _openExternalUrl,
                        onViewFile: (path) {
                          setState(() => _selectedFilePath = path);
                          _tabController.animateTo(1);
                        },
                        onRefreshGithubBuild: (owner, repo) => _directEngine.fetchGitHubBuildStatus(
                          owner: owner,
                          repo: repo,
                          token: _settings.githubToken,
                        ),
                        onDeployRailway: _deployBackendToRailway,
                        onSaveManualCredentials: (updated, repoName) => _saveCredentialsFromUi(
                          updated,
                          repoNameOverride: repoName,
                          verifyGithubIfNeeded: false,
                        ),
                        onGoogleSignIn: _signInWithGoogle,
                        onGitHubConnect: _connectGitHub1Tap,
                      ),
                      CodeTreeEditorWorkspace(
                        files: _files,
                        selectedPath: _selectedFilePath,
                        onSelectPath: (p) => setState(() => _selectedFilePath = p),
                        onUpdateFile: _saveEditedFile,
                      ),
                      _buildLivePreviewTab(),
                    ],
                  ),
                ),
              ),
              _buildBottomChatComposer(),
              _buildBottomExecutiveBar(),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _openQuickKeysDialog() async {
    final ownerCtrl = TextEditingController(
      text: _ghOwnerBarCtrl.text.trim().isNotEmpty
          ? _ghOwnerBarCtrl.text.trim()
          : _settings.githubOwner,
    );
    final repoCtrl = TextEditingController(
      text: _repoCtrl.text.trim().isNotEmpty
          ? _repoCtrl.text.trim()
          : _settings.defaultRepoName,
    );
    final ghCtrl = TextEditingController(text: _settings.githubToken);
    final gemCtrl = TextEditingController(text: _settings.geminiKey);
    final dsCtrl = TextEditingController(text: _settings.deepseekKey);
    final rwCtrl = TextEditingController(text: _settings.railwayToken);

    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: StudioColors.glassSurface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: const BorderSide(color: StudioColors.borderSlate),
        ),
        title: const Row(
          children: [
            Icon(Icons.vpn_key_rounded, color: StudioColors.cyan, size: 19),
            SizedBox(width: 8),
            Expanded(
              child: Text('Manual Credentials Setup', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
            ),
          ],
        ),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextField(
                controller: ownerCtrl,
                decoration: const InputDecoration(
                  labelText: 'GitHub Username / Owner',
                  hintText: 'akashtyagi534-tech',
                  isDense: true,
                ),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: repoCtrl,
                decoration: const InputDecoration(
                  labelText: 'Default Target Repo Name',
                  hintText: 'urinight-pro-apk',
                  isDense: true,
                ),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: ghCtrl,
                decoration: const InputDecoration(
                  labelText: 'GitHub Personal Access Token (PAT)',
                  hintText: 'ghp_... or github_pat_...',
                  isDense: true,
                ),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: gemCtrl,
                decoration: const InputDecoration(
                  labelText: 'Gemini API Key',
                  hintText: 'AIza...',
                  isDense: true,
                ),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: dsCtrl,
                decoration: const InputDecoration(
                  labelText: 'DeepSeek API Key',
                  hintText: 'sk-...',
                  isDense: true,
                ),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: rwCtrl,
                decoration: const InputDecoration(
                  labelText: 'Railway API Token (Optional)',
                  hintText: 'xxxxxxxx-xxxx-xxxx-xxxx-xxxxxxxxxxxx',
                  isDense: true,
                ),
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                children: [
                  TextButton(
                    onPressed: () => _openExternalUrl(RailwayDeployService.githubCreateTokenUrl),
                    child: const Text('Create GitHub PAT ↗', style: TextStyle(fontSize: 11.5)),
                  ),
                  TextButton(
                    onPressed: () => _openExternalUrl(RailwayDeployService.geminiApiKeyUrl),
                    child: const Text('Get Gemini Key ↗', style: TextStyle(fontSize: 11.5)),
                  ),
                  TextButton(
                    onPressed: () {
                      Navigator.of(ctx).pop();
                      _scaffoldKey.currentState?.openEndDrawer();
                    },
                    child: const Text('Full Vault', style: TextStyle(fontSize: 11.5)),
                  ),
                ],
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: StudioColors.emerald,
              foregroundColor: const Color(0xFF042F2E),
            ),
            onPressed: () async {
              final typedOwner = ownerCtrl.text.trim();
              final typedRepo = repoCtrl.text.trim();
              final updated = _settings.copyWith(
                githubOwner: typedOwner.isEmpty ? 'akashtyagi534-tech' : typedOwner,
                defaultRepoName: typedRepo.isEmpty ? 'pulse-craft-app' : typedRepo,
                githubToken: ghCtrl.text.trim(),
                geminiKey: gemCtrl.text.trim(),
                deepseekKey: dsCtrl.text.trim(),
                railwayToken: rwCtrl.text.trim(),
              );
              await _saveCredentialsFromUi(
                updated,
                repoNameOverride: typedRepo,
                verifyGithubIfNeeded: typedOwner.isEmpty,
              );
              if (ctx.mounted) Navigator.of(ctx).pop();
            },
            child: const Text('Save', style: TextStyle(fontWeight: FontWeight.w800)),
          ),
        ],
      ),
    );
  }

  Widget _buildTopHeader() {
    final hasAi = _settings.hasAiAccess;
    final hasGh = _settings.hasGitHubAccess;
    final statusText = _health.online
        ? 'Backend Connected'
        : (hasAi && hasGh
            ? 'Direct AI + GitHub Ready'
            : (hasAi
                ? 'Direct AI Ready'
                : (hasGh ? 'GitHub + Local Ready' : 'Manual Mode Ready')));

    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 8, 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          InkWell(
            borderRadius: BorderRadius.circular(10),
            onTap: () => setState(() => _showTargetConfigBar = !_showTargetConfigBar),
            child: const Padding(
              padding: EdgeInsets.all(4),
              child: Icon(Icons.menu_rounded, color: StudioColors.textPrimary, size: 22),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Row(
                  children: [
                    ForgePilotLogoMark(size: 18),
                    SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        'ForgePilot AI — Autonomous App Factory',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: StudioColors.textPrimary,
                          fontWeight: FontWeight.w800,
                          fontSize: 13.5,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 5),
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  children: [
                    InkWell(
                      borderRadius: BorderRadius.circular(999),
                      onTap: _refreshHealthAndConfig,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                        decoration: BoxDecoration(
                          color: StudioColors.emerald.withOpacity(0.14),
                          borderRadius: BorderRadius.circular(999),
                          border: Border.all(color: StudioColors.emerald.withOpacity(0.42)),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(
                              width: 7,
                              height: 7,
                              decoration: const BoxDecoration(
                                color: StudioColors.emerald,
                                shape: BoxShape.circle,
                              ),
                            ),
                            const SizedBox(width: 5),
                            Text(
                              statusText,
                              style: const TextStyle(
                                color: Color(0xFF6EE7B7),
                                fontSize: 10.5,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    InkWell(
                      borderRadius: BorderRadius.circular(999),
                      onTap: _openWalletSheet,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                        decoration: BoxDecoration(
                          color: StudioColors.warning.withOpacity(0.12),
                          borderRadius: BorderRadius.circular(999),
                          border: Border.all(color: StudioColors.warning.withOpacity(0.4)),
                        ),
                        child: Text(
                          _remoteConfig.sandboxFreeMode
                              ? '💰 Wallet: ₹${_wallet.balanceInr} (Sandbox Free)'
                              : '💰 Wallet: ₹${_wallet.balanceInr} (${_wallet.buildsLeft} Builds)',
                          style: const TextStyle(
                            color: StudioColors.warning,
                            fontSize: 10.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          IconButton(
            tooltip: 'Browse Installed Apps',
            visualDensity: VisualDensity.compact,
            onPressed: _runningAll || _extractingApk ? null : _openInstalledAppPickerModal,
            icon: const Icon(Icons.apps_rounded, color: StudioColors.textMuted, size: 20),
          ),
          IconButton(
            tooltip: 'Sync Latest Skills & OTA',
            visualDensity: VisualDensity.compact,
            onPressed: () => _syncOtaSkills(_effectiveBackendUrl),
            icon: const Icon(Icons.sync_rounded, color: StudioColors.emerald, size: 19),
          ),
          IconButton(
            tooltip: 'Settings & BYOK Vault',
            visualDensity: VisualDensity.compact,
            onPressed: () => _scaffoldKey.currentState?.openEndDrawer(),
            icon: const Icon(Icons.settings_rounded, color: StudioColors.cyan, size: 20),
          ),
        ],
      ),
    );
  }

  Widget _buildTelemetryStrip() {
    final modelText = _settings.geminiKey.isNotEmpty && _settings.deepseekKey.isNotEmpty
        ? 'Gemini 2.5 Flash / DeepSeek'
        : (_settings.geminiKey.isNotEmpty
            ? 'Gemini 2.5 Flash'
            : (_settings.deepseekKey.isNotEmpty
                ? 'DeepSeek V3'
                : 'Direct Manual / BYOK Ready'));
    final appsLabel = _loadingApps ? 'Scanning apps...' : '${_installedApps.length} apps';
    final ownerLabel = _ghOwnerBarCtrl.text.trim().isNotEmpty
        ? _ghOwnerBarCtrl.text.trim()
        : _settings.githubOwner;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
      decoration: BoxDecoration(
        border: Border(
          top: BorderSide(color: StudioColors.borderSlate.withOpacity(0.45)),
          bottom: BorderSide(color: StudioColors.borderSlate.withOpacity(0.45)),
        ),
      ),
      child: Text(
        '$appsLabel  •  💭 Live Thinking  •  v$_otaVersion  •  $modelText  •  @$ownerLabel',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(color: StudioColors.textMuted, fontSize: 10.5),
      ),
    );
  }

  Widget _buildApkUpdateBanner() {
    final u = _pendingApkUpdate!;
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 6),
      child: Container(
        padding: const EdgeInsets.all(11),
        decoration: BoxDecoration(
          gradient: LinearGradient(
            colors: [
              StudioColors.emerald.withOpacity(0.22),
              StudioColors.cyan.withOpacity(0.18),
            ],
          ),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: StudioColors.emerald.withOpacity(0.75)),
          boxShadow: [
            BoxShadow(
              color: StudioColors.emerald.withOpacity(0.22),
              blurRadius: 14,
            ),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.system_update_rounded, color: StudioColors.emerald, size: 20),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    '🚀 New Update Available (${u.tagName}) — Tap to Update Now',
                    style: const TextStyle(
                      color: StudioColors.textPrimary,
                      fontWeight: FontWeight.w800,
                      fontSize: 12.5,
                    ),
                  ),
                ),
                ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: StudioColors.emerald,
                    foregroundColor: const Color(0xFF042F2E),
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    visualDensity: VisualDensity.compact,
                  ),
                  onPressed: _downloadingUpdate ? null : _startInAppApkUpdate,
                  child: Text(
                    _downloadingUpdate ? '${(_updateDownloadProgress * 100).round()}%' : 'Update Now',
                    style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 11.5),
                  ),
                ),
              ],
            ),
            if (!_downloadingUpdate && u.releaseNotes.trim().isNotEmpty) ...[
              const SizedBox(height: 4),
              Text(
                u.releaseNotes.replaceAll('\n', ' ').trim(),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: StudioColors.textMuted, fontSize: 11),
              ),
            ],
            if (_downloadingUpdate) ...[
              const SizedBox(height: 8),
              ClipRRect(
                borderRadius: BorderRadius.circular(999),
                child: LinearProgressIndicator(
                  value: _updateDownloadProgress,
                  minHeight: 6,
                  color: StudioColors.emerald,
                  backgroundColor: Colors.white12,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                _updateProgressLabel,
                style: const TextStyle(color: Color(0xFF6EE7B7), fontSize: 11),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildOtaBanner() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 2),
      child: GlassCard(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        borderColor: (_remoteConfig.killSwitch ? StudioColors.danger : StudioColors.cyan).withOpacity(0.5),
        child: Row(
          children: [
            Icon(
              _remoteConfig.killSwitch ? Icons.warning_amber_rounded : Icons.campaign_rounded,
              size: 16,
              color: _remoteConfig.killSwitch ? StudioColors.danger : StudioColors.cyan,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                _remoteConfig.otaBannerText,
                style: TextStyle(
                  fontSize: 12,
                  color: _remoteConfig.killSwitch ? StudioColors.danger : StudioColors.textPrimary,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildCompactTargetConfigBar() {
    return GlassCard(
      padding: const EdgeInsets.all(8),
      borderRadius: 12,
      child: Column(
        children: [
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _targetCtrl,
                  onChanged: _autoSuggestRepoName,
                  style: const TextStyle(fontSize: 12, color: StudioColors.textPrimary),
                  decoration: InputDecoration(
                    isDense: true,
                    contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                    labelText: 'Target App / Package / URL',
                    labelStyle: const TextStyle(fontSize: 10.5, color: StudioColors.textMuted),
                    hintText: 'e.g. calendly.com or app idea...',
                    hintStyle: const TextStyle(color: StudioColors.textMuted, fontSize: 11.5),
                    prefixIcon: const Icon(Icons.travel_explore_rounded, color: StudioColors.cyan, size: 17),
                    suffixIcon: IconButton(
                      tooltip: 'Voice Target Input',
                      visualDensity: VisualDensity.compact,
                      onPressed: () => _toggleMic(forChat: false),
                      icon: Icon(
                        _listeningTarget ? Icons.mic_rounded : Icons.mic_none_rounded,
                        size: 18,
                        color: _listeningTarget ? StudioColors.danger : StudioColors.cyan,
                      ),
                    ),
                    filled: true,
                    fillColor: StudioColors.navyBg,
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(9)),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(9),
                      borderSide: const BorderSide(color: StudioColors.borderSlate),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 6),
              ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: _settings.githubToken.trim().isNotEmpty &&
                          _settings.configuredKeyCount > 0
                      ? StudioColors.emerald.withOpacity(0.18)
                      : StudioColors.bluePrimary.withOpacity(0.28),
                  foregroundColor: StudioColors.cyan,
                  side: BorderSide(
                    color: _settings.githubToken.trim().isNotEmpty
                        ? StudioColors.emerald.withOpacity(0.6)
                        : StudioColors.cyan.withOpacity(0.55),
                  ),
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(9)),
                  minimumSize: const Size(0, 38),
                ),
                onPressed: _openQuickKeysDialog,
                child: const Text(
                  '⚙ Keys & Tokens',
                  style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              Expanded(
                flex: 3,
                child: TextField(
                  controller: _ghOwnerBarCtrl,
                  onChanged: (_) => _onManualBarChanged(),
                  style: const TextStyle(
                    fontSize: 11.5,
                    fontFamily: 'monospace',
                    color: StudioColors.textPrimary,
                  ),
                  decoration: InputDecoration(
                    isDense: true,
                    contentPadding: const EdgeInsets.symmetric(horizontal: 9, vertical: 8),
                    labelText: 'GitHub Username',
                    labelStyle: const TextStyle(fontSize: 10, color: StudioColors.textMuted),
                    hintText: 'akashtyagi534-tech',
                    filled: true,
                    fillColor: StudioColors.navyBg,
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(9)),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(9),
                      borderSide: const BorderSide(color: StudioColors.borderSlate),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                flex: 4,
                child: TextField(
                  controller: _repoCtrl,
                  onChanged: (_) => _onManualBarChanged(),
                  style: const TextStyle(
                    fontSize: 11.5,
                    fontFamily: 'monospace',
                    color: StudioColors.textPrimary,
                  ),
                  decoration: InputDecoration(
                    isDense: true,
                    contentPadding: const EdgeInsets.symmetric(horizontal: 9, vertical: 8),
                    labelText: 'Target Repo Name',
                    labelStyle: const TextStyle(fontSize: 10, color: StudioColors.textMuted),
                    hintText: 'urinight-pro-apk',
                    filled: true,
                    fillColor: StudioColors.navyBg,
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(9)),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(9),
                      borderSide: const BorderSide(color: StudioColors.borderSlate),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                flex: 3,
                child: DropdownButtonFormField<String>(
                  value: _selectedPlatform,
                  isExpanded: true,
                  isDense: true,
                  dropdownColor: StudioColors.glassSurface,
                  style: const TextStyle(fontSize: 11, color: StudioColors.textPrimary),
                  decoration: InputDecoration(
                    isDense: true,
                    contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
                    labelText: 'Stack',
                    labelStyle: const TextStyle(fontSize: 10, color: StudioColors.textMuted),
                    filled: true,
                    fillColor: StudioColors.navyBg,
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(9)),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(9),
                      borderSide: const BorderSide(color: StudioColors.borderSlate),
                    ),
                  ),
                  items: const [
                    DropdownMenuItem(value: 'web_fullstack', child: Text('Web + API', overflow: TextOverflow.ellipsis)),
                    DropdownMenuItem(value: 'flutter_android', child: Text('Flutter APK', overflow: TextOverflow.ellipsis)),
                    DropdownMenuItem(value: 'saas_nextjs', child: Text('SaaS Stack', overflow: TextOverflow.ellipsis)),
                  ],
                  onChanged: (v) => setState(() => _selectedPlatform = v ?? 'web_fullstack'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildCompactInstalledAppsStrip() {
    return SizedBox(
      height: 36,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: _installedApps.length.clamp(0, 16),
        separatorBuilder: (_, __) => const SizedBox(width: 6),
        itemBuilder: (_, idx) {
          final app = _installedApps[idx];
          return InkWell(
            borderRadius: BorderRadius.circular(999),
            onTap: _runningAll || _extractingApk ? null : () => _selectInstalledAppAndRun(app),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: StudioColors.glassSurfaceAlt,
                borderRadius: BorderRadius.circular(999),
                border: Border.all(color: StudioColors.borderSlate),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _miniAppIcon(app.iconBase64),
                  const SizedBox(width: 6),
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 96),
                    child: Text(
                      app.appName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: StudioColors.textPrimary,
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _miniAppIcon(String b64) {
    if (b64.isNotEmpty) {
      try {
        final bytes = base64Decode(b64);
        return ClipRRect(
          borderRadius: BorderRadius.circular(5),
          child: Image.memory(bytes, width: 18, height: 18, fit: BoxFit.cover),
        );
      } catch (_) {}
    }
    return const Icon(Icons.android_rounded, size: 17, color: StudioColors.emerald);
  }

  Widget _buildWorkspaceTabs() {
    return Container(
      height: 34,
      decoration: BoxDecoration(
        color: StudioColors.glassSurfaceAlt,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: StudioColors.borderSlate.withOpacity(0.75)),
      ),
      child: TabBar(
        controller: _tabController,
        indicatorSize: TabBarIndicatorSize.tab,
        dividerColor: Colors.transparent,
        indicator: BoxDecoration(
          borderRadius: BorderRadius.circular(8),
          color: StudioColors.bluePrimary.withOpacity(0.28),
          border: Border.all(color: StudioColors.cyan.withOpacity(0.55)),
        ),
        labelColor: StudioColors.textPrimary,
        unselectedLabelColor: StudioColors.textMuted,
        labelStyle: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700),
        tabs: [
          const Tab(text: 'Agent Feed'),
          Tab(text: 'Files (${_files.length})'),
          const Tab(text: 'Live Preview'),
        ],
      ),
    );
  }

  Widget _buildLivePreviewTab() {
    final htmlFiles = _files.where((f) => f.path.endsWith('.html')).toList();
    return Column(
      children: [
        Row(
          children: [
            Expanded(
              child: DropdownButtonFormField<String>(
                value: htmlFiles.any((f) => f.path == _selectedPreviewPath)
                    ? _selectedPreviewPath
                    : (htmlFiles.isNotEmpty ? htmlFiles.first.path : null),
                isExpanded: true,
                isDense: true,
                dropdownColor: StudioColors.glassSurfaceAlt,
                decoration: InputDecoration(
                  isDense: true,
                  hintText: 'Generated HTML Preview',
                  filled: true,
                  fillColor: StudioColors.glassSurface,
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                ),
                items: htmlFiles
                    .map(
                      (f) => DropdownMenuItem(
                        value: f.path,
                        child: Text(f.path, style: const TextStyle(fontSize: 12, fontFamily: 'monospace')),
                      ),
                    )
                    .toList(),
                onChanged: (v) {
                  if (v != null) {
                    setState(() {
                      _selectedPreviewPath = v;
                      _previewReloadToken++;
                    });
                  }
                },
              ),
            ),
            const SizedBox(width: 8),
            IconButton.filledTonal(
              tooltip: 'Reload Live Preview',
              onPressed: () => setState(() => _previewReloadToken++),
              icon: const Icon(Icons.refresh_rounded, color: StudioColors.cyan),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Expanded(
          child: ClipRRect(
            borderRadius: BorderRadius.circular(16),
            child: Container(
              decoration: BoxDecoration(
                border: Border.all(color: Colors.white.withOpacity(0.12)),
                borderRadius: BorderRadius.circular(16),
              ),
              child: LiveHtmlPreview(
                htmlContent: _activeHtmlForPreview(),
                reloadToken: _previewReloadToken,
              ),
            ),
          ),
        ),
      ],
    );
  }

  Future<void> _handleRunUpgradeChipPressed() async {
    if (_runningAll) return;
    if (_targetCtrl.text.trim().isEmpty && _chatCtrl.text.trim().isNotEmpty) {
      _targetCtrl.text = _chatCtrl.text.trim();
      _autoSuggestRepoName(_targetCtrl.text);
      _chatCtrl.clear();
    }
    if (_targetCtrl.text.trim().isEmpty) {
      setState(() => _showTargetConfigBar = true);
      _toast('Enter a Target URL / App Idea above or pick an Installed App.');
      return;
    }
    await _runFull11StagePipeline();
  }

  Widget _buildBottomChatComposer() {
    return Container(
      margin: const EdgeInsets.fromLTRB(12, 6, 12, 6),
      padding: const EdgeInsets.fromLTRB(12, 10, 10, 8),
      decoration: BoxDecoration(
        color: StudioColors.glassSurfaceAlt,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: StudioColors.borderSlate),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            controller: _chatCtrl,
            minLines: 2,
            maxLines: 4,
            textInputAction: TextInputAction.newline,
            style: const TextStyle(fontSize: 13.5, color: StudioColors.textPrimary),
            decoration: const InputDecoration.collapsed(
              hintText: "Ask ForgePilot AI... (e.g. 'Add dark mode', 'Push to GitHub', 'Add voice control')",
              hintStyle: TextStyle(color: StudioColors.textMuted, fontSize: 12.5),
            ),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              IconButton(
                tooltip: 'Dictate message (Mic)',
                visualDensity: VisualDensity.compact,
                onPressed: () => _toggleMic(forChat: true),
                icon: Icon(
                  _listeningChat ? Icons.mic_rounded : Icons.mic_none_rounded,
                  size: 20,
                  color: _listeningChat ? StudioColors.danger : StudioColors.textMuted,
                ),
              ),
              IconButton(
                tooltip: 'Toggle Target URL / Repo Bar',
                visualDensity: VisualDensity.compact,
                onPressed: () => setState(() => _showTargetConfigBar = !_showTargetConfigBar),
                icon: Icon(
                  Icons.add_circle_outline_rounded,
                  size: 20,
                  color: _showTargetConfigBar ? StudioColors.cyan : StudioColors.textMuted,
                ),
              ),
              IconButton(
                tooltip: _autoSpeak ? 'Auto-speak replies: ON' : 'Auto-speak replies: OFF',
                visualDensity: VisualDensity.compact,
                onPressed: () {
                  setState(() => _autoSpeak = !_autoSpeak);
                  if (!_autoSpeak) {
                    VoiceReadAloudService.instance.stop();
                  } else {
                    _toast('Auto-speak enabled for ForgePilot replies (Hindi/English)');
                  }
                },
                icon: Icon(
                  _autoSpeak ? Icons.volume_up_rounded : Icons.volume_off_rounded,
                  size: 19,
                  color: _autoSpeak ? StudioColors.emerald : StudioColors.textMuted,
                ),
              ),
              const Spacer(),
              Container(
                width: 38,
                height: 36,
                decoration: BoxDecoration(
                  color: StudioColors.cyan,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: IconButton(
                  padding: EdgeInsets.zero,
                  tooltip: 'Send message to ForgePilot Agent',
                  onPressed: (_runningAll || _chatSending) ? null : () => _sendBottomChatMessage(),
                  icon: _chatSending
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2, color: Color(0xFF0F172A)),
                        )
                      : const Icon(Icons.arrow_upward_rounded, color: Color(0xFF0F172A), size: 20),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildQuickChip({
    required String label,
    required VoidCallback? onTap,
    bool busy = false,
    bool accentBlue = false,
  }) {
    return InkWell(
      borderRadius: BorderRadius.circular(9),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
        decoration: BoxDecoration(
          color: accentBlue ? StudioColors.bluePrimary.withOpacity(0.24) : StudioColors.glassSurfaceAlt,
          borderRadius: BorderRadius.circular(9),
          border: Border.all(
            color: accentBlue ? StudioColors.cyan.withOpacity(0.65) : StudioColors.borderSlate,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (busy) ...[
              const SizedBox(
                width: 12,
                height: 12,
                child: CircularProgressIndicator(strokeWidth: 2, color: StudioColors.cyan),
              ),
              const SizedBox(width: 6),
            ],
            Text(
              label,
              style: const TextStyle(
                color: StudioColors.textPrimary,
                fontSize: 11.5,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildBottomExecutiveBar() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 2, 12, 10),
      child: Wrap(
        spacing: 7,
        runSpacing: 7,
        children: [
          _buildQuickChip(
            label: _runningAll ? '⏳ RUNNING...' : '🚀 RUN',
            accentBlue: true,
            busy: _runningAll,
            onTap: _runningAll ? null : _handleRunUpgradeChipPressed,
          ),
          _buildQuickChip(
            label: '📦 Pick Installed App',
            onTap: _runningAll || _extractingApk ? null : _openInstalledAppPickerModal,
          ),
          _buildQuickChip(
            label: '📂 Pick APK File',
            busy: _extractingApk,
            onTap: _runningAll || _extractingApk ? null : _pickApkFileAndRun,
          ),
          _buildQuickChip(
            label: '📤 Push to GitHub',
            busy: _pushingGitHub,
            onTap: _pushingGitHub ? null : _pushToGitHub,
          ),
          _buildQuickChip(
            label: '👑 Admin Console',
            onTap: _openAdminPanel,
          ),
          _buildQuickChip(
            label: '📦 Export ZIP',
            busy: _exportingZip,
            onTap: _exportingZip ? null : _downloadZip,
          ),
        ],
      ),
    );
  }
}
