import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../hg/api/hg_api.dart';
import '../hg/models/hg_models.dart';
import '../hg/utils/hg_format.dart';
import '../hg/widgets/hg_article_video.dart';
import '../hg/widgets/secure_cover.dart';
import 'tv_article_blocks.dart';
import 'tv_widgets.dart';

/// TV 吃瓜文章详情页。网页式长文，正文上下滚动；不做点赞/收藏/评论/分享等
/// 互动按钮，只保留正文、上下篇与相关推荐。
class TvPostDetailPage extends StatefulWidget {
  const TvPostDetailPage({super.key, required this.postId});

  final int postId;

  @override
  State<TvPostDetailPage> createState() => _TvPostDetailPageState();
}

class _TvPostDetailPageState extends State<TvPostDetailPage> {
  HgPostDetail? _detail;
  HgPostAdjacent? _adjacent;
  List<HgPost> _related = const [];
  List<String> _videoUrls = const [];
  bool _loading = true;
  bool _loadingVideoLinks = false;
  bool _relatedFailed = false;
  int _loadRevision = 0;
  Object? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final revision = ++_loadRevision;
    final postId = widget.postId;
    final api = context.read<HgApi>();
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final detail = await api.post(postId);
      if (!mounted || revision != _loadRevision) return;
      final videos = [if (detail.videoUrl.isNotEmpty) detail.videoUrl];
      final fetchVideoLinks =
          detail.content.contains('post-video-player') ||
          detail.content.contains('<video') ||
          detail.videoUrl.isNotEmpty;
      setState(() {
        _detail = detail;
        _loading = false;
        _adjacent = null;
        _related = const [];
        _relatedFailed = false;
        _videoUrls = videos;
        _loadingVideoLinks = fetchVideoLinks;
      });

      unawaited(_loadSupplement(() => api.postAdjacent(postId), (v) => _adjacent = v));
      unawaited(_loadRelated());
      if (fetchVideoLinks) {
        unawaited(
          _loadSupplement(() async {
            try {
              final playback = await api.postPlayback(postId);
              return {...videos, ...playback.videoUrls}.toList();
            } catch (_) {
              return videos;
            }
          }, (v) {
            _videoUrls = v;
            _loadingVideoLinks = false;
          }),
        );
      }
    } catch (error) {
      if (mounted && revision != _loadRevision) return;
      setState(() {
        _error = error;
        _loading = false;
      });
    }
  }

  Future<void> _loadSupplement<T>(
    Future<T> Function() load,
    void Function(T) apply,
  ) async {
    try {
      final data = await load();
      if (mounted && _loadRevision == _loadRevision) setState(() => apply(data));
    } catch (_) {
      // 可选的推荐/上下篇不能替代正文。
    }
  }

  Future<void> _loadRelated() async {
    final revision = _loadRevision;
    try {
      final result = await context.read<HgApi>().postRelated(widget.postId);
      if (!mounted || revision != _loadRevision) return;
      setState(() {
        _related = result.items;
        _relatedFailed = false;
      });
    } catch (_) {
      if (!mounted || revision != _loadRevision) return;
      setState(() => _relatedFailed = true);
    }
  }

  void _openPost(int postId) {
    Navigator.of(context).pushReplacement(
      MaterialPageRoute<void>(
        builder: (_) => TvPostDetailPage(postId: postId),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: kTvBg,
      body: Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xFF14141B), Color(0xFF0B0C11), kTvBg],
            stops: [0, 0.48, 1],
          ),
        ),
        child: Column(
          children: [
            Container(
              height: 56,
              padding: const EdgeInsets.symmetric(horizontal: 34),
              decoration: BoxDecoration(
                color: const Color(0xFF0D0E14).withValues(alpha: 0.72),
                border: const Border(
                  bottom: BorderSide(color: kTvLine, width: 1),
                ),
              ),
              child: Row(
                children: [
                  const TvBrand(compact: true),
                  const SizedBox(width: 14),
                  const Text(
                    '吃瓜详情',
                    style: TextStyle(
                      color: kTvText,
                      fontSize: 17,
                      fontWeight: FontWeight.w800,
                      decoration: TextDecoration.none,
                    ),
                  ),
                  const Spacer(),
                  Text(
                    '方向键滚动 · OK 打开相关推荐 · 返回键退回',
                    style: TextStyle(
                      color: kTvMuted,
                      fontSize: 12,
                      decoration: TextDecoration.none,
                    ),
                  ),
                ],
              ),
            ),
            Expanded(child: _buildBody()),
          ],
        ),
      ),
    );
  }

  Widget _buildBody() {
    if (_loading) return const TvLoading(message: '正在打开文章…');
    final error = _error;
    if (error != null) {
      return TvError(message: tvErrorText(error), onRetry: _load);
    }
    final detail = _detail;
    if (detail == null) {
      return TvError(message: '内容不存在', onRetry: _load);
    }
    final blocks = tvParseArticleBlocks(detail.content);
    final videoCount = blocks.whereType<TvArticleVideoBlock>().length;
    final adjacent = <({String direction, HgPost post})>[
      if (_adjacent?.previous case final previous?)
        (direction: '上一篇', post: previous),
      if (_adjacent?.next case final next?)
        (direction: '下一篇', post: next),
    ];

    return SingleChildScrollView(
      key: PageStorageKey<String>('tv-post-${detail.post.id}'),
      padding: const EdgeInsets.fromLTRB(38, 20, 38, 34),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            detail.post.title,
            style: const TextStyle(
              color: kTvText,
              fontSize: 24,
              height: 1.35,
              fontWeight: FontWeight.w900,
              letterSpacing: -0.3,
              decoration: TextDecoration.none,
            ),
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              HgAvatar(
                name: detail.author?.name ?? '黄果用户',
                url: detail.author?.avatar ?? '',
                size: 34,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      detail.author?.name ?? '黄果用户',
                      style: const TextStyle(
                        color: kTvMuted,
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        decoration: TextDecoration.none,
                      ),
                    ),
                    if (detail.post.createdAt.isNotEmpty)
                      Text(
                        detail.post.createdAt,
                        style: const TextStyle(
                          color: kTvMuted,
                          fontSize: 10.5,
                          decoration: TextDecoration.none,
                        ),
                      ),
                  ],
                ),
              ),
              const Icon(
                Icons.local_fire_department_rounded,
                color: kTvOrangeSoft,
                size: 15,
              ),
              const SizedBox(width: 3),
              Text(
                formatCount(detail.hot),
                style: const TextStyle(
                  color: kTvMuted,
                  fontSize: 11,
                  decoration: TextDecoration.none,
                ),
              ),
            ],
          ),
          if (detail.post.tags.isNotEmpty) ...[
            const SizedBox(height: 13),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: detail.post.tags
                  .take(8)
                  .map(
                    (tag) => Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        color: kTvSurfaceHigh,
                        borderRadius: BorderRadius.circular(7),
                      ),
                      child: Text(
                        '#$tag',
                        style: const TextStyle(
                          color: kTvMuted,
                          fontSize: 11,
                          decoration: TextDecoration.none,
                        ),
                      ),
                    ),
                  )
                  .toList(growable: false),
            ),
          ],
          const SizedBox(height: 18),
          for (var i = 0; i < blocks.length; i++) _buildBlock(blocks[i], i),
          for (final url in _videoUrls.skip(videoCount))
            Padding(
              padding: const EdgeInsets.only(top: 3, bottom: 15),
              child: HgArticleVideo(url: url),
            ),
          if (adjacent.isNotEmpty) ...[
            const SizedBox(height: 10),
            const Text(
              '继续阅读',
              style: TextStyle(
                color: kTvText,
                fontSize: 18,
                fontWeight: FontWeight.w800,
                decoration: TextDecoration.none,
              ),
            ),
            const SizedBox(height: 11),
            for (final (:direction, :post) in adjacent)
              Padding(
                padding: const EdgeInsets.only(bottom: 9),
                child: TvFocusable(
                  onTap: () => _openPost(post.id),
                  builder: (context, focused) => AnimatedContainer(
                    duration: const Duration(milliseconds: 130),
                    padding: const EdgeInsets.all(13),
                    decoration: BoxDecoration(
                      color: focused ? kTvSurfaceHigh : kTvSurface,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: focused ? kTvOrange : kTvLine,
                        width: focused ? 2 : 1,
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          direction,
                          style: const TextStyle(
                            color: kTvMuted,
                            fontSize: 10.5,
                            decoration: TextDecoration.none,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          post.title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: kTvText,
                            fontSize: 13.5,
                            height: 1.45,
                            fontWeight: FontWeight.w600,
                            decoration: TextDecoration.none,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
          ],
          if (_related.isNotEmpty || _relatedFailed) ...[
            const SizedBox(height: 20),
            const Text(
              '相关阅读',
              style: TextStyle(
                color: kTvText,
                fontSize: 18,
                fontWeight: FontWeight.w800,
                decoration: TextDecoration.none,
              ),
            ),
            const SizedBox(height: 12),
            if (_relatedFailed)
              TvActionButton(
                label: '相关阅读加载失败，重试',
                icon: Icons.refresh_rounded,
                primary: false,
                onTap: _loadRelated,
              ),
            for (final post in _related.take(6))
              Padding(
                padding: const EdgeInsets.only(bottom: 11),
                child: TvFocusable(
                  onTap: () => _openPost(post.id),
                  builder: (context, focused) => Row(
                    children: [
                      ClipRRect(
                        borderRadius: BorderRadius.circular(8),
                        child: SizedBox(
                          width: 92,
                          height: 62,
                          child: HgCoverImage(url: post.cover, title: post.title),
                        ),
                      ),
                      const SizedBox(width: 11),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              post.title,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: focused ? Colors.white : kTvText,
                                fontSize: 13.5,
                                height: 1.42,
                                fontWeight: FontWeight.w600,
                                decoration: TextDecoration.none,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              '${formatCount(post.hot)} 热度',
                              style: const TextStyle(
                                color: kTvMuted,
                                fontSize: 10.5,
                                decoration: TextDecoration.none,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ],
      ),
    );
  }

  Widget _buildBlock(TvArticleBlock block, int index) {
    if (block is TvArticleHeadingBlock) {
      return Padding(
        padding: EdgeInsets.only(top: index == 0 ? 0 : 13, bottom: 9),
        child: Text(
          block.text,
          style: const TextStyle(
            color: kTvText,
            fontSize: 19,
            height: 1.4,
            fontWeight: FontWeight.w800,
            decoration: TextDecoration.none,
          ),
        ),
      );
    }
    if (block is TvArticleParagraphBlock) {
      return Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Text(
          block.text,
          style: const TextStyle(
            color: Color(0xFFE7E3DE),
            fontSize: 15.5,
            height: 1.9,
            letterSpacing: 0.1,
            decoration: TextDecoration.none,
          ),
        ),
      );
    }
    if (block is TvArticleImageBlock) {
      return Padding(
        padding: const EdgeInsets.only(top: 2, bottom: 15),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(10),
          child: AspectRatio(
            aspectRatio: 1.22,
            child: HgCoverImage(
              url: block.url,
              title: _detail?.post.title ?? '',
            ),
          ),
        ),
      );
    }
    if (block is TvArticleVideoBlock) {
      return Padding(
        padding: const EdgeInsets.only(top: 3, bottom: 15),
        child: _videoSlot(block.index),
      );
    }
    return const SizedBox.shrink();
  }

  Widget _videoSlot(int index) {
    final url = index < _videoUrls.length ? _videoUrls[index] : '';
    if (url.isEmpty && _loadingVideoLinks) {
      return const ClipRRect(
        borderRadius: BorderRadius.all(Radius.circular(10)),
        child: AspectRatio(
          aspectRatio: 16 / 9,
          child: ColoredBox(
            color: Colors.black,
            child: Center(
              child: Text(
                '正在获取视频地址…',
                style: TextStyle(color: Colors.white70, fontSize: 12),
              ),
            ),
          ),
        ),
      );
    }
    return HgArticleVideo(key: ValueKey(url), url: url);
  }
}
