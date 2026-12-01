import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'src/api/database_platform.dart';
import 'src/app_view_model.dart';
import 'src/design/app_theme.dart';
import 'src/widgets/bottom_nav_scaffold.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Web 端必须先装 sqflite 的 wasm factory，否则 openDatabase 直接抛
  // "databaseFactory not initialized"，应用在首帧崩溃（表现为白屏）。
  // 原生平台这里是空操作。
  await DatabasePlatform.ensureInitialized();

  runApp(
    ChangeNotifierProvider(
      create: (_) => AppViewModel(),
      child: const CountOnItApp(),
    ),
  );
}

class CountOnItApp extends StatelessWidget {
  const CountOnItApp({super.key});

  @override
  Widget build(BuildContext context) {
    final vm = context.watch<AppViewModel>();
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'Count On It',
      themeMode: vm.isDarkMode ? ThemeMode.dark : ThemeMode.light,
      // 设计系统集中在 src/design/：token、主题、共享组件。
      // 页面里不再直接写颜色、字号、圆角。
      theme: AppTheme.light(),
      darkTheme: AppTheme.dark(),
      home: const BottomNavScaffold(),
    );
  }
}
