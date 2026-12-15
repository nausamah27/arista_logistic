import 'package:flutter_test/flutter_test.dart';
import 'package:material_tracker/main.dart';

void main() {
  testWidgets('Menampilkan halaman awal pilihan role', (WidgetTester tester) async {
    await tester.pumpWidget(const MaterialTrackerApp());
    expect(find.text('Sistem Pengiriman Material'), findsOneWidget);
  });
}
