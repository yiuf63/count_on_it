import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'src/vat_calculator_view.dart';
import 'src/vat_view_model.dart';
import 'src/settings/settings_controller.dart';
import 'src/settings/settings_service.dart';

void main() async {
  // Set up the SettingsController, which will glue user settings to multiple
  // Flutter Widgets.
  final settingsController = SettingsController(SettingsService());

  // Load the user's preferred theme while the splash screen is displayed.
  await settingsController.loadSettings();

  runApp(
    MultiProvider(
      providers: [
        ChangeNotifierProvider(create: (_) => VATViewModel()),
        ChangeNotifierProvider.value(value: settingsController),
      ],
      child: const VATApp(),
    ),
  );
}

class VATApp extends StatelessWidget {
  const VATApp({super.key});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: context.read<SettingsController>(),
      builder: (context, child) {
        return MaterialApp(
          title: 'Count On It',
          debugShowCheckedModeBanner: false,
          theme: ThemeData(
            useMaterial3: true,
            colorScheme: ColorScheme.fromSeed(
              seedColor: const Color(0xFF0D47A1),
              brightness: Brightness.light,
            ),
          ),
          darkTheme: ThemeData(
            useMaterial3: true,
            colorScheme: ColorScheme.fromSeed(
              seedColor: const Color(0xFF0D47A1),
              brightness: Brightness.dark,
            ),
          ),
          themeMode: context.read<SettingsController>().themeMode,
          home: const VATCalculatorView(),
        );
      },
    );
  }
}
