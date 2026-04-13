import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:flutter/material.dart';
import 'package:count_on_it/src/widgets/bottom_nav_scaffold.dart';
import 'package:count_on_it/src/app_view_model.dart';

void main() {
  group('BottomNavScaffold', () {
    testWidgets('shows 4 navigation items', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: ChangeNotifierProvider(
            create: (_) => AppViewModel(),
            child: const BottomNavScaffold(),
          ),
        ),
      );

      expect(find.byIcon(Icons.home), findsOneWidget);
      expect(find.byIcon(Icons.account_balance_wallet), findsOneWidget);
      expect(find.byIcon(Icons.analytics), findsOneWidget);
      expect(find.byIcon(Icons.settings), findsOneWidget);
    });
  });
}
