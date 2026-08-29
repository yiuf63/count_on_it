import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'src/app_view_model.dart';
import 'src/widgets/bottom_nav_scaffold.dart';

void main() {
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
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF1E3A5F)),
        useMaterial3: true,
      ),
      darkTheme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF1E3A5F),
          brightness: Brightness.dark,
        ),
        useMaterial3: true,
      ),
      home: const BottomNavScaffold(),
    );
  }
}
