import 'package:flutter/material.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'firebase_options.dart';
import 'role_selection_screen.dart';
import 'student_dashboard_screen.dart';
import 'vendor_dashboard_screen.dart';
import 'admin_dashboard_screen.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);

  final prefs = await SharedPreferences.getInstance();
  final bool isLoggedIn = prefs.getBool('isLoggedIn') ?? false;
  final String role = prefs.getString('role') ?? '';

  Widget initialScreen = const RoleSelectionScreen();

  if (isLoggedIn) {
    if (role == 'student') {
      initialScreen = StudentDashboardScreen(
        studentName: prefs.getString('userName') ?? 'Student',
        rollNumber: prefs.getString('userId') ?? '',
        initialBalance: prefs.getDouble('balance') ?? 0.0,
      );
    } else if (role == 'vendor') {
      initialScreen = VendorDashboardScreen(
        vendorName: prefs.getString('userName') ?? 'Vendor',
        vendorId: prefs.getString('userId') ?? '',
        initialBalance: prefs.getDouble('balance') ?? 0.0,
      );
    } else if (role == 'admin') {
      initialScreen = const AdminDashboardScreen();
    }
  }

  runApp(EasyPayApp(initialScreen: initialScreen));
}

class EasyPayApp extends StatelessWidget {
  final Widget initialScreen;
  const EasyPayApp({super.key, required this.initialScreen});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Campus Wallet',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        scaffoldBackgroundColor: const Color(0xFFFCFCF9),
        primaryColor: const Color(0xFF21808D),
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF21808D),
          surface: const Color(0xFFFFFFFD),
        ),
        fontFamily: 'Inter',
        textTheme: const TextTheme(
          headlineLarge: TextStyle(
            fontSize: 30,
            fontWeight: FontWeight.w600,
            color: Color(0xFF13343B),
          ),
          titleLarge: TextStyle(
            fontSize: 20,
            fontWeight: FontWeight.w600,
            color: Color(0xFF13343B),
          ),
          bodyLarge: TextStyle(fontSize: 16, color: Color(0xFF13343B)),
          bodyMedium: TextStyle(fontSize: 14, color: Color(0xFF626C71)),
        ),
      ),
      home: initialScreen,
    );
  }
}
