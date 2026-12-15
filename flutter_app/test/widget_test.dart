import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:replicastudio/main.dart';
import 'package:replicastudio/services/wallet_service.dart';

void main() {
  testWidgets('Replica Studio AI Pro v3.0 renders BYOK UI, Wallet, Admin & App Picker',
      (WidgetTester tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(const ReplicaStudioProApp());
    await tester.pump();

    expect(find.text('Replica Studio AI Pro'), findsOneWidget);
    expect(find.text('📦 Pick Installed App'), findsOneWidget);
    expect(find.text('👑 Admin'), findsOneWidget);
    expect(find.textContaining('💰 Wallet:'), findsOneWidget);
    expect(find.text('1. Recon'), findsNWidgets(2));
    expect(find.text('Stage Output'), findsOneWidget);
    expect(find.text('Live Preview'), findsOneWidget);
    expect(find.text('📤 Push Full Project to My GitHub'), findsOneWidget);
    expect(find.text('📦 Download Project ZIP'), findsOneWidget);
  });

  test('WalletService generates and verifies signed HMAC recharge codes', () {
    final walletSvc = WalletService();
    final code = walletSvc.generateSignedCoupon(100, nonce: 'V3TEST');
    expect(code.startsWith('RPRO-100-V3TEST-'), isTrue);
    expect(walletSvc.parseSignedCoupon(code), equals(100));
    expect(walletSvc.parseSignedCoupon('RPRO-100-V3TEST-BADSIG00'), isNull);
  });
}
