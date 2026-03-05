import 'dart:io';
import 'package:logger/logger.dart';
import 'package:path_provider/path_provider.dart';

class FileOutput extends LogOutput {
  @override
  void output(OutputEvent event) async {
    try {
      // Get the local documents directory on Windows
      final directory = await getApplicationDocumentsDirectory();
      final file = File('${directory.path}/jumong_pos_debug.log');

      for (var line in event.lines) {
        // Append logs with a newline
        await file.writeAsString("$line\n", mode: FileMode.append);
      }
    } catch (e) {
      // Fallback to console if file writing fails
      print("Logging to file failed: $e");
    }
  }
}

// Create a global instance to use throughout your app
var appLogger = Logger(
  printer: PrettyPrinter(
    methodCount: 0,
    errorMethodCount: 5,
    lineLength: 50,
    colors: true,
    printEmojis: true,
  ),
  output: MultiOutput([
    ConsoleOutput(), // Still shows in your VS Code terminal
    FileOutput(),    // Saves to Documents/jumong_pos_debug.log
  ]),
);