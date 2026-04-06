# Phase 2: 电子发票 PDF 解析 Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Add ability to upload PDF invoices (electronic) and extract structured tax data (amount, tax, rate) for accurate bookkeeping.

**Architecture:** Two-layer pipeline: 1) Programmatic parsing (pdfplumber) tries first; 2) If fails, fallback to LLM vision (Qwen-VL via Alibaba Cloud API).

**Tech Stack:** Flutter, `pdfplumber` (or `syncfusion_pdf`), `dio` for HTTP, `image_picker` for file selection, Alibaba Cloud Qwen-VL API.

---

## File Structure

### New files

| File | Responsibility |
|------|---------------|
| `lib/src/api/invoice_pdf_parser.dart` | Programmatic PDF parsing with regex patterns |
| `lib/src/api/invoice_llm_parser.dart` | LLM-based PDF parsing (Qwen-VL) |
| `lib/src/api/invoice_parser_coordinator.dart` | Coordinates programmatic → LLM fallback |
| `lib/src/widgets/invoice_upload_button.dart` | UI button for uploading invoice |
| `lib/src/widgets/invoice_preview_dialog.dart` | Preview parsed invoice data before saving |

### Modified files

| File | Change |
|------|--------|
| `lib/src/app_view_model.dart` | Add invoice processing method, integrate with timeline |
| `lib/src/widgets/chat_input_bar.dart` | Add invoice upload button |
| `pubspec.yaml` | Add `pdfplumber` or `syncfusion_pdf` (Flutter PDF library) |

---

## Dependency Setup

Add to `pubspec.yaml`:
```yaml
dependencies:
  pdfx: ^2.6.0  # For rendering PDF pages to images
  # OR
  syncfusion_flutter_pdfviewer: ^27.1.48  # Paid but powerful
```

For LLM:
- Use existing `dio` already in project
- Add Qwen-VL API integration (already have `LLMService` infrastructure)

---

### Task 1: InvoicePdfParser — Programmatic PDF Text Extraction

**Files:**
- Create: `lib/src/api/invoice_pdf_parser.dart`
- Test: `test/invoice_pdf_parser_test.dart`

- [ ] **Step 1: Write test for programmatic parser**

```dart
// test/invoice_pdf_parser_test.dart
import 'package:flutter_test/flutter_test.dart';
import 'package:count_on_it/src/api/invoice_pdf_parser.dart';

void main() {
  group('InvoicePdfParser', () {
    test('extracts amount and tax from standard invoice text', () {
      final parser = InvoicePdfParser();
      final text = '''
        购买方名称: XXX公司
        金额: 113.00
        税额: 13.00
        价税合计: 113.00
      ''';
      final result = parser.parseText(text);
      expect(result?.amount, 113.0);
      expect(result?.tax, 13.0);
    });

    test('returns null for non-invoice text', () {
      final parser = InvoicePdfParser();
      final result = parser.parseText('这是一个普通的文本');
      expect(result, isNull);
    });
  });
}
```

- [ ] **Step 2: Run test to verify it fails**

```bash
flutter test test/invoice_pdf_parser_test.dart
```
Expected: FAIL — `invoice_pdf_parser.dart` doesn't exist yet.

- [ ] **Step 3: Implement InvoicePdfParser**

```dart
// lib/src/api/invoice_pdf_parser.dart
class InvoicePdfParser {
  /// Result of parsing
  InvoiceParseResult? parseText(String text) {
    // 1. Check if it looks like an invoice
    if (! _isInvoice(text)) return null;

    // 2. Extract fields with regex
    final amount = _extractAmount(text);
    final tax = _extractTax(text);
    final rate = _extractRate(text, amount, tax);
    final merchant = _extractMerchant(text);

    if (amount == null) return null;

    return InvoiceParseResult(
      amount: amount,
      tax: tax ?? 0,
      rate: rate,
      merchantName: merchant,
      rawText: text,
    );
  }

  bool _isInvoice(String text) {
    // Look for invoice keywords
    final keywords = ['发票', '增值税', '税额', '价税合计'];
    return keywords.any((k) => text.contains(k));
  }

  double? _extractAmount(String text) {
    // Match "金额: 113.00" or "金额  113.00"
    final regex = RegExp(r'金额[：:\s]+([\d]+\.?[\d]*)');
    final match = regex.firstMatch(text);
    if (match == null) return null;
    return double.tryParse(match.group(1)!);
  }

  double? _extractTax(String text) {
    final regex = RegExp(r'税额[：:\s]+([\d]+\.?[\d]*)');
    final match = regex.firstMatch(text);
    if (match == null) return null;
    return double.tryParse(match.group(1)!);
  }

  double? _extractRate(String text, double? amount, double? tax) {
    if (amount == null || tax == null || amount == 0) return null;
    return tax / (amount - tax);
  }

  String? _extractMerchant(String text) {
    // Look for "销售方名称: XXX"
    final regex = RegExp(r'销售方名称[：:\s]+(.+)');
    final match = regex.firstMatch(text);
    return match?.group(1)?.trim();
  }
}

class InvoiceParseResult {
  final double amount;
  final double tax;
  final double? rate;
  final String? merchantName;
  final String rawText;

  InvoiceParseResult({
    required this.amount,
    required this.tax,
    this.rate,
    this.merchantName,
    required this.rawText,
  });
}
```

- [ ] **Step 4: Run test to verify it passes**

```bash
flutter test test/invoice_pdf_parser_test.dart
```
Expected: PASS

- [ ] **Step 5: Run flutter analyze**

```bash
flutter analyze
```

- [ ] **Step 6: Commit**

```bash
git add lib/src/api/invoice_pdf_parser.dart test/invoice_pdf_parser_test.dart
git commit -m "feat: add programmatic PDF invoice parser"
```

---

### Task 2: InvoiceLLMParser — LLM Vision Parsing (Qwen-VL)

**Files:**
- Create: `lib/src/api/invoice_llm_parser.dart`
- Test: `test/invoice_llm_parser_test.dart`

- [ ] **Step 1: Write test (mocked)**

```dart
// test/invoice_llm_parser_test.dart
import 'package:flutter_test/flutter_test.dart';
import 'package:count_on_it/src/api/invoice_llm_parser.dart';

void main() {
  group('InvoiceLLMParser', () {
    test('parses invoice image via LLM', () async {
      // This would normally call the API, but we mock it for unit test
      final parser = InvoiceLLMParser(apiKey: 'test-key');
      // We can't easily test the API call, so we test the response parsing
      final jsonResponse = '''
      {
        "amount": 113.0,
        "tax": 13.0,
        "rate": 0.13,
        "merchant_name": "海底捞"
      }
      ''';
      final result = parser.parseLlmResponse(jsonResponse);
      expect(result?.amount, 113.0);
      expect(result?.tax, 13.0);
    });
  });
}
```

- [ ] **Step 2: Run test to verify it fails**

```bash
flutter test test/invoice_llm_parser_test.dart
```
Expected: FAIL — `invoice_llm_parser.dart` doesn't exist yet.

- [ ] **Step 3: Implement InvoiceLLMParser**

```dart
// lib/src/api/invoice_llm_parser.dart
import 'dart:convert';
import 'package:dio/dio.dart';
import 'llm_config.dart';

class InvoiceLLMParser {
  final Dio _httpClient;
  final LLMConfig _config;

  InvoiceLLMParser({
    required String apiKey,
    String baseUrl = 'https://dashscope.aliyuncs.com/api/v1', // Alibaba Cloud
  })  : _config = LLMConfig(apiKey: apiKey),
        _httpClient = Dio(BaseOptions(
          baseUrl: baseUrl,
          headers: {
            'Authorization': 'Bearer $apiKey',
            'Content-Type': 'application/json',
          },
          connectTimeout: const Duration(seconds: 30),
          receiveTimeout: const Duration(seconds: 60),
        ));

  /// Parse invoice image (base64) via LLM
  Future<InvoiceParseResult?> parseImage(String imageBase64) async {
    final prompt = '''
请从这张发票图片中提取以下信息，返回 JSON：
- amount: 金额（数字）
- tax: 税额（数字）
- rate: 税率（数字，如 0.13）
- merchant_name: 销售方名称（字符串）

只返回 JSON，不要其他内容。
''';

    try {
      final response = await _httpClient.post(
        '/services/aigc/multimodal-generation/generation',
        data: {
          'model': 'qwen-vl-plus',
          'input': {
            'messages': [
              {
                'role': 'user',
                'content': [
                  {'image': 'data:image/jpeg;base64,$imageBase64'},
                  {'text': prompt},
                ]
              }
            ]
          },
          'parameters': {
            'temperature': 0.1,
            'max_tokens': 500,
          }
        },
      );

      final content = response.data['output']['choices'][0]['message']['content'];
      return parseLlmResponse(content);
    } catch (e) {
      return null;
    }
  }

  /// Parse LLM JSON response
  InvoiceParseResult? parseLlmResponse(String jsonString) {
    try {
      // Clean markdown
      String clean = jsonString.trim();
      if (clean.startsWith('```json')) clean = clean.substring(7);
      if (clean.startsWith('```')) clean = clean.substring(3);
      if (clean.endsWith('```')) clean = clean.substring(0, clean.length - 3);
      clean = clean.trim();

      final data = jsonDecode(clean) as Map<String, dynamic>;
      return InvoiceParseResult(
        amount: (data['amount'] as num).toDouble(),
        tax: (data['tax'] as num).toDouble(),
        rate: (data['rate'] as num?)?.toDouble(),
        merchantName: data['merchant_name'] as String?,
        rawText: jsonString,
      );
    } catch (e) {
      return null;
    }
  }
}
```

- [ ] **Step 4: Run test to verify it passes**

```bash
flutter test test/invoice_llm_parser_test.dart
```

- [ ] **Step 5: Run flutter analyze**

```bash
flutter analyze
```

- [ ] **Step 6: Commit**

```bash
git add lib/src/api/invoice_llm_parser.dart test/invoice_llm_parser_test.dart
git commit -m "feat: add LLM-based invoice parser (Qwen-VL)"
```

---

### Task 3: InvoiceParserCoordinator — Fallback Pipeline

**Files:**
- Create: `lib/src/api/invoice_parser_coordinator.dart`

- [ ] **Step 1: Implement Coordinator**

```dart
// lib/src/api/invoice_parser_coordinator.dart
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

  /// Main entry: parse invoice from text or image
  /// Tries programmatic first, then LLM fallback
  Future<InvoiceParseResult?> parse({
    String? text,
    String? imageBase64,
  }) async {
    // 1. Try programmatic parsing on text
    if (text != null) {
      final result = _pdfParser.parseText(text);
      if (result != null) return result;
    }

    // 2. Fallback to LLM if available
    if (_llmParser != null && imageBase64 != null) {
      return await _llmParser!.parseImage(imageBase64);
    }

    // 3. Try LLM on text (if no image)
    if (_llmParser != null && text != null) {
       // Convert text to pseudo-image or just return null
       // For now, return null
    }

    return null;
  }
}
```

- [ ] **Step 2: Commit**

```bash
git add lib/src/api/invoice_parser_coordinator.dart
git commit -m "feat: add InvoiceParserCoordinator with programmatic → LLM fallback"
```

---

### Task 4: UI Integration — Upload Button & Preview

**Files:**
- Modify: `lib/src/widgets/chat_input_bar.dart`
- Create: `lib/src/widgets/invoice_upload_button.dart` (optional, can be integrated into ChatInputBar)

- [ ] **Step 1: Add upload button to ChatInputBar**

Modify `lib/src/widgets/chat_input_bar.dart`:

```dart
// Add new button in the row
IconButton(
  icon: const Icon(Icons.receipt_long),
  onPressed: () {
    // Open file picker for PDF
    _pickInvoice();
  },
  tooltip: '上传发票',
),

// Add method
Future<void> _pickInvoice() async {
  final picker = ImagePicker();
  // Allow PDF
  final file = await picker.pickMedia(); // Handles both images and PDF
  if (file != null) {
    widget.onInvoiceSelected(file);
  }
}
```

- [ ] **Step 2: Update ChatInputBar signature**

```dart
// lib/src/widgets/chat_input_bar.dart
class ChatInputBar extends StatefulWidget {
  // ... existing params
  final Function(String text) onTextSubmitted;
  final Function(XFile image) onImageSelected;
  final Function(dynamic file)? onInvoiceSelected; // NEW

  const ChatInputBar({
    // ...
    this.onInvoiceSelected,
  });
}
```

- [ ] **Step 3: Connect to AppViewModel**

In `lib/src/app_view_model.dart`:

```dart
// Add method
Future<void> processInvoiceInput(dynamic file) async {
  // 1. Convert PDF to text (using pdfx) or pass to coordinator
  // 2. Call coordinator.parse()
  // 3. Create transaction + tax record
  // 4. Save to timeline
}
```

- [ ] **Step 4: Commit**

```bash
git add lib/src/widgets/chat_input_bar.dart lib/src/app_view_model.dart
git commit -m "feat: add invoice upload button to chat input bar"
```

---

### Task 5: Integration — Save to Timeline

**Files:**
- Modify: `lib/src/app_view_model.dart`

- [ ] **Step 1: Implement processInvoiceInput**

In `lib/src/app_view_model.dart`, add:

```dart
Future<void> processInvoiceInput(dynamic file) async {
  // Show processing card
  _timelineItems.insert(0, TimelineItem.processing());
  notifyListeners();

  try {
    // 1. Extract text from PDF (simplified: use file path or bytes)
    // For MVP, we assume we have the text or image
    // Full implementation would use pdfx to render PDF pages

    // 2. Parse via coordinator
    final coordinator = InvoiceParserCoordinator(
      llmParser: _llmService != null ? InvoiceLLMParser(apiKey: _llmService!._config.apiKey) : null,
    );

    final result = await coordinator.parse(
      text: await _extractTextFromFile(file), // Implement this helper
    );

    if (result != null) {
      // 3. Create transaction
      final tx = Transaction(
        amount: result.amount,
        type: TransactionType.expense,
        category: '发票消费',
        merchantName: result.merchantName,
        source: RecordSource.invoicePdf,
        status: RecordStatus.confirmed,
      );

      // 4. Create tax record
      if (result.rate != null) {
        final taxRecord = TaxRecord(
          totalAmount: result.amount,
          rate: result.rate!,
          vatAmount: result.tax,
          netAmount: result.amount - result.tax,
          dateTime: DateTime.now(),
          merchantName: result.merchantName,
          source: RecordSource.invoicePdf,
          status: RecordStatus.confirmed,
          confidence: 1.0, // Invoice is confirmed
        );
        await _db.insertRecord(taxRecord);
      }

      // 5. Save transaction
      await _accountService.recordTransaction(tx);

      // 6. Reload timeline
      await _loadData();
    } else {
      _timelineItems.insert(0, TimelineItem.error('无法解析发票，请重试'));
    }
  } catch (e) {
    _timelineItems.insert(0, TimelineItem.error('解析发票失败: $e'));
  }

  notifyListeners();
}
```

- [ ] **Step 2: Commit**

```bash
git add lib/src/app_view_model.dart
git commit -m "feat: integrate invoice parsing into timeline workflow"
```

---

### Task 6: Final Verification

- [ ] **Step 1: Run flutter analyze**

```bash
flutter analyze
```

- [ ] **Step 2: Run tests**

```bash
flutter test
```

- [ ] **Step 3: Run the app**

```bash
flutter run
```

- [ ] **Step 4: Test manually**
- Upload a PDF invoice
- Verify it appears in timeline
- Verify tax is calculated correctly
- Verify confidence is "confirmed" (1.0)

- [ ] **Step 5: Commit**

```bash
git add .
git commit -m "feat: Phase 2 complete — PDF invoice parsing"
```
