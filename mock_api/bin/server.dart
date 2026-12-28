import 'dart:io';

import '../lib/ferry_mock_api.dart';

Future<void> main(List<String> arguments) async {
  var host = '127.0.0.1';
  var port = 8788;
  for (var index = 0; index < arguments.length; index++) {
    if (arguments[index] == '--host' && index + 1 < arguments.length) {
      host = arguments[++index];
    } else if (arguments[index] == '--port' && index + 1 < arguments.length) {
      port = int.parse(arguments[++index]);
    }
  }
  final api = FerryMockApi();
  final server = await api.bind(host: host, port: port);
  stdout.writeln('青岚渡口 mock API: http://${server.address.address}:${server.port}');
  stdout.writeln('API key: $mockApiKey (synthetic local key)');
  ProcessSignal.sigint.watch().listen((_) async {
    await api.close();
    exit(0);
  });
}
