import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:talk2u/l10n/generated/app_localizations.dart';
import 'package:talk2u/src/lexicon/companion_lexicon.dart';
import 'package:talk2u/src/services/songbook.dart';
import 'package:talk2u/src/widgets/songbook_dialog.dart';

void main() {
  testWidgets(
    'songbook rejects invalid notes and returns the selected saved score on a narrow phone',
    (tester) async {
      tester.view.physicalSize = const Size(360, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final directory = Directory.systemTemp.createTempSync(
        'talk2u-song-picker-',
      );
      addTearDown(() => directory.deleteSync(recursive: true));
      final book = Songbook(directory: () async => directory);
      final saved = await tester.runAsync(() => book.add('Evening', '3 2 1 -'));
      CompanionPerformance? selected;
      const channel = MethodChannel('talk2u/recordings');
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (_) async => []);
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          locale: const Locale('en'),
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () async {
                  selected = await showDialog<CompanionPerformance>(
                    context: context,
                    builder: (_) => SongbookDialog(book: book),
                  );
                },
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      final strings = AppLocalizations.of(
        tester.element(find.byType(SongbookDialog)),
      );
      await tester.tap(find.text(strings.companionSongAdd));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).first, 'Evening 2');
      await tester.enterText(find.byType(TextField).last, '8 9');
      await tester.tap(find.text(strings.companionSongSave));
      await tester.pumpAndSettle();
      expect(find.text(strings.companionSongInvalid), findsOneWidget);
      expect(book.named('Evening 2'), isNull);
      await tester.tap(find.text(strings.cancel));
      await tester.pumpAndSettle();
      final customSong = find.text('Evening');
      final melodies = find.text(strings.recordingMelodies);
      if (melodies.evaluate().isNotEmpty) {
        await tester.ensureVisible(melodies);
        await tester.tap(melodies);
        await tester.pumpAndSettle();
      }
      await tester.ensureVisible(customSong);
      await tester.tap(customSong);
      await tester.pumpAndSettle();
      expect(selected?.selected, same(saved));
      expect(tester.takeException(), isNull);
    },
  );
}
