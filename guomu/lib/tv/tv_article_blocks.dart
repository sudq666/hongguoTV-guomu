import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html_parser;

import '../hg/api/hg_api.dart';
import '../hg/models/hg_models.dart';

/// 文章正文解析块。与手机端帖子详情页保持同一套解析规则：标题/段落/图片/视频。
sealed class TvArticleBlock {
  const TvArticleBlock();
}

class TvArticleHeadingBlock extends TvArticleBlock {
  const TvArticleHeadingBlock(this.text);
  final String text;
}

class TvArticleParagraphBlock extends TvArticleBlock {
  const TvArticleParagraphBlock(this.text);
  final String text;
}

class TvArticleImageBlock extends TvArticleBlock {
  const TvArticleImageBlock(this.url);
  final String url;
}

class TvArticleVideoBlock extends TvArticleBlock {
  const TvArticleVideoBlock(this.index);
  final int index;
}

List<TvArticleBlock> tvParseArticleBlocks(String source) {
  final fragment = html_parser.parseFragment(source);
  final blocks = <TvArticleBlock>[];
  var videoIndex = 0;

  void collect(dom.Element element) {
    final name = element.localName;
    if (name == 'img') {
      final url = element.attributes['data-src'] ?? element.attributes['src'];
      if (url != null && url.trim().isNotEmpty) {
        blocks.add(TvArticleImageBlock(tvResolveArticleUrl(url)));
      }
      return;
    }
    if (name == 'video') {
      blocks.add(TvArticleVideoBlock(videoIndex++));
      return;
    }
    if (name == 'div' && element.classes.contains('post-video-player')) {
      blocks.add(TvArticleVideoBlock(videoIndex++));
      return;
    }
    if (name == 'p' ||
        name == 'h1' ||
        name == 'h2' ||
        name == 'h3' ||
        name == 'blockquote') {
      final text = element.text.replaceAll(RegExp(r'\s+'), ' ').trim();
      if (text.isNotEmpty) {
        if (name == 'h1' || name == 'h2' || name == 'h3') {
          blocks.add(TvArticleHeadingBlock(text));
        } else {
          blocks.add(TvArticleParagraphBlock(text));
        }
      }
      return;
    }
    final children = element.children;
    if (children.isNotEmpty) {
      for (final child in children) {
        collect(child);
      }
      return;
    }
    final text = element.text.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (text.isNotEmpty) blocks.add(TvArticleParagraphBlock(text));
  }

  for (final node in fragment.children) {
    collect(node);
  }
  return blocks;
}

String tvResolveArticleUrl(String value) {
  final trimmed = value.trim();
  if (trimmed.isEmpty) return '';
  if (trimmed.startsWith('/upload') || trimmed.startsWith('upload')) {
    return resolveHgMediaUrl(trimmed);
  }
  final uri = Uri.tryParse(trimmed);
  if (uri != null && uri.hasScheme) return trimmed;
  return Uri.parse(resolveHgApiBaseUrl()).resolve(trimmed).toString();
}
