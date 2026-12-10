import 'dart:typed_data';
import 'package:file_picker/file_picker.dart';

class FilePickerHelper {
  /// Returns (bytes, filename) of one picked file with an allowed extension, or null if cancelled.
  static Future<(Uint8List, String)?> pick(List<String> extensions) async {
    final files = await FilePicker.pickFiles(type: FileType.custom, allowedExtensions: extensions);
    if (files.isEmpty) return null;
    final f = files.first;
    return (await f.readAsBytes(), f.name);
  }

  static Future<(Uint8List, String)?> pickImage() => pick(['jpg', 'jpeg', 'png', 'webp']);

  static Future<bool> save(String name, Uint8List bytes, String mime) async =>
      (await FilePicker.saveFile(fileName: name, bytes: bytes, mimeType: mime)) != null;
}
