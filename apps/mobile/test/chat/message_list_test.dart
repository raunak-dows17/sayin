// Flutter 3.50 Material migration in tests.
// ignore_for_file: deprecated_member_use, migrate_design_widgets
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sayin/features/chat/domain/message_repository.dart';
import 'package:sayin/features/chat/presentation/message_list.dart';

LocalMessage _message(
  int index, {
  MessageDirection direction = MessageDirection.incoming,
}) {
  return LocalMessage(
    id: 'message-$index',
    chatId: 'chat',
    peerUserId: 'peer',
    senderUserId: direction == MessageDirection.outgoing ? 'self' : 'peer',
    body: 'Message number $index with enough text to make a real bubble.',
    sentAt: DateTime.utc(2026, 1, 1, 12, index % 60),
    direction: direction,
    state: MessageState.delivered,
  );
}

Widget _app(List<LocalMessage> messages) {
  return MaterialApp(
    home: Scaffold(
      body: ChatMessageList(messages: messages, theme: ThemeData.light()),
    ),
  );
}

void main() {
  testWidgets('opens at the newest message and follows appended messages', (
    tester,
  ) async {
    final messages = List<LocalMessage>.generate(20, _message);
    await tester.pumpWidget(_app(messages));
    await tester.pumpAndSettle();

    final position = tester
        .state<ScrollableState>(find.byType(Scrollable))
        .position;
    expect(
      position.pixels,
      greaterThanOrEqualTo(position.maxScrollExtent - 10),
    );

    await tester.pumpWidget(_app(<LocalMessage>[...messages, _message(20)]));
    await tester.pumpAndSettle();
    expect(
      position.pixels,
      greaterThanOrEqualTo(position.maxScrollExtent - 10),
    );
  });

  testWidgets('does not move history when the reader is scrolled up', (
    tester,
  ) async {
    final messages = List<LocalMessage>.generate(20, _message);
    await tester.pumpWidget(_app(messages));
    await tester.pumpAndSettle();

    final position = tester
        .state<ScrollableState>(find.byType(Scrollable))
        .position;
    await tester.drag(find.byType(Scrollable), const Offset(0, 300));
    await tester.pumpAndSettle();

    final readingAt = position.pixels;
    expect(position.extentAfter, greaterThan(120));

    await tester.pumpWidget(_app(<LocalMessage>[...messages, _message(20)]));
    await tester.pumpAndSettle();
    expect(position.pixels, closeTo(readingAt, 1));

    // Sending is an explicit request to return to the conversation's end.
    await tester.pumpWidget(
      _app(<LocalMessage>[
        ...messages,
        _message(20),
        _message(21, direction: MessageDirection.outgoing),
      ]),
    );
    await tester.pumpAndSettle();
    expect(
      position.pixels,
      greaterThanOrEqualTo(position.maxScrollExtent - 10),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('offers older history and reports paging progress', (
    tester,
  ) async {
    final messages = List<LocalMessage>.generate(3, _message);
    var loads = 0;

    Widget app({required bool hasOlder, required bool loadingOlder}) {
      return MaterialApp(
        home: Scaffold(
          body: ChatMessageList(
            messages: messages,
            theme: ThemeData.light(),
            hasOlder: hasOlder,
            loadingOlder: loadingOlder,
            onLoadOlder: () => loads++,
          ),
        ),
      );
    }

    await tester.pumpWidget(app(hasOlder: true, loadingOlder: false));
    await tester.pumpAndSettle();
    expect(find.text('Load older messages'), findsOneWidget);
    await tester.tap(find.text('Load older messages'));
    expect(loads, 1);

    await tester.pumpWidget(app(hasOlder: true, loadingOlder: true));
    await tester.pump();
    expect(find.text('Load older messages'), findsNothing);
    expect(
      find.descendant(
        of: find.byType(ListView),
        matching: find.byType(CircularProgressIndicator),
      ),
      findsOneWidget,
    );
  });
}
