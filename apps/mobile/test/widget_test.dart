import 'package:flutter_test/flutter_test.dart';
import 'package:raw_lib/raw_lib.dart';
import 'package:sayin/app/app.dart';
import 'package:sayin/features/health/domain/system_repository.dart';
import 'package:sayin/features/health/presentation/home_store.dart';

class FakeSystemRepository implements SystemRepository {
  @override
  Future<SystemPing> ping() async {
    return SystemPing(service: 'fake-relay', checkedAt: DateTime.utc(2026));
  }
}

void main() {
  testWidgets('renders the foundation screen and pings the backend', (
    tester,
  ) async {
    final scope = RawScope.test(
      setup: (scope) {
        scope
          ..put<SystemRepository>(FakeSystemRepository())
          ..putLazy<HomeStore>(
            (scope) => HomeStore(scope.read<SystemRepository>()),
          );
      },
    );

    await tester.pumpWidget(SayinApp(scope: scope));
    expect(find.text('Private by design.'), findsOneWidget);
    expect(find.text('Not checked yet'), findsOneWidget);

    await tester.tap(find.byTooltip('Check connection'));
    await tester.pumpAndSettle();

    expect(find.text('You are connected'), findsOneWidget);
    expect(find.text('New messages can arrive in real time.'), findsOneWidget);
  });
}
