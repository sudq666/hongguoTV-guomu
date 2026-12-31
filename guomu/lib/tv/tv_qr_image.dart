import 'package:flutter/material.dart';

import '../hg/services/tv_qr_code.dart';

/// 电视端二维码图片：把局域网地址编码成白底黑码的二维码，纯本地绘制无依赖。
class TvQrImage extends StatelessWidget {
  const TvQrImage({super.key, required this.url, this.size = 180});

  final String url;
  final double size;

  @override
  Widget build(BuildContext context) {
    final matrix = TvQrCode.encodeMatrix(url);
    if (matrix == null) return SizedBox.square(dimension: size);
    return CustomPaint(
      size: Size.square(size),
      painter: _QrPainter(matrix),
    );
  }
}

class _QrPainter extends CustomPainter {
  _QrPainter(this.matrix);

  final List<List<bool>> matrix;
  static const int _quiet = 4;

  @override
  void paint(Canvas canvas, Size size) {
    final n = matrix.length;
    final total = n + _quiet * 2;
    final cell = size.width / total;
    canvas.drawRect(
      Rect.fromLTWH(0, 0, size.width, size.height),
      Paint()..color = Colors.white,
    );
    final dark = Paint()..color = Colors.black;
    for (var r = 0; r < n; r++) {
      for (var c = 0; c < n; c++) {
        if (!matrix[r][c]) continue;
        canvas.drawRect(
          Rect.fromLTWH(
            (c + _quiet) * cell,
            (r + _quiet) * cell,
            cell,
            cell,
          ),
          dark,
        );
      }
    }
  }

  @override
  bool shouldRepaint(_QrPainter old) => !identical(old.matrix, matrix);
}
