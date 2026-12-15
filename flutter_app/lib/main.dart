import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter/material.dart';
import 'package:speech_to_text/speech_to_text.dart';
import 'package:url_launcher/url_launcher.dart';

import 'models/studio_models.dart';
import 'services/api_client.dart';
import 'services/app_picker_service.dart';
import 'services/direct_studio_engine.dart';
import 'services/vault_storage.dart';
import 'services/wallet_service.dart';
import 'widgets/admin_panel_sheet.dart';
import 'widgets/code_viewer.dart';
import 'widgets/glass_widgets.dart';
import 'widgets/installed_app_picker.dart';
import 'widgets/settings_drawer.dart';
import 'widgets/wallet_sheet.dart';
import 'widgets/web_preview.dart';
import 'widgets/zip_exporter.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const ReplicaStudioProApp());
}

class ReplicaStudioProApp extends StatelessWidget {
  const ReplicaStudioProApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'Replica Studio AI Pro',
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
  final _targetCtrl = TextEditingController();
  final _repoCtrl = TextEditingController(text: 'pulse-craft-app');
  final SpeechToText _speech = SpeechToText();

  late TabController _tabController;
  StudioVaultSettings _settings = StudioVaultSettings.defaults();
  BackendHealthStatus _health = BackendHealthStatus.offline('Standalone BYOK');
  RemotePublicConfig _remoteConfig = RemotePublicConfig.defaults();
  WalletState _wallet = const WalletState(
    userId: 'default_device',
    balanceInr: 0,
    freeTrialsLeft: 1,
    totalBuilds: 0,
    buildPriceInr: 10,
    redeemedCodes: [],
    utrRequests: [],
    ledger: [],
  );

  List<SkillStageSpec> _skills = kDefault11Stages;
  String _otaVersion = '3.0.0';

  String? _projectId;
  String _selectedPlatform = 'web_fullstack';
  int _activeStageNum = 1;
  int _runningStageNum = 0;
  bool _runningAll = false;
  int _agentCompletedCount = 0;
  String _agentStatusLabel = '';
  bool _runningRecon = false;
  bool _pushingGitHub = false;
  bool _exportingZip = false;
  bool _listening = false;
  int _previewReloadToken = 0;

  ApkExtractedMetadata? _extractedApkMeta;
  Map<String, dynamic> _directReconContext = {};
  final Map<int, StageExecutionResult> _stageResults = {};
  List<GeneratedFileItem> _files = [];
  String? _selectedFilePath;
  String _selectedPreviewPath = 'web/index.html';
  Map<String, dynamic> _latestAudits = {};

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 3, vsync: this);
    _bootstrap();
  }

  @override
  void dispose() {
    _tabController.dispose();
    _targetCtrl.dispose();
    _repoCtrl.dispose();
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
      // Ignore vault/storage startup issues in headless widget tests.
    }
    await _refreshHealthAndConfig();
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

  Future<void> _syncOtaSkills(String backendUrl) async {
    try {
      final res = await _api.fetchOtaManifest(backendUrl);
      await _vault.saveOtaSkills(res.skills, res.version);
      if (!mounted) return;
      setState(() {
        _skills = res.skills;
        _otaVersion = res.version;
      });
      _toast('Synced ${res.skills.length} OTA skill workflows (v${res.version})');
    } catch (e) {
      _toast('OTA sync failed: $e', isError: true);
    }
  }

  Future<void> _toggleVoicePrompt() async {
    if (_listening) {
      await _speech.stop();
      setState(() => _listening = false);
      return;
    }
    try {
      final available = await _speech.initialize(
        onStatus: (status) {
          if (status == 'done' || status == 'notListening') {
            if (mounted) setState(() => _listening = false);
          }
        },
        onError: (_) {
          if (mounted) setState(() => _listening = false);
        },
      );
      if (!available) {
        _toast('Microphone speech recognition unavailable on this device.', isError: true);
        return;
      }
      setState(() => _listening = true);
      await _speech.listen(
        onResult: (result) {
          setState(() {
            _targetCtrl.text = result.recognizedWords;
            if (result.finalResult) {
              _listening = false;
              _autoSuggestRepoName(result.recognizedWords);
            }
          });
        },
      );
    } catch (e) {
      setState(() => _listening = false);
      _toast('Voice capture error: $e', isError: true);
    }
  }

  Future<void> _openInstalledAppPicker() async {
    final meta = await showModalBottomSheet<ApkExtractedMetadata>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => InstalledAppPickerSheet(pickerService: _appPickerService),
    );
    if (meta == null || !mounted) return;

    final slug = meta.appName
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9]+'), '-')
        .replaceAll(RegExp(r'^-+|-+$'), '');
    setState(() {
      _extractedApkMeta = meta;
      _selectedPlatform = 'flutter_android';
      _targetCtrl.text = meta.reconSummary;
      _repoCtrl.text = slug.isEmpty ? 'clean-app-rebuild' : '$slug-pro';
    });

    _toast('Extracted ${meta.appName} (${meta.activities.length} activities, ${meta.endpoints.length} endpoints). Starting 11-stage agent...');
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

  Future<void> _runReconOnly() async {
    if (_targetCtrl.text.trim().isEmpty) {
      _toast('Enter a target URL, app idea, or pick an installed app first.', isError: true);
      return;
    }
    final parsed = _parseTargetInput();
    setState(() => _runningRecon = true);
    try {
      if (_health.online && _settings.hasBackendUrl) {
        final res = await _api.runRecon(
          backendUrl: _settings.backendUrl,
          targetUrl: parsed.targetUrl,
          appIdea: parsed.appIdea,
          repoName: _repoCtrl.text.trim(),
          platform: _selectedPlatform,
          projectId: _projectId,
        );
        _applyProjectPayload(res['project'] as Map<String, dynamic>?);
        _toast('Backend Target Recon captured!');
      } else {
        final ctx = await _directEngine.extractTargetContext(
          targetUrl: parsed.targetUrl,
          appIdea: parsed.appIdea,
          apkMeta: _extractedApkMeta,
        );
        if (!mounted) return;
        setState(() => _directReconContext = ctx);
        _toast('Direct Phone Recon captured for ${ctx['target_name']}!');
      }
    } catch (e) {
      _toast('Recon error: $e', isError: true);
    } finally {
      if (mounted) setState(() => _runningRecon = false);
    }
  }

  Future<void> _runSingleStage(int stageNum) async {
    if (_targetCtrl.text.trim().isEmpty && _projectId == null) {
      _toast('Enter a target URL, app idea, or pick an installed app first.', isError: true);
      return;
    }
    final parsed = _parseTargetInput();
    setState(() {
      _activeStageNum = stageNum;
      _runningStageNum = stageNum;
    });
    try {
      if (_health.online && _settings.hasBackendUrl) {
        final res = await _api.runStage(
          backendUrl: _settings.backendUrl,
          stageNumber: stageNum,
          vault: _settings,
          projectId: _projectId,
          targetUrl: parsed.targetUrl,
          appIdea: parsed.appIdea,
          repoName: _repoCtrl.text.trim(),
          platform: _selectedPlatform,
          files: _files,
        );
        _applyProjectPayload(res['project'] as Map<String, dynamic>?);
        setState(() {
          _latestAudits = (res['audits'] as Map<String, dynamic>?) ?? _latestAudits;
          _previewReloadToken++;
        });
        _toast('Stage $stageNum completed via ${res['provider_used']}');
      } else {
        if (_directReconContext.isEmpty) {
          _directReconContext = await _directEngine.extractTargetContext(
            targetUrl: parsed.targetUrl,
            appIdea: parsed.appIdea,
            apkMeta: _extractedApkMeta,
          );
        }
        final spec = _skills.firstWhere((s) => s.number == stageNum, orElse: () => _skills.first);
        final res = await _directEngine.runSingleStageDirect(
          stageSpec: spec,
          vault: _settings,
          targetUrl: parsed.targetUrl,
          appIdea: parsed.appIdea,
          repoName: _repoCtrl.text.trim(),
          platform: _selectedPlatform,
          reconContext: _directReconContext,
          priorStages: _stageResults,
          currentFiles: _files,
          onFilesUpdated: (updatedFiles, audits) {
            if (!mounted) return;
            setState(() {
              _files = updatedFiles;
              _latestAudits = audits;
              _syncSelectedPaths();
            });
          },
        );
        if (!mounted) return;
        setState(() {
          _stageResults[stageNum] = res;
          _previewReloadToken++;
        });
        _toast('Stage $stageNum complete via ${res.providerUsed}');
      }
    } catch (e) {
      _toast('Stage $stageNum failed: $e', isError: true);
    } finally {
      if (mounted) setState(() => _runningStageNum = 0);
    }
  }

  Future<void> _runFull11StagePipeline({ApkExtractedMetadata? apkMeta}) async {
    if (_remoteConfig.killSwitch) {
      _toast('App updates paused by Owner OTA Kill Switch. Check Admin Console or Update APK.', isError: true);
      return;
    }
    if (_targetCtrl.text.trim().isEmpty) {
      _toast('Enter a target URL, describe your app idea, or pick an installed app.', isError: true);
      return;
    }
    if (!_wallet.canBuild) {
      _toast(
        'Free trial used! Add ₹50+ via UPI QR or redeem a code (₹${_remoteConfig.buildPriceInr}/build).',
        isError: true,
      );
      _openWalletSheet();
      return;
    }

    final parsed = _parseTargetInput();
    setState(() {
      _runningAll = true;
      _activeStageNum = 1;
      _agentCompletedCount = 0;
      _agentStatusLabel = 'Initializing 11-stage autonomous agent...';
    });

    try {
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
        setState(() {
          _latestAudits = (res['audits'] as Map<String, dynamic>?) ?? {};
          _activeStageNum = 11;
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
          apkMeta: apkMeta ?? _extractedApkMeta,
          onStageComplete: (stageNum, spec, result, files, audits) {
            if (!mounted) return;
            setState(() {
              _stageResults[stageNum] = result;
              _files = files;
              _latestAudits = audits;
              _activeStageNum = stageNum;
              _agentCompletedCount = stageNum;
              _agentStatusLabel = '${spec.title} complete via ${result.providerUsed}';
              _syncSelectedPaths();
              if (stageNum == 4 || stageNum == 10 || stageNum == 11) {
                _previewReloadToken++;
              }
            });
          },
        );
        if (mounted) {
          setState(() {
            _files = directRes.files;
            _latestAudits = directRes.audits;
            _previewReloadToken++;
          });
        }
      }

      // Deduct free trial or ₹10 build credit upon successful completion
      final chargedWallet = await _walletService.chargeForBuild(backendUrl: _settings.backendUrl);
      if (!mounted) return;
      setState(() => _wallet = chargedWallet);
      _toast(
        'All 11 stages complete! ${_files.length} files generated. Builds left: ${chargedWallet.buildsLeft}.',
      );
    } catch (e) {
      _toast('Pipeline error: $e', isError: true);
    } finally {
      if (mounted) setState(() => _runningAll = false);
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
    final stagesRaw = (proj['stages'] as List?) ?? const [];
    final filesRaw = (proj['files'] as List?) ?? const [];
    final parsedStages = <int, StageExecutionResult>{};
    for (final s in stagesRaw.whereType<Map<String, dynamic>>()) {
      final item = StageExecutionResult.fromJson(s);
      parsedStages[item.stageNumber] = item;
    }
    final parsedFiles = filesRaw
        .whereType<Map<String, dynamic>>()
        .map(GeneratedFileItem.fromJson)
        .toList();

    setState(() {
      _projectId = proj['id']?.toString() ?? _projectId;
      if ((proj['repo_name'] ?? '').toString().isNotEmpty) {
        _repoCtrl.text = proj['repo_name'].toString();
      }
      _stageResults
        ..clear()
        ..addAll(parsedStages);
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
      _toast('Run the pipeline first so there are project files to push.', isError: true);
      return;
    }
    if (_settings.githubToken.trim().isEmpty) {
      _toast('Add your GitHub Personal Access Token in Settings (⚙️) first.', isError: true);
      _scaffoldKey.currentState?.openEndDrawer();
      return;
    }
    setState(() => _pushingGitHub = true);
    try {
      final repoName = _repoCtrl.text.trim().isEmpty ? 'replica-studio-app' : _repoCtrl.text.trim();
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
        // Direct phone-to-GitHub push (₹0 server cost)
        res = await _directEngine.pushProjectDirectToGitHub(
          token: _settings.githubToken,
          owner: _settings.githubOwner,
          repoName: repoName,
          privateRepo: _settings.privateRepo,
          files: _files,
        );
      }
      if (!mounted) return;
      _showGitHubSuccessDialog(res);
    } catch (e) {
      _toast('GitHub push failed: $e', isError: true);
    } finally {
      if (mounted) setState(() => _pushingGitHub = false);
    }
  }

  void _showGitHubSuccessDialog(Map<String, dynamic> res) {
    final repoUrl = (res['repo_url'] ?? '').toString();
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
          ElevatedButton.icon(
            style: ElevatedButton.styleFrom(
              backgroundColor: StudioColors.emerald,
              foregroundColor: const Color(0xFF042F2E),
            ),
            onPressed: () async {
              final uri = Uri.tryParse(repoUrl);
              if (uri != null) {
                await launchUrl(uri, mode: LaunchMode.externalApplication);
              }
            },
            icon: const Icon(Icons.open_in_new_rounded, size: 16),
            label: const Text('Open Repo'),
          ),
        ],
      ),
    );
  }

  Future<void> _downloadZip() async {
    if (_files.isEmpty) {
      _toast('Generate project files before exporting a ZIP.', isError: true);
      return;
    }
    setState(() => _exportingZip = true);
    try {
      Uint8List bytes;
      final repo = _repoCtrl.text.trim().isEmpty ? 'replica-studio-project' : _repoCtrl.text.trim();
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
    <h2 style="color:#10b981;margin-bottom:8px;">Replica Studio AI Pro Live Preview</h2>
    <p>Run Stage 4 (Build) or the Full 11-Stage Pipeline to preview your generated HTML/Web app here.</p>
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
    final activeSpec = _skills.firstWhere(
      (s) => s.number == _activeStageNum,
      orElse: () => _skills.first,
    );
    final activeResult = _stageResults[_activeStageNum];

    return Scaffold(
      key: _scaffoldKey,
      endDrawer: VaultSettingsDrawer(
        initialSettings: _settings,
        otaVersion: _otaVersion,
        onSyncOta: _syncOtaSkills,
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
                            _buildCommandBar(),
                            if (_runningAll) ...[
                              const SizedBox(height: 8),
                              _buildAutonomousAgentCard(),
                            ],
                            const SizedBox(height: 8),
                            _buildStagePillBar(),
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
                        _buildStageOutputTab(activeSpec, activeResult),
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
        : (_settings.configuredKeyCount > 0 ? '🟢 Direct AI Ready' : '🟡 Direct Studio');
    final statusColor = _health.online || _settings.configuredKeyCount > 0
        ? StudioColors.emerald
        : StudioColors.warning;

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
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  color: statusColor,
                ),
              ),
            ),
          ),
          const SizedBox(width: 6),
          IconButton(
            tooltip: 'BYOK & Backend Vault',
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
                        '💰 Wallet: ₹${_wallet.balanceInr} (${_wallet.buildsLeft} Builds Left)',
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

  Widget _buildAutonomousAgentCard() {
    final progress = (_agentCompletedCount / _skills.length).clamp(0.05, 1.0);
    return GlassCard(
      padding: const EdgeInsets.all(10),
      borderColor: StudioColors.cyan.withOpacity(0.5),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const SizedBox(
                width: 14,
                height: 14,
                child: CircularProgressIndicator(strokeWidth: 2, color: StudioColors.cyan),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'AntiGem Autonomous Agent • Stage $_agentCompletedCount/${_skills.length}',
                  style: const TextStyle(
                    color: StudioColors.cyan,
                    fontWeight: FontWeight.w800,
                    fontSize: 12,
                  ),
                ),
              ),
              Text(
                '${(progress * 100).round()}%',
                style: const TextStyle(
                  color: StudioColors.emerald,
                  fontWeight: FontWeight.w800,
                  fontSize: 12,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          ClipRRect(
            borderRadius: BorderRadius.circular(999),
            child: LinearProgressIndicator(
              value: progress,
              minHeight: 6,
              color: StudioColors.emerald,
              backgroundColor: Colors.white10,
            ),
          ),
          const SizedBox(height: 5),
          Text(
            _agentStatusLabel,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(color: StudioColors.textMuted, fontSize: 11.5),
          ),
        ],
      ),
    );
  }

  Widget _buildCommandBar() {
    return GlassCard(
      padding: const EdgeInsets.all(12),
      child: Column(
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
                    hintText: 'Target URL, App Idea, or Pick Installed App...',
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
                  onTap: _toggleVoicePrompt,
                  borderRadius: BorderRadius.circular(12),
                  child: Container(
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(
                      color: _listening
                          ? StudioColors.danger.withOpacity(0.22)
                          : StudioColors.cyan.withOpacity(0.14),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: _listening ? StudioColors.danger : StudioColors.cyan.withOpacity(0.45),
                      ),
                    ),
                    child: Icon(
                      _listening ? Icons.mic_rounded : Icons.mic_none_rounded,
                      color: _listening ? StudioColors.danger : StudioColors.cyan,
                    ),
                  ),
                ),
              ),
            ],
          ),
          if (_extractedApkMeta != null) ...[
            const SizedBox(height: 6),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color: StudioColors.cyan.withOpacity(0.12),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: StudioColors.cyan.withOpacity(0.35)),
              ),
              child: Text(
                '📦 APK: ${_extractedApkMeta!.packageName} • ${_extractedApkMeta!.activities.length} activities • ${_extractedApkMeta!.endpoints.length} endpoints',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: StudioColors.cyan, fontSize: 11, fontFamily: 'monospace'),
              ),
            ),
          ],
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
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: StudioColors.emerald,
                    side: BorderSide(color: StudioColors.emerald.withOpacity(0.45)),
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                  onPressed: _runningAll ? null : _openInstalledAppPicker,
                  child: const Text(
                    '📦 Pick Installed App',
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontWeight: FontWeight.w700, fontSize: 12),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  foregroundColor: StudioColors.cyan,
                  side: BorderSide(color: StudioColors.cyan.withOpacity(0.45)),
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                ),
                onPressed: _runningRecon || _runningAll ? null : _runReconOnly,
                icon: _runningRecon
                    ? const SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.radar_rounded, size: 16),
                label: const Text('Recon', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 12)),
              ),
            ],
          ),
          const SizedBox(height: 8),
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
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                ),
                onPressed: _runningAll ? null : () => _runFull11StagePipeline(),
                child: Text(
                  _runningAll
                      ? 'RUNNING 11-STAGE FACTORY...'
                      : '🚀 RUN FULL 11-STAGE AUTO-PIPELINE (${_wallet.freeTrialsLeft > 0 ? "FREE TRIAL" : "₹${_remoteConfig.buildPriceInr}"})',
                  textAlign: TextAlign.center,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 12),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildStagePillBar() {
    return SizedBox(
      height: 36,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: _skills.length,
        separatorBuilder: (_, __) => const SizedBox(width: 7),
        itemBuilder: (_, idx) {
          final skill = _skills[idx];
          final selected = skill.number == _activeStageNum;
          final completed = _stageResults.containsKey(skill.number);
          final running = _runningStageNum == skill.number;

          Color borderCol = Colors.white.withOpacity(0.12);
          Color bgCol = StudioColors.glassSurface;
          if (selected) {
            borderCol = StudioColors.cyan;
            bgCol = StudioColors.cyan.withOpacity(0.18);
          } else if (completed) {
            borderCol = StudioColors.emerald.withOpacity(0.5);
            bgCol = StudioColors.emerald.withOpacity(0.12);
          }

          return InkWell(
            borderRadius: BorderRadius.circular(999),
            onTap: () => setState(() => _activeStageNum = skill.number),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
              decoration: BoxDecoration(
                color: bgCol,
                borderRadius: BorderRadius.circular(999),
                border: Border.all(color: borderCol),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (running)
                    const SizedBox(
                      width: 12,
                      height: 12,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  else
                    Icon(
                      completed ? Icons.check_circle_rounded : Icons.circle_outlined,
                      size: 13,
                      color: completed ? StudioColors.emerald : StudioColors.textMuted,
                    ),
                  const SizedBox(width: 6),
                  Text(
                    skill.title,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
                      color: selected ? StudioColors.textPrimary : StudioColors.textMuted,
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
          const Tab(text: 'Stage Output'),
          Tab(text: 'Files (${_files.length})'),
          const Tab(text: 'Live Preview'),
        ],
      ),
    );
  }

  Widget _buildStageOutputTab(SkillStageSpec spec, StageExecutionResult? res) {
    return ListView(
      children: [
        GlassCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      spec.title,
                      style: const TextStyle(
                        color: StudioColors.textPrimary,
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  FilledButton.tonalIcon(
                    onPressed: _runningAll || _runningStageNum != 0
                        ? null
                        : () => _runSingleStage(spec.number),
                    icon: const Icon(Icons.play_arrow_rounded, size: 17),
                    label: Text(res == null ? 'Run Stage' : 'Re-Run'),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                spec.description,
                style: const TextStyle(color: StudioColors.textMuted, fontSize: 12.5),
              ),
              if (res != null) ...[
                const SizedBox(height: 10),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    _metaPill(Icons.memory_rounded, '${res.providerUsed} • ${res.modelUsed}', StudioColors.cyan),
                    _metaPill(Icons.timer_outlined, '${res.durationMs} ms', StudioColors.emerald),
                    if (_latestAudits['parity'] is Map)
                      _metaPill(
                        Icons.analytics_outlined,
                        'Parity ${(_latestAudits['parity'] as Map)['feature_score']}%',
                        StudioColors.emerald,
                      ),
                    if (_latestAudits['contrast'] is Map)
                      _metaPill(
                        Icons.contrast_rounded,
                        ((_latestAudits['contrast'] as Map)['passed'] == true) ? 'WCAG AA Pass' : 'Contrast Check',
                        StudioColors.cyan,
                      ),
                    if (_latestAudits['sweep'] is Map)
                      _metaPill(
                        Icons.cleaning_services_outlined,
                        ((_latestAudits['sweep'] as Map)['clean'] == true) ? 'Brand Sweep Clean' : 'Sweep Hits',
                        ((_latestAudits['sweep'] as Map)['clean'] == true)
                            ? StudioColors.emerald
                            : StudioColors.warning,
                      ),
                  ],
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 10),
        if (res != null)
          GlassCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  res.summary,
                  style: const TextStyle(
                    color: Color(0xFF6EE7B7),
                    fontWeight: FontWeight.w700,
                    fontSize: 13,
                  ),
                ),
                const Divider(color: Colors.white12, height: 18),
                MarkdownSectionView(markdown: res.markdownOutput),
              ],
            ),
          )
        else
          GlassCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Skill Methodology Rules',
                  style: TextStyle(color: StudioColors.cyan, fontWeight: FontWeight.w700, fontSize: 13),
                ),
                const SizedBox(height: 8),
                for (final rule in spec.rules)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 3),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Icon(Icons.verified_outlined, size: 15, color: StudioColors.emerald),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(rule, style: const TextStyle(color: StudioColors.textPrimary, fontSize: 12.5)),
                        ),
                      ],
                    ),
                  ),
                const SizedBox(height: 10),
                Text(
                  'Expected Artifacts: ${spec.artifacts.join(', ')}',
                  style: const TextStyle(color: StudioColors.textMuted, fontSize: 11.5, fontFamily: 'monospace'),
                ),
              ],
            ),
          ),
      ],
    );
  }

  Widget _metaPill(IconData icon, String label, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: color.withOpacity(0.14),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: color.withOpacity(0.4)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 12, color: color),
          const SizedBox(width: 5),
          Text(label, style: TextStyle(color: color, fontSize: 11, fontWeight: FontWeight.w700)),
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

  Widget _buildBottomExecutiveBar() {
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
      decoration: BoxDecoration(
        color: StudioColors.glassSurface.withOpacity(0.95),
        border: Border(top: BorderSide(color: Colors.white.withOpacity(0.10))),
      ),
      child: Row(
        children: [
          Expanded(
            flex: 3,
            child: ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: StudioColors.emerald,
                foregroundColor: const Color(0xFF042F2E),
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 13),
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
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 13),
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
