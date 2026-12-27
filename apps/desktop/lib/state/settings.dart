import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:moe_core/moe_core.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// App data folder (settings, journal). `%APPDATA%\com.moemods\moe_desktop`.
final appDataDirProvider = FutureProvider<Directory>((ref) async {
  final dir = await getApplicationSupportDirectory();
  await dir.create(recursive: true);
  return dir;
});

/// What the PC does when the phone sends a mod from a mod source.
enum PhoneInstallMode {
  /// Install at once with safe choices (risky files left out, same-page
  /// mod replaced).
  auto,

  /// Install at once unless something needs a look (risky files, unusual
  /// `run` lines, a name clash, a guessed version, another game); then wait.
  autoIfClean,

  /// Always wait for the install dialog at the PC.
  waitForPc,
}

final class AppSettings {
  const AppSettings({
    this.modsRoots = const {},
    this.elevatedKeys = false,
    this.autoReload = true,
    this.reloadDelayMs = defaultReloadDelayMs,
    this.alwaysShowMature = false,
    this.autoDisableConflicts = true,
    this.phoneInstalls = PhoneInstallMode.auto,
    this.minimizeToTray = true,
    this.previewsOnInstall = true,
    this.startServerWithApp = true,
    this.webRemote = false,
    this.webHttps = false,
    this.webPort = defaultWebPort,
    this.theme = const ThemeChoice(),
    this.lastGame,
  });

  static const defaultWebPort = 47322;

  static const defaultReloadDelayMs = 600;

  /// Mods folder per game id.
  final Map<String, String> modsRoots;

  /// Press keys in games that run as administrator, through the elevated
  /// helper (one UAC prompt when the app starts).
  final bool elevatedKeys;

  /// Press the reload key after the phone changes mods. Off: the toast
  /// only says which key to press. The phone's Reload button works either
  /// way.
  final bool autoReload;

  /// Quiet time after the last phone change before the reload key (and
  /// the notice): changes within it make one reload.
  final int reloadDelayMs;

  /// Browse starts with mods their source marks as mature shown. Off: it
  /// starts with them hidden; its Mature switch lasts until it closes.
  final bool alwaysShowMature;

  /// Turning a mod on turns off the mods it conflicts with (a pair the
  /// user allowed stays on).
  final bool autoDisableConflicts;

  final PhoneInstallMode phoneInstalls;

  /// Minimizing hides the window in the tray, not the taskbar.
  final bool minimizeToTray;

  /// Build a mod's pictures right after it is installed or updated (from
  /// the PC or the phone). Other builds stay on request.
  final bool previewsOnInstall;

  /// Start the phone server with the app. Off: it starts only from the
  /// Phone page ("Start").
  final bool startServerWithApp;

  /// Browsers on the network may open the web remote.
  final bool webRemote;

  /// Serve the web remote over HTTPS, with its own certificate. Off: plain
  /// HTTP. Both on [webPort].
  final bool webHttps;

  /// The web remote's port, for HTTP and HTTPS.
  final int webPort;

  /// The app's colors. Phones follow them unless told not to.
  final ThemeChoice theme;

  /// Id of the game last on screen, shown at the next start.
  final String? lastGame;

  AppSettings _copy({
    Map<String, String>? modsRoots,
    bool? elevatedKeys,
    bool? autoReload,
    int? reloadDelayMs,
    bool? alwaysShowMature,
    bool? autoDisableConflicts,
    PhoneInstallMode? phoneInstalls,
    bool? minimizeToTray,
    bool? previewsOnInstall,
    bool? startServerWithApp,
    bool? webRemote,
    bool? webHttps,
    int? webPort,
    ThemeChoice? theme,
    String? lastGame,
  }) => AppSettings(
    modsRoots: modsRoots ?? this.modsRoots,
    elevatedKeys: elevatedKeys ?? this.elevatedKeys,
    autoReload: autoReload ?? this.autoReload,
    reloadDelayMs: reloadDelayMs ?? this.reloadDelayMs,
    alwaysShowMature: alwaysShowMature ?? this.alwaysShowMature,
    autoDisableConflicts: autoDisableConflicts ?? this.autoDisableConflicts,
    phoneInstalls: phoneInstalls ?? this.phoneInstalls,
    minimizeToTray: minimizeToTray ?? this.minimizeToTray,
    previewsOnInstall: previewsOnInstall ?? this.previewsOnInstall,
    startServerWithApp: startServerWithApp ?? this.startServerWithApp,
    webRemote: webRemote ?? this.webRemote,
    webHttps: webHttps ?? this.webHttps,
    webPort: webPort ?? this.webPort,
    theme: theme ?? this.theme,
    lastGame: lastGame ?? this.lastGame,
  );

  AppSettings withModsRoot(String gameId, String? path) => _copy(
    modsRoots: {...modsRoots}
      ..remove(gameId)
      ..addAll({gameId: ?path}),
  );

  AppSettings withLastGame(String gameId) => _copy(lastGame: gameId);

  AppSettings withTheme(ThemeChoice choice) => _copy(theme: choice);

  AppSettings withAlwaysShowMature(bool on) => _copy(alwaysShowMature: on);

  AppSettings withAutoDisableConflicts(bool on) =>
      _copy(autoDisableConflicts: on);

  AppSettings withMinimizeToTray(bool on) => _copy(minimizeToTray: on);

  AppSettings withPreviewsOnInstall(bool on) => _copy(previewsOnInstall: on);

  AppSettings withStartServerWithApp(bool on) => _copy(startServerWithApp: on);

  AppSettings withWebRemote(bool on) => _copy(webRemote: on);

  AppSettings withWebHttps(bool on) => _copy(webHttps: on);

  AppSettings withWebPort(int port) => _copy(webPort: port.clamp(1024, 65535));

  AppSettings withPhoneInstalls(PhoneInstallMode m) => _copy(phoneInstalls: m);

  AppSettings withElevatedKeys(bool on) => _copy(elevatedKeys: on);

  AppSettings withAutoReload(bool on) => _copy(autoReload: on);

  AppSettings withReloadDelay(int ms) =>
      _copy(reloadDelayMs: ms.clamp(100, 10000));

  Map<String, Object?> toJson() => {
    'v': 1,
    'modsRoots': modsRoots,
    'elevatedKeys': elevatedKeys,
    'autoReload': autoReload,
    'reloadDelayMs': reloadDelayMs,
    'alwaysShowMature': alwaysShowMature,
    'autoDisableConflicts': autoDisableConflicts,
    'phoneInstalls': phoneInstalls.name,
    'minimizeToTray': minimizeToTray,
    'previewsOnInstall': previewsOnInstall,
    'startServerWithApp': startServerWithApp,
    'webRemote': webRemote,
    'webHttps': webHttps,
    'webPort': webPort,
    'theme': theme.toJson(),
    'lastGame': ?lastGame,
  };

  factory AppSettings.fromJson(Map<String, Object?> json) => AppSettings(
    elevatedKeys: (json['elevatedKeys'] as bool?) ?? false,
    autoReload: (json['autoReload'] as bool?) ?? true,
    alwaysShowMature: (json['alwaysShowMature'] as bool?) ?? false,
    autoDisableConflicts: (json['autoDisableConflicts'] as bool?) ?? true,
    minimizeToTray: (json['minimizeToTray'] as bool?) ?? true,
    previewsOnInstall: (json['previewsOnInstall'] as bool?) ?? true,
    startServerWithApp: (json['startServerWithApp'] as bool?) ?? true,
    webRemote: (json['webRemote'] as bool?) ?? false,
    webHttps: (json['webHttps'] as bool?) ?? false,
    webPort: ((json['webPort'] as int?) ?? defaultWebPort).clamp(1024, 65535),
    theme: ThemeChoice.fromJson(json['theme']),
    lastGame: json['lastGame'] as String?,
    phoneInstalls:
        PhoneInstallMode.values.asNameMap()[json['phoneInstalls']] ??
        PhoneInstallMode.auto,
    reloadDelayMs: ((json['reloadDelayMs'] as int?) ?? defaultReloadDelayMs)
        .clamp(100, 10000),
    modsRoots: {
      for (final MapEntry(:key, :value)
          in ((json['modsRoots'] as Map<String, Object?>?) ?? const {}).entries)
        if (value is String) key: value,
    },
  );
}

final settingsProvider = AsyncNotifierProvider<SettingsController, AppSettings>(
  SettingsController.new,
);

class SettingsController extends AsyncNotifier<AppSettings> {
  Future<File> _file() async => File(
    p.join((await ref.read(appDataDirProvider.future)).path, 'settings.json'),
  );

  @override
  Future<AppSettings> build() async {
    final file = await _file();
    if (!await file.exists()) return const AppSettings();
    try {
      return AppSettings.fromJson(
        jsonDecode(await file.readAsString()) as Map<String, Object?>,
      );
    } on FormatException {
      return const AppSettings();
    }
  }

  Future<void> setModsRoot(String gameId, String? path) =>
      _save((state.value ?? const AppSettings()).withModsRoot(gameId, path));

  Future<void> setTheme(ThemeChoice choice) =>
      _save((state.value ?? const AppSettings()).withTheme(choice));

  Future<void> setLastGame(String gameId) =>
      _save((state.value ?? const AppSettings()).withLastGame(gameId));

  Future<void> setAutoReload(bool on) =>
      _save((state.value ?? const AppSettings()).withAutoReload(on));

  Future<void> setReloadDelay(int ms) =>
      _save((state.value ?? const AppSettings()).withReloadDelay(ms));

  Future<void> setMinimizeToTray(bool on) =>
      _save((state.value ?? const AppSettings()).withMinimizeToTray(on));

  Future<void> setPreviewsOnInstall(bool on) =>
      _save((state.value ?? const AppSettings()).withPreviewsOnInstall(on));

  Future<void> setStartServerWithApp(bool on) =>
      _save((state.value ?? const AppSettings()).withStartServerWithApp(on));

  Future<void> setWebRemote(bool on) =>
      _save((state.value ?? const AppSettings()).withWebRemote(on));

  Future<void> setWebHttps(bool on) =>
      _save((state.value ?? const AppSettings()).withWebHttps(on));

  Future<void> setWebPort(int port) =>
      _save((state.value ?? const AppSettings()).withWebPort(port));

  Future<void> setAlwaysShowMature(bool on) =>
      _save((state.value ?? const AppSettings()).withAlwaysShowMature(on));

  Future<void> setAutoDisableConflicts(bool on) =>
      _save((state.value ?? const AppSettings()).withAutoDisableConflicts(on));

  Future<void> setPhoneInstalls(PhoneInstallMode m) =>
      _save((state.value ?? const AppSettings()).withPhoneInstalls(m));

  Future<void> setElevatedKeys(bool on) =>
      _save((state.value ?? const AppSettings()).withElevatedKeys(on));

  Future<void> _save(AppSettings next) async {
    final file = await _file();
    final tmp = File('${file.path}.tmp');
    await tmp.writeAsString(
      const JsonEncoder.withIndent('  ').convert(next.toJson()),
      flush: true,
    );
    await tmp.rename(file.path);
    state = AsyncData(next);
  }
}

/// Best guess at a game's Mods folder from a default XXMI Launcher install
/// (`%APPDATA%\XXMI Launcher\<importer>\Mods`). Null if not there.
String? detectModsRoot(GameDefinition game) {
  final appData = Platform.environment['APPDATA'];
  if (appData == null) return null;
  final path = p.join(appData, 'XXMI Launcher', game.importer, 'Mods');
  return Directory(path).existsSync() ? path : null;
}
