import 'policy_model.dart';
import 'database_service.dart';

enum InferenceSource { cache, rule, fallback }

class InferenceResult {
  final double rate;
  final String? rateId;
  final InferenceSource source;
  final String? description;

  InferenceResult({
    required this.rate,
    this.rateId,
    required this.source,
    this.description,
  });
}

class VatInferenceEngine {
  final PolicyConfig? config;
  final DatabaseService _db = DatabaseService();

  VatInferenceEngine(this.config);

  Future<InferenceResult> infer(String merchantName) async {
    if (merchantName.isEmpty) {
      return _fallback();
    }

    // 1. Check local cache (User's history)
    final pref = await _db.getMerchantPreference(merchantName);
    if (pref != null) {
      return InferenceResult(
        rate: pref['last_rate'] as double,
        source: InferenceSource.cache,
        description: '基于您的历史记录',
      );
    }

    // 2. Check remote rules (Keywords)
    if (config != null) {
      for (final matcher in config!.matchers) {
        for (final keyword in matcher.keywords) {
          if (merchantName.contains(keyword)) {
            // Find the actual rate value from rates list if rateId is provided
            double matchedRate = 0.13; // Default
            String? matchedId = matcher.targetRateId;

            if (matcher.targetType == 'small_scale') {
              matchedRate = 0.01; // Current incentive rate
              return InferenceResult(
                rate: matchedRate,
                source: InferenceSource.rule,
                description: '检测到小规模纳税人特征',
              );
            }

            if (matchedId != null) {
              try {
                final rateObj =
                    config!.rates.firstWhere((r) => r.id == matchedId);
                matchedRate = rateObj.value;
              } catch (_) {}
            }

            return InferenceResult(
              rate: matchedRate,
              rateId: matchedId,
              source: InferenceSource.rule,
              description: '识别到行业特征',
            );
          }
        }
      }
    }

    // 3. Fallback
    return _fallback();
  }

  InferenceResult _fallback() {
    return InferenceResult(
      rate: 0.13,
      source: InferenceSource.fallback,
      description: '默认标准税率',
    );
  }
}
