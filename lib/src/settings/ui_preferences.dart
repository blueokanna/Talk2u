import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';

enum AppColorTheme {
  teal(Color(0xFF006A6A)),
  blue(Color(0xFF005AC1)),
  green(Color(0xFF386A20)),
  rose(Color(0xFF9C4146));

  const AppColorTheme(this.seed);
  final Color seed;
}

enum AppLanguage { system, zh, en }

enum UserGender { male, female }

class UiPreferences extends ChangeNotifier {
  UiPreferences._(this._file);

  final File _file;
  ThemeMode themeMode = ThemeMode.system;
  AppColorTheme colorTheme = AppColorTheme.teal;
  AppLanguage language = AppLanguage.system;
  UserGender userGender = UserGender.male;

  Future<void> setUserGender(UserGender value) async {
    if (userGender == value) return;
    userGender = value;
    notifyListeners();
    await _write();
  }

  /// Normal chat reads each reply as it streams. Call mode has its own
  /// lifecycle and ignores this flag; turning it off leaves the manual speaker
  /// button untouched.
  bool autoReadReplies = true;
  bool voiceInterruptions = false;
  String defaultAvatar = '';

  Future<void> setDefaultAvatar(String path) async {
    defaultAvatar = path;
    notifyListeners();
    await _write();
  }

  Future<void> setVoiceInterruptions(bool value) async {
    voiceInterruptions = value;
    notifyListeners();
    await _write();
  }

  Locale? get locale => switch (language) {
    AppLanguage.system => null,
    AppLanguage.zh => const Locale('zh'),
    AppLanguage.en => const Locale('en'),
  };

  static Future<UiPreferences> load() async {
    final directory = await getApplicationSupportDirectory();
    final preferences = UiPreferences._(
      File('${directory.path}${Platform.pathSeparator}ui-preferences.json'),
    );
    await preferences._read();
    return preferences;
  }

  Future<void> setThemeMode(ThemeMode value) async {
    if (themeMode == value) return;
    themeMode = value;
    notifyListeners();
    await _write();
  }

  Future<void> setColorTheme(AppColorTheme value) async {
    if (colorTheme == value) return;
    colorTheme = value;
    notifyListeners();
    await _write();
  }

  Future<void> setLanguage(AppLanguage value) async {
    if (language == value) return;
    language = value;
    notifyListeners();
    await _write();
  }

  Future<void> setAutoReadReplies(bool value) async {
    if (autoReadReplies == value) return;
    autoReadReplies = value;
    notifyListeners();
    await _write();
  }

  Future<void> _read() async {
    if (!await _file.exists()) return;
    try {
      final value =
          jsonDecode(await _file.readAsString()) as Map<String, dynamic>;
      themeMode = ThemeMode.values.firstWhere(
        (item) => item.name == value['themeMode'],
        orElse: () => ThemeMode.system,
      );
      colorTheme = AppColorTheme.values.firstWhere(
        (item) => item.name == value['colorTheme'],
        orElse: () => AppColorTheme.teal,
      );
      language = AppLanguage.values.firstWhere(
        (item) => item.name == value['language'],
        orElse: () => AppLanguage.system,
      );
      autoReadReplies = value['autoReadReplies'] as bool? ?? true;
      voiceInterruptions = value['voiceInterruptions'] == true;
      userGender = value['userGender'] == 'female'
          ? UserGender.female
          : UserGender.male;
      defaultAvatar = value['defaultAvatar'] as String? ?? '';
    } on Object {
      themeMode = ThemeMode.system;
      colorTheme = AppColorTheme.teal;
      language = AppLanguage.system;
      autoReadReplies = true;
    }
  }

  Future<void> _writes = Future.value();

  Future<void> _write() {
    final next = _writes.then((_) => _persist());
    _writes = next.catchError((Object _) {});
    return next;
  }

  Future<void> _persist() async {
    await _file.parent.create(recursive: true);
    await _file.writeAsString(
      jsonEncode({
        'schemaVersion': 2,
        'themeMode': themeMode.name,
        'colorTheme': colorTheme.name,
        'language': language.name,
        'userGender': userGender.name,
        'autoReadReplies': autoReadReplies,
        'voiceInterruptions': voiceInterruptions,
        'defaultAvatar': defaultAvatar,
      }),
      flush: true,
    );
  }
}
