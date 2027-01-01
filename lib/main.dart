import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'recorder.dart';
import 'recordings.dart';
import 'viewfinder.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
  runApp(BlackBox(recorder: Recorder(RecordingStore(), RearCamera())));
}

class BlackBox extends StatelessWidget {
  const BlackBox({super.key, required this.recorder});
  final Recorder recorder;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'BlackBox',
      debugShowCheckedModeBanner: false,
      locale: const Locale('ko'),
      supportedLocales: const [Locale('ko')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      theme: ThemeData.dark().copyWith(
        scaffoldBackgroundColor: const Color(0xff14161b),
        colorScheme: const ColorScheme.dark(
          primary: Color(0xffff736d),
          surface: Color(0xff14161b),
        ),
      ),
      home: Viewfinder(recorder: recorder),
    );
  }
}
