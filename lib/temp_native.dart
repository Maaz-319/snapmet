import 'dart:io';

Future<void> removeTemporaryCapture(String path) async {
  await File(path).delete();
}
