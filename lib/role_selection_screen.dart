import 'package:flutter/material.dart';
import 'student_login_screen.dart';
import 'vendor_login_screen.dart';
import 'admin_login_screen.dart';

class RoleSelectionScreen extends StatelessWidget {
  const RoleSelectionScreen({super.key});

  // Replicating your CSS theme colors
  static const Color studentColor = Color(0xFF3B82F6);
  static const Color vendorColor = Color(0xFF10B981);
  static const Color adminColor = Color(0xFF8B5CF6);

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        // Center makes sure everything stays in the middle of a wide web screen
        child: Center(
          // SingleChildScrollView makes the screen scrollable if it gets too short
          child: SingleChildScrollView(
            child: ConstrainedBox(
              // Prevents the cards from stretching infinitely on desktop browsers
              constraints: const BoxConstraints(maxWidth: 600),
              child: Padding(
                padding: const EdgeInsets.all(24.0),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // Header Section
                    const Text(
                      '🎓 Campus Wallet',
                      style: TextStyle(
                        fontSize: 32,
                        fontWeight: FontWeight.bold,
                      ),
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Select your role to continue',
                      style: Theme.of(
                        context,
                      ).textTheme.bodyMedium?.copyWith(fontSize: 18),
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 48),

                    // Student Role Card
                    RoleCard(
                      icon: '👨‍🎓',
                      title: 'Student',
                      subtitle: 'Access your wallet & make payments',
                      themeColor: studentColor,
                      onTap: () {
                        Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (context) => const StudentLoginScreen(),
                          ),
                        );
                      },
                    ),
                    const SizedBox(height: 16),

                    // Vendor Role Card
                    RoleCard(
                      icon: '🏪',
                      title: 'Vendor',
                      subtitle: 'Receive payments & manage sales',
                      themeColor: vendorColor,
                      onTap: () {
                        Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (context) => const VendorLoginScreen(),
                          ),
                        );
                      },
                    ),
                    const SizedBox(height: 16),

                    // Admin Role Card (Fixed the duplication error here)
                    RoleCard(
                      icon: '👨‍💼',
                      title: 'Admin',
                      subtitle: 'Manage system & users',
                      themeColor: adminColor,
                      onTap: () {
                        Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (context) => const AdminLoginScreen(),
                          ),
                        );
                      },
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// Custom Widget to mimic your CSS .role-card
class RoleCard extends StatelessWidget {
  final String icon;
  final String title;
  final String subtitle;
  final Color themeColor;
  final VoidCallback onTap;

  const RoleCard({
    super.key,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.themeColor,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: Container(
        padding: const EdgeInsets.all(24),
        decoration: BoxDecoration(
          color: Theme.of(context).colorScheme.surface,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: themeColor, width: 2),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withOpacity(0.05),
              blurRadius: 10,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: Column(
          children: [
            Text(icon, style: const TextStyle(fontSize: 48)),
            const SizedBox(height: 12),
            Text(title, style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 4),
            Text(
              subtitle,
              style: Theme.of(context).textTheme.bodyMedium,
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }
}
