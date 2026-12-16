import 'dart:convert';
import 'dart:typed_data';
import 'package:http/http.dart' as http;
import '../models/studio_models.dart';

class StudioApiClient {
  String _base(String rawUrl) {
    final trimmed = rawUrl.trim().replaceAll(RegExp(r'/+$'), '');
    if (trimmed.isEmpty) return 'http://10.0.2.2:8000';
    if (!trimmed.startsWith('http://') && !trimmed.startsWith('https://')) {
      return 'https://$trimmed';
    }
    return trimmed;
  }

  Map<String, String> get _jsonHeaders => const {
        'Content-Type': 'application/json',
        'Accept': 'application/json',
      };

  Map<String, String> _headersForVault(StudioVaultSettings vault) {
    final headers = <String, String>{..._jsonHeaders};
    final googleToken = vault.googleIdToken.trim();
    if (googleToken.isNotEmpty) {
      headers['Authorization'] = 'Bearer $googleToken';
    }
    return headers;
  }

  Future<BackendHealthStatus> checkHealth(String backendUrl) async {
    try {
      final uri = Uri.parse('${_base(backendUrl)}/api/health');
      final res = await http.get(uri).timeout(const Duration(seconds: 6));
      if (res.statusCode == 200) {
        final data = jsonDecode(res.body) as Map<String, dynamic>;
        final providers = ((data['active_ai_providers'] as List?) ?? const [])
            .map((e) => e.toString())
            .toList();
        return BackendHealthStatus(
          online: true,
          version: (data['version'] ?? '2.1.0').toString(),
          loadedSkills: (data['loaded_skills'] as num?)?.toInt() ?? 11,
          activeProviders: providers,
          message: 'Connected',
        );
      }
      return BackendHealthStatus.offline('HTTP ${res.statusCode}');
    } catch (e) {
      return BackendHealthStatus.offline(e.toString());
    }
  }

  Future<({String version, List<SkillStageSpec> skills})> fetchOtaManifest(String backendUrl) async {
    final uri = Uri.parse('${_base(backendUrl)}/api/ota/skills-manifest');
    final res = await http.get(uri).timeout(const Duration(seconds: 10));
    if (res.statusCode != 200) {
      throw Exception('OTA sync failed (${res.statusCode}): ${res.body}');
    }
    final data = jsonDecode(res.body) as Map<String, dynamic>;
    final list = (data['skills'] as List? ?? [])
        .whereType<Map<String, dynamic>>()
        .map(SkillStageSpec.fromJson)
        .toList();
    return (
      version: (data['manifest_version'] ?? '2.1.0').toString(),
      skills: list,
    );
  }

  Future<Map<String, dynamic>> runRecon({
    required String backendUrl,
    required String targetUrl,
    required String appIdea,
    required String repoName,
    required String platform,
    String? projectId,
  }) async {
    final uri = Uri.parse('${_base(backendUrl)}/api/recon');
    final res = await http
        .post(
          uri,
          headers: _jsonHeaders,
          body: jsonEncode({
            'project_id': projectId,
            'target_url': targetUrl.trim(),
            'app_idea': appIdea.trim(),
            'repo_name': repoName.trim(),
            'platform': platform,
          }),
        )
        .timeout(const Duration(seconds: 25));
    return _decodeOrThrow(res);
  }

  Future<Map<String, dynamic>> runStage({
    required String backendUrl,
    required int stageNumber,
    required StudioVaultSettings vault,
    String? projectId,
    required String targetUrl,
    required String appIdea,
    required String repoName,
    required String platform,
    List<GeneratedFileItem>? files,
  }) async {
    final uri = Uri.parse('${_base(backendUrl)}/api/pipeline/run-stage');
    final res = await http
        .post(
          uri,
          headers: _headersForVault(vault),
          body: jsonEncode({
            'project_id': projectId,
            'stage': stageNumber,
            'target_url': targetUrl.trim(),
            'app_idea': appIdea.trim(),
            'repo_name': repoName.trim(),
            'platform': platform,
            'ai_keys': vault.toAiKeysPayload(),
            'preferred_provider': vault.preferredProvider == 'auto' ? null : vault.preferredProvider,
            if (vault.googleIdToken.trim().isNotEmpty) 'google_id_token': vault.googleIdToken.trim(),
            if (files != null && files.isNotEmpty) 'files': files.map((f) => f.toJson()).toList(),
          }),
        )
        .timeout(const Duration(seconds: 75));
    return _decodeOrThrow(res);
  }

  Future<Map<String, dynamic>> runFullPipeline({
    required String backendUrl,
    required StudioVaultSettings vault,
    String? projectId,
    required String targetUrl,
    required String appIdea,
    required String repoName,
    required String platform,
  }) async {
    final uri = Uri.parse('${_base(backendUrl)}/api/pipeline/run-all');
    final res = await http
        .post(
          uri,
          headers: _headersForVault(vault),
          body: jsonEncode({
            'project_id': projectId,
            'target_url': targetUrl.trim(),
            'app_idea': appIdea.trim(),
            'repo_name': repoName.trim(),
            'platform': platform,
            'ai_keys': vault.toAiKeysPayload(),
            'preferred_provider': vault.preferredProvider == 'auto' ? null : vault.preferredProvider,
            if (vault.googleIdToken.trim().isNotEmpty) 'google_id_token': vault.googleIdToken.trim(),
          }),
        )
        .timeout(const Duration(seconds: 180));
    return _decodeOrThrow(res);
  }

  Future<void> saveFiles({
    required String backendUrl,
    required String projectId,
    required List<GeneratedFileItem> files,
  }) async {
    final uri = Uri.parse('${_base(backendUrl)}/api/projects/$projectId/files');
    final res = await http
        .post(
          uri,
          headers: _jsonHeaders,
          body: jsonEncode({
            'files': files.map((f) => f.toJson()).toList(),
            'stage_key': 'editor',
          }),
        )
        .timeout(const Duration(seconds: 15));
    _decodeOrThrow(res);
  }

  Future<Map<String, dynamic>> pushProjectToGitHub({
    required String backendUrl,
    required String githubToken,
    required String githubOwner,
    required String repoName,
    required bool privateRepo,
    String? projectId,
    required List<GeneratedFileItem> files,
  }) async {
    final uri = Uri.parse('${_base(backendUrl)}/api/github/push-project');
    final res = await http
        .post(
          uri,
          headers: _jsonHeaders,
          body: jsonEncode({
            'github_token': githubToken.trim(),
            'owner': githubOwner.trim().isEmpty ? 'akashtyagi534-tech' : githubOwner.trim(),
            'repo_name': repoName.trim(),
            'private': privateRepo,
            'project_id': projectId,
            'files': files.map((f) => f.toJson()).toList(),
          }),
        )
        .timeout(const Duration(seconds: 60));
    return _decodeOrThrow(res);
  }

  Future<Uint8List> exportZipBytes({
    required String backendUrl,
    required String repoName,
    String? projectId,
    required List<GeneratedFileItem> files,
  }) async {
    final uri = Uri.parse('${_base(backendUrl)}/api/project/export-zip');
    final res = await http
        .post(
          uri,
          headers: _jsonHeaders,
          body: jsonEncode({
            'project_id': projectId,
            'repo_name': repoName.trim().isEmpty ? 'forgepilot-project' : repoName.trim(),
            'files': files.map((f) => f.toJson()).toList(),
          }),
        )
        .timeout(const Duration(seconds: 30));
    if (res.statusCode != 200) {
      throw Exception('ZIP export failed (${res.statusCode}): ${res.body}');
    }
    return res.bodyBytes;
  }

  Future<Map<String, dynamic>> sendAgentChat({
    required String backendUrl,
    required String message,
    required StudioVaultSettings vault,
    String? projectId,
    required List<GeneratedFileItem> files,
  }) async {
    final uri = Uri.parse('${_base(backendUrl)}/api/agent/chat');
    final res = await http
        .post(
          uri,
          headers: _headersForVault(vault),
          body: jsonEncode({
            'project_id': projectId,
            'message': message.trim(),
            'files': files.map((f) => f.toJson()).toList(),
            'ai_keys': vault.toAiKeysPayload(),
            'preferred_provider': vault.preferredProvider == 'auto' ? null : vault.preferredProvider,
            if (vault.googleIdToken.trim().isNotEmpty) 'google_id_token': vault.googleIdToken.trim(),
          }),
        )
        .timeout(const Duration(seconds: 75));
    return _decodeOrThrow(res);
  }

  Map<String, dynamic> _decodeOrThrow(http.Response res) {
    Map<String, dynamic> parsed = const {};
    try {
      parsed = jsonDecode(res.body) as Map<String, dynamic>;
    } catch (_) {
      if (res.statusCode >= 400) {
        throw Exception('HTTP ${res.statusCode}: ${res.body}');
      }
      rethrow;
    }
    if (res.statusCode >= 400) {
      throw Exception((parsed['detail'] ?? 'Request failed (${res.statusCode})').toString());
    }
    return parsed;
  }
}
