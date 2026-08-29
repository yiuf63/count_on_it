import 'database_service.dart';
import 'indirect_tax_models.dart';
import 'models.dart' as models;
import 'vat_calculator.dart';

class TaxRecordMapper {
  static TaxRecord fromVatResult({
    required VATResult result,
    String? merchantName,
  }) {
    return TaxRecord(
      totalAmount: result.totalAmount,
      rate: result.rate,
      vatAmount: result.vatAmount,
      netAmount: result.netAmount,
      dateTime: DateTime.now(),
      merchantName: merchantName,
    );
  }

  static TaxRecord? fromIndirectTaxResult({
    required IndirectTaxResult result,
    String? merchantName,
  }) {
    final vat = result.vat;
    if (vat == null) return null;

    return TaxRecord(
      totalAmount: result.input.paidAmount,
      rate: vat.rate,
      vatAmount: vat.amount,
      netAmount: result.input.paidAmount - vat.amount,
      dateTime: result.input.timestamp,
      merchantName:
          merchantName ?? result.merchant?.name ?? result.input.merchantName,
      userNote: result.input.userDescription ?? result.input.ocrText,
      source: _mapRecordSource(result.input.source),
      status: _mapRecordStatus(result.grade),
      confidence: result.confidence,
      imagePath: result.input.imagePath,
    );
  }

  static models.RecordSource _mapRecordSource(InputSource source) {
    switch (source) {
      case InputSource.manual:
        return models.RecordSource.manual;
      case InputSource.ocrScan:
        return models.RecordSource.image;
      case InputSource.invoiceQR:
        return models.RecordSource.invoicePdf;
      case InputSource.voice:
        return models.RecordSource.voice;
    }
  }

  static models.RecordStatus _mapRecordStatus(ResultGrade grade) {
    switch (grade) {
      case ResultGrade.confirmed:
        return models.RecordStatus.confirmed;
      case ResultGrade.estimated:
        return models.RecordStatus.estimated;
      case ResultGrade.insufficient:
        return models.RecordStatus.failed;
    }
  }
}
