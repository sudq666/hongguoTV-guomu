import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../hg/api/hg_api.dart';
import '../hg/models/hg_models.dart';
import '../hg/widgets/secure_cover.dart';
import 'tv_player_page.dart';
import 'tv_widgets.dart';

class TvDetailPage extends StatefulWidget {
  const TvDetailPage({super.key, required this.videoId, this.initialTitle});

  final int videoId;
  final String? initialTitle;

  @override
  State<TvDetailPage> createState() => _TvDetailPageState();
}

class _TvDetailPageState extends State<TvDetailPage> {
  HgVideoDetail? _detail;
  Object? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _error = null;
      _detail = null;
    });
    try {
      final detail = await context.read<HgApi>().video(widget.videoId);
      if (!mounted) return;
      setState(() => _detail = detail);
    } catch (error) {
      if (!mounted) return;
      setState(() => _error = error);
    }
  }

  void _play(HgVideoDetail detail, HgEpisode episode) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => TvPlayerPage(detail: detail, initialEpisode: episode),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: kTvBg,
      body: Container(
        decoration: const BoxDecoration(
          gradient: RadialGradient(
            center: Alignment(0.75, -0.85),
            radius: 1.15,
            colors: [Color(0xFF2A1714), Color(0xFF101116), kTvBg],
            stops: [0, 0.45, 1],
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
                  Container(width: 1, height: 18, color: kTvLine),
                  const SizedBox(width: 14),
                  const Text(
                    '剧集详情',
                    style: TextStyle(
                      color: Color(0xFFD9D9E1),
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.4,
                      decoration: TextDecoration.none,
                    ),
                  ),
                  const Spacer(),
                  const Icon(
                    Icons.keyboard_return_rounded,
                    color: kTvMuted,
                    size: 17,
                  ),
                  const SizedBox(width: 6),
                  const Text(
                    '按返回键回到果幕',
                    style: TextStyle(
                      color: kTvMuted,
                      fontSize: 12,
                      fontWeight: FontWeight.w500,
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
    final error = _error;
    if (error != null) {
      return TvError(message: tvErrorText(error), onRetry: _load);
    }
    final detail = _detail;
    if (detail == null) {
      return TvLoading(
        message: widget.initialTitle == null
            ? '正在获取剧集信息…'
            : '正在获取《${widget.initialTitle}》…',
      );
    }
    final episodes = detail.episodes.isNotEmpty
        ? detail.episodes
        : <HgEpisode>[const HgEpisode(number: 1, title: '第1集')];
    final first = episodes.first;
    final author = detail.author?.name ?? '';
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(36, 18, 36, 18),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 190,
            height: 270,
            clipBehavior: Clip.antiAlias,
            decoration: BoxDecoration(
              color: kTvSurface,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: kTvOrange.withValues(alpha: 0.52),
                width: 1.5,
              ),
              boxShadow: [
                BoxShadow(
                  color: kTvOrange.withValues(alpha: 0.17),
                  blurRadius: 30,
                  offset: const Offset(0, 10),
                ),
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.55),
                  blurRadius: 24,
                  offset: const Offset(0, 12),
                ),
              ],
            ),
            child: Stack(
              fit: StackFit.expand,
              children: [
                HgCoverImage(url: detail.cover, title: detail.title),
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  child: Container(
                    padding: const EdgeInsets.fromLTRB(11, 28, 11, 10),
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          Colors.transparent,
                          Colors.black.withValues(alpha: 0.86),
                        ],
                      ),
                    ),
                    child: Row(
                      children: [
                        const Icon(
                          Icons.movie_filter_rounded,
                          color: kTvOrangeSoft,
                          size: 15,
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            detail.episodeLabel,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              decoration: TextDecoration.none,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 25),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  detail.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: kTvText,
                    fontSize: 28,
                    fontWeight: FontWeight.w900,
                    height: 1.17,
                    letterSpacing: 0.3,
                    decoration: TextDecoration.none,
                  ),
                ),
                const SizedBox(height: 7),
                Wrap(
                  spacing: 8,
                  runSpacing: 5,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    if (detail.score > 0)
                      _MetaPill(
                        icon: Icons.star_rounded,
                        iconColor: const Color(0xFFFFD166),
                        label: detail.score.toStringAsFixed(1),
                        accent: true,
                      ),
                    _MetaPill(
                      icon: Icons.play_circle_outline_rounded,
                      label: detail.episodeLabel,
                    ),
                    if (detail.isOriginal)
                      const _MetaPill(
                        icon: Icons.verified_rounded,
                        label: '果幕原创',
                        accent: true,
                      ),
                    if (author.isNotEmpty)
                      _MetaPill(
                        icon: Icons.person_outline_rounded,
                        label: author,
                      ),
                    if (detail.hot > 0)
                      _MetaPill(
                        icon: Icons.local_fire_department_rounded,
                        label: _compactCount(detail.hot),
                      ),
                  ],
                ),
                if (detail.tags.isNotEmpty) ...[
                  const SizedBox(height: 7),
                  Wrap(
                    spacing: 6,
                    runSpacing: 5,
                    children: [
                      for (final tag in detail.tags.take(6))
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.065),
                            borderRadius: BorderRadius.circular(6),
                            border: Border.all(color: kTvLine),
                          ),
                          child: Text(
                            tag,
                            style: const TextStyle(
                              color: Color(0xFFC9CAD3),
                              fontSize: 11.5,
                              fontWeight: FontWeight.w600,
                              height: 1.2,
                              decoration: TextDecoration.none,
                            ),
                          ),
                        ),
                    ],
                  ),
                ],
                const SizedBox(height: 10),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 640),
                  child: Text(
                    detail.description.trim().isEmpty
                        ? '暂无剧情简介'
                        : detail.description.trim(),
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Color(0xFFB9BAC5),
                      fontSize: 13.5,
                      fontWeight: FontWeight.w500,
                      height: 1.55,
                      decoration: TextDecoration.none,
                    ),
                  ),
                ),
                const SizedBox(height: 13),
                Row(
                  children: [
                    TvActionButton(
                      label: '播放第 ${first.number} 集',
                      icon: Icons.play_arrow_rounded,
                      autofocus: true,
                      onTap: () => _play(detail, first),
                    ),
                    const SizedBox(width: 10),
                    if (episodes.length > 1)
                      TvActionButton(
                        label: '最新一集',
                        icon: Icons.skip_next_rounded,
                        primary: false,
                        onTap: () => _play(detail, episodes.last),
                      ),
                    const SizedBox(width: 13),
                    Flexible(
                      child: Text(
                        detail.isFinished ? '已完结 · 共 ${episodes.length} 集' : '连载中 · 已更新 ${episodes.length} 集',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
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
                const SizedBox(height: 14),
                Row(
                  children: [
                    const Icon(
                      Icons.video_library_outlined,
                      color: kTvOrangeSoft,
                      size: 16,
                    ),
                    const SizedBox(width: 6),
                    const Text(
                      '选集',
                      style: TextStyle(
                        color: kTvText,
                        fontSize: 14.5,
                        fontWeight: FontWeight.w800,
                        height: 1.25,
                        decoration: TextDecoration.none,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      '方向键左右浏览 · OK 键播放',
                      style: TextStyle(
                        color: kTvMuted.withValues(alpha: 0.9),
                        fontSize: 11.5,
                        fontWeight: FontWeight.w500,
                        height: 1.25,
                        decoration: TextDecoration.none,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                SizedBox(
                  height: 39,
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        for (final episode in episodes) ...[
                          TvChip(
                            label: episode.title.trim().isEmpty
                                ? '第${episode.number}集'
                                : episode.title.trim(),
                            onTap: () => _play(detail, episode),
                          ),
                          const SizedBox(width: 8),
                        ],
                      ],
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

  static String _compactCount(int value) {
    if (value >= 100000000) {
      return '${(value / 100000000).toStringAsFixed(1)}亿热度';
    }
    if (value >= 10000) {
      return '${(value / 10000).toStringAsFixed(1)}万热度';
    }
    return '$value 热度';
  }
}

class _MetaPill extends StatelessWidget {
  const _MetaPill({
    required this.icon,
    required this.label,
    this.iconColor,
    this.accent = false,
  });

  final IconData icon;
  final String label;
  final Color? iconColor;
  final bool accent;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: accent
            ? kTvOrange.withValues(alpha: 0.14)
            : Colors.white.withValues(alpha: 0.06),
        borderRadius: BorderRadius.circular(7),
        border: Border.all(
          color: accent
              ? kTvOrange.withValues(alpha: 0.38)
              : Colors.white.withValues(alpha: 0.08),
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, color: iconColor ?? kTvOrangeSoft, size: 14),
          const SizedBox(width: 4),
          Text(
            label,
            style: const TextStyle(
              color: Color(0xFFF0EDE8),
              fontSize: 12,
              fontWeight: FontWeight.w700,
              height: 1.2,
              decoration: TextDecoration.none,
            ),
          ),
        ],
      ),
    );
  }
}
