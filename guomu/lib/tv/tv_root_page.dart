import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../hg/api/hg_api.dart';
import '../hg/models/hg_models.dart';
import '../hg/services/tv_phone_input_server.dart';
import '../hg/widgets/secure_cover.dart';
import 'tv_detail_page.dart';
import 'tv_qr_image.dart';
import 'tv_rank_view.dart';
import 'tv_widgets.dart';

/// The TV entry point hosted inside hongguoTV's embedded Flutter engine.
class TvRootPage extends StatefulWidget {
  const TvRootPage({super.key});

  @override
  State<TvRootPage> createState() => _TvRootPageState();
}

class _TvRootPageState extends State<TvRootPage> {
  static const _tabs = ['首页', '找剧', '榜单', '搜索'];

  /// 两次返回键的有效间隔：超过这段时间就重新提示，不直接退出。
  static const _exitWindow = Duration(seconds: 2);
  int _tab = 0;
  DateTime? _lastBackAt;
  OverlayEntry? _exitHint;
  Timer? _exitHintTimer;

  /// 顶栏焦点作用域：用来判断当前焦点是否停留在分类栏。
  final FocusNode _topBarScope = FocusNode(debugLabel: 'tv-topbar-scope');
  late final List<FocusNode> _tabNodes =
      List.generate(_tabs.length, (_) => FocusNode(debugLabel: 'tv-tab'));

  @override
  void initState() {
    super.initState();
    // 进入果幕时焦点默认落在首页顶栏。
    WidgetsBinding.instance.addPostFrameCallback((_) => _tabNodes[0].requestFocus());
  }

  @override
  void dispose() {
    _exitHintTimer?.cancel();
    _exitHint?.remove();
    _exitHint = null;
    _topBarScope.dispose();
    for (final node in _tabNodes) {
      node.dispose();
    }
    super.dispose();
  }

  void _selectTab(int index) {
    if (_tab == index) return;
    setState(() => _tab = index);
    _tabNodes[index].requestFocus();
  }

  bool _isWithinTopBar(FocusNode? node) {
    var n = node;
    while (n != null) {
      if (identical(n, _topBarScope)) return true;
      n = n.parent;
    }
    return false;
  }

  /// 焦点从浏览区回到当前分类的顶栏。
  void _focusTopBar() => _tabNodes[_tab].requestFocus();

  /// 与 StarScout TV 版一致的退出方式：第一次按返回只提示，2 秒内再按才退出。
  /// 退出后 Activity 结束，自然回到红果。
  void _handleBack(bool didPop, Object? result) {
    if (didPop) return;
    // 焦点还在浏览区：先回到分类顶栏，不退出。
    if (!_isWithinTopBar(FocusManager.instance.primaryFocus)) {
      _focusTopBar();
      return;
    }
    // 焦点已在顶栏：才走两次返回退出。
    final now = DateTime.now();
    final last = _lastBackAt;
    if (last != null && now.difference(last) <= _exitWindow) {
      _hideExitHint();
      SystemNavigator.pop();
      return;
    }
    _lastBackAt = now;
    _showExitHint();
  }

  void _showExitHint() {
    _hideExitHint();
    final overlay = Overlay.maybeOf(context);
    if (overlay == null) return;
    _exitHint = OverlayEntry(
      builder: (context) => Positioned(
        left: 0,
        right: 0,
        bottom: 64,
        child: IgnorePointer(
          child: Center(
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 26, vertical: 12),
              decoration: BoxDecoration(
                color: const Color(0xE6000000),
                borderRadius: BorderRadius.circular(28),
                border: Border.all(color: const Color(0x33FFFFFF)),
              ),
              child: const Text(
                '再按一次退出应用程序',
                style: TextStyle(
                  color: Color(0xFFFFFFFF),
                  fontSize: 16,
                  fontWeight: FontWeight.w500,
                  decoration: TextDecoration.none,
                ),
              ),
            ),
          ),
        ),
      ),
    );
    overlay.insert(_exitHint!);
    _exitHintTimer = Timer(_exitWindow, _hideExitHint);
  }

  void _hideExitHint() {
    _exitHintTimer?.cancel();
    _exitHintTimer = null;
    _exitHint?.remove();
    _exitHint = null;
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: _handleBack,
      child: _buildShell(context),
    );
  }

  Widget _buildShell(BuildContext context) {
    return Scaffold(
      backgroundColor: kTvBg,
      resizeToAvoidBottomInset: false,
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
            Focus(
              focusNode: _topBarScope,
              canRequestFocus: false,
              child: _TopBar(tab: _tab, onSelect: _selectTab, tabNodes: _tabNodes),
            ),
            Expanded(
              child: KeyedSubtree(
                key: ValueKey<int>(_tab),
                child: switch (_tab) {
                  0 => const TvHomeView(),
                  1 => const TvBrowseView(),
                  2 => const TvRankView(),
                  _ => const TvSearchView(),
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _TopBar extends StatelessWidget {
  const _TopBar({
    required this.tab,
    required this.onSelect,
    required this.tabNodes,
  });

  final int tab;
  final ValueChanged<int> onSelect;
  final List<FocusNode> tabNodes;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 62,
      padding: const EdgeInsets.symmetric(horizontal: 34),
      decoration: BoxDecoration(
        color: const Color(0xFF0D0E14).withValues(alpha: 0.92),
        border: const Border(bottom: BorderSide(color: kTvLine, width: 1)),
      ),
      child: Row(
        children: [
          const TvBrand(),
          const SizedBox(width: 42),
          for (var i = 0; i < _TvRootPageState._tabs.length; i++)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: TvFocusable(
                focusNode: tabNodes[i],
                onTap: () => onSelect(i),
                builder: (context, focused) {
                  final selected = tab == i;
                  return AnimatedContainer(
                    duration: const Duration(milliseconds: 140),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 9,
                    ),
                    decoration: BoxDecoration(
                      color: focused
                          ? kTvSurfaceHigh
                          : selected
                              ? kTvOrange.withValues(alpha: 0.13)
                              : Colors.transparent,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: focused
                            ? Colors.white
                            : selected
                                ? kTvOrange.withValues(alpha: 0.7)
                                : Colors.transparent,
                        width: focused ? 2 : 1.2,
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (selected) ...[
                          Container(
                            width: 6,
                            height: 6,
                            decoration: const BoxDecoration(
                              color: kTvOrange,
                              shape: BoxShape.circle,
                            ),
                          ),
                          const SizedBox(width: 7),
                        ],
                        Text(
                          _TvRootPageState._tabs[i],
                          style: TextStyle(
                            color: selected || focused
                                ? Colors.white
                                : const Color(0xFFB9BAC6),
                            fontSize: 15.5,
                            fontWeight: selected || focused
                                ? FontWeight.w800
                                : FontWeight.w600,
                            height: 1.2,
                            decoration: TextDecoration.none,
                          ),
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
          const Spacer(),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.045),
              borderRadius: BorderRadius.circular(20),
            ),
            child: const Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.settings_remote_rounded,
                  color: kTvMuted,
                  size: 15,
                ),
                SizedBox(width: 6),
                Text(
                  '方向键移动 · OK 确认 · 返回键退出果幕',
                  style: TextStyle(
                    color: kTvMuted,
                    fontSize: 11.5,
                    fontWeight: FontWeight.w500,
                    height: 1.2,
                    decoration: TextDecoration.none,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

void openTvDetail(BuildContext context, int videoId, {String? title}) {
  Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => TvDetailPage(videoId: videoId, initialTitle: title),
    ),
  );
}

// ---------------------------------------------------------------------------
// Home
// ---------------------------------------------------------------------------

class TvHomeView extends StatefulWidget {
  const TvHomeView({super.key});

  @override
  State<TvHomeView> createState() => _TvHomeViewState();
}

class _TvHomeViewState extends State<TvHomeView> {
  HgHomeData? _data;
  Object? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _error = null;
      _data = null;
    });
    try {
      final data = await context.read<HgApi>().home();
      if (!mounted) return;
      setState(() => _data = data);
    } catch (error) {
      if (!mounted) return;
      setState(() => _error = error);
    }
  }

  @override
  Widget build(BuildContext context) {
    final error = _error;
    if (error != null) {
      return TvError(message: tvErrorText(error), onRetry: _load);
    }
    final data = _data;
    if (data == null) {
      return const TvLoading(message: '正在接入果幕线路…');
    }
    if (data.isEmpty) {
      return TvError(
        message: '线路暂时没有返回内容，请稍后重试。',
        onRetry: _load,
      );
    }
    final sections = <_ShelfData>[
      if (data.featured.isNotEmpty)
        _ShelfData('精选推荐', data.featured),
      if (data.latest.isNotEmpty) _ShelfData('最近上新', data.latest),
      for (final rail in data.categoryRails)
        if (rail.videos.isNotEmpty) _ShelfData(rail.name, rail.videos),
    ];
    return SingleChildScrollView(
      key: const PageStorageKey<String>('tv-home-scroll'),
      padding: const EdgeInsets.only(bottom: 22),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SizedBox(height: 10),
          if (data.banners.isNotEmpty)
            _HeroRow(banners: data.banners.take(8).toList(growable: false)),
          const SizedBox(height: 10),
          for (var i = 0; i < sections.length; i++)
            _Shelf(
              title: sections[i].title,
              items: sections[i].items,
              autofocusFirst: data.banners.isEmpty && i == 0,
            ),
        ],
      ),
    );
  }
}

class _ShelfData {
  const _ShelfData(this.title, this.items);
  final String title;
  final List<HgVideoCard> items;
}

class _HeroRow extends StatelessWidget {
  const _HeroRow({required this.banners});

  final List<HgHomeBanner> banners;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 198,
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 34),
        child: Row(
          children: [
            for (var i = 0; i < banners.length; i++)
              Padding(
                padding: const EdgeInsets.only(right: 14),
                child: _HeroCard(
                  banner: banners[i],
                  autofocus: i == 0,
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _HeroCard extends StatelessWidget {
  const _HeroCard({required this.banner, required this.autofocus});

  final HgHomeBanner banner;
  final bool autofocus;

  @override
  Widget build(BuildContext context) {
    return TvFocusable(
      autofocus: autofocus,
      onTap: () => openTvDetail(
        context,
        banner.videoId,
        title: banner.title,
      ),
      builder: (context, focused) {
        return AnimatedScale(
          alignment: Alignment.centerLeft,
          scale: focused ? 1.018 : 1,
          duration: const Duration(milliseconds: 150),
          curve: Curves.easeOutCubic,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 150),
            width: 432,
            height: 194,
            clipBehavior: Clip.antiAlias,
            decoration: BoxDecoration(
              color: kTvSurface,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(
                color: focused ? kTvOrange : const Color(0xFF343644),
                width: focused ? 3 : 1,
              ),
              boxShadow: focused
                  ? [
                      BoxShadow(
                        color: kTvOrange.withValues(alpha: 0.28),
                        blurRadius: 26,
                        offset: const Offset(0, 8),
                      ),
                    ]
                  : const [],
            ),
            child: Stack(
              fit: StackFit.expand,
              children: [
                HgCoverImage(url: banner.image, title: banner.title),
                DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        Colors.black.withValues(alpha: 0.08),
                        Colors.black.withValues(alpha: 0.2),
                        Colors.black.withValues(alpha: 0.93),
                      ],
                      stops: const [0, 0.42, 1],
                    ),
                  ),
                ),
                Positioned(
                  left: 16,
                  top: 14,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 9,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.55),
                      borderRadius: BorderRadius.circular(7),
                      border: Border.all(
                        color: kTvOrange.withValues(alpha: 0.75),
                      ),
                    ),
                    child: const Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.local_fire_department_rounded,
                          color: kTvOrangeSoft,
                          size: 14,
                        ),
                        SizedBox(width: 3),
                        Text(
                          '果幕热播',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 11.5,
                            fontWeight: FontWeight.w800,
                            height: 1.2,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                if (banner.score > 0)
                  Positioned(
                    right: 15,
                    top: 14,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.57),
                        borderRadius: BorderRadius.circular(7),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(
                            Icons.star_rounded,
                            color: Color(0xFFFFD166),
                            size: 14,
                          ),
                          const SizedBox(width: 3),
                          Text(
                            banner.score.toStringAsFixed(1),
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 12,
                              fontWeight: FontWeight.w800,
                              height: 1.2,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                Positioned(
                  left: 18,
                  right: 18,
                  bottom: 14,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        banner.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 23,
                          fontWeight: FontWeight.w900,
                          height: 1.18,
                          letterSpacing: 0.2,
                          shadows: [
                            Shadow(color: Colors.black, blurRadius: 12),
                          ],
                          decoration: TextDecoration.none,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Row(
                        children: [
                          Text(
                            banner.episodeLabel.isEmpty
                                ? '立即观看'
                                : banner.episodeLabel,
                            style: const TextStyle(
                              color: kTvOrangeSoft,
                              fontSize: 12.5,
                              fontWeight: FontWeight.w800,
                              height: 1.25,
                              decoration: TextDecoration.none,
                            ),
                          ),
                          if (banner.tags.isNotEmpty) ...[
                            const SizedBox(width: 9),
                            Expanded(
                              child: Text(
                                banner.tags.take(3).join(' · '),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: Color(0xFFD4D4DC),
                                  fontSize: 12,
                                  fontWeight: FontWeight.w500,
                                  height: 1.25,
                                  decoration: TextDecoration.none,
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                      if (banner.description.isNotEmpty) ...[
                        const SizedBox(height: 4),
                        Text(
                          banner.description,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Color(0xFFCACBD2),
                            fontSize: 12.5,
                            height: 1.3,
                            decoration: TextDecoration.none,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                Positioned(
                  right: 14,
                  bottom: 14,
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 140),
                    width: 38,
                    height: 38,
                    decoration: BoxDecoration(
                      color: focused ? kTvOrange : Colors.white.withValues(alpha: 0.18),
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: Colors.white.withValues(alpha: focused ? 0.9 : 0.35),
                        width: 1.2,
                      ),
                    ),
                    child: const Icon(
                      Icons.play_arrow_rounded,
                      color: Colors.white,
                      size: 25,
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _Shelf extends StatelessWidget {
  const _Shelf({
    required this.title,
    required this.items,
    this.autofocusFirst = false,
  });

  final String title;
  final List<HgVideoCard> items;
  final bool autofocusFirst;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 9),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(38, 0, 38, 8),
            child: Row(
              children: [
                Container(
                  width: 4,
                  height: 17,
                  decoration: BoxDecoration(
                    color: kTvOrange,
                    borderRadius: BorderRadius.circular(3),
                    boxShadow: [
                      BoxShadow(
                        color: kTvOrange.withValues(alpha: 0.42),
                        blurRadius: 8,
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 9),
                Text(
                  title,
                  style: const TextStyle(
                    color: kTvText,
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                    height: 1.25,
                    letterSpacing: 0.3,
                    decoration: TextDecoration.none,
                  ),
                ),
                const Spacer(),
                Text(
                  '${items.length} 部',
                  style: const TextStyle(
                    color: kTvMuted,
                    fontSize: 11.5,
                    fontWeight: FontWeight.w500,
                    height: 1.25,
                    decoration: TextDecoration.none,
                  ),
                ),
              ],
            ),
          ),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 34),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (var i = 0; i < items.length; i++)
                  Padding(
                    padding: const EdgeInsets.only(right: 11),
                    child: TvPosterCard(
                      item: items[i],
                      autofocus: autofocusFirst && i == 0,
                      onTap: () => openTvDetail(
                        context,
                        items[i].id,
                        title: items[i].title,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Browse
// ---------------------------------------------------------------------------

class TvBrowseView extends StatefulWidget {
  const TvBrowseView({super.key});

  @override
  State<TvBrowseView> createState() => _TvBrowseViewState();
}

class _TvBrowseViewState extends State<TvBrowseView> {
  static const _filters = [
    ('全部', 'all'),
    ('短剧', 'ai-duanju'),
    ('漫剧', 'ai-manju'),
    ('热门', 'hot'),
    ('最新', 'latest'),
  ];

  int _filter = 0;
  final List<HgVideoCard> _items = [];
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
      final page = await _request(_filter, 1);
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

  Future<HgPage<HgVideoCard>> _request(int filter, int page) async {
    final api = context.read<HgApi>();
    final entry = _filters[filter];
    switch (entry.$2) {
      case 'all':
        return api.feed(page: page, size: 30);
      case 'ai-duanju':
      case 'ai-manju':
        return api.category(entry.$2, page: page, size: 30);
      case 'hot':
        final result = await api.feed(page: page, size: 30);
        final sorted = [...result.items]..sort(
            (a, b) => b.hot != a.hot
                ? b.hot.compareTo(a.hot)
                : b.score.compareTo(a.score),
          );
        return HgPage<HgVideoCard>(items: sorted, pagination: result.pagination);
      default:
        final result = await api.feed(page: page, size: 30);
        final sorted = [...result.items]..sort(
            (a, b) => b.newAt != a.newAt
                ? b.newAt.compareTo(a.newAt)
                : b.createdAt.compareTo(a.createdAt),
          );
        return HgPage<HgVideoCard>(items: sorted, pagination: result.pagination);
    }
  }

  void _selectFilter(int index) {
    _filter = index;
    _focusCards = true;
    _loadFirst();
  }

  Future<void> _loadMore() async {
    if (_loadingMore || _page >= _pages) return;
    final generation = _generation;
    setState(() => _loadingMore = true);
    try {
      final result = await _request(_filter, _page + 1);
      if (!mounted || generation != _generation) return;
      setState(() {
        _items.addAll(result.items);
        _page = result.pagination.page;
        _pages = result.pagination.pages;
        _loadingMore = false;
      });
    } catch (error) {
      if (!mounted || generation != _generation) return;
      setState(() => _loadingMore = false);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('加载失败：${tvErrorText(error)}')),
        );
      }
    }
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
                '找剧',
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
              Padding(
                padding: const EdgeInsets.only(bottom: 3),
                child: Text(
                  '全片库浏览',
                  style: TextStyle(
                    color: kTvMuted.withValues(alpha: 0.9),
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
                for (var i = 0; i < _filters.length; i++)
                  Padding(
                    padding: const EdgeInsets.only(right: 10),
                    child: Center(
                      child: TvChip(
                        label: _filters[i].$1,
                        selected: _filter == i,
                        autofocus: i == 0,
                        onTap: () => _selectFilter(i),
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
    if (_loading) return const TvLoading(message: '正在打开果幕片库…');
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
      key: PageStorageKey<String>('tv-browse-${_filters[_filter].$2}'),
      padding: const EdgeInsets.fromLTRB(38, 9, 38, 26),
      child: Column(
        children: [
          Align(
            alignment: Alignment.centerLeft,
            child: Wrap(
              spacing: 15,
              runSpacing: 12,
              children: [
                for (var i = 0; i < _items.length; i++)
                  TvPosterCard(
                    item: _items[i],
                    width: 159,
                    autofocus: _focusCards && i == 0,
                    onTap: () => openTvDetail(
                      context,
                      _items[i].id,
                      title: _items[i].title,
                    ),
                  ),
              ],
            ),
          ),
          if (_page < _pages)
            Padding(
              padding: const EdgeInsets.only(top: 17),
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
                '—  已到片库末尾  —',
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

// ---------------------------------------------------------------------------
// Search
// ---------------------------------------------------------------------------

class TvSearchView extends StatefulWidget {
  const TvSearchView({super.key});

  @override
  State<TvSearchView> createState() => _TvSearchViewState();
}

class _TvSearchViewState extends State<TvSearchView> {
  static const MethodChannel _tvChannel = MethodChannel('com.guomu.huangguo/tv');

  final TextEditingController _controller = TextEditingController();
  final FocusNode _fieldFocus = FocusNode(debugLabel: 'tv-search-field');
  final FocusNode _buttonFocus = FocusNode(debugLabel: 'tv-search-button');
  final FocusNode _scanFocus = FocusNode(debugLabel: 'tv-search-scan');
  OverlayEntry? _qrOverlay;
  /// 扫码弹窗是否打开；打开期间拦截返回键，先关弹窗而不是退出/回顶栏。
  bool _qrOpen = false;
  final List<HgVideoCard> _results = [];
  List<String> _hot = const [];
  List<String> _suggestions = const [];
  bool _loading = false;
  bool _loadingMore = false;
  bool _searched = false;
  bool _focusResults = false;
  bool _imeMissing = false;
  bool _fieldFocused = false;
  Object? _error;
  String _keyword = '';
  int _page = 1;
  int _pages = 1;
  int _generation = 0;
  String? _phoneUrl;
  Timer? _suggestionTimer;

  @override
  void initState() {
    super.initState();
    _loadHot();
    _startPhoneServer();
    _fieldFocus.addListener(_onFieldFocusChange);
    _controller.addListener(_onFieldChanged);
  }

  void _onFieldFocusChange() {
    if (!mounted) return;
    setState(() => _fieldFocused = _fieldFocus.hasFocus);
  }

  // 外层 Focus 是遥控器方向键遍历真正命中的节点，高亮以外层是否持有焦点
  // （自身或后代输入框）为准，避免焦点已回到输入框但 _fieldFocus 未点亮、
  // 屏幕上看不出焦点的问题。
  void _onWrapperFocusChange(bool focused) {
    if (!mounted) return;
    setState(() => _fieldFocused = focused);
  }

  Future<void> _startPhoneServer() async {
    try {
      final info = await TvPhoneInputServer.start(_onPhoneSubmit);
      if (!mounted) return;
      final host = info?.address;
      final port = info?.port;
      if (host != null && port != null) {
        _phoneUrl = 'http://$host:$port';
      }
      _pushState();
    } catch (_) {
      // 手机网页输入是兜底通道，起不来不影响电视端搜索。
    }
  }

  void _closeQrPanel() {
    _qrOverlay?.remove();
    _qrOverlay = null;
    if (_qrOpen) setState(() => _qrOpen = false);
  }

  void _openQrPanel() {
    final url = _phoneUrl;
    if (url == null) return;
    _closeQrPanel();
    final overlay = Overlay.maybeOf(context);
    if (overlay == null) return;
    _qrOverlay = OverlayEntry(
      builder: (context) => _QrSearchDialog(
        url: url,
        onClose: () {
          _closeQrPanel();
          if (mounted) _scanFocus.requestFocus();
        },
      ),
    );
    overlay.insert(_qrOverlay!);
    setState(() => _qrOpen = true);
  }

  void _onPhoneSubmit(String keyword) {
    final text = keyword.trim();
    if (text.isEmpty) return;
    _controller.text = text;
    _search(keyword: text);
  }

  void _onFieldChanged() {
    final text = _controller.text.trim();
    _pushState();
    final timer = _suggestionTimer;
    if (timer != null) timer.cancel();
    _suggestionTimer = Timer(const Duration(milliseconds: 280), () {
      _refreshSuggestions(text);
    });
  }

  Future<void> _refreshSuggestions(String keyword) async {
    if (keyword.isEmpty) {
      if (mounted) setState(() => _suggestions = const []);
      return;
    }
    try {
      final words = await context.read<HgApi>().searchSuggestions(keyword);
      if (!mounted) return;
      setState(() => _suggestions = words.take(12).toList(growable: false));
      _pushState();
    } catch (_) {
      // 候选词是辅助项，失败不影响搜索。
    }
  }

  void _pushState() {
    unawaited(
      TvPhoneInputServer.pushState(
        keyword: _controller.text.trim(),
        suggestions: _suggestions,
        hotWords: _hot,
      ),
    );
  }

  Future<void> _loadHot() async {
    try {
      final words = await context.read<HgApi>().hotSearchWords();
      if (!mounted) return;
      setState(() => _hot = words.take(24).toList(growable: false));
      _pushState();
    } catch (_) {
      // Hot words are a convenience; typing still works without them.
    }
  }

  Future<void> _search({String? keyword}) async {
    final text = (keyword ?? _controller.text).trim();
    if (text.isEmpty) {
      _fieldFocus.requestFocus();
      return;
    }
    if (keyword != null) _controller.text = keyword;
    _fieldFocus.unfocus();
    FocusManager.instance.primaryFocus?.unfocus();
    final generation = ++_generation;
    setState(() {
      _keyword = text;
      _searched = true;
      _loading = true;
      _focusResults = true;
      _error = null;
      _results.clear();
      _page = 1;
      _pages = 1;
    });
    try {
      final page = await context.read<HgApi>().search(text, page: 1, size: 30);
      if (!mounted || generation != _generation) return;
      setState(() {
        _results.addAll(page.items);
        _page = page.pagination.page;
        _pages = page.pagination.pages;
        _loading = false;
      });
      _pushState();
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
      final page =
          await context.read<HgApi>().search(_keyword, page: _page + 1, size: 30);
      if (!mounted || generation != _generation) return;
      setState(() {
        _results.addAll(page.items);
        _page = page.pagination.page;
        _pages = page.pagination.pages;
        _loadingMore = false;
      });
    } catch (_) {
      if (!mounted || generation != _generation) return;
      setState(() => _loadingMore = false);
    }
  }

  void _searchHot(String word) {
    _controller.text = word;
    _search(keyword: word);
  }

  // 遥控器在输入框里的行为：上下键把焦点挪出去、左右键移光标、OK 呼出输入法。
  // 不拦的话 TextField 会把方向键和 OK 全部吃掉，遥控器就“卡”在输入框里。
  KeyEventResult _handleFieldKey(FocusNode node, KeyEvent event) {
    if (event is KeyUpEvent) return KeyEventResult.ignored;
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.arrowUp) {
      _leaveField(TraversalDirection.up);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowDown) {
      _leaveField(TraversalDirection.down);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowLeft) {
      if (_controller.text.isEmpty) {
        _leaveField(TraversalDirection.left);
      } else {
        _moveCaret(-1);
      }
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowRight) {
      if (_controller.text.isEmpty) {
        _leaveField(TraversalDirection.right);
      } else {
        _moveCaret(1);
      }
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.select ||
        key == LogicalKeyboardKey.enter ||
        key == LogicalKeyboardKey.numpadEnter ||
        key == LogicalKeyboardKey.gameButtonA) {
      unawaited(_openIme());
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  void _leaveField(TraversalDirection direction) {
    if (_fieldFocus.focusInDirection(direction)) return;
    if (direction == TraversalDirection.right) {
      _buttonFocus.requestFocus();
    }
  }

  void _moveCaret(int delta) {
    final value = _controller.value;
    final selection = value.selection;
    final base = selection.isValid ? selection.baseOffset : value.text.length;
    final next = (base + delta).clamp(0, value.text.length);
    _controller.selection = TextSelection.collapsed(offset: next);
  }

  Future<void> _openIme() async {
    var shown = false;
    try {
      shown = await _tvChannel.invokeMethod<bool>('showIme') ?? false;
    } catch (_) {
      shown = false;
    }
    if (!mounted) return;
    final missing = !shown;
    if (_imeMissing != missing) setState(() => _imeMissing = missing);
  }

  @override
  void dispose() {
    _generation++;
    _suggestionTimer?.cancel();
    _fieldFocus.removeListener(_onFieldFocusChange);
    _controller.removeListener(_onFieldChanged);
    _qrOverlay?.remove();
    _qrOverlay = null;
    unawaited(TvPhoneInputServer.stop());
    _controller.dispose();
    _fieldFocus.dispose();
    _buttonFocus.dispose();
    _scanFocus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: !_qrOpen,
      onPopInvokedWithResult: (didPop, _) {
        // 弹窗打开时返回键先关弹窗；弹窗已关再由外层处理退出/回退。
        if (!didPop && _qrOpen) {
          _closeQrPanel();
          if (mounted) _scanFocus.requestFocus();
        }
      },
      child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(38, 15, 38, 11),
          child: Row(
            children: [
              const Icon(Icons.search_rounded, color: kTvOrange, size: 28),
              const SizedBox(width: 8),
              const Text(
                '搜索',
                style: TextStyle(
                  color: kTvText,
                  fontSize: 25,
                  fontWeight: FontWeight.w900,
                  height: 1.15,
                  letterSpacing: 0.5,
                  decoration: TextDecoration.none,
                ),
              ),
              const SizedBox(width: 12),
              const Expanded(
                child: Text(
                  'OK 呼出输入法 · 选「扫码」用手机打字 · 返回键退出果幕',
                  style: TextStyle(
                    color: kTvMuted,
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                    height: 1.3,
                    decoration: TextDecoration.none,
                  ),
                ),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 38),
          child: Row(
            children: [
              Expanded(
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 130),
                  decoration: BoxDecoration(
                    color: _fieldFocused
                        ? kTvOrange.withValues(alpha: 0.1)
                        : kTvSurface,
                    borderRadius: BorderRadius.circular(13),
                    border: Border.all(
                      color: _fieldFocused
                          ? kTvOrange
                          : const Color(0xFF3A3D4B),
                      width: _fieldFocused ? 2.8 : 1.5,
                    ),
                    boxShadow: _fieldFocused
                        ? [
                            BoxShadow(
                              color: kTvOrange.withValues(alpha: 0.3),
                              blurRadius: 16,
                              spreadRadius: 1,
                              offset: const Offset(0, 0),
                            ),
                          ]
                        : const [],
                  ),
                  child: SizedBox(
                    height: 48,
                    child: Focus(
                    onKeyEvent: _handleFieldKey,
                    onFocusChange: _onWrapperFocusChange,
                    child: TextField(
                    controller: _controller,
                    focusNode: _fieldFocus,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                      height: 1.3,
                    ),
                    cursorColor: kTvOrange,
                    textInputAction: TextInputAction.search,
                    onSubmitted: (_) => _search(),
                    decoration: InputDecoration(
                      hintText: '搜片名、题材或演员',
                      hintStyle: const TextStyle(
                        color: Color(0xFF7F808C),
                        fontSize: 15,
                        fontWeight: FontWeight.w500,
                      ),
                      prefixIcon: Icon(
                        Icons.manage_search_rounded,
                        color: _fieldFocused ? kTvOrange : kTvOrangeSoft,
                        size: 23,
                      ),
                      filled: true,
                      fillColor: Colors.transparent,
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 15,
                        vertical: 12,
                      ),
                      enabledBorder: const OutlineInputBorder(
                        borderRadius: BorderRadius.all(Radius.circular(13)),
                        borderSide: BorderSide(color: Colors.transparent),
                      ),
                      focusedBorder: const OutlineInputBorder(
                        borderRadius: BorderRadius.all(Radius.circular(13)),
                        borderSide: BorderSide(color: Colors.transparent),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
              TvActionButton(
                label: '搜索',
                icon: Icons.search_rounded,
                focusNode: _buttonFocus,
                onTap: _search,
              ),
              const SizedBox(width: 12),
              TvActionButton(
                label: '扫码',
                icon: Icons.phonelink_rounded,
                primary: false,
                focusNode: _scanFocus,
                onTap: _openQrPanel,
              ),
            ],
          ),
        ),
        if (_imeMissing)
          Padding(
            padding: const EdgeInsets.fromLTRB(38, 9, 38, 0),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
              decoration: BoxDecoration(
                color: kTvOrange.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: kTvOrange.withValues(alpha: 0.55)),
              ),
              child: const Text(
                '这台设备没检测到可用的输入法，呼不出键盘。装一个电视输入法（例如搜狗输入法电视版）就能打中文；'
                '现在也可以按下键选下面的热词直接搜。',
                style: TextStyle(
                  color: kTvOrangeSoft,
                  fontSize: 12.5,
                  height: 1.45,
                  decoration: TextDecoration.none,
                ),
              ),
            ),
          ),
        Expanded(child: _buildBody()),
      ],
      ),
    );
  }

  Widget _buildBody() {
    if (_loading) return const TvLoading(message: '正在搜索果幕片库…');
    final error = _error;
    if (error != null) {
      return TvError(
        message: tvErrorText(error),
        onRetry: () => _search(keyword: _keyword),
      );
    }
    if (!_searched) {
      return SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(38, 15, 38, 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (_suggestions.isNotEmpty) ...[
              const Row(
                children: [
                  Icon(Icons.subject_rounded, color: kTvOrange, size: 19),
                  SizedBox(width: 6),
                  Text(
                    '候选词',
                    style: TextStyle(
                      color: kTvText,
                      fontSize: 17,
                      fontWeight: FontWeight.w800,
                      height: 1.25,
                      decoration: TextDecoration.none,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 13),
              Wrap(
                spacing: 10,
                runSpacing: 11,
                children: [
                  for (final word in _suggestions)
                    TvChip(label: word, onTap: () => _searchHot(word)),
                ],
              ),
              const SizedBox(height: 22),
            ],
            const Row(
              children: [
                Icon(
                  Icons.local_fire_department_rounded,
                  color: kTvOrange,
                  size: 19,
                ),
                SizedBox(width: 6),
                Text(
                  '大家在搜',
                  style: TextStyle(
                    color: kTvText,
                    fontSize: 17,
                    fontWeight: FontWeight.w800,
                    height: 1.25,
                    decoration: TextDecoration.none,
                  ),
                ),
                SizedBox(width: 9),
                Text(
                  '选择一个热词即可搜索',
                  style: TextStyle(
                    color: kTvMuted,
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                    height: 1.25,
                    decoration: TextDecoration.none,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 13),
            if (_hot.isEmpty)
              const Padding(
                padding: EdgeInsets.only(top: 25),
                child: Text(
                  '热门搜索暂未加载，可以按方向键上移到输入框直接搜索。',
                  style: TextStyle(
                    color: kTvMuted,
                    fontSize: 13.5,
                    height: 1.5,
                    decoration: TextDecoration.none,
                  ),
                ),
              )
            else
              Wrap(
                spacing: 10,
                runSpacing: 11,
                children: [
                  for (var i = 0; i < _hot.length; i++)
                    TvChip(
                      label: '${i + 1}. ${_hot[i]}',
                      autofocus: i == 0,
                      onTap: () => _searchHot(_hot[i]),
                    ),
                ],
              ),
          ],
        ),
      );
    }
    if (_results.isEmpty) {
      return SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(38, 25, 38, 30),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '没有找到“$_keyword”相关短剧',
              style: const TextStyle(
                color: kTvText,
                fontSize: 19,
                fontWeight: FontWeight.w800,
                height: 1.3,
                decoration: TextDecoration.none,
              ),
            ),
            const SizedBox(height: 7),
            const Text(
              '可以按方向键上移回到输入框，换一个片名或题材再试试。',
              style: TextStyle(
                color: kTvMuted,
                fontSize: 13.5,
                height: 1.5,
                decoration: TextDecoration.none,
              ),
            ),
          ],
        ),
      );
    }
    return SingleChildScrollView(
      key: ValueKey<String>('tv-search-$_keyword'),
      padding: const EdgeInsets.fromLTRB(38, 14, 38, 26),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                '“$_keyword”的搜索结果',
                style: const TextStyle(
                  color: kTvText,
                  fontSize: 15.5,
                  fontWeight: FontWeight.w800,
                  height: 1.3,
                  decoration: TextDecoration.none,
                ),
              ),
              const SizedBox(width: 9),
              Text(
                '找到 ${_results.length} 部 · 方向键浏览，OK 查看详情',
                style: const TextStyle(
                  color: kTvMuted,
                  fontSize: 12,
                  fontWeight: FontWeight.w500,
                  height: 1.3,
                  decoration: TextDecoration.none,
                ),
              ),
            ],
          ),
          const SizedBox(height: 11),
          Align(
            alignment: Alignment.centerLeft,
            child: Wrap(
              spacing: 15,
              runSpacing: 12,
              children: [
                for (var i = 0; i < _results.length; i++)
                  TvPosterCard(
                    item: _results[i],
                    width: 159,
                    autofocus: _focusResults && i == 0,
                    onTap: () => openTvDetail(
                      context,
                      _results[i].id,
                      title: _results[i].title,
                    ),
                  ),
              ],
            ),
          ),
          if (_page < _pages)
            Padding(
              padding: const EdgeInsets.only(top: 17),
              child: TvActionButton(
                label: _loadingMore ? '加载中…' : '加载更多',
                icon: Icons.expand_more_rounded,
                primary: false,
                onTap: _loadingMore ? null : _loadMore,
              ),
            ),
        ],
      ),
    );
  }
}

/// 搜索扫码弹窗：二维码 + 步骤 + 地址 + 局域网提示，遥控器按钮或返回键关闭。
class _QrSearchDialog extends StatelessWidget {
  const _QrSearchDialog({required this.url, required this.onClose});

  final String url;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    return Focus(
      autofocus: true,
      onKeyEvent: (node, event) {
        if (event is KeyDownEvent &&
            (event.logicalKey == LogicalKeyboardKey.escape ||
                event.logicalKey == LogicalKeyboardKey.goBack)) {
          onClose();
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      child: GestureDetector(
        onTap: onClose,
        child: Container(
          color: const Color(0xB3000000),
          alignment: Alignment.center,
          child: GestureDetector(
            onTap: () {},
            child: Container(
              width: 580,
              padding: const EdgeInsets.all(28),
              decoration: BoxDecoration(
                color: kTvSurface,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: kTvLine, width: 1.5),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text(
                    '手机扫码，在手机上打字',
                    style: TextStyle(
                      color: kTvText,
                      fontSize: 22,
                      fontWeight: FontWeight.w800,
                      decoration: TextDecoration.none,
                    ),
                  ),
                  const SizedBox(height: 24),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      TvQrImage(url: url, size: 180),
                      const SizedBox(width: 26),
                      const Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '① 手机扫码，用浏览器打开网页',
                              style: TextStyle(
                                color: kTvText,
                                fontSize: 15.5,
                                height: 1.7,
                                decoration: TextDecoration.none,
                              ),
                            ),
                            Text(
                              '② 在手机上输入剧名或关键词',
                              style: TextStyle(
                                color: kTvText,
                                fontSize: 15.5,
                                height: 1.7,
                                decoration: TextDecoration.none,
                              ),
                            ),
                            Text(
                              '③ 发送后电视自动回填并搜索',
                              style: TextStyle(
                                color: kTvText,
                                fontSize: 15.5,
                                height: 1.7,
                                decoration: TextDecoration.none,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 18),
                  SelectableText(
                    url,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      decoration: TextDecoration.none,
                    ),
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    '手机和电视连同一台路由器即可，不走公网。',
                    style: TextStyle(
                      color: kTvMuted,
                      fontSize: 12.5,
                      decoration: TextDecoration.none,
                    ),
                  ),
                  const SizedBox(height: 24),
                  TvActionButton(
                    label: '关闭扫码',
                    icon: Icons.close_rounded,
                    autofocus: true,
                    onTap: onClose,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
