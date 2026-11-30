import 'package:flutter/material.dart';

import 'common.dart';
import 'pages/auth_page.dart';
import 'pages/building_list_page.dart';
import 'pages/home_page.dart';
import 'theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await api.restoreSession();
  startHealthChecks();
  runApp(const ParkingApp());
}

class ParkingApp extends StatelessWidget {
  const ParkingApp({super.key});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<String?>(
      valueListenable: api.role,
      builder: (context, role, _) => MaterialApp(
        key: ValueKey(role),
        title: 'PetraPark · Ketersediaan Parkir',
        debugShowCheckedModeBanner: false,
        theme: buildTheme(),
        home: switch (role) {
          'admin' => const BuildingListPage(),
          'user' => const HomePage(),
          _ => const AuthPage(),
        },
      ),
    );
  }
}
