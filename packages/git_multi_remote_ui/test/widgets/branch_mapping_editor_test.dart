import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:git_multi_remote_core/git_multi_remote_core.dart';
import 'package:git_multi_remote_ui/git_multi_remote_ui.dart';

void main() {
  group('BranchMappingEditor', () {
    testWidgets('adds a mapping and reports it upward', (tester) async {
      final batches = <List<BranchMapping>>[];
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: BranchMappingEditor(
              mappings: const <BranchMapping>[],
              onChanged: batches.add,
            ),
          ),
        ),
      );

      await tester.enterText(
        find.byKey(const ValueKey<String>('branch-mapping-local')),
        'main',
      );
      await tester.enterText(
        find.byKey(const ValueKey<String>('branch-mapping-remote')),
        'trunk',
      );
      await tester.tap(
        find.byKey(const ValueKey<String>('branch-mapping-add')),
      );
      await tester.pump();

      expect(batches.single.single.localBranch, 'main');
      expect(batches.single.single.remoteBranch, 'trunk');
    });

    testWidgets('rejects an incomplete mapping', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: BranchMappingEditor(
              mappings: const <BranchMapping>[],
              onChanged: (_) {},
            ),
          ),
        ),
      );

      await tester.tap(
        find.byKey(const ValueKey<String>('branch-mapping-add')),
      );
      await tester.pump();

      expect(
        find.byKey(const ValueKey<String>('branch-mapping-error')),
        findsOneWidget,
      );
      expect(
        find.text('Both local and remote branch are required.'),
        findsOneWidget,
      );
    });

    testWidgets('rejects a duplicate local branch', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: BranchMappingEditor(
              mappings: const <BranchMapping>[
                BranchMapping(localBranch: 'main', remoteBranch: 'main'),
              ],
              onChanged: (_) {},
            ),
          ),
        ),
      );

      await tester.enterText(
        find.byKey(const ValueKey<String>('branch-mapping-local')),
        'main',
      );
      await tester.enterText(
        find.byKey(const ValueKey<String>('branch-mapping-remote')),
        'backup',
      );
      await tester.tap(
        find.byKey(const ValueKey<String>('branch-mapping-add')),
      );
      await tester.pump();

      expect(
        find.text('Local branch "main" is already mapped.'),
        findsOneWidget,
      );
    });

    testWidgets('deletes an existing mapping through its chip', (tester) async {
      final batches = <List<BranchMapping>>[];
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: BranchMappingEditor(
              mappings: const <BranchMapping>[
                BranchMapping(localBranch: 'main', remoteBranch: 'main'),
              ],
              onChanged: batches.add,
            ),
          ),
        ),
      );

      await tester.tap(find.byIcon(Icons.cancel));
      await tester.pump();

      expect(batches.single, isEmpty);
    });
  });

  group('RemoteEditorDialog', () {
    testWidgets('saves name, url, policies, mappings, and groups',
        (tester) async {
      RemoteConfig? saved;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () async {
                  saved = await RemoteEditorDialog.show(
                    context,
                    availableGroups: const <String>['backup'],
                  );
                },
                child: const Text('open'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byKey(const ValueKey<String>('remote-name-field')),
        'gitee',
      );
      await tester.enterText(
        find.byKey(const ValueKey<String>('remote-url-field')),
        'https://gitee.com/org/repo.git',
      );
      await tester.enterText(
        find.byKey(const ValueKey<String>('mapping-local-field')),
        'main',
      );
      await tester.enterText(
        find.byKey(const ValueKey<String>('mapping-remote-field')),
        'main',
      );
      await tester.tap(
        find.byKey(const ValueKey<String>('mapping-add-button')),
      );
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey<String>('group-chip-backup')));
      await tester.pump();

      await tester.tap(
        find.byKey(const ValueKey<String>('remote-save-button')),
      );
      await tester.pumpAndSettle();

      expect(saved, isNotNull);
      expect(saved!.name, 'gitee');
      expect(saved!.url, 'https://gitee.com/org/repo.git');
      expect(saved!.groups, contains('backup'));
      expect(saved!.branchMappings.single.localBranch, 'main');
      expect(saved!.pushPolicy, PushPolicy.currentBranchOnly);
      expect(saved!.fetchPolicy, FetchPolicy.allHeads);
    });

    testWidgets('rejects URLs that embed credentials', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => RemoteEditorDialog.show(context),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byKey(const ValueKey<String>('remote-name-field')),
        'origin',
      );
      await tester.enterText(
        find.byKey(const ValueKey<String>('remote-url-field')),
        'https://user:secret@example.com/repo.git',
      );
      await tester.tap(
        find.byKey(const ValueKey<String>('remote-save-button')),
      );
      await tester.pumpAndSettle();

      expect(
        find.text(
          'URLs must not embed credentials. Store them in the credential vault.',
        ),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey<String>('remote-editor-dialog')),
        findsOneWidget,
      );
    });

    testWidgets('rejects a duplicate remote name', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => RemoteEditorDialog.show(
                  context,
                  knownRemotes: const <String>['origin'],
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byKey(const ValueKey<String>('remote-name-field')),
        'origin',
      );
      await tester.enterText(
        find.byKey(const ValueKey<String>('remote-url-field')),
        'https://example.com/repo.git',
      );
      await tester.tap(
        find.byKey(const ValueKey<String>('remote-save-button')),
      );
      await tester.pumpAndSettle();

      expect(find.text('A remote named "origin" already exists.'),
          findsOneWidget);
    });

    testWidgets('cancels without returning a remote', (tester) async {
      RemoteConfig? saved;
      var completed = false;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () async {
                  saved = await RemoteEditorDialog.show(context);
                  completed = true;
                },
                child: const Text('open'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey<String>('remote-cancel-button')),
      );
      await tester.pumpAndSettle();

      expect(completed, isTrue);
      expect(saved, isNull);
    });
  });
}
