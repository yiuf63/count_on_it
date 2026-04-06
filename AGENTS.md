# AGENTS.md

Guidance for agentic coding agents working in this repository.

## Project Overview

Count On It is a Flutter mobile app helping Chinese consumers understand VAT (value-added tax) embedded in purchases. Features: VAT calculation, receipt OCR scanning, tax footprint tracking, and educational content. Targets Android, iOS, Web, Linux, macOS, and Windows.

## Commands

```bash
# Install dependencies
flutter pub get

# Run the app (requires connected device or simulator)
flutter run

# Run all tests
flutter test

# Run a single test file
flutter test test/vat_calculator_test.dart

# Run a single test by name (uses --name flag with regex)
flutter test test/vat_calculator_test.dart --name "13% rate"

# Run tests with coverage
flutter test --coverage

# Analyze code (lint + type check)
flutter analyze

# Format code (check only, no changes)
dart format --set-exit-if-changed .

# Format code (apply changes)
dart format .

# Generate localization files (after editing arb files)
flutter gen-l10n
```

Always run `flutter analyze` and `dart format --set-exit-if-changed .` before considering work complete. Tests must pass with `flutter test`.

## Architecture

### State Management
- `provider` package for state management
- `VATViewModel` (`lib/src/vat_view_model.dart`) is the main ViewModel, exposed via `ChangeNotifier`
- Views consume via `Provider.of<VATViewModel>(context)` or `context.read<VATViewModel>()`
- `MultiProvider` is set up in `lib/main.dart`

### Data Layer (`lib/src/api/`)
- `VATCalculator`: Pure calculation logic for tax-inclusive price decomposition
- `DatabaseService`: SQLite persistence via `sqflite` (singleton pattern, lazy init)
- `PolicyService`: Remote policy config from GitHub, cached locally
- `PolicyConfig` / `PolicyModel`: Models for tax rates, articles, matchers, categories
- `OCRParser`: Parses recognized text into structured receipt data
- `TaxInferenceCoordinator`: Orchestrates tax inference pipeline
- `LocalRuleEngine` / `TaxInferenceAgent`: Rule-based and LLM-based tax inference
- `InvoiceParser`: Parses invoice images/text
- `NetworkChecker`, `OfflineQueueProcessor`: Network awareness and offline queue

### Views (`lib/src/`)
- `VATCalculatorView`: Main calculator screen
- `TaxFootprintView`: Historical tax contribution summary
- `EducationalCenterView`: VAT educational content
- `VATDetailsView`: Calculation logic breakdown
- `ArticleDetailView`: Individual article view
- `SettingsView` / `SettingsController` / `SettingsService`: Settings feature
- `widgets/`: Reusable components (`VATResultCard`, `OCRScannerView`, `OCRResultDialog`, etc.)

### Configuration Flow
Policy config loads: local cache -> bundled asset -> remote update. Tax rates update without app rebuilds.

### Localization
ARB files in `lib/src/localization/`. Configured via `l10n.yaml`. Generated file: `app_localizations.dart`.

## Code Style

Follow Effective Dart. Use `flutter_lints` (configured in `analysis_options.yaml`).

### Naming
- `lowerCamelCase` for variables, functions, methods, parameters
- `UpperCamelCase` for classes, enums, typedefs, extensions
- `lowercase_with_underscores` for file and directory names
- Prefix private members with `_` (Dart convention)

### Imports
- Use `package:` imports for package dependencies: `import 'package:flutter/material.dart';`
- Use relative imports within `lib/src/`: `import 'indirect_tax_models.dart';`
- Group imports: dart: first, then package:, then relative — separated by blank lines
- Use `show` to limit imports when only needing specific symbols

### Types
- Prefer explicit types on public APIs (fields, method signatures)
- Use `final` for local variables not reassigned
- Use `const` for compile-time constants and widget constructors
- Use `late` sparingly; prefer nullable types with null checks
- Models use `fromJson` / `toJson` factory pattern for serialization

### Error Handling
- Use `try`/`catch` for async operations that may fail (DB, network, parsing)
- Log errors with `debugPrint` in production code; use descriptive messages
- Return sensible defaults on failure (e.g., empty list, null) rather than crashing
- Use `whereType<T>()` to filter nulls from parsed collections

### Widgets
- Prefer `StatelessWidget` over `StatefulWidget` when possible
- Use `const` constructors on widgets and child widgets
- Use `super.key` parameter syntax (Dart 3+)
- Extract private builder methods as `_buildXxx` methods within the widget class

### General
- Keep classes focused: one file per primary class
- Use `///` doc comments on public APIs
- Chinese comments are acceptable (codebase is bilingual)
- Prefer immutable data: use `final` fields on model classes

## Testing

Tests live in `test/`. Use `flutter_test` for both unit and widget tests.

### Test Patterns
- Use `group()` to organize related tests
- Use descriptive test names: `test('should calculate VAT for 13% rate', ...)`
- Unit tests for pure logic: `vat_calculator_test.dart`, `policy_model_test.dart`, `ocr_parser_test.dart`
- Widget tests use `WidgetTester.pumpWidget()` with `MaterialApp` wrapper
- Mock dependencies where possible; avoid real DB/network in unit tests
- Use `sqflite_common_ffi` for testing SQLite logic

### Test Files
- `vat_calculator_test.dart` — VAT calculation logic
- `policy_model_test.dart` — JSON serialization/deserialization
- `ocr_parser_test.dart` — Receipt text parsing
- `vat_result_card_test.dart`, `ocr_result_dialog_test.dart` — Widget tests
- `widget_test.dart`, `unit_test.dart` — Starter/template tests

## VAT Calculation Formula

For tax-inclusive prices:
```
Net Amount = Total / (1 + Rate)
VAT Amount = Total - Net Amount
```

Supported rates: 13% (standard goods), 9% (agriculture/utilities), 6% (services).

## Key Dependencies

- `provider` — State management
- `sqflite` / `sqflite_common_ffi` — SQLite database
- `dio` — HTTP client
- `google_mlkit_text_recognition` — OCR
- `mobile_scanner` — Barcode scanning
- `fl_chart` — Charts
- `flutter_markdown_plus` — Markdown rendering
- `url_launcher` — External links
