import 'package:flutter/material.dart';

import '../models/studio_models.dart';
import '../services/railway_deploy_service.dart';
import '../services/tts_service.dart';
import 'glass_widgets.dart';

class AgentFeedWorkspace extends StatefulWidget {
  final List<AgentFeedItem> feedItems;
  final StudioVaultSettings vaultSettings;
  final String activeTargetLabel;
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
  final VoidCallback? onGoogleSignIn;
  final VoidCallback? onGitHubConnect;

  const AgentFeedWorkspace({
    super.key,
    required this.feedItems,
    required this.vaultSettings,
    this.activeTargetLabel = '',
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

  // Antigravity 2-question wizard state
  bool _wizardDismissed = false;
  int _wizardStep = 1; // 1 or 2
  int _step1Choice = 0; // 0 = Auto-Connect GitHub + Upgrade, 1 = Local Zero-Server Build Only
  int _step2Choice = 0; // 0 = Gemini/DeepSeek BYOK, 1 = BYOK + Railway 1-Click Cloud
  bool _showStageToolCards = true;

  @override
  void didUpdateWidget(covariant AgentFeedWorkspace oldWidget) {
    super.didUpdateWidget(oldWidget);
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
  }

  @override
  void dispose() {
    _scrollCtrl.dispose();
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
      setState(() => _ghTrackerState[item.id] = res);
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
        !widget.vaultSettings.hasAiAccess || !widget.vaultSettings.hasGitHubAccess;

    return ValueListenableBuilder<String?>(
      valueListenable: VoiceReadAloudService.instance.speakingItemId,
      builder: (context, speakingId, _) => ListView(
        controller: _scrollCtrl,
        padding: const EdgeInsets.only(bottom: 12),
        children: [
          if (!_wizardDismissed && hasMissingKeys) ...[
            _buildInteractiveTwoQuestionCard(),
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
    final activeStage = widget.completedStages.clamp(0, widget.totalStages);
    final statusWord = widget.isRunning ? 'Working' : (toolCount > 0 ? 'Completed' : 'Ready');
    final phaseText = widget.isRunning
        ? (widget.activeStatusLabel.isNotEmpty
            ? widget.activeStatusLabel
            : 'Stage $activeStage/${widget.totalStages}')
        : 'Stage $activeStage/${widget.totalStages} ready';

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
                '$toolCount tool calls • 2 thoughts • Active Phase: $phaseText',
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
    final hasMissingAuth =
        !widget.vaultSettings.hasAiAccess || !widget.vaultSettings.hasGitHubAccess;
    return SingleChildScrollView(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (hasMissingAuth) ...[
            _buildOneClickOAuthStartupCard(),
            const SizedBox(height: 10),
          ],
          if (!_wizardDismissed && hasMissingAuth) ...[
            _buildInteractiveTwoQuestionCard(),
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

  Widget _buildOneClickOAuthStartupCard() {
    final hasGoogle = widget.vaultSettings.hasGoogleSession;
    final hasCustomAi = widget.vaultSettings.configuredKeyCount > 0;
    final hasGitHub = widget.vaultSettings.hasGitHubAccess;

    return GlassCard(
      padding: const EdgeInsets.all(14),
      borderColor: StudioColors.cyan.withOpacity(0.45),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Row(
            children: [
              Icon(Icons.bolt_rounded, size: 18, color: StudioColors.cyan),
              SizedBox(width: 7),
              Expanded(
                child: Text(
                  '1-Click Cloud Setup — No Manual Keys Needed',
                  style: TextStyle(
                    color: StudioColors.textPrimary,
                    fontWeight: FontWeight.w800,
                    fontSize: 13.5,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          const Text(
            'Sign in with Google for Zero-Key Gemini AI generation, and connect GitHub in 1 tap for automatic repo creation & APK builds.',
            style: TextStyle(color: StudioColors.textMuted, fontSize: 12, height: 1.4),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              if (!hasGoogle && !hasCustomAi)
                ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.white,
                    foregroundColor: const Color(0xFF0F172A),
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                  ),
                  onPressed: widget.onGoogleSignIn ?? widget.onOpenSettings,
                  icon: const Icon(Icons.login_rounded, size: 17, color: Color(0xFF2563EB)),
                  label: const Text(
                    'Sign in with Google',
                    style: TextStyle(fontWeight: FontWeight.w800, fontSize: 12.5),
                  ),
                )
              else
                Chip(
                  backgroundColor: StudioColors.emerald.withOpacity(0.14),
                  side: BorderSide(color: StudioColors.emerald.withOpacity(0.4)),
                  avatar: const Icon(Icons.check_circle_rounded, size: 15, color: StudioColors.emerald),
                  label: Text(
                    hasGoogle
                        ? 'Google AI (${widget.vaultSettings.googleEmail.isNotEmpty ? widget.vaultSettings.googleEmail : "Signed In"})'
                        : 'Custom AI Active',
                    style: const TextStyle(color: StudioColors.textPrimary, fontSize: 11.5, fontWeight: FontWeight.w700),
                  ),
                ),
              if (!hasGitHub)
                ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF1F2937),
                    foregroundColor: Colors.white,
                    side: BorderSide(color: StudioColors.cyan.withOpacity(0.55)),
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                  ),
                  onPressed: widget.onGitHubConnect ?? widget.onOpenSettings,
                  icon: const Icon(Icons.hub_rounded, size: 17, color: StudioColors.cyan),
                  label: const Text(
                    'Connect GitHub (1-Tap)',
                    style: TextStyle(fontWeight: FontWeight.w800, fontSize: 12.5),
                  ),
                )
              else
                Chip(
                  backgroundColor: StudioColors.cyan.withOpacity(0.14),
                  side: BorderSide(color: StudioColors.cyan.withOpacity(0.4)),
                  avatar: const Icon(Icons.check_circle_rounded, size: 15, color: StudioColors.cyan),
                  label: Text(
                    'GitHub @${widget.vaultSettings.githubOwner.isNotEmpty ? widget.vaultSettings.githubOwner : "connected"}',
                    style: const TextStyle(color: StudioColors.textPrimary, fontSize: 11.5, fontWeight: FontWeight.w700),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }

  /// Antigravity-style "ForgePilot AI has 2 questions • 1 of 2" interactive onboarding card.
  Widget _buildInteractiveTwoQuestionCard() {
    final hasAi = widget.vaultSettings.hasAiAccess;
    final hasGh = widget.vaultSettings.hasGitHubAccess;
    final hasRailway = widget.vaultSettings.railwayToken.trim().isNotEmpty;
    final target = widget.activeTargetLabel.trim().isNotEmpty
        ? "'${widget.activeTargetLabel.trim()}'"
        : 'your workspace';

    return GlassCard(
      padding: const EdgeInsets.all(14),
      borderColor: StudioColors.borderSlate,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.help_outline_rounded, size: 18, color: StudioColors.cyan),
              const SizedBox(width: 7),
              const Expanded(
                child: Text(
                  'ForgePilot AI has 2 questions',
                  style: TextStyle(
                    color: StudioColors.textPrimary,
                    fontWeight: FontWeight.w800,
                    fontSize: 13.5,
                  ),
                ),
              ),
              Text(
                '• $_wizardStep of 2',
                style: const TextStyle(
                  color: StudioColors.cyan,
                  fontWeight: FontWeight.w700,
                  fontSize: 11.5,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          if (_wizardStep == 1) ...[
            Text(
              'Scanning $target — ${hasGh ? "GitHub (@${widget.vaultSettings.githubOwner}) connected." : "connect GitHub in 1 tap (no manual PAT required) to auto-create repos and build APKs."} I can auto-deploy your upgraded clone directly to GitHub & Railway.',
              style: const TextStyle(color: StudioColors.textMuted, fontSize: 12.5, height: 1.4),
            ),
            const SizedBox(height: 10),
            const Text(
              'Choose how to proceed:',
              style: TextStyle(color: StudioColors.textMuted, fontSize: 12),
            ),
            const SizedBox(height: 8),
            _wizardRadioTile(
              selected: _step1Choice == 0,
              label: '(Recommended) Connect GitHub (1-Tap) & Run 11-Stage Upgrade',
              onTap: () => setState(() => _step1Choice = 0),
            ),
            const SizedBox(height: 6),
            _wizardRadioTile(
              selected: _step1Choice == 1,
              label: 'Local Workspace / Export ZIP Only',
              onTap: () => setState(() => _step1Choice = 1),
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                if (!hasGh)
                  InkWell(
                    onTap: widget.onGitHubConnect ?? widget.onOpenSettings,
                    child: const Text(
                      '[⚡ Connect GitHub (1-Tap)]',
                      style: TextStyle(
                        color: StudioColors.cyan,
                        fontWeight: FontWeight.w700,
                        fontSize: 12.5,
                      ),
                    ),
                  ),
                InkWell(
                  onTap: widget.onQuickPasteKeys ?? widget.onOpenSettings,
                  child: const Text(
                    '[⚙ Advanced Vault / Custom Keys]',
                    style: TextStyle(
                      color: StudioColors.textMuted,
                      fontWeight: FontWeight.w600,
                      fontSize: 11.5,
                    ),
                  ),
                ),
              ],
            ),
          ] else ...[
            Text(
              'Select AI engine (${hasAi ? (widget.vaultSettings.hasGoogleSession ? "✅ Google AI Proxy active" : "✅ Custom AI Key active") : "Sign in with Google for Zero-Key AI"}) & optional Railway Cloud deploy (${hasRailway ? "✅ Railway ready" : "optional"}):',
              style: const TextStyle(color: StudioColors.textMuted, fontSize: 12.5, height: 1.4),
            ),
            const SizedBox(height: 10),
            _wizardRadioTile(
              selected: _step2Choice == 0,
              label: 'Google Sign-In Zero-Key Gemini AI (${hasAi ? "✅ Active" : "1-Tap Sign In"})',
              onTap: () => setState(() => _step2Choice = 0),
            ),
            const SizedBox(height: 6),
            _wizardRadioTile(
              selected: _step2Choice == 1,
              label: 'Zero-Key AI + Optional 1-Click Railway Backend Deploy',
              onTap: () => setState(() => _step2Choice = 1),
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 12,
              runSpacing: 6,
              children: [
                if (!widget.vaultSettings.hasGoogleSession)
                  InkWell(
                    onTap: widget.onGoogleSignIn ?? widget.onOpenSettings,
                    child: const Text(
                      'Sign in with Google ↗',
                      style: TextStyle(color: StudioColors.cyan, fontSize: 11.5, fontWeight: FontWeight.w800),
                    ),
                  ),
                if (widget.onOpenUrl != null)
                  InkWell(
                    onTap: () => widget.onOpenUrl!(RailwayDeployService.railwayTokensUrl),
                    child: const Text(
                      'Railway Token (Optional) ↗',
                      style: TextStyle(color: Color(0xFFC084FC), fontSize: 11.5, fontWeight: FontWeight.w700),
                    ),
                  ),
                InkWell(
                  onTap: widget.onOpenSettings,
                  child: const Text(
                    'Open Vault Settings',
                    style: TextStyle(color: StudioColors.emerald, fontSize: 11.5, fontWeight: FontWeight.w700),
                  ),
                ),
              ],
            ),
          ],
          const SizedBox(height: 12),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              TextButton(
                onPressed: () {
                  if (_wizardStep == 2) {
                    setState(() => _wizardStep = 1);
                  } else {
                    setState(() => _wizardDismissed = true);
                  }
                },
                child: Text(
                  _wizardStep == 2 ? 'Back' : 'Skip all',
                  style: const TextStyle(color: StudioColors.textMuted, fontSize: 12.5),
                ),
              ),
              const SizedBox(width: 8),
              ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: StudioColors.bluePrimary,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                ),
                onPressed: () {
                  if (_wizardStep == 1) {
                    if (_step1Choice == 0 && !hasGh && widget.onQuickPasteKeys != null) {
                      setState(() => _wizardStep = 2);
                    } else {
                      setState(() => _wizardStep = 2);
                    }
                  } else {
                    setState(() => _wizardDismissed = true);
                    if (_step2Choice == 1 && !hasRailway) {
                      widget.onOpenSettings?.call();
                    } else if (widget.activeTargetLabel.trim().isNotEmpty) {
                      widget.onRunUpgradePipeline?.call();
                    }
                  }
                },
                child: Text(
                  _wizardStep == 1 ? 'Continue Setup (1 of 2)' : 'Finish Setup (2 of 2)',
                  style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 12.5),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _wizardRadioTile({
    required bool selected,
    required String label,
    required VoidCallback onTap,
  }) {
    return InkWell(
      borderRadius: BorderRadius.circular(10),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 18,
              height: 18,
              margin: const EdgeInsets.only(top: 1),
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(
                  color: selected ? StudioColors.cyan : StudioColors.textMuted,
                  width: selected ? 2 : 1.5,
                ),
              ),
              child: selected
                  ? Center(
                      child: Container(
                        width: 8,
                        height: 8,
                        decoration: const BoxDecoration(
                          color: StudioColors.cyan,
                          shape: BoxShape.circle,
                        ),
                      ),
                    )
                  : null,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                label,
                style: TextStyle(
                  color: selected ? StudioColors.textPrimary : StudioColors.textMuted,
                  fontSize: 12.5,
                  fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                ),
              ),
            ),
          ],
        ),
      ),
    );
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
      return _buildInteractiveTwoQuestionCard();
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
                  (widget.onGoogleSignIn != null ||
                      widget.onGitHubConnect != null ||
                      widget.onOpenSettings != null)) ...[
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    if (!widget.vaultSettings.hasAiAccess && widget.onGoogleSignIn != null)
                      ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: Colors.white,
                          foregroundColor: const Color(0xFF0F172A),
                          visualDensity: VisualDensity.compact,
                        ),
                        onPressed: widget.onGoogleSignIn,
                        icon: const Icon(Icons.login_rounded, size: 15, color: Color(0xFF2563EB)),
                        label: const Text('Sign in with Google',
                            style: TextStyle(fontWeight: FontWeight.w800, fontSize: 11.5)),
                      ),
                    if (!widget.vaultSettings.hasGitHubAccess && widget.onGitHubConnect != null)
                      ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: StudioColors.bluePrimary,
                          foregroundColor: Colors.white,
                          visualDensity: VisualDensity.compact,
                        ),
                        onPressed: widget.onGitHubConnect,
                        icon: const Icon(Icons.hub_rounded, size: 15),
                        label: const Text('Connect GitHub (1-Tap)',
                            style: TextStyle(fontWeight: FontWeight.w800, fontSize: 11.5)),
                      ),
                    if (widget.onOpenSettings != null)
                      OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          foregroundColor: StudioColors.cyan,
                          side: BorderSide(color: StudioColors.cyan.withOpacity(0.45)),
                          visualDensity: VisualDensity.compact,
                        ),
                        onPressed: widget.onOpenSettings,
                        icon: const Icon(Icons.settings_rounded, size: 14),
                        label: const Text('Vault', style: TextStyle(fontSize: 11.5)),
                      ),
                  ],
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
              (widget.onGoogleSignIn != null ||
                  widget.onGitHubConnect != null ||
                  widget.onOpenSettings != null)) ...[
            const SizedBox(height: 10),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: StudioColors.warning.withOpacity(0.10),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: StudioColors.warning.withOpacity(0.45)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Row(
                    children: [
                      Icon(Icons.bolt_rounded, color: StudioColors.warning, size: 18),
                      SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Connect Google Sign-In for Zero-Key AI or GitHub OAuth for 1-Tap Repo Push.',
                          style: TextStyle(color: StudioColors.textPrimary, fontSize: 11.5),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      if (!widget.vaultSettings.hasAiAccess && widget.onGoogleSignIn != null)
                        ElevatedButton.icon(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: Colors.white,
                            foregroundColor: const Color(0xFF0F172A),
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                          ),
                          onPressed: widget.onGoogleSignIn,
                          icon: const Icon(Icons.login_rounded, size: 15, color: Color(0xFF2563EB)),
                          label: const Text('Sign in with Google',
                              style: TextStyle(fontWeight: FontWeight.w800, fontSize: 11.5)),
                        ),
                      if (!widget.vaultSettings.hasGitHubAccess && widget.onGitHubConnect != null)
                        ElevatedButton.icon(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: StudioColors.bluePrimary,
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                          ),
                          onPressed: widget.onGitHubConnect,
                          icon: const Icon(Icons.hub_rounded, size: 15),
                          label: const Text('Connect GitHub (1-Tap)',
                              style: TextStyle(fontWeight: FontWeight.w800, fontSize: 11.5)),
                        ),
                      if (widget.onOpenSettings != null)
                        OutlinedButton(
                          style: OutlinedButton.styleFrom(
                            foregroundColor: StudioColors.cyan,
                            side: BorderSide(color: StudioColors.cyan.withOpacity(0.45)),
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                          ),
                          onPressed: widget.onOpenSettings,
                          child: const Text('⚙️ Vault / Custom Keys',
                              style: TextStyle(fontWeight: FontWeight.w700, fontSize: 11.5)),
                        ),
                    ],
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
    final repoUrl = item.actionData['repo_url'] ?? '';
    final actionsUrl = live?['actions_url'] ?? item.actionData['actions_url'] ?? '$repoUrl/actions';
    final releasesUrl = item.actionData['releases_url'] ?? '$repoUrl/releases';
    final apkUrl = live?['apk_url']?.isNotEmpty == true ? live!['apk_url']! : releasesUrl;
    final apkName = live?['apk_name'] ?? '';
    final releaseTag = live?['release_tag'] ?? '';
    final status = live?['status'] ?? 'triggered';
    final conclusion = live?['conclusion'] ?? '';

    final statusLabel = conclusion.isNotEmpty ? '$status ($conclusion)' : status;
    final isReady = apkName.isNotEmpty || conclusion == 'success';

    return Container(
      margin: const EdgeInsets.only(top: 10),
      padding: const EdgeInsets.all(11),
      decoration: BoxDecoration(
        color: StudioColors.emerald.withOpacity(0.08),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: StudioColors.emerald.withOpacity(0.45)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.android_rounded, size: 17, color: StudioColors.emerald),
              const SizedBox(width: 6),
              const Expanded(
                child: Text(
                  '📲 Track GitHub Actions APK Build',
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
                  color: (isReady ? StudioColors.emerald : StudioColors.cyan).withOpacity(0.16),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  statusLabel,
                  style: TextStyle(
                    color: isReady ? StudioColors.emerald : StudioColors.cyan,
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
                ? 'Ready: $apkName ($releaseTag)'
                : 'GitHub Actions compiles your APK in ~3 min. Refresh or open Releases below:',
            style: const TextStyle(color: StudioColors.textMuted, fontSize: 11.5),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: StudioColors.emerald,
                  foregroundColor: const Color(0xFF042F2E),
                  padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
                ),
                onPressed: widget.onOpenUrl == null ? null : () => widget.onOpenUrl!(apkUrl),
                icon: const Icon(Icons.install_mobile_rounded, size: 16),
                label: Text(
                  apkName.isNotEmpty ? '📲 Download $apkName' : '📲 Check / Download Built APK',
                  style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 11.5),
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
                  refreshing ? 'Checking...' : 'Refresh Status',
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
