import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/studio_models.dart';

class VaultStorage {
  static const _kBackendUrl = 'vault_backend_url';
  static const _kGeminiKey = 'vault_gemini_key';
  static const _kDeepseekKey = 'vault_deepseek_key';
  static const _kAnthropicKey = 'vault_anthropic_key';
  static const _kOpenAiKey = 'vault_openai_key';
  static const _kGroqKey = 'vault_groq_key';
  static const _kPreferredProvider = 'vault_preferred_provider';
  static const _kGithubToken = 'vault_github_token';
  static const _kGithubOwner = 'vault_github_owner';
  static const _kDefaultRepoName = 'vault_default_repo_name';
  static const _kPrivateRepo = 'vault_private_repo';
  static const _kOtaConfigUrl = 'vault_ota_config_url';
  static const _kRailwayToken = 'vault_railway_token';
  static const _kGoogleIdToken = 'vault_google_id_token';
  static const _kGoogleEmail = 'vault_google_email';
  static const _kGoogleName = 'vault_google_name';
  static const _kGooglePhotoUrl = 'vault_google_photo_url';
  static const _kGithubOAuthConnected = 'vault_github_oauth_connected';
  static const _kGithubOAuthClientId = 'vault_github_oauth_client_id';
  static const _kOtaManifest = 'vault_ota_manifest_json';

  Future<StudioVaultSettings> loadSettings() async {
    final prefs = await SharedPreferences.getInstance();
    final defaults = StudioVaultSettings.defaults();
    return StudioVaultSettings(
      backendUrl: prefs.getString(_kBackendUrl) ?? defaults.backendUrl,
      geminiKey: prefs.getString(_kGeminiKey) ?? '',
      deepseekKey: prefs.getString(_kDeepseekKey) ?? '',
      anthropicKey: prefs.getString(_kAnthropicKey) ?? '',
      openaiKey: prefs.getString(_kOpenAiKey) ?? '',
      groqKey: prefs.getString(_kGroqKey) ?? '',
      preferredProvider: prefs.getString(_kPreferredProvider) ?? 'auto',
      githubToken: prefs.getString(_kGithubToken) ?? '',
      githubOwner: prefs.getString(_kGithubOwner) ?? defaults.githubOwner,
      defaultRepoName: prefs.getString(_kDefaultRepoName) ?? defaults.defaultRepoName,
      privateRepo: prefs.getBool(_kPrivateRepo) ?? false,
      otaConfigUrl: prefs.getString(_kOtaConfigUrl) ?? '',
      railwayToken: prefs.getString(_kRailwayToken) ?? '',
      googleIdToken: prefs.getString(_kGoogleIdToken) ?? '',
      googleEmail: prefs.getString(_kGoogleEmail) ?? '',
      googleName: prefs.getString(_kGoogleName) ?? '',
      googlePhotoUrl: prefs.getString(_kGooglePhotoUrl) ?? '',
      githubOAuthConnected: prefs.getBool(_kGithubOAuthConnected) ?? false,
      githubOAuthClientId: prefs.getString(_kGithubOAuthClientId) ?? '',
    );
  }

  Future<void> saveSettings(StudioVaultSettings settings) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kBackendUrl, settings.backendUrl.trim());
    await prefs.setString(_kGeminiKey, settings.geminiKey.trim());
    await prefs.setString(_kDeepseekKey, settings.deepseekKey.trim());
    await prefs.setString(_kAnthropicKey, settings.anthropicKey.trim());
    await prefs.setString(_kOpenAiKey, settings.openaiKey.trim());
    await prefs.setString(_kGroqKey, settings.groqKey.trim());
    await prefs.setString(_kPreferredProvider, settings.preferredProvider);
    await prefs.setString(_kGithubToken, settings.githubToken.trim());
    await prefs.setString(
      _kGithubOwner,
      settings.githubOwner.trim().isEmpty ? 'akashtyagi534-tech' : settings.githubOwner.trim(),
    );
    await prefs.setString(
      _kDefaultRepoName,
      settings.defaultRepoName.trim().isEmpty ? 'pulse-craft-app' : settings.defaultRepoName.trim(),
    );
    await prefs.setBool(_kPrivateRepo, settings.privateRepo);
    await prefs.setString(_kOtaConfigUrl, settings.otaConfigUrl.trim());
    await prefs.setString(_kRailwayToken, settings.railwayToken.trim());
    await prefs.setString(_kGoogleIdToken, settings.googleIdToken.trim());
    await prefs.setString(_kGoogleEmail, settings.googleEmail.trim());
    await prefs.setString(_kGoogleName, settings.googleName.trim());
    await prefs.setString(_kGooglePhotoUrl, settings.googlePhotoUrl.trim());
    await prefs.setBool(_kGithubOAuthConnected, settings.githubOAuthConnected);
    await prefs.setString(_kGithubOAuthClientId, settings.githubOAuthClientId.trim());
  }

  Future<void> saveOtaSkills(List<SkillStageSpec> skills, String version) async {
    final prefs = await SharedPreferences.getInstance();
    final payload = {
      'version': version,
      'skills': skills
          .map((s) => {
                'number': s.number,
                'key': s.key,
                'title': s.title,
                'short_label': s.shortLabel,
                'description': s.description,
                'rules': s.rules,
                'artifacts': s.artifacts,
              })
          .toList(),
    };
    await prefs.setString(_kOtaManifest, jsonEncode(payload));
  }

  Future<({String version, List<SkillStageSpec> skills})?> loadOtaSkills() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_kOtaManifest);
    if (raw == null || raw.isEmpty) return null;
    try {
      final decoded = jsonDecode(raw) as Map<String, dynamic>;
      final list = (decoded['skills'] as List? ?? [])
          .whereType<Map<String, dynamic>>()
          .map(SkillStageSpec.fromJson)
          .toList();
      if (list.isEmpty) return null;
      return (version: (decoded['version'] ?? '3.0.0').toString(), skills: list);
    } catch (_) {
      return null;
    }
  }
}
