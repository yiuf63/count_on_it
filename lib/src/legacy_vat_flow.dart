import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'vat_calculator_view.dart';
import 'vat_view_model.dart';

/// Explicit entry point for the legacy VAT calculator flow.
class LegacyVATFlow extends StatelessWidget {
  const LegacyVATFlow({super.key});

  @override
  Widget build(BuildContext context) {
    return ChangeNotifierProvider(
      create: (_) => VATViewModel(),
      child: const VATCalculatorView(),
    );
  }
}
