import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../hg/api/hg_api.dart';
import '../hg/models/hg_models.dart';
import '../hg/utils/hg_format.dart';
import '../hg/widgets/secure_cover.dart';
import 'tv_detail_page.dart';
import 'tv_widgets.dart';

/// TV 榜单：热播榜 / 推荐榜 / 潜力榜，OK 进入剧集详情。
class TvRankView extends StatefulWidget {
  const TvRankView({super.key});

  @override
  State<TvRankView> createState() => _TvRankViewState();
}

class _TvRankViewState extends State<TvRankView> {
  static const _tabs = [
    ('hot', '热播榜', '按全站热度排序'),
    ('recommend', '推荐榜', '大家正在追的短剧'),
    ('potential', '潜力榜', '正在上升的新剧'),
  ];

  String _kind = 'hot';
  final Map<String, List<HgRankItem>> _cache = {};
  final Set<String> _loadingKinds = {};
  final Map<String, Object?> _errors = {};

  @override
  void initState() {
    super.initState();
    unawaited(_load('hot'));
  }

  Future<void> _load(String kind, {bool force = false}) async {
    if (_loadingKinds.contains(kind) || (!force && _cache.containsKey(kind))) {
      return;
    }
    setState(() {
      _loadingKinds.add(kind);
      _errors.remove(kind);
    });
    try {
      final api = context.read<HgApi>();
      final items = await (force ? api.refreshRank(kind) : api.rank(kind));
      if (mounted) setState(() => _cache[kind] = items);
    } catch (error) {
      if (mounted) setState(() => _errors[kind] = error);
    } finally {
      if (mounted) setState(() => _loadingKinds.remove(kind));
    }
  }

  void _select(String kind) {
    if (_kind == kind) return;
    setState(() => _kind = kind);
    if (!_cache.containsKey(kind) && !_loadingKinds.contains(kind)) {
      unawaited(_load(kind));
    }
  }

  void _open(int index) {
    final items = _cache[_kind] ?? const <HgRankItem>[];
    if (items.isEmpty) return;
    final item = items[index];
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => TvDetailPage(videoId: item.videoId, initialTitle: item.title),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final meta = _tabs.firstWhere((item) => item.$1 == _kind);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(38, 15, 38, 4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                '榜单',
                style: TextStyle(
                  color: kTvText,
                  fontSize: 25,
                  fontWeight: FontWeight.w900,
                  height: 1.15,
                  letterSpacing: 0.5,
                  decoration: TextDecoration.none,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                meta.$3,
                style: const TextStyle(
                  color: kTvMuted,
                  fontSize: 12,
                  decoration: TextDecoration.none,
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
                for (final tab in _tabs)
                  Padding(
                    padding: const EdgeInsets.only(right: 10),
                    child: Center(
                      child: TvChip(
                        label: tab.$2,
                        selected: _kind == tab.$1,
                        autofocus: tab.$1 == _kind,
                        onTap: () => _select(tab.$1),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
        Expanded(child: _buildRank(_kind)),
      ],
    );
  }

  Widget _buildRank(String kind) {
    final items = _cache[kind] ?? const <HgRankItem>[];
    final loading = _loadingKinds.contains(kind);
    final error = _errors[kind];
    if (loading && items.isEmpty) {
      return const TvLoading(message: '正在加载榜单…');
    }
    if (error != null && items.isEmpty) {
      return TvError(message: tvErrorText(error), onRetry: () => _load(kind, force: true));
    }
    if (items.isEmpty) {
      return TvError(message: '榜单暂时为空', onRetry: () => _load(kind, force: true));
    }
    return SingleChildScrollView(
      key: PageStorageKey<String>('tv-rank-$kind'),
      padding: const EdgeInsets.fromLTRB(38, 12, 38, 26),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _RankHero(item: items.first, onTap: () => _open(0)),
          const SizedBox(height: 22),
          const Text(
            '本期完整榜单',
            style: TextStyle(
              color: kTvText,
              fontSize: 17,
              fontWeight: FontWeight.w800,
              letterSpacing: -0.3,
              decoration: TextDecoration.none,
            ),
          ),
          const SizedBox(height: 12),
          for (var i = 1; i < items.length; i++)
            Padding(
              padding: const EdgeInsets.only(bottom: 9),
              child: _RankRow(item: items[i], onTap: () => _open(i)),
            ),
        ],
      ),
    );
  }
}

class _RankHero extends StatelessWidget {
  const _RankHero({required this.item, required this.onTap});

  final HgRankItem item;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return TvFocusable(
      onTap: onTap,
      builder: (context, focused) => AnimatedContainer(
        duration: const Duration(milliseconds: 140),
        height: 224,
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(26),
          border: Border.all(
            color: focused ? kTvOrange : Colors.transparent,
            width: 2,
          ),
        ),
        child: Stack(
          fit: StackFit.expand,
          children: [
            HgCoverImage(url: item.cover, title: item.title),
            const DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.centerLeft,
                  end: Alignment.centerRight,
                  colors: [
                    Color(0xF5000000),
                    Color(0xA8000000),
                    Color(0x05000000),
                  ],
                  stops: [0, 0.58, 1],
                ),
              ),
            ),
            Positioned(
              left: 20,
              top: 18,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                decoration: BoxDecoration(
                  color: kTvOrange,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: const Text(
                  'TOP 01',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 10,
                    fontWeight: FontWeight.w900,
                    letterSpacing: 0.6,
                  ),
                ),
              ),
            ),
            Positioned(
              left: 20,
              right: 106,
              bottom: 20,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    item.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 23,
                      height: 1.16,
                      fontWeight: FontWeight.w900,
                      letterSpacing: -0.5,
                      decoration: TextDecoration.none,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    _rankMeta(item),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Colors.white70,
                      fontSize: 11,
                      decoration: TextDecoration.none,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      const Icon(
                        Icons.star_rounded,
                        color: Color(0xFFFFD45C),
                        size: 15,
                      ),
                      const SizedBox(width: 3),
                      Text(
                        item.score.toStringAsFixed(1),
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 11,
                          fontWeight: FontWeight.w800,
                          decoration: TextDecoration.none,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Text(
                        '${item.metricLabel} ${formatCount(item.metricValue)}',
                        style: const TextStyle(
                          color: Colors.white70,
                          fontSize: 10.5,
                          decoration: TextDecoration.none,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            Positioned(
              right: 12,
              bottom: 10,
              child: Text(
                '01',
                style: TextStyle(
                  color: Colors.white.withValues(alpha: 0.22),
                  fontSize: 74,
                  height: 0.9,
                  fontWeight: FontWeight.w900,
                  letterSpacing: -7,
                  decoration: TextDecoration.none,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _RankRow extends StatelessWidget {
  const _RankRow({required this.item, required this.onTap});

  final HgRankItem item;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return TvFocusable(
      onTap: onTap,
      builder: (context, focused) => AnimatedContainer(
        duration: const Duration(milliseconds: 130),
        height: 102,
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          color: focused ? kTvSurfaceHigh : kTvSurface,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: focused ? kTvOrange : kTvLine,
            width: focused ? 2 : 1,
          ),
        ),
        child: Row(
          children: [
            SizedBox(
              width: 62,
              child: Center(
                child: Text(
                  item.rank.toString().padLeft(2, '0'),
                  style: TextStyle(
                    color: item.rank <= 3 ? kTvOrange : const Color(0xFFB0AFB1),
                    fontSize: 23,
                    fontWeight: FontWeight.w900,
                    letterSpacing: -1.1,
                    decoration: TextDecoration.none,
                  ),
                ),
              ),
            ),
            ClipRRect(
              borderRadius: BorderRadius.circular(13),
              child: SizedBox(
                width: 66,
                height: 84,
                child: HgCoverImage(url: item.cover, title: item.title),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.only(right: 14, top: 12, bottom: 11),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      item.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: focused ? Colors.white : kTvText,
                        fontSize: 14.5,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -0.2,
                        decoration: TextDecoration.none,
                      ),
                    ),
                    const SizedBox(height: 5),
                    Text(
                      _rankMeta(item),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Color(0xFF929297),
                        fontSize: 10.5,
                        decoration: TextDecoration.none,
                      ),
                    ),
                    const Spacer(),
                    Row(
                      children: [
                        const Icon(
                          Icons.star_rounded,
                          color: Color(0xFFD8A749),
                          size: 13,
                        ),
                        const SizedBox(width: 3),
                        Text(
                          item.score.toStringAsFixed(1),
                          style: const TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w800,
                            decoration: TextDecoration.none,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            '${item.metricLabel} ${formatCount(item.metricValue)}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: Color(0xFF85858A),
                              fontSize: 10,
                              decoration: TextDecoration.none,
                            ),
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

String _rankMeta(HgRankItem item) {
  final episode = item.episodeCount > 0
      ? (item.isFinished ? '全 ${item.episodeCount} 集' : '更新至 ${item.episodeCount} 集')
      : '';
  return [
    item.categoryName,
    if (item.tags.isNotEmpty) item.tags.first,
    episode,
  ].where((value) => value.isNotEmpty).join(' · ');
}
