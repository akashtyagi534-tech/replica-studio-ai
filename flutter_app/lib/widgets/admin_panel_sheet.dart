import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../models/studio_models.dart';
import '../services/wallet_service.dart';
import 'glass_widgets.dart';

class AdminPanelSheet extends StatefulWidget {
  final WalletService walletService;
  final RemotePublicConfig initialConfig;
  final String backendUrl;
  final void Function(RemotePublicConfig config, WalletState wallet) onConfigOrWalletChanged;

  const AdminPanelSheet({
    super.key,
    required this.walletService,
    required this.initialConfig,
    required this.backendUrl,
    required this.onConfigOrWalletChanged,
  });

  @override
  State<AdminPanelSheet> createState() => _AdminPanelSheetState();
}

class _AdminPanelSheetState extends State<AdminPanelSheet> {
  final _pinCtrl = TextEditingController();
  late final TextEditingController _priceCtrl;
  late final TextEditingController _trialsCtrl;
  late final TextEditingController _welcomeBalCtrl;
  late final TextEditingController _upiCtrl;
  late final TextEditingController _payeeCtrl;
  late final TextEditingController _rzpCtrl;
  late final TextEditingController _bannerCtrl;
  late final TextEditingController _minVerCtrl;
  late final TextEditingController _latestVerCtrl;

  bool _unlocked = false;
  bool _busy = false;
  bool _sandboxFreeMode = true;
  bool _killSwitch = false;
  int _codeAmount = 100;
  String? _generatedCode;
  String? _feedback;
  bool _isError = false;
  List<UtrRequestItem> _utrs = [];

  @override
  void initState() {
    super.initState();
    final c = widget.initialConfig;
    _priceCtrl = TextEditingController(text: c.buildPriceInr.toString());
    _trialsCtrl = TextEditingController(text: c.freeTrialBuilds.toString());
    _welcomeBalCtrl = TextEditingController(text: c.initialBalanceInr.toString());
    _upiCtrl = TextEditingController(text: c.upiId);
    _payeeCtrl = TextEditingController(text: c.upiPayeeName);
    _rzpCtrl = TextEditingController(text: c.razorpayKeyId);
    _bannerCtrl = TextEditingController(text: c.otaBannerText);
    _minVerCtrl = TextEditingController(text: c.minSupportedVersion);
    _latestVerCtrl = TextEditingController(text: c.latestVersion);
    _sandboxFreeMode = c.sandboxFreeMode;
    _killSwitch = c.killSwitch;
  }

  @override
  void dispose() {
    _pinCtrl.dispose();
    _priceCtrl.dispose();
    _trialsCtrl.dispose();
    _welcomeBalCtrl.dispose();
    _upiCtrl.dispose();
    _payeeCtrl.dispose();
    _rzpCtrl.dispose();
    _bannerCtrl.dispose();
    _minVerCtrl.dispose();
    _latestVerCtrl.dispose();
    super.dispose();
  }

  Future<void> _unlock() async {
    setState(() {
      _busy = true;
      _feedback = null;
    });
    try {
      final ok = await widget.walletService.verifyAdminPin(
        candidatePin: _pinCtrl.text,
        backendUrl: widget.backendUrl,
      );
      if (!ok) {
        setState(() {
          _feedback = 'Invalid Owner Admin PIN.';
          _isError = true;
        });
        return;
      }
      final utrs = await widget.walletService.adminFetchUtrs(
        adminPin: _pinCtrl.text.trim(),
        backendUrl: widget.backendUrl,
      );
      if (!mounted) return;
      setState(() {
        _unlocked = true;
        _utrs = utrs;
      });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  RemotePublicConfig _buildUpdatedConfig() => RemotePublicConfig(
        buildPriceInr: int.tryParse(_priceCtrl.text.trim()) ?? 10,
        freeTrialBuilds: int.tryParse(_trialsCtrl.text.trim()) ?? 50,
        initialBalanceInr: int.tryParse(_welcomeBalCtrl.text.trim()) ?? 500,
        sandboxFreeMode: _sandboxFreeMode,
        upiId: _upiCtrl.text.trim(),
        upiPayeeName: _payeeCtrl.text.trim(),
        razorpayKeyId: _rzpCtrl.text.trim(),
        otaBannerText: _bannerCtrl.text.trim(),
        minSupportedVersion: _minVerCtrl.text.trim(),
        latestVersion: _latestVerCtrl.text.trim(),
        killSwitch: _killSwitch,
        ownerHandle: widget.initialConfig.ownerHandle,
      );

  Future<void> _saveConfig({int? createCodeAmount}) async {
    setState(() {
      _busy = true;
      _feedback = null;
    });
    try {
      final res = await widget.walletService.adminUpdateConfig(
        adminPin: _pinCtrl.text.trim(),
        backendUrl: widget.backendUrl,
        updatedConfig: _buildUpdatedConfig(),
        createCodeAmountInr: createCodeAmount,
      );
      final w = await widget.walletService.loadWallet(config: res.config);
      if (!mounted) return;
      setState(() {
        _utrs = res.utrs;
        if (res.createdCode != null) _generatedCode = res.createdCode;
        _feedback = res.createdCode != null
            ? 'Config saved & recharge code generated!'
            : 'Remote & local pricing config updated!';
        _isError = false;
      });
      widget.onConfigOrWalletChanged(res.config, w);
    } catch (e) {
      setState(() {
        _feedback = e.toString();
        _isError = true;
      });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _handleUtr(String utrIdOrRef, bool approve) async {
    setState(() => _busy = true);
    try {
      final updatedWallet = await widget.walletService.adminApproveUtr(
        adminPin: _pinCtrl.text.trim(),
        backendUrl: widget.backendUrl,
        utrIdOrRef: utrIdOrRef,
        approve: approve,
      );
      final utrs = await widget.walletService.adminFetchUtrs(
        adminPin: _pinCtrl.text.trim(),
        backendUrl: widget.backendUrl,
      );
      if (!mounted) return;
      setState(() {
        _utrs = utrs;
        _feedback = approve ? 'UTR $utrIdOrRef approved & credited!' : 'UTR $utrIdOrRef rejected.';
        _isError = false;
      });
      widget.onConfigOrWalletChanged(_buildUpdatedConfig(), updatedWallet);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      height: MediaQuery.of(context).size.height * 0.86,
      decoration: const BoxDecoration(
        color: StudioColors.navyBg,
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      child: Column(
        children: [
          const SizedBox(height: 10),
          Container(
            width: 44,
            height: 4,
            decoration: BoxDecoration(
              color: Colors.white24,
              borderRadius: BorderRadius.circular(999),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 12, 8),
            child: Row(
              children: [
                const Icon(Icons.workspace_premium_rounded, color: StudioColors.warning),
                const SizedBox(width: 8),
                const Expanded(
                  child: Text(
                    '👑 Owner Admin Console',
                    style: TextStyle(
                      color: StudioColors.textPrimary,
                      fontWeight: FontWeight.w800,
                      fontSize: 16,
                    ),
                  ),
                ),
                IconButton(
                  onPressed: () => Navigator.of(context).pop(),
                  icon: const Icon(Icons.close_rounded, color: StudioColors.textMuted),
                ),
              ],
            ),
          ),
          Expanded(
            child: _unlocked ? _buildDashboard() : _buildPinGate(),
          ),
        ],
      ),
    );
  }

  Widget _buildPinGate() {
    return Padding(
      padding: const EdgeInsets.all(20),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          GlassCard(
            child: Column(
              children: [
                const Icon(Icons.lock_person_rounded, size: 42, color: StudioColors.warning),
                const SizedBox(height: 10),
                Text(
                  'Owner Verification (${widget.initialConfig.ownerHandle})',
                  style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15),
                ),
                const SizedBox(height: 6),
                const Text(
                  'Enter Owner Admin PIN to edit ₹10 build pricing, UPI ID, Razorpay Key, OTA banner, and approve UTR top-ups.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: StudioColors.textMuted, fontSize: 12),
                ),
                const SizedBox(height: 14),
                TextField(
                  controller: _pinCtrl,
                  obscureText: true,
                  decoration: InputDecoration(
                    labelText: 'Owner Admin PIN',
                    hintText: 'Enter Admin PIN',
                    filled: true,
                    fillColor: const Color(0xFF090E1C),
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                ),
                if (_feedback != null) ...[
                  const SizedBox(height: 8),
                  Text(_feedback!, style: const TextStyle(color: StudioColors.danger, fontSize: 12)),
                ],
                const SizedBox(height: 14),
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: StudioColors.warning,
                      foregroundColor: Colors.black,
                    ),
                    onPressed: _busy ? null : _unlock,
                    icon: const Icon(Icons.lock_open_rounded),
                    label: const Text('Unlock Admin Panel', style: TextStyle(fontWeight: FontWeight.w800)),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildDashboard() {
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
      children: [
        if (_feedback != null) ...[
          GlassCard(
            padding: const EdgeInsets.all(10),
            borderColor: _isError ? StudioColors.danger : StudioColors.emerald,
            child: Text(
              _feedback!,
              style: TextStyle(
                color: _isError ? StudioColors.danger : const Color(0xFF6EE7B7),
                fontSize: 12.5,
              ),
            ),
          ),
          const SizedBox(height: 10),
        ],
        GlassCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Monetization & OTA Config',
                style: TextStyle(color: StudioColors.cyan, fontWeight: FontWeight.w700, fontSize: 13),
              ),
              const SizedBox(height: 6),
              Container(
                margin: const EdgeInsets.only(bottom: 10),
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: _sandboxFreeMode
                      ? StudioColors.emerald.withOpacity(0.12)
                      : Colors.white.withOpacity(0.04),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: _sandboxFreeMode
                        ? StudioColors.emerald.withOpacity(0.5)
                        : Colors.white12,
                  ),
                ),
                child: SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  activeColor: StudioColors.emerald,
                  title: const Text(
                    '🆓 Free / Unlimited Sandbox Mode',
                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800),
                  ),
                  subtitle: Text(
                    _sandboxFreeMode
                        ? 'ON: ₹0 deducted on all builds & pushes during testing.'
                        : 'OFF: Charges ₹${_priceCtrl.text} ONLY on Real AI GitHub pushes.',
                    style: const TextStyle(color: StudioColors.textMuted, fontSize: 11),
                  ),
                  value: _sandboxFreeMode,
                  onChanged: (v) => setState(() => _sandboxFreeMode = v),
                ),
              ),
              Row(
                children: [
                  Expanded(child: _numField(_priceCtrl, 'Build Price (₹ INR)')),
                  const SizedBox(width: 8),
                  Expanded(child: _numField(_trialsCtrl, 'Free Trial Builds')),
                ],
              ),
              const SizedBox(height: 8),
              _numField(_welcomeBalCtrl, 'New User Welcome Balance (₹ INR)'),
              const SizedBox(height: 8),
              _txtField(_upiCtrl, 'Owner UPI ID', 'akashtyagi534@okaxis'),
              const SizedBox(height: 8),
              _txtField(_payeeCtrl, 'UPI Payee Name', 'ForgePilot AI'),
              const SizedBox(height: 8),
              _txtField(_rzpCtrl, 'Razorpay Key ID (Optional)', 'rzp_live_...'),
              const SizedBox(height: 8),
              _txtField(_bannerCtrl, 'OTA Banner Announcement', 'e.g. v5.0.0 live with ForgePilot AI Voice!'),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(child: _txtField(_minVerCtrl, 'Min App Version', '5.0.0')),
                  const SizedBox(width: 8),
                  Expanded(child: _txtField(_latestVerCtrl, 'Latest Version', '5.0.0')),
                ],
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                activeColor: StudioColors.danger,
                title: const Text('Remote Kill / Force Update Switch', style: TextStyle(fontSize: 13)),
                value: _killSwitch,
                onChanged: (v) => setState(() => _killSwitch = v),
              ),
              Row(
                children: [
                  Expanded(
                    child: ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: StudioColors.emerald,
                        foregroundColor: const Color(0xFF042F2E),
                      ),
                      onPressed: _busy ? null : () => _saveConfig(),
                      icon: const Icon(Icons.save_rounded, size: 17),
                      label: const Text('Save OTA Config', style: TextStyle(fontWeight: FontWeight.w800)),
                    ),
                  ),
                  const SizedBox(width: 8),
                  IconButton.filledTonal(
                    tooltip: 'Copy OTA Config JSON',
                    onPressed: () async {
                      final raw = const JsonEncoder.withIndent('  ')
                          .convert({'config': _buildUpdatedConfig().toJson()});
                      await Clipboard.setData(ClipboardData(text: raw));
                      setState(() {
                        _feedback = 'Copied OTA JSON (paste into GitHub Gist/raw URL for serverless OTA)!';
                        _isError = false;
                      });
                    },
                    icon: const Icon(Icons.code_rounded, color: StudioColors.cyan),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        GlassCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Generate Instant Recharge Code',
                style: TextStyle(color: StudioColors.emerald, fontWeight: FontWeight.w700, fontSize: 13),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                children: [50, 100, 250, 500].map((amt) {
                  return ChoiceChip(
                    selected: _codeAmount == amt,
                    label: Text('₹$amt'),
                    onSelected: (_) => setState(() => _codeAmount = amt),
                  );
                }).toList(),
              ),
              const SizedBox(height: 8),
              ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: StudioColors.cyan,
                  foregroundColor: const Color(0xFF042F2E),
                ),
                onPressed: _busy ? null : () => _saveConfig(createCodeAmount: _codeAmount),
                icon: const Icon(Icons.confirmation_number_outlined, size: 17),
                label: Text('Generate ₹$_codeAmount Recharge Code',
                    style: const TextStyle(fontWeight: FontWeight.w800)),
              ),
              if (_generatedCode != null) ...[
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: SelectableText(
                        _generatedCode!,
                        style: const TextStyle(
                          fontFamily: 'monospace',
                          color: Color(0xFF6EE7B7),
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.copy_rounded, color: StudioColors.emerald, size: 18),
                      onPressed: () => Clipboard.setData(ClipboardData(text: _generatedCode!)),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 12),
        GlassCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Pending & Recent UTR Top-Up Queue',
                style: TextStyle(color: StudioColors.warning, fontWeight: FontWeight.w700, fontSize: 13),
              ),
              const SizedBox(height: 8),
              if (_utrs.isEmpty)
                const Text('No UTR requests queued.',
                    style: TextStyle(color: StudioColors.textMuted, fontSize: 12))
              else
                for (final u in _utrs)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('₹${u.amountInr} • ${u.utrRef}',
                                  style: const TextStyle(fontFamily: 'monospace', fontSize: 12)),
                              Text('${u.userId} • ${u.status.toUpperCase()}',
                                  style: const TextStyle(color: StudioColors.textMuted, fontSize: 11)),
                            ],
                          ),
                        ),
                        if (u.status == 'pending') ...[
                          IconButton(
                            tooltip: 'Approve UTR',
                            icon: const Icon(Icons.check_circle_rounded, color: StudioColors.emerald),
                            onPressed: _busy ? null : () => _handleUtr(u.id, true),
                          ),
                          IconButton(
                            tooltip: 'Reject UTR',
                            icon: const Icon(Icons.cancel_rounded, color: StudioColors.danger),
                            onPressed: _busy ? null : () => _handleUtr(u.id, false),
                          ),
                        ],
                      ],
                    ),
                  ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _numField(TextEditingController c, String label) => TextField(
        controller: c,
        keyboardType: TextInputType.number,
        style: const TextStyle(fontSize: 12.5, color: StudioColors.textPrimary),
        decoration: InputDecoration(
          isDense: true,
          labelText: label,
          filled: true,
          fillColor: const Color(0xFF090E1C),
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
        ),
      );

  Widget _txtField(TextEditingController c, String label, String hint) => TextField(
        controller: c,
        style: const TextStyle(fontSize: 12.5, color: StudioColors.textPrimary),
        decoration: InputDecoration(
          isDense: true,
          labelText: label,
          hintText: hint,
          filled: true,
          fillColor: const Color(0xFF090E1C),
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
        ),
      );
}
