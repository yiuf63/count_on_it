import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'vat_view_model.dart';
import 'article_detail_view.dart';

class EducationalCenterView extends StatelessWidget {
  const EducationalCenterView({super.key});

  @override
  Widget build(BuildContext context) {
    final viewModel = context.watch<VATViewModel>();
    final articles = viewModel.policyConfig?.articles ?? [];

    return Scaffold(
      appBar: AppBar(
        title: const Text('增值税科普中心'),
        centerTitle: true,
      ),
      body: articles.isEmpty
          ? _buildEmptyState(context)
          : ListView.separated(
              padding: const EdgeInsets.all(24),
              itemCount: articles.length,
              separatorBuilder: (_, __) => const SizedBox(height: 16),
              itemBuilder: (context, index) {
                final article = articles[index];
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
          const Text('正在加载科普内容...', style: TextStyle(fontSize: 16)),
        ],
      ),
    );
  }
}
