import 'dart:async';
import 'dart:convert';
import 'dart:io';

/// 手机端回填关键词后的回调。
typedef TvPhoneInputSink = void Function(String keyword);

/// 果幕 TV 侧自建的局域网手机网页输入服务。
///
/// 电视盒子上起一个本地 HTTP 服务，手机连同一局域网后浏览器打开页面即可
/// 输入片名；页面把当前关键词、候选词、热词同步过去，点“发送”后电视端
/// 回填并自动搜索。宿主红果与果幕是两个独立进程，无法复用宿主现成的手机
/// 控制台，所以在果幕 Flutter 进程内另起一套。
abstract final class TvPhoneInputServer {
  static HttpServer? _server;
  static TvPhoneInputSink? _sink;
  static String _keyword = '';
  static List<String> _suggestions = const [];
  static List<String> _hotWords = const [];

  static Future<({String? address, int? port})?> start(
    TvPhoneInputSink sink,
  ) async {
    await stop();
    _sink = sink;
    final server = await HttpServer.bind(InternetAddress.anyIPv4, 0);
    _server = server;
    server.listen(_handle);
    final addresses = await localAddresses();
    final host = addresses.isEmpty ? null : addresses.first;
    return (address: host, port: server.port);
  }

  static Future<List<String>> localAddresses() async {
    final result = <String>[];
    for (final interface in await NetworkInterface.list(
      type: InternetAddressType.any,
    )) {
      for (final address in interface.addresses) {
        if (address.type != InternetAddressType.IPv4) continue;
        if (address.isLoopback) continue;
        result.add(address.address);
      }
    }
    return result;
  }

  /// 把当前搜索词、候选词、热词同步到手机网页。
  static Future<void> pushState({
    required String keyword,
    required List<String> suggestions,
    required List<String> hotWords,
  }) async {
    _keyword = keyword;
    _suggestions = suggestions;
    _hotWords = hotWords;
  }

  static Future<void> stop() async {
    final server = _server;
    _server = null;
    _sink = null;
    _keyword = '';
    _suggestions = const [];
    _hotWords = const [];
    if (server != null) await server.close(force: true);
  }

  static Future<void> _handle(HttpRequest request) async {
    final response = request.response;
    try {
      final segments = request.uri.pathSegments;
      if (request.method == 'GET' && segments.isEmpty) {
        _serveHtml(response);
        return;
      }
      if (request.method == 'GET' && segments.first == 'state.json') {
        response.headers.contentType = ContentType.json;
        response.headers.set(HttpHeaders.cacheControlHeader, 'no-store');
        response.write(
          jsonEncode({
            'keyword': _keyword,
            'suggestions': _suggestions,
            'hotWords': _hotWords,
          }),
        );
        await response.close();
        return;
      }
      if (request.method == 'POST' && segments.first == 'send') {
        final body = await utf8.decoder.bind(request).join();
        String keyword = '';
        try {
          final decoded = jsonDecode(body) as Map<String, dynamic>;
          keyword = decoded['keyword']?.toString() ?? '';
        } catch (_) {
          keyword = body.trim();
        }
        final sink = _sink;
        response.headers.contentType = ContentType.json;
        response.headers.set(HttpHeaders.cacheControlHeader, 'no-store');
        response.write(jsonEncode({'ok': true}));
        await response.close();
        sink?.call(keyword.trim());
        return;
      }
      response.statusCode = HttpStatus.notFound;
    } catch (_) {
      try {
        response.statusCode = HttpStatus.internalServerError;
      } catch (_) {}
    } finally {
      await response.close();
    }
  }

  static void _serveHtml(HttpResponse response) {
    response.headers.contentType = ContentType.html;
    response.headers.set(HttpHeaders.cacheControlHeader, 'no-store');
    response.write(_html);
  }

  static const _html = '''
<!doctype html>
<html lang="zh-CN">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1, maximum-scale=1, user-scalable=no">
<title>果幕电视搜索</title>
<style>
  * { box-sizing: border-box; -webkit-tap-highlight-color: transparent; }
  body {
    margin: 0; padding: 22px 18px 34px; background: #0f1014; color: #f5f3ef;
    font-family: -apple-system, "PingFang SC", "Microsoft YaHei", sans-serif;
  }
  h1 { font-size: 19px; margin: 4px 0 16px; }
  .field { display: flex; gap: 10px; }
  input {
    flex: 1; height: 50; border-radius: 13px; border: 1.5px solid #3a3d4b;
    background: #15171d; color: #fff; font-size: 17px; padding: 0 15px; outline: none;
  }
  input:focus { border-color: #ff653d; }
  button.send {
    height: 50; padding: 0 22px; border: 0; border-radius: 13px; background: #ff653d;
    color: #fff; font-size: 16px; font-weight: 700;
  }
  .section { margin-top: 22px; }
  .section h2 { font-size: 14px; color: #9c9ca8; margin: 0 0 11px; }
  .chips { display: flex; flex-wrap: wrap; gap: 9px; }
  .chip {
    padding: 9px 14px; border-radius: 20px; background: #20232c; color: #dadae3;
    font-size: 14px; border: 1px solid #2b2d38;
  }
  .tip { margin-top: 20px; font-size: 12.5px; color: #9c9ca8; line-height: 1.6; }
  .status { margin-top: 10px; font-size: 13px; color: #ffb39f; }
</style>
</head>
<body>
  <h1>果幕电视搜索</h1>
  <div class="field">
    <input id="kw" type="search" autocomplete="off" placeholder="搜片名、题材或演员">
    <button class="send" id="send">发送</button>
  </div>
  <div class="section">
    <h2>候选词</h2>
    <div class="chips" id="suggestions"></div>
  </div>
  <div class="section">
    <h2>大家在搜</h2>
    <div class="chips" id="hot"></div>
  </div>
  <div class="status" id="status"></div>
  <div class="tip">输入后点“发送”，电视端会自动回填并搜索；点候选词或热词可直接填入。</div>
<script>
  const input = document.getElementById('kw');
  const send = document.getElementById('send');
  const suggestions = document.getElementById('suggestions');
  const hot = document.getElementById('hot');
  const status = document.getElementById('status');

  function renderChips(el, words, fallback) {
    el.innerHTML = '';
    const list = (words && words.length) ? words : [];
    if (!list.length) {
      el.innerHTML = '<span class="chip" style="background:transparent">' + fallback + '</span>';
      return;
    }
    for (const w of list) {
      const c = document.createElement('button');
      c.className = 'chip';
      c.textContent = w;
      c.onclick = () => { input.value = w; input.focus(); };
      el.appendChild(c);
    }
  }

  async function refresh() {
    try {
      const res = await fetch('/state.json');
      const data = await res.json();
      if (document.activeElement !== input) input.value = data.keyword || '';
      renderChips(suggestions, data.suggestions, '暂无可选候选词');
      renderChips(hot, data.hotWords, '暂无热词');
    } catch (e) {
      status.textContent = '与电视连接中断，请刷新页面重试';
    }
  }

  async function submit() {
    const keyword = input.value.trim();
    if (!keyword) return;
    try {
      await fetch('/send', {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({ keyword: keyword }),
      });
      status.textContent = '已发送，正在电视上搜索…';
    } catch (e) {
      status.textContent = '发送失败，请检查网络后重试';
    }
  }

  send.onclick = submit;
  input.addEventListener('keydown', (e) => { if (e.key === 'Enter') submit(); });
  refresh();
  setInterval(refresh, 2500);
</script>
</body>
</html>
''';
}
