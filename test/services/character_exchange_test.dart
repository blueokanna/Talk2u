import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:talk2u/src/models/character.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('short character IDs survive export and repeated import', () async {
    final docs = await Directory.systemTemp.createTemp('talk2u-exchange-');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    const paths = MethodChannel('plugins.flutter.io/path_provider');
    messenger.setMockMethodCallHandler(paths, (_) async => docs.path);
    addTearDown(() async {
      messenger.setMockMethodCallHandler(paths, null);
      await docs.delete(recursive: true);
    });

    final store = CharacterStore.instance;
    const source = Character(
      id: 'm',
      name: 'Mao',
      gender: CharacterGender.other,
      setting: 'Remember the lantern',
      createdAt: 1,
      updatedAt: 1,
    );
    final exported = await store.exportCharacter(source);
    expect(jsonDecode(await File(exported).readAsString()), source.toJson());
    expect(await store.importFromFile(exported), 1);
    expect(await store.importFromFile(exported), 1);
    final copies = store.characters.where((c) => c.setting == source.setting);
    expect(copies.map((c) => c.id).toSet(), hasLength(2));
    expect(store.getById(source.id)?.name, source.name);
  });
}
