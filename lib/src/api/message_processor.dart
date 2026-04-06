import 'package:flutter/material.dart';
import 'models.dart';
import 'llm_service.dart';
import 'network_checker.dart';
import 'database_service.dart' show TaxRecord;

class ProcessResult {
  final Transaction? transaction;
  final TaxRecord? taxRecord;
  final bool needsClarification;
  final List<String> questions;
  final List<List<String>> options;
  final bool isPendingUpgrade;
  final bool isFailed;
  final String? errorMessage;

  const ProcessResult({
    this.transaction,
    this.taxRecord,
    this.needsClarification = false,
    this.questions = const [],
    this.options = const [],
    this.isPendingUpgrade = false,
    this.isFailed = false,
    this.errorMessage,
  });

  bool get isSuccess =>
      transaction != null &&
      !needsClarification &&
      !isPendingUpgrade &&
      !isFailed;

  factory ProcessResult.pendingUpgrade({
    required double amount,
    required TransactionType type,
    String? category,
  }) =>
      ProcessResult(
        transaction: Transaction(
          amount: amount,
          type: type,
          category: category,
          source: RecordSource.conversation,
          status: RecordStatus.pendingUpgrade,
        ),
        isPendingUpgrade: true,
      );

  factory ProcessResult.failed(String message) =>
      ProcessResult(isFailed: true, errorMessage: message);

  factory ProcessResult.clarification({
    required List<String> questions,
    required List<List<String>> options,
  }) =>
      ProcessResult(
        needsClarification: true,
        questions: questions,
        options: options,
      );
}

class MessageProcessor {
  final LLMService _llmService;
  final NetworkChecker _network;

  MessageProcessor({
    required LLMService llmService,
    required NetworkChecker network,
  })  : _llmService = llmService,
        _network = network;

  Future<ProcessResult> processInput({
    required String userInput,
    required List<Account> accounts,
    required List<Transaction> recentHistory,
  }) async {
    final isOnline = await _network.isOnline();
    if (isOnline) {
      try {
        final llmResponse = await _llmService.parseUserInput(
          userInput: userInput,
          accounts: accounts,
          recentHistory: recentHistory,
        );

        if (llmResponse.needsClarification) {
          return ProcessResult.clarification(
            questions: llmResponse.questions,
            options: llmResponse.options,
          );
        }

        if (llmResponse.transactionType != null && llmResponse.amount != null) {
          final tx = Transaction(
            amount: llmResponse.amount!,
            type: llmResponse.transactionType!,
            fromAccountId: llmResponse.fromAccountId,
            toAccountId: llmResponse.toAccountId,
            category: llmResponse.category,
            merchantName: llmResponse.merchantName,
            note: userInput,
            source: RecordSource.conversation,
            status: RecordStatus.confirmed,
          );

          TaxRecord? taxRecord;
          if (tx.type == TransactionType.expense &&
              llmResponse.taxRate != null) {
            taxRecord = _createTaxRecord(
              amount: llmResponse.amount!,
              rate: llmResponse.taxRate!,
              merchantName: llmResponse.merchantName,
              userNote: userInput,
              source: RecordSource.conversation,
              confidence: llmResponse.confidence,
            );
          }

          return ProcessResult(
            transaction: tx,
            taxRecord: taxRecord,
          );
        }
      } catch (e) {
        debugPrint('LLM process failed: $e');
      }
    }

    return await _fallbackToLocalRules(userInput);
  }

  Future<ProcessResult> handleClarificationReply({
    required String originalInput,
    required String userReply,
    required List<String> previousQuestions,
    required List<Account> accounts,
    required List<Transaction> recentHistory,
  }) async {
    final isOnline = await _network.isOnline();
    if (!isOnline) {
      return ProcessResult.failed('网络不可用，请稍后回复');
    }

    try {
      final llmResponse = await _llmService.handleClarificationResponse(
        originalInput: originalInput,
        userReply: userReply,
        previousQuestions: previousQuestions,
      );

      if (llmResponse.needsClarification) {
        return ProcessResult.clarification(
          questions: llmResponse.questions,
          options: llmResponse.options,
        );
      }

      if (llmResponse.transactionType != null && llmResponse.amount != null) {
        final tx = Transaction(
          amount: llmResponse.amount!,
          type: llmResponse.transactionType!,
          category: llmResponse.category,
          merchantName: llmResponse.merchantName,
          note: originalInput,
          source: RecordSource.conversation,
          status: RecordStatus.confirmed,
        );

        TaxRecord? taxRecord;
        if (tx.type == TransactionType.expense && llmResponse.taxRate != null) {
          taxRecord = _createTaxRecord(
            amount: llmResponse.amount!,
            rate: llmResponse.taxRate!,
            merchantName: llmResponse.merchantName,
            userNote: originalInput,
            source: RecordSource.conversation,
            confidence: llmResponse.confidence,
          );
        }

        return ProcessResult(transaction: tx, taxRecord: taxRecord);
      }
    } catch (e) {
      debugPrint('Clarification reply failed: $e');
    }

    return ProcessResult.failed('处理回复失败，请重试');
  }

  Future<ProcessResult> _fallbackToLocalRules(String userInput) async {
    final amountMatch = RegExp(r'(\d+\.?\d*)').firstMatch(userInput);
    if (amountMatch == null) {
      return ProcessResult.failed('无法识别金额，请包含数字');
    }

    final amount = double.tryParse(amountMatch.group(0)!) ?? 0;
    if (amount <= 0) {
      return ProcessResult.failed('金额无效');
    }

    final lower = userInput.toLowerCase();
    TransactionType type;
    if (lower.contains('转') || lower.contains('给')) {
      type = TransactionType.transfer;
    } else if (lower.contains('工资') ||
        lower.contains('收入') ||
        lower.contains('赚')) {
      type = TransactionType.income;
    } else {
      type = TransactionType.expense;
    }

    return ProcessResult.pendingUpgrade(
      amount: amount,
      type: type,
      category: type == TransactionType.expense ? '其他' : null,
    );
  }

  TaxRecord _createTaxRecord({
    required double amount,
    required double rate,
    String? merchantName,
    String? userNote,
    required RecordSource source,
    required double confidence,
  }) {
    final netAmount = amount / (1 + rate);
    final vatAmount = amount - netAmount;

    return TaxRecord(
      totalAmount: amount,
      rate: rate,
      vatAmount: vatAmount,
      netAmount: netAmount,
      dateTime: DateTime.now(),
      merchantName: merchantName,
      userNote: userNote,
      source: source,
      status: RecordStatus.confirmed,
      confidence: confidence,
    );
  }
}
