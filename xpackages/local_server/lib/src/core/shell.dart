import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'project.dart';

/// Runs [command] with `bash -lc` inside the project and collects the output.
Future<Map<String, Object?>> runShell(
  Project project,
  String command, {
  Duration timeout = const Duration(minutes: 2),
}) async {
  if (command.trim().isEmpty) throw BadRequest('Empty command.');
  final watch = Stopwatch()..start();
  final process = await Process.start(
    'bash',
    ['-lc', command],
    workingDirectory: project.root,
  );
  final out = StringBuffer(), err = StringBuffer();
  final outDone = process.stdout.transform(utf8.decoder).forEach(out.write);
  final errDone = process.stderr.transform(utf8.decoder).forEach(err.write);

  var timedOut = false;
  final exitCode = await process.exitCode.timeout(timeout, onTimeout: () {
    timedOut = true;
    process.kill(ProcessSignal.sigkill);
    return -1;
  });
  await Future.wait([outDone, errDone]);
  return {
    'command': command,
    'exitCode': exitCode,
    'stdout': out.toString(),
    'stderr': err.toString(),
    'timedOut': timedOut,
    'durationMs': watch.elapsedMilliseconds,
  };
}
