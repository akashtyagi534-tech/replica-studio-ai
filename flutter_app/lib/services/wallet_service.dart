import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../models/studio_models.dart';

class WalletService {
  static const _kUserId = 'wallet_device_uid';
  static const _kLedgerJson = 'wallet_signed_ledger_json';
  static const _kLedgerSig = 'wallet_signed_ledger_hmac';
  static const _kRemoteConfigJson = 'wallet_remote_config_json';
  static const _kAdminPinLocal = 'wallet_admin_pin_local';
  static const _kV4WelcomeGranted = 'wallet_v4_welcome_granted';

  // Shared HMAC secrets for signed credit ledger & offline/online coupon verification
  static const _ledgerSecret = 'ReplicaStudioProV3SignedWalletSecret2026';
  static const _couponSecret = 'ReplicaStudioProV3CouponLedgerKey';

  String _hmac(String secret, String message) {
    final key = utf8.encode(secret);
    final bytes = utf8.encode(message);
    return Hmac(sha256, key).convert(bytes).toString();
  }

  String _normalizeBase(String url) {
    final trimmed = url.trim().replaceAll(RegExp(r'/+$'), '');
    if (trimmed.isEmpty) return '';
    if (!trimmed.startsWith('http://') && !trimmed.startsWith('https://')) {
      return 'https://$trimmed';
    }
    return trimmed;
  }

  Future<String> getOrCreateDeviceUserId() async {
    final prefs = await SharedPreferences.getInstance();
    var uid = prefs.getString(_kUserId);
    if (uid == null || uid.isEmpty) {
      final rnd = Random.secure();
      final hex = List.generate(12, (_) => rnd.nextInt(16).toRadixString(16)).join();
      uid = 'user_$hex';
      await prefs.setString(_kUserId, uid);
    }
    return uid;
  }

  Future<RemotePublicConfig> loadCachedConfig() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_kRemoteConfigJson);
    if (raw == null || raw.isEmpty) return RemotePublicConfig.defaults();
    try {
      return RemotePublicConfig.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    } catch (_) {
      return RemotePublicConfig.defaults();
    }
  }

  Future<void> saveCachedConfig(RemotePublicConfig cfg) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kRemoteConfigJson, jsonEncode(cfg.toJson()));
  }

  Future<bool> verifyAdminPin({
    required String candidatePin,
    required String backendUrl,
  }) async {
    final pin = candidatePin.trim();
    if (pin.isEmpty) return false;
    final base = _normalizeBase(backendUrl);
    if (base.isNotEmpty) {
      try {
        final res = await http
            .get(
              Uri.parse('$base/api/admin/dashboard'),
              headers: {'x-admin-pin': pin},
            )
            .timeout(const Duration(seconds: 6));
        if (res.statusCode == 200) return true;
        if (res.statusCode == 403) return false;
      } catch (_) {}
    }
    final prefs = await SharedPreferences.getInstance();
    final localPin = prefs.getString(_kAdminPinLocal) ?? 'ReplicaAdmin2026';
    return pin == localPin;
  }

  Future<WalletState> loadWallet({RemotePublicConfig? config}) async {
    final cfg = config ?? await loadCachedConfig();
    final uid = await getOrCreateDeviceUserId();
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_kLedgerJson);
    final sig = prefs.getString(_kLedgerSig);

    if (raw != null && sig != null && _hmac(_ledgerSecret, '$uid|$raw') == sig) {
      try {
        final map = jsonDecode(raw) as Map<String, dynamic>;
        var loaded = WalletState(
          userId: uid,
          balanceInr: (map['balance_inr'] as num?)?.toInt() ?? 0,
          freeTrialsLeft: (map['free_trials_left'] as num?)?.toInt() ?? 0,
          totalBuilds: (map['total_builds'] as num?)?.toInt() ?? 0,
          buildPriceInr: cfg.buildPriceInr,
          redeemedCodes: ((map['redeemed_codes'] as List?) ?? const []).map((e) => e.toString()).toList(),
          utrRequests: ((map['utr_requests'] as List?) ?? const [])
              .whereType<Map<String, dynamic>>()
              .map(UtrRequestItem.fromJson)
              .toList(),
          ledger: ((map['ledger'] as List?) ?? const [])
              .whereType<Map<String, dynamic>>()
              .map(WalletLedgerEntry.fromJson)
              .toList(),
        );
        final v4Granted = prefs.getBool(_kV4WelcomeGranted) ?? false;
        if (!v4Granted && loaded.balanceInr < cfg.initialBalanceInr && loaded.balanceInr == 0) {
          loaded = WalletState(
            userId: loaded.userId,
            balanceInr: cfg.initialBalanceInr,
            freeTrialsLeft: loaded.freeTrialsLeft,
            totalBuilds: loaded.totalBuilds,
            buildPriceInr: cfg.buildPriceInr,
            redeemedCodes: loaded.redeemedCodes,
            utrRequests: loaded.utrRequests,
            ledger: [
              WalletLedgerEntry(
                deltaInr: cfg.initialBalanceInr,
                reason: 'v4.0.0 Free Welcome Bonus (50 Free Builds)',
                createdAt: DateTime.now().toUtc().toIso8601String(),
              ),
              ...loaded.ledger,
            ],
          );
          await prefs.setBool(_kV4WelcomeGranted, true);
          await _persistWallet(loaded);
        } else if (!v4Granted) {
          await prefs.setBool(_kV4WelcomeGranted, true);
        }
        return loaded;
      } catch (_) {}
    }

    final initialBal = cfg.initialBalanceInr;
    final initialTrials = initialBal > 0 ? 0 : cfg.freeTrialBuilds;
    final initial = WalletState(
      userId: uid,
      balanceInr: initialBal,
      freeTrialsLeft: initialTrials,
      totalBuilds: 0,
      buildPriceInr: cfg.buildPriceInr,
      redeemedCodes: const [],
      utrRequests: const [],
      ledger: initialBal > 0
          ? [
              WalletLedgerEntry(
                deltaInr: initialBal,
                reason: 'Free Welcome Bonus (50 Free Builds • ₹$initialBal)',
                createdAt: DateTime.now().toUtc().toIso8601String(),
              ),
            ]
          : const [],
    );
    await prefs.setBool(_kV4WelcomeGranted, true);
    await _persistWallet(initial);
    return initial;
  }

  Future<void> _persistWallet(WalletState w) async {
    final prefs = await SharedPreferences.getInstance();
    final raw = jsonEncode({
      'balance_inr': w.balanceInr,
      'free_trials_left': w.freeTrialsLeft,
      'total_builds': w.totalBuilds,
      'redeemed_codes': w.redeemedCodes,
      'utr_requests': w.utrRequests.map((e) => e.toJson()).toList(),
      'ledger': w.ledger.take(30).map((e) => e.toJson()).toList(),
    });
    final sig = _hmac(_ledgerSecret, '${w.userId}|$raw');
    await prefs.setString(_kLedgerJson, raw);
    await prefs.setString(_kLedgerSig, sig);
  }

  Future<({RemotePublicConfig config, WalletState wallet, bool syncedFromServer})> syncPublicConfig({
    required String backendUrl,
    required String otaConfigUrl,
  }) async {
    var cfg = await loadCachedConfig();
    var wallet = await loadWallet(config: cfg);
    var synced = false;

    final base = _normalizeBase(backendUrl);
    if (base.isNotEmpty) {
      try {
        final res = await http
            .get(Uri.parse('$base/api/config/public?user_id=${Uri.encodeComponent(wallet.userId)}'))
            .timeout(const Duration(seconds: 7));
        if (res.statusCode == 200) {
          final data = jsonDecode(res.body) as Map<String, dynamic>;
          if (data['config'] is Map<String, dynamic>) {
            cfg = RemotePublicConfig.fromJson(data['config'] as Map<String, dynamic>);
            await saveCachedConfig(cfg);
          }
          if (data['wallet'] is Map<String, dynamic>) {
            final srv = data['wallet'] as Map<String, dynamic>;
            wallet = WalletState(
              userId: wallet.userId,
              balanceInr: (srv['balance_inr'] as num?)?.toInt() ?? wallet.balanceInr,
              freeTrialsLeft: (srv['free_trials_left'] as num?)?.toInt() ?? wallet.freeTrialsLeft,
              totalBuilds: (srv['total_builds'] as num?)?.toInt() ?? wallet.totalBuilds,
              buildPriceInr: cfg.buildPriceInr,
              redeemedCodes: wallet.redeemedCodes,
              utrRequests: wallet.utrRequests,
              ledger: ((srv['ledger'] as List?) ?? const [])
                  .whereType<Map<String, dynamic>>()
                  .map(WalletLedgerEntry.fromJson)
                  .toList(),
            );
            await _persistWallet(wallet);
          }
          synced = true;
        }
      } catch (_) {}
    }

    if (!synced && otaConfigUrl.trim().isNotEmpty) {
      try {
        final res = await http
            .get(Uri.parse(otaConfigUrl.trim()))
            .timeout(const Duration(seconds: 7));
        if (res.statusCode == 200) {
          final raw = jsonDecode(res.body) as Map<String, dynamic>;
          final cfgMap = (raw['config'] is Map<String, dynamic>)
              ? raw['config'] as Map<String, dynamic>
              : raw;
          cfg = RemotePublicConfig.fromJson(cfgMap);
          await saveCachedConfig(cfg);
          wallet = await loadWallet(config: cfg);
          synced = true;
        }
      } catch (_) {}
    }

    return (config: cfg, wallet: wallet, syncedFromServer: synced);
  }

  /// Generates an HMAC-signed coupon code `RPRO-<AMT>-<NONCE>-<SIG8>` compatible both offline & on backend.
  String generateSignedCoupon(int amountInr, {String? nonce}) {
    final rnd = Random.secure();
    const chars = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
    final cleanNonce = (nonce ??
            List.generate(6, (_) => chars[rnd.nextInt(chars.length)]).join())
        .toUpperCase()
        .replaceAll(RegExp(r'[^A-Z0-9]'), '');
    final sig = _hmac(_couponSecret, 'RPRO|$amountInr|$cleanNonce').substring(0, 8).toUpperCase();
    return 'RPRO-$amountInr-$cleanNonce-$sig';
  }

  int? parseSignedCoupon(String code) {
    final parts = code.trim().toUpperCase().split('-');
    if (parts.length != 4 || parts[0] != 'RPRO') return null;
    final amt = int.tryParse(parts[1]);
    if (amt == null || amt <= 0 || amt > 100000) return null;
    final nonce = parts[2];
    final sig = parts[3];
    if (!RegExp(r'^[A-Z0-9]{4,12}$').hasMatch(nonce) || sig.length != 8) return null;
    final expected = _hmac(_couponSecret, 'RPRO|$amt|$nonce').substring(0, 8).toUpperCase();
    return sig == expected ? amt : null;
  }

  Future<WalletState> redeemCode({
    required String code,
    required String backendUrl,
  }) async {
    final clean = code.trim().toUpperCase();
    if (clean.isEmpty) throw Exception('Enter a recharge code.');
    final cfg = await loadCachedConfig();
    var wallet = await loadWallet(config: cfg);

    if (wallet.redeemedCodes.contains(clean)) {
      throw Exception('You have already redeemed $clean.');
    }

    final base = _normalizeBase(backendUrl);
    if (base.isNotEmpty) {
      try {
        final res = await http
            .post(
              Uri.parse('$base/api/wallet/redeem-code'),
              headers: const {'Content-Type': 'application/json'},
              body: jsonEncode({'user_id': wallet.userId, 'code': clean}),
            )
            .timeout(const Duration(seconds: 10));
        final data = jsonDecode(res.body) as Map<String, dynamic>;
        if (res.statusCode >= 400) {
          throw Exception((data['detail'] ?? 'Invalid code').toString());
        }
        final srv = data['wallet'] as Map<String, dynamic>;
        final updated = WalletState(
          userId: wallet.userId,
          balanceInr: (srv['balance_inr'] as num?)?.toInt() ?? wallet.balanceInr,
          freeTrialsLeft: (srv['free_trials_left'] as num?)?.toInt() ?? wallet.freeTrialsLeft,
          totalBuilds: (srv['total_builds'] as num?)?.toInt() ?? wallet.totalBuilds,
          buildPriceInr: cfg.buildPriceInr,
          redeemedCodes: [...wallet.redeemedCodes, clean],
          utrRequests: wallet.utrRequests,
          ledger: [
            WalletLedgerEntry(
              deltaInr: (data['credited_inr'] as num?)?.toInt() ?? 0,
              reason: 'Recharge Code ($clean)',
              createdAt: DateTime.now().toUtc().toIso8601String(),
            ),
            ...wallet.ledger,
          ],
        );
        await _persistWallet(updated);
        return updated;
      } catch (e) {
        if (e.toString().contains('already') || e.toString().contains('Invalid')) rethrow;
      }
    }

    final signedAmt = parseSignedCoupon(clean);
    if (signedAmt == null) {
      throw Exception('Invalid recharge code. Request a valid RPRO code from the Owner.');
    }
    final updated = WalletState(
      userId: wallet.userId,
      balanceInr: wallet.balanceInr + signedAmt,
      freeTrialsLeft: wallet.freeTrialsLeft,
      totalBuilds: wallet.totalBuilds,
      buildPriceInr: cfg.buildPriceInr,
      redeemedCodes: [...wallet.redeemedCodes, clean],
      utrRequests: wallet.utrRequests,
      ledger: [
        WalletLedgerEntry(
          deltaInr: signedAmt,
          reason: 'Recharge Code ($clean)',
          createdAt: DateTime.now().toUtc().toIso8601String(),
        ),
        ...wallet.ledger,
      ],
    );
    await _persistWallet(updated);
    return updated;
  }

  Future<WalletState> submitUtr({
    required int amountInr,
    required String utrRef,
    required String backendUrl,
  }) async {
    final cleanUtr = utrRef.trim().replaceAll(RegExp(r'\s+'), '').toUpperCase();
    if (cleanUtr.length < 6) {
      throw Exception('Enter a valid 12-digit UPI UTR / Reference number.');
    }
    final cfg = await loadCachedConfig();
    final wallet = await loadWallet(config: cfg);
    if (wallet.utrRequests.any((u) => u.utrRef == cleanUtr)) {
      throw Exception('UTR $cleanUtr was already submitted.');
    }

    var reqId = 'utr_${DateTime.now().millisecondsSinceEpoch}';
    final base = _normalizeBase(backendUrl);
    if (base.isNotEmpty) {
      try {
        final res = await http
            .post(
              Uri.parse('$base/api/wallet/submit-utr'),
              headers: const {'Content-Type': 'application/json'},
              body: jsonEncode({
                'user_id': wallet.userId,
                'amount_inr': amountInr,
                'utr_ref': cleanUtr,
              }),
            )
            .timeout(const Duration(seconds: 10));
        final data = jsonDecode(res.body) as Map<String, dynamic>;
        if (res.statusCode >= 400) {
          throw Exception((data['detail'] ?? 'UTR submit failed').toString());
        }
        reqId = (data['request_id'] ?? reqId).toString();
      } catch (e) {
        if (e.toString().contains('already')) rethrow;
      }
    }

    final reqItem = UtrRequestItem(
      id: reqId,
      userId: wallet.userId,
      amountInr: amountInr,
      utrRef: cleanUtr,
      status: 'pending',
      createdAt: DateTime.now().toUtc().toIso8601String(),
    );
    final updated = WalletState(
      userId: wallet.userId,
      balanceInr: wallet.balanceInr,
      freeTrialsLeft: wallet.freeTrialsLeft,
      totalBuilds: wallet.totalBuilds,
      buildPriceInr: cfg.buildPriceInr,
      redeemedCodes: wallet.redeemedCodes,
      utrRequests: [reqItem, ...wallet.utrRequests],
      ledger: wallet.ledger,
    );
    await _persistWallet(updated);
    return updated;
  }

  Future<WalletState> chargeForBuild({
    required String backendUrl,
    bool usedRealAi = true,
  }) async {
    final cfg = await loadCachedConfig();
    final wallet = await loadWallet(config: cfg);

    // Smart Wallet Guard:
    // 1. Sandbox Free Mode (ON by default) NEVER deducts money.
    // 2. Template / offline synthesizer runs without real AI key NEVER deduct money.
    if (cfg.sandboxFreeMode || !usedRealAi) {
      final base = _normalizeBase(backendUrl);
      if (base.isNotEmpty) {
        try {
          await http
              .post(
                Uri.parse('$base/api/wallet/charge-build'),
                headers: const {'Content-Type': 'application/json'},
                body: jsonEncode({'user_id': wallet.userId, 'used_real_ai': usedRealAi}),
              )
              .timeout(const Duration(seconds: 6));
        } catch (_) {}
      }
      final reason = cfg.sandboxFreeMode
          ? 'Sandbox Free Mode Build (₹0)'
          : 'On-Device Template Build (₹0)';
      final unchanged = WalletState(
        userId: wallet.userId,
        balanceInr: wallet.balanceInr,
        freeTrialsLeft: wallet.freeTrialsLeft,
        totalBuilds: wallet.totalBuilds + 1,
        buildPriceInr: cfg.buildPriceInr,
        redeemedCodes: wallet.redeemedCodes,
        utrRequests: wallet.utrRequests,
        ledger: [
          WalletLedgerEntry(
            deltaInr: 0,
            reason: reason,
            createdAt: DateTime.now().toUtc().toIso8601String(),
          ),
          ...wallet.ledger,
        ],
      );
      await _persistWallet(unchanged);
      return unchanged;
    }

    if (!wallet.canBuild) {
      throw Exception('Insufficient balance (₹${wallet.balanceInr}). Need ₹${cfg.buildPriceInr}.');
    }

    final base = _normalizeBase(backendUrl);
    if (base.isNotEmpty) {
      try {
        final res = await http
            .post(
              Uri.parse('$base/api/wallet/charge-build'),
              headers: const {'Content-Type': 'application/json'},
              body: jsonEncode({'user_id': wallet.userId, 'used_real_ai': true}),
            )
            .timeout(const Duration(seconds: 8));
        if (res.statusCode == 200) {
          final data = jsonDecode(res.body) as Map<String, dynamic>;
          final srv = data['wallet'] as Map<String, dynamic>;
          final synced = WalletState(
            userId: wallet.userId,
            balanceInr: (srv['balance_inr'] as num?)?.toInt() ?? wallet.balanceInr,
            freeTrialsLeft: (srv['free_trials_left'] as num?)?.toInt() ?? wallet.freeTrialsLeft,
            totalBuilds: (srv['total_builds'] as num?)?.toInt() ?? wallet.totalBuilds,
            buildPriceInr: cfg.buildPriceInr,
            redeemedCodes: wallet.redeemedCodes,
            utrRequests: wallet.utrRequests,
            ledger: ((srv['ledger'] as List?) ?? const [])
                .whereType<Map<String, dynamic>>()
                .map(WalletLedgerEntry.fromJson)
                .toList(),
          );
          await _persistWallet(synced);
          return synced;
        }
      } catch (_) {}
    }

    final usedTrial = wallet.freeTrialsLeft > 0;
    final delta = usedTrial ? 0 : -cfg.buildPriceInr;
    final updated = WalletState(
      userId: wallet.userId,
      balanceInr: usedTrial ? wallet.balanceInr : (wallet.balanceInr - cfg.buildPriceInr),
      freeTrialsLeft: usedTrial ? (wallet.freeTrialsLeft - 1) : 0,
      totalBuilds: wallet.totalBuilds + 1,
      buildPriceInr: cfg.buildPriceInr,
      redeemedCodes: wallet.redeemedCodes,
      utrRequests: wallet.utrRequests,
      ledger: [
        WalletLedgerEntry(
          deltaInr: delta,
          reason: usedTrial ? 'Free Trial AI Build' : 'AI GitHub Build & Push (₹${cfg.buildPriceInr})',
          createdAt: DateTime.now().toUtc().toIso8601String(),
        ),
        ...wallet.ledger,
      ],
    );
    await _persistWallet(updated);
    return updated;
  }

  Future<({RemotePublicConfig config, List<UtrRequestItem> utrs, String? createdCode})> adminUpdateConfig({
    required String adminPin,
    required String backendUrl,
    required RemotePublicConfig updatedConfig,
    int? createCodeAmountInr,
    String? newAdminPin,
  }) async {
    await saveCachedConfig(updatedConfig);
    if (newAdminPin != null && newAdminPin.trim().isNotEmpty) {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_kAdminPinLocal, newAdminPin.trim());
    }

    final base = _normalizeBase(backendUrl);
    if (base.isNotEmpty) {
      try {
        final res = await http
            .post(
              Uri.parse('$base/api/admin/update-config'),
              headers: const {'Content-Type': 'application/json'},
              body: jsonEncode({
                'admin_pin': adminPin,
                ...updatedConfig.toJson(),
                if (newAdminPin != null && newAdminPin.trim().isNotEmpty)
                  'new_admin_pin': newAdminPin.trim(),
                if (createCodeAmountInr != null && createCodeAmountInr > 0)
                  'create_code_amount_inr': createCodeAmountInr,
              }),
            )
            .timeout(const Duration(seconds: 10));
        if (res.statusCode == 200) {
          final data = jsonDecode(res.body) as Map<String, dynamic>;
          final cfg = RemotePublicConfig.fromJson(data['config'] as Map<String, dynamic>);
          await saveCachedConfig(cfg);
          final utrs = ((data['utr_requests'] as List?) ?? const [])
              .whereType<Map<String, dynamic>>()
              .map(UtrRequestItem.fromJson)
              .toList();
          final created = (data['created_code'] as Map<String, dynamic>?)?['code']?.toString();
          return (config: cfg, utrs: utrs, createdCode: created);
        }
      } catch (_) {}
    }

    String? localCode;
    if (createCodeAmountInr != null && createCodeAmountInr > 0) {
      localCode = generateSignedCoupon(createCodeAmountInr);
    }
    final wallet = await loadWallet(config: updatedConfig);
    return (config: updatedConfig, utrs: wallet.utrRequests, createdCode: localCode);
  }

  Future<List<UtrRequestItem>> adminFetchUtrs({
    required String adminPin,
    required String backendUrl,
  }) async {
    final base = _normalizeBase(backendUrl);
    if (base.isNotEmpty) {
      try {
        final res = await http
            .get(
              Uri.parse('$base/api/admin/dashboard'),
              headers: {'x-admin-pin': adminPin},
            )
            .timeout(const Duration(seconds: 8));
        if (res.statusCode == 200) {
          final data = jsonDecode(res.body) as Map<String, dynamic>;
          return ((data['utr_requests'] as List?) ?? const [])
              .whereType<Map<String, dynamic>>()
              .map(UtrRequestItem.fromJson)
              .toList();
        }
      } catch (_) {}
    }
    return (await loadWallet()).utrRequests;
  }

  Future<WalletState> adminApproveUtr({
    required String adminPin,
    required String backendUrl,
    required String utrIdOrRef,
    required bool approve,
  }) async {
    final cfg = await loadCachedConfig();
    var wallet = await loadWallet(config: cfg);

    final base = _normalizeBase(backendUrl);
    if (base.isNotEmpty) {
      try {
        final res = await http
            .post(
              Uri.parse('$base/api/admin/approve-utr'),
              headers: const {'Content-Type': 'application/json'},
              body: jsonEncode({
                'admin_pin': adminPin,
                'utr_id_or_ref': utrIdOrRef,
                'approve': approve,
              }),
            )
            .timeout(const Duration(seconds: 10));
        if (res.statusCode == 200) {
          final data = jsonDecode(res.body) as Map<String, dynamic>;
          final srv = data['wallet'] as Map<String, dynamic>;
          final updatedUtrs = wallet.utrRequests
              .map((u) => (u.id == utrIdOrRef || u.utrRef == utrIdOrRef)
                  ? UtrRequestItem(
                      id: u.id,
                      userId: u.userId,
                      amountInr: u.amountInr,
                      utrRef: u.utrRef,
                      status: approve ? 'approved' : 'rejected',
                      createdAt: u.createdAt,
                    )
                  : u)
              .toList();
          wallet = WalletState(
            userId: wallet.userId,
            balanceInr: (srv['balance_inr'] as num?)?.toInt() ?? wallet.balanceInr,
            freeTrialsLeft: (srv['free_trials_left'] as num?)?.toInt() ?? wallet.freeTrialsLeft,
            totalBuilds: (srv['total_builds'] as num?)?.toInt() ?? wallet.totalBuilds,
            buildPriceInr: cfg.buildPriceInr,
            redeemedCodes: wallet.redeemedCodes,
            utrRequests: updatedUtrs,
            ledger: ((srv['ledger'] as List?) ?? const [])
                .whereType<Map<String, dynamic>>()
                .map(WalletLedgerEntry.fromJson)
                .toList(),
          );
          await _persistWallet(wallet);
          return wallet;
        }
      } catch (_) {}
    }

    // Standalone local approval
    var credited = 0;
    final newUtrs = wallet.utrRequests.map((u) {
      if ((u.id == utrIdOrRef || u.utrRef == utrIdOrRef) && u.status == 'pending') {
        if (approve) credited = u.amountInr;
        return UtrRequestItem(
          id: u.id,
          userId: u.userId,
          amountInr: u.amountInr,
          utrRef: u.utrRef,
          status: approve ? 'approved' : 'rejected',
          createdAt: u.createdAt,
        );
      }
      return u;
    }).toList();

    wallet = WalletState(
      userId: wallet.userId,
      balanceInr: wallet.balanceInr + credited,
      freeTrialsLeft: wallet.freeTrialsLeft,
      totalBuilds: wallet.totalBuilds,
      buildPriceInr: cfg.buildPriceInr,
      redeemedCodes: wallet.redeemedCodes,
      utrRequests: newUtrs,
      ledger: credited > 0
          ? [
              WalletLedgerEntry(
                deltaInr: credited,
                reason: 'UPI Top-Up Approved ($utrIdOrRef)',
                createdAt: DateTime.now().toUtc().toIso8601String(),
              ),
              ...wallet.ledger,
            ]
          : wallet.ledger,
    );
    await _persistWallet(wallet);
    return wallet;
  }

  String buildUpiUri({
    required RemotePublicConfig config,
    required int amountInr,
    required String txRef,
  }) {
    final pa = Uri.encodeComponent(config.upiId.trim());
    final pn = Uri.encodeComponent(config.upiPayeeName.trim());
    final tn = Uri.encodeComponent('ForgePilot_$txRef');
    return 'upi://pay?pa=$pa&pn=$pn&am=$amountInr.00&cu=INR&tn=$tn';
  }
}
