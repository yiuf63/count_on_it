import 'dart:convert';
import 'dart:io';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';
import 'ocr_parser.dart';
import 'invoice_llm_parser.dart';

class ImageOCRService {
  final TextRecognizer _recognizer = TextRecognizer();

  Future<String> recognizeText(String imagePath) async {
    final inputImage = InputImage.fromFilePath(imagePath);
    final recognizedText = await _recognizer.processImage(inputImage);
    return recognizedText.text;
  }

  Future<OCRResult?> parseReceipt(String imagePath) async {
    final text = await recognizeText(imagePath);
    final parser = OCRParser();
    final result = parser.parse(text);

    if (result.totalAmount > 0) {
      return result;
    }

    return null;
  }

  Future<OCRResult?> parseReceiptWithLLMFallback(
    String imagePath,
    String apiKey,
  ) async {
    final text = await recognizeText(imagePath);
    final parser = OCRParser();
    var result = parser.parse(text);

    if (result.totalAmount == 0) {
      final file = File(imagePath);
      final bytes = await file.readAsBytes();
      final base64 = _bytesToBase64(bytes);
      final llmParser = InvoiceLLMParser(apiKey: apiKey);
      final llmResult = await llmParser.parseImage(base64);
      if (llmResult != null) {
        result = OCRResult(
          totalAmount: llmResult.amount,
          merchantName: llmResult.merchantName,
        );
      }
    }

    return result;
  }

  String _bytesToBase64(List<int> bytes) {
    return base64Encode(bytes);
  }

  void dispose() {
    _recognizer.close();
  }
}
