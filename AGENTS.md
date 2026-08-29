# AGENTS.md

Guidance for agentic coding agents working in this repository.

## Project Overview

Count On It is a "personal tax footprint" tool built with Flutter (single codebase → App + Web). It helps Chinese consumers see the invisible taxes they pay, framed as "纳税光荣/贡献可见" (civic pride, not grievance). Features: invoice QR/text scanning (real tax amounts from the invoice itself), salary tax-spectrum calculation (income tax + social insurance + hidden employer contributions), tax footprint aggregation, and shareable cards.

## Commands

```bash
flutter pub get
flutter run                        # App (device/simulator required)
flutter run -d chrome              # Web build
flutter build web                  # Web output in build/web/
flutter test                       # all tests
flutter test test/vat_calculator_test.dart --name "13% rate"  # single test
flutter analyze                    # lint + type check
dart format --set-exit-if-changed .   # format check (add . without flag to apply)
flutter gen-l10n                   # after editing lib/src/localization/*.arb
```

Always run `flutter analyze`, `dart format --set-exit-if-changed .`, and `flutter test` before considering work complete.

## Architecture (V1)

### State Management
- `provider` package; single `AppViewModel` (`lib/src/app_view_model.dart`) provided in `lib/main.dart`.
- `BottomNavScaffold` (`lib/src/widgets/bottom_nav_scaffold.dart`) hosts 4 tabs: 看见真税 / 工资透视 / 纳税足迹 / 设置.

### Key modules
- `api/salary_tax_calculator.dart` — deterministic, pure-Dart salary tax spectrum (income tax brackets, social insurance rates per city profile, housing fund). No network, fully local.
- `api/invoice_parser.dart` — VAT invoice QR standard format (`01,代码,号码,不含税金额,税额,日期,校验码`).
- `api/invoice_pdf_parser.dart` — extracts amount/tax/merchant from e-invoice text.
- `api/database_service.dart` — sqflite singleton keyed by DB name, schema v4 with `onUpgrade` migrations.
- `widgets/share_card.dart` — RepaintBoundary capture + clipboard share text.

### Trust invariants (never violate)
1. Salary data never leaves the device (local calc + `shared_preferences` only).
2. Invoices: only tax facts (amount/tax/merchant + hash dedupe key) may ever be aggregated; raw invoice text and buyer info never upload.
3. No number without a source: tax amounts must come from invoice faces; estimates (V2 bill import) must label basis and range.

### Platform notes
- `google_mlkit_text_recognition`, `mobile_scanner`, `speech_to_text` are native-only. Web capture path (`kIsWeb`) uses invoice-text paste; do not add native plugin calls to the web path.

### Legacy (kept alive by tests, do not delete)
- Old bookkeeping flow: `TimelineInboxView`, `MessageProcessor`, clarification/pending-upgrade queues, `AccountManagementView`.
- Old VAT flow: `VATViewModel`, `VATCalculatorView`, entry `LegacyVATFlow`.
- Inference chain: `TaxInferenceCoordinator`, `LocalRuleEngine`, `TaxKnowledgeBase`, `TaxCalculationEngine` (basis for V2 crowdsourced rate DB).

## Testing

- DB tests require `sqflite_common_ffi` + `DatabaseService.useTestDatabase('name.db')` in `setUpAll` (see `test/database_migration_test.dart`).
- Salary profile tests need `SharedPreferences.setMockInitialValues({})`.
- Widget tests: nav labels duplicate page AppBar titles — scope finders with `find.descendant(of: find.byType(NavigationBar), ...)`.

## VAT Calculation Formula

For tax-inclusive prices: `Net = Total / (1 + Rate)`, `VAT = Total - Net`. Rates: 13% (goods), 9% (agriculture/utilities), 6% (services), plus 3% small-scale cases in the rule engine.

## Key Dependencies

`provider`, `sqflite` / `sqflite_common_ffi`, `shared_preferences`, `dio`, `fl_chart`, `mobile_scanner`, `google_mlkit_text_recognition`, `speech_to_text`, `image_picker`, `universal_io` (web-safe io), `flutter_localizations` (arb in `lib/src/localization/`, configured via `l10n.yaml`).
