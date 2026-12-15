class StudioVaultSettings {
  final String backendUrl;
  final String geminiKey;
  final String anthropicKey;
  final String openaiKey;
  final String groqKey;
  final String preferredProvider;
  final String githubToken;
  final String githubOwner;
  final bool privateRepo;

  const StudioVaultSettings({
    required this.backendUrl,
    required this.geminiKey,
    required this.anthropicKey,
    required this.openaiKey,
    required this.groqKey,
    required this.preferredProvider,
    required this.githubToken,
    required this.githubOwner,
    required this.privateRepo,
  });

  factory StudioVaultSettings.defaults() => const StudioVaultSettings(
        backendUrl: 'http://10.0.2.2:8000',
        geminiKey: '',
        anthropicKey: '',
        openaiKey: '',
        groqKey: '',
        preferredProvider: 'auto',
        githubToken: '',
        githubOwner: 'akashtyagi534-tech',
        privateRepo: false,
      );

  StudioVaultSettings copyWith({
    String? backendUrl,
    String? geminiKey,
    String? anthropicKey,
    String? openaiKey,
    String? groqKey,
    String? preferredProvider,
    String? githubToken,
    String? githubOwner,
    bool? privateRepo,
  }) {
    return StudioVaultSettings(
      backendUrl: backendUrl ?? this.backendUrl,
      geminiKey: geminiKey ?? this.geminiKey,
      anthropicKey: anthropicKey ?? this.anthropicKey,
      openaiKey: openaiKey ?? this.openaiKey,
      groqKey: groqKey ?? this.groqKey,
      preferredProvider: preferredProvider ?? this.preferredProvider,
      githubToken: githubToken ?? this.githubToken,
      githubOwner: githubOwner ?? this.githubOwner,
      privateRepo: privateRepo ?? this.privateRepo,
    );
  }

  Map<String, String> toAiKeysPayload() {
    final map = <String, String>{};
    if (geminiKey.trim().isNotEmpty) map['gemini'] = geminiKey.trim();
    if (anthropicKey.trim().isNotEmpty) map['anthropic'] = anthropicKey.trim();
    if (openaiKey.trim().isNotEmpty) map['openai'] = openaiKey.trim();
    if (groqKey.trim().isNotEmpty) map['groq'] = groqKey.trim();
    return map;
  }

  int get configuredKeyCount => toAiKeysPayload().length;
}

class SkillStageSpec {
  final int number;
  final String key;
  final String title;
  final String shortLabel;
  final String description;
  final List<String> rules;
  final List<String> artifacts;

  const SkillStageSpec({
    required this.number,
    required this.key,
    required this.title,
    required this.shortLabel,
    required this.description,
    required this.rules,
    required this.artifacts,
  });

  factory SkillStageSpec.fromJson(Map<String, dynamic> json) {
    return SkillStageSpec(
      number: (json['number'] as num?)?.toInt() ?? 1,
      key: (json['key'] ?? '').toString(),
      title: (json['title'] ?? '').toString(),
      shortLabel: (json['short_label'] ?? '').toString(),
      description: (json['description'] ?? '').toString(),
      rules: ((json['rules'] as List?) ?? const []).map((e) => e.toString()).toList(),
      artifacts: ((json['artifacts'] as List?) ?? const []).map((e) => e.toString()).toList(),
    );
  }
}

class StageExecutionResult {
  final int stageNumber;
  final String stageKey;
  final String stageTitle;
  final String status;
  final String providerUsed;
  final String modelUsed;
  final String summary;
  final String markdownOutput;
  final Map<String, dynamic> audits;
  final int durationMs;

  const StageExecutionResult({
    required this.stageNumber,
    required this.stageKey,
    required this.stageTitle,
    required this.status,
    required this.providerUsed,
    required this.modelUsed,
    required this.summary,
    required this.markdownOutput,
    required this.audits,
    required this.durationMs,
  });

  factory StageExecutionResult.fromJson(Map<String, dynamic> json) {
    final structured = (json['structured_data'] as Map<String, dynamic>?) ?? const {};
    final auditsRaw = (json['audits'] as Map<String, dynamic>?) ??
        (structured['audits'] as Map<String, dynamic>?) ??
        const {};
    return StageExecutionResult(
      stageNumber: (json['stage_number'] as num?)?.toInt() ?? 1,
      stageKey: (json['stage_key'] ?? '').toString(),
      stageTitle: (json['stage_title'] ?? '').toString(),
      status: (json['status'] ?? 'completed').toString(),
      providerUsed: (json['provider_used'] ?? 'local_pro_engine').toString(),
      modelUsed: (json['model_used'] ?? 'deterministic').toString(),
      summary: (json['summary'] ?? '').toString(),
      markdownOutput: (json['markdown_output'] ?? '').toString(),
      audits: auditsRaw,
      durationMs: (json['duration_ms'] as num?)?.toInt() ?? 0,
    );
  }
}

class GeneratedFileItem {
  final String path;
  final String content;
  final String language;
  final String stageKey;

  const GeneratedFileItem({
    required this.path,
    required this.content,
    required this.language,
    required this.stageKey,
  });

  GeneratedFileItem copyWith({String? content}) => GeneratedFileItem(
        path: path,
        content: content ?? this.content,
        language: language,
        stageKey: stageKey,
      );

  factory GeneratedFileItem.fromJson(Map<String, dynamic> json) {
    return GeneratedFileItem(
      path: (json['path'] ?? '').toString(),
      content: (json['content'] ?? '').toString(),
      language: (json['language'] ?? 'text').toString(),
      stageKey: (json['stage_key'] ?? 'build').toString(),
    );
  }

  Map<String, String> toJson() => {
        'path': path,
        'content': content,
        'language': language,
      };
}

class BackendHealthStatus {
  final bool online;
  final String version;
  final int loadedSkills;
  final List<String> activeProviders;
  final String message;

  const BackendHealthStatus({
    required this.online,
    required this.version,
    required this.loadedSkills,
    required this.activeProviders,
    required this.message,
  });

  factory BackendHealthStatus.offline([String msg = 'Offline']) => BackendHealthStatus(
        online: false,
        version: '-',
        loadedSkills: 11,
        activeProviders: const [],
        message: msg,
      );
}

const List<SkillStageSpec> kDefault11Stages = [
  SkillStageSpec(
    number: 1,
    key: 'recon',
    title: '1. Recon',
    shortLabel: 'Recon',
    description: 'Clean-room reverse engineering of screens, flows, components, data model & feature matrix.',
    rules: ['Public pages only', 'Stable screen IDs S01..SNN', 'Out-of-scope marked skip'],
    artifacts: ['replica/recon.md', 'replica/features.csv'],
  ),
  SkillStageSpec(
    number: 2,
    key: 'architect',
    title: '2. Architect',
    shortLabel: 'Architect',
    description: 'Selects stack, normalized SQL schema, and API routes mapped to user flows.',
    rules: ['Single DB + UUIDs', 'UTC timestamps & integer cents', 'Vertical slice first'],
    artifacts: ['replica/architecture.md', 'replica/schema.sql'],
  ),
  SkillStageSpec(
    number: 3,
    key: 'design',
    title: '3. Design',
    shortLabel: 'Design',
    description: 'Semantic colour roles, typography, spacing scale & WCAG AA contrast verification.',
    rules: ['Semantic tokens only', 'WCAG AA 4.5:1 body / 3:1 UI', 'Open icons & fonts'],
    artifacts: ['replica/design/tokens.json', 'replica/design/tokens.css'],
  ),
  SkillStageSpec(
    number: 4,
    key: 'build',
    title: '4. Build',
    shortLabel: 'Build',
    description: 'Clean-room interactive frontend, screens, states, and live WebView prototype.',
    rules: ['Zero borrowed assets/copy', 'Empty/loading/error states', 'Runnable web/index.html'],
    artifacts: ['web/index.html', 'replica/build-log.md'],
  ),
  SkillStageSpec(
    number: 5,
    key: 'backend',
    title: '5. Backend',
    shortLabel: 'Backend',
    description: 'FastAPI routes, auth isolation, idempotent webhooks & .env.example security checklist.',
    rules: ['Official APIs only', 'Server input validation', 'Owner-scoped DB queries'],
    artifacts: ['backend/main.py', 'backend/.env.example'],
  ),
  SkillStageSpec(
    number: 6,
    key: 'test',
    title: '6. Test',
    shortLabel: 'Test',
    description: 'Happy/edge/negative test plan, Playwright e2e spec & S1-S4 severity bug tracker.',
    rules: ['Test clone only', 'Cover mobile 390px & edge cases', 'Zero open S1/S2'],
    artifacts: ['replica/test-plan.md', 'e2e/core_flow.spec.ts'],
  ),
  SkillStageSpec(
    number: 7,
    key: 'diff',
    title: '7. Diff',
    shortLabel: 'Diff',
    description: 'Weighted parity score (must=3, should=2, could=1) & click-count behavior diff.',
    rules: ['Exclude skip/extra rows', 'Flag missing must-haves', 'Honest parity score'],
    artifacts: ['replica/parity.md'],
  ),
  SkillStageSpec(
    number: 8,
    key: 'entrepreneur',
    title: '8. Entrepreneur',
    shortLabel: 'Entrepreneur',
    description: 'Turns user friction themes into high-ROI differentiators and a sharp positioning angle.',
    rules: ['Zero fabricated quotes', 'Rank fixes by ROI', 'Clear positioning angle'],
    artifacts: ['replica/fixes.md'],
  ),
  SkillStageSpec(
    number: 9,
    key: 'brand',
    title: '9. Brand',
    shortLabel: 'Brand',
    description: 'Distinct rebrand name, trademark checks, fresh palette & zero-leftover codebase sweep.',
    rules: ['Non-confusing brand name', 'Re-verify WCAG AA', '0 hits in brand sweep'],
    artifacts: ['replica/brand.md', 'replica/brand.json'],
  ),
  SkillStageSpec(
    number: 10,
    key: 'launch',
    title: '10. Launch',
    shortLabel: 'Launch',
    description: 'Angle-first landing page, 3-tier flat pricing & store-linted Play/App Store listing.',
    rules: ['No fake social proof', 'No target name in metadata', 'Store limits enforced'],
    artifacts: ['replica/launch/listing.json', 'landing/index.html'],
  ),
  SkillStageSpec(
    number: 11,
    key: 'deploy',
    title: '11. Deploy',
    shortLabel: 'Deploy',
    description: 'Final preflight gate (parity, contrast, sweep, listing), Dockerfile & DNS go-live plan.',
    rules: ['All preflight gates green', 'Production Dockerfile ready', 'SPF/DKIM/DMARC records'],
    artifacts: ['replica/deploy.md', 'README.md'],
  ),
];
