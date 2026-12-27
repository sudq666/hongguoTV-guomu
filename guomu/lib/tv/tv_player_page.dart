import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../hg/api/hg_api.dart';
import '../hg/models/hg_models.dart';
import '../hg/services/hg_wake_lock_service.dart';
import '../hg/widgets/hg_video_controller.dart';
import 'tv_widgets.dart';

/// Remote-first full-screen player.
///
/// OK: play / pause       Left / Right: seek 10 seconds
/// Up: previous episode   Down: next episode       Back: leave the player
class TvPlayerPage extends StatefulWidget {
  const TvPlayerPage({
    super.key,
    required this.detail,
    required this.initialEpisode,
  });

  final HgVideoDetail detail;
  final HgEpisode initialEpisode;

  @override
  State<TvPlayerPage> createState() => _TvPlayerPageState();
}

class _TvPlayerPageState extends State<TvPlayerPage> {
  final FocusNode _keyFocus = FocusNode(debugLabel: 'tv-player-keys');
  HgVideoController? _controller;
  HgVideoController? _pendingController;
  late HgEpisode _episode;
  Object? _error;
  bool _loading = true;
  bool _controlsVisible = true;
  /// 电视上优先用窗口 surface 硬解，失败后自动切回纹理再试一次。
  bool _surfaceView = true;
  bool _rendererFallbackTried = false;
  String? _toast;
  Timer? _hideTimer;
  Timer? _toastTimer;
  int _generation = 0;

  List<HgEpisode> get _episodes => widget.detail.episodes.isNotEmpty
      ? widget.detail.episodes
      : <HgEpisode>[widget.initialEpisode];

  @override
  void initState() {
    super.initState();
    _episode = widget.initialEpisode;
    _openEpisode(_episode);
  }

  @override
  void dispose() {
    _generation++;
    _hideTimer?.cancel();
    _toastTimer?.cancel();
    _keyFocus.dispose();
    final active = _controller;
    final pending = _pendingController;
    _controller = null;
    _pendingController = null;
    active?.removeListener(_onControllerChanged);
    active?.dispose();
    pending?.dispose();
    unawaited(HgWakeLockService.release());
    super.dispose();
  }

  void _disposeActive() {
    final active = _controller;
    final pending = _pendingController;
    _controller = null;
    _pendingController = null;
    active?.removeListener(_onControllerChanged);
    active?.dispose();
    pending?.dispose();
    unawaited(HgWakeLockService.update(playing: false, applicationActive: true));
  }

  Future<void> _openEpisode(HgEpisode episode, {String? announce}) async {
    final generation = ++_generation;
    _hideTimer?.cancel();
    _toastTimer?.cancel();
    _disposeActive();
    if (mounted) {
      setState(() {
        _episode = episode;
        _loading = true;
        _error = null;
        _controlsVisible = true;
        _toast = null;
      });
    }
    try {
      final info = await context
          .read<HgApi>()
          .playback(widget.detail.id, episode.number);
      if (!mounted || generation != _generation) return;
      final headers = <String, String>{
        ...hgMediaHeaders(),
        if (info.cdnAuthKey.isNotEmpty) info.cdnAuthKey: info.cdnAuthValue,
      };
      final controller = HgVideoController(
        url: info.videoUrl,
        headers: headers,
        surfaceView: _surfaceView,
        onEnded: _onEnded,
      );
      _pendingController = controller;
      await controller.initialize();
      if (!mounted || generation != _generation) {
        controller.dispose();
        return;
      }
      _pendingController = null;
      controller.addListener(_onControllerChanged);
      setState(() {
        _controller = controller;
        _loading = false;
        _error = null;
        _controlsVisible = true;
        if (announce != null) _toast = announce;
      });
      await controller.play(userInitiated: true);
      if (!mounted || generation != _generation) return;
      _onControllerChanged();
      _scheduleHide();
      if (announce != null) _startToastTimer();
    } catch (error) {
      if (!mounted || generation != _generation) return;
      _pendingController = null;
      if (!_rendererFallbackTried) {
        // 盒子上的硬解对纹理输出支持不全，先换一种输出方式再试。
        _rendererFallbackTried = true;
        _surfaceView = !_surfaceView;
        unawaited(_openEpisode(episode, announce: '正在换一种解码方式重试…'));
        return;
      }
      setState(() {
        _error = error;
        _loading = false;
        _controlsVisible = true;
      });
    }
  }

  void _onControllerChanged() {
    if (!mounted || _loading) return;
    final controller = _controller;
    if (controller == null) return;
    if (controller.hasError) {
      _hideTimer?.cancel();
      if (!_rendererFallbackTried) {
        _rendererFallbackTried = true;
        _surfaceView = !_surfaceView;
        unawaited(_openEpisode(_episode, announce: '正在换一种解码方式重试…'));
        return;
      }
      if (_error == null) {
        setState(() {
          _error = Exception(
            controller.errorDescription?.trim().isNotEmpty == true
                ? controller.errorDescription
                : '视频解码或网络连接中断',
          );
          _controlsVisible = false;
        });
      }
      return;
    }
    unawaited(
      HgWakeLockService.update(
        playing: controller.isPlaying,
        applicationActive: true,
      ),
    );
    setState(() {});
  }

  void _onEnded() {
    if (!mounted) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _moveEpisode(1, automatic: true);
    });
  }

  void _scheduleHide() {
    _hideTimer?.cancel();
    if (!(_controller?.isPlaying ?? false)) return;
    _hideTimer = Timer(const Duration(seconds: 4), () {
      if (!mounted) return;
      if (_controller?.isPlaying ?? false) {
        setState(() => _controlsVisible = false);
      }
    });
  }

  void _startToastTimer() {
    _toastTimer?.cancel();
    _toastTimer = Timer(const Duration(milliseconds: 1600), () {
      if (mounted && _toast != null) setState(() => _toast = null);
    });
  }

  void _showToast(String text) {
    _toastTimer?.cancel();
    if (mounted) setState(() => _toast = text);
    _startToastTimer();
  }

  /// 用户按 OK 重试：换一种输出方式再来一遍，两条路都试过才算失败。
  void _retryPlayback() {
    if (_loading) return;
    _rendererFallbackTried = false;
    _surfaceView = !_surfaceView;
    unawaited(_openEpisode(_episode, announce: '重新加载…'));
  }

  void _reveal({String? toast}) {    if (!mounted) return;
    if (!_controlsVisible) setState(() => _controlsVisible = true);
    if (toast != null) _showToast(toast);
    _scheduleHide();
  }

  Future<void> _togglePlayback() async {
    if (_loading) return;
    if (_error != null) {
      _retryPlayback();
      return;
    }
    final controller = _controller;
    if (controller == null || !controller.isReady) return;
    if (controller.isPlaying) {
      await controller.pause();
      _hideTimer?.cancel();
      if (!mounted) return;
      setState(() => _controlsVisible = true);
      _showToast('已暂停 · 按 OK 继续');
    } else {
      final duration = controller.duration;
      if (duration > Duration.zero && controller.position >= duration) {
        await controller.seekTo(Duration.zero);
      }
      await controller.play(userInitiated: true);
      _reveal(toast: '继续播放');
    }
  }

  Future<void> _seekBy(Duration delta) async {
    if (_loading || _error != null) return;
    final controller = _controller;
    if (controller == null || !controller.isReady) return;
    final target = controller.position + delta;
    await controller.seekTo(target);
    if (!mounted) return;
    _reveal(toast: delta.isNegative ? '快退 10 秒' : '快进 10 秒');
  }

  Future<void> _moveEpisode(int direction, {bool automatic = false}) async {
    if (_loading || (_controller == null && !automatic && _error == null)) return;
    final episodes = _episodes;
    var index = episodes.indexWhere((item) => item.number == _episode.number);
    if (index < 0) index = 0;
    final next = index + direction;
    if (next < 0) {
      _reveal(toast: '已经是第一集');
      return;
    }
    if (next >= episodes.length) {
      _hideTimer?.cancel();
      if (mounted) {
        setState(() {
          _controlsVisible = true;
          _toast = automatic ? '已播放完最后一集' : '已经是最后一集';
        });
        _startToastTimer();
      }
      return;
    }
    final episode = episodes[next];
    await _openEpisode(
      episode,
      announce: automatic ? '自动播放 · ${_episodeTitle(episode)}' : '已切换到 ${_episodeTitle(episode)}',
    );
  }

  String _episodeTitle(HgEpisode episode) {
    final title = episode.title.trim();
    return title.isEmpty ? '第${episode.number}集' : title;
  }

  bool _isConfirmKey(LogicalKeyboardKey key) {
    return key == LogicalKeyboardKey.select ||
        key == LogicalKeyboardKey.enter ||
        key == LogicalKeyboardKey.numpadEnter ||
        key == LogicalKeyboardKey.space ||
        key == LogicalKeyboardKey.gameButtonA;
  }

  KeyEventResult _handleKeys(FocusNode node, KeyEvent event) {
    if (event is KeyUpEvent) return KeyEventResult.ignored;
    final key = event.logicalKey;
    final repeat = event is KeyRepeatEvent;

    if (_isConfirmKey(key) || key == LogicalKeyboardKey.mediaPlayPause) {
      if (repeat) return KeyEventResult.handled;
      if (_loading) return KeyEventResult.handled;
      _togglePlayback();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowLeft) {
      _seekBy(const Duration(seconds: -10));
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowRight) {
      _seekBy(const Duration(seconds: 10));
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowUp) {
      if (!repeat) _moveEpisode(-1);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowDown) {
      if (!repeat) _moveEpisode(1);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.mediaTrackPrevious) {
      if (!repeat) _moveEpisode(-1);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.mediaTrackNext) {
      if (!repeat) _moveEpisode(1);
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      resizeToAvoidBottomInset: false,
      body: Focus(
        focusNode: _keyFocus,
        autofocus: true,
        onKeyEvent: _handleKeys,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () {
            if (_error != null) {
              _retryPlayback();
            } else if (!_loading) {
              _reveal();
            }
          },
          child: Stack(
            fit: StackFit.expand,
            children: [
              const ColoredBox(color: Colors.black),
              _buildStage(),
              if (!_loading && _error == null) _buildControls(),
              if (_toast != null && _error == null) _buildToast(_toast!),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildStage() {
    if (_loading) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const TvBrand(),
            const SizedBox(height: 26),
            const SizedBox(
              width: 30,
              height: 30,
              child: CircularProgressIndicator(
                strokeWidth: 3,
                color: kTvOrange,
                backgroundColor: kTvLine,
              ),
            ),
            const SizedBox(height: 15),
            Text(
              '正在加载 ${_episodeTitle(_episode)}…',
              style: const TextStyle(
                color: Color(0xFFE7E3DE),
                fontSize: 15,
                fontWeight: FontWeight.w700,
                decoration: TextDecoration.none,
              ),
            ),
            const SizedBox(height: 7),
            Text(
              '《${widget.detail.title}》',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: kTvMuted,
                fontSize: 12.5,
                decoration: TextDecoration.none,
              ),
            ),
          ],
        ),
      );
    }
    final error = _error;
    if (error != null) {
      return Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 64,
                height: 64,
                decoration: BoxDecoration(
                  color: kTvOrange.withValues(alpha: 0.13),
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: kTvOrange.withValues(alpha: 0.38),
                    width: 1.5,
                  ),
                ),
                child: const Icon(
                  Icons.video_file_outlined,
                  color: kTvOrangeSoft,
                  size: 32,
                ),
              ),
              const SizedBox(height: 17),
              const Text(
                '本集暂时播放不了',
                style: TextStyle(
                  color: kTvText,
                  fontSize: 24,
                  fontWeight: FontWeight.w900,
                  decoration: TextDecoration.none,
                ),
              ),
              const SizedBox(height: 9),
              Text(
                '${_episodeTitle(_episode)} · ${tvErrorText(error)}',
                textAlign: TextAlign.center,
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: kTvMuted,
                  fontSize: 13.5,
                  height: 1.55,
                  decoration: TextDecoration.none,
                ),
              ),
              const SizedBox(height: 22),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 17,
                  vertical: 10,
                ),
                decoration: BoxDecoration(
                  color: kTvOrange.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(11),
                  border: Border.all(
                    color: kTvOrange.withValues(alpha: 0.62),
                  ),
                ),
                child: const Text(
                  '按 OK 键重试  ·  按返回键退出',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 14,
                    fontWeight: FontWeight.w800,
                    decoration: TextDecoration.none,
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }
    final controller = _controller;
    if (controller == null) return const SizedBox.shrink();
    return Center(child: controller.buildView());
  }

  Widget _buildControls() {
    final controller = _controller;
    if (controller == null) return const SizedBox.shrink();
    final playing = controller.isPlaying;
    final duration = controller.duration;
    final position = controller.position;
    final progress = controller.progress.clamp(0.0, 1.0);
    return IgnorePointer(
      child: AnimatedOpacity(
        opacity: _controlsVisible ? 1 : 0,
        duration: const Duration(milliseconds: 190),
        curve: Curves.easeOut,
        child: Stack(
          fit: StackFit.expand,
          children: [
            Positioned(
              left: 0,
              right: 0,
              top: 0,
              height: 112,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      Colors.black.withValues(alpha: 0.82),
                      Colors.transparent,
                    ],
                  ),
                ),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(30, 20, 30, 0),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        margin: const EdgeInsets.only(top: 2),
                        width: 30,
                        height: 30,
                        decoration: BoxDecoration(
                          color: kTvOrange,
                          borderRadius: BorderRadius.circular(9),
                        ),
                        child: const Icon(
                          Icons.play_arrow_rounded,
                          color: Colors.white,
                          size: 23,
                        ),
                      ),
                      const SizedBox(width: 11),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              widget.detail.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 21,
                                fontWeight: FontWeight.w900,
                                height: 1.2,
                                shadows: [
                                  Shadow(color: Colors.black, blurRadius: 10),
                                ],
                                decoration: TextDecoration.none,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              '果幕 · ${_episodeTitle(_episode)}',
                              style: const TextStyle(
                                color: Color(0xFFD8D8DF),
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                                height: 1.25,
                                decoration: TextDecoration.none,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Container(
                        margin: const EdgeInsets.only(left: 12),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 6,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.11),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(
                            color: Colors.white.withValues(alpha: 0.19),
                          ),
                        ),
                        child: const Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.cast_connected_rounded,
                              color: Colors.white,
                              size: 15,
                            ),
                            SizedBox(width: 5),
                            Text(
                              'TV 遥控播放',
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: 11.5,
                                fontWeight: FontWeight.w700,
                                height: 1.2,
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
            ),
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              height: 156,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.bottomCenter,
                    end: Alignment.topCenter,
                    colors: [
                      Colors.black.withValues(alpha: 0.94),
                      Colors.black.withValues(alpha: 0.62),
                      Colors.transparent,
                    ],
                    stops: const [0, 0.6, 1],
                  ),
                ),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(30, 0, 30, 17),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      Row(
                        children: [
                          Text(
                            _formatDuration(position),
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                              fontFeatures: [FontFeature.tabularFigures()],
                              decoration: TextDecoration.none,
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(5),
                              child: SizedBox(
                                height: 5,
                                child: Stack(
                                  fit: StackFit.expand,
                                  children: [
                                    const ColoredBox(
                                      color: Color(0xFF464853),
                                    ),
                                    FractionallySizedBox(
                                      alignment: Alignment.centerLeft,
                                      widthFactor: progress,
                                      child: const ColoredBox(color: kTvOrange),
                                    ),
                                    Align(
                                      alignment: Alignment(
                                        progress * 2 - 1,
                                        0,
                                      ),
                                      child: Container(
                                        width: 11,
                                        height: 11,
                                        decoration: const BoxDecoration(
                                          color: Colors.white,
                                          shape: BoxShape.circle,
                                          boxShadow: [
                                            BoxShadow(
                                              color: kTvOrange,
                                              blurRadius: 6,
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Text(
                            _formatDuration(duration),
                            style: const TextStyle(
                              color: Color(0xFFE2E2E8),
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                              fontFeatures: [FontFeature.tabularFigures()],
                              decoration: TextDecoration.none,
                            ),
                          ),
                          if (controller.isBuffering) ...[
                            const SizedBox(width: 12),
                            const SizedBox(
                              width: 13,
                              height: 13,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: kTvOrangeSoft,
                              ),
                            ),
                          ],
                        ],
                      ),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          _KeyHint(
                            icon: playing
                                ? Icons.pause_rounded
                                : Icons.play_arrow_rounded,
                            label: playing ? 'OK 暂停' : 'OK 播放',
                          ),
                          const SizedBox(width: 9),
                          const _KeyHint(
                            icon: Icons.fast_rewind_rounded,
                            label: '◀ 快退 10 秒',
                          ),
                          const SizedBox(width: 9),
                          const _KeyHint(
                            icon: Icons.fast_forward_rounded,
                            label: '▶ 快进 10 秒',
                          ),
                          const SizedBox(width: 9),
                          const _KeyHint(
                            icon: Icons.skip_previous_rounded,
                            label: '▲ 上一集',
                          ),
                          const SizedBox(width: 9),
                          const _KeyHint(
                            icon: Icons.skip_next_rounded,
                            label: '▼ 下一集',
                          ),
                          const Spacer(),
                          _KeyHint(
                            icon: Icons.keyboard_return_rounded,
                            label: '返回键退出',
                            dim: true,
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
            Center(
              child: AnimatedOpacity(
                opacity: _controlsVisible ? 1 : 0,
                duration: const Duration(milliseconds: 150),
                child: Container(
                  width: 64,
                  height: 64,
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.46),
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: Colors.white.withValues(alpha: 0.36),
                      width: 1.5,
                    ),
                  ),
                  child: Icon(
                    playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
                    color: Colors.white,
                    size: 39,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildToast(String text) {
    return Align(
      alignment: const Alignment(0, 0.56),
      child: IgnorePointer(
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
          decoration: BoxDecoration(
            color: const Color(0xFF17181F).withValues(alpha: 0.94),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: kTvOrange.withValues(alpha: 0.58)),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.5),
                blurRadius: 18,
                offset: const Offset(0, 6),
              ),
            ],
          ),
          child: Text(
            text,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 15,
              fontWeight: FontWeight.w800,
              letterSpacing: 0.3,
              decoration: TextDecoration.none,
            ),
          ),
        ),
      ),
    );
  }

  static String _formatDuration(Duration value) {
    final total = value.inSeconds < 0 ? 0 : value.inSeconds;
    final hours = total ~/ 3600;
    final minutes = (total % 3600) ~/ 60;
    final seconds = total % 60;
    final mm = minutes.toString().padLeft(2, '0');
    final ss = seconds.toString().padLeft(2, '0');
    return hours > 0 ? '$hours:$mm:$ss' : '$mm:$ss';
  }
}

class _KeyHint extends StatelessWidget {
  const _KeyHint({
    required this.icon,
    required this.label,
    this.dim = false,
  });

  final IconData icon;
  final String label;
  final bool dim;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: dim ? 0.065 : 0.105),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color: Colors.white.withValues(alpha: dim ? 0.11 : 0.17),
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            icon,
            color: dim ? const Color(0xFFB7B8C3) : kTvOrangeSoft,
            size: 16,
          ),
          const SizedBox(width: 5),
          Text(
            label,
            style: TextStyle(
              color: dim ? const Color(0xFFBFC0CA) : Colors.white,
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
