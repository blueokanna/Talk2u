import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:path_provider/path_provider.dart';
import 'package:provider/provider.dart';
import 'package:talk2u/l10n/generated/app_localizations.dart';
import 'package:talk2u/src/rust/api/chat_api.dart' as rust_api;
import 'package:talk2u/src/rust/frb_generated.dart';
import 'package:talk2u/src/state/chat_state.dart';
import 'package:talk2u/src/theme/app_theme.dart';
import 'package:talk2u/src/l10n/app_strings.dart';
import 'package:talk2u/src/rendering/aurora_engine.dart';
import 'package:talk2u/src/rendering/motion_policy.dart';
import 'package:talk2u/src/pages/chat_page.dart';
import 'package:talk2u/src/services/offline_llm_service.dart';
import 'package:talk2u/src/services/offline_speech_service.dart';
import 'package:talk2u/src/services/memory_pressure_service.dart';
import 'package:talk2u/src/settings/ui_preferences.dart';

enum _StartupFailure { rustCoreTimeout, localDataTimeout }

final class _StartupException implements Exception {
  const _StartupException(this.failure);

  final _StartupFailure failure;
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final preferences = await UiPreferences.load();
  // Services have no BuildContext, so the resolved language is mirrored into
  // AppStrings before any of them can produce a message.
  _syncAppStrings(preferences);
  preferences.addListener(() => _syncAppStrings(preferences));
  WidgetsBinding.instance.platformDispatcher.onLocaleChanged = () =>
      _syncAppStrings(preferences);
  // Bounding the image cache early keeps the first frames from claiming memory
  // the rest of the app cannot use; the handler answers Android's trims.
  MemoryPressureService.install();
  runApp(Talk2UApp(preferences: preferences));
}

void _syncAppStrings(UiPreferences preferences) => AppStrings.configure(
  preferences.locale,
  systemLocale: WidgetsBinding.instance.platformDispatcher.locale,
);

class Talk2UApp extends StatelessWidget {
  const Talk2UApp({required this.preferences, super.key});

  final UiPreferences preferences;

  @override
  Widget build(BuildContext context) {
    return MediaQuery.fromView(
      view: View.of(context),
      child: MultiProvider(
        providers: [
          ChangeNotifierProvider.value(value: preferences),
          ChangeNotifierProvider(
            create: (_) => ChatState(preferences: preferences),
          ),
        ],
        child: Consumer<UiPreferences>(
          builder: (context, preferences, _) => MaterialApp(
            onGenerateTitle: (context) => AppLocalizations.of(context).appTitle,
            debugShowCheckedModeBanner: false,
            localizationsDelegates: const [
              AppLocalizations.delegate,
              GlobalMaterialLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate,
            ],
            supportedLocales: AppLocalizations.supportedLocales,
            locale: preferences.locale,
            theme: AppTheme.build(Brightness.light, preferences.colorTheme),
            darkTheme: AppTheme.build(Brightness.dark, preferences.colorTheme),
            themeMode: preferences.themeMode,
            builder: (context, child) => AppMotionScope(
              // One ambient clock and one motion policy for the entire app. The
              // engine is installed above the navigator so every route shares
              // the same phase; backdrops are mounted per route (only the pages
              // that need one) so a translucent incoming route can never reveal
              // the previous route's platform views.
              child: AuroraEngine(child: child!),
            ),
            themeAnimationDuration: MediaQuery.disableAnimationsOf(context)
                ? Duration.zero
                : AppMotion.page,
            themeAnimationCurve: AppMotion.emphasizedDecelerate,
            home: const _StartupGate(),
          ),
        ),
      ),
    );
  }
}

class _StartupGate extends StatefulWidget {
  const _StartupGate();

  @override
  State<_StartupGate> createState() => _StartupGateState();
}

class _StartupGateState extends State<_StartupGate> {
  late Future<void> _startup;

  @override
  void initState() {
    super.initState();
    _startup = _initialize();
  }

  Future<void> _initialize() async {
    await RustLib.init().timeout(
      const Duration(seconds: 20),
      onTimeout: () =>
          throw const _StartupException(_StartupFailure.rustCoreTimeout),
    );
    final appDir = await getApplicationDocumentsDirectory().timeout(
      const Duration(seconds: 10),
    );
    await rust_api
        .initApp(dataPath: appDir.path)
        .timeout(
          const Duration(seconds: 20),
          onTimeout: () =>
              throw const _StartupException(_StartupFailure.localDataTimeout),
        );

    unawaited(
      OfflineSpeechService.instance.initialize().timeout(
        const Duration(seconds: 8),
        onTimeout: () {},
      ),
    );
    unawaited(OfflineLlmService.instance.initialize());
  }

  void _retry() {
    setState(() => _startup = _initialize());
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<void>(
    future: _startup,
    builder: (context, snapshot) {
      if (snapshot.connectionState == ConnectionState.done &&
          snapshot.error == null) {
        return const ChatPage();
      }

      final theme = Theme.of(context);
      final strings = AppLocalizations.of(context);
      final errorDescription = switch (snapshot.error) {
        _StartupException(:final failure) => switch (failure) {
          _StartupFailure.rustCoreTimeout => strings.rustCoreTimeout,
          _StartupFailure.localDataTimeout => strings.localDataTimeout,
        },
        final error => '$error',
      };
      return Scaffold(
        body: Stack(
          fit: StackFit.expand,
          children: [
            ColoredBox(
              color: theme.colorScheme.surface,
              child: snapshot.hasError
                  ? const SizedBox.shrink()
                  : const Center(child: CircularProgressIndicator()),
            ),
            Align(
              alignment: Alignment.bottomCenter,
              child: SafeArea(
                minimum: const EdgeInsets.all(16),
                child: SizedBox(
                  width: double.infinity,
                  child: Material(
                    color: theme.colorScheme.surfaceContainerLow,
                    shape: AppShapes.sheet,
                    clipBehavior: Clip.antiAlias,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 12,
                      ),
                      child: snapshot.hasError
                          ? Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    strings.startupFailed(errorDescription),
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                                IconButton(
                                  tooltip: strings.retry,
                                  onPressed: _retry,
                                  icon: const Icon(Icons.refresh),
                                ),
                              ],
                            )
                          : Row(
                              children: [
                                const SizedBox.square(
                                  dimension: 20,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Text(strings.startupPreparing),
                              ],
                            ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      );
    },
  );
}
