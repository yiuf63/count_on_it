import 'package:count_on_it/src/api/vat_calculator.dart';

/// Represents a consumer item with its price and VAT details.
class VATItem {
  final String id;
  final String name;
  
  /// Total amount paid (tax-inclusive).
  final double totalAmount;
  
  /// The tax rate applied (e.g., 0.13).
  final double taxRate;
  
  /// The calculation result associated with this item.
  late final VATResult vatResult;

  VATItem({
    required this.id,
    required this.name,
    required this.totalAmount,
    required this.taxRate,
  }) {
    vatResult = VATCalculator.calculate(
      totalAmount: totalAmount,
      rate: taxRate,
    );
  }

  /// Factory for creating an item from raw price and rate.
  factory VATItem.create({
    required String name,
    required double totalAmount,
    required double taxRate,
  }) {
    return VATItem(
      id: DateTime.now().millisecondsSinceEpoch.toString(),
      name: name,
      totalAmount: totalAmount,
      taxRate: taxRate,
    );
  }
}
