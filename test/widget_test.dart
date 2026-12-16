import 'package:flutter_test/flutter_test.dart';

import 'package:airsense_dashboard/main.dart';
import 'package:airsense_dashboard/mascot.dart';

void main() {
  testWidgets('AirSense dashboard starts in demo mode', (tester) async {
    await tester.pumpWidget(const AirSenseApp(firebaseError: 'Test mode'));
    await tester.pump();

    // The name appears in the header and on the assistant button.
    expect(find.textContaining('AirSense'), findsWidgets);
    // Airy, the air buddy, is on screen.
    expect(find.byType(AirMascot), findsOneWidget);
  });
}
