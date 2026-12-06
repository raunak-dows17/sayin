import 'package:flutter/widgets.dart';

import 'package:sayin/app/app.dart';
import 'package:sayin/app/di.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(SayinApp(scope: createAppScope()));
}
