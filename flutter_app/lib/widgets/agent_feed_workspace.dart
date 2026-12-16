import 'dart:async';
import 'package:flutter/material.dart';

import '../models/studio_models.dart';
import '../services/railway_deploy_service.dart';
import '../services/tts_service.dart';
import 'glass_widgets.dart';

class AgentFeedWorkspace extends StatefulWidget {
  final List<AgentFeedItem> feedItems;
  final StudioVaultSettings vaultSettings;
  final String activeTargetLabel;
  final String activeRepoName;
  final bool isRunning;
  final int completedStages;
  final int totalStages;
  final String activeStatusLabel;
  final ValueChanged<String> onToggleExpanded;
  final ValueChanged<String> onQuickPrompt;
  final VoidCallback? onOpenSettings;
  final VoidCallback? onQuickPasteKeys;
  final VoidCallback? onRunUpgradePipeline;
  final Future<void> Function(String url)? onOpenUrl;
  final ValueChanged<String>? onViewFile;
  final Future<Map<String, String>> Function(String owner, String repo)? onRefreshGithubBuild;
  final Future<void> Function(String owner, String repo)? onDeployRailway;
  final Future<void> Function(StudioVaultSettings updated, String repoName)? onSaveManualCredentials;
  final VoidCallback? onGoogleSignIn;
  final VoidCallback? onGitHubConnect;

  const AgentFeedWorkspace({
    super.key,
    required this.feedItems,
    required this.vaultSettings,
    this.activeTargetLabel = '',
    this.activeRepoName = 'pulse-craft-app',
    required this.isRunning,
    required this.completedStages,
    required this.totalStages,
    required this.activeStatusLabel,
    required this.onToggleExpanded,
    required this.onQuickPrompt,
    this.onOpenSettings,
    this.onQuickPasteKeys,
    this.onRunUpgradePipeline,
    this.onOpenUrl,
    this.onViewFile,
    this.onRefreshGithubBuild,
    this.onDeployRailway,
    this.onSaveManualCredentials,
    this.onGoogleSignIn,
    this.onGitHubConnect,
  });

  @override
  State<AgentFeedWorkspace> createState() => _AgentFeedWorkspaceState();
}

class _AgentFeedWorkspaceState extends State<AgentFeedWorkspace> {
  final _scrollCtrl = ScrollController();
  final Map<String, Map<String, String>> _ghTrackerState = {};
  final Set<String> _refreshingIds = {};
  bool _deployingRailway = false;
  Timer? _elapsedTicker;

  // Direct manual setup card state
  late final TextEditingController _ghOwnerCtrl;
  late final TextEditingController _defaultRepoCtrl;
  late final TextEditingController _ghTokenCtrl;
  late final TextEditingController _geminiCtrl;
  late final TextEditingController _deepseekCtrl;
  late final TextEditingController _railwayCtrl;
  bool _manualCardDismissed = false;
  bool _savingManual = false;
  bool _obscureKeys = true;
  bool _showStageToolCards = true;

  @override
  void initState() {
    super.initState();
    final s = widget.vaultSettings;
    _ghOwnerCtrl = TextEditingController(
      text: s.githubOwner.trim().isEmpty ? 'akashtyagi534-tech' : s.githubOwner,
    );
    _defaultRepoCtrl = TextEditingController(
      text: widget.activeRepoName.trim().isEmpty ? s.defaultRepoName : widget.activeRepoName,
    );
    _ghTokenCtrl = TextEditingController(text: s.githubToken);
    _geminiCtrl = TextEditingController(text: s.geminiKey);
    _deepseekCtrl = TextEditingController(text: s.deepseekKey);
    _railwayCtrl = TextEditingController(text: s.railwayToken);
  }

  @override
  void didUpdateWidget(covariant AgentFeedWorkspace oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.vaultSettings.githubOwner != oldWidget.vaultSettings.githubOwner &&
        widget.vaultSettings.githubOwner != _ghOwnerCtrl.text) {
      _ghOwnerCtrl.text = widget.vaultSettings.githubOwner;
    }
    if (widget.activeRepoName != oldWidget.activeRepoName &&
        widget.activeRepoName != _defaultRepoCtrl.text) {
      _defaultRepoCtrl.text = widget.activeRepoName;
    }
    if (widget.vaultSettings.githubToken != oldWidget.vaultSettings.githubToken &&
        widget.vaultSettings.githubToken != _ghTokenCtrl.text) {
      _ghTokenCtrl.text = widget.vaultSettings.githubToken;
    }
    if (widget.vaultSettings.geminiKey != oldWidget.vaultSettings.geminiKey &&
        widget.vaultSettings.geminiKey != _geminiCtrl.text) {
      _geminiCtrl.text = widget.vaultSettings.geminiKey;
    }
    if (widget.vaultSettings.deepseekKey != oldWidget.vaultSettings.deepseekKey &&
        widget.vaultSettings.deepseekKey != _deepseekCtrl.text) {
      _deepseekCtrl.text = widget.vaultSettings.deepseekKey;
    }
    if (widget.vaultSettings.railwayToken != oldWidget.vaultSettings.railwayToken &&
        widget.vaultSettings.railwayToken != _railwayCtrl.text) {
      _railwayCtrl.text = widget.vaultSettings.railwayToken;
    }
    if (widget.feedItems.length != oldWidget.feedItems.length) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_scrollCtrl.hasClients) {
          _scrollCtrl.animateTo(
            _scrollCtrl.position.maxScrollExtent,
            duration: const Duration(milliseconds: 220),
            curve: Curves.easeOut,
          );
        }
      });
    }
    _syncElapsedTicker();
  }

  void _syncElapsedTicker() {
    final hasActiveBuild = widget.feedItems.any((item) {
      if (item.actionType != 'github_tracker') return false;
      final live = _ghTrackerState[item.id];
      final status = (live?['status'] ?? item.actionData['status'] ?? 'queued').toLowerCase();
      final apkName = live?['apk_name'] ?? item.actionData['apk_name'] ?? '';
      return apkName.isEmpty && status != 'completed';
    });
    if (hasActiveBuild && _elapsedTicker == null) {
      _elapsedTicker = Timer.periodic(const Duration(seconds: 1), (_) {
        if (mounted) setState(() {});
      });
    } else if (!hasActiveBuild && _elapsedTicker != null) {
      _elapsedTicker?.cancel();
      _elapsedTicker = null;
    }
  }

  @override
  void dispose() {
    _elapsedTicker?.cancel();
    _scrollCtrl.dispose();
    _ghOwnerCtrl.dispose();
    _defaultRepoCtrl.dispose();
    _ghTokenCtrl.dispose();
    _geminiCtrl.dispose();
    _deepseekCtrl.dispose();
    _railwayCtrl.dispose();
    super.dispose();
  }

  Future<void> _refreshTracker(AgentFeedItem item) async {
    final fetcher = widget.onRefreshGithubBuild;
    if (fetcher == null) return;
    final owner = item.actionData['owner'] ?? '';
    final repo = item.actionData['repo'] ?? '';
    if (owner.isEmpty || repo.isEmpty) return;

    setState(() => _refreshingIds.add(item.id));
    try {
      final res = await fetcher(owner, repo);
      if (!mounted) return;
      setState(() {
        _ghTrackerState[item.id] = res;
        _syncElapsedTicker();
      });
    } finally {
      if (mounted) setState(() => _refreshingIds.remove(item.id));
    }
  }

  void _openDiffModal(AgentFeedItem item) {
    final oldLines = item.previousContent.isEmpty ? <String>[] : item.previousContent.split('\n');
    final newLines = item.newContent.split('\n');
    final oldSet = oldLines.toSet();
    final newSet = newLines.toSet();

    final diffWidgets = <Widget>[];
    for (final l in oldLines.where((line) => !newSet.contains(line)).take(80)) {
      diffWidgets.add(
        Container(
          width: double.infinity,
          color: StudioColors.danger.withOpacity(0.14),
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
          child: Text(
            '- $l',
            style: const TextStyle(fontFamily: 'monospace', fontSize: 11.5, color: Color(0xFFFCA5A5)),
          ),
        ),
      );
    }
    for (final l in newLines.where((line) => oldLines.isEmpty || !oldSet.contains(line)).take(140)) {
      diffWidgets.add(
        Container(
          width: double.infinity,
          color: StudioColors.emerald.withOpacity(0.14),
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
          child: Text(
            '+ $l',
            style: const TextStyle(fontFamily: 'monospace', fontSize: 11.5, color: Color(0xFF6EE7B7)),
          ),
        ),
      );
    }
    if (diffWidgets.isEmpty) {
      diffWidgets.add(
        const Padding(
          padding: EdgeInsets.all(12),
          child: Text('No line changes detected.', style: TextStyle(color: StudioColors.textMuted)),
        ),
      );
    }

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: StudioColors.navyBg,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (ctx) => SizedBox(
        height: MediaQuery.of(ctx).size.height * 0.72,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 8, 8),
              child: Row(
                children: [
                  const Icon(Icons.difference_rounded, color: StudioColors.cyan, size: 18),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'File Diff: ${item.diffFilePath}',
                      style: const TextStyle(
                        fontFamily: 'monospace',
                        fontWeight: FontWeight.w800,
                        fontSize: 13,
                        color: StudioColors.textPrimary,
                      ),
                    ),
                  ),
                  if (widget.onViewFile != null)
                    TextButton(
                      onPressed: () {
                        Navigator.of(ctx).pop();
                        widget.onViewFile!(item.diffFilePath);
                      },
                      child: const Text('Open Editor'),
                    ),
                  IconButton(
                    icon: const Icon(Icons.close_rounded),
                    onPressed: () => Navigator.of(ctx).pop(),
                  ),
                ],
              ),
            ),
            const Divider(color: Colors.white12, height: 1),
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(12),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: diffWidgets),
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (widget.feedItems.isEmpty && !widget.isRunning) {
      return _buildWelcomeEmptyState();
    }

    final toolSteps = widget.feedItems
        .where((e) => e.kind == AgentFeedKind.toolStep || e.kind == AgentFeedKind.warning)
        .toList();
    final visibleItems = _showStageToolCards
        ? widget.feedItems
        : widget.feedItems
            .where((e) => e.kind != AgentFeedKind.toolStep && e.kind != AgentFeedKind.warning)
            .toList();

    final hasMissingKeys =
        widget.vaultSettings.configuredKeyCount == 0 || widget.vaultSettings.githubToken.trim().isEmpty;

    return ValueListenableBuilder<String?>(
      valueListenable: VoiceReadAloudService.instance.speakingItemId,
      builder: (context, speakingId, _) => ListView(
        controller: _scrollCtrl,
        padding: const EdgeInsets.only(bottom: 12),
        children: [
          if (!_manualCardDismissed && hasMissingKeys) ...[
            _buildManualSetupFormCard(),
            const SizedBox(height: 10),
          ],
          _buildWorkingTelemetryBar(toolSteps.length),
          const SizedBox(height: 10),
          for (var i = 0; i < visibleItems.length; i++) ...[
            _buildFeedCard(visibleItems[i], speakingId),
            if (i < visibleItems.length - 1) const SizedBox(height: 10),
          ],
        ],
      ),
    );
  }

  Widget _buildWorkingTelemetryBar(int toolCount) {
    final thoughtCount =
        widget.feedItems.where((e) => e.kind == AgentFeedKind.thought).length;
    final statusWord = widget.isRunning ? 'Working' : (toolCount > 0 ? 'Completed' : 'Ready');
    final phaseText = widget.activeStatusLabel.isNotEmpty
        ? widget.activeStatusLabel
        : (widget.isRunning
            ? 'Generating real code & APK workflow...'
            : 'Antigravity Engine ready');

    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: () => setState(() => _showStageToolCards = !_showStageToolCards),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: StudioColors.glassSurfaceAlt,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: widget.isRunning
                ? StudioColors.emerald.withOpacity(0.55)
                : StudioColors.borderSlate,
          ),
        ),
        child: Row(
          children: [
            if (widget.isRunning)
              const SizedBox(
                width: 11,
                height: 11,
                child: CircularProgressIndicator(strokeWidth: 2, color: StudioColors.emerald),
              )
            else
              Container(
                width: 9,
                height: 9,
                decoration: const BoxDecoration(
                  color: StudioColors.emerald,
                  shape: BoxShape.circle,
                ),
              ),
            const SizedBox(width: 9),
            Text(
              statusWord,
              style: const TextStyle(
                color: StudioColors.textPrimary,
                fontWeight: FontWeight.w800,
                fontSize: 12.5,
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                '$toolCount tool calls • $thoughtCount thought(s) • $phaseText',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: StudioColors.textMuted,
                  fontSize: 11.5,
                ),
              ),
            ),
            Icon(
              _showStageToolCards ? Icons.keyboard_arrow_down_rounded : Icons.chevron_right_rounded,
              size: 18,
              color: StudioColors.textMuted,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildWelcomeEmptyState() {
    const prompts = [
      'Build a clean UPI expense tracker with CSV export',
      'Upgrade calendly.com with SMS reminders & zero bloat',
      'Create a dark-mode habit streak & Pomodoro app',
    ];
    return SingleChildScrollView(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (!_manualCardDismissed) ...[
            _buildManualSetupFormCard(),
            const SizedBox(height: 10),
          ],
          _buildWorkingTelemetryBar(0),
          const SizedBox(height: 10),
          GlassCard(
            borderColor: StudioColors.borderSlate,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Row(
                  children: [
                    ForgePilotLogoMark(size: 20),
                    SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'ForgePilot AI Agent Workspace',
                        style: TextStyle(
                          color: StudioColors.textPrimary,
                          fontWeight: FontWeight.w800,
                          fontSize: 14.5,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                const Text(
                  'Pick any installed app, open a local .apk file, enter a website URL, or describe your idea below. '
                  'ForgePilot runs all 11 stages automatically and generates a Before vs After superiority report with 5 Pro upgrades.',
                  style: TextStyle(color: StudioColors.textMuted, fontSize: 12.5, height: 1.45),
                ),
                const SizedBox(height: 10),
                const Text(
                  '🚀 Quick Start Ideas:',
                  style: TextStyle(color: StudioColors.cyan, fontWeight: FontWeight.w700, fontSize: 12),
                ),
                const SizedBox(height: 7),
                for (final p in prompts)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(10),
                      onTap: () => widget.onQuickPrompt(p),
                      child: Container(
                        width: double.infinity,
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
                        decoration: BoxDecoration(
                          color: StudioColors.navyBg.withOpacity(0.55),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: StudioColors.borderSlate.withOpacity(0.75)),
                        ),
                        child: Row(
                          children: [
                            const Icon(Icons.bolt_rounded, size: 15, color: StudioColors.cyan),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Text(
                                p,
                                style: const TextStyle(color: StudioColors.textPrimary, fontSize: 12),
                              ),
                            ),
                            const Icon(Icons.arrow_forward_ios_rounded, size: 12, color: StudioColors.textMuted),
                          ],
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildManualSetupFormCard() {
    final hasAi = widget.vaultSettings.configuredKeyCount > 0;
    final hasGh = widget.vaultSettings.githubToken.trim().isNotEmpty;
    final allReady = hasAi && hasGh;

    return GlassCard(
      padding: const EdgeInsets.all(14),
      borderColor: allReady
          ? StudioColors.emerald.withOpacity(0.5)
          : StudioColors.cyan.withOpacity(0.45),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                allReady ? Icons.verified_rounded : Icons.vpn_key_rounded,
                size: 18,
                color: allReady ? StudioColors.emerald : StudioColors.cyan,
              ),
              const SizedBox(width: 7),
              const Expanded(
                child: Text(
                  'Manual Setup — GitHub, Repo & API Keys',
                  style: TextStyle(
                    color: StudioColors.textPrimary,
                    fontWeight: FontWeight.w800,
                    fontSize: 13.5,
                  ),
                ),
              ),
              IconButton(
                visualDensity: VisualDensity.compact,
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(),
                tooltip: _obscureKeys ? 'Show keys' : 'Hide keys',
                onPressed: () => setState(() => _obscureKeys = !_obscureKeys),
                icon: Icon(
                  _obscureKeys ? Icons.visibility_outlined : Icons.visibility_off_outlined,
                  size: 16,
                  color: StudioColors.textMuted,
                ),
              ),
              const SizedBox(width: 6),
              TextButton(
                style: TextButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                ),
                onPressed: () => setState(() => _manualCardDismissed = true),
                child: const Text(
                  'Hide',
                  style: TextStyle(color: StudioColors.textMuted, fontSize: 11.5),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          const Text(
            'Guest / Manual mode active (no Gmail login required). Type or paste your GitHub username, repo, token & API keys directly:',
            style: TextStyle(color: StudioColors.textMuted, fontSize: 11.5, height: 1.35),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: _manualInput(
                  controller: _ghOwnerCtrl,
                  label: 'GitHub Username',
                  hint: 'akashtyagi534-tech',
                  icon: Icons.account_circle_outlined,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _manualInput(
                  controller: _defaultRepoCtrl,
                  label: 'Default Repo',
                  hint: 'urinight-pro-apk',
                  icon: Icons.folder_copy_outlined,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          _manualInput(
            controller: _ghTokenCtrl,
            label: 'GitHub Personal Access Token (PAT)',
            hint: 'ghp_... or github_pat_...',
            icon: Icons.vpn_key_outlined,
            obscure: _obscureKeys,
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: _manualInput(
                  controller: _geminiCtrl,
                  label: 'Gemini API Key',
                  hint: 'AIza...',
                  icon: Icons.auto_awesome_outlined,
                  obscure: _obscureKeys,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _manualInput(
                  controller: _deepseekCtrl,
                  label: 'DeepSeek API Key',
                  hint: 'sk-...',
                  icon: Icons.hub_outlined,
                  obscure: _obscureKeys,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          _manualInput(
            controller: _railwayCtrl,
            label: 'Railway Token (Optional)',
            hint: 'xxxxxxxx-xxxx-xxxx-xxxx-xxxxxxxxxxxx',
            icon: Icons.train_outlined,
            obscure: _obscureKeys,
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: StudioColors.emerald,
                  foregroundColor: const Color(0xFF042F2E),
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                ),
                onPressed: _savingManual ? null : _submitManualCard,
                icon: _savingManual
                    ? const SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(strokeWidth: 2, color: Color(0xFF042F2E)),
                      )
                    : const Icon(Icons.save_rounded, size: 16),
                label: Text(
                  _savingManual ? 'Saving...' : 'Save Credentials',
                  style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 12.5),
                ),
              ),
              if (widget.onOpenSettings != null)
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: StudioColors.cyan,
                    side: BorderSide(color: StudioColors.cyan.withOpacity(0.45)),
                    padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 9),
                  ),
                  onPressed: widget.onOpenSettings,
                  icon: const Icon(Icons.tune_rounded, size: 15),
                  label: const Text('Full Vault', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
                ),
              if (widget.onOpenUrl != null) ...[
                InkWell(
                  onTap: () => widget.onOpenUrl!(RailwayDeployService.githubCreateTokenUrl),
                  child: const Text(
                    'Create GitHub PAT ↗',
                    style: TextStyle(color: StudioColors.emerald, fontSize: 11.5, fontWeight: FontWeight.w700),
                  ),
                ),
                InkWell(
                  onTap: () => widget.onOpenUrl!(RailwayDeployService.geminiApiKeyUrl),
                  child: const Text(
                    'Get Gemini Key ↗',
                    style: TextStyle(color: StudioColors.cyan, fontSize: 11.5, fontWeight: FontWeight.w700),
                  ),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }

  Widget _manualInput({
    required TextEditingController controller,
    required String label,
    required String hint,
    required IconData icon,
    bool obscure = false,
  }) {
    return TextField(
      controller: controller,
      obscureText: obscure,
      style: const TextStyle(fontSize: 12, color: StudioColors.textPrimary),
      decoration: InputDecoration(
        isDense: true,
        labelText: label,
        labelStyle: const TextStyle(fontSize: 10.5, color: StudioColors.textMuted),
        hintText: hint,
        hintStyle: const TextStyle(fontSize: 11, color: StudioColors.textMuted),
        prefixIcon: Icon(icon, size: 15, color: StudioColors.cyan),
        contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
        filled: true,
        fillColor: StudioColors.navyBg,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(9)),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(9),
          borderSide: const BorderSide(color: StudioColors.borderSlate),
        ),
      ),
    );
  }

  Future<void> _submitManualCard() async {
    final owner = _ghOwnerCtrl.text.trim().isEmpty
        ? 'akashtyagi534-tech'
        : _ghOwnerCtrl.text.trim();
    final repo = _defaultRepoCtrl.text.trim().isEmpty
        ? 'pulse-craft-app'
        : _defaultRepoCtrl.text.trim();
    final updated = widget.vaultSettings.copyWith(
      githubOwner: owner,
      defaultRepoName: repo,
      githubToken: _ghTokenCtrl.text.trim(),
      geminiKey: _geminiCtrl.text.trim(),
      deepseekKey: _deepseekCtrl.text.trim(),
      railwayToken: _railwayCtrl.text.trim(),
    );

    setState(() => _savingManual = true);
    try {
      if (widget.onSaveManualCredentials != null) {
        await widget.onSaveManualCredentials!(updated, repo);
      } else {
        widget.onOpenSettings?.call();
      }
      if (!mounted) return;
      if (updated.configuredKeyCount > 0 && updated.githubToken.trim().isNotEmpty) {
        setState(() => _manualCardDismissed = true);
      }
    } finally {
      if (mounted) setState(() => _savingManual = false);
    }
  }

  Widget _buildListenStopBar(AgentFeedItem item, bool isSpeaking) {
    final speechText = item.markdown.isNotEmpty ? item.markdown : '${item.title}. ${item.subtitle}';
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          OutlinedButton.icon(
            style: OutlinedButton.styleFrom(
              backgroundColor: isSpeaking
                  ? StudioColors.bluePrimary.withOpacity(0.22)
                  : StudioColors.glassSurfaceAlt,
              foregroundColor: isSpeaking ? StudioColors.cyan : StudioColors.textPrimary,
              side: BorderSide(
                color: isSpeaking ? StudioColors.cyan : StudioColors.borderSlate,
              ),
              padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(9)),
              visualDensity: VisualDensity.compact,
            ),
            onPressed: () => VoiceReadAloudService.instance.speak(item.id, speechText),
            icon: Icon(
              Icons.volume_up_rounded,
              size: 15,
              color: isSpeaking ? StudioColors.cyan : StudioColors.textPrimary,
            ),
            label: Text(
              isSpeaking ? 'Speaking...' : 'Listen Report',
              style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700),
            ),
          ),
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 8),
            child: Text('|', style: TextStyle(color: StudioColors.borderSlate, fontSize: 14)),
          ),
          OutlinedButton.icon(
            style: OutlinedButton.styleFrom(
              backgroundColor: StudioColors.glassSurfaceAlt,
              foregroundColor: isSpeaking ? StudioColors.danger : StudioColors.textPrimary,
              side: BorderSide(
                color: isSpeaking ? StudioColors.danger.withOpacity(0.6) : StudioColors.borderSlate,
              ),
              padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(9)),
              visualDensity: VisualDensity.compact,
            ),
            onPressed: () => VoiceReadAloudService.instance.stop(),
            icon: Icon(
              Icons.stop_circle_outlined,
              size: 15,
              color: isSpeaking ? StudioColors.danger : StudioColors.textPrimary,
            ),
            label: const Text('Stop', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700)),
          ),
        ],
      ),
    );
  }

  Widget _buildFeedCard(AgentFeedItem item, String? speakingId) {
    final isSpeaking = speakingId == item.id;

    if (item.actionType == 'credential_wizard') {
      return _buildManualSetupFormCard();
    }

    if (item.kind == AgentFeedKind.user) {
      return Align(
        alignment: Alignment.centerRight,
        child: Container(
          constraints: const BoxConstraints(maxWidth: 320),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: BoxDecoration(
            color: StudioColors.bluePrimary.withOpacity(0.22),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: StudioColors.cyan.withOpacity(0.45)),
          ),
          child: SelectableText(
            item.title,
            style: const TextStyle(
              color: StudioColors.textPrimary,
              fontWeight: FontWeight.w600,
              fontSize: 13,
            ),
          ),
        ),
      );
    }

    if (item.kind == AgentFeedKind.thought) {
      final isThinking = item.status == 'running';
      final bodyText = item.markdown.trim().isNotEmpty
          ? item.markdown.trim()
          : (item.subtitle.trim().isNotEmpty ? item.subtitle.trim() : 'Analyzing architecture and implementation steps...');
      return InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () => widget.onToggleExpanded(item.id),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            color: StudioColors.navyBg.withOpacity(0.82),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: isThinking
                  ? const Color(0xFFC084FC).withOpacity(0.55)
                  : StudioColors.borderSlate,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  if (isThinking)
                    const SizedBox(
                      width: 13,
                      height: 13,
                      child: CircularProgressIndicator(strokeWidth: 2, color: Color(0xFFC084FC)),
                    )
                  else
                    const Icon(Icons.psychology_alt_rounded, size: 16, color: Color(0xFFC084FC)),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      item.title.isNotEmpty ? item.title : (isThinking ? '💭 Thinking...' : '💭 Thought'),
                      style: const TextStyle(
                        color: Color(0xFFE9D5FF),
                        fontWeight: FontWeight.w800,
                        fontSize: 12.5,
                      ),
                    ),
                  ),
                  if (item.durationMs > 0)
                    Text(
                      '${(item.durationMs / 1000).toStringAsFixed(1)}s',
                      style: const TextStyle(
                        color: StudioColors.textMuted,
                        fontSize: 10.5,
                        fontFamily: 'monospace',
                      ),
                    ),
                  const SizedBox(width: 4),
                  Icon(
                    item.expanded ? Icons.expand_less_rounded : Icons.expand_more_rounded,
                    size: 18,
                    color: StudioColors.textMuted,
                  ),
                ],
              ),
              if (!item.expanded) ...[
                const SizedBox(height: 4),
                Text(
                  bodyText.replaceAll('\n', ' '),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: StudioColors.textMuted, fontSize: 11.5),
                ),
              ] else ...[
                const Divider(color: Colors.white12, height: 14),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: Colors.black.withOpacity(0.24),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: SelectableText(
                    bodyText,
                    style: const TextStyle(
                      color: StudioColors.textMuted,
                      fontSize: 11.8,
                      height: 1.45,
                      fontFamily: 'monospace',
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      );
    }

    if (item.kind == AgentFeedKind.toolStep || item.kind == AgentFeedKind.warning) {
      final isWarn = item.kind == AgentFeedKind.warning || item.status == 'warning';
      final isRunning = item.status == 'running';
      final accent = isWarn
          ? StudioColors.warning
          : (isRunning ? StudioColors.cyan : StudioColors.emerald);

      return InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () => widget.onToggleExpanded(item.id),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            color: StudioColors.glassSurfaceAlt,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: accent.withOpacity(0.38)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  if (isRunning)
                    const SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(strokeWidth: 2, color: StudioColors.cyan),
                    )
                  else
                    Icon(
                      isWarn ? Icons.warning_amber_rounded : Icons.check_circle_rounded,
                      size: 16,
                      color: accent,
                    ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      item.title,
                      style: const TextStyle(
                        color: StudioColors.textPrimary,
                        fontWeight: FontWeight.w700,
                        fontSize: 12.5,
                      ),
                    ),
                  ),
                  if (item.durationMs > 0)
                    Text(
                      '${item.durationMs}ms',
                      style: const TextStyle(
                        color: StudioColors.textMuted,
                        fontSize: 10.5,
                        fontFamily: 'monospace',
                      ),
                    ),
                  const SizedBox(width: 4),
                  Icon(
                    item.expanded ? Icons.expand_less_rounded : Icons.expand_more_rounded,
                    size: 18,
                    color: StudioColors.textMuted,
                  ),
                ],
              ),
              if (item.subtitle.isNotEmpty) ...[
                const SizedBox(height: 3),
                Text(
                  item.subtitle,
                  style: TextStyle(color: accent.withOpacity(0.95), fontSize: 11.5),
                ),
              ],
              if (item.diffFilePath.isNotEmpty) ...[
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  children: [
                    if (widget.onViewFile != null)
                      OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          visualDensity: VisualDensity.compact,
                          foregroundColor: StudioColors.cyan,
                          side: BorderSide(color: StudioColors.cyan.withOpacity(0.4)),
                        ),
                        onPressed: () => widget.onViewFile!(item.diffFilePath),
                        icon: const Icon(Icons.code_rounded, size: 14),
                        label: Text('View Code (${item.diffFilePath.split('/').last})',
                            style: const TextStyle(fontSize: 11)),
                      ),
                    if (item.newContent.isNotEmpty)
                      OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          visualDensity: VisualDensity.compact,
                          foregroundColor: StudioColors.emerald,
                          side: BorderSide(color: StudioColors.emerald.withOpacity(0.4)),
                        ),
                        onPressed: () => _openDiffModal(item),
                        icon: const Icon(Icons.difference_rounded, size: 14),
                        label: const Text('± View Diff', style: TextStyle(fontSize: 11)),
                      ),
                  ],
                ),
              ],
              if (item.expanded && item.markdown.isNotEmpty) ...[
                const Divider(color: Colors.white12, height: 14),
                MarkdownSectionView(markdown: item.markdown),
              ],
              if (item.actionType == 'open_settings' &&
                  (widget.onQuickPasteKeys != null || widget.onOpenSettings != null)) ...[
                const SizedBox(height: 8),
                ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: StudioColors.bluePrimary,
                    foregroundColor: Colors.white,
                    visualDensity: VisualDensity.compact,
                  ),
                  onPressed: widget.onQuickPasteKeys ?? widget.onOpenSettings,
                  icon: const Icon(Icons.vpn_key_rounded, size: 15),
                  label: const Text('⚙ Keys & Tokens',
                      style: TextStyle(fontWeight: FontWeight.w800, fontSize: 11.5)),
                ),
              ],
            ],
          ),
        ),
      );
    }

    final isBeforeAfter = item.actionType == 'before_after';
    return GlassCard(
      borderColor: isBeforeAfter ? StudioColors.emerald.withOpacity(0.45) : StudioColors.borderSlate,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              isBeforeAfter
                  ? const Icon(Icons.bolt_rounded, size: 17, color: StudioColors.emerald)
                  : const Icon(Icons.smart_toy_rounded, size: 17, color: StudioColors.cyan),
              const SizedBox(width: 7),
              Expanded(
                child: Text(
                  isBeforeAfter ? item.title : '🤖 ForgePilot AI: ${item.title}',
                  style: TextStyle(
                    color: isBeforeAfter ? StudioColors.emerald : StudioColors.textPrimary,
                    fontWeight: FontWeight.w800,
                    fontSize: 13,
                  ),
                ),
              ),
              if (item.provider.isNotEmpty)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                  decoration: BoxDecoration(
                    color: StudioColors.emerald.withOpacity(0.14),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    item.provider,
                    style: const TextStyle(
                      color: Color(0xFF6EE7B7),
                      fontSize: 10,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
            ],
          ),
          if (item.markdown.isNotEmpty) ...[
            const Divider(color: Colors.white12, height: 14),
            MarkdownSectionView(markdown: item.markdown),
          ],
          if (item.diffFilePath.isNotEmpty && widget.onViewFile != null) ...[
            const SizedBox(height: 8),
            OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                visualDensity: VisualDensity.compact,
                foregroundColor: StudioColors.cyan,
                side: BorderSide(color: StudioColors.cyan.withOpacity(0.45)),
              ),
              onPressed: () => widget.onViewFile!(item.diffFilePath),
              icon: const Icon(Icons.code_rounded, size: 15),
              label: Text('View Code (${item.diffFilePath})', style: const TextStyle(fontSize: 11.5)),
            ),
          ],
          if (item.actionType == 'open_settings' &&
              (widget.onQuickPasteKeys != null || widget.onOpenSettings != null)) ...[
            const SizedBox(height: 10),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: StudioColors.warning.withOpacity(0.10),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: StudioColors.warning.withOpacity(0.45)),
              ),
              child: Row(
                children: [
                  const Icon(Icons.vpn_key_rounded, color: StudioColors.warning, size: 18),
                  const SizedBox(width: 8),
                  const Expanded(
                    child: Text(
                      'Enter your GitHub Token & Gemini / DeepSeek API Key to unlock LLM generation and 1-tap repo push.',
                      style: TextStyle(color: StudioColors.textPrimary, fontSize: 11.5),
                    ),
                  ),
                  const SizedBox(width: 8),
                  ElevatedButton(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: StudioColors.bluePrimary,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                    ),
                    onPressed: widget.onQuickPasteKeys ?? widget.onOpenSettings,
                    child: const Text('⚙ Keys & Tokens',
                        style: TextStyle(fontWeight: FontWeight.w800, fontSize: 11.5)),
                  ),
                ],
              ),
            ),
          ],
          if (item.actionType == 'github_tracker') _buildGithubTrackerCard(item),
          _buildListenStopBar(item, isSpeaking),
        ],
      ),
    );
  }

  Widget _buildGithubTrackerCard(AgentFeedItem item) {
    final live = _ghTrackerState[item.id];
    final refreshing = _refreshingIds.contains(item.id);
    final owner = item.actionData['owner'] ?? '';
    final repo = item.actionData['repo'] ?? '';
    final repoUrl = item.actionData['repo_url'] ?? 'https://github.com/$owner/$repo';

    final liveApkName = live?['apk_name'] ?? '';
    final dataApkName = item.actionData['apk_name'] ?? '';
    final apkName = liveApkName.isNotEmpty ? liveApkName : dataApkName;

    final liveApkUrl = live?['apk_url'] ?? '';
    final dataApkUrl = item.actionData['apk_url'] ?? '';
    final releasesUrl = item.actionData['releases_url'] ?? '$repoUrl/releases';
    final apkUrl = liveApkUrl.endsWith('.apk')
        ? liveApkUrl
        : (dataApkUrl.endsWith('.apk') ? dataApkUrl : (liveApkUrl.isNotEmpty ? liveApkUrl : releasesUrl));

    final actionsUrl = (live?['actions_url']?.isNotEmpty == true ? live!['actions_url'] : item.actionData['actions_url']) ??
        '$repoUrl/actions';
    final releaseTag = (live?['release_tag']?.isNotEmpty == true ? live!['release_tag'] : item.actionData['release_tag']) ?? '';
    final rawStatus = (live?['status']?.isNotEmpty == true ? live!['status'] : item.actionData['status']) ?? 'queued';
    final conclusion = (live?['conclusion']?.isNotEmpty == true ? live!['conclusion'] : item.actionData['conclusion']) ?? '';

    final friendlyStatus = switch (rawStatus.toLowerCase()) {
      'queued' || 'triggered' || 'requested' || 'waiting' => 'Queued',
      'in_progress' => 'In Progress',
      'completed' => conclusion.isNotEmpty ? 'Completed ($conclusion)' : 'Completed',
      _ => rawStatus,
    };

    final startMs = int.tryParse(item.actionData['started_at_ms'] ?? '') ?? 0;
    final elapsedSecs = startMs > 0
        ? ((DateTime.now().millisecondsSinceEpoch - startMs) ~/ 1000).clamp(0, 3600)
        : 0;
    final mm = (elapsedSecs ~/ 60).toString().padLeft(2, '0');
    final ss = (elapsedSecs % 60).toString().padLeft(2, '0');
    final timerBadge = startMs > 0 ? ' • ⏱ $mm:$ss' : '';

    final isReady = apkName.isNotEmpty || (rawStatus == 'completed' && conclusion == 'success');
    final isFailed = rawStatus == 'completed' && conclusion.isNotEmpty && conclusion != 'success';
    final accent = isFailed
        ? StudioColors.danger
        : (isReady ? StudioColors.emerald : StudioColors.cyan);

    return Container(
      margin: const EdgeInsets.only(top: 10),
      padding: const EdgeInsets.all(11),
      decoration: BoxDecoration(
        color: accent.withOpacity(0.08),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: accent.withOpacity(0.45)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              if (!isReady && !isFailed)
                const SizedBox(
                  width: 15,
                  height: 15,
                  child: CircularProgressIndicator(strokeWidth: 2, color: StudioColors.cyan),
                )
              else
                Icon(
                  isFailed ? Icons.error_outline_rounded : Icons.android_rounded,
                  size: 17,
                  color: accent,
                ),
              const SizedBox(width: 6),
              const Expanded(
                child: Text(
                  '🏗️ GitHub Actions APK Builder',
                  style: TextStyle(
                    color: StudioColors.emerald,
                    fontWeight: FontWeight.w800,
                    fontSize: 12.5,
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                decoration: BoxDecoration(
                  color: accent.withOpacity(0.16),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  '$friendlyStatus$timerBadge',
                  style: TextStyle(
                    color: accent,
                    fontSize: 10,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            apkName.isNotEmpty
                ? 'APK Built & Published: $apkName ($releaseTag)'
                : (isFailed
                    ? 'Build finished with status: $conclusion. Inspect Actions Build logs.'
                    : 'Auto-polling GitHub Actions every 10s (Queued → In Progress → Completed)...'),
            style: const TextStyle(color: StudioColors.textMuted, fontSize: 11.5),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: apkName.isNotEmpty ? StudioColors.emerald : StudioColors.bluePrimary,
                  foregroundColor: apkName.isNotEmpty ? const Color(0xFF042F2E) : Colors.white,
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                ),
                onPressed: widget.onOpenUrl == null ? null : () => widget.onOpenUrl!(apkUrl),
                icon: Icon(
                  apkName.isNotEmpty ? Icons.download_rounded : Icons.install_mobile_rounded,
                  size: 16,
                ),
                label: Text(
                  apkName.isNotEmpty ? '⬇️ Download Built APK' : '📲 Check Releases',
                  style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 12),
                ),
              ),
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  foregroundColor: StudioColors.cyan,
                  side: BorderSide(color: StudioColors.cyan.withOpacity(0.45)),
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                ),
                onPressed: widget.onOpenUrl == null ? null : () => widget.onOpenUrl!(actionsUrl),
                icon: const Icon(Icons.build_circle_outlined, size: 15),
                label: const Text('Actions Build', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700)),
              ),
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  foregroundColor: StudioColors.textPrimary,
                  side: const BorderSide(color: Colors.white24),
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                ),
                onPressed: refreshing ? null : () => _refreshTracker(item),
                icon: refreshing
                    ? const SizedBox(
                        width: 13,
                        height: 13,
                        child: CircularProgressIndicator(strokeWidth: 2, color: StudioColors.cyan),
                      )
                    : const Icon(Icons.refresh_rounded, size: 15),
                label: Text(
                  refreshing ? 'Checking...' : 'Refresh Now',
                  style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700),
                ),
              ),
              if (widget.onDeployRailway != null && owner.isNotEmpty && repo.isNotEmpty)
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: const Color(0xFFC084FC),
                    side: BorderSide(color: const Color(0xFFC084FC).withOpacity(0.45)),
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                  ),
                  onPressed: _deployingRailway
                      ? null
                      : () async {
                          setState(() => _deployingRailway = true);
                          try {
                            await widget.onDeployRailway!(owner, repo);
                          } finally {
                            if (mounted) setState(() => _deployingRailway = false);
                          }
                        },
                  icon: _deployingRailway
                      ? const SizedBox(width: 13, height: 13, child: CircularProgressIndicator(strokeWidth: 2))
                      : const Icon(Icons.train_outlined, size: 15),
                  label: Text(
                    _deployingRailway ? 'Deploying...' : '🚄 Deploy to Railway',
                    style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}
