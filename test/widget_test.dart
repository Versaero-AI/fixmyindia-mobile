import 'package:flutter_test/flutter_test.dart';
import 'package:fixmyindia_mobile/main.dart';

void main() {
  testWidgets(
    'shows API setup instructions before a service endpoint is configured',
    (tester) async {
      await tester.pumpWidget(const FixMyIndiaApp());
      expect(find.text('Connect the service'), findsOneWidget);
      expect(find.textContaining('API_BASE_URL'), findsOneWidget);
    },
  );
}
