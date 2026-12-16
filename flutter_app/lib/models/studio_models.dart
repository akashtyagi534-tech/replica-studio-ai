class StudioVaultSettings {
  final String backendUrl;
  final String geminiKey;
  final String deepseekKey;
  final String anthropicKey;
  final String openaiKey;
  final String groqKey;
  final String preferredProvider;
  final String githubToken;
  final String githubOwner;
  final String defaultRepoName;
  final bool privateRepo;
  final String otaConfigUrl;
  final String railwayToken;
  final String googleIdToken;
  final String googleEmail;
  final String googleName;
  final String googlePhotoUrl;
  final bool githubOAuthConnected;
  final String githubOAuthClientId;

  const StudioVaultSettings({
    required this.backendUrl,
    required this.geminiKey,
    required this.deepseekKey,
    required this.anthropicKey,
    required this.openaiKey,
    required this.groqKey,
    required this.preferredProvider,
    required this.githubToken,
    required this.githubOwner,
    this.defaultRepoName = 'pulse-craft-app',
    required this.privateRepo,
    required this.otaConfigUrl,
    this.railwayToken = '',
    this.googleIdToken = '',
    this.googleEmail = '',
    this.googleName = '',
    this.googlePhotoUrl = '',
    this.githubOAuthConnected = false,
    this.githubOAuthClientId = '',
  });

  factory StudioVaultSettings.defaults() => const StudioVaultSettings(
        backendUrl: '',
        geminiKey: '',
        deepseekKey: '',
        anthropicKey: '',
        openaiKey: '',
        groqKey: '',
        preferredProvider: 'auto',
        githubToken: '',
        githubOwner: 'akashtyagi534-tech',
        defaultRepoName: 'pulse-craft-app',
        privateRepo: false,
        otaConfigUrl: '',
        railwayToken: '',
        googleIdToken: '',
        googleEmail: '',
        googleName: '',
        googlePhotoUrl: '',
        githubOAuthConnected: false,
        githubOAuthClientId: '',
      );

  StudioVaultSettings copyWith({
    String? backendUrl,
    String? geminiKey,
    String? deepseekKey,
    String? anthropicKey,
    String? openaiKey,
    String? groqKey,
    String? preferredProvider,
    String? githubToken,
    String? githubOwner,
    String? defaultRepoName,
    bool? privateRepo,
    String? otaConfigUrl,
    String? railwayToken,
    String? googleIdToken,
    String? googleEmail,
    String? googleName,
    String? googlePhotoUrl,
    bool? githubOAuthConnected,
    String? githubOAuthClientId,
  }) {
    return StudioVaultSettings(
      backendUrl: backendUrl ?? this.backendUrl,
      geminiKey: geminiKey ?? this.geminiKey,
      deepseekKey: deepseekKey ?? this.deepseekKey,
      anthropicKey: anthropicKey ?? this.anthropicKey,
      openaiKey: openaiKey ?? this.openaiKey,
      groqKey: groqKey ?? this.groqKey,
      preferredProvider: preferredProvider ?? this.preferredProvider,
      githubToken: githubToken ?? this.githubToken,
      githubOwner: githubOwner ?? this.githubOwner,
      defaultRepoName: defaultRepoName ?? this.defaultRepoName,
      privateRepo: privateRepo ?? this.privateRepo,
      otaConfigUrl: otaConfigUrl ?? this.otaConfigUrl,
      railwayToken: railwayToken ?? this.railwayToken,
      googleIdToken: googleIdToken ?? this.googleIdToken,
      googleEmail: googleEmail ?? this.googleEmail,
      googleName: googleName ?? this.googleName,
      googlePhotoUrl: googlePhotoUrl ?? this.googlePhotoUrl,
      githubOAuthConnected: githubOAuthConnected ?? this.githubOAuthConnected,
      githubOAuthClientId: githubOAuthClientId ?? this.githubOAuthClientId,
    );
  }

  Map<String, String> toAiKeysPayload() {
    final map = <String, String>{};
    if (geminiKey.trim().isNotEmpty) map['gemini'] = geminiKey.trim();
    if (deepseekKey.trim().isNotEmpty) map['deepseek'] = deepseekKey.trim();
    if (anthropicKey.trim().isNotEmpty) map['anthropic'] = anthropicKey.trim();
    if (openaiKey.trim().isNotEmpty) map['openai'] = openaiKey.trim();
    if (groqKey.trim().isNotEmpty) map['groq'] = groqKey.trim();
    return map;
  }

  int get configuredKeyCount => toAiKeysPayload().length;
  bool get hasBackendUrl => backendUrl.trim().isNotEmpty;
  bool get hasGoogleSession => googleIdToken.trim().isNotEmpty && googleEmail.trim().isNotEmpty;
  bool get hasGitHubAccess => githubToken.trim().isNotEmpty;
  bool get hasAiAccess => configuredKeyCount > 0 || hasGoogleSession;
}

class RemotePublicConfig {
  final int buildPriceInr;
  final int freeTrialBuilds;
  final int initialBalanceInr;
  final bool sandboxFreeMode;
  final String upiId;
  final String upiPayeeName;
  final String razorpayKeyId;
  final String otaBannerText;
  final String minSupportedVersion;
  final String latestVersion;
  final bool killSwitch;
  final String ownerHandle;
  final String defaultBackendUrl;
  final String githubClientId;

  const RemotePublicConfig({
    required this.buildPriceInr,
    required this.freeTrialBuilds,
    required this.initialBalanceInr,
    required this.sandboxFreeMode,
    required this.upiId,
    required this.upiPayeeName,
    required this.razorpayKeyId,
    required this.otaBannerText,
    required this.minSupportedVersion,
    required this.latestVersion,
    required this.killSwitch,
    required this.ownerHandle,
    this.defaultBackendUrl = '',
    this.githubClientId = '',
  });

  factory RemotePublicConfig.defaults() => const RemotePublicConfig(
        buildPriceInr: 10,
        freeTrialBuilds: 50,
        initialBalanceInr: 500,
        sandboxFreeMode: true,
        upiId: 'akashtyagi534@okaxis',
        upiPayeeName: 'ForgePilot AI',
        razorpayKeyId: '',
        otaBannerText: '',
        minSupportedVersion: '5.3.0',
        latestVersion: '5.3.0',
        killSwitch: false,
        ownerHandle: 'akashtyagi534-tech',
        defaultBackendUrl: '',
        githubClientId: '',
      );

  factory RemotePublicConfig.fromJson(Map<String, dynamic> json) {
    final rawPayee = (json['upi_payee_name'] ?? 'ForgePilot AI').toString().trim();
    return RemotePublicConfig(
      buildPriceInr: (json['build_price_inr'] as num?)?.toInt() ?? 10,
      freeTrialBuilds: (json['free_trial_builds'] as num?)?.toInt() ?? 50,
      initialBalanceInr: (json['initial_balance_inr'] as num?)?.toInt() ?? 500,
      sandboxFreeMode: json['sandbox_free_mode'] != false,
      upiId: (json['upi_id'] ?? 'akashtyagi534@okaxis').toString(),
      upiPayeeName: rawPayee.isEmpty || rawPayee == 'Replica Studio AI Pro' ? 'ForgePilot AI' : rawPayee,
      razorpayKeyId: (json['razorpay_key_id'] ?? '').toString(),
      otaBannerText: (json['ota_banner_text'] ?? '').toString(),
      minSupportedVersion: (json['min_supported_version'] ?? '5.3.0').toString(),
      latestVersion: (json['latest_version'] ?? '5.3.0').toString(),
      killSwitch: json['kill_switch'] == true,
      ownerHandle: (json['owner_handle'] ?? 'akashtyagi534-tech').toString(),
      defaultBackendUrl: (json['default_backend_url'] ?? '').toString(),
      githubClientId: (json['github_client_id'] ?? '').toString(),
    );
  }

  Map<String, dynamic> toJson() => {
        'build_price_inr': buildPriceInr,
        'free_trial_builds': freeTrialBuilds,
        'initial_balance_inr': initialBalanceInr,
        'sandbox_free_mode': sandboxFreeMode,
        'upi_id': upiId,
        'upi_payee_name': upiPayeeName,
        'razorpay_key_id': razorpayKeyId,
        'ota_banner_text': otaBannerText,
        'min_supported_version': minSupportedVersion,
        'latest_version': latestVersion,
        'kill_switch': killSwitch,
        'owner_handle': ownerHandle,
        'default_backend_url': defaultBackendUrl,
        'github_client_id': githubClientId,
      };
}

class UtrRequestItem {
  final String id;
  final String userId;
  final int amountInr;
  final String utrRef;
  final String status;
  final String createdAt;

  const UtrRequestItem({
    required this.id,
    required this.userId,
    required this.amountInr,
    required this.utrRef,
    required this.status,
    required this.createdAt,
  });

  factory UtrRequestItem.fromJson(Map<String, dynamic> json) => UtrRequestItem(
        id: (json['id'] ?? json['request_id'] ?? '').toString(),
        userId: (json['user_id'] ?? 'default_device').toString(),
        amountInr: (json['amount_inr'] as num?)?.toInt() ?? 0,
        utrRef: (json['utr_ref'] ?? '').toString(),
        status: (json['status'] ?? 'pending').toString(),
        createdAt: (json['created_at'] ?? '').toString(),
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'user_id': userId,
        'amount_inr': amountInr,
        'utr_ref': utrRef,
        'status': status,
        'created_at': createdAt,
      };
}

class WalletLedgerEntry {
  final int deltaInr;
  final String reason;
  final String createdAt;

  const WalletLedgerEntry({
    required this.deltaInr,
    required this.reason,
    required this.createdAt,
  });

  factory WalletLedgerEntry.fromJson(Map<String, dynamic> json) => WalletLedgerEntry(
        deltaInr: (json['delta_inr'] as num?)?.toInt() ?? 0,
        reason: (json['reason'] ?? '').toString(),
        createdAt: (json['created_at'] ?? '').toString(),
      );

  Map<String, dynamic> toJson() => {
        'delta_inr': deltaInr,
        'reason': reason,
        'created_at': createdAt,
      };
}

class WalletState {
  final String userId;
  final int balanceInr;
  final int freeTrialsLeft;
  final int totalBuilds;
  final int buildPriceInr;
  final List<String> redeemedCodes;
  final List<UtrRequestItem> utrRequests;
  final List<WalletLedgerEntry> ledger;

  const WalletState({
    required this.userId,
    required this.balanceInr,
    required this.freeTrialsLeft,
    required this.totalBuilds,
    required this.buildPriceInr,
    required this.redeemedCodes,
    required this.utrRequests,
    required this.ledger,
  });

  int get paidBuildsLeft => buildPriceInr <= 0 ? 999 : balanceInr ~/ buildPriceInr;
  int get buildsLeft => freeTrialsLeft + paidBuildsLeft;
  bool get canBuild => freeTrialsLeft > 0 || balanceInr >= buildPriceInr;
}

class InstalledAppInfo {
  final String appName;
  final String packageName;
  final String versionName;
  final int versionCode;
  final double sizeMb;
  final String sourceDir;
  final bool isSideloaded;
  final String iconBase64;

  const InstalledAppInfo({
    required this.appName,
    required this.packageName,
    required this.versionName,
    required this.versionCode,
    required this.sizeMb,
    required this.sourceDir,
    required this.isSideloaded,
    required this.iconBase64,
  });

  factory InstalledAppInfo.fromMap(Map<dynamic, dynamic> map) => InstalledAppInfo(
        appName: (map['appName'] ?? '').toString(),
        packageName: (map['packageName'] ?? '').toString(),
        versionName: (map['versionName'] ?? '1.0').toString(),
        versionCode: (map['versionCode'] as num?)?.toInt() ?? 1,
        sizeMb: (map['sizeMb'] as num?)?.toDouble() ?? 0.0,
        sourceDir: (map['sourceDir'] ?? '').toString(),
        isSideloaded: map['isSideloaded'] == true,
        iconBase64: (map['iconBase64'] ?? '').toString(),
      );
}

class AppReleaseUpdateInfo {
  final String tagName;
  final String version;
  final String releaseNotes;
  final String apkUrl;
  final String apkName;
  final int apkSizeBytes;
  final String htmlUrl;

  const AppReleaseUpdateInfo({
    required this.tagName,
    required this.version,
    required this.releaseNotes,
    required this.apkUrl,
    required this.apkName,
    required this.apkSizeBytes,
    required this.htmlUrl,
  });

  String get sizeMbLabel => apkSizeBytes > 0
      ? '${(apkSizeBytes / (1024 * 1024)).toStringAsFixed(1)} MB'
      : 'APK';
}

enum AgentFeedKind { user, thought, toolStep, assistant, warning }

class AgentFeedItem {
  final String id;
  final AgentFeedKind kind;
  final String title;
  final String subtitle;
  final String markdown;
  final String provider;
  final String status; // running | done | warning | error
  final int durationMs;
  final bool expanded;
  final String actionType; // none | open_settings | github_tracker | credential_wizard | before_after
  final Map<String, String> actionData;
  final String diffFilePath;
  final String previousContent;
  final String newContent;

  const AgentFeedItem({
    required this.id,
    required this.kind,
    required this.title,
    this.subtitle = '',
    this.markdown = '',
    this.provider = '',
    this.status = 'done',
    this.durationMs = 0,
    this.expanded = false,
    this.actionType = 'none',
    this.actionData = const {},
    this.diffFilePath = '',
    this.previousContent = '',
    this.newContent = '',
  });

  AgentFeedItem copyWith({
    String? title,
    String? subtitle,
    String? markdown,
    String? provider,
    String? status,
    int? durationMs,
    bool? expanded,
    String? actionType,
    Map<String, String>? actionData,
    String? diffFilePath,
    String? previousContent,
    String? newContent,
  }) =>
      AgentFeedItem(
        id: id,
        kind: kind,
        title: title ?? this.title,
        subtitle: subtitle ?? this.subtitle,
        markdown: markdown ?? this.markdown,
        provider: provider ?? this.provider,
        status: status ?? this.status,
        durationMs: durationMs ?? this.durationMs,
        expanded: expanded ?? this.expanded,
        actionType: actionType ?? this.actionType,
        actionData: actionData ?? this.actionData,
        diffFilePath: diffFilePath ?? this.diffFilePath,
        previousContent: previousContent ?? this.previousContent,
        newContent: newContent ?? this.newContent,
      );
}

class ApkExtractedMetadata {
  final String appName;
  final String packageName;
  final String versionName;
  final int versionCode;
  final int targetSdk;
  final List<String> activities;
  final List<String> permissions;
  final List<String> endpoints;
  final String reconSummary;

  const ApkExtractedMetadata({
    required this.appName,
    required this.packageName,
    required this.versionName,
    required this.versionCode,
    required this.targetSdk,
    required this.activities,
    required this.permissions,
    required this.endpoints,
    required this.reconSummary,
  });

  factory ApkExtractedMetadata.fromMap(Map<dynamic, dynamic> map) => ApkExtractedMetadata(
        appName: (map['appName'] ?? '').toString(),
        packageName: (map['packageName'] ?? '').toString(),
        versionName: (map['versionName'] ?? '1.0').toString(),
        versionCode: (map['versionCode'] as num?)?.toInt() ?? 1,
        targetSdk: (map['targetSdk'] as num?)?.toInt() ?? 34,
        activities: ((map['activities'] as List?) ?? const []).map((e) => e.toString()).toList(),
        permissions: ((map['permissions'] as List?) ?? const []).map((e) => e.toString()).toList(),
        endpoints: ((map['endpoints'] as List?) ?? const []).map((e) => e.toString()).toList(),
        reconSummary: (map['reconSummary'] ?? '').toString(),
      );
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

  factory BackendHealthStatus.offline([String msg = 'Standalone BYOK']) => BackendHealthStatus(
        online: false,
        version: '3.0.0',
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
