import 'package:flutter_test/flutter_test.dart';
import 'package:raw_lib/raw_lib.dart';
import 'package:sayin/app/app.dart';

void main() {
  testWidgets('renders the user home shell', (tester) async {
    final scope = RawScope.test();

    await tester.pumpWidget(SayinApp(scope: scope));
    expect(find.text('SAYIN'), findsOneWidget);
    expect(find.text('Chats'), findsWidgets);
    expect(find.text('Contacts'), findsOneWidget);
    expect(find.text('You'), findsOneWidget);
  });
}
