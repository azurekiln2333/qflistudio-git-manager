import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:git_multi_remote_core/git_multi_remote_core.dart';
import 'package:git_multi_remote_ui/git_multi_remote_ui.dart';

Widget _wrap(Widget child) => MaterialApp(home: Scaffold(body: child));

RemoteConfig _remote(
  String name, {
  List<BranchMapping> mappings = const <BranchMapping>[],
  List<String> groups = const <String>[],
}) {
  return RemoteConfig(
    name: name,
    url: 'https://example.com/$name.git',
    groups: groups,
    branchMappings: mappings,
  );
}

RemoteStatus _status(
  String name, {
  required int ahead,
  required int behind,
  String local = 'main',
  String remote = 'main',
  bool localHas = true,
  bool remoteHas = true,
}) {
  return RemoteStatus(
    remoteName: name,
    branches: <BranchAheadBehind>[
      BranchAheadBehind(
        localBranch: local,
        remoteBranch: remote,
        ahead: ahead,
        behind: behind,
        localHasBranch: localHas,
        remoteHasBranch: remoteHas,
      ),
    ],
  );
}

void main() {
  group('RemoteStatusMatrix', () {
    testWidgets('renders ahead and behind counts from injected status',
        (tester) async {
      final remotes = <RemoteConfig>[
        _remote(
          'origin',
          mappings: const <BranchMapping>[
            BranchMapping(localBranch: 'main', remoteBranch: 'main'),
          ],
        ),
      ];

      await tester.pumpWidget(
        _wrap(
          SizedBox(
            height: 600,
            child: RemoteStatusMatrix(
              remotes: remotes,
              selectedRemoteNames: const <String>{'origin'},
              onSelectionChanged: (_, __) {},
              statusFor: (_) => _status('origin', ahead: 3, behind: 1),
            ),
          ),
        ),
      );

      expect(find.text('origin'), findsOneWidget);
      expect(find.text('main → main'), findsOneWidget);
      final ahead = tester.widget<Text>(
        find.descendant(
          of: find.byKey(
            const ValueKey<String>('ahead-badge-origin-main-main'),
          ),
          matching: find.text('3'),
        ),
      );
      expect(ahead.data, '3');
      final behind = tester.widget<Text>(
        find.descendant(
          of: find.byKey(
            const ValueKey<String>('behind-badge-origin-main-main'),
          ),
          matching: find.text('1'),
        ),
      );
      expect(behind.data, '1');
    });

    testWidgets('flags a missing remote branch', (tester) async {
      await tester.pumpWidget(
        _wrap(
          SizedBox(
            height: 600,
            child: RemoteStatusMatrix(
              remotes: <RemoteConfig>[
                _remote(
                  'gitee',
                  mappings: const <BranchMapping>[
                    BranchMapping(localBranch: 'main', remoteBranch: 'main'),
                  ],
                ),
              ],
              selectedRemoteNames: const <String>{},
              onSelectionChanged: (_, __) {},
              statusFor: (_) => _status(
                'gitee',
                ahead: 0,
                behind: 0,
                remoteHas: false,
              ),
            ),
          ),
        ),
      );

      expect(find.text('remote missing'), findsOneWidget);
    });

    testWidgets('shows per-remote failure without hiding peers',
        (tester) async {
      final remotes = <RemoteConfig>[_remote('origin'), _remote('backup')];
      final results = <String, RemoteOperationResult>{
        'origin': const RemoteOperationResult(
          operation: GitOperationType.push,
          remoteName: 'origin',
          status: RemoteOperationStatus.success,
          elapsed: Duration(milliseconds: 120),
        ),
        'backup': const RemoteOperationResult(
          operation: GitOperationType.push,
          remoteName: 'backup',
          status: RemoteOperationStatus.failed,
          elapsed: Duration(milliseconds: 80),
          errorMessage: 'permission denied',
        ),
      };

      await tester.pumpWidget(
        _wrap(
          SizedBox(
            height: 600,
            child: RemoteStatusMatrix(
              remotes: remotes,
              selectedRemoteNames: const <String>{'origin', 'backup'},
              onSelectionChanged: (_, __) {},
              resultFor: (name) => results[name],
            ),
          ),
        ),
      );

      expect(find.textContaining('push succeeded'), findsOneWidget);
      expect(
        find.textContaining('push failed in 0.1s — permission denied'),
        findsOneWidget,
      );
    });

    testWidgets('toggles the row checkbox', (tester) async {
      final changes = <(String, bool)>[];
      await tester.pumpWidget(
        _wrap(
          SizedBox(
            height: 600,
            child: RemoteStatusMatrix(
              remotes: <RemoteConfig>[_remote('origin')],
              selectedRemoteNames: const <String>{},
              onSelectionChanged: (name, value) =>
                  changes.add((name, value)),
            ),
          ),
        ),
      );

      await tester.tap(
        find.byKey(const ValueKey<String>('remote-checkbox-origin')),
      );
      await tester.pump();

      expect(changes.single.$1, 'origin');
      expect(changes.single.$2, isTrue);
    });

    testWidgets('renders an empty hint when there are no remotes',
        (tester) async {
      await tester.pumpWidget(
        _wrap(
          RemoteStatusMatrix(
            remotes: const <RemoteConfig>[],
            selectedRemoteNames: const <String>{},
            onSelectionChanged: (_, __) {},
          ),
        ),
      );

      expect(
        find.text('No remotes configured for this repository.'),
        findsOneWidget,
      );
    });
  });
}
