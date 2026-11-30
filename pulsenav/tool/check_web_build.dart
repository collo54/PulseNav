// Deploy check for the Project_Website build (requirement 22, criteria 15 and 17).
//
// Usage (from pulsenav/): dart run tool/check_web_build.dart [build/web]
//
// Exits 1 and prints one line per problem when the build directory:
//  - contains any `.apk` or `.aab` file, or
//  - has a file under `privacy/` or `terms/` that contains `[[OWNER:`.
// Exits 2 when the build directory does not exist. Exits 0 otherwise.
import 'dart:convert';
import 'dart:io';

const String ownerMarker = '[[OWNER:';
final RegExp _ownerToken = RegExp(r'\[\[OWNER:[^\]\r\n]*(\]\])?');
const List<String> _policyFolders = ['privacy', 'terms'];
const List<String> _bannedExtensions = ['.apk', '.aab'];

/// Returns one message per problem found under [webRoot]. Empty means clean.
List<String> checkWebBuild(Directory webRoot) {
  final problems = <String>[];
  final rootPath = webRoot.absolute.path;
  final files = webRoot
      .listSync(recursive: true, followLinks: false)
      .whereType<File>()
      .toList()
    ..sort((a, b) => a.path.compareTo(b.path));

  for (final file in files) {
    final rel = _relative(rootPath, file.absolute.path);
    final lower = rel.toLowerCase();

    if (_bannedExtensions.any(lower.endsWith)) {
      problems.add('Forbidden package file in web build: $rel');
      continue;
    }

    final top = rel.split('/').first.toLowerCase();
    if (_policyFolders.contains(top)) {
      final text = latin1.decode(file.readAsBytesSync());
      for (final match in _ownerToken.allMatches(text)) {
        problems.add('Unfilled owner placeholder in $rel: ${match.group(0)}');
      }
    }
  }
  return problems;
}

String _relative(String root, String path) {
  var rel = path.substring(root.length).replaceAll('\\', '/');
  while (rel.startsWith('/')) {
    rel = rel.substring(1);
  }
  return rel;
}

int run(List<String> args) {
  final dir = Directory(args.isEmpty ? 'build/web' : args.first);
  if (!dir.existsSync()) {
    stderr.writeln(
      'Web build not found: ${dir.path}. Run '
      '"flutter build web -t lib/main_web.dart --release --no-web-resources-cdn" first.',
    );
    return 2;
  }
  final problems = checkWebBuild(dir);
  if (problems.isEmpty) {
    stdout.writeln('Web build check passed: ${dir.path}');
    return 0;
  }
  for (final p in problems) {
    stderr.writeln(p);
  }
  stderr.writeln('Web build check failed. Do not deploy.');
  return 1;
}

void main(List<String> args) {
  exitCode = run(args);
}
