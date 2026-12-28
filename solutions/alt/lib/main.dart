import 'package:material_ui/material_ui.dart';

import 'ferry_app.dart';

const String apiBaseUrl = String.fromEnvironment(
  'API_BASE_URL',
  defaultValue: 'http://127.0.0.1:8788',
);

void main() {
  runApp(const QinglanFerryApp(apiBaseUrl: apiBaseUrl));
}
