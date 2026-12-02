import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../app_view_model.dart';
import '../design/app_tokens.dart';
import '../design/ledger_components.dart';
import '../tax_footprint_view.dart';
import 'invoice_home_view.dart';
import 'ledger_accounts_view.dart';
import 'ledger_home_view.dart';
import 'reports_view.dart';
import 'salary_xray_view.dart';
import 'tax_rate_table_manage_view.dart';

/// 主导航：记账 / 看见真税 / 工资透视 / 纳税足迹 / 设置。
///
/// ## 响应式导航
///
/// 按可用宽度切换导航形态，不按设备名分支：
/// - 窄（< 600）：底部 `NavigationBar`，手机竖屏
/// - 宽（≥ 900）：左侧 `NavigationRail`，平板/桌面/宽网页
/// - 中间宽度保持底部导航（rail 在这个宽度会挤压内容）
///
/// 选中状态存在 `AppViewModel.selectedNavIndex`，两种形态共享同一个
/// 状态源，所以窗口缩放跨断点时选中项不会丢。
class BottomNavScaffold extends StatelessWidget {
  const BottomNavScaffold({super.key});

  static const List<_NavItem> _items = [
    _NavItem('记账', Icons.account_balance_wallet_outlined,
        Icons.account_balance_wallet),
    _NavItem('看见真税', Icons.qr_code_scanner_outlined, Icons.qr_code_scanner),
    _NavItem('工资透视', Icons.visibility_outlined, Icons.visibility),
    _NavItem('纳税足迹', Icons.analytics_outlined, Icons.analytics),
    _NavItem('设置', Icons.settings_outlined, Icons.settings),
  ];

  @override
  Widget build(BuildContext context) {
    return Consumer<AppViewModel>(
      builder: (context, vm, _) {
        final width = MediaQuery.sizeOf(context).width;
        final useRail = AppLayout.usesRail(width);

        final pages = const [
          LedgerHomeView(),
          InvoiceHomeView(),
          SalaryXRayView(),
          TaxFootprintView(),
          SettingsView(),
        ];

        final body = IndexedStack(
          index: vm.selectedNavIndex,
          children: pages,
        );

        if (useRail) {
          return Scaffold(
            body: Row(
              children: [
                _AppNavigationRail(
                  items: _items,
                  selectedIndex: vm.selectedNavIndex,
                  onSelected: vm.setSelectedNavIndex,
                ),
                const VerticalDivider(width: 1, thickness: 1),
                Expanded(child: body),
              ],
            ),
          );
        }

        return Scaffold(
          body: body,
          bottomNavigationBar: NavigationBar(
            selectedIndex: vm.selectedNavIndex,
            onDestinationSelected: vm.setSelectedNavIndex,
            destinations: [
              for (final item in _items)
                NavigationDestination(
                  icon: Icon(item.icon),
                  selectedIcon: Icon(item.selectedIcon),
                  label: item.label,
                ),
            ],
          ),
        );
      },
    );
  }
}

/// 导航项定义，两种形态共用，避免标签/图标两处维护。
class _NavItem {
  const _NavItem(this.label, this.icon, this.selectedIcon);
  final String label;
  final IconData icon;
  final IconData selectedIcon;
}

/// 宽屏侧边导航栏。
class _AppNavigationRail extends StatelessWidget {
  const _AppNavigationRail({
    required this.items,
    required this.selectedIndex,
    required this.onSelected,
  });

  final List<_NavItem> items;
  final int selectedIndex;
  final ValueChanged<int> onSelected;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final theme = Theme.of(context);

    return Container(
      width: 96,
      color: colors.surface,
      child: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(vertical: AppSpacing.lg),
              child: Text(
                '记账有方',
                style: theme.textTheme.labelSmall?.copyWith(
                  letterSpacing: 1,
                  color: colors.inkMuted,
                ),
              ),
            ),
            Expanded(
              child: ListView(
                padding: EdgeInsets.zero,
                children: [
                  for (var i = 0; i < items.length; i++)
                    _RailTile(
                      item: items[i],
                      selected: i == selectedIndex,
                      onTap: () => onSelected(i),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _RailTile extends StatelessWidget {
  const _RailTile({
    required this.item,
    required this.selected,
    required this.onTap,
  });

  final _NavItem item;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final theme = Theme.of(context);
    final fg = selected ? colors.brand : colors.inkMuted;

    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.xs,
        vertical: 2,
      ),
      child: Material(
        color: selected
            ? colors.brand.withValues(alpha: 0.10)
            : Colors.transparent,
        borderRadius: BorderRadius.circular(AppRadius.control),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(AppRadius.control),
          child: Semantics(
            selected: selected,
            button: true,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Column(
                children: [
                  Icon(
                    selected ? item.selectedIcon : item.icon,
                    size: 22,
                    color: fg,
                  ),
                  const SizedBox(height: 4),
                  Text(
                    item.label,
                    textAlign: TextAlign.center,
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: fg,
                      fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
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
      // 设置项必须限宽：宽屏下 ListTile 横跨整屏时，右侧开关/箭头
      // 离标签几百像素，眼睛要来回扫（实测 1440px）。
      body: ReadableWidth(
        maxWidth: AppLayout.readableMax,
        child: ListView(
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
            const SizedBox(height: AppSpacing.xl),
          ],
        ),
      ),
    );
  }
}
