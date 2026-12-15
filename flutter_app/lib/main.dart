import 'dart:convert';

import 'package:archive/archive.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:speech_to_text/speech_to_text.dart';
import 'package:url_launcher/url_launcher.dart';

import 'models/studio_models.dart';
import 'services/api_client.dart';
import 'services/app_picker_service.dart';
import 'services/direct_studio_engine.dart';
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
  final _otaUpdater = OtaUpdaterService();
  final _railwayDeploy = RailwayDeployService();
  final _targetCtrl = TextEditingController();
  final _repoCtrl = TextEditingController(text: 'pulse-craft-app');
  final _chatCtrl = TextEditingController();
  final SpeechToText _speech = SpeechToText();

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
  String _otaVersion = '5.2.0';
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
    VoiceReadAloudService.instance.stop();
    _tabController.dispose();
    _targetCtrl.dispose();
    _repoCtrl.dispose();
    _chatCtrl.dispose();
    super.dispose();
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
    _loadInstalledAppsQuickStrip();
    await _refreshHealthAndConfig();
    _syncOtaSkills(_settings.backendUrl, silent: true);
    _checkForApkUpdate(silent: true);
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
    if (_settings.hasBackendUrl) {
      h = await _api.checkHealth(_settings.backendUrl);
    } else {
      h = BackendHealthStatus.offline('Direct AI Ready');
    }
    try {
      final sync = await _walletService.syncPublicConfig(
        backendUrl: _settings.backendUrl,
        otaConfigUrl: _settings.otaConfigUrl,
      );
      if (!mounted) return;
      setState(() {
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
        backendUrl: backendUrl,
        customOtaUrl: _settings.otaConfigUrl,
        vaultStorage: _vault,
        walletService: _walletService,
      );
      if (res == null || !mounted) {
        if (!silent) _toast('Could not reach OTA manifest right now.', isError: true);
        return;
      }
      setState(() {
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
        backendUrl: _settings.backendUrl,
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
        backendUrl: _settings.backendUrl,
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

  Future<void> _runFull11StagePipeline({ApkExtractedMetadata? apkMeta}) async {
    if (_remoteConfig.killSwitch) {
      _toast('App updates paused by Owner OTA Kill Switch.', isError: true);
      return;
    }
    if (_targetCtrl.text.trim().isEmpty) {
      _toast('Enter a URL, describe your app idea, or pick an installed app / APK.', isError: true);
      return;
    }

    final parsed = _parseTargetInput();
    final runTag = DateTime.now().millisecondsSinceEpoch;
    final usedApk = apkMeta ?? _extractedApkMeta;

    setState(() {
      _runningAll = true;
      _usedRealAiInCurrentProject = false;
      _agentCompletedCount = 0;
      _agentStatusLabel = 'Starting 11-stage autonomous ForgePilot pipeline...';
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
    });

    try {
      var finalProvider = 'on_device_synthesizer';
      if (_health.online && _settings.hasBackendUrl) {
        setState(() => _agentStatusLabel = 'Executing 11 stages via Railway Server...');
        final res = await _api.runFullPipeline(
          backendUrl: _settings.backendUrl,
          vault: _settings,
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
            final prov = (s['provider_used'] ?? 'railway').toString();
            final dur = (s['duration_ms'] as num?)?.toInt() ?? 0;
            finalProvider = prov;
            final stageDiffPath = numStage == 4
                ? 'web/index.html'
                : (numStage == 5 ? 'backend/main.py' : (numStage == 8 ? 'replica/fixes.md' : ''));
            _appendOrUpdateFeedItem(
              AgentFeedItem(
                id: 'stage_${runTag}_$numStage',
                kind: AgentFeedKind.toolStep,
                title: '✅ Stage $numStage/11 ${_shortStageName(title)}',
                subtitle: summary,
                markdown: md,
                provider: prov,
                status: 'done',
                durationMs: dur,
                diffFilePath: stageDiffPath,
              ),
            );
          }
          _agentCompletedCount = 11;
          _previewReloadToken++;
        });
      } else {
        final directRes = await _directEngine.runAllStagesDirect(
          skills: _skills,
          vault: _settings,
          targetUrl: parsed.targetUrl,
          appIdea: parsed.appIdea,
          repoName: _repoCtrl.text.trim(),
          platform: _selectedPlatform,
          apkMeta: usedApk,
          onStageComplete: (stageNum, spec, result, files, audits) {
            if (!mounted) return;
            finalProvider = result.providerUsed;
            final warn = (audits['sweep'] is Map && (audits['sweep'] as Map)['clean'] == false);
            final stageDiffPath = stageNum == 4
                ? 'web/index.html'
                : (stageNum == 5 ? 'backend/main.py' : (stageNum == 8 ? 'replica/fixes.md' : ''));
            setState(() {
              _files = files;
              _agentCompletedCount = stageNum;
              _agentStatusLabel = '${spec.title} complete via ${result.providerUsed}';
              _syncSelectedPaths();
              _appendOrUpdateFeedItem(
                AgentFeedItem(
                  id: 'stage_${runTag}_$stageNum',
                  kind: warn ? AgentFeedKind.warning : AgentFeedKind.toolStep,
                  title: '${warn ? "⚠️" : "✅"} Stage $stageNum/11 ${spec.shortLabel} — ${files.length} files',
                  subtitle: result.summary,
                  markdown: result.markdownOutput,
                  provider: result.providerUsed,
                  status: warn ? 'warning' : 'done',
                  durationMs: result.durationMs,
                  diffFilePath: stageDiffPath,
                ),
              );
              if (stageNum == 4 || stageNum == 10 || stageNum == 11) {
                _previewReloadToken++;
              }
            });
          },
        );
        if (mounted) {
          setState(() {
            _files = directRes.files;
            _previewReloadToken++;
          });
        }
      }

      // Smart Wallet Guard: track whether a real AI provider ran, but deduct ₹0 during build/preview!
      final usedRealAi = finalProvider != 'on_device_synthesizer' && finalProvider != 'local_pro_engine';
      _usedRealAiInCurrentProject = usedRealAi;

      final fixesFile = _files.where((f) => f.path == 'replica/fixes.md').toList();
      final beforeAfterMd = fixesFile.isNotEmpty
          ? fixesFile.first.content
          : '# ⚡ Before vs After: Why Your Upgraded App Is Better\n\n'
              '- **Cleaner Dark Glassmorphism UI** (WCAG AA contrast)\n'
              '- **Offline-First Local Cache** (zero spinner lag)\n'
              '- **Smart 1-Tap Automation** & 1-click export\n'
              '- **Privacy-Minimal & Zero Ads/Bloat**\n'
              '- **Flat / Free Core Workflow** (removed paywall friction)';

      final fileListMd = _files.take(12).map((f) => '- `${f.path}`').join('\n');
      final extraFilesNote = _files.length > 12 ? '\n- ...and ${_files.length - 12} more files' : '';
      final missingAi = _settings.configuredKeyCount == 0 || !usedRealAi;
      final missingGh = _settings.githubToken.trim().isEmpty;

      final setupLines = <String>[
        if (missingAi)
          '- ⚠️ **AI Key Missing / Offline Fallback Used:** Ran via `$finalProvider` template synthesizer. Add a free **Gemini** or **DeepSeek** key in Vault for custom LLM code generation.',
        if (missingGh)
          '- ⚠️ **GitHub Token Missing:** Add a GitHub Personal Access Token (`repo`, `workflow`) to enable 1-tap repo push & automatic APK build.',
      ];
      if (setupLines.isEmpty) {
        setupLines.add('- ✅ **All Keys Ready:** Real AI (`$finalProvider`) + GitHub Token configured. Ready to push & compile APK.');
      }

      final reportMd = StringBuffer()
        ..writeln('### 📋 Execution Changelog — `${_repoCtrl.text.trim()}`')
        ..writeln('- **Engine Used:** `$finalProvider` (Stages `1/11` → `11/11`)')
        ..writeln('- **Wallet Deducted:** `₹0` (Smart Guard: Templates & builds stay ₹0; Sandbox Mode keeps pushes free too)')
        ..writeln('')
        ..writeln('**Files Created (${_files.length}):**')
        ..writeln('$fileListMd$extraFilesNote')
        ..writeln('')
        ..writeln('**Setup & Keys Audit:**')
        ..writeln(setupLines.join('\n'))
        ..writeln('')
        ..writeln('Open **Live Preview**, inspect **Files**, or tap **📤 Push Full Project to My GitHub** below.');

      final replyId = 'reply_$runTag';
      if (!mounted) return;
      setState(() {
        _appendOrUpdateFeedItem(
          AgentFeedItem(
            id: 'compare_$runTag',
            kind: AgentFeedKind.assistant,
            title: '⚡ Before vs After: Why Your Upgraded App Is Better',
            provider: 'entrepreneur_diff',
            markdown: beforeAfterMd,
            expanded: true,
            actionType: 'before_after',
            diffFilePath: fixesFile.isNotEmpty ? 'replica/fixes.md' : '',
          ),
        );
        _appendOrUpdateFeedItem(
          AgentFeedItem(
            id: replyId,
            kind: AgentFeedKind.assistant,
            title: 'ForgePilot Build Report (${_files.length} files)',
            provider: finalProvider,
            markdown: reportMd.toString(),
            expanded: true,
            actionType: (missingAi || missingGh) ? 'open_settings' : 'none',
          ),
        );
        if (missingAi || missingGh) {
          _appendOrUpdateFeedItem(
            AgentFeedItem(
              id: 'cred_wizard_$runTag',
              kind: AgentFeedKind.assistant,
              title: 'Quick Credentials Setup',
              actionType: 'credential_wizard',
              expanded: true,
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
              id: 'err_$runTag',
              kind: AgentFeedKind.warning,
              title: '⚠️ Build Interrupted',
              subtitle: e.toString(),
              status: 'warning',
            ),
          );
        });
      }
      _toast('Pipeline error: $e', isError: true);
    } finally {
      if (mounted) setState(() => _runningAll = false);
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

    // If no project exists yet, treat bottom message as a brand-new 11-stage app build prompt!
    if (_files.isEmpty) {
      _targetCtrl.text = msg;
      _autoSuggestRepoName(msg);
      await _runFull11StagePipeline();
      return;
    }

    final turnId = DateTime.now().millisecondsSinceEpoch;
    final beforeFilesMap = <String, String>{for (final f in _files) f.path: f.content};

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

      if (_health.online && _settings.hasBackendUrl) {
        final res = await _api.sendAgentChat(
          backendUrl: _settings.backendUrl,
          message: msg,
          vault: _settings,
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
          vault: _settings,
          currentFiles: _files,
        );
        reply = res.reply;
        actions = res.toolActions;
        provider = res.providerUsed;
        durationMs = res.durationMs;
        _files = res.updatedFiles;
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

      final missingAi = provider == 'on_device_synthesizer' ||
          provider == 'local_pro_engine' ||
          _settings.configuredKeyCount == 0;
      if (provider != 'on_device_synthesizer' && provider != 'local_pro_engine') {
        _usedRealAiInCurrentProject = true;
      }

      final detailedReply = StringBuffer()
        ..writeln(reply)
        ..writeln('')
        ..writeln('**Changes Applied (${actions.length}):**')
        ..writeln(actions.isEmpty ? '- No files modified' : actions.map((a) => '- `$a`').join('\n'));
      if (missingAi) {
        detailedReply
          ..writeln('')
          ..writeln(
              '> ⚠️ Running in template fallback (`$provider`). Add a **Gemini** or **DeepSeek** key in Vault for full AI code edits.');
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
            actionType: missingAi ? 'open_settings' : 'none',
            diffFilePath: primaryDiffPath,
          ),
        );
      });
      if (_autoSpeak) {
        VoiceReadAloudService.instance.speak(replyId, detailedReply.toString());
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
    if (_projectId != null && _health.online && _settings.hasBackendUrl) {
      try {
        await _api.saveFiles(
          backendUrl: _settings.backendUrl,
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

  Future<void> _pushToGitHub() async {
    if (_files.isEmpty) {
      _toast('Build an app first so there are project files to push.', isError: true);
      return;
    }
    if (_settings.githubToken.trim().isEmpty) {
      _toast('Add your GitHub Personal Access Token in Settings (⚙️) first.', isError: true);
      _scaffoldKey.currentState?.openEndDrawer();
      return;
    }
    if (!_remoteConfig.sandboxFreeMode && _usedRealAiInCurrentProject && !_wallet.canBuild) {
      _toast(
        'Insufficient balance for Real-AI GitHub Push (₹${_remoteConfig.buildPriceInr} required). Top up wallet!',
        isError: true,
      );
      _openWalletSheet();
      return;
    }

    setState(() => _pushingGitHub = true);
    try {
      final repoName = _repoCtrl.text.trim().isEmpty ? 'forgepilot-app' : _repoCtrl.text.trim();
      Map<String, dynamic> res;
      if (_health.online && _settings.hasBackendUrl) {
        res = await _api.pushProjectToGitHub(
          backendUrl: _settings.backendUrl,
          githubToken: _settings.githubToken,
          githubOwner: _settings.githubOwner,
          repoName: repoName,
          privateRepo: _settings.privateRepo,
          projectId: _projectId,
          files: _files,
        );
      } else {
        res = await _directEngine.pushProjectDirectToGitHub(
          token: _settings.githubToken,
          owner: _settings.githubOwner,
          repoName: repoName,
          privateRepo: _settings.privateRepo,
          files: _files,
        );
      }

      // Smart Wallet Guard: Charge ONLY after successful Real-AI GitHub Push (and ₹0 in Sandbox Free Mode / Template builds)
      final prevBalance = _wallet.balanceInr;
      final updatedWallet = await _walletService.chargeForBuild(
        backendUrl: _settings.backendUrl,
        usedRealAi: _usedRealAiInCurrentProject,
      );
      final deductedInr = (prevBalance - updatedWallet.balanceInr).clamp(0, prevBalance);

      final owner = (res['owner'] ?? _settings.githubOwner).toString();
      final repo = (res['repo'] ?? repoName).toString();
      final repoUrl = (res['repo_url'] ?? 'https://github.com/$owner/$repo').toString();
      final actionsUrl = (res['actions_url'] ?? '$repoUrl/actions').toString();
      final releasesUrl = (res['releases_url'] ?? '$repoUrl/releases').toString();
      final sha = (res['commit_sha'] ?? '').toString();
      final injected = ((res['injected_files'] as List?) ?? const []).join(', ');

      final pushReportMd = StringBuffer()
        ..writeln('### 🚀 Pushed to GitHub (`$owner/$repo`)')
        ..writeln('- **Repository:** $repoUrl')
        ..writeln('- **Commit SHA:** `${sha.length > 8 ? sha.substring(0, 8) : sha}`')
        ..writeln('- **Files Pushed:** `${res['files_pushed'] ?? _files.length}`')
        ..writeln(injected.isNotEmpty
            ? '- **Auto-Injected CI:** `$injected`'
            : '- **CI Workflow:** Already included')
        ..writeln(
            '- **Wallet Charge:** `₹$deductedInr` (${_remoteConfig.sandboxFreeMode ? "Free Sandbox Mode ON" : (_usedRealAiInCurrentProject ? "AI GitHub Push" : "Template Build Free")})');

      final pushCardId = 'gh_push_${DateTime.now().millisecondsSinceEpoch}';
      if (!mounted) return;
      setState(() {
        _wallet = updatedWallet;
        _tabController.animateTo(0);
        _appendOrUpdateFeedItem(
          AgentFeedItem(
            id: pushCardId,
            kind: AgentFeedKind.assistant,
            title: 'GitHub Push & APK Build Tracker',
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
            },
          ),
        );
      });
      if (_autoSpeak) {
        VoiceReadAloudService.instance.speak(pushCardId, pushReportMd.toString());
      }
      _showGitHubSuccessDialog(res, releasesUrl: releasesUrl);
    } catch (e) {
      _toast('GitHub push failed: $e', isError: true);
    } finally {
      if (mounted) setState(() => _pushingGitHub = false);
    }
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
      if (_health.online && _settings.hasBackendUrl) {
        try {
          bytes = await _api.exportZipBytes(
            backendUrl: _settings.backendUrl,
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
        onOpenAdminPanel: _openAdminPanel,
        onSave: (updated) async {
          await _vault.saveSettings(updated);
          if (!mounted) return;
          setState(() => _settings = updated);
          await _refreshHealthAndConfig();
          _toast('Vault saved');
        },
      ),
      body: Container(
        decoration: const BoxDecoration(
          gradient: RadialGradient(
            center: Alignment(0.8, -0.9),
            radius: 1.3,
            colors: [Color(0xFF12243F), StudioColors.navyBg],
          ),
        ),
        child: SafeArea(
          child: Column(
            children: [
              _buildTopHeader(),
              if (_pendingApkUpdate != null) _buildApkUpdateBanner(),
              _buildWalletAndAdminStrip(),
              if (_remoteConfig.otaBannerText.trim().isNotEmpty) _buildOtaBanner(),
              Expanded(
                child: NestedScrollView(
                  headerSliverBuilder: (context, innerBoxIsScrolled) => [
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        child: Column(
                          children: [
                            _buildCommandCard(),
                            const SizedBox(height: 8),
                            _buildWorkspaceTabs(),
                            const SizedBox(height: 8),
                          ],
                        ),
                      ),
                    ),
                  ],
                  body: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    child: TabBarView(
                      controller: _tabController,
                      children: [
                        AgentFeedWorkspace(
                          feedItems: _agentFeed,
                          vaultSettings: _settings,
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
              ),
              _buildBottomChatComposer(),
              _buildBottomExecutiveBar(),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildTopHeader() {
    final statusText = _health.online
        ? '🟢 Railway Connected'
        : (_settings.configuredKeyCount > 0 ? '🟢 Direct AI Ready' : '🟢 Direct Studio');
    const statusColor = StudioColors.emerald;

    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 6),
      child: Row(
        children: [
          const GlowingProBadge(),
          const Spacer(),
          InkWell(
            borderRadius: BorderRadius.circular(999),
            onTap: _refreshHealthAndConfig,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color: StudioColors.glassSurface,
                borderRadius: BorderRadius.circular(999),
                border: Border.all(color: statusColor.withOpacity(0.45)),
              ),
              child: Text(
                statusText,
                style: const TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  color: statusColor,
                ),
              ),
            ),
          ),
          const SizedBox(width: 4),
          IconButton(
            tooltip: '🔄 Sync Latest Skills & OTA',
            style: IconButton.styleFrom(
              backgroundColor: StudioColors.glassSurface,
              side: BorderSide(color: Colors.white.withOpacity(0.12)),
            ),
            onPressed: () => _syncOtaSkills(_settings.backendUrl),
            icon: const Icon(Icons.sync_rounded, color: StudioColors.emerald, size: 19),
          ),
          const SizedBox(width: 4),
          IconButton(
            tooltip: 'Settings & BYOK Vault',
            style: IconButton.styleFrom(
              backgroundColor: StudioColors.glassSurface,
              side: BorderSide(color: Colors.white.withOpacity(0.12)),
            ),
            onPressed: () => _scaffoldKey.currentState?.openEndDrawer(),
            icon: const Icon(Icons.settings_rounded, color: StudioColors.cyan, size: 20),
          ),
        ],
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

  Widget _buildWalletAndAdminStrip() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 6),
      child: Row(
        children: [
          Expanded(
            child: InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap: _openWalletSheet,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                decoration: BoxDecoration(
                  color: StudioColors.emerald.withOpacity(0.12),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: StudioColors.emerald.withOpacity(0.40)),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        _remoteConfig.sandboxFreeMode
                            ? '🆓 Sandbox Free ON • Wallet: ₹${_wallet.balanceInr}'
                            : '💰 Wallet: ₹${_wallet.balanceInr} (${_wallet.buildsLeft} Builds Left)',
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Color(0xFF6EE7B7),
                          fontWeight: FontWeight.w700,
                          fontSize: 12,
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    const Text(
                      '+ Add',
                      style: TextStyle(
                        color: StudioColors.cyan,
                        fontWeight: FontWeight.w800,
                        fontSize: 11.5,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(width: 8),
          InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: _openAdminPanel,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
              decoration: BoxDecoration(
                color: StudioColors.warning.withOpacity(0.12),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: StudioColors.warning.withOpacity(0.45)),
              ),
              child: const Text(
                '👑 Admin',
                style: TextStyle(
                  color: StudioColors.warning,
                  fontWeight: FontWeight.w800,
                  fontSize: 12,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildOtaBanner() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 6),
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

  Widget _buildCommandCard() {
    return GlassCard(
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _targetCtrl,
                  onChanged: _autoSuggestRepoName,
                  style: const TextStyle(fontSize: 13.5, color: StudioColors.textPrimary),
                  decoration: InputDecoration(
                    isDense: true,
                    hintText: 'Target URL, App Idea, or tap an App below...',
                    hintStyle: const TextStyle(color: StudioColors.textMuted, fontSize: 12.5),
                    prefixIcon: const Icon(Icons.travel_explore_rounded, color: StudioColors.cyan, size: 19),
                    filled: true,
                    fillColor: const Color(0xFF090E1C),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: BorderSide(color: Colors.white.withOpacity(0.1)),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: BorderSide(color: Colors.white.withOpacity(0.1)),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Tooltip(
                message: 'Voice-to-App Prompt',
                child: InkWell(
                  onTap: () => _toggleMic(forChat: false),
                  borderRadius: BorderRadius.circular(12),
                  child: Container(
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(
                      color: _listeningTarget
                          ? StudioColors.danger.withOpacity(0.22)
                          : StudioColors.cyan.withOpacity(0.14),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: _listeningTarget ? StudioColors.danger : StudioColors.cyan.withOpacity(0.45),
                      ),
                    ),
                    child: Icon(
                      _listeningTarget ? Icons.mic_rounded : Icons.mic_none_rounded,
                      color: _listeningTarget ? StudioColors.danger : StudioColors.cyan,
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                flex: 3,
                child: TextField(
                  controller: _repoCtrl,
                  style: const TextStyle(
                    fontSize: 12.5,
                    fontFamily: 'monospace',
                    color: StudioColors.textPrimary,
                  ),
                  decoration: InputDecoration(
                    isDense: true,
                    labelText: 'Repo Name',
                    labelStyle: const TextStyle(fontSize: 11, color: StudioColors.textMuted),
                    filled: true,
                    fillColor: const Color(0xFF090E1C),
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                      borderSide: BorderSide(color: Colors.white.withOpacity(0.1)),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                flex: 2,
                child: DropdownButtonFormField<String>(
                  value: _selectedPlatform,
                  isExpanded: true,
                  isDense: true,
                  dropdownColor: StudioColors.glassSurfaceAlt,
                  style: const TextStyle(fontSize: 12, color: StudioColors.textPrimary),
                  decoration: InputDecoration(
                    isDense: true,
                    labelText: 'Stack',
                    labelStyle: const TextStyle(fontSize: 11, color: StudioColors.textMuted),
                    filled: true,
                    fillColor: const Color(0xFF090E1C),
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                      borderSide: BorderSide(color: Colors.white.withOpacity(0.1)),
                    ),
                  ),
                  items: const [
                    DropdownMenuItem(value: 'web_fullstack', child: Text('Web + API')),
                    DropdownMenuItem(value: 'flutter_android', child: Text('Flutter APK')),
                    DropdownMenuItem(value: 'saas_nextjs', child: Text('SaaS Stack')),
                  ],
                  onChanged: (v) => setState(() => _selectedPlatform = v ?? 'web_fullstack'),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          // Inline horizontal "Your Installed Apps" quick-strip + Pick APK
          Row(
            children: [
              const Expanded(
                child: Text(
                  '📱 Your Installed Apps',
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: StudioColors.cyan,
                    fontWeight: FontWeight.w700,
                    fontSize: 12,
                  ),
                ),
              ),
              InkWell(
                borderRadius: BorderRadius.circular(8),
                onTap: _runningAll || _extractingApk ? null : _pickApkFileAndRun,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(
                    color: StudioColors.cyan.withOpacity(0.14),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: StudioColors.cyan.withOpacity(0.4)),
                  ),
                  child: const Text(
                    '📂 Pick APK',
                    style: TextStyle(color: StudioColors.cyan, fontSize: 11, fontWeight: FontWeight.w700),
                  ),
                ),
              ),
              const SizedBox(width: 6),
              InkWell(
                borderRadius: BorderRadius.circular(8),
                onTap: _runningAll || _extractingApk ? null : _openInstalledAppPickerModal,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(
                    color: StudioColors.emerald.withOpacity(0.14),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: StudioColors.emerald.withOpacity(0.4)),
                  ),
                  child: Text(
                    '📦 All (${_installedApps.length})',
                    style: const TextStyle(
                      color: Color(0xFF6EE7B7),
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 7),
          SizedBox(
            height: 62,
            child: _loadingApps
                ? const Center(
                    child: SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2, color: StudioColors.cyan),
                    ),
                  )
                : _installedApps.isEmpty
                    ? ListView(
                        scrollDirection: Axis.horizontal,
                        children: [
                          _quickStripActionTile(
                            icon: Icons.apps_rounded,
                            label: 'Browse Installed Apps',
                            onTap: _openInstalledAppPickerModal,
                          ),
                          const SizedBox(width: 8),
                          _quickStripActionTile(
                            icon: Icons.folder_open_rounded,
                            label: 'Pick .APK File',
                            onTap: _pickApkFileAndRun,
                          ),
                        ],
                      )
                    : ListView.separated(
                        scrollDirection: Axis.horizontal,
                        itemCount: _installedApps.length.clamp(0, 18),
                        separatorBuilder: (_, __) => const SizedBox(width: 8),
                        itemBuilder: (_, idx) {
                          final app = _installedApps[idx];
                          return InkWell(
                            borderRadius: BorderRadius.circular(12),
                            onTap: _runningAll || _extractingApk
                                ? null
                                : () => _selectInstalledAppAndRun(app),
                            child: Container(
                              width: 68,
                              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 5),
                              decoration: BoxDecoration(
                                color: const Color(0xFF090E1C),
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(color: Colors.white.withOpacity(0.10)),
                              ),
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  _miniAppIcon(app.iconBase64),
                                  const SizedBox(height: 4),
                                  Text(
                                    app.appName,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    textAlign: TextAlign.center,
                                    style: const TextStyle(
                                      color: StudioColors.textPrimary,
                                      fontSize: 10,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
          ),
          if (_extractingApk) ...[
            const SizedBox(height: 6),
            const LinearProgressIndicator(color: StudioColors.emerald, backgroundColor: Colors.white10),
          ],
          const SizedBox(height: 10),
          SizedBox(
            width: double.infinity,
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  colors: [StudioColors.emerald, StudioColors.cyan],
                ),
                borderRadius: BorderRadius.circular(12),
                boxShadow: [
                  BoxShadow(
                    color: StudioColors.emerald.withOpacity(0.35),
                    blurRadius: 16,
                    offset: const Offset(0, 4),
                  ),
                ],
              ),
              child: ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.transparent,
                  shadowColor: Colors.transparent,
                  foregroundColor: const Color(0xFF042F2E),
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 13),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                ),
                onPressed: _runningAll ? null : () => _runFull11StagePipeline(),
                child: Text(
                  _runningAll
                      ? 'AUTONOMOUS AGENT RUNNING ($_agentCompletedCount/11)...'
                      : '🚀 BUILD & UPGRADE APP (ALL 11 STAGES)',
                  textAlign: TextAlign.center,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 12.5),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _quickStripActionTile({
    required IconData icon,
    required String label,
    required VoidCallback onTap,
  }) {
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12),
        decoration: BoxDecoration(
          color: const Color(0xFF090E1C),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: Colors.white.withOpacity(0.10)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 18, color: StudioColors.emerald),
            const SizedBox(width: 7),
            Text(
              label,
              style: const TextStyle(
                color: StudioColors.textPrimary,
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _miniAppIcon(String b64) {
    if (b64.isNotEmpty) {
      try {
        final bytes = base64Decode(b64);
        return ClipRRect(
          borderRadius: BorderRadius.circular(8),
          child: Image.memory(bytes, width: 28, height: 28, fit: BoxFit.cover),
        );
      } catch (_) {}
    }
    return const Icon(Icons.android_rounded, size: 26, color: StudioColors.emerald);
  }

  Widget _buildWorkspaceTabs() {
    return Container(
      height: 40,
      decoration: BoxDecoration(
        color: StudioColors.glassSurface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.white.withOpacity(0.08)),
      ),
      child: TabBar(
        controller: _tabController,
        indicatorSize: TabBarIndicatorSize.tab,
        dividerColor: Colors.transparent,
        indicator: BoxDecoration(
          borderRadius: BorderRadius.circular(10),
          gradient: LinearGradient(
            colors: [
              StudioColors.emerald.withOpacity(0.26),
              StudioColors.cyan.withOpacity(0.22),
            ],
          ),
          border: Border.all(color: StudioColors.emerald.withOpacity(0.45)),
        ),
        labelColor: StudioColors.textPrimary,
        unselectedLabelColor: StudioColors.textMuted,
        labelStyle: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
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

  Widget _buildBottomChatComposer() {
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 6),
      decoration: BoxDecoration(
        color: StudioColors.navyBg.withOpacity(0.95),
        border: Border(top: BorderSide(color: Colors.white.withOpacity(0.08))),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Expanded(
            child: TextField(
              controller: _chatCtrl,
              minLines: 1,
              maxLines: 4,
              textInputAction: TextInputAction.newline,
              style: const TextStyle(fontSize: 13, color: StudioColors.textPrimary),
              decoration: InputDecoration(
                isDense: true,
                hintText: 'Message ForgePilot Agent... (edits, new features, or voice)',
                hintStyle: const TextStyle(color: StudioColors.textMuted, fontSize: 12),
                filled: true,
                fillColor: StudioColors.glassSurface,
                contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: BorderSide(color: Colors.white.withOpacity(0.12)),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: BorderSide(color: Colors.white.withOpacity(0.12)),
                ),
              ),
            ),
          ),
          const SizedBox(width: 4),
          IconButton(
            tooltip: _autoSpeak ? 'Auto-speak replies: ON' : 'Auto-speak replies: OFF',
            style: IconButton.styleFrom(
              backgroundColor: _autoSpeak
                  ? StudioColors.emerald.withOpacity(0.20)
                  : StudioColors.glassSurface,
              side: BorderSide(
                color: _autoSpeak ? StudioColors.emerald : Colors.white.withOpacity(0.12),
              ),
            ),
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
              size: 18,
              color: _autoSpeak ? StudioColors.emerald : StudioColors.textMuted,
            ),
          ),
          const SizedBox(width: 4),
          IconButton(
            tooltip: 'Dictate message (Mic)',
            style: IconButton.styleFrom(
              backgroundColor: _listeningChat
                  ? StudioColors.danger.withOpacity(0.22)
                  : StudioColors.glassSurface,
              side: BorderSide(
                color: _listeningChat ? StudioColors.danger : Colors.white.withOpacity(0.12),
              ),
            ),
            onPressed: () => _toggleMic(forChat: true),
            icon: Icon(
              _listeningChat ? Icons.mic_rounded : Icons.mic_none_rounded,
              size: 19,
              color: _listeningChat ? StudioColors.danger : StudioColors.cyan,
            ),
          ),
          const SizedBox(width: 4),
          Container(
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                colors: [StudioColors.emerald, StudioColors.cyan],
              ),
              borderRadius: BorderRadius.circular(12),
            ),
            child: IconButton(
              tooltip: 'Send message to ForgePilot Agent',
              onPressed: (_runningAll || _chatSending) ? null : () => _sendBottomChatMessage(),
              icon: _chatSending
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2, color: Color(0xFF042F2E)),
                    )
                  : const Icon(Icons.arrow_upward_rounded, color: Color(0xFF042F2E), size: 20),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBottomExecutiveBar() {
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 6, 12, 10),
      decoration: BoxDecoration(
        color: StudioColors.glassSurface.withOpacity(0.95),
      ),
      child: Row(
        children: [
          Expanded(
            flex: 3,
            child: ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: StudioColors.emerald,
                foregroundColor: const Color(0xFF042F2E),
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 11),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              ),
              onPressed: _pushingGitHub ? null : _pushToGitHub,
              child: _pushingGitHub
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2, color: Color(0xFF042F2E)),
                    )
                  : const Text(
                      '📤 Push Full Project to My GitHub',
                      textAlign: TextAlign.center,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontWeight: FontWeight.w800, fontSize: 12),
                    ),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            flex: 2,
            child: OutlinedButton(
              style: OutlinedButton.styleFrom(
                foregroundColor: StudioColors.cyan,
                side: BorderSide(color: StudioColors.cyan.withOpacity(0.55)),
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 11),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              ),
              onPressed: _exportingZip ? null : _downloadZip,
              child: _exportingZip
                  ? const SizedBox(
                      width: 15,
                      height: 15,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Text(
                      '📦 Download Project ZIP',
                      textAlign: TextAlign.center,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontWeight: FontWeight.w700, fontSize: 12),
                    ),
            ),
          ),
        ],
      ),
    );
  }
}
