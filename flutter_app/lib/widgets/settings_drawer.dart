import 'package:flutter/material.dart';
import '../models/studio_models.dart';
import '../services/railway_deploy_service.dart';
import 'glass_widgets.dart';

class VaultSettingsDrawer extends StatefulWidget {
  final StudioVaultSettings initialSettings;
  final String otaVersion;
  final Future<void> Function(StudioVaultSettings updated) onSave;
  final Future<void> Function(String backendUrl) onSyncOta;
  final Future<void> Function()? onCheckAppUpdate;
  final VoidCallback onOpenAdminPanel;

  const VaultSettingsDrawer({
    super.key,
    required this.initialSettings,
    required this.otaVersion,
    required this.onSave,
    required this.onSyncOta,
    this.onCheckAppUpdate,
    required this.onOpenAdminPanel,
  });

  @override
  State<VaultSettingsDrawer> createState() => _VaultSettingsDrawerState();
}

class _VaultSettingsDrawerState extends State<VaultSettingsDrawer> {
  late final TextEditingController _backendCtrl;
  late final TextEditingController _geminiCtrl;
  late final TextEditingController _deepseekCtrl;
  late final TextEditingController _anthropicCtrl;
  late final TextEditingController _openaiCtrl;
  late final TextEditingController _groqCtrl;
  late final TextEditingController _ghTokenCtrl;
  late final TextEditingController _ghOwnerCtrl;
  late final TextEditingController _otaUrlCtrl;
  late final TextEditingController _railwayCtrl;
  late String _preferredProvider;
  late bool _privateRepo;
  bool _saving = false;
  bool _syncing = false;
  bool _checkingApk = false;
  bool _verifyingGh = false;
  bool _obscureKeys = true;
  String? _ghVerifyStatus;

  @override
  void initState() {
    super.initState();
    final s = widget.initialSettings;
    _backendCtrl = TextEditingController(text: s.backendUrl);
    _geminiCtrl = TextEditingController(text: s.geminiKey);
    _deepseekCtrl = TextEditingController(text: s.deepseekKey);
    _anthropicCtrl = TextEditingController(text: s.anthropicKey);
    _openaiCtrl = TextEditingController(text: s.openaiKey);
    _groqCtrl = TextEditingController(text: s.groqKey);
    _ghTokenCtrl = TextEditingController(text: s.githubToken);
    _ghOwnerCtrl = TextEditingController(text: s.githubOwner);
    _otaUrlCtrl = TextEditingController(text: s.otaConfigUrl);
    _railwayCtrl = TextEditingController(text: s.railwayToken);
    _preferredProvider = s.preferredProvider;
    _privateRepo = s.privateRepo;
  }

  @override
  void dispose() {
    _backendCtrl.dispose();
    _geminiCtrl.dispose();
    _deepseekCtrl.dispose();
    _anthropicCtrl.dispose();
    _openaiCtrl.dispose();
    _groqCtrl.dispose();
    _ghTokenCtrl.dispose();
    _ghOwnerCtrl.dispose();
    _otaUrlCtrl.dispose();
    _railwayCtrl.dispose();
    super.dispose();
  }

  StudioVaultSettings _buildUpdated() => StudioVaultSettings(
        backendUrl: _backendCtrl.text.trim(),
        geminiKey: _geminiCtrl.text.trim(),
        deepseekKey: _deepseekCtrl.text.trim(),
        anthropicKey: _anthropicCtrl.text.trim(),
        openaiKey: _openaiCtrl.text.trim(),
        groqKey: _groqCtrl.text.trim(),
        preferredProvider: _preferredProvider,
        githubToken: _ghTokenCtrl.text.trim(),
        githubOwner: _ghOwnerCtrl.text.trim().isEmpty
            ? 'akashtyagi534-tech'
            : _ghOwnerCtrl.text.trim(),
        privateRepo: _privateRepo,
        otaConfigUrl: _otaUrlCtrl.text.trim(),
        railwayToken: _railwayCtrl.text.trim(),
      );

  Future<void> _verifyGithubToken() async {
    setState(() {
      _verifyingGh = true;
      _ghVerifyStatus = null;
    });
    final res = await RailwayDeployService().validateGitHubToken(_ghTokenCtrl.text);
    if (!mounted) return;
    setState(() {
      _verifyingGh = false;
      if (res.valid) {
        _ghOwnerCtrl.text = res.login;
        _ghVerifyStatus = 'Verified GitHub user @${res.login}';
      } else {
        _ghVerifyStatus = 'Verification failed (${res.error})';
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return Drawer(
      width: 344,
      backgroundColor: StudioColors.navyBg,
      child: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 12, 8),
              child: Row(
                children: [
                  const Icon(Icons.shield_outlined, color: StudioColors.emerald),
                  const SizedBox(width: 8),
                  const Expanded(
                    child: Text(
                      'BYOK & Backend Vault',
                      style: TextStyle(
                        color: StudioColors.textPrimary,
                        fontWeight: FontWeight.w700,
                        fontSize: 16,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: _obscureKeys ? 'Show keys' : 'Hide keys',
                    icon: Icon(
                      _obscureKeys ? Icons.visibility_outlined : Icons.visibility_off_outlined,
                      color: StudioColors.textMuted,
                    ),
                    onPressed: () => setState(() => _obscureKeys = !_obscureKeys),
                  ),
                ],
              ),
            ),
            const Divider(color: Colors.white12, height: 1),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  const Text(
                    'Zero-Server BYOK Keys (Runs Directly on Phone)',
                    style: TextStyle(
                      color: StudioColors.cyan,
                      fontWeight: FontWeight.w700,
                      fontSize: 12,
                    ),
                  ),
                  const SizedBox(height: 8),
                  DropdownButtonFormField<String>(
                    value: _preferredProvider,
                    isExpanded: true,
                    dropdownColor: StudioColors.glassSurfaceAlt,
                    decoration: _inputDeco('Primary AI Provider', Icons.route_outlined),
                    items: const [
                      DropdownMenuItem(
                        value: 'auto',
                        child: Text(
                          'Auto Fallback (Gemini → DeepSeek → Claude → OpenAI → Groq)',
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      DropdownMenuItem(value: 'gemini', child: Text('Gemini 2.5 Flash / Pro first')),
                      DropdownMenuItem(value: 'deepseek', child: Text('DeepSeek Chat first')),
                      DropdownMenuItem(value: 'anthropic', child: Text('Anthropic Claude first')),
                      DropdownMenuItem(value: 'openai', child: Text('OpenAI GPT-4o first')),
                      DropdownMenuItem(value: 'groq', child: Text('Groq Llama 3.3 first')),
                    ],
                    onChanged: (v) => setState(() => _preferredProvider = v ?? 'auto'),
                  ),
                  const SizedBox(height: 10),
                  _field(
                    controller: _geminiCtrl,
                    label: 'Free Gemini API Key',
                    hint: 'AIza...',
                    icon: Icons.auto_awesome_outlined,
                    obscure: _obscureKeys,
                  ),
                  const SizedBox(height: 10),
                  _field(
                    controller: _deepseekCtrl,
                    label: 'DeepSeek API Key',
                    hint: 'sk-...',
                    icon: Icons.hub_outlined,
                    obscure: _obscureKeys,
                  ),
                  const SizedBox(height: 10),
                  _field(
                    controller: _anthropicCtrl,
                    label: 'Anthropic Claude API Key',
                    hint: 'sk-ant-...',
                    icon: Icons.psychology_outlined,
                    obscure: _obscureKeys,
                  ),
                  const SizedBox(height: 10),
                  _field(
                    controller: _openaiCtrl,
                    label: 'OpenAI API Key',
                    hint: 'sk-...',
                    icon: Icons.bolt_outlined,
                    obscure: _obscureKeys,
                  ),
                  const SizedBox(height: 10),
                  _field(
                    controller: _groqCtrl,
                    label: 'Groq API Key',
                    hint: 'gsk_...',
                    icon: Icons.flash_on_outlined,
                    obscure: _obscureKeys,
                  ),
                  const SizedBox(height: 16),
                  const Text(
                    'User GitHub Auto-Pusher',
                    style: TextStyle(
                      color: StudioColors.emerald,
                      fontWeight: FontWeight.w700,
                      fontSize: 12,
                    ),
                  ),
                  const SizedBox(height: 8),
                  _field(
                    controller: _ghOwnerCtrl,
                    label: 'GitHub Username / Owner',
                    hint: 'akashtyagi534-tech',
                    icon: Icons.account_circle_outlined,
                  ),
                  const SizedBox(height: 10),
                  _field(
                    controller: _ghTokenCtrl,
                    label: 'GitHub Personal Access Token',
                    hint: 'ghp_... or github_pat_...',
                    icon: Icons.vpn_key_outlined,
                    obscure: _obscureKeys,
                  ),
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          foregroundColor: StudioColors.emerald,
                          side: BorderSide(color: StudioColors.emerald.withOpacity(0.45)),
                          visualDensity: VisualDensity.compact,
                        ),
                        onPressed: _verifyingGh ? null : _verifyGithubToken,
                        icon: _verifyingGh
                            ? const SizedBox(width: 12, height: 12, child: CircularProgressIndicator(strokeWidth: 2))
                            : const Icon(Icons.verified_user_outlined, size: 15),
                        label: const Text('Verify GitHub & Fill User', style: TextStyle(fontSize: 11.5)),
                      ),
                    ],
                  ),
                  if (_ghVerifyStatus != null) ...[
                    const SizedBox(height: 4),
                    Text(
                      _ghVerifyStatus!,
                      style: TextStyle(
                        fontSize: 11,
                        color: _ghVerifyStatus!.startsWith('Verified') ? StudioColors.emerald : StudioColors.warning,
                      ),
                    ),
                  ],
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    activeColor: StudioColors.emerald,
                    title: const Text(
                      'Create Private Repositories',
                      style: TextStyle(color: StudioColors.textPrimary, fontSize: 13),
                    ),
                    value: _privateRepo,
                    onChanged: (v) => setState(() => _privateRepo = v),
                  ),
                  const SizedBox(height: 10),
                  const Text(
                    'Railway Cloud Deploy & Live OTA Updater',
                    style: TextStyle(
                      color: StudioColors.cyan,
                      fontWeight: FontWeight.w700,
                      fontSize: 12,
                    ),
                  ),
                  const SizedBox(height: 8),
                  _field(
                    controller: _railwayCtrl,
                    label: 'Railway API Token (Optional 1-Click Cloud)',
                    hint: 'UUID token from railway.com/account/tokens',
                    icon: Icons.train_outlined,
                    obscure: _obscureKeys,
                  ),
                  const SizedBox(height: 10),
                  _field(
                    controller: _backendCtrl,
                    label: 'Own Railway Server URL (Optional)',
                    hint: 'Leave empty for ₹0 phone-direct BYOK',
                    icon: Icons.dns_outlined,
                  ),
                  const SizedBox(height: 10),
                  _field(
                    controller: _otaUrlCtrl,
                    label: 'OTA Manifest JSON URL (Optional)',
                    hint: 'Defaults to GitHub ota_manifest.json',
                    icon: Icons.cloud_sync_outlined,
                  ),
                  const SizedBox(height: 10),
                  OutlinedButton.icon(
                    onPressed: _syncing
                        ? null
                        : () async {
                            setState(() => _syncing = true);
                            try {
                              await widget.onSyncOta(_backendCtrl.text.trim());
                            } finally {
                              if (mounted) setState(() => _syncing = false);
                            }
                          },
                    icon: _syncing
                        ? const SizedBox(
                            width: 14,
                            height: 14,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.sync_rounded, size: 18),
                    label: Text('🔄 Sync Latest Skills & Config (v${widget.otaVersion})'),
                  ),
                  if (widget.onCheckAppUpdate != null) ...[
                    const SizedBox(height: 8),
                    OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: StudioColors.emerald,
                        side: BorderSide(color: StudioColors.emerald.withOpacity(0.5)),
                      ),
                      onPressed: _checkingApk
                          ? null
                          : () async {
                              setState(() => _checkingApk = true);
                              try {
                                await widget.onCheckAppUpdate!();
                              } finally {
                                if (mounted) setState(() => _checkingApk = false);
                              }
                            },
                      icon: _checkingApk
                          ? const SizedBox(
                              width: 14,
                              height: 14,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.system_update_rounded, size: 18),
                      label: const Text('🚀 Check App APK Update (OTA)'),
                    ),
                  ],
                  const SizedBox(height: 8),
                  OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: StudioColors.warning,
                      side: BorderSide(color: StudioColors.warning.withOpacity(0.5)),
                    ),
                    onPressed: () {
                      Navigator.of(context).pop();
                      widget.onOpenAdminPanel();
                    },
                    icon: const Icon(Icons.workspace_premium_rounded, size: 18),
                    label: const Text('👑 Open Owner Admin Console'),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(16),
              child: SizedBox(
                width: double.infinity,
                child: ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: StudioColors.emerald,
                    foregroundColor: const Color(0xFF042F2E),
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                  onPressed: _saving
                      ? null
                      : () async {
                          setState(() => _saving = true);
                          try {
                            await widget.onSave(_buildUpdated());
                            if (context.mounted) Navigator.of(context).pop();
                          } finally {
                            if (mounted) setState(() => _saving = false);
                          }
                        },
                  icon: const Icon(Icons.save_rounded),
                  label: const Text(
                    'Save Vault & Reconnect',
                    style: TextStyle(fontWeight: FontWeight.w800),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  InputDecoration _inputDeco(String label, IconData icon, [String? hint]) => InputDecoration(
        labelText: label,
        hintText: hint,
        prefixIcon: Icon(icon, size: 18, color: StudioColors.cyan),
        filled: true,
        fillColor: StudioColors.glassSurface,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: Colors.white.withOpacity(0.12)),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: Colors.white.withOpacity(0.12)),
        ),
      );

  Widget _field({
    required TextEditingController controller,
    required String label,
    required String hint,
    required IconData icon,
    bool obscure = false,
  }) {
    return TextField(
      controller: controller,
      obscureText: obscure,
      style: const TextStyle(fontSize: 13, color: StudioColors.textPrimary),
      decoration: _inputDeco(label, icon, hint),
    );
  }
}
