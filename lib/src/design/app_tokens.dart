/// 设计 token：把散落的颜色、字号、间距、圆角收成一套语义系统。
///
/// ## 为什么需要这一层
///
/// 改造前的情况：四个页面 4903 行里有 102 处硬编码颜色、12 种字号、
/// 8 种圆角，且同一个"支出"概念在主页用 `0xFFC62828`、在报表用
/// `0xFFEF6C00`。`ColorScheme.fromSeed` 承担了几乎全部视觉方向，
/// 结果就是 Flutter 默认观感——每个内容块都是一个同色的圆角卡片。
///
/// ## 设计签名：「安静的账本」
///
/// 产品是"看见真税"的个人纳税足迹。它要传达的是**克制与可信**，
/// 像一本纸质账本：微暖的纸色底、清晰的墨色数字、细线分隔，
/// 强调色只留给真正重要的那一个数字和那一个操作。
///
/// 据此定下的几条：
/// - **底色偏暖、偏静**：不用蓝调容器，改用微暖的纸白
/// - **一个摘要面**：整屏只有净资产那一块有"面"（墨色横幅），
///   其余分组靠留白与细线，不再每个区块都套卡片
/// - **金额用等宽数字**：tabular figures，数字列的位数对齐，
///   ¥1,299.00 和 ¥88.00 的小数点能对齐
/// - **语义色降低饱和**：支出/收入/负债是"读数"不是"警报"，
///   只在金额与图标上着色，不给整块背景上色
/// - **圆角分角色**：摘要面 28、控件 12、列表 0（用细线）。
///   不是所有东西都 16
///
/// 深色主题同构地重映射，不是简单反色。
library;

import 'package:flutter/material.dart';

/// 间距阶梯。整数倍关系，避免任意 magic number。
abstract final class AppSpacing {
  static const double xxs = 4;
  static const double xs = 8;
  static const double sm = 12;
  static const double md = 16;
  static const double lg = 20;
  static const double xl = 24;
  static const double xxl = 32;
  static const double xxxl = 40;

  /// 页面左右安全边距。
  static const double pageGutter = 20;

  /// 底部留白：与底部导航栏保持呼吸空间。
  ///
  /// 记账入口已移到 AppBar，不再有悬浮按钮长期遮挡内容，
  /// 这里只需要常规的收尾留白。
  static const double scrollBottomInset = 32;
}

/// 断点。
///
/// 按 skill 的要求取「由内容驱动的小集合」，不按设备名分支：
/// - [compact] 以下：手机竖屏，底部导航 + 单列
/// - [medium] 以上：平板/小窗，导航栏（NavigationRail）+ 单列但限宽
/// - [expanded] 以上：桌面/宽网页，导航栏 + 内容限宽（可并排）
abstract final class AppBreakpoints {
  /// 底部导航够用的最大宽度。
  static const double compact = 600;

  /// 侧边导航栏开始合适的宽度。
  static const double medium = 900;

  /// 宽屏：内容必须限宽，否则一行横跨整屏无法阅读。
  static const double expanded = 1200;
}

/// 阅读宽度约束。
///
/// 宽屏上把内容拉到 1440px 是排版事故：一行文字跨屏几十个字，
/// 眼睛无法定位下一行。这里给正文一个上限，多出来的空间用作留白，
/// 而不是把每个元素都拉长。
abstract final class AppLayout {
  /// 单列内容的最大宽度（表单、设置、列表）。
  ///
  /// 这个值随可用宽度变化：窄屏用满，宽屏收窄。
  /// - 手机（< 600）：铺满，左右各 20 边距
  /// - 中间（600–900）：720，两侧留白开始出现
  /// - 宽屏（≥ 900，有侧边导航）：848
  ///
  /// 之所以不固定一个值：848 在 899px 窗口下只剩 51px 余量，
  /// 内容几乎铺满且底部导航很松散；而 720 在 1440px 下右侧
  /// 空出近 600px 又显得空旷。按可用宽度取值两者都能成立。
  static double readableMaxFor(double width) {
    if (width >= AppBreakpoints.medium) return 848;
    if (width >= AppBreakpoints.compact) return 720;
    return width;
  }

  /// 默认单列内容宽度上限（窄屏时的实际值由 [readableMaxFor] 决定）。
  static const double readableMax = 848;

  /// 带指标/图表的页面可以更宽一些。
  static const double dashboardMax = 1120;

  /// 是否为宽屏（用侧边导航）。
  static bool usesRail(double width) => width >= AppBreakpoints.medium;

  /// 是否为紧凑屏（手机）。
  static bool isCompact(double width) => width < AppBreakpoints.compact;
}

/// 圆角角色。
///
/// 刻意不做成"一个值用到底"：摘要面需要更圆的轮廓表达"这是主视觉"，
/// 控件需要克制，列表根本不该有独立轮廓。
abstract final class AppRadius {
  /// 摘要面（净资产横幅）。整屏唯一的大圆角。
  static const double summary = 28;

  /// 控件：按钮、输入框、选择器。
  static const double control = 12;

  /// 次级容器：图表底、内嵌小面板。
  static const double container = 16;

  /// 胶囊：标签、状态徽章。
  static const double pill = 999;
}

/// 产品语义色。
///
/// 与 `ColorScheme` 的分工：`ColorScheme` 表达 Material 角色的
/// primary/surface/error；这里表达**账本语义**——支出、收入、负债、
/// 这些 Flutter 主题里没有、但本产品每一屏都要用的概念。
@immutable
class AppColors extends ThemeExtension<AppColors> {
  const AppColors({
    required this.paper,
    required this.surface,
    required this.surfaceMuted,
    required this.hairline,
    required this.ink,
    required this.inkMuted,
    required this.inkFaint,
    required this.ledgerBand,
    required this.onLedgerBand,
    required this.brand,
    required this.expense,
    required this.income,
    required this.liability,
    required this.warning,
    required this.positive,
    required this.onBandExpense,
    required this.onBandIncome,
    required this.onBandLiability,
  });

  /// 页面底色。微暖的纸白，比纯白柔和。
  final Color paper;

  /// 卡片/摘要面底色。
  final Color surface;

  /// 次级表面：图表底、内嵌面板。
  final Color surfaceMuted;

  /// 分隔细线。列表分组靠它而不是卡片投影。
  final Color hairline;

  /// 主文字。
  final Color ink;

  /// 次要文字。
  final Color inkMuted;

  /// 三级文字：单位、辅助说明。
  final Color inkFaint;

  /// 摘要横幅底色（墨色）。
  final Color ledgerBand;

  /// 摘要横幅上的文字。
  final Color onLedgerBand;

  /// 品牌强调色。
  final Color brand;

  /// 支出读数。
  final Color expense;

  /// 收入读数。
  final Color income;

  /// 负债读数。
  final Color liability;

  /// 警示。
  final Color warning;

  /// 正向/达成。
  final Color positive;

  /// 摘要面（墨色底）上的支出读数。
  ///
  /// **不能**直接复用 [expense]：深底 + 深色前景的对比度只有 1.9:1，
  /// 远低于 WCAG AA 的 4.5:1（实测于报表页摘要面，数字几乎看不清）。
  /// 摘要面需要一套提亮过的同色相读数色。
  final Color onBandExpense;

  /// 摘要面上的收入读数。
  final Color onBandIncome;

  /// 摘要面上的负债读数。
  final Color onBandLiability;

  /// 浅色主题。
  static const AppColors light = AppColors(
    paper: Color(0xFFF7F6F3),
    surface: Color(0xFFFFFFFF),
    surfaceMuted: Color(0xFFF0EEE9),
    hairline: Color(0xFFE2DFD8),
    ink: Color(0xFF1C1B18),
    inkMuted: Color(0xFF6B6861),
    inkFaint: Color(0xFF9A968D),
    ledgerBand: Color(0xFF1E3A5F),
    onLedgerBand: Color(0xFFF4F2ED),
    brand: Color(0xFF1E3A5F),
    expense: Color(0xFFA8442A),
    income: Color(0xFF2F6B4F),
    liability: Color(0xFF8A5A18),
    warning: Color(0xFF97601B),
    positive: Color(0xFF2F6B4F),
    // 与 #1E3A5F 墨色底的对比度：5.83 / 6.82 / 7.15（均 > 4.5）
    onBandExpense: Color(0xFFF0A792),
    onBandIncome: Color(0xFF8FD6B4),
    onBandLiability: Color(0xFFE8C88A),
  );

  /// 深色主题：暖黑而非纯黑，墨色横幅改为稍亮的藏蓝。
  static const AppColors dark = AppColors(
    paper: Color(0xFF151412),
    surface: Color(0xFF1E1D1A),
    surfaceMuted: Color(0xFF26241F),
    hairline: Color(0xFF34312B),
    ink: Color(0xFFF0EDE7),
    inkMuted: Color(0xFFA8A39A),
    inkFaint: Color(0xFF736F67),
    ledgerBand: Color(0xFF243F63),
    onLedgerBand: Color(0xFFF0EDE7),
    brand: Color(0xFF9BB8DC),
    expense: Color(0xFFE08C74),
    income: Color(0xFF7FBFA0),
    liability: Color(0xFFD9A65C),
    warning: Color(0xFFD9A65C),
    positive: Color(0xFF7FBFA0),
    // 与 #243F63 的对比度：5.96 / 6.33 / 7.99
    onBandExpense: Color(0xFFF0B49E),
    onBandIncome: Color(0xFF8FD6B4),
    onBandLiability: Color(0xFFE8C88A),
  );

  /// 从 context 取。主题里一定注册过，取不到就回退到浅色。
  static AppColors of(BuildContext context) {
    final ext = Theme.of(context).extension<AppColors>();
    return ext ?? light;
  }

  @override
  AppColors copyWith({
    Color? paper,
    Color? surface,
    Color? surfaceMuted,
    Color? hairline,
    Color? ink,
    Color? inkMuted,
    Color? inkFaint,
    Color? ledgerBand,
    Color? onLedgerBand,
    Color? brand,
    Color? expense,
    Color? income,
    Color? liability,
    Color? warning,
    Color? positive,
    Color? onBandExpense,
    Color? onBandIncome,
    Color? onBandLiability,
  }) {
    return AppColors(
      paper: paper ?? this.paper,
      surface: surface ?? this.surface,
      surfaceMuted: surfaceMuted ?? this.surfaceMuted,
      hairline: hairline ?? this.hairline,
      ink: ink ?? this.ink,
      inkMuted: inkMuted ?? this.inkMuted,
      inkFaint: inkFaint ?? this.inkFaint,
      ledgerBand: ledgerBand ?? this.ledgerBand,
      onLedgerBand: onLedgerBand ?? this.onLedgerBand,
      brand: brand ?? this.brand,
      expense: expense ?? this.expense,
      income: income ?? this.income,
      liability: liability ?? this.liability,
      warning: warning ?? this.warning,
      positive: positive ?? this.positive,
      onBandExpense: onBandExpense ?? this.onBandExpense,
      onBandIncome: onBandIncome ?? this.onBandIncome,
      onBandLiability: onBandLiability ?? this.onBandLiability,
    );
  }

  @override
  AppColors lerp(ThemeExtension<AppColors>? other, double t) {
    if (other is! AppColors) return this;
    Color mix(Color a, Color b) => Color.lerp(a, b, t)!;
    return AppColors(
      paper: mix(paper, other.paper),
      surface: mix(surface, other.surface),
      surfaceMuted: mix(surfaceMuted, other.surfaceMuted),
      hairline: mix(hairline, other.hairline),
      ink: mix(ink, other.ink),
      inkMuted: mix(inkMuted, other.inkMuted),
      inkFaint: mix(inkFaint, other.inkFaint),
      ledgerBand: mix(ledgerBand, other.ledgerBand),
      onLedgerBand: mix(onLedgerBand, other.onLedgerBand),
      brand: mix(brand, other.brand),
      expense: mix(expense, other.expense),
      income: mix(income, other.income),
      liability: mix(liability, other.liability),
      warning: mix(warning, other.warning),
      positive: mix(positive, other.positive),
      onBandExpense: mix(onBandExpense, other.onBandExpense),
      onBandIncome: mix(onBandIncome, other.onBandIncome),
      onBandLiability: mix(onBandLiability, other.onBandLiability),
    );
  }
}

/// 金额排版：等宽数字，保证小数点对齐。
abstract final class AppNumeric {
  /// 给 Text 的金额样式套上等宽数字特性。
  ///
  /// 账本里数字列必须能纵向对齐，否则 ¥1,299.00 与 ¥88.00 的小数点
  /// 错开，扫读成本立刻上升。
  static const List<FontFeature> tabular = [FontFeature.tabularFigures()];
}
