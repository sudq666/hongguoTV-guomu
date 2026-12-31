import 'dart:convert';

/// 纯 Dart QR 编码器（Byte mode, Level L, Version 4–10），移植自 i短剧的
/// LocalQrCode。自包含、无第三方依赖，用于电视端把局域网地址渲染成二维码。
abstract final class TvQrCode {
  static const _specs = <_QrSpec>[
    _QrSpec(4, 33, 78, 8, 80, 20, 1, 80, 0, 0, [6, 26], 0),
    _QrSpec(5, 37, 106, 8, 108, 26, 1, 108, 0, 0, [6, 30], 0),
    _QrSpec(6, 41, 134, 8, 136, 18, 2, 68, 0, 0, [6, 34], 0),
    _QrSpec(7, 45, 154, 8, 156, 20, 2, 78, 0, 0, [6, 22, 38], 0x07C94),
    _QrSpec(8, 49, 192, 8, 194, 24, 2, 97, 0, 0, [6, 24, 42], 0x085BC),
    _QrSpec(9, 53, 230, 8, 232, 30, 2, 116, 0, 0, [6, 26, 46], 0x09A99),
    _QrSpec(10, 57, 271, 16, 274, 18, 2, 68, 2, 69, [6, 28, 50], 0x0A4D3),
  ];

  static final List<int> _gfExp = List.filled(512, 0);
  static final List<int> _gfLog = List.filled(256, 0);
  static bool _gfReady = false;

  static void _initGf() {
    if (_gfReady) return;
    _gfReady = true;
    var x = 1;
    for (var i = 0; i < 255; i++) {
      _gfExp[i] = x;
      _gfLog[x] = i;
      x = x << 1;
      if (x >= 256) x = x ^ 0x11D;
    }
    for (var i = 255; i < 512; i++) {
      _gfExp[i] = _gfExp[i - 255];
    }
  }

  static int _gfMul(int a, int b) =>
      a == 0 || b == 0 ? 0 : _gfExp[_gfLog[a] + _gfLog[b]];

  static List<int> _rsCompute(List<int> data, int ecLen) {
    var gen = <int>[1];
    for (var i = 0; i < ecLen; i++) {
      final next = List<int>.filled(gen.length + 1, 0);
      final factor = _gfExp[i];
      for (var j = 0; j < gen.length; j++) {
        next[j] = next[j] ^ gen[j];
        next[j + 1] = next[j + 1] ^ _gfMul(gen[j], factor);
      }
      gen = next;
    }
    final rem = List<int>.filled(ecLen, 0);
    for (final b in data) {
      final lead = b ^ rem[0];
      for (var i = 0; i < ecLen - 1; i++) {
        rem[i] = rem[i + 1];
      }
      rem[ecLen - 1] = 0;
      if (lead != 0) {
        for (var i = 0; i < ecLen; i++) {
          rem[i] = rem[i] ^ _gfMul(gen[i + 1], lead);
        }
      }
    }
    return rem;
  }

  /// 返回二维码模块矩阵，modules[r][c] 为 true 表示深色模块；编码失败返回 null。
  static List<List<bool>>? encodeMatrix(String content) {
    _initGf();
    final bytes = utf8.encode(content);
    _QrSpec? spec;
    for (final s in _specs) {
      if (bytes.length <= s.maxBytes) {
        spec = s;
        break;
      }
    }
    if (spec == null) return null;

    final version = spec.version;
    final size = spec.size;
    final dataCw = spec.dataCw;

    // 1. 比特流：Mode 0100 + 长度 + UTF-8 字节 + 终止符 + 填充字节。
    final bits = <int>[];
    void pushBits(int v, int count) {
      for (var i = count - 1; i >= 0; i--) {
        bits.add((v >> i) & 1);
      }
    }

    pushBits(0x04, 4);
    pushBits(bytes.length, spec.lengthBits);
    for (final b in bytes) {
      pushBits(b & 0xFF, 8);
    }
    final remTerm = (dataCw * 8 - bits.length).clamp(0, 4).toInt();
    pushBits(0, remTerm);
    while (bits.length % 8 != 0) {
      bits.add(0);
    }
    var padToggle = 0;
    while (bits.length < dataCw * 8) {
      pushBits(padToggle++ % 2 == 0 ? 0xEC : 0x11, 8);
    }

    final data = List<int>.generate(dataCw, (idx) {
      var v = 0;
      for (var k = 0; k < 8; k++) {
        v = (v << 1) | bits[idx * 8 + k];
      }
      return v;
    });

    // 拆分 RS 块并交错数据与校验码。
    final dataBlocks = <List<int>>[];
    final ecBlocks = <List<int>>[];
    var offset = 0;
    for (var i = 0; i < spec.g1Blocks; i++) {
      final block = data.sublist(offset, offset + spec.g1DataCw);
      offset += spec.g1DataCw;
      dataBlocks.add(block);
      ecBlocks.add(_rsCompute(block, spec.ecPerBlock));
    }
    for (var i = 0; i < spec.g2Blocks; i++) {
      final block = data.sublist(offset, offset + spec.g2DataCw);
      offset += spec.g2DataCw;
      dataBlocks.add(block);
      ecBlocks.add(_rsCompute(block, spec.ecPerBlock));
    }

    final totalCodewords = dataCw + ecBlocks.length * spec.ecPerBlock;
    final allCodewords = List<int>.filled(totalCodewords, 0);
    var outIdx = 0;
    final maxBlockData = dataBlocks.fold<int>(
      0,
      (m, b) => b.length > m ? b.length : m,
    );
    for (var i = 0; i < maxBlockData; i++) {
      for (final blk in dataBlocks) {
        if (i < blk.length) allCodewords[outIdx++] = blk[i];
      }
    }
    for (var i = 0; i < spec.ecPerBlock; i++) {
      for (final ec in ecBlocks) {
        allCodewords[outIdx++] = ec[i];
      }
    }

    // 2. 放置功能图形。
    final modules = List.generate(size, (_) => List<bool>.filled(size, false));
    final isFn = List.generate(size, (_) => List<bool>.filled(size, false));

    void setFn(int r, int c, bool dark) {
      if (r >= 0 && r < size && c >= 0 && c < size) {
        modules[r][c] = dark;
        isFn[r][c] = true;
      }
    }

    void drawFinder(int top, int left) {
      for (var dr = -1; dr <= 7; dr++) {
        for (var dc = -1; dc <= 7; dc++) {
          final r = top + dr;
          final c = left + dc;
          if (r < 0 || r >= size || c < 0 || c >= size) continue;
          final inside = dr >= 0 && dr <= 6 && dc >= 0 && dc <= 6;
          final dark = inside &&
              (dr == 0 || dr == 6 || dc == 0 || dc == 6 ||
                  (dr >= 2 && dr <= 4 && dc >= 2 && dc <= 4));
          setFn(r, c, dark);
        }
      }
    }

    drawFinder(0, 0);
    drawFinder(0, size - 7);
    drawFinder(size - 7, 0);

    for (final ar in spec.alignCenters) {
      for (final ac in spec.alignCenters) {
        final overlapsFinder = (ar == 6 && ac == 6) ||
            (ar == 6 && ac == size - 7) ||
            (ar == size - 7 && ac == 6);
        if (overlapsFinder) continue;
        for (var dr = -2; dr <= 2; dr++) {
          for (var dc = -2; dc <= 2; dc++) {
            final adr = dr.abs();
            final adc = dc.abs();
            final dist = adr > adc ? adr : adc;
            setFn(ar + dr, ac + dc, dist != 1);
          }
        }
      }
    }

    for (var i = 8; i < size - 8; i++) {
      setFn(6, i, i % 2 == 0);
      setFn(i, 6, i % 2 == 0);
    }

    if (version >= 7) {
      final vb = spec.versionBits;
      for (var k = 0; k < 18; k++) {
        final bit = ((vb >> k) & 1) == 1;
        setFn(size - 11 + (k % 3), k ~/ 3, bit);
        setFn(k ~/ 3, size - 11 + (k % 3), bit);
      }
    }

    // 格式信息：Level L(01) + Mask 0(000) -> 0x77C4。
    const fmt = 0x77C4;
    bool fmtBit(int k) => ((fmt >> k) & 1) == 1;
    setFn(8, 0, fmtBit(14));
    setFn(8, 1, fmtBit(13));
    setFn(8, 2, fmtBit(12));
    setFn(8, 3, fmtBit(11));
    setFn(8, 4, fmtBit(10));
    setFn(8, 5, fmtBit(9));
    setFn(8, 7, fmtBit(8));
    setFn(8, 8, fmtBit(7));
    setFn(7, 8, fmtBit(6));
    setFn(5, 8, fmtBit(5));
    setFn(4, 8, fmtBit(4));
    setFn(3, 8, fmtBit(3));
    setFn(2, 8, fmtBit(2));
    setFn(1, 8, fmtBit(1));
    setFn(0, 8, fmtBit(0));
    setFn(size - 1, 8, fmtBit(14));
    setFn(size - 2, 8, fmtBit(13));
    setFn(size - 3, 8, fmtBit(12));
    setFn(size - 4, 8, fmtBit(11));
    setFn(size - 5, 8, fmtBit(10));
    setFn(size - 6, 8, fmtBit(9));
    setFn(size - 7, 8, fmtBit(8));
    setFn(4 * version + 9, 8, true);
    setFn(8, size - 8, fmtBit(7));
    setFn(8, size - 7, fmtBit(6));
    setFn(8, size - 6, fmtBit(5));
    setFn(8, size - 5, fmtBit(4));
    setFn(8, size - 4, fmtBit(3));
    setFn(8, size - 3, fmtBit(2));
    setFn(8, size - 2, fmtBit(1));
    setFn(8, size - 1, fmtBit(0));

    // 3. 之字形放置数据，Mask 0：(r + c) % 2 == 0 时反色。
    var bitIdx = 0;
    final totalBits = allCodewords.length * 8;
    var col = size - 1;
    var upward = true;
    while (col > 0) {
      if (col == 6) col--;
      for (var step = 0; step < size; step++) {
        final r = upward ? size - 1 - step : step;
        for (var dc = 0; dc <= 1; dc++) {
          final c = col - dc;
          if (!isFn[r][c]) {
            final rawBit = bitIdx < totalBits
                ? ((allCodewords[bitIdx >> 3] >> (7 - (bitIdx & 7))) & 1) == 1
                : false;
            bitIdx++;
            final masked = (r + c) % 2 == 0 ? !rawBit : rawBit;
            modules[r][c] = masked;
          }
        }
      }
      col -= 2;
      upward = !upward;
    }
    return modules;
  }
}

class _QrSpec {
  const _QrSpec(
    this.version,
    this.size,
    this.maxBytes,
    this.lengthBits,
    this.dataCw,
    this.ecPerBlock,
    this.g1Blocks,
    this.g1DataCw,
    this.g2Blocks,
    this.g2DataCw,
    this.alignCenters,
    this.versionBits,
  );

  final int version;
  final int size;
  final int maxBytes;
  final int lengthBits;
  final int dataCw;
  final int ecPerBlock;
  final int g1Blocks;
  final int g1DataCw;
  final int g2Blocks;
  final int g2DataCw;
  final List<int> alignCenters;
  final int versionBits;
}
