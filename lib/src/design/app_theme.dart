/// 应用主题：把 token 装进 ThemeData，成为唯一的样式来源。
///
/// ## 为什么要把组件主题也定下来
///
/// 改造前每个页面都在自己的 widget 里写 `Card` + `Padding` + `Column`，
/// 内边距、圆角、阴影各不相同。这里统一组件主题后，页面里只写语义
/// （"这是一个卡片"），不再写数值。
///
/// 重点覆盖三类高频控件：
/// - **Card**：去掉默认投影，改用细边框 —— 账本靠留白分组，不靠浮层
/// - **FilledButton / OutlinedButton**：统一高度与圆角
/// - **Divider**：统一成 1px 细线（hairline），作为列表分组的主要手段
library;

import 'package:flutter/material.dart';
import 'app_tokens.dart';

/// 构建浅色/深色主题。
abstract final class AppTheme {
  static ThemeData light() => _build(Brightness.light, AppColors.light);

  static ThemeData dark() => _build(Brightness.dark, AppColors.dark);

  static ThemeData _build(Brightness brightness, AppColors colors) {
    final isDark = brightness == Brightness.dark;

    final colorScheme = ColorScheme.fromSeed(
      seedColor: const Color(0xFF1E3A5F),
      brightness: brightness,
    ).copyWith(
      surface: colors.surface,
      onSurface: colors.ink,
      onSurfaceVariant: colors.inkMuted,
      outlineVariant: colors.hairline,
    );

    final textTheme = _textTheme(colors);

    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      colorScheme: colorScheme,
      scaffoldBackgroundColor: colors.paper,
      canvasColor: colors.paper,
      textTheme: textTheme,
      extensions: <ThemeExtension<dynamic>>[colors],
      dividerTheme: DividerThemeData(
        color: colors.hairline,
        thickness: 1,
        space: 1,
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: colors.paper,
        surfaceTintColor: Colors.transparent,
        foregroundColor: colors.ink,
        elevation: 0,
        scrolledUnderElevation: 0,
        // 标题左对齐：宽屏有了侧边导航后，居中标题会与内容列错位。
        // 手机上也左对齐更符合 Material 3 的默认阅读起点。
        centerTitle: false,
        titleTextStyle: textTheme.titleLarge?.copyWith(
          fontWeight: FontWeight.w600,
          letterSpacing: 0.2,
        ),
      ),
      // 卡片不再是"浮起来的白块"，而是"有细边框的安静容器"
      cardTheme: CardThemeData(
        color: colors.surface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.container),
          side: BorderSide(color: colors.hairline),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: colors.brand,
          foregroundColor: isDark ? const Color(0xFF0F1720) : Colors.white,
          minimumSize: const Size(0, 48),
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppRadius.control),
          ),
          textStyle: const TextStyle(fontWeight: FontWeight.w600, fontSize: 15),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: colors.ink,
          minimumSize: const Size(0, 48),
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
          side: BorderSide(color: colors.hairline),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppRadius.control),
          ),
          textStyle: const TextStyle(fontWeight: FontWeight.w500, fontSize: 15),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: colors.brand,
          textStyle: const TextStyle(fontWeight: FontWeight.w500, fontSize: 14),
        ),
      ),
      // 导航栏：与纸色底融合，不用 Material 默认的 surfaceTint
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: colors.surface,
        surfaceTintColor: Colors.transparent,
        indicatorColor: colors.brand.withValues(alpha: isDark ? 0.24 : 0.10),
        elevation: 0,
        height: 68,
        labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
        labelTextStyle: WidgetStateProperty.resolveWith((states) {
          final selected = states.contains(WidgetState.selected);
          return TextStyle(
            fontSize: 11,
            fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
            color: selected ? colors.brand : colors.inkMuted,
          );
        }),
        iconTheme: WidgetStateProperty.resolveWith((states) {
          final selected = states.contains(WidgetState.selected);
          return IconThemeData(
            size: 22,
            color: selected ? colors.brand : colors.inkMuted,
          );
        }),
      ),
      floatingActionButtonTheme: FloatingActionButtonThemeData(
        backgroundColor: colors.brand,
        foregroundColor: isDark ? const Color(0xFF0F1720) : Colors.white,
        elevation: 2,
        highlightElevation: 4,
        extendedTextStyle:
            const TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.pill),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: colors.surfaceMuted,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.md,
          vertical: AppSpacing.md,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppRadius.control),
          borderSide: BorderSide(color: colors.hairline),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppRadius.control),
          borderSide: BorderSide(color: colors.hairline),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppRadius.control),
          borderSide: BorderSide(color: colors.brand, width: 1.6),
        ),
        labelStyle: TextStyle(color: colors.inkMuted),
        helperStyle: TextStyle(color: colors.inkFaint, fontSize: 11.5),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: colors.surfaceMuted,
        selectedColor: colors.brand.withValues(alpha: isDark ? 0.30 : 0.12),
        side: BorderSide(color: colors.hairline),
        labelStyle: TextStyle(fontSize: 12.5, color: colors.ink),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.pill),
        ),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: colors.ledgerBand,
        contentTextStyle: TextStyle(color: colors.onLedgerBand),
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.control),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: colors.surface,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.container),
        ),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: colors.surface,
        surfaceTintColor: Colors.transparent,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(
            top: Radius.circular(AppRadius.summary),
          ),
        ),
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(
        color: colors.brand,
        linearTrackColor: colors.surfaceMuted,
      ),
    );
  }

  /// 字号按角色分配，而不是每处写 fontSize。
  ///
  /// 原有 12 种字号（10/11/12/13/14/15/16/18/19/24/34）收敛到 8 级：
  /// display / title / body / label / caption 各司其职。
  static TextTheme _textTheme(AppColors colors) {
    final ink = colors.ink;
    final muted = colors.inkMuted;
    final faint = colors.inkFaint;
    return TextTheme(
      // 摘要面上的大数字
      displaySmall: TextStyle(
        fontSize: 34,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.6,
        height: 1.12,
        color: ink,
        fontFeatures: AppNumeric.tabular,
      ),
      // 页面级标题
      titleLarge: TextStyle(
        fontSize: 19,
        fontWeight: FontWeight.w600,
        letterSpacing: -0.1,
        color: ink,
      ),
      // 区块标题
      titleMedium: TextStyle(
        fontSize: 15,
        fontWeight: FontWeight.w600,
        letterSpacing: 0.1,
        color: ink,
      ),
      // 列表主信息
      titleSmall: TextStyle(
        fontSize: 14,
        fontWeight: FontWeight.w500,
        color: ink,
      ),
      // 正文
      bodyMedium: TextStyle(fontSize: 14, height: 1.45, color: ink),
      // 次要说明
      bodySmall: TextStyle(fontSize: 12.5, height: 1.45, color: muted),
      // 元信息、时间戳
      labelSmall: TextStyle(
        fontSize: 11,
        height: 1.3,
        color: faint,
        letterSpacing: 0.2,
      ),
      // 金额读数（列表里的数字）
      labelLarge: TextStyle(
        fontSize: 15,
        fontWeight: FontWeight.w600,
        color: ink,
        fontFeatures: AppNumeric.tabular,
      ),
    );
  }
}
