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

  /// 把完整的间接税结果映射成记录。
  ///
  /// v5 起不再丢弃消费税与附加税：`IndirectTaxResult` 已经算出了
  /// 增值税 + 消费税 + 附加税的完整构成，此前只落增值税一项，
  /// 导致烟酒油类消费的统计口径系统性偏小。
  static TaxRecord? fromIndirectTaxResult({
    required IndirectTaxResult result,
    String? merchantName,
  }) {
    final vat = result.vat;
    if (vat == null) return null;

    final consumptionTax = result.consumptionTax?.amount ?? 0;
    final surcharges = result.surcharges?.total ?? 0;

    return TaxRecord(
      totalAmount: result.input.paidAmount,
      rate: vat.rate,
      vatAmount: vat.amount,
      consumptionTaxAmount: consumptionTax,
      surchargeAmount: surcharges,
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
