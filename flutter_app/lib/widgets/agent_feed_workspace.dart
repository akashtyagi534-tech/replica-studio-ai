import 'package:flutter/material.dart';

import '../models/studio_models.dart';
import '../services/railway_deploy_service.dart';
import '../services/tts_service.dart';
import 'glass_widgets.dart';

class AgentFeedWorkspace extends StatefulWidget {
  final List<AgentFeedItem> feedItems;
  final StudioVaultSettings vaultSettings;
  final bool isRunning;
  final int completedStages;
  final int totalStages;
  final String activeStatusLabel;
  final ValueChanged<String> onToggleExpanded;
  final ValueChanged<String> onQuickPrompt;
  final VoidCallback? onOpenSettings;
  final Future<void> Function(String url)? onOpenUrl;
  final ValueChanged<String>? onViewFile;
  final Future<Map<String, String>> Function(String owner, String repo)? onRefreshGithubBuild;
  final Future<void> Function(String owner, String repo)? onDeployRailway;

  const AgentFeedWorkspace({
    super.key,
    required this.feedItems,
    required this.vaultSettings,
    required this.isRunning,
    required this.completedStages,
    required this.totalStages,
    required this.activeStatusLabel,
    required this.onToggleExpanded,
    required this.onQuickPrompt,
    this.onOpenSettings,
    this.onOpenUrl,
    this.onViewFile,
    this.onRefreshGithubBuild,
    this.onDeployRailway,
  });

  @override
  State<AgentFeedWorkspace> createState() => _AgentFeedWorkspaceState();
}

class _AgentFeedWorkspaceState extends State<AgentFeedWorkspace> {
  final _scrollCtrl = ScrollController();
  final Map<String, Map<String, String>> _ghTrackerState = {};
  final Set<String> _refreshingIds = {};
  bool _deployingRailway = false;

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

    final progress = (widget.completedStages / widget.totalStages.clamp(1, 11)).clamp(0.04, 1.0);
    return Column(
      children: [
        if (widget.isRunning) ...[
          GlassCard(
            padding: const EdgeInsets.all(10),
            borderColor: StudioColors.cyan.withOpacity(0.55),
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
                        'ForgePilot Autonomous Agent • Stage ${widget.completedStages}/${widget.totalStages}',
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
                if (widget.activeStatusLabel.isNotEmpty) ...[
                  const SizedBox(height: 5),
                  Text(
                    widget.activeStatusLabel,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: StudioColors.textMuted, fontSize: 11.5),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 8),
        ],
        Expanded(
          child: ValueListenableBuilder<String?>(
            valueListenable: VoiceReadAloudService.instance.speakingItemId,
            builder: (context, speakingId, _) => ListView.separated(
              controller: _scrollCtrl,
              padding: const EdgeInsets.only(bottom: 12),
              itemCount: widget.feedItems.length,
              separatorBuilder: (_, __) => const SizedBox(height: 8),
              itemBuilder: (_, idx) => _buildFeedCard(widget.feedItems[idx], speakingId),
            ),
          ),
        ),
      ],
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
          _buildCredentialWizardCard(itemId: 'welcome_wizard', isSpeaking: false, standalone: true),
          const SizedBox(height: 10),
          GlassCard(
            borderColor: StudioColors.emerald.withOpacity(0.35),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Row(
                  children: [
                    ForgePilotLogoMark(size: 22),
                    SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'ForgePilot AI Agent Workspace',
                        style: TextStyle(
                          color: StudioColors.textPrimary,
                          fontWeight: FontWeight.w800,
                          fontSize: 15,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                const Text(
                  'Pick an installed app, select a local .apk file, enter a website URL, or paste your API/GitHub tokens below. '
                  'ForgePilot Agent executes all 11 skills automatically (Recon → Build → Entrepreneur Upgrades → Brand → Deploy) and posts Before vs After comparisons + live APK build trackers.',
                  style: TextStyle(color: StudioColors.textMuted, fontSize: 12.5, height: 1.45),
                ),
                const SizedBox(height: 12),
                const Text(
                  'Try a 1-tap prompt:',
                  style: TextStyle(color: StudioColors.cyan, fontWeight: FontWeight.w700, fontSize: 12),
                ),
                const SizedBox(height: 8),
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
                          color: Colors.white.withOpacity(0.04),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: Colors.white.withOpacity(0.09)),
                        ),
                        child: Row(
                          children: [
                            const Icon(Icons.bolt_rounded, size: 15, color: StudioColors.emerald),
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

  Widget _buildSpeakChip(AgentFeedItem item, bool isSpeaking) {
    final speechText = item.markdown.isNotEmpty ? item.markdown : '${item.title}. ${item.subtitle}';
    return InkWell(
      borderRadius: BorderRadius.circular(999),
      onTap: () => VoiceReadAloudService.instance.toggleSpeak(item.id, speechText),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(
          color: isSpeaking
              ? StudioColors.danger.withOpacity(0.18)
              : StudioColors.cyan.withOpacity(0.12),
          borderRadius: BorderRadius.circular(999),
          border: Border.all(
            color: isSpeaking
                ? StudioColors.danger.withOpacity(0.55)
                : StudioColors.cyan.withOpacity(0.35),
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              isSpeaking ? Icons.stop_rounded : Icons.volume_up_rounded,
              size: 13,
              color: isSpeaking ? StudioColors.danger : StudioColors.cyan,
            ),
            const SizedBox(width: 4),
            Text(
              isSpeaking ? 'Stop' : 'Listen',
              style: TextStyle(
                color: isSpeaking ? StudioColors.danger : StudioColors.cyan,
                fontSize: 10.5,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildCredentialWizardCard({
    required String itemId,
    required bool isSpeaking,
    bool standalone = false,
  }) {
    final hasAi = widget.vaultSettings.configuredKeyCount > 0;
    final hasGh = widget.vaultSettings.githubToken.trim().isNotEmpty;
    final hasRailway = widget.vaultSettings.railwayToken.trim().isNotEmpty;

    if (standalone && hasAi && hasGh) {
      return const SizedBox.shrink();
    }

    Widget credRow({
      required String title,
      required String statusText,
      required bool ok,
      required String linkLabel,
      required String linkUrl,
    }) {
      return Container(
        margin: const EdgeInsets.only(bottom: 7),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(
          color: (ok ? StudioColors.emerald : StudioColors.warning).withOpacity(0.08),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: (ok ? StudioColors.emerald : StudioColors.warning).withOpacity(0.35),
          ),
        ),
        child: Row(
          children: [
            Icon(
              ok ? Icons.check_circle_rounded : Icons.vpn_key_rounded,
              size: 16,
              color: ok ? StudioColors.emerald : StudioColors.warning,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: const TextStyle(color: StudioColors.textPrimary, fontWeight: FontWeight.w700, fontSize: 12),
                  ),
                  Text(
                    statusText,
                    style: TextStyle(
                      color: ok ? const Color(0xFF6EE7B7) : StudioColors.textMuted,
                      fontSize: 11,
                    ),
                  ),
                ],
              ),
            ),
            if (widget.onOpenUrl != null)
              TextButton(
                style: TextButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  foregroundColor: StudioColors.cyan,
                ),
                onPressed: () => widget.onOpenUrl!(linkUrl),
                child: Text(linkLabel, style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700)),
              ),
          ],
        ),
      );
    }

    return GlassCard(
      borderColor: StudioColors.cyan.withOpacity(0.45),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.auto_fix_high_rounded, size: 17, color: StudioColors.cyan),
              const SizedBox(width: 7),
              const Expanded(
                child: Text(
                  'Quick Credentials Setup (Paste Any Token Below!)',
                  style: TextStyle(color: StudioColors.cyan, fontWeight: FontWeight.w800, fontSize: 12.5),
                ),
              ),
              if (widget.onOpenSettings != null)
                TextButton.icon(
                  style: TextButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    foregroundColor: StudioColors.emerald,
                  ),
                  onPressed: widget.onOpenSettings,
                  icon: const Icon(Icons.settings_rounded, size: 14),
                  label: const Text('Vault', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700)),
                ),
            ],
          ),
          const SizedBox(height: 6),
          const Text(
            'Tip: Paste `ghp_...`, `AIza...`, `sk-...`, or Railway UUID tokens directly into the bottom chat box and I will save & verify them automatically.',
            style: TextStyle(color: StudioColors.textMuted, fontSize: 11.5, height: 1.35),
          ),
          const SizedBox(height: 8),
          credRow(
            title: '1) Free Gemini or DeepSeek API Key',
            statusText: hasAi ? '✅ ${widget.vaultSettings.configuredKeyCount} AI provider(s) active' : 'Missing — needed for live custom AI code',
            ok: hasAi,
            linkLabel: 'Get Free Key ↗',
            linkUrl: RailwayDeployService.geminiApiKeyUrl,
          ),
          credRow(
            title: '2) GitHub Token (repo + workflow)',
            statusText: hasGh ? '✅ Connected (@${widget.vaultSettings.githubOwner})' : 'Missing — needed for 1-tap APK build & push',
            ok: hasGh,
            linkLabel: 'Create Token ↗',
            linkUrl: RailwayDeployService.githubCreateTokenUrl,
          ),
          credRow(
            title: '3) Railway API Token (Optional)',
            statusText: hasRailway ? '✅ Railway token saved for 1-click deploy' : 'Optional — 1-click cloud FastAPI deployment',
            ok: hasRailway,
            linkLabel: 'Get Railway Token ↗',
            linkUrl: RailwayDeployService.railwayTokensUrl,
          ),
        ],
      ),
    );
  }

  Widget _buildFeedCard(AgentFeedItem item, String? speakingId) {
    final isSpeaking = speakingId == item.id;

    if (item.actionType == 'credential_wizard') {
      return _buildCredentialWizardCard(itemId: item.id, isSpeaking: isSpeaking);
    }

    if (item.kind == AgentFeedKind.user) {
      return Align(
        alignment: Alignment.centerRight,
        child: Container(
          constraints: const BoxConstraints(maxWidth: 320),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: [
                StudioColors.emerald.withOpacity(0.24),
                StudioColors.cyan.withOpacity(0.18),
              ],
            ),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: StudioColors.emerald.withOpacity(0.45)),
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
            color: StudioColors.glassSurface.withOpacity(0.9),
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
              if (item.actionType == 'open_settings' && widget.onOpenSettings != null) ...[
                const SizedBox(height: 8),
                ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: StudioColors.warning,
                    foregroundColor: const Color(0xFF042F2E),
                    visualDensity: VisualDensity.compact,
                  ),
                  onPressed: widget.onOpenSettings,
                  icon: const Icon(Icons.settings_rounded, size: 15),
                  label: const Text('⚙️ Add Keys Now', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 12)),
                ),
              ],
            ],
          ),
        ),
      );
    }

    final isBeforeAfter = item.actionType == 'before_after';
    return GlassCard(
      borderColor: (isBeforeAfter ? StudioColors.emerald : StudioColors.cyan).withOpacity(0.45),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              isBeforeAfter
                  ? const Icon(Icons.bolt_rounded, size: 17, color: StudioColors.emerald)
                  : const ForgePilotLogoMark(size: 16),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  item.title,
                  style: TextStyle(
                    color: isBeforeAfter ? StudioColors.emerald : StudioColors.cyan,
                    fontWeight: FontWeight.w800,
                    fontSize: 12.5,
                  ),
                ),
              ),
              _buildSpeakChip(item, isSpeaking),
              if (item.provider.isNotEmpty) ...[
                const SizedBox(width: 6),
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
          if (item.actionType == 'open_settings' && widget.onOpenSettings != null) ...[
            const SizedBox(height: 10),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: StudioColors.warning.withOpacity(0.1),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: StudioColors.warning.withOpacity(0.45)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Icon(Icons.key_rounded, color: StudioColors.warning, size: 18),
                      const SizedBox(width: 8),
                      const Expanded(
                        child: Text(
                          'Add Gemini/DeepSeek, GitHub Token, or Railway Token to unlock live AI & 1-click deploys.',
                          style: TextStyle(color: StudioColors.textPrimary, fontSize: 11.5),
                        ),
                      ),
                      const SizedBox(width: 8),
                      ElevatedButton(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: StudioColors.warning,
                          foregroundColor: const Color(0xFF042F2E),
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                        ),
                        onPressed: widget.onOpenSettings,
                        child: const Text('⚙️ Add Keys Now', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 11.5)),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
          if (item.actionType == 'github_tracker') _buildGithubTrackerCard(item),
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
