import 'invoice_pdf_parser.dart';
import 'invoice_llm_parser.dart';

class InvoiceParserCoordinator {
  final InvoicePdfParser _pdfParser;
  final InvoiceLLMParser? _llmParser;

  InvoiceParserCoordinator({
    InvoicePdfParser? pdfParser,
    InvoiceLLMParser? llmParser,
  })  : _pdfParser = pdfParser ?? InvoicePdfParser(),
        _llmParser = llmParser;

  Future<InvoiceParseResult?> parse({
    String? text,
    String? imageBase64,
  }) async {
    if (text != null) {
      final result = _pdfParser.parseText(text);
      if (result != null) return result;
    }

    if (_llmParser != null && imageBase64 != null) {
      return await _llmParser.parseImage(imageBase64);
    }

    return null;
  }
}
