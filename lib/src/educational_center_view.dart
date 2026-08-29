import 'package:flutter/material.dart';

import 'article_detail_view.dart';
import 'api/policy_model.dart';
import 'api/policy_service.dart';

class EducationalCenterView extends StatefulWidget {
  const EducationalCenterView({super.key});

  @override
  State<EducationalCenterView> createState() => _EducationalCenterViewState();
}

class _EducationalCenterViewState extends State<EducationalCenterView> {
  final PolicyService _policyService = PolicyService();
  List<EduArticle> _articles = <EduArticle>[];
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    _loadArticles();
  }

  Future<void> _loadArticles() async {
    if (_policyService.currentConfig == null) {
      await _policyService.init();
    }

    if (!mounted) return;

    setState(() {
      _articles = _policyService.currentConfig?.articles ?? <EduArticle>[];
      _isLoading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('增值税科普中心'),
        centerTitle: true,
      ),
      body: _isLoading
          ? _buildEmptyState(context)
          : ListView.separated(
              padding: const EdgeInsets.all(24),
              itemCount: _articles.length,
              separatorBuilder: (_, __) => const SizedBox(height: 16),
              itemBuilder: (context, index) {
                final article = _articles[index];
                return Card(
                  elevation: 0,
                  color: Theme.of(context).colorScheme.surfaceContainerHighest,
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16)),
                  child: ListTile(
                    contentPadding: const EdgeInsets.all(16),
                    title: Text(
                      article.title,
                      style: const TextStyle(
                          fontWeight: FontWeight.bold, fontSize: 18),
                    ),
                    trailing: const Icon(Icons.arrow_forward_ios, size: 16),
                    onTap: () {
                      Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => ArticleDetailView(article: article),
                        ),
                      );
                    },
                  ),
                );
              },
            ),
    );
  }

  Widget _buildEmptyState(BuildContext context) {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(Icons.library_books_outlined,
              size: 64, color: Theme.of(context).colorScheme.outline),
          const SizedBox(height: 16),
          Text(
            _isLoading ? '正在加载科普内容...' : '暂无科普内容',
            style: const TextStyle(fontSize: 16),
          ),
        ],
      ),
    );
  }
}
