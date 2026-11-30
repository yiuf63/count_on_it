import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/material.dart';
import 'package:count_on_it/src/api/database_service.dart';
import 'package:count_on_it/src/widgets/bottom_nav_scaffold.dart';
import 'package:count_on_it/src/app_view_model.dart';
import 'package:provider/provider.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    DatabaseService.useTestDatabase('bottom_nav_scaffold_test.db');
  });

  group('BottomNavScaffold', () {
    testWidgets('shows 5 navigation items', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: ChangeNotifierProvider(
            create: (_) => AppViewModel(),
            child: const BottomNavScaffold(),
          ),
        ),
      );

      await tester.pump();

      expect(find.byType(NavigationDestination), findsNWidgets(5));
      // 导航栏位于底部导航条内（页面 AppBar 可能与标签同名，限定范围查找）
      expect(
        find.descendant(
            of: find.byType(NavigationBar), matching: find.text('记账')),
        findsOneWidget,
      );
      final navBar = find.descendant(
        of: find.byType(NavigationBar),
        matching: find.text('看见真税'),
      );
      expect(navBar, findsOneWidget);
      expect(
        find.descendant(
            of: find.byType(NavigationBar), matching: find.text('工资透视')),
        findsOneWidget,
      );
      expect(
        find.descendant(
            of: find.byType(NavigationBar), matching: find.text('纳税足迹')),
        findsOneWidget,
      );
      expect(
        find.descendant(
            of: find.byType(NavigationBar), matching: find.text('设置')),
        findsOneWidget,
      );
    });
  });
}
