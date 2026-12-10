// ProjectFit compute server — entry point.
//
// Environment:
//   PFC_HOST    bind address (default 127.0.0.1; anything else is refused)
//   PFC_PORT    port (default 8772)
//   PFC_DATA    data directory (default ~/projectfit-server/data/compute)
//   PFC_TOKENS  tokens file, `name:sha256hex` per line
//               (default ~/projectfit-server/tokens.txt — the archive
//               server's, so the phone's one token works for both)

import 'dart:io';

import 'package:projectfit_server/http_app.dart';

Future<void> main() async {
  final env = Platform.environment;
  final home = env['HOME'] ?? '.';
  final host = env['PFC_HOST'] ?? '127.0.0.1';
  if (host != '127.0.0.1' && host != 'localhost') {
    stderr.writeln('refusing to bind $host: this service is loopback-only');
    exit(2);
  }
  final port = int.tryParse(env['PFC_PORT'] ?? '') ?? 8772;
  final data = Directory(env['PFC_DATA'] ?? '$home/projectfit-server/data/compute');
  final tokens = File(env['PFC_TOKENS'] ?? '$home/projectfit-server/tokens.txt');
  data.createSync(recursive: true);
  if (!Platform.isWindows) {
    await Process.run('chmod', ['700', data.path]);
  }
  final hashes = ComputeApp.loadTokenHashes(tokens);
  if (hashes.isEmpty) {
    stderr.writeln('no tokens configured');
    exit(2);
  }
  final app = ComputeApp(dataDir: data, tokenHashes: hashes, log: stdout.writeln);
  final server = await HttpServer.bind(host, port);
  stdout.writeln('projectfit-compute listening on $host:$port');
  await for (final r in server) {
    // Sequential on purpose: one phone, small requests; no shared state races.
    await app.handle(r);
  }
}
