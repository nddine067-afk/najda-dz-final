import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../client_map_page.dart';
import 'driver_login_page.dart';
import 'support_page.dart';

class RolePage extends StatefulWidget {
  const RolePage({super.key});

  @override
  State<RolePage> createState() => _RolePageState();
}

class _RolePageState extends State<RolePage> {
  bool _loadingClient = false;

  static const Color _primary1 = Color(0xFF5B2EFF);
  static const Color _primary2 = Color(0xFFA020F0);
  static const Color _bg = Color(0xFFF8F7FC);
  

  Future<void> _continueAsClient() async {
    setState(() {
      _loadingClient = true;
    });

    try {
      final auth = FirebaseAuth.instance;

      if (auth.currentUser == null) {
        await auth.signInAnonymously();
      }

      if (!mounted) return;

      Navigator.pushReplacement(
        context,
        MaterialPageRoute(builder: (_) => const ClientMapPage()),
      );
    } catch (e) {
      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Client access failed: $e')),
      );
    } finally {
      if (mounted) {
        setState(() {
          _loadingClient = false;
        });
      }
    }
  }

  void _goToDriverLogin() {
    Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => const DriverLoginPage()),
    );
  }

  void _goToSupport() {
    Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => const SupportPage()),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _bg,
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            return Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 18),
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    maxWidth: 430,
                    minHeight: constraints.maxHeight - 36,
                  ),
                  child: IntrinsicHeight(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        const SizedBox(height: 120),

                        // Logo كبير ومندمج مع الخلفية
                        Image.asset(
                          'assets/images/najda_wheels.png',
                          width: 370,
                          fit: BoxFit.contain,
                        ),

                        const Spacer(),

                        // زر العميل
                        SizedBox(
                          width: 300,
                          height: 75,
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              gradient: const LinearGradient(
                                colors: [_primary1, _primary2],
                                begin: Alignment.centerLeft,
                                end: Alignment.centerRight,
                              ),
                              borderRadius: BorderRadius.circular(20),
                              boxShadow: [
                                BoxShadow(
                                  color: _primary1.withValues(alpha: 0.22),
                                  blurRadius: 20,
                                  offset: const Offset(0, 10),
                                ),
                              ],
                            ),
                            child: ElevatedButton(
                              onPressed: _loadingClient ? null : _continueAsClient,
                              style: ElevatedButton.styleFrom(
                                backgroundColor: Colors.transparent,
                                disabledBackgroundColor: Colors.transparent,
                                shadowColor: Colors.transparent,
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(20),
                                ),
                              ),
                              child: _loadingClient
                                  ? const SizedBox(
                                      width: 22,
                                      height: 22,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2.3,
                                        valueColor:
                                            AlwaysStoppedAnimation<Color>(
                                          Colors.white,
                                        ),
                                      ),
                                    )
                                  : const Row(
                                      mainAxisAlignment:
                                          MainAxisAlignment.center,
                                      children: [
                                        Icon(
                                          Icons.person_rounded,
                                          color: Colors.white,
                                          size: 20,
                                        ),
                                        SizedBox(width: 10),
                                        Text(
                                          'Continue as Client',
                                          style: TextStyle(
                                            color: Colors.white,
                                            fontWeight: FontWeight.w800,
                                            fontSize: 16.5,
                                            letterSpacing: 0.1,
                                          ),
                                        ),
                                      ],
                                    ),
                            ),
                          ),
                        ),

                        const SizedBox(height: 14),

                        // زر السائق
                        SizedBox(
                          width: 300,
                          height: 73,
                          child: OutlinedButton.icon(
                            onPressed: _goToDriverLogin,
                            icon: const Icon(
                              Icons.local_shipping_outlined,
                              color: _primary1,
                              size: 20,
                            ),
                            label: const Text(
                              'Driver Login',
                              style: TextStyle(
                                color: _primary1,
                                fontWeight: FontWeight.w800,
                                fontSize: 16.2,
                              ),
                            ),
                            style: OutlinedButton.styleFrom(
                              backgroundColor: Colors.white,
                              side: BorderSide(
                                color: _primary1.withValues(alpha: 0.20),
                                width: 1.4,
                              ),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(20),
                              ),
                            ),
                          ),
                        ),

                        const SizedBox(height: 14),

                        // زر الدعم
                        SizedBox(
                          width: 300,
                          height: 71,
                          child: TextButton.icon(
                            onPressed: _goToSupport,
                            icon: const Icon(
                              Icons.support_agent_rounded,
                              color: _primary1,
                              size: 20,
                            ),
                            label: const Text(
                              'Technical Support',
                              style: TextStyle(
                                color: _primary1,
                                fontWeight: FontWeight.w700,
                                fontSize: 15.8,
                              ),
                            ),
                            style: TextButton.styleFrom(
                              backgroundColor: Colors.white,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(20),
                              ),
                            ),
                          ),
                        ),

                        const SizedBox(height: 26),

                        // بطاقات تعريفية وليست أزرار
                        const SizedBox(height: 26),

Row(
  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
  children: const [
    Expanded(
      child: _InfoCard(
        icon: Icons.flash_on_rounded,
        title: 'Fast Request',
        subtitle: '',
      ),
    ),
    SizedBox(width: 10),
    Expanded(
      child: _InfoCard(
        icon: Icons.location_on_outlined,
        title: 'Live Tracking',
        subtitle: '',
      ),
    ),
    SizedBox(width: 10),
    Expanded(
      child: _InfoCard(
        icon: Icons.verified_user_outlined,
        title: 'Trusted Drivers',
        subtitle: '',
      ),
    ),
  ],
),

                        const SizedBox(height: 10),
                      ],
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

class _InfoCard extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;

  const _InfoCard({
    required this.icon,
    required this.title,
    required this.subtitle,
  });

  static const Color _primary1 = Color(0xFF5B2EFF);
  static const Color _titleColor = Color(0xFF2A2A3D);

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Container(
          width: 52,
          height: 52,
          decoration: BoxDecoration(
            color: Colors.white,
            shape: BoxShape.circle,
            border: Border.all(
              color: _primary1.withValues(alpha: 0.10),
              width: 1,
            ),
          ),
          child: Icon(
            icon,
            color: _primary1,
            size: 23,
          ),
        ),
        const SizedBox(height: 8),
        Text(
          title,
          textAlign: TextAlign.center,
          style: const TextStyle(
            color: _titleColor,
            fontSize: 12.3,
            fontWeight: FontWeight.w700,
            height: 1.2,
          ),
        ),
      ],
    );
  }
}