import 'dart:async';
import 'dart:io';
import 'dart:isolate';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

class FerPlusModel extends ChangeNotifier {
  static final instance = FerPlusModel();
  static const bytes = 35040571;
  static const digest =
      'a2a2ba6a335a3b29c21acb6272f962bd3d47f84952aaffa03b60986e04efa61c';
  static const sources = [
    'https://hf-mirror.com/onnxmodelzoo/emotion-ferplus-8/resolve/main/emotion-ferplus-8.onnx',
    'https://huggingface.co/onnxmodelzoo/emotion-ferplus-8/resolve/main/emotion-ferplus-8.onnx',
    'https://media.githubusercontent.com/media/onnx/models/main/validated/vision/body_analysis/emotion_ferplus/model/emotion-ferplus-8.onnx',
  ];
  bool ready = false, downloading = false, failed = false;
  double progress = 0;

  static Future<bool> _verified(String path) => Isolate.run(() async {
    final file = File(path);
    return await file.exists() &&
        await file.length() == bytes &&
        (await sha256.bind(file.openRead()).first).toString() == digest;
  });

  Future<File> _file() async => File(
    '${(await getApplicationSupportDirectory()).path}/ferplus/emotion-ferplus-8.onnx',
  );

  Future<void> refresh() async {
    final file = await _file();
    if (downloading) return;
    final present = await _verified(file.path);
    if (!downloading && ready != present) {
      ready = present;
      notifyListeners();
    }
  }

  Future<void> download() async {
    if (downloading) return;
    downloading = true;
    failed = false;
    progress = 0;
    notifyListeners();
    File? partial;
    try {
      final destination = await _file();
      await destination.parent.create(recursive: true);
      final staging = partial = File('${destination.path}.part');
      for (final url in sources) {
        final client = HttpClient()
          ..connectionTimeout = const Duration(seconds: 12);
        try {
          final response = await (await client.getUrl(
            Uri.parse(url),
          )).close().timeout(const Duration(seconds: 20));
          if (response.statusCode != 200) {
            throw HttpException('HTTP ${response.statusCode}');
          }
          var count = 0;
          final sink = staging.openWrite();
          try {
            await sink.addStream(
              response.timeout(const Duration(seconds: 20)).map((chunk) {
                count += chunk.length;
                if (count > bytes) {
                  throw const FormatException('FER+ file too large');
                }
                final fraction = count / bytes;
                if ((fraction - progress).abs() >= .01) {
                  progress = fraction;
                  notifyListeners();
                }
                return chunk;
              }),
            );
          } finally {
            await sink.close();
          }
          if (count != bytes || !await _verified(staging.path)) {
            throw const FormatException('FER+ checksum mismatch');
          }
          await staging.rename(destination.path);
          ready = true;
          return;
        } on Exception {
          continue;
        } finally {
          client.close(force: true);
        }
      }
      failed = true;
    } on Exception {
      failed = true;
    } finally {
      try {
        if (partial != null && await partial.exists()) await partial.delete();
      } on FileSystemException {
        // The next attempt truncates any retained staging file before writing.
      } finally {
        downloading = false;
        notifyListeners();
      }
    }
  }
}
