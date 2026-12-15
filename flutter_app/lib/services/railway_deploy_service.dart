import 'dart:convert';

import 'package:http/http.dart' as http;

class DetectedCredentials {
  final String? geminiKey;
  final String? deepseekKey;
  final String? anthropicKey;
  final String? openaiKey;
  final String? groqKey;
  final String? githubToken;
  final String? railwayToken;

  const DetectedCredentials({
    this.geminiKey,
    this.deepseekKey,
    this.anthropicKey,
    this.openaiKey,
    this.groqKey,
    this.githubToken,
    this.railwayToken,
  });

  bool get anyDetected =>
      geminiKey != null ||
      deepseekKey != null ||
      anthropicKey != null ||
      openaiKey != null ||
      groqKey != null ||
      githubToken != null ||
      railwayToken != null;
}

class RailwayDeployService {
  static const _ghApi = 'https://api.github.com';
  static const _railwayGql = 'https://backboard.railway.com/graphql/v2';

  static const githubCreateTokenUrl =
      'https://github.com/settings/tokens/new?scopes=repo,workflow&description=ForgePilot-AI';
  static const geminiApiKeyUrl = 'https://aistudio.google.com/apikey';
  static const deepseekApiKeyUrl = 'https://platform.deepseek.com/api_keys';
  static const railwayTokensUrl = 'https://railway.com/account/tokens';

  /// Validates GitHub PAT & auto-extracts owner login via GET /user.
  Future<({bool valid, String login, String error})> validateGitHubToken(String token) async {
    final clean = token.trim();
    if (clean.isEmpty) {
      return (valid: false, login: '', error: 'Empty token');
    }
    try {
      final res = await http
          .get(
            Uri.parse('$_ghApi/user'),
            headers: {
              'Authorization': 'Bearer $clean',
              'Accept': 'application/vnd.github+json',
              'User-Agent': 'ForgePilotAI/5.2',
            },
          )
          .timeout(const Duration(seconds: 10));
      if (res.statusCode == 200) {
        final json = jsonDecode(res.body) as Map<String, dynamic>;
        final login = (json['login'] ?? '').toString();
        return (valid: login.isNotEmpty, login: login, error: '');
      }
      return (valid: false, login: '', error: 'HTTP ${res.statusCode}');
    } catch (e) {
      return (valid: false, login: '', error: e.toString());
    }
  }

  /// Auto-detects tokens pasted into chat messages (ghp_..., github_pat_..., AIza..., sk-ant-..., gsk_..., sk-..., Railway UUID).
  DetectedCredentials detectTokensInMessage(String message) {
    final trimmed = message.trim();
    if (trimmed.isEmpty) return const DetectedCredentials();

    final ghMatch = RegExp(r'(ghp_[A-Za-z0-9_]{20,}|github_pat_[A-Za-z0-9_]{20,})').firstMatch(trimmed);
    final gemMatch = RegExp(r'(AIza[0-9A-Za-z\-_]{28,})').firstMatch(trimmed);
    final antMatch = RegExp(r'(sk-ant-[A-Za-z0-9\-_]{20,})').firstMatch(trimmed);
    final groqMatch = RegExp(r'(gsk_[A-Za-z0-9]{20,})').firstMatch(trimmed);
    final openaiProjMatch = RegExp(r'(sk-proj-[A-Za-z0-9\-_]{20,})').firstMatch(trimmed);

    String? deepseek;
    String? openai = openaiProjMatch?.group(1);
    if (openai == null && antMatch == null) {
      final skMatch = RegExp(r'\b(sk-[A-Za-z0-9]{20,})\b').firstMatch(trimmed);
      if (skMatch != null) {
        final lower = trimmed.toLowerCase();
        if (lower.contains('openai') || lower.contains('gpt')) {
          openai = skMatch.group(1);
        } else {
          deepseek = skMatch.group(1);
        }
      }
    }

    String? railway;
    final lowerMsg = trimmed.toLowerCase();
    final uuidMatch = RegExp(r'\b([0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12})\b', caseSensitive: false)
        .firstMatch(trimmed);
    if (uuidMatch != null && (lowerMsg.contains('railway') || trimmed == uuidMatch.group(1))) {
      railway = uuidMatch.group(1);
    }

    return DetectedCredentials(
      geminiKey: gemMatch?.group(1),
      deepseekKey: deepseek,
      anthropicKey: antMatch?.group(1),
      openaiKey: openai,
      groqKey: groqMatch?.group(1),
      githubToken: ghMatch?.group(1),
      railwayToken: railway,
    );
  }

  /// Provisions a Railway project + service connected to a pushed GitHub repository via GraphQL API v2.
  Future<({String projectId, String projectUrl, String serviceId, String message})> deployToRailway({
    required String railwayToken,
    required String githubOwner,
    required String repoName,
  }) async {
    final tok = railwayToken.trim();
    if (tok.isEmpty) {
      throw Exception('Railway API Token is required for 1-click cloud deploy.');
    }

    final headers = {
      'Authorization': 'Bearer $tok',
      'Content-Type': 'application/json',
      'User-Agent': 'ForgePilotAI/5.2',
    };

    // 1. Validate Railway token
    final meRes = await http
        .post(
          Uri.parse(_railwayGql),
          headers: headers,
          body: jsonEncode({'query': 'query { me { id name email } }'}),
        )
        .timeout(const Duration(seconds: 12));
    if (meRes.statusCode >= 400) {
      throw Exception('Railway auth failed (HTTP ${meRes.statusCode}): ${meRes.body}');
    }
    final meJson = jsonDecode(meRes.body) as Map<String, dynamic>;
    if (meJson['errors'] != null) {
      throw Exception('Railway token rejected: ${meJson['errors']}');
    }

    // 2. Create Railway project
    final cleanName = repoName.trim().isEmpty ? 'forgepilot-backend' : repoName.trim();
    const createProjMutation = r'''
mutation projectCreate($input: ProjectCreateInput!) {
  projectCreate(input: $input) {
    id
    name
  }
}
''';
    final projRes = await http
        .post(
          Uri.parse(_railwayGql),
          headers: headers,
          body: jsonEncode({
            'query': createProjMutation,
            'variables': {
              'input': {'name': cleanName}
            },
          }),
        )
        .timeout(const Duration(seconds: 15));
    final projJson = jsonDecode(projRes.body) as Map<String, dynamic>;
    if (projJson['errors'] != null || projJson['data']?['projectCreate'] == null) {
      throw Exception('Railway projectCreate failed: ${projJson['errors'] ?? projRes.body}');
    }
    final projId = projJson['data']['projectCreate']['id'].toString();
    final projectUrl = 'https://railway.app/project/$projId';

    // 3. Create service linked to GitHub repo
    var serviceId = '';
    try {
      const createSvcMutation = r'''
mutation serviceCreate($input: ServiceCreateInput!) {
  serviceCreate(input: $input) {
    id
    name
  }
}
''';
      final svcRes = await http
          .post(
            Uri.parse(_railwayGql),
            headers: headers,
            body: jsonEncode({
              'query': createSvcMutation,
              'variables': {
                'input': {
                  'projectId': projId,
                  'name': '$cleanName-api',
                  'source': {'repo': '$githubOwner/$cleanName'},
                }
              },
            }),
          )
          .timeout(const Duration(seconds: 15));
      final svcJson = jsonDecode(svcRes.body) as Map<String, dynamic>;
      serviceId = (svcJson['data']?['serviceCreate']?['id'] ?? '').toString();
    } catch (_) {
      // Project created even if GitHub App needs linking once in Railway dashboard
    }

    return (
      projectId: projId,
      projectUrl: projectUrl,
      serviceId: serviceId,
      message: serviceId.isNotEmpty
          ? 'Created Railway Project & linked `$githubOwner/$cleanName`!'
          : 'Created Railway Project ($cleanName). Open dashboard to confirm GitHub repo deploy.',
    );
  }
}
