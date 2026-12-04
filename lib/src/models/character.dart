import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:file_picker/file_picker.dart';
import 'package:talk2u/src/prompts/persona_prompts.dart';
import 'package:talk2u/src/services/contact_schedule.dart';

enum CharacterGender { male, female, other }

class Character {
  final String id;
  final String name;
  final CharacterGender gender;
  final String description;
  final String setting;
  final String greeting;
  final String dialogueExample;
  final String userName;
  final String userSetting;
  final List<String> tags;
  final String live2dModelPath;
  final int createdAt;
  final int updatedAt;

  const Character({
    required this.id,
    required this.name,
    required this.gender,
    this.description = '',
    this.setting = '',
    this.greeting = '',
    this.dialogueExample = '',
    this.userName = '',
    this.userSetting = '',
    this.tags = const [],
    this.live2dModelPath = '',
    required this.createdAt,
    required this.updatedAt,
  });

  String buildSystemPrompt() => characterSystemPrompt(
    name: name,
    gender: switch (gender) {
      CharacterGender.male => 'male',
      CharacterGender.female => 'female',
      CharacterGender.other => '',
    },
    setting: setting,
    description: description,
    dialogueExample: dialogueExample,
    userName: userName,
    userSetting: userSetting,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'gender': gender.index,
    'description': description,
    'setting': setting,
    'greeting': greeting,
    'dialogueExample': dialogueExample,
    'userName': userName,
    'userSetting': userSetting,
    'tags': tags,
    'live2dModelPath': live2dModelPath,
    'createdAt': createdAt,
    'updatedAt': updatedAt,
  };

  factory Character.fromJson(Map<String, dynamic> json) => Character(
    id: json['id'] as String,
    name: json['name'] as String,
    gender: CharacterGender.values[json['gender'] as int? ?? 2],
    description: json['description'] as String? ?? '',
    setting: json['setting'] as String? ?? '',
    greeting: json['greeting'] as String? ?? '',
    dialogueExample: json['dialogueExample'] as String? ?? '',
    userName: json['userName'] as String? ?? '',
    userSetting: json['userSetting'] as String? ?? '',
    tags: (json['tags'] as List<dynamic>?)?.cast<String>() ?? [],
    live2dModelPath: json['live2dModelPath'] as String? ?? '',
    createdAt: json['createdAt'] as int? ?? 0,
    updatedAt: json['updatedAt'] as int? ?? 0,
  );

  Character copyWith({
    String? id,
    String? name,
    CharacterGender? gender,
    String? description,
    String? setting,
    String? greeting,
    String? dialogueExample,
    String? userName,
    String? userSetting,
    List<String>? tags,
    String? live2dModelPath,
    int? createdAt,
    int? updatedAt,
  }) => Character(
    id: id ?? this.id,
    name: name ?? this.name,
    gender: gender ?? this.gender,
    description: description ?? this.description,
    setting: setting ?? this.setting,
    greeting: greeting ?? this.greeting,
    dialogueExample: dialogueExample ?? this.dialogueExample,
    userName: userName ?? this.userName,
    userSetting: userSetting ?? this.userSetting,
    tags: tags ?? this.tags,
    live2dModelPath: live2dModelPath ?? this.live2dModelPath,
    createdAt: createdAt ?? this.createdAt,
    updatedAt: updatedAt ?? this.updatedAt,
  );
}

class CharacterStore {
  static CharacterStore? _instance;
  static CharacterStore get instance => _instance ??= CharacterStore._();
  CharacterStore._();

  List<Character> _characters = [];
  bool _loaded = false;

  List<Character> get characters => List.unmodifiable(_characters);

  Future<String> get _dirPath async {
    final appDir = await getApplicationDocumentsDirectory();
    final dir = Directory('${appDir.path}/characters');
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir.path;
  }

  Future<void> load() async {
    if (_loaded) return;
    final dir = await _dirPath;
    final directory = Directory(dir);
    if (!await directory.exists()) {
      _loaded = true;
      return;
    }

    final files = await directory
        .list()
        .where((e) => e.path.endsWith('.json'))
        .toList();

    _characters = [];
    for (final file in files) {
      try {
        final content = await File(file.path).readAsString();
        final json = jsonDecode(content) as Map<String, dynamic>;
        _characters.add(Character.fromJson(json));
      } catch (_) {}
    }
    final seeded = File('$dir/.bundled-deepseek-v1');
    if (!await seeded.exists()) {
      const preset = Character(
        id: 'talk2u-deepseek',
        name: 'DeepSeek',
        gender: CharacterGender.other,
        setting: deepSeekDescription,
        greeting: deepSeekGreeting,
        live2dModelPath:
            'asset:///model/Live2d/deepseek/deepseek_l2d/deepseek.model3.json',
        createdAt: 0,
        updatedAt: 0,
      );
      if (!_characters.any((c) => c.id == preset.id) &&
          !await File('$dir/${preset.id}.json').exists()) {
        await save(preset);
      }
      await seeded.create();
    }
    _characters.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    _loaded = true;
  }

  Future<void> save(Character character) async {
    final dir = await _dirPath;
    final file = File('$dir/${character.id}.json');
    await file.writeAsString(jsonEncode(character.toJson()));

    final index = _characters.indexWhere((c) => c.id == character.id);
    if (index >= 0) {
      _characters[index] = character;
    } else {
      _characters.insert(0, character);
    }
    _characters.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    if (Platform.isAndroid) {
      ContactSchedule.channel.invokeMethod<void>('updateCharacter', {
        'id': character.id,
        'name': character.name,
        'persona': character.buildSystemPrompt(),
      }).ignore();
    }
  }

  Future<void> delete(String id) async {
    final dir = await _dirPath;
    final file = File('$dir/$id.json');
    if (await file.exists()) {
      await file.delete();
    }
    if (Platform.isAndroid) {
      ContactSchedule.channel.invokeMethod<void>('forgetCharacter', {
        'id': id,
      }).ignore();
    }
    _characters.removeWhere((c) => c.id == id);
  }

  Character? getById(String id) {
    try {
      return _characters.firstWhere((c) => c.id == id);
    } catch (_) {
      return null;
    }
  }

  Future<String> exportCharacter(Character character) async {
    final dir = await getApplicationDocumentsDirectory();
    final exportDir = Directory('${dir.path}/character_exports');
    if (!await exportDir.exists()) {
      await exportDir.create(recursive: true);
    }
    final safeName = character.name.replaceAll(
      RegExp(r'[^\w\u4e00-\u9fff]'),
      '_',
    );
    final suffix = String.fromCharCodes(
      character.id.runes.take(8),
    ).replaceAll(RegExp(r'[^\w-]'), '_');
    final filePath = '${exportDir.path}/${safeName}_$suffix.json';
    final json = jsonEncode(character.toJson());
    await File(filePath).writeAsString(json);
    return filePath;
  }

  Future<String> exportAllCharacters() async {
    final dir = await getApplicationDocumentsDirectory();
    final exportDir = Directory('${dir.path}/character_exports');
    if (!await exportDir.exists()) {
      await exportDir.create(recursive: true);
    }
    final filePath =
        '${exportDir.path}/all_characters_${DateTime.now().millisecondsSinceEpoch}.json';
    final jsonList = _characters.map((c) => c.toJson()).toList();
    final json = jsonEncode({
      'version': 1,
      'exportedAt': DateTime.now().toIso8601String(),
      'characters': jsonList,
    });
    await File(filePath).writeAsString(json);
    return filePath;
  }

  Future<int> importFromFile(String filePath) async {
    try {
      final content = await File(filePath).readAsString();
      final decoded = jsonDecode(content);

      if (decoded is Map<String, dynamic>) {
        if (decoded.containsKey('characters') &&
            decoded['characters'] is List) {
          final list = decoded['characters'] as List;
          int count = 0;
          for (final item in list) {
            if (item is Map<String, dynamic>) {
              final character = _importSingleCharacter(item);
              if (character != null) {
                await save(character);
                count++;
              }
            }
          }
          return count;
        } else {
          final character = _importSingleCharacter(decoded);
          if (character != null) {
            await save(character);
            return 1;
          }
        }
      }
      return 0;
    } catch (e) {
      debugPrint('Failed to import character: $e');
      return 0;
    }
  }

  Future<int> importFromPicker() async {
    try {
      final file = await FilePicker.pickFile(
        type: FileType.custom,
        allowedExtensions: const ['json'],
      );
      final path = file?.path;
      if (path == null) return 0;
      return await importFromFile(path);
    } catch (e) {
      debugPrint('Failed to pick file for import: $e');
      return 0;
    }
  }

  Character? _importSingleCharacter(Map<String, dynamic> json) {
    try {
      final original = Character.fromJson(json);
      final existing = getById(original.id);
      if (existing != null ||
          !RegExp(r'^[A-Za-z0-9_-]{1,128}$').hasMatch(original.id)) {
        final now = DateTime.now().millisecondsSinceEpoch;
        var serial = DateTime.now().microsecondsSinceEpoch;
        while (getById(serial.toRadixString(36)) != null) {
          serial++;
        }
        return original.copyWith(
          id: serial.toRadixString(36),
          createdAt: now,
          updatedAt: now,
        );
      }
      return original;
    } catch (e) {
      debugPrint('Failed to parse character JSON: $e');
      return null;
    }
  }
}
