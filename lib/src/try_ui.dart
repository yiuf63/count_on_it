/*
### 第三方设计系统
定义：除了 Flutter 官方提供的设计系统（Material Design 和 Cupertino Design），还有许多第三方设计系统可供选择。这些设计系统通常提供了独特的 UI 组件和主题。
示例：
fluent_ui：基于 Microsoft Fluent Design 的设计系统。
neomorphic：提供 Neumorphism 设计风格的组件。  一般 https://pub.dev/documentation/flutter_neumorphic/latest/
flutter_neumorphic：另一个实现 Neumorphism 设计风格的库。  https://pub.dev/packages/flutter_neumorphic_plus
velocity_x：一个轻量级的 UI 框架，提供了一些快速构建 UI 的工具和组件。  和material风格差不多
### 跨平台设计系统
定义：有些设计系统专注于跨平台一致性，确保应用在不同平台上（如 Android、iOS、Web、Windows 等）具有一致的外观和行为。
示例：
flutter_platform_widgets：一个库，允许你根据平台自动选择 Material Design 或 Cupertino Design 的组件。
universal_io：一个跨平台的库，提供了一些通用的 UI 组件和工具。 主要不是ui是io
*/
/*
### 第三方设计系统
定义：除了 Flutter 官方提供的设计系统（Material Design 和 Cupertino Design），还有许多第三方设计系统可供选择。这些设计系统通常提供了独特的 UI 组件和主题。
示例：
fluent_ui：基于 Microsoft Fluent Design 的设计系统。
neomorphic：提供 Neumorphism 设计风格的组件。  一般 https://pub.dev/documentation/flutter_neumorphic/latest/
flutter_neumorphic：另一个实现 Neumorphism 设计风格的库。  https://pub.dev/packages/flutter_neumorphic_plus
velocity_x：一个轻量级的 UI 框架，提供了一些快速构建 UI 的工具和组件。  和material风格差不多
### 跨平台设计系统
定义：有些设计系统专注于跨平台一致性，确保应用在不同平台上（如 Android、iOS、Web、Windows 等）具有一致的外观和行为。
示例：
flutter_platform_widgets：一个库，允许你根据平台自动选择 Material Design 或 Cupertino Design 的组件。
其实还是不能解决Windows的问题
universal_io：一个跨平台的库，提供了一些通用的 UI 组件和工具。 主要不是ui是io
*/
/*
import 'package:flutter_platform_widgets/flutter_platform_widgets.dart';
import 'package:flutter/material.dart';

void main() {
  runApp(MyApp());
}

class MyApp extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return PlatformApp(
      title: 'Flutter Platform Widgets',
      home: HomeScreen(),
    );
  }
}

class HomeScreen extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return PlatformScaffold(
      appBar: PlatformAppBar(
        title: Text('Home'),
      ),
      body: Center(
        child: ListView(children: <Widget>[
          PlatformText('Hello, World!'),
          PlatformTextButton(
            child: PlatformText('Click Me'),
            onPressed: () {
              print('Button fuck');
            },
          ),
        ]),
      ),
    );
  }
}
*/
import 'dart:io';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_platform_widgets/flutter_platform_widgets.dart';

//import 'platform_page.dart.dart';

class MyApp extends StatefulWidget {
  @override
  State<MyApp> createState() => _MyAppState();
}

class _MyAppState extends State<MyApp> {
  ThemeMode? themeMode = ThemeMode.light; // initial brightness

  @override
  Widget build(BuildContext context) {
    final materialLightTheme = ThemeData.light();
    final materialDarkTheme = ThemeData.dark();

    const darkDefaultCupertinoTheme =
        CupertinoThemeData(brightness: Brightness.dark);
    final cupertinoDarkTheme = MaterialBasedCupertinoThemeData(
      materialTheme: materialDarkTheme.copyWith(
        cupertinoOverrideTheme: CupertinoThemeData(
          brightness: Brightness.dark,
          barBackgroundColor: darkDefaultCupertinoTheme.barBackgroundColor,
          textTheme: CupertinoTextThemeData(
            primaryColor: Colors.white,
            navActionTextStyle:
                darkDefaultCupertinoTheme.textTheme.navActionTextStyle.copyWith(
              color: const Color(0xF0F9F9F9),
            ),
            navLargeTitleTextStyle: darkDefaultCupertinoTheme
                .textTheme.navLargeTitleTextStyle
                .copyWith(color: const Color(0xF0F9F9F9)),
          ),
        ),
      ),
    );
    final cupertinoLightTheme =
        MaterialBasedCupertinoThemeData(materialTheme: materialLightTheme);

    return PlatformProvider(
      settings: PlatformSettingsData(
        iosUsesMaterialWidgets: true,
        iosUseZeroPaddingForAppbarPlatformIcon: true,
      ),
      builder: (context) => PlatformTheme(
        themeMode: themeMode,
        materialLightTheme: materialLightTheme,
        materialDarkTheme: materialDarkTheme,
        cupertinoLightTheme: cupertinoLightTheme,
        cupertinoDarkTheme: cupertinoDarkTheme,
        matchCupertinoSystemChromeBrightness: true,
        onThemeModeChanged: (themeMode) {
          this.themeMode = themeMode; /* you can save to storage */
        },
        builder: (context) => PlatformApp(
          localizationsDelegates: <LocalizationsDelegate<dynamic>>[
            DefaultMaterialLocalizations.delegate,
            DefaultWidgetsLocalizations.delegate,
            DefaultCupertinoLocalizations.delegate,
          ],
          title: 'Flutter Platform Widgets',
          home: PlatformScaffold(
            body: ListView(
              children: <Widget>[
                PlatformText('PlatformText'),
                PlatformTextButton(
                  child: PlatformText('PlatformTextButton'),
                  onPressed: () {
                    print('Button Clicked');
                  },
                ),
                PlatformAppBar(
                  title: Text('PlatformAppBar'),
                ),
                Row(
                  children: [
                    PlatformCheckbox(
                        value: false,
                        tristate: true, // 允许 value 为 null
                        onChanged: (bool? value) {}),
                    PlatformSwitch(
                      onChanged: (bool value) {},
                      value: false,
                    ),
                    PlatformCircularProgressIndicator(),
                    PlatformElevatedButton(
                      child: Text("PlatformElevatedButton"),
                    ),
                    PlatformIconButton(icon: Icon(Icons.add)),
                    //PlatformIcons().book,
                    PlatformRadio(
                      value: true,
                    ),
                  ],
                ),
                PlatformListTile(
                  //不能放在Row
                  title: Text("PlatformListTile"),
                  subtitle: Text("subtitle"),
                  leading: Icon(Icons.ac_unit),
                  trailing: Icon(Icons.ac_unit),
                  onTap: () => print("PlatformListTile"),
                ),
                PlatformNavBar(
                  //导航栏
                  items: [
                    BottomNavigationBarItem(
                      icon: Icon(Icons.home),
                      label: 'Home',
                    ),
                    BottomNavigationBarItem(
                      icon: Icon(Icons.business),
                      label: 'Business',
                    ),
                  ],
                ),
                PlatformPopupMenu(options: [], icon: Icon(Icons.delete)),
                PlatformProvider(
                  builder: (BuildContext context) {
                    return Text(
                      "PlatformProvider",
                    );
                  },
                ),
                PlatformSearchBar(hintText: "PlatformSearchBar"),
                PlatformSlider(value: 0.6, onChanged: null),
                PlatformSwitch(
                  value: true,
                  onChanged: (bool) => true,
                ),
                PlatformTextButton(
                  color: Colors.amber,
                  child: Text("PlatformTextButton"),
                ),
                PlatformTextField(
                    controller: TextEditingController(),
                    hintText: "PlatformTextField"),
                PlatformTextFormField(hintText: "PlatformTextFormField"),
                PlatformText("PlatformText"),
                PlatformWidget(),
/*platformPageRoute——路由
platformPage(——页面，不能放入widget
context: context, child: Text("platformPageRoute")),
PlatformScaffold(
body: Text("PlatformScaffold"),
),
PlatformScrollbar(child: Container()),
                PlatformSliverAppBar(),
Sliver 组件被错误地放置在 Box 组件中：

Sliver 组件（如 SliverAppBar、SliverList 等）只能用于 CustomScrollView 或 NestedScrollView 中，而不能直接放置在 Column、Container 等 Box 组件中。
SliverAppBar 未正确使用：

SliverAppBar 必须作为 CustomScrollView 或 NestedScrollView 的一部分，而不能单独使用。
PlatformTabScaffold()

                PlatformTheme(
                  builder: ()=>Text(data: "PlatformTheme"),
                ),
*/
              ],
            ),
          ),
        ),
        // ),
      ) /* PlatformApp */,
    );
  }
}

//class PlatformPage extends Widget {}

void main() {
  runApp(MyApp());
}
