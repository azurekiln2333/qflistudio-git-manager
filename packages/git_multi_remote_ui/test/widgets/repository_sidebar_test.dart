import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:git_multi_remote_ui/git_multi_remote_ui.dart';

import '../support/fakes.dart';

Widget _wrap(Widget child) => MaterialApp(home: Scaffold(body: child));

void main() {
  group('RepositorySidebar', () {
    testWidgets('shows an empty hint when no repository is managed',
        (tester) async {
      await tester.pumpWidget(
        _wrap(
          RepositorySidebar(
            repositories: const <ManagedRepository>[],
            selectedPath: null,
            onSelected: (_) {},
          ),
        ),
      );

      expect(find.text('Add a local repository to begin.'), findsOneWidget);
      expect(find.text('Repositories'), findsOneWidget);
    });

    testWidgets('reports the tapped repository', (tester) async {
      final selected = <ManagedRepository>[];
      final repos = <ManagedRepository>[
        ManagedRepository(path: '/work/alpha'),
        ManagedRepository(path: '/work/beta', displayName: 'Beta Repo'),
      ];

      await tester.pumpWidget(
        _wrap(
          RepositorySidebar(
            repositories: repos,
            selectedPath: '/work/alpha',
            onSelected: selected.add,
          ),
        ),
      );

      expect(find.text('alpha'), findsOneWidget);
      expect(find.text('Beta Repo'), findsOneWidget);

      await tester.tap(find.text('Beta Repo'));
      await tester.pump();

      expect(selected.single.path, '/work/beta');
    });

    testWidgets('filters by name and path', (tester) async {
      final repos = <ManagedRepository>[
        ManagedRepository(path: '/work/alpha'),
        ManagedRepository(path: '/other/beta'),
      ];

      await tester.pumpWidget(
        _wrap(
          RepositorySidebar(
            repositories: repos,
            selectedPath: '/work/alpha',
            onSelected: (_) {},
          ),
        ),
      );

      await tester.enterText(
        find.byKey(const ValueKey<String>('repository-search-field')),
        'other',
      );
      await tester.pump();

      expect(find.text('beta'), findsOneWidget);
      expect(find.text('alpha'), findsNothing);
    });

    testWidgets('shows a filter hint when nothing matches', (tester) async {
      await tester.pumpWidget(
        _wrap(
          RepositorySidebar(
            repositories: <ManagedRepository>[
              ManagedRepository(path: '/work/alpha'),
            ],
            selectedPath: '/work/alpha',
            onSelected: (_) {},
          ),
        ),
      );

      await tester.enterText(
        find.byKey(const ValueKey<String>('repository-search-field')),
        'zzz',
      );
      await tester.pump();

      expect(find.text('No repository matches the filter.'), findsOneWidget);
    });
  });

  group('ManagedRepository', () {
    test('derives labels and keys tolerantly', () {
      expect(
        const ManagedRepository(path: r'E:\work\my-repo').label,
        'my-repo',
      );
      expect(
        const ManagedRepository(path: '/work/repo/', displayName: 'Custom')
            .label,
        'Custom',
      );
      expect(
        const ManagedRepository(path: '/work/repo/').key,
        '/work/repo',
      );
      expect(repositorySelectionKey(r'E:\work\repo'),
          'E:/work/repo');
    });
  });
}
