import 'package:alarm/alarm.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:get_it/get_it.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:intl/intl.dart';
import 'package:sophie/models/alert.dart';
import 'package:sophie/services/alerts.dart';
import 'package:sophie/services/backend.dart';
import 'package:sophie/screens/home_screen.dart';
import 'package:sophie/screens/login_screen.dart';
import 'package:sophie/services/storage.dart';

final getIt = GetIt.instance;
final navigatorKey = GlobalKey<NavigatorState>();

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  final locale = WidgetsBinding.instance.platformDispatcher.locale.toString();
  Intl.defaultLocale = locale;
  await initializeDateFormatting(locale);

  await Storage.init();

  if (!kIsWeb) {
    await Alarm.init();
    await Alerts.init();
  }

  runApp(
    MainApp(
      initialCsrfToken: Storage.csrfToken,
      initialServerUrl: Storage.serverUrl,
    ),
  );
}

class MainApp extends StatefulWidget {
  final String? initialCsrfToken;
  final String? initialServerUrl;

  const MainApp({super.key, this.initialCsrfToken, this.initialServerUrl});

  @override
  State<MainApp> createState() => _MainAppState();
}

class _MainAppState extends State<MainApp> {
  bool _authenticated = false;

  @override
  void initState() {
    super.initState();
    if (widget.initialCsrfToken != null) {
      _onLoggedIn(widget.initialCsrfToken!, widget.initialServerUrl);
    }
  }

  Future<void> _onLoggedIn(String csrfToken, String? serverUrl) async {
    if (csrfToken.isNotEmpty && serverUrl != null) {
      if (!kIsWeb) {
        await Alerts.requestPermissions([AlertType.silent]);
      }

      final client = await BackendClient.create(
        baseUrl: serverUrl,
        csrfToken: csrfToken,
      );
      getIt.registerSingleton(client);
      getIt.registerSingleton(client.note);
      getIt.registerSingleton(client.task);
      getIt.registerSingleton(client.noteFile);
    }
    if (mounted) {
      setState(() => _authenticated = true);
    }
  }

  Future<void> _enterOfflineMode() async {
    if (mounted) setState(() => _authenticated = false);
  }

  Future<void> _onLoggedOut() async {
    await Storage.clear();
    await getIt.reset();
    if (!kIsWeb) {
      await Alerts.clear();
    }
    setState(() {
      _authenticated = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      navigatorKey: navigatorKey,
      theme: ThemeData.dark(useMaterial3: true),
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      supportedLocales: const [Locale('en'), Locale('hu')],
      locale: Locale(
        WidgetsBinding.instance.platformDispatcher.locale.languageCode,
      ),
      builder: (context, child) {
        final safeChild = SafeArea(child: child!);

        if (!kIsWeb) {
          return safeChild;
        }

        return ColoredBox(
          color: const Color(0xFF0F141B),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1100),
              child: safeChild,
            ),
          ),
        );
      },
      home: !_authenticated && !Storage.offlineMode
          ? LoginScreen(
              onLoggedIn: (client) =>
                  _onLoggedIn(client.csrfToken, client.baseUrl),
              onOfflineMode: _enterOfflineMode,
            )
          : HomeScreen(
              onLoggedOut: _onLoggedOut,
              offlineMode: Storage.offlineMode,
            ),
    );
  }
}
