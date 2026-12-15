import 'package:flutter/material.dart';
import '../models/studio_models.dart';
import 'glass_widgets.dart';

class AgentFeedWorkspace extends StatefulWidget {
  final List<AgentFeedItem> feedItems;
  final bool isRunning;
  final int completedStages;
  final int totalStages;
  final String activeStatusLabel;
  final ValueChanged<String> onToggleExpanded;
  final ValueChanged<String> onQuickPrompt;

  const AgentFeedWorkspace({
    super.key,
    required this.feedItems,
    required this.isRunning,
    required this.completedStages,
    required this.totalStages,
    required this.activeStatusLabel,
    required this.onToggleExpanded,
    required this.onQuickPrompt,
  });

  @override
  State<AgentFeedWorkspace> createState() => _AgentFeedWorkspaceState();
}

class _AgentFeedWorkspaceState extends State<AgentFeedWorkspace> {
  final _scrollCtrl = ScrollController();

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
                        'Replica Autonomous Agent • Stage ${widget.completedStages}/${widget.totalStages}',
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
          child: ListView.separated(
            controller: _scrollCtrl,
            padding: const EdgeInsets.only(bottom: 12),
            itemCount: widget.feedItems.length,
            separatorBuilder: (_, __) => const SizedBox(height: 8),
            itemBuilder: (_, idx) => _buildFeedCard(widget.feedItems[idx]),
          ),
        ),
      ],
    );
  }

  Widget _buildWelcomeEmptyState() {
    const prompts = [
      'Build a clean UPI expense tracker with CSV export',
      'Clone calendly.com with SMS reminders & flat pricing',
      'Create a dark-mode habit streak & Pomodoro app',
    ];
    return ListView(
      padding: const EdgeInsets.only(bottom: 12),
      children: [
        GlassCard(
          borderColor: StudioColors.emerald.withOpacity(0.35),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Row(
                children: [
                  Icon(Icons.smart_toy_rounded, color: StudioColors.emerald, size: 20),
                  SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'AntiGem Autonomous Agent Workspace',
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
                'Pick an installed app, select a local .apk file, enter a website URL, or send a prompt below. '
                'Replica Agent executes all 11 skills automatically (Recon → Build → Brand → Deploy) and streams live tool cards here.',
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
    );
  }

  Widget _buildFeedCard(AgentFeedItem item) {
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
              if (item.expanded && item.markdown.isNotEmpty) ...[
                const Divider(color: Colors.white12, height: 14),
                MarkdownSectionView(markdown: item.markdown),
              ],
            ],
          ),
        ),
      );
    }

    // Assistant markdown reply
    return GlassCard(
      borderColor: StudioColors.cyan.withOpacity(0.42),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.auto_awesome, size: 15, color: StudioColors.cyan),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  item.title,
                  style: const TextStyle(
                    color: StudioColors.cyan,
                    fontWeight: FontWeight.w800,
                    fontSize: 12.5,
                  ),
                ),
              ),
              if (item.provider.isNotEmpty)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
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
        ],
      ),
    );
  }
}
