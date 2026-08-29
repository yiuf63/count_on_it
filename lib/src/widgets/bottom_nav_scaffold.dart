import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../app_view_model.dart';
import '../tax_footprint_view.dart';
import 'invoice_home_view.dart';
import 'salary_xray_view.dart';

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
