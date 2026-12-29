import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../hg/api/hg_api.dart';
import '../hg/models/hg_models.dart';
import '../hg/utils/hg_format.dart';
import '../hg/widgets/secure_cover.dart';
import 'tv_post_detail_page.dart';
import 'tv_widgets.dart';

/// TV 吃瓜信息流。三个子标签：推荐 / 黑料吃瓜 / 短剧剧评，纵向列表浏览。
class TvChiguaView extends StatefulWidget {
  const TvChiguaView({super.key});

  @override
  State<TvChiguaView> createState() => _TvChiguaViewState();
}

class _TvChiguaViewState extends State<TvChiguaView> {
  static const _tabs = [
    ('推荐', 'all'),
    ('黑料吃瓜', 'category'),
    ('短剧剧评', 'tag'),
  ];

  int _tab = 0;
  final List<HgPost> _items = [];
  int _page = 1;
  int _pages = 1;
  bool _loading = true;
  bool _loadingMore = false;
  bool _focusCards = false;
  Object? _error;
  int _generation = 0;

  @override
  void initState() {
    super.initState();
    _loadFirst();
  }

  Future<HgPage<HgPost>> _request(int tab, int page) {
    final api = context.read<HgApi>();
    switch (_tabs[tab].$2) {
      case 'category':
        return api.postsByCategory('remen-chigua', page: page, size: 24);
      case 'tag':
        return api.postsByTag('黄果原创', page: page, size: 24);
      default:
        return api.posts(page: page, size: 24);
    }
  }

  Future<void> _loadFirst() async {
    final generation = ++_generation;
    setState(() {
      _loading = true;
      _error = null;
      _items.clear();
      _page = 1;
      _pages = 1;
    });
    try {
      final page = await _request(_tab, 1);
      if (!mounted || generation != _generation) return;
      setState(() {
        _items.addAll(page.items);
        _page = page.pagination.page;
        _pages = page.pagination.pages;
        _loading = false;
      });
    } catch (error) {
      if (!mounted || generation != _generation) return;
      setState(() {
        _error = error;
        _loading = false;
      });
    }
  }

  Future<void> _loadMore() async {
    if (_loadingMore || _page >= _pages) return;
    final generation = _generation;
    setState(() => _loadingMore = true);
    try {
      final page = await _request(_tab, _page + 1);
      if (!mounted || generation != _generation) return;
      setState(() {
        _items.addAll(
          page.items.where((next) => !_items.any((old) => old.id == next.id)),
        );
        _page = page.pagination.page;
        _pages = page.pagination.pages;
        _loadingMore = false;
      });
    } catch (_) {
      if (!mounted || generation != _generation) return;
      setState(() => _loadingMore = false);
    }
  }

  void _selectTab(int index) {
    _tab = index;
    _focusCards = true;
    _loadFirst();
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(38, 15, 38, 4),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              const Text(
                '吃瓜',
                style: TextStyle(
                  color: kTvText,
                  fontSize: 25,
                  fontWeight: FontWeight.w900,
                  height: 1.15,
                  letterSpacing: 0.5,
                  decoration: TextDecoration.none,
                ),
              ),
              const SizedBox(width: 10),
              const Padding(
                padding: EdgeInsets.only(bottom: 3),
                child: Text(
                  '社区文章与剧评',
                  style: TextStyle(
                    color: kTvMuted,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w500,
                    height: 1.2,
                    decoration: TextDecoration.none,
                  ),
                ),
              ),
            ],
          ),
        ),
        SizedBox(
          height: 48,
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 38),
            child: Row(
              children: [
                for (var i = 0; i < _tabs.length; i++)
                  Padding(
                    padding: const EdgeInsets.only(right: 10),
                    child: Center(
                      child: TvChip(
                        label: _tabs[i].$1,
                        selected: _tab == i,
                        autofocus: i == 0,
                        onTap: () => _selectTab(i),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
        Expanded(child: _buildBody()),
      ],
    );
  }

  Widget _buildBody() {
    if (_loading) return const TvLoading(message: '正在打开吃瓜内容…');
    final error = _error;
    if (error != null) {
      return TvError(message: tvErrorText(error), onRetry: _loadFirst);
    }
    if (_items.isEmpty) {
      return TvError(
        message: '这个分类暂时没有内容，换个分类看看吧。',
        onRetry: _loadFirst,
      );
    }
    return SingleChildScrollView(
      key: PageStorageKey<String>('tv-chigua-${_tabs[_tab].$2}'),
      padding: const EdgeInsets.fromLTRB(38, 9, 38, 26),
      child: Column(
        children: [
          for (var i = 0; i < _items.length; i++)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: _PostRow(
                post: _items[i],
                autofocus: _focusCards && i == 0,
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => TvPostDetailPage(postId: _items[i].id),
                  ),
                ),
              ),
            ),
          if (_page < _pages)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: _loadingMore
                  ? const Padding(
                      padding: EdgeInsets.all(12),
                      child: SizedBox(
                        width: 24,
                        height: 24,
                        child: CircularProgressIndicator(
                          strokeWidth: 2.5,
                          color: kTvOrange,
                        ),
                      ),
                    )
                  : TvActionButton(
                      label: '加载更多',
                      icon: Icons.expand_more_rounded,
                      primary: false,
                      onTap: _loadMore,
                    ),
            ),
          if (_page >= _pages)
            const Padding(
              padding: EdgeInsets.only(top: 15),
              child: Text(
                '—  已到内容末尾  —',
                style: TextStyle(
                  color: kTvMuted,
                  fontSize: 12,
                  height: 1.3,
                  decoration: TextDecoration.none,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _PostRow extends StatelessWidget {
  const _PostRow({
    required this.post,
    required this.onTap,
    this.autofocus = false,
  });

  final HgPost post;
  final VoidCallback onTap;
  final bool autofocus;

  @override
  Widget build(BuildContext context) {
    return TvFocusable(
      autofocus: autofocus,
      onTap: onTap,
      builder: (context, focused) => AnimatedContainer(
        duration: const Duration(milliseconds: 130),
        padding: const EdgeInsets.all(11),
        decoration: BoxDecoration(
          color: focused ? kTvSurfaceHigh : kTvSurface,
          borderRadius: BorderRadius.circular(13),
          border: Border.all(
            color: focused ? kTvOrange : kTvLine,
            width: focused ? 2 : 1,
          ),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(9),
              child: SizedBox(
                width: 124,
                height: 88,
                child: HgCoverImage(url: post.cover, title: post.title),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: SizedBox(
                height: 88,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      post.title,
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: focused ? Colors.white : kTvText,
                        fontSize: 14,
                        height: 1.38,
                        fontWeight: FontWeight.w700,
                        decoration: TextDecoration.none,
                      ),
                    ),
                    const Spacer(),
                    Row(
                      children: [
                        if (post.tags.isNotEmpty)
                          Flexible(
                            child: Text(
                              post.tags.first,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: Color(0xFF9A6A55),
                                fontSize: 10.5,
                                decoration: TextDecoration.none,
                              ),
                            ),
                          ),
                        const Spacer(),
                        const Icon(
                          Icons.local_fire_department_rounded,
                          size: 13,
                          color: Color(0xFFFF8B5A),
                        ),
                        const SizedBox(width: 2),
                        Text(
                          formatCount(post.hot),
                          style: const TextStyle(
                            color: Color(0xFF929297),
                            fontSize: 10.5,
                            decoration: TextDecoration.none,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
