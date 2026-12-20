import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:git_multi_remote_core/git_multi_remote_core.dart';
import 'package:git_multi_remote_ui/git_multi_remote_ui.dart';

Widget _wrap(Widget child) => MaterialApp(home: Scaffold(body: child));

CommandLogEntry _entry(
  String message, {
  CommandLogLevel level = CommandLogLevel.info,
  String? remoteName,
  GitOperationType? operation,
}) {
  return CommandLogEntry(
    timestamp: DateTime(2026, 12, 20, 6, 5, 9),
    message: message,
    level: level,
    remoteName: remoteName,
    operation: operation,
  );
}

void main() {
  group('StructuredCommandLog', () {
    testWidgets('shows an empty hint before any command runs', (tester) async {
      await tester.pumpWidget(
        _wrap(const StructuredCommandLog(entries: <CommandLogEntry>[])),
      );

      expect(find.text('No commands yet.'), findsOneWidget);
      expect(find.text('0 entries'), findsOneWidget);
    });

    testWidgets('renders redacted lines with clock, remote, and operation',
        (tester) async {
      await tester.pumpWidget(
        _wrap(
          StructuredCommandLog(
            entries: <CommandLogEntry>[
              _entry(
                'origin fetch: success [main]',
                level: CommandLogLevel.success,
                remoteName: 'origin',
                operation: GitOperationType.fetch,
              ),
              _entry('***redacted token***'),
            ],
          ),
        ),
      );

      expect(find.text('06:05:09  origin  fetch'), findsOneWidget);
      expect(find.text('origin fetch: success [main]'), findsOneWidget);
      expect(find.text('***redacted token***'), findsOneWidget);
      expect(find.text('2 entries'), findsOneWidget);
    });

    testWidgets('invokes the clear callback from the header', (tester) async {
      var cleared = 0;
      await tester.pumpWidget(
        _wrap(
          StructuredCommandLog(
            entries: <CommandLogEntry>[_entry('line')],
            onClear: () => cleared += 1,
          ),
        ),
      );

      await tester.tap(find.byKey(const ValueKey<String>('log-clear')));
      await tester.pump();

      expect(cleared, 1);
    });

    testWidgets('log entries expose a formatted clock label', (tester) async {
      final entry = _entry('x');
      expect(entry.clockLabel, '06:05:09');
      expect(entry.copyWith(level: CommandLogLevel.error).level,
          CommandLogLevel.error);
    });
  });

  group('CommandLogLevel', () {
    test('maps remote operation statuses', () {
      expect(
        CommandLogLevel.fromStatus(RemoteOperationStatus.success),
        CommandLogLevel.success,
      );
      expect(
        CommandLogLevel.fromStatus(RemoteOperationStatus.failed),
        CommandLogLevel.error,
      );
      expect(
        CommandLogLevel.fromStatus(RemoteOperationStatus.cancelled),
        CommandLogLevel.warning,
      );
      expect(
        CommandLogLevel.fromStatus(RemoteOperationStatus.skipped),
        CommandLogLevel.warning,
      );
    });
  });
}
