import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:replicastudio/main.dart';
import 'package:replicastudio/models/studio_models.dart';
import 'package:replicastudio/services/oauth_service.dart';
import 'package:replicastudio/services/ota_updater_service.dart';
import 'package:replicastudio/services/railway_deploy_service.dart';
import 'package:replicastudio/services/tts_service.dart';
import 'package:replicastudio/services/wallet_service.dart';
import 'package:replicastudio/widgets/glass_widgets.dart';

void main() {
  testWidgets(
      'ForgePilot AI v5.3 Antigravity UI renders 1-Click OAuth Card, 2-Question Setup Wizard, Telemetry Bar & Wallet',
      (WidgetTester tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(const ForgePilotApp());
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));

    // Antigravity-style header, status & wallet
    expect(find.text('ForgePilot AI — Autonomous App Factory'), findsOneWidget);
    expect(find.byType(ForgePilotLogoMark), findsAtLeastNWidgets(1));
    expect(find.byIcon(Icons.sync_rounded), findsOneWidget);
    expect(find.textContaining('Wallet: ₹500'), findsOneWidget);

    // 1-Click Cloud OAuth startup card (Google Sign-In + GitHub 1-Tap)
    expect(find.text('1-Click Cloud Setup — No Manual Keys Needed'), findsOneWidget);
    expect(find.text('Sign in with Google'), findsOneWidget);
    expect(find.text('Connect GitHub (1-Tap)'), findsOneWidget);

    // 2-question Antigravity setup wizard (1 of 2 -> 2 of 2) & telemetry bar
    expect(find.text('ForgePilot AI has 2 questions'), findsOneWidget);
    expect(find.text('• 1 of 2'), findsOneWidget);
    expect(find.text('Continue Setup (1 of 2)'), findsOneWidget);
    expect(find.text('[⚡ Connect GitHub (1-Tap)]'), findsOneWidget);
    expect(find.text('Ready'), findsOneWidget);
    expect(find.textContaining('tool calls'), findsOneWidget);
    expect(find.text('ForgePilot AI Agent Workspace'), findsOneWidget);

    // Interactive wizard step 1 -> step 2 transition
    await tester.ensureVisible(find.text('Continue Setup (1 of 2)'));
    await tester.tap(find.text('Continue Setup (1 of 2)'));
    await tester.pump();
    expect(find.text('• 2 of 2'), findsOneWidget);
    expect(find.text('Finish Setup (2 of 2)'), findsOneWidget);

    // Spacious bottom composer + quick action chips (with zero fake Android bezel/status bar)
    expect(find.byIcon(Icons.volume_off_rounded), findsOneWidget);
    expect(find.text('🚀 RUN 11-STAGE UPGRADE'), findsOneWidget);
    expect(find.text('📦 Pick Installed App'), findsOneWidget);
    expect(find.text('📂 Pick APK File'), findsOneWidget);
    expect(find.text('📤 Push to GitHub'), findsOneWidget);
    expect(find.text('👑 Admin Console'), findsOneWidget);
    expect(find.text('Agent Feed'), findsOneWidget);
    expect(find.text('Live Preview'), findsOneWidget);
  });

  test('Smart Wallet Guard never deducts in Sandbox Mode or template runs; charges ₹10 only on AI push when Paid Mode is ON',
      () async {
    SharedPreferences.setMockInitialValues({});
    final walletSvc = WalletService();
    final wallet = await walletSvc.loadWallet();
    expect(wallet.balanceInr, equals(500));
    expect(wallet.buildsLeft, equals(50));

    final afterSandbox = await walletSvc.chargeForBuild(backendUrl: '', usedRealAi: true);
    expect(afterSandbox.balanceInr, equals(500));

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

  test('OAuthService parses forgepilot:// deep links & StudioVaultSettings computes Zero-Key Google AI access', () {
    final googleUri = Uri.parse(
      'forgepilot://oauth/google?ok=1&id_token=header.payload.sig&email=founder@example.com&name=Founder',
    );
    final googleRes = OAuthService.parseDeepLinkUri(googleUri);
    expect(googleRes, isNotNull);
    expect(googleRes!.ok, isTrue);
    expect(googleRes.provider, equals('google'));
    expect(googleRes.email, equals('founder@example.com'));
    expect(googleRes.idToken, equals('header.payload.sig'));

    final ghUri = Uri.parse(
      'forgepilot://oauth/github?ok=1&access_token=gho_testtoken123&login=akashtyagi534-tech',
    );
    final ghRes = OAuthService.parseDeepLinkUri(ghUri);
    expect(ghRes, isNotNull);
    expect(ghRes!.ok, isTrue);
    expect(ghRes.provider, equals('github'));
    expect(ghRes.accessToken, equals('gho_testtoken123'));
    expect(ghRes.login, equals('akashtyagi534-tech'));

    final vaultGoogleOnly = StudioVaultSettings.defaults().copyWith(
      googleIdToken: 'header.payload.sig',
      googleEmail: 'founder@example.com',
      githubToken: 'gho_testtoken123',
      githubOwner: 'akashtyagi534-tech',
      githubOAuthConnected: true,
    );
    expect(vaultGoogleOnly.configuredKeyCount, equals(0));
    expect(vaultGoogleOnly.hasGoogleSession, isTrue);
    expect(vaultGoogleOnly.hasAiAccess, isTrue);
    expect(vaultGoogleOnly.hasGitHubAccess, isTrue);
  });
}
