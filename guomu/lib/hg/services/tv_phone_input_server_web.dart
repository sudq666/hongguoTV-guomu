/// 手机端回填关键词后的回调。
typedef TvPhoneInputSink = void Function(String keyword);

/// Web 端占位：TV 版只在原生 Android 上起局域网手机输入服务，Web 端没有
/// 可用的本地 HTTP 通道，这里全部返回空实现，避免编译报错。
abstract final class TvPhoneInputServer {
  static Future<({String? address, int? port})?> start(
    TvPhoneInputSink sink,
  ) async => null;

  static Future<List<String>> localAddresses() async => const [];

  static Future<void> pushState({
    required String keyword,
    required List<String> suggestions,
    required List<String> hotWords,
  }) async {}

  static Future<void> stop() async {}
}
