import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'timeline_inbox_view.dart';
import 'account_management_view.dart';
import '../tax_footprint_view.dart';
import '../app_view_model.dart';

class BottomNavScaffold extends StatelessWidget {
  const BottomNavScaffold({super.key});

  @override
  Widget build(BuildContext context) {
    return Consumer<AppViewModel>(
      builder: (context, vm, _) {
        return Scaffold(
          body: IndexedStack(
            index: vm.selectedNavIndex,
            children: [
              const TimelineInboxView(),
              const AccountManagementView(),
              const TaxFootprintView(),
              const SettingsView(),
            ],
          ),
          bottomNavigationBar: NavigationBar(
            selectedIndex: vm.selectedNavIndex,
            onDestinationSelected: (index) {
              vm.setSelectedNavIndex(index);
            },
            destinations: const [
              NavigationDestination(
                icon: Icon(Icons.home_outlined),
                selectedIcon: Icon(Icons.home),
                label: '首页',
              ),
              NavigationDestination(
                icon: Icon(Icons.account_balance_wallet_outlined),
                selectedIcon: Icon(Icons.account_balance_wallet),
                label: '账户',
              ),
              NavigationDestination(
                icon: Icon(Icons.analytics_outlined),
                selectedIcon: Icon(Icons.analytics),
                label: '分析',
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
              final data = await vm.exportData();
              if (data != null) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('数据已导出')),
                );
              } else {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('导出失败，请重试')),
                );
              }
            },
          ),
          ListTile(
            leading: const Icon(Icons.info_outline),
            title: const Text('关于'),
            onTap: () {
              showAboutDialog(
                context: context,
                applicationName: '记账有方',
                applicationVersion: '1.0.0',
                applicationLegalese: '© 2024 Count On It',
              );
            },
          ),
        ],
      ),
    );
  }
}
