import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_tracker/screens/login_screen.dart';

void main() {
  testWidgets('Menampilkan halaman login Arista Logistic System', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: LoginScreen(),
      ),
    );
    expect(find.text('Arista Logistic System'), findsOneWidget);
    expect(find.text('Masuk Akun Perusahaan'), findsOneWidget);
  });
}
