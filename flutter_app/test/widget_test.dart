import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:replicastudio/main.dart';
import 'package:replicastudio/services/wallet_service.dart';

void main() {
  testWidgets('Replica Studio AI Pro v4.0 renders ₹500 Wallet, Installed Apps & AntiGem Agent Feed',
      (WidgetTester tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(const ReplicaStudioProApp());
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));

    expect(find.text('Replica Studio AI Pro'), findsOneWidget);
    expect(find.textContaining('💰 Wallet: ₹500'), findsOneWidget);
    expect(find.text('👑 Admin'), findsOneWidget);
    expect(find.text('📱 Your Installed Apps'), findsOneWidget);
    expect(find.text('📂 Pick APK'), findsOneWidget);
    expect(find.text('🚀 BUILD & CLONE APP (ALL 11 STAGES)'), findsOneWidget);

    // Cluttered 11 stage pills & manual Run Stage button should NOT be rendered
    expect(find.text('Run Stage'), findsNothing);
    expect(find.text('1. Recon'), findsNothing);

    // AntiGem Agent Feed + 3 tabs + bottom chat composer + GitHub/ZIP actions
    expect(find.text('Agent Feed'), findsOneWidget);
    expect(find.text('Live Preview'), findsOneWidget);
    expect(find.text('AntiGem Autonomous Agent Workspace'), findsOneWidget);
    expect(find.text('📤 Push Full Project to My GitHub'), findsOneWidget);
    expect(find.text('📦 Download Project ZIP'), findsOneWidget);
  });

  test('WalletService grants ₹500 welcome balance (50 builds) and verifies signed codes', () async {
    SharedPreferences.setMockInitialValues({});
    final walletSvc = WalletService();
    final wallet = await walletSvc.loadWallet();
    expect(wallet.balanceInr, equals(500));
    expect(wallet.buildsLeft, equals(50));

    final code = walletSvc.generateSignedCoupon(100, nonce: 'V4TEST');
    expect(code.startsWith('RPRO-100-V4TEST-'), isTrue);
    expect(walletSvc.parseSignedCoupon(code), equals(100));
    expect(walletSvc.parseSignedCoupon('RPRO-100-V4TEST-BADSIG00'), isNull);
  });
}
