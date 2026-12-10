import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

import '../test/qa/live_https_booking_test.dart' show runLiveBookingSuite;

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('Android package can use the isolated HTTPS booking API',
      (tester) async {
    await tester.runAsync(
      () => runLiveBookingSuite(useDevicePreferences: true),
    );
  });
}
