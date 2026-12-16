import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:replicastudio/main.dart';
import 'package:replicastudio/models/studio_models.dart';
import 'package:replicastudio/services/direct_studio_engine.dart';
import 'package:replicastudio/services/oauth_service.dart';
import 'package:replicastudio/services/ota_updater_service.dart';
import 'package:replicastudio/services/railway_deploy_service.dart';
import 'package:replicastudio/services/tts_service.dart';
import 'package:replicastudio/services/vault_storage.dart';
import 'package:replicastudio/services/wallet_service.dart';
import 'package:replicastudio/widgets/agent_feed_workspace.dart';
import 'package:replicastudio/widgets/glass_widgets.dart';

void main() {
  testWidgets(
      'ForgePilot AI v5.2.1 opens directly without Gmail gate with Always-Visible Manual GitHub/Repo Bar & Manual Setup Card',
      (WidgetTester tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(const ForgePilotApp());
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));

    // Direct entry (no Gmail login wall), header, logo & wallet
    expect(find.text('ForgePilot AI — Autonomous App Factory'), findsOneWidget);
    expect(find.byType(ForgePilotLogoMark), findsAtLeastNWidgets(1));
    expect(find.byIcon(Icons.sync_rounded), findsOneWidget);
    expect(find.textContaining('Wallet: ₹500'), findsOneWidget);

    // Always-visible manual Target / GitHub Username / Repo bar on main screen
    expect(find.text('Target App / Package / URL'), findsOneWidget);
    expect(find.text('⚙ Keys & Tokens'), findsOneWidget);
    expect(find.text('Target Repo Name'), findsOneWidget);
    expect(find.text('akashtyagi534-tech'), findsAtLeastNWidgets(1));

    // Direct Manual Setup Card inside Agent Feed (replacing 2-question wizard)
    expect(find.text('Manual Setup — GitHub, Repo & API Keys'), findsOneWidget);
    expect(find.text('GitHub Personal Access Token (PAT)'), findsOneWidget);
    expect(find.text('Save Credentials'), findsOneWidget);
    expect(find.text('ForgePilot AI has 2 questions'), findsNothing);

    // Tap ⚙ Keys & Tokens opens Manual Credentials Setup modal directly
    await tester.tap(find.text('⚙ Keys & Tokens'));
    await tester.pumpAndSettle();
    expect(find.text('Manual Credentials Setup'), findsOneWidget);
    expect(find.text('Default Target Repo Name'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();

    // Bottom composer & action chips
    expect(find.byIcon(Icons.volume_off_rounded), findsOneWidget);
    expect(find.text('🚀 RUN'), findsOneWidget);
    expect(find.text('📦 Pick Installed App'), findsOneWidget);
    expect(find.text('📂 Pick APK File'), findsOneWidget);
    expect(find.text('📤 Push to GitHub'), findsOneWidget);
    expect(find.text('👑 Admin Console'), findsOneWidget);
    expect(find.text('Agent Feed'), findsOneWidget);
    expect(find.text('Live Preview'), findsOneWidget);
  });

  test('VaultStorage persists manual GitHub username, default repo, PAT & API keys locally', () async {
    SharedPreferences.setMockInitialValues({});
    final storage = VaultStorage();
    await storage.saveSettings(
      StudioVaultSettings.defaults().copyWith(
        githubOwner: 'akashtyagi534-tech',
        defaultRepoName: 'urinight-pro-apk',
        githubToken: 'ghp_manualtoken1234567890',
        geminiKey: 'AIzaManualKey123',
        deepseekKey: 'sk-manual-ds',
      ),
    );
    final loaded = await storage.loadSettings();
    expect(loaded.githubOwner, equals('akashtyagi534-tech'));
    expect(loaded.defaultRepoName, equals('urinight-pro-apk'));
    expect(loaded.githubToken, equals('ghp_manualtoken1234567890'));
    expect(loaded.geminiKey, equals('AIzaManualKey123'));
    expect(loaded.deepseekKey, equals('sk-manual-ds'));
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

  test('DirectStudioEngine builds Gemini Thinking payload and parses multi-file Flutter + CI output without mocks',
      () {
    final payload = DirectStudioEngine.buildGeminiStreamPayload(
      systemPrompt: 'sys',
      userPrompt: 'Build com.chess upgrade',
      thinkingBudget: 4096,
    );
    final genCfg = payload['generationConfig'] as Map<String, dynamic>;
    expect((genCfg['thinkingConfig'] as Map)['includeThoughts'], isTrue);
    expect((genCfg['thinkingConfig'] as Map)['thinkingBudget'], equals(4096));

    const sampleLlmResponse = '''
<<<THOUGHT>>>
1. Diagnosed com.chess clutter and ad banners.
2. Designing clean Material 3 chessboard UI with move history.
<<<END_THOUGHT>>>
<<<SUMMARY>>>
Built ChessMasterPro Flutter app with playable board and dark UI.
<<<END_SUMMARY>>>
<<<FILE path="pubspec.yaml">>>
name: chess_master_pro
version: 1.0.0+1
environment:
  sdk: ">=3.4.0 <4.0.0"
dependencies:
  flutter:
    sdk: flutter
<<<END_FILE>>>
<<<FILE path="lib/main.dart">>>
import 'package:flutter/material.dart';
void main() => runApp(const ChessMasterApp());
class ChessMasterApp extends StatelessWidget {
  const ChessMasterApp({super.key});
  @override
  Widget build(BuildContext context) => const MaterialApp(home: Scaffold(body: Text('ChessMasterPro')));
}
<<<END_FILE>>>
<<<FILE path="android/app/src/main/AndroidManifest.xml">>>
<manifest xmlns:android="http://schemas.android.com/apk/res/android" package="com.example.old">
    <uses-permission android:name="android.permission.REQUEST_INSTALL_PACKAGES" />
    <application android:label="ChessMasterPro" android:name="\${applicationName}">
        <activity android:name=".MainActivity" android:exported="true" />
    </application>
</manifest>
<<<END_FILE>>>
''';

    final parsed = DirectStudioEngine.parseMultiFileAgentOutput(sampleLlmResponse);
    expect(parsed.thinkingText, contains('Diagnosed com.chess clutter'));
    expect(parsed.summary, contains('ChessMasterPro'));

    final ensured = DirectStudioEngine.ensureRequiredFlutterProjectFiles(
      parsed.files,
      repoName: 'chess-master-pro',
      appLabel: 'ChessMasterPro',
      appIdea: 'Playable chess clone',
    );
    final paths = ensured.map((e) => e.path).toSet();
    expect(paths.contains('pubspec.yaml'), isTrue);
    expect(paths.contains('lib/main.dart'), isTrue);
    expect(paths.contains('android/app/src/main/AndroidManifest.xml'), isTrue);
    expect(paths.contains('.github/workflows/build-apk.yml'), isTrue);
    expect(paths.contains('web/index.html'), isTrue);
    expect(paths.contains('README.md'), isTrue);
    expect(paths.contains('replica/fixes.md'), isFalse);
    expect(paths.contains('replica/bugs.md'), isFalse);

    final manifest = ensured.firstWhere((f) => f.path == 'android/app/src/main/AndroidManifest.xml').content;
    expect(manifest.contains('targetSdkVersion="36"'), isTrue);
    expect(manifest.contains('REQUEST_INSTALL_PACKAGES'), isFalse);

    final workflow = ensured.firstWhere((f) => f.path == '.github/workflows/build-apk.yml').content;
    expect(workflow.contains('flutter build apk --release --target-platform android-arm64'), isTrue);
    expect(workflow.contains('action-gh-release'), isTrue);
    expect(workflow.contains(r'compileSdk\s*=\s*36') || workflow.contains(r'compileSdk\s*=\s*flutter\.compileSdkVersion'), isTrue);
    expect(workflow.contains(r'${{ secrets.GITHUB_TOKEN }}'), isTrue);
  });

  testWidgets('AgentFeedWorkspace renders collapsible 💭 Thinking accordion, tool badges, and ⬇️ Download Built APK',
      (WidgetTester tester) async {
    final items = [
      const AgentFeedItem(
        id: 'thought_1',
        kind: AgentFeedKind.thought,
        title: '💭 Thinking...',
        markdown: 'Step 1: Designing playable Chess board widget and legal moves engine.',
        status: 'done',
        expanded: false,
      ),
      const AgentFeedItem(
        id: 'tool_1',
        kind: AgentFeedKind.toolStep,
        title: '✍️ Writing lib/main.dart',
        subtitle: '140 lines • dart',
        status: 'done',
        diffFilePath: 'lib/main.dart',
      ),
      const AgentFeedItem(
        id: 'tracker_1',
        kind: AgentFeedKind.assistant,
        title: 'GitHub Actions Live APK Builder (akashtyagi534-tech/chess-pro)',
        markdown: 'Repo pushed.',
        actionType: 'github_tracker',
        actionData: {
          'owner': 'akashtyagi534-tech',
          'repo': 'chess-pro',
          'repo_url': 'https://github.com/akashtyagi534-tech/chess-pro',
          'actions_url': 'https://github.com/akashtyagi534-tech/chess-pro/actions',
          'releases_url': 'https://github.com/akashtyagi534-tech/chess-pro/releases',
          'status': 'completed',
          'conclusion': 'success',
          'release_tag': 'v1.0.1',
          'apk_name': 'app-arm64-v8a-release.apk',
          'apk_url': 'https://github.com/akashtyagi534-tech/chess-pro/releases/download/v1.0.1/app-arm64-v8a-release.apk',
        },
      ),
    ];

    String? toggledId;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: AgentFeedWorkspace(
            feedItems: items,
            vaultSettings: StudioVaultSettings.defaults(),
            isRunning: false,
            completedStages: 6,
            totalStages: 6,
            activeStatusLabel: 'Ready',
            onToggleExpanded: (id) => toggledId = id,
            onQuickPrompt: (_) {},
          ),
        ),
      ),
    );
    await tester.pump();

    expect(find.text('💭 Thinking...'), findsOneWidget);
    await tester.tap(find.text('💭 Thinking...'));
    await tester.pump();
    expect(toggledId, equals('thought_1'));

    expect(find.text('✍️ Writing lib/main.dart'), findsOneWidget);
    expect(find.text('⬇️ Download Built APK'), findsOneWidget);
    expect(find.textContaining('Completed (success)'), findsOneWidget);
  });

  test('DirectStudioEngine creates GitHub repo, pushes atomic tree, and polls Actions run + APK release',
      () async {
    var createdRepo = false;
    var createdCommit = false;
    final mockClient = MockClient((req) async {
      final path = req.url.path;
      if (path == '/user' && req.method == 'GET') {
        return http.Response(jsonEncode({'login': 'akashtyagi534-tech'}), 200);
      }
      if (path == '/repos/akashtyagi534-tech/chess-pro' && req.method == 'GET') {
        return http.Response('{"message":"Not Found"}', 404);
      }
      if (path == '/user/repos' && req.method == 'POST') {
        createdRepo = true;
        return http.Response(
          jsonEncode({
            'default_branch': 'main',
            'html_url': 'https://github.com/akashtyagi534-tech/chess-pro',
          }),
          201,
        );
      }
      if (path == '/repos/akashtyagi534-tech/chess-pro/git/ref/heads/main' && req.method == 'GET') {
        return http.Response(jsonEncode({'object': {'sha': 'base_sha_1'}}), 200);
      }
      if (path == '/repos/akashtyagi534-tech/chess-pro/git/commits/base_sha_1' && req.method == 'GET') {
        return http.Response(jsonEncode({'tree': {'sha': 'base_tree_1'}}), 200);
      }
      if (path == '/repos/akashtyagi534-tech/chess-pro/git/blobs' && req.method == 'POST') {
        return http.Response(jsonEncode({'sha': 'blob_sha_1'}), 201);
      }
      if (path == '/repos/akashtyagi534-tech/chess-pro/git/trees' && req.method == 'POST') {
        return http.Response(jsonEncode({'sha': 'new_tree_sha'}), 201);
      }
      if (path == '/repos/akashtyagi534-tech/chess-pro/git/commits' && req.method == 'POST') {
        createdCommit = true;
        return http.Response(jsonEncode({'sha': 'new_commit_sha'}), 201);
      }
      if (path == '/repos/akashtyagi534-tech/chess-pro/git/refs/heads/main' && req.method == 'PATCH') {
        return http.Response(jsonEncode({'ref': 'refs/heads/main'}), 200);
      }
      if (path == '/repos/akashtyagi534-tech/chess-pro/actions/runs' && req.method == 'GET') {
        return http.Response(
          jsonEncode({
            'workflow_runs': [
              {
                'status': 'completed',
                'conclusion': 'success',
                'html_url': 'https://github.com/akashtyagi534-tech/chess-pro/actions/runs/99',
              }
            ],
          }),
          200,
        );
      }
      if (path == '/repos/akashtyagi534-tech/chess-pro/releases' && req.method == 'GET') {
        return http.Response(
          jsonEncode([
            {
              'tag_name': 'v1.0.1',
              'assets': [
                {
                  'name': 'app-arm64-v8a-release.apk',
                  'browser_download_url':
                      'https://github.com/akashtyagi534-tech/chess-pro/releases/download/v1.0.1/app-arm64-v8a-release.apk',
                }
              ],
            }
          ]),
          200,
        );
      }
      return http.Response('Not mocked: ${req.method} $path', 500);
    });

    final engine = DirectStudioEngine();
    final pushRes = await engine.pushProjectDirectToGitHub(
      token: 'ghp_test_token',
      owner: 'akashtyagi534-tech',
      repoName: 'chess-pro',
      files: const [
        GeneratedFileItem(path: 'lib/main.dart', content: 'void main() {}', language: 'dart', stageKey: 'build'),
        GeneratedFileItem(path: 'pubspec.yaml', content: 'name: chess_pro\n', language: 'yaml', stageKey: 'build'),
      ],
      client: mockClient,
    );
    expect(createdRepo, isTrue);
    expect(createdCommit, isTrue);
    expect(pushRes['created_repo'], isTrue);
    expect((pushRes['injected_files'] as List).contains('.github/workflows/build-apk.yml'), isTrue);

    final statusRes = await engine.fetchGitHubBuildStatus(
      owner: 'akashtyagi534-tech',
      repo: 'chess-pro',
      token: 'ghp_test_token',
      client: mockClient,
    );
    expect(statusRes['status'], equals('completed'));
    expect(statusRes['conclusion'], equals('success'));
    expect(statusRes['apk_name'], equals('app-arm64-v8a-release.apk'));
    expect(statusRes['apk_url'], contains('app-arm64-v8a-release.apk'));
  });

  test('DirectStudioEngine uses gemini-3.8-flash / gemini-3.5-flash-lite and auto-discovers models on HTTP 404',
      () async {
    expect(
      DirectStudioEngine.defaultGeminiModels,
      equals(['gemini-3.8-flash', 'gemini-3.5-flash-lite']),
    );

    final calledUrls = <String>[];
    final mockClient = MockClient((req) async {
      calledUrls.add('${req.method} ${req.url.path}?${req.url.query}');
      if (req.url.path.contains('gemini-3.8-flash') || req.url.path.contains('gemini-3.5-flash-lite')) {
        return http.Response('{"error":{"code":404,"message":"model deprecated"}}', 404);
      }
      if (req.url.path == '/v1beta/models') {
        return http.Response(
          jsonEncode({
            'models': [
              {
                'name': 'models/text-embedding-004',
                'supportedGenerationMethods': ['embedContent'],
              },
              {
                'name': 'models/gemini-4.0-flash',
                'supportedGenerationMethods': ['generateContent'],
              },
            ],
          }),
          200,
        );
      }
      if (req.url.path.contains('gemini-4.0-flash:streamGenerateContent')) {
        final chunk1 = jsonEncode({
          'candidates': [
            {
              'content': {
                'parts': [
                  {'text': 'Reasoning step 1\n', 'thought': true},
                ],
              },
            }
          ],
        });
        final chunk2 = jsonEncode({
          'candidates': [
            {
              'content': {
                'parts': [
                  {'text': '<<<SUMMARY>>>Built via discovery<<<END_SUMMARY>>>'},
                ],
              },
            }
          ],
        });
        return http.Response('data: $chunk1\n\ndata: $chunk2\n\n', 200);
      }
      return http.Response('Unexpected: ${req.url}', 500);
    });

    final engine = DirectStudioEngine();
    final res = await engine.streamGeminiDirect(
      apiKey: 'AIzaTestKey123',
      systemPrompt: 'sys',
      userPrompt: 'usr',
      client: mockClient,
    );
    expect(res.model, equals('gemini-4.0-flash'));
    expect(res.thought, contains('Reasoning step 1'));
    expect(res.text, contains('Built via discovery'));
    expect(calledUrls.any((u) => u.contains('gemini-3.8-flash')), isTrue);
    expect(calledUrls.any((u) => u.contains('gemini-3.5-flash-lite')), isTrue);
    expect(calledUrls.any((u) => u.contains('/v1beta/models?key=AIzaTestKey123')), isTrue);
  });
}
