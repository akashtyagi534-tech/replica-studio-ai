import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import '../models/studio_models.dart';
import '../services/wallet_service.dart';
import 'glass_widgets.dart';
import 'web_preview.dart';

class WalletTopUpSheet extends StatefulWidget {
  final WalletService walletService;
  final WalletState initialWallet;
  final RemotePublicConfig config;
  final String backendUrl;
  final ValueChanged<WalletState> onWalletUpdated;

  const WalletTopUpSheet({
    super.key,
    required this.walletService,
    required this.initialWallet,
    required this.config,
    required this.backendUrl,
    required this.onWalletUpdated,
  });

  @override
  State<WalletTopUpSheet> createState() => _WalletTopUpSheetState();
}

class _WalletTopUpSheetState extends State<WalletTopUpSheet> {
  static const _amounts = [50, 100, 250, 500];
  int _selectedAmount = 100;
  final _utrCtrl = TextEditingController();
  final _codeCtrl = TextEditingController();
  late WalletState _wallet;
  bool _busy = false;
  String? _statusMsg;
  bool _isErr = false;

  @override
  void initState() {
    super.initState();
    _wallet = widget.initialWallet;
  }

  @override
  void dispose() {
    _utrCtrl.dispose();
    _codeCtrl.dispose();
    super.dispose();
  }

  void _setFeedback(String msg, {bool error = false}) {
    setState(() {
      _statusMsg = msg;
      _isErr = error;
    });
  }

  Future<void> _openUpiApp(String upiUri) async {
    final uri = Uri.parse(upiUri);
    try {
      final launched = await launchUrl(uri, mode: LaunchMode.externalApplication);
      if (!launched) {
        _setFeedback('No UPI app found. Scan QR or pay to ${widget.config.upiId}.', error: true);
      }
    } catch (e) {
      _setFeedback('Could not launch UPI app: $e', error: true);
    }
  }

  Future<void> _submitUtr() async {
    setState(() => _busy = true);
    try {
      final updated = await widget.walletService.submitUtr(
        amountInr: _selectedAmount,
        utrRef: _utrCtrl.text,
        backendUrl: widget.backendUrl,
      );
      _utrCtrl.clear();
      if (!mounted) return;
      setState(() => _wallet = updated);
      widget.onWalletUpdated(updated);
      _setFeedback('UTR submitted! Owner Admin can approve it instantly.');
    } catch (e) {
      _setFeedback(e.toString().replaceFirst('Exception: ', ''), error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _redeemCode() async {
    setState(() => _busy = true);
    try {
      final updated = await widget.walletService.redeemCode(
        code: _codeCtrl.text,
        backendUrl: widget.backendUrl,
      );
      _codeCtrl.clear();
      if (!mounted) return;
      setState(() => _wallet = updated);
      widget.onWalletUpdated(updated);
      _setFeedback('Wallet credited! Balance is now ₹${updated.balanceInr}.');
    } catch (e) {
      _setFeedback(e.toString().replaceFirst('Exception: ', ''), error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _openRazorpayCheckout() {
    final key = widget.config.razorpayKeyId.trim();
    if (key.isEmpty) return;
    final html = '''
<!DOCTYPE html>
<html><head><meta name="viewport" content="width=device-width,initial-scale=1">
<script src="https://checkout.razorpay.com/v1/checkout.js"></script>
</head>
<body style="background:#0b1020;color:#f8fafc;font-family:sans-serif;text-align:center;padding:32px">
<h3>ForgePilot AI — ₹$_selectedAmount Top-Up</h3>
<p style="color:#94a3b8">Razorpay Key: $key</p>
<button onclick="pay()" style="padding:14px 24px;border-radius:12px;border:none;background:#10b981;color:#042f2e;font-weight:800;font-size:15px">Pay ₹$_selectedAmount Now</button>
<script>
function pay(){
  var rzp = new Razorpay({
    key: "$key",
    amount: ${_selectedAmount * 100},
    currency: "INR",
    name: "${widget.config.upiPayeeName}",
    description: "App Build Credits (₹${widget.config.buildPriceInr}/build)",
    handler: function(res){ document.body.innerHTML = "<h2 style='color:#10b981'>Payment Ref: " + res.razorpay_payment_id + "</h2><p>Copy this Payment ID into UTR / Reference box.</p>"; }
  });
  rzp.open();
}
</script></body></html>''';
    showDialog<void>(
      context: context,
      builder: (ctx) => Dialog(
        backgroundColor: StudioColors.navyBg,
        child: SizedBox(
          height: 440,
          child: Column(
            children: [
              Row(
                children: [
                  const SizedBox(width: 12),
                  const Expanded(
                    child: Text('Razorpay Checkout',
                        style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14)),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close_rounded),
                    onPressed: () => Navigator.of(ctx).pop(),
                  ),
                ],
              ),
              Expanded(child: LiveHtmlPreview(htmlContent: html, reloadToken: _selectedAmount)),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final txRef = _wallet.userId.replaceAll('user_', '').toUpperCase();
    final upiUri = widget.walletService.buildUpiUri(
      config: widget.config,
      amountInr: _selectedAmount,
      txRef: txRef,
    );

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
                const Icon(Icons.account_balance_wallet_rounded, color: StudioColors.emerald),
                const SizedBox(width: 8),
                const Expanded(
                  child: Text(
                    '💰 Build Credits & UPI Recharge',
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
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
              children: [
                GlassCard(
                  borderColor: StudioColors.emerald.withOpacity(0.4),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'Available Wallet Balance',
                              style: TextStyle(color: StudioColors.textMuted, fontSize: 11.5),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              '₹${_wallet.balanceInr}',
                              style: const TextStyle(
                                color: StudioColors.emerald,
                                fontWeight: FontWeight.w900,
                                fontSize: 26,
                              ),
                            ),
                            Text(
                              widget.config.sandboxFreeMode
                                  ? '🆓 Free Sandbox Mode ON (₹0 charged per build)'
                                  : '${_wallet.buildsLeft} Builds Left (₹${widget.config.buildPriceInr} only on AI GitHub push)',
                              style: const TextStyle(color: StudioColors.cyan, fontSize: 12, fontWeight: FontWeight.w600),
                            ),
                            const SizedBox(height: 3),
                            const Text(
                              'Smart Guard: Templates & ZIP exports never deduct balance.',
                              style: TextStyle(color: StudioColors.textMuted, fontSize: 10.5),
                            ),
                          ],
                        ),
                      ),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          const Text('Device ID',
                              style: TextStyle(color: StudioColors.textMuted, fontSize: 10)),
                          Text(
                            _wallet.userId,
                            style: const TextStyle(
                              fontFamily: 'monospace',
                              fontSize: 10.5,
                              color: StudioColors.textPrimary,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                if (_statusMsg != null) ...[
                  const SizedBox(height: 10),
                  GlassCard(
                    padding: const EdgeInsets.all(10),
                    borderColor: _isErr ? StudioColors.danger : StudioColors.emerald,
                    child: Text(
                      _statusMsg!,
                      style: TextStyle(
                        color: _isErr ? StudioColors.danger : const Color(0xFF6EE7B7),
                        fontSize: 12.5,
                      ),
                    ),
                  ),
                ],
                const SizedBox(height: 12),
                GlassCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Add Money via UPI QR / UPI App',
                        style: TextStyle(
                          color: StudioColors.textPrimary,
                          fontWeight: FontWeight.w700,
                          fontSize: 14,
                        ),
                      ),
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: _amounts.map((amt) {
                          final active = _selectedAmount == amt;
                          return ChoiceChip(
                            selected: active,
                            selectedColor: StudioColors.emerald.withOpacity(0.25),
                            backgroundColor: const Color(0xFF090E1C),
                            label: Text(
                              '₹$amt (${widget.config.buildPriceInr > 0 ? amt ~/ widget.config.buildPriceInr : 0} builds)',
                              style: TextStyle(
                                color: active ? const Color(0xFF6EE7B7) : StudioColors.textMuted,
                                fontWeight: FontWeight.w700,
                                fontSize: 12,
                              ),
                            ),
                            onSelected: (_) => setState(() => _selectedAmount = amt),
                          );
                        }).toList(),
                      ),
                      const SizedBox(height: 14),
                      Center(
                        child: Container(
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(14),
                          ),
                          child: QrImageView(
                            data: upiUri,
                            version: QrVersions.auto,
                            size: 170,
                            backgroundColor: Colors.white,
                          ),
                        ),
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              'UPI ID: ${widget.config.upiId}',
                              style: const TextStyle(
                                color: StudioColors.cyan,
                                fontFamily: 'monospace',
                                fontSize: 12,
                              ),
                            ),
                          ),
                          IconButton(
                            tooltip: 'Copy UPI ID',
                            icon: const Icon(Icons.copy_rounded, size: 17, color: StudioColors.emerald),
                            onPressed: () async {
                              await Clipboard.setData(ClipboardData(text: widget.config.upiId));
                              _setFeedback('Copied UPI ID: ${widget.config.upiId}');
                            },
                          ),
                        ],
                      ),
                      Row(
                        children: [
                          Expanded(
                            child: ElevatedButton.icon(
                              style: ElevatedButton.styleFrom(
                                backgroundColor: StudioColors.emerald,
                                foregroundColor: const Color(0xFF042F2E),
                              ),
                              onPressed: () => _openUpiApp(upiUri),
                              icon: const Icon(Icons.qr_code_scanner_rounded, size: 17),
                              label: Text('Pay ₹$_selectedAmount via UPI App'),
                            ),
                          ),
                        ],
                      ),
                      if (widget.config.razorpayKeyId.trim().isNotEmpty) ...[
                        const SizedBox(height: 8),
                        SizedBox(
                          width: double.infinity,
                          child: OutlinedButton.icon(
                            onPressed: _openRazorpayCheckout,
                            icon: const Icon(Icons.credit_card_rounded, size: 17),
                            label: Text('Pay ₹$_selectedAmount via Razorpay'),
                          ),
                        ),
                      ],
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: _utrCtrl,
                              style: const TextStyle(fontSize: 12.5, color: StudioColors.textPrimary),
                              decoration: InputDecoration(
                                isDense: true,
                                labelText: '12-Digit UTR / Payment Ref',
                                hintText: 'e.g. 435012345678',
                                filled: true,
                                fillColor: const Color(0xFF090E1C),
                                border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          FilledButton(
                            onPressed: _busy ? null : _submitUtr,
                            child: const Text('Submit UTR'),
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
                        'Redeem Instant Recharge / Admin Code',
                        style: TextStyle(
                          color: StudioColors.textPrimary,
                          fontWeight: FontWeight.w700,
                          fontSize: 13.5,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: _codeCtrl,
                              textCapitalization: TextCapitalization.characters,
                              style: const TextStyle(
                                fontFamily: 'monospace',
                                fontSize: 12.5,
                                color: StudioColors.textPrimary,
                              ),
                              decoration: InputDecoration(
                                isDense: true,
                                hintText: 'RPRO-100-XXXXXX-XXXXXXXX',
                                filled: true,
                                fillColor: const Color(0xFF090E1C),
                                border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          ElevatedButton(
                            style: ElevatedButton.styleFrom(
                              backgroundColor: StudioColors.cyan,
                              foregroundColor: const Color(0xFF042F2E),
                            ),
                            onPressed: _busy ? null : _redeemCode,
                            child: const Text('Redeem', style: TextStyle(fontWeight: FontWeight.w800)),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                if (_wallet.utrRequests.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  GlassCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Recent UTR Top-Ups',
                          style: TextStyle(
                            color: StudioColors.cyan,
                            fontWeight: FontWeight.w700,
                            fontSize: 12.5,
                          ),
                        ),
                        const SizedBox(height: 6),
                        for (final u in _wallet.utrRequests.take(5))
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 3),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    '₹${u.amountInr} • ${u.utrRef}',
                                    style: const TextStyle(fontSize: 12, fontFamily: 'monospace'),
                                  ),
                                ),
                                Text(
                                  u.status.toUpperCase(),
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w700,
                                    color: u.status == 'approved'
                                        ? StudioColors.emerald
                                        : (u.status == 'rejected'
                                            ? StudioColors.danger
                                            : StudioColors.warning),
                                  ),
                                ),
                              ],
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}
