import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'src/app_view_model.dart';
import 'src/widgets/timeline_inbox_view.dart';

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
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'Count On It',
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: Colors.blue),
        useMaterial3: true,
      ),
      home: const TimelineInboxView(),
    );
  }
}
