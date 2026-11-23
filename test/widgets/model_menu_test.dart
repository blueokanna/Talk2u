import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:talk2u/l10n/generated/app_localizations.dart';
import 'package:talk2u/src/services/offline_llm_service.dart';
import 'package:talk2u/src/widgets/settings/on_device_models_section.dart';

void main() {
  testWidgets('each model menu imports into the selected preset', (
    tester,
  ) async {
    final imports = <(String, OfflineModelArtifact)>[];
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: SingleChildScrollView(
            child: OnDeviceModelsSection(
              onDownloadQwenHub: (_) {},
              onInstallQwenArtifact: (preset, artifact) =>
                  imports.add((preset.id, artifact)),
              onCancelQwenImport: () {},
              onDeleteQwen: () {},
              onImportSenseVoiceZip: () {},
              onDownloadSenseVoice: () {},
              onDeleteMoss: () {},
              onImportMossZip: () {},
              onImportMossDir: () {},
              onSelectMossVoice: (_) {},
              onPreviewMossVoice: () {},
            ),
          ),
        ),
      ),
    );
    final strings = AppLocalizations.of(
      tester.element(find.byType(OnDeviceModelsSection)),
    );
    final icons = find.byTooltip(strings.installQwen);
    expect(icons, findsNWidgets(2));
    await tester.tap(icons.first);
    await tester.pumpAndSettle();
    expect(
      find.widgetWithText(MenuItemButton, strings.downloadFromInternet),
      findsOneWidget,
    );
    await tester.tap(
      find.widgetWithText(MenuItemButton, strings.importQwenBundle),
    );
    await tester.pumpAndSettle();
    await tester.tap(icons.last);
    await tester.pumpAndSettle();
    expect(
      find.widgetWithText(MenuItemButton, strings.downloadFromInternet),
      findsNothing,
    );
    await tester.tap(
      find.widgetWithText(MenuItemButton, strings.importQwenGguf),
    );
    await tester.pumpAndSettle();
    expect(imports, [
      (OfflineModelPreset.base.id, OfflineModelArtifact.qairtBundle),
      (OfflineModelPreset.abliterated.id, OfflineModelArtifact.gguf),
    ]);
  });
}
