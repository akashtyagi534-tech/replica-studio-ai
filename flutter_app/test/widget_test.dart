import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:replicastudio/main.dart';

void main() {
  testWidgets('Replica Studio AI Pro renders executive studio UI', (WidgetTester tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(const ReplicaStudioProApp());
    await tester.pump();

    expect(find.text('Replica Studio AI Pro'), findsOneWidget);
    expect(find.text('1. Recon'), findsNWidgets(2));
    expect(find.text('Stage Output'), findsOneWidget);
    expect(find.text('Live Preview'), findsOneWidget);
    expect(find.text('📤 Push Full Project to My GitHub'), findsOneWidget);
    expect(find.text('📦 Download Project ZIP'), findsOneWidget);
  });
}
