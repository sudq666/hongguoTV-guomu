const bool kHgWebPreviewOnly = bool.fromEnvironment(
  'HG_WEB_PREVIEW_ONLY',
  defaultValue: false,
);

const String kHgLatestReleaseUrl =
    'https://github.com/DearLicy/dramora/releases/latest';

/// 运行期是否处于 TV 模式。由 [GuomuApp] 在启动时写入；TV 版宿主会把它
/// 置为 true，电视端的焦点、滚动、视频渲染等行为据此调整。
bool kIsTv = false;
