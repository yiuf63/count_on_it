/// 金额值类型：整数分。
///
/// ## 为什么必须换掉 double
///
/// 现有 `Transaction.amount` / `Account.currentBalance` 都是 `double`。
/// 记账软件里这是硬伤：`0.1 + 0.2 != 0.3`，几百笔交易累加后余额会漂几分钱，
/// 而用户对账时的第一反应就是「余额不对」。
///
/// 现代人的账还更复杂：信用卡账单分摊、分期手续费、跨币种、按比例分账——
/// 每一处都是浮点误差的放大器。所以新代码一律用整数分，
/// 只在**展示边界**转成字符串。
///
/// 旧数据（double 字段）在读取时用 [Money.fromYuan] 转成分，
/// 不做追溯修正：历史余额本来就是按当时的口径记的。
library;

/// 金额，单位为「分」。
class Money implements Comparable<Money> {
  const Money(this.cents);

  /// 零元。
  static const Money zero = Money(0);

  /// 从元字符串解析，例如 `"12.34"`、`"-5"`、`"¥1,299.00"`。
  ///
  /// 走字符串拆位而不是 `double.parse`：后者会把 `0.07` 解析成
  /// `0.07000000000000001`，再乘 100 取整就可能差一分。
  /// 解析失败返回 null，由调用方决定报错还是当 0。
  static Money? tryParseYuan(String raw) {
    var s = raw.trim();
    if (s.isEmpty) return null;
    s = s.replaceAll(RegExp(r'[¥￥]'), '').replaceAll(',', '').trim();
    if (s.isEmpty) return null;

    final negative = s.startsWith('-');
    if (negative || s.startsWith('+')) s = s.substring(1);
    if (!RegExp(r'^\d+(\.\d{0,2})?$').hasMatch(s)) return null;

    final parts = s.split('.');
    final yuan = int.tryParse(parts[0]);
    if (yuan == null) return null;
    var cents = 0;
    if (parts.length == 2 && parts[1].isNotEmpty) {
      cents = int.tryParse(parts[1].padRight(2, '0')) ?? 0;
    }
    final total = yuan * 100 + cents;
    return Money(negative ? -total : total);
  }

  /// 从元（double）转分，四舍五入。
  ///
  /// 只用于把旧数据（double 字段）迁进新体系，新代码不要用。
  factory Money.fromYuan(double yuan) {
    if (yuan.isNaN || yuan.isInfinite) return zero;
    return Money((yuan * 100).round());
  }

  final int cents;

  bool get isZero => cents == 0;
  bool get isNegative => cents < 0;
  bool get isPositive => cents > 0;

  double get yuan => cents / 100;

  Money operator +(Money other) => Money(cents + other.cents);
  Money operator -(Money other) => Money(cents - other.cents);
  Money operator -() => Money(-cents);

  /// 乘以整数倍（分期期数、份数等）。
  Money times(int factor) => Money(cents * factor);

  /// 按比例拆分，返回本份金额；余数由调用方处理。
  ///
  /// 用于分账场景：一笔 100 元按 3 份均摊，直接除会得到 33.33×3=99.99，
  /// 差的那 1 分必须显式分配而不是丢掉。
  int splitPart(int index, int totalParts) {
    if (totalParts <= 0) return 0;
    final base = cents ~/ totalParts;
    final remainder = cents % totalParts;
    return base + (index < remainder ? 1 : 0);
  }

  Money abs() => Money(cents.abs());

  bool operator <(Money other) => cents < other.cents;
  bool operator <=(Money other) => cents <= other.cents;
  bool operator >(Money other) => cents > other.cents;
  bool operator >=(Money other) => cents >= other.cents;

  @override
  bool operator ==(Object other) => other is Money && other.cents == cents;

  @override
  int get hashCode => cents.hashCode;

  @override
  int compareTo(Money other) => cents.compareTo(other.cents);

  /// 展示用：`12.34`；负数带前缀 `-12.34`。
  @override
  String toString() {
    final sign = cents < 0 ? '-' : '';
    final abs = cents.abs();
    return '$sign${abs ~/ 100}.${(abs % 100).toString().padLeft(2, '0')}';
  }

  /// 带千分位与货币符号，例如 `¥1,299.00`。
  String get display {
    final sign = cents < 0 ? '-' : '';
    final abs = cents.abs();
    final yuanPart = (abs ~/ 100).toString();
    final grouped = _groupThousands(yuanPart);
    return '$sign¥$grouped.${(abs % 100).toString().padLeft(2, '0')}';
  }

  static String _groupThousands(String digits) {
    if (digits.length <= 3) return digits;
    final buffer = StringBuffer();
    for (var i = 0; i < digits.length; i++) {
      if (i > 0 && (digits.length - i) % 3 == 0) buffer.write(',');
      buffer.write(digits[i]);
    }
    return buffer.toString();
  }
}

/// 汇总一组金额。
extension MoneyIterable on Iterable<Money> {
  Money get sum => fold(Money.zero, (a, b) => a + b);
}
