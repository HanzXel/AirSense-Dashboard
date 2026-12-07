import 'package:flutter_test/flutter_test.dart';

import 'package:airsense_dashboard/main.dart';

void main() {
  testWidgets('AirSense dashboard starts in demo mode', (tester) async {
    await tester.pumpWidget(const AirSenseApp(firebaseError: 'Test mode'));
    await tester.pump();

    expect(find.textContaining('AirSense'), findsOneWidget);
  });
}
