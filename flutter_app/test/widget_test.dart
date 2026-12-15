import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:replicastudio/main.dart';
import 'package:replicastudio/models/studio_models.dart';
import 'package:replicastudio/services/ota_updater_service.dart';
import 'package:replicastudio/services/railway_deploy_service.dart';
import 'package:replicastudio/services/tts_service.dart';
import 'package:replicastudio/services/wallet_service.dart';
import 'package:replicastudio/widgets/glass_widgets.dart';

void main() {
  testWidgets(
      'ForgePilot AI v5.2 renders custom logo, OTA Sync, Sandbox Wallet, Interactive Setup & Upgrader CTA',
      (WidgetTester tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(const ForgePilotApp());
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));

    expect(find.text('ForgePilot AI'), findsOneWidget);
    expect(find.byType(ForgePilotLogoMark), findsAtLeastNWidgets(1));
    expect(find.byIcon(Icons.sync_rounded), findsOneWidget);
    expect(find.textContaining('Sandbox Free ON'), findsOneWidget);
    expect(find.text('👑 Admin'), findsOneWidget);
    expect(find.text('📱 Your Installed Apps'), findsOneWidget);
    expect(find.text('📂 Pick APK'), findsOneWidget);
    expect(find.text('🚀 BUILD & UPGRADE APP (ALL 11 STAGES)'), findsOneWidget);

    // Cluttered 11 stage pills & manual Run Stage button remain removed
    expect(find.text('Run Stage'), findsNothing);
    expect(find.text('1. Recon'), findsNothing);

    // Credential Setup Wizard + Agent Feed + Voice read-aloud toggle + GitHub/ZIP bar
    expect(find.text('Agent Feed'), findsOneWidget);
    expect(find.text('Live Preview'), findsOneWidget);
    expect(find.textContaining('Quick Credentials Setup'), findsOneWidget);
    expect(find.text('ForgePilot AI Agent Workspace'), findsOneWidget);
    expect(find.byIcon(Icons.volume_off_rounded), findsOneWidget);
    expect(find.text('📤 Push Full Project to My GitHub'), findsOneWidget);
    expect(find.text('📦 Download Project ZIP'), findsOneWidget);
  });

  test('Smart Wallet Guard never deducts in Sandbox Mode or template runs; charges ₹10 only on AI push when Paid Mode is ON',
      () async {
    SharedPreferences.setMockInitialValues({});
    final walletSvc = WalletService();
    final wallet = await walletSvc.loadWallet();
    expect(wallet.balanceInr, equals(500));
    expect(wallet.buildsLeft, equals(50));

    // 1. Default Sandbox Free Mode ON -> ₹0 deducted even for Real AI
    final afterSandbox = await walletSvc.chargeForBuild(backendUrl: '', usedRealAi: true);
    expect(afterSandbox.balanceInr, equals(500));

    // 2. Turn Sandbox OFF -> Template builds (usedRealAi: false) STILL deduct ₹0
    final paidCfg = RemotePublicConfig.defaults();
    await walletSvc.saveCachedConfig(
      RemotePublicConfig(
        buildPriceInr: paidCfg.buildPriceInr,
        freeTrialBuilds: paidCfg.freeTrialBuilds,
        initialBalanceInr: paidCfg.initialBalanceInr,
        sandboxFreeMode: false,
        upiId: paidCfg.upiId,
        upiPayeeName: paidCfg.upiPayeeName,
        razorpayKeyId: paidCfg.razorpayKeyId,
        otaBannerText: paidCfg.otaBannerText,
        minSupportedVersion: paidCfg.minSupportedVersion,
        latestVersion: paidCfg.latestVersion,
        killSwitch: paidCfg.killSwitch,
        ownerHandle: paidCfg.ownerHandle,
      ),
    );
    final afterTemplate = await walletSvc.chargeForBuild(backendUrl: '', usedRealAi: false);
    expect(afterTemplate.balanceInr, equals(500));

    // 3. Sandbox OFF + Real AI push -> deducts ₹10 cleanly
    final afterPaidPush = await walletSvc.chargeForBuild(backendUrl: '', usedRealAi: true);
    expect(afterPaidPush.balanceInr, equals(490));

    final code = walletSvc.generateSignedCoupon(100, nonce: 'V5TEST');
    expect(code.startsWith('RPRO-100-V5TEST-'), isTrue);
    expect(walletSvc.parseSignedCoupon(code), equals(100));
    expect(walletSvc.parseSignedCoupon('RPRO-100-V5TEST-BADSIG00'), isNull);
  });

  test('OtaUpdaterService compares semantic versions & VoiceReadAloudService cleans markdown', () {
    expect(OtaUpdaterService.compareSemver('v5.3.0', '5.2.0'), greaterThan(0));
    expect(OtaUpdaterService.compareSemver('5.2.0', 'v5.2.0'), equals(0));
    expect(OtaUpdaterService.compareSemver('5.1.9', '5.2.0'), lessThan(0));

    final clean = VoiceReadAloudService.instance.cleanMarkdownForSpeech(
      '### 📋 Build Report\n- Created `lib/main.dart` & [Repo](https://github.com/example/app)',
    );
    expect(clean.contains('#'), isFalse);
    expect(clean.contains('`'), isFalse);
    expect(clean.contains('Build Report'), isTrue);
    expect(clean.contains('lib/main.dart'), isTrue);
  });

  test('RailwayDeployService auto-detects GitHub, Gemini, DeepSeek & Railway tokens from chat input', () {
    final svc = RailwayDeployService();
    final detected = svc.detectTokensInMessage(
      'ghp_1234567890abcdefghijklmnop AIzaSyD123456789012345678901234567890 railway 12345678-1234-1234-1234-1234567890ab',
    );
    expect(detected.anyDetected, isTrue);
    expect(detected.githubToken, equals('ghp_1234567890abcdefghijklmnop'));
    expect(detected.geminiKey?.startsWith('AIzaSy'), isTrue);
    expect(detected.railwayToken, equals('12345678-1234-1234-1234-1234567890ab'));
  });
}
