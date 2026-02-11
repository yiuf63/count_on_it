class VATRate {
  final String id;
  final double value;
  final String description;
  final String legalUri;

  VATRate({
    required this.id,
    required this.value,
    required this.description,
    required this.legalUri,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'value': value,
        'description': description,
        'legal_uri': legalUri,
      };

  factory VATRate.fromJson(Map<String, dynamic> json) => VATRate(
        id: json['id'] as String,
        value: (json['value'] as num).toDouble(),
        description: json['description'] as String,
        legalUri: json['legal_uri'] as String,
      );
}

class EduArticle {
  final String id;
  final String title;
  final String contentUri;

  EduArticle({
    required this.id,
    required this.title,
    required this.contentUri,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'content_uri': contentUri,
      };

  factory EduArticle.fromJson(Map<String, dynamic> json) => EduArticle(
        id: json['id'] as String,
        title: json['title'] as String,
        contentUri: json['content_uri'] as String,
      );
}

class PolicyConfig {
  final String version;
  final List<VATRate> rates;
  final List<EduArticle> articles;
  final List<TaxMatcher> matchers;

  PolicyConfig({
    required this.version,
    required this.rates,
    required this.articles,
    required this.matchers,
  });

  Map<String, dynamic> toJson() => {
        'version': version,
        'rates': rates.map((e) => e.toJson()).toList(),
        'articles': articles.map((e) => e.toJson()).toList(),
        'matchers': matchers.map((e) => e.toJson()).toList(),
      };

  factory PolicyConfig.fromJson(Map<String, dynamic> json) => PolicyConfig(
        version: json['version'] as String,
        rates: (json['rates'] as List)
            .map((e) => VATRate.fromJson(e as Map<String, dynamic>))
            .toList(),
        articles: (json['articles'] as List)
            .map((e) => EduArticle.fromJson(e as Map<String, dynamic>))
            .toList(),
        matchers: (json['matchers'] != null)
            ? (json['matchers'] as List)
                .map((e) => TaxMatcher.fromJson(e as Map<String, dynamic>))
                .toList()
            : [],
      );
}

class TaxMatcher {
  final List<String> keywords;
  final String? targetType; // e.g., 'small_scale'
  final String? targetRateId; // e.g., 'r6'

  TaxMatcher({
    required this.keywords,
    this.targetType,
    this.targetRateId,
  });

  Map<String, dynamic> toJson() => {
        'keywords': keywords,
        if (targetType != null) 'target_type': targetType,
        if (targetRateId != null) 'target_rate_id': targetRateId,
      };

  factory TaxMatcher.fromJson(Map<String, dynamic> json) => TaxMatcher(
        keywords: List<String>.from(json['keywords'] as List),
        targetType: json['target_type'] as String?,
        targetRateId: json['target_rate_id'] as String?,
      );
}
