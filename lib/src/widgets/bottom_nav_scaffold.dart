import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../app_view_model.dart';
import '../tax_footprint_view.dart';
import 'invoice_home_view.dart';
import 'ledger_accounts_view.dart';
import 'ledger_home_view.dart';
import 'reports_view.dart';
import 'salary_xray_view.dart';
import 'tax_rate_table_manage_view.dart';

/// V1 主导航：看见真税 / 工资透视 / 纳税足迹 / 设置
class BottomNavScaffold extends StatelessWidget {
  const BottomNavScaffold({super.key});

  @override
  Widget build(BuildContext context) {
    return Consumer<AppViewModel>(
      builder: (context, vm, _) {
        return Scaffold(
          body: IndexedStack(
            index: vm.selectedNavIndex,
            children: const [
              LedgerHomeView(),
              InvoiceHomeView(),
              SalaryXRayView(),
              TaxFootprintView(),
              SettingsView(),
            ],
          ),
          bottomNavigationBar: NavigationBar(
            selectedIndex: vm.selectedNavIndex,
            onDestinationSelected: (index) {
              vm.setSelectedNavIndex(index);
            },
            destinations: const [
              NavigationDestination(
                icon: Icon(Icons.account_balance_wallet_outlined),
                selectedIcon: Icon(Icons.account_balance_wallet),
                label: '记账',
              ),
              NavigationDestination(
                icon: Icon(Icons.qr_code_scanner_outlined),
                selectedIcon: Icon(Icons.qr_code_scanner),
                label: '看见真税',
              ),
              NavigationDestination(
                icon: Icon(Icons.visibility_outlined),
                selectedIcon: Icon(Icons.visibility),
                label: '工资透视',
              ),
              NavigationDestination(
                icon: Icon(Icons.analytics_outlined),
                selectedIcon: Icon(Icons.analytics),
                label: '纳税足迹',
              ),
              NavigationDestination(
                icon: Icon(Icons.settings_outlined),
                selectedIcon: Icon(Icons.settings),
                label: '设置',
              ),
            ],
          ),
        );
      },
    );
  }
}

class SettingsView extends StatelessWidget {
  const SettingsView({super.key});

  @override
  Widget build(BuildContext context) {
    final vm = context.read<AppViewModel>();
    return Scaffold(
      appBar: AppBar(
        title: const Text('设置'),
      ),
      body: ListView(
        children: [
          ListTile(
            leading: const Icon(Icons.dark_mode),
            title: const Text('深色模式'),
            trailing: Switch(
              value: vm.isDarkMode,
              onChanged: (value) {
                vm.toggleDarkMode();
              },
            ),
          ),
          ListTile(
            leading: const Icon(Icons.file_download),
            title: const Text('导出数据'),
            onTap: () async {
              final messenger = ScaffoldMessenger.of(context);
              final data = await vm.exportData();
              if (data != null) {
                messenger.showSnackBar(
                  const SnackBar(content: Text('数据已导出')),
                );
              } else {
                messenger.showSnackBar(
                  const SnackBar(content: Text('导出失败，请重试')),
                );
              }
            },
          ),
          ListTile(
            leading: const Icon(Icons.rule_outlined),
            title: const Text('税率口径'),
            subtitle: Text(
              vm.taxRateCaliber,
              style: const TextStyle(fontSize: 12),
            ),
            trailing: vm.taxRateLoadError == null
                ? const Icon(Icons.check_circle_outline, size: 18)
                : const Icon(Icons.warning_amber_outlined, size: 18),
            onTap: () {
              showDialog<void>(
                context: context,
                builder: (ctx) => AlertDialog(
                  title: const Text('税率口径'),
                  content: Text(
                    '${vm.taxRateCaliber}\n\n'
                    '增值税税率与征收率随政策调整：'
                    '2018-05-01 由 17%/11% 调整为 16%/10%；'
                    '2019-04-01 调整为 13%/9%；'
                    '2026-01-01《增值税法》施行，三档 13%/9%/6%，'
                    '征收率 3%。\n\n'
                    '本版本税率以版本号发布，界面上的税额都可追溯到'
                    '对应版本与法规依据。'
                    '${vm.taxRateLoadError == null ? '' : '\n\n'
                        '注意：版本化税率表加载失败，当前使用内置兜底表。'}',
                  ),
                  actions: [
                    TextButton(
                      onPressed: () {
                        Navigator.pop(ctx);
                        Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) => const TaxRateTableManageView(),
                          ),
                        );
                      },
                      child: const Text('管理版本'),
                    ),
                    TextButton(
                      onPressed: () => Navigator.pop(ctx),
                      child: const Text('知道了'),
                    ),
                  ],
                ),
              );
            },
          ),
          ListTile(
            leading: const Icon(Icons.pie_chart_outline),
            title: const Text('报表'),
            subtitle: const Text('分类占比、收支趋势、标签汇总'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => const ReportsView()),
            ),
          ),
          ListTile(
            leading: const Icon(Icons.account_balance_wallet_outlined),
            title: const Text('账户管理'),
            subtitle: Text(
              '${vm.ledgerAccounts.length} 个账户 · '
              '净资产 ${vm.netWorth.netWorth.display}',
            ),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => const LedgerAccountsView()),
            ),
          ),
          const ListTile(
            leading: Icon(Icons.privacy_tip_outlined),
            title: Text('数据与隐私'),
            subtitle: Text(
              '工资数据仅在本设备计算与保存，永不上传。'
              '发票记录仅存于本机数据库。',
            ),
          ),
          ListTile(
            leading: const Icon(Icons.info_outline),
            title: const Text('关于'),
            onTap: () {
              showAboutDialog(
                context: context,
                applicationName: 'Count On It',
                applicationVersion: '2.0.0',
                applicationLegalese: '看见你的税负，看见你的贡献。',
              );
            },
          ),
        ],
      ),
    );
  }
}
