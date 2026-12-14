import 'package:flutter/material.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'dart:async';

import 'firebase_options.dart';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'pages/home_page.dart';
import 'pages/profile_page.dart';
import 'auth.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);
  FirebaseFirestore.instance.settings = const Settings(
    persistenceEnabled: true,
  );
  runApp(const MyApp());
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF6750A4)),
        useMaterial3: true,
      ),
      darkTheme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF6750A4),
          brightness: Brightness.dark,
        ),
        useMaterial3: true,
      ),
      themeMode: ThemeMode.dark,
      home: const LandingPage(),
    );
  }
}

class LandingPage extends StatefulWidget {
  const LandingPage({super.key});

  @override
  State<LandingPage> createState() => _LandingPageState();
}

class _LandingPageState extends State<LandingPage> {
  bool _isOffline = false;
  bool _initialized = false;
  bool _hasBeenOnline = false;
  StreamSubscription<List<ConnectivityResult>>? _sub;

  @override
  void initState() {
    super.initState();
    _initConnectivity();
    _sub = Connectivity().onConnectivityChanged.listen((results) {
      final status = results.isNotEmpty
          ? results.first
          : ConnectivityResult.none;
      final offline = status == ConnectivityResult.none;
      if (mounted) {
        setState(() {
          _isOffline = offline;
          if (!offline) _hasBeenOnline = true;
        });
      }
    });
  }

  Future<void> _initConnectivity() async {
    final initial = await Connectivity().checkConnectivity();
    final status = initial.isNotEmpty ? initial.first : ConnectivityResult.none;
    if (mounted) {
      setState(() {
        _isOffline = status == ConnectivityResult.none;
        if (!_isOffline) _hasBeenOnline = true;
        _initialized = true;
      });
    }
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!_initialized) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    // Browsers have no dependable offline store here, so keep the running app
    // (and what it has already loaded) and warn instead of swapping pages.
    if (kIsWeb) return _buildWeb(context);

    if (_isOffline) {
      final user = Auth().currentUser;
      if (user == null) {
        // Offline and no signed-in user: show a minimal offline message
        return const Scaffold(
          body: Center(
            child: Text(
              'Offline: Please connect to the internet to sign in.',
              textAlign: TextAlign.center,
            ),
          ),
        );
      }
      return const ProfilePage(showBack: false);
    }

    return const HomePage();
  }

  Widget _buildWeb(BuildContext context) {
    // Opened offline with nobody signed in: there is nothing to show.
    if (_isOffline && !_hasBeenOnline && Auth().currentUser == null) {
      return const Scaffold(
        body: Center(
          child: Padding(
            padding: EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.cloud_off, size: 48),
                SizedBox(height: 16),
                Text(
                  'You are offline. Connect to the internet to use Bookly.',
                  textAlign: TextAlign.center,
                ),
              ],
            ),
          ),
        ),
      );
    }

    final scheme = Theme.of(context).colorScheme;
    return Column(
      children: [
        if (_isOffline)
          Material(
            color: scheme.errorContainer,
            child: SafeArea(
              bottom: false,
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 10,
                ),
                child: Row(
                  children: [
                    Icon(Icons.cloud_off, color: scheme.onErrorContainer),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        'You are offline. Some things may be missing or out of '
                        'date, and renting needs a connection.',
                        style: TextStyle(color: scheme.onErrorContainer),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        const Expanded(child: HomePage()),
      ],
    );
  }
}
