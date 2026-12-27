import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'hg/app.dart';
import 'hg/services/hg_background_worker.dart';
import 'hg/services/hg_notification_service.dart';
import 'hg/theme/hg_theme.dart';

/// Host capability probe.
///
/// A TV box reports either the television UI mode or the leanback feature, and
/// the host answers on this channel. Everything else keeps the original touch
/// layout, so the same package still runs on a phone.
const MethodChannel _hostChannel = MethodChannel('com.guomu.huangguo/tv');

/// Test-only override, reachable through `--dart-define=GUOMU_FORCE_TV=true`.
const bool _forceTv = bool.fromEnvironment('GUOMU_FORCE_TV');

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  _installErrorHandlers();
  // Nothing may be awaited before the first frame: a slow or missing platform
  // reply must never leave the user staring at a blank screen.
  runApp(const _GuomuBootstrapApp());
}

Future<bool> _detectTvMode() async {
  if (kIsWeb) return false;
  if (_forceTv) return true;
  try {
    return await _hostChannel
        .invokeMethod<bool>('isTv')
        .timeout(const Duration(seconds: 3)) ??
        false;
  } catch (error) {
    debugPrint('Guomu TV detection skipped: $error');
    return false;
  }
}

void _installErrorHandlers() {
  FlutterError.onError = (details) {
    FlutterError.presentError(details);
    _recordCrash('flutter', '${details.exceptionAsString()}\n${details.stack}');
  };
  PlatformDispatcher.instance.onError = (error, stack) {
    _recordCrash('platform', '$error\n$stack');
    return true;
  };
  // A broken widget must stay readable on a TV instead of turning grey.
  ErrorWidget.builder = (details) => _GuomuErrorCard(
    message: details.exceptionAsString(),
  );
}

void _recordCrash(String kind, String text) {
  debugPrint('Guomu crash [$kind]: $text');
  unawaited(() async {
    try {
      final directory = await getApplicationSupportDirectory();
      final file = File('${directory.path}/guomu-crash.log');
      await file.writeAsString(
        '${DateTime.now().toIso8601String()} [$kind]\n$text\n\n',
        mode: FileMode.append,
        flush: true,
      );
    } catch (error) {
      debugPrint('Guomu crash log unavailable: $error');
    }
  }());
}

class _GuomuErrorCard extends StatelessWidget {
  const _GuomuErrorCard({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.ltr,
      child: Container(
        color: const Color(0xFF0C0D10),
        alignment: Alignment.center,
        padding: const EdgeInsets.all(24),
        child: Text(
          '果幕遇到问题：\n$message',
          textAlign: TextAlign.center,
          style: const TextStyle(
            color: Color(0xFFFFB199),
            fontSize: 16,
            height: 1.5,
          ),
        ),
      ),
    );
  }
}

class _GuomuBootstrapApp extends StatefulWidget {
  const _GuomuBootstrapApp();

  @override
  State<_GuomuBootstrapApp> createState() => _GuomuBootstrapAppState();
}

class _GuomuBootstrapAppState extends State<_GuomuBootstrapApp> {
  SharedPreferences? _preferences;
  bool? _tvMode;
  Object? _startupError;

  @override
  void initState() {
    super.initState();
    unawaited(_bootstrap());
  }

  Future<void> _bootstrap() async {
    if (_startupError != null && mounted) {
      setState(() => _startupError = null);
    }

    final tvMode = await _detectTvMode();
    if (!mounted) return;
    if (_tvMode != tvMode) setState(() => _tvMode = tvMode);
    await _configureSystemChrome(tvMode);

    try {
      final preferences = await SharedPreferences.getInstance().timeout(
        const Duration(seconds: 8),
      );
      if (!mounted) return;
      setState(() => _preferences = preferences);

      // Let the launch screen paint before optional plugins run.
      await WidgetsBinding.instance.endOfFrame;
      if (mounted) unawaited(_initializeDeferredServices(tvMode));
    } catch (error, stackTrace) {
      _recordCrash('startup', '$error\n$stackTrace');
      if (mounted) setState(() => _startupError = error);
    }
  }

  Future<void> _configureSystemChrome(bool tvMode) async {
    if (kIsWeb) return;
    try {
      if (tvMode) {
        // Living-room presentation: fixed landscape, no system bars. The host
        // window owns FLAG_KEEP_SCREEN_ON while this activity is in front.
        await SystemChrome.setPreferredOrientations([
          DeviceOrientation.landscapeLeft,
          DeviceOrientation.landscapeRight,
        ]).timeout(const Duration(seconds: 3));
        await SystemChrome.setEnabledSystemUIMode(
          SystemUiMode.immersiveSticky,
        ).timeout(const Duration(seconds: 3));
        SystemChrome.setSystemUIOverlayStyle(
          const SystemUiOverlayStyle(
            statusBarColor: Colors.transparent,
            statusBarIconBrightness: Brightness.light,
            systemNavigationBarColor: Colors.transparent,
            systemNavigationBarDividerColor: Colors.transparent,
          ),
        );
        return;
      }
      await SystemChrome.setPreferredOrientations([
        DeviceOrientation.portraitUp,
      ]).timeout(const Duration(seconds: 3));
      await SystemChrome.setEnabledSystemUIMode(
        SystemUiMode.edgeToEdge,
      ).timeout(const Duration(seconds: 3));
      SystemChrome.setSystemUIOverlayStyle(
        const SystemUiOverlayStyle(
          statusBarColor: Colors.transparent,
          statusBarIconBrightness: Brightness.light,
          systemNavigationBarColor: Colors.transparent,
          systemNavigationBarDividerColor: Colors.transparent,
        ),
      );
    } catch (error) {
      // Window styling must never prevent the app from reaching its first frame.
      debugPrint('Guomu system chrome initialization skipped: $error');
    }
  }

  Future<void> _initializeDeferredServices(bool tvMode) async {
    if (kIsWeb) return;
    try {
      await HgNotificationService.initialize().timeout(
        const Duration(seconds: 8),
      );
      // A TV box has no notification surface to grant; skip the prompt there.
      if (!tvMode) {
        await HgNotificationService.requestPermissions().timeout(
          const Duration(seconds: 20),
        );
      }
    } catch (error) {
      debugPrint('Guomu notification initialization skipped: $error');
    }
    try {
      await HgBackgroundWorker.initialize().timeout(
        const Duration(seconds: 10),
      );
      await HgBackgroundWorker.syncSchedule().timeout(
        const Duration(seconds: 10),
      );
    } catch (error) {
      debugPrint('Guomu background worker initialization skipped: $error');
    }
  }

  @override
  Widget build(BuildContext context) {
    final preferences = _preferences;
    final tvMode = _tvMode;
    if (preferences != null && tvMode != null) {
      return GuomuApp(preferences: preferences, tvMode: tvMode);
    }
    return _GuomuLaunchApp(
      failed: _startupError != null,
      onRetry: () => unawaited(_bootstrap()),
    );
  }
}

class _GuomuLaunchApp extends StatelessWidget {
  const _GuomuLaunchApp({required this.failed, required this.onRetry});

  final bool failed;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: '果幕',
      debugShowCheckedModeBanner: false,
      theme: buildHgTheme(Brightness.light),
      darkTheme: buildHgTheme(Brightness.dark),
      themeMode: ThemeMode.dark,
      home: Scaffold(
        backgroundColor: const Color(0xFF0C0D10),
        body: SafeArea(
          child: Center(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 32),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 104,
                    height: 104,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(30),
                      gradient: const LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: [Color(0xFFFF9A62), Color(0xFFE94424)],
                      ),
                      boxShadow: const [
                        BoxShadow(
                          color: Color(0x44FF6B3D),
                          blurRadius: 36,
                          offset: Offset(0, 16),
                        ),
                      ],
                    ),
                    child: const Icon(
                      Icons.play_arrow_rounded,
                      color: Color(0xFFFFF8F2),
                      size: 58,
                    ),
                  ),
                  const SizedBox(height: 24),
                  const Text(
                    '果幕',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 28,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 1,
                    ),
                  ),
                  const SizedBox(height: 6),
                  const Text(
                    'DRAMORA',
                    style: TextStyle(
                      color: Color(0x99FFFFFF),
                      fontSize: 10,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 3.2,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    failed ? '本地数据初始化失败' : '正在准备你的剧场',
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      color: Color(0x99FFFFFF),
                      fontSize: 14,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  const SizedBox(height: 28),
                  if (failed)
                    FilledButton(
                      onPressed: onRetry,
                      style: FilledButton.styleFrom(
                        backgroundColor: const Color(0xFFFF6B3D),
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 28,
                          vertical: 14,
                        ),
                      ),
                      child: const Text('重新加载'),
                    )
                  else
                    const SizedBox(
                      width: 22,
                      height: 22,
                      child: CircularProgressIndicator(
                        color: Color(0xFFFF6B3D),
                        strokeWidth: 2.4,
                      ),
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
