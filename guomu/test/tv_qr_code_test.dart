import 'package:flutter_test/flutter_test.dart';
import 'package:guomu/hg/services/tv_qr_code.dart';

void main() {
  test('短地址编码为 Version 4 矩阵且三个定位角图案正确', () {
    const url = 'http://192.168.1.3:36005';
    final m = TvQrCode.encodeMatrix(url);
    expect(m, isNotNull);
    expect(m!.length, 33);
    expect(m[0].length, 33);

    bool dark(int r, int c) => m[r][c];

    // 左上角定位角：7x7 外圈黑、内圈白、核心 3x3 黑。
    expect(dark(0, 0), isTrue);
    expect(dark(0, 6), isTrue);
    expect(dark(6, 0), isTrue);
    expect(dark(6, 6), isTrue);
    expect(dark(1, 1), isFalse);
    expect(dark(2, 2), isTrue);
    expect(dark(3, 3), isTrue);

    // 右上角定位角。
    expect(dark(0, 32), isTrue);
    expect(dark(0, 26), isTrue);
    expect(dark(6, 32), isTrue);
    expect(dark(1, 31), isFalse);
    expect(dark(2, 30), isTrue);

    // 左下角定位角。
    expect(dark(32, 0), isTrue);
    expect(dark(26, 0), isTrue);
    expect(dark(32, 6), isTrue);
    expect(dark(31, 1), isFalse);
    expect(dark(30, 2), isTrue);
  });

  test('不同内容产生不同矩阵，重复编码稳定一致', () {
    final a = TvQrCode.encodeMatrix('http://192.168.1.3:36005')!;
    final b = TvQrCode.encodeMatrix('http://192.168.1.4:36005')!;
    final c = TvQrCode.encodeMatrix('http://192.168.1.3:36005')!;
    expect(a, isNot(equals(b)));
    expect(a, equals(c));
  });

  test('接近 Version 4 上限的长度不崩溃', () {
    final long = 'http://192.168.1.3:36005/' + 'x' * 40;
    final m = TvQrCode.encodeMatrix(long);
    expect(m, isNotNull);
    expect(m!.length, greaterThanOrEqualTo(33));
  });
}
