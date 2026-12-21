import 'package:material_ui/material_ui.dart';

import 'screens/auth_screen.dart';
import 'screens/chats_screen.dart';
import 'session.dart';

const brand = Color(0xFF2E6BFF);

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final session = Session();
  await session.restore();
  runApp(MotobazeApp(session: session));
}

class MotobazeApp extends StatelessWidget {
  const MotobazeApp({super.key, required this.session});
  final Session session;

  ThemeData _theme(Brightness b) => ThemeData(
    colorScheme: ColorScheme.fromSeed(
      seedColor: brand,
      brightness: b,
      dynamicSchemeVariant: DynamicSchemeVariant.fidelity,
    ),
    useMaterial3: true,
    inputDecorationTheme: const InputDecorationTheme(border: OutlineInputBorder()),
  );

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Motobaze',
      debugShowCheckedModeBanner: false,
      theme: _theme(Brightness.light),
      darkTheme: _theme(Brightness.dark),
      home: ListenableBuilder(
        listenable: session,
        // Switching between these two whenever the login state changes.
        builder: (context, _) => session.loggedIn
            ? ChatsScreen(key: ValueKey(session.phone), session: session)
            : AuthScreen(session: session),
      ),
    );
  }
}
