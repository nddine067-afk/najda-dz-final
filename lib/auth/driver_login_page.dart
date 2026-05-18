 import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../driver_home_page.dart';
import 'driver_pending_approval_page.dart';
import 'driver_register_page.dart';
import 'role_page.dart';

class DriverLoginPage extends StatefulWidget {
  const DriverLoginPage({super.key});

  @override
  State<DriverLoginPage> createState() => _DriverLoginPageState();
}

class _DriverLoginPageState extends State<DriverLoginPage> {
  final GlobalKey<FormState> _formKey = GlobalKey<FormState>();

  final TextEditingController usernameController = TextEditingController();
  final TextEditingController passwordController = TextEditingController();

  bool _isLoading = false;
  bool _hidePassword = true;
  

  Map<String, dynamic>? _rememberedDriver;
  bool _isLoadingRememberedDriver = true;

  @override
  void initState() {
    super.initState();
    _loadRememberedDriver();
  }
Future<void> _goToLastApplicationStatus() async {
  try {
    final prefs = await SharedPreferences.getInstance();
    final uid = prefs.getString('last_driver_application_uid') ?? '';

    if (uid.trim().isEmpty) {
      _showError('No recent driver application found');
      return;
    }

    if (!mounted) return;

    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => DriverPendingApprovalPage(driverUid: uid),
      ),
    );
  } catch (e) {
    _showError('Failed to open application status');
  }
}
  Future<void> _loadRememberedDriver() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString('remembered_driver');

      if (!mounted) return;

      if (raw != null && raw.isNotEmpty) {
        setState(() {
          _rememberedDriver = json.decode(raw) as Map<String, dynamic>;
          _isLoadingRememberedDriver = false;
        });
      } else {
        setState(() {
          _rememberedDriver = null;
          _isLoadingRememberedDriver = false;
        });
      }
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _rememberedDriver = null;
        _isLoadingRememberedDriver = false;
      });
    }
  }

  Future<void> _saveRememberedDriver(Map<String, dynamic> driverData) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('remembered_driver', json.encode(driverData));
  }

  Future<void> _clearRememberedDriver() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove('remembered_driver');

    if (!mounted) return;
    setState(() {
      _rememberedDriver = null;
    });
  }

  

  Future<void> _login() async {
    if (!_formKey.currentState!.validate()) return;

    setState(() {
      _isLoading = true;
    });

    try {
      final username = usernameController.text.trim().toLowerCase();

      final query = await FirebaseFirestore.instance
          .collection('users')
          .where('username', isEqualTo: username)
          .limit(1)
          .get();

      if (query.docs.isEmpty) {
        throw Exception('Username not found');
      }

      final userData = query.docs.first.data();
      final email = userData['email'];

      final credential = await FirebaseAuth.instance.signInWithEmailAndPassword(
        email: email,
        password: passwordController.text.trim(),
      );

      final uid = credential.user!.uid;

      final doc = await FirebaseFirestore.instance
          .collection('users')
          .doc(uid)
          .get();

      if (!doc.exists) {
        throw Exception('Driver profile not found');
      }

      final data = doc.data()!;
      final role = data['role'] ?? '';
      final approvalStatus = (data['approvalStatus'] ?? 'pending').toString();

      if (role != 'driver') {
        throw Exception('This account is not a driver account');
      }

      await _saveRememberedDriver({
        'uid': uid,
        'fullName': (data['fullName'] ?? '').toString(),
        'username': (data['username'] ?? '').toString(),
        'truckPhotoUrl': (data['truckPhotoUrl'] ?? '').toString(),
        'phone': (data['phone'] ?? '').toString(),
        'wilaya': (data['wilaya'] ?? '').toString(),
        'email': (data['email'] ?? '').toString(),
        'approvalStatus': approvalStatus,
      });

      if (!mounted) return;

      Navigator.pushAndRemoveUntil(
        context,
        MaterialPageRoute(
          builder: (_) => approvalStatus == 'approved'
              ? const DriverHomePage()
              : DriverPendingApprovalPage(driverUid: uid),
        ),
        (_) => false,
      );
    } on FirebaseAuthException catch (e) {
      String message = 'Login failed';

      if (e.code == 'wrong-password' || e.code == 'invalid-credential') {
        message = 'Incorrect password';
      } else if (e.code == 'user-not-found') {
        message = 'Account not found';
      }

      _showError(message);
    } catch (e) {
      _showError(e.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) {
        setState(() {
          _isLoading = false;
        });
      }
    }
  }

  Future<void> _showSavedDriverLoginSheet() async {
    if (_rememberedDriver == null) return;

    final result = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
      ),
      builder: (sheetContext) {
        final passwordOnlyController = TextEditingController();
        bool hidePassword = true;
        bool isSubmitting = false;

        return StatefulBuilder(
          builder: (context, setModalState) {
            final fullName =
                (_rememberedDriver!['fullName'] ?? 'Driver').toString();
            final username = (_rememberedDriver!['username'] ?? '').toString();
            final truckPhotoUrl =
                (_rememberedDriver!['truckPhotoUrl'] ?? '').toString();
            final wilaya = (_rememberedDriver!['wilaya'] ?? '').toString();

            Future<void> loginWithSavedAccount() async {
              final password = passwordOnlyController.text.trim();

              if (password.isEmpty) {
                if (!sheetContext.mounted) return;
                ScaffoldMessenger.of(sheetContext).showSnackBar(
                  const SnackBar(content: Text('Enter password')),
                );
                return;
              }

              setModalState(() {
                isSubmitting = true;
              });

              try {
                final query = await FirebaseFirestore.instance
                    .collection('users')
                    .where('username', isEqualTo: username.toLowerCase())
                    .limit(1)
                    .get();

                if (query.docs.isEmpty) {
                  throw Exception('Saved account not found');
                }

                final userData = query.docs.first.data();
                final email = userData['email'];

                final credential =
                    await FirebaseAuth.instance.signInWithEmailAndPassword(
                  email: email,
                  password: password,
                );

                final uid = credential.user!.uid;

                final doc = await FirebaseFirestore.instance
                    .collection('users')
                    .doc(uid)
                    .get();

                if (!doc.exists) {
                  throw Exception('Driver profile not found');
                }

                final data = doc.data()!;
                final role = data['role'] ?? '';
                final approvalStatus =
                    (data['approvalStatus'] ?? 'pending').toString();

                if (role != 'driver') {
                  throw Exception('This account is not a driver account');
                }

                await _saveRememberedDriver({
                  'uid': uid,
                  'fullName': (data['fullName'] ?? '').toString(),
                  'username': (data['username'] ?? '').toString(),
                  'truckPhotoUrl': (data['truckPhotoUrl'] ?? '').toString(),
                  'phone': (data['phone'] ?? '').toString(),
                  'wilaya': (data['wilaya'] ?? '').toString(),
                  'email': (data['email'] ?? '').toString(),
                  'approvalStatus': approvalStatus,
                });

                if (!sheetContext.mounted) return;
                Navigator.pop(sheetContext, '$approvalStatus|$uid');
              } on FirebaseAuthException catch (e) {
                String message = 'Login failed';

                if (e.code == 'wrong-password' ||
                    e.code == 'invalid-credential') {
                  message = 'Incorrect password';
                }

                if (!sheetContext.mounted) return;
                ScaffoldMessenger.of(sheetContext).showSnackBar(
                  SnackBar(content: Text(message)),
                );
              } catch (e) {
                if (!sheetContext.mounted) return;
                ScaffoldMessenger.of(sheetContext).showSnackBar(
                  SnackBar(
                    content: Text(
                      e.toString().replaceFirst('Exception: ', ''),
                    ),
                  ),
                );
              } finally {
                if (sheetContext.mounted) {
                  setModalState(() {
                    isSubmitting = false;
                  });
                }
              }
            }

            return Padding(
              padding: EdgeInsets.only(
                left: 20,
                right: 20,
                top: 16,
                bottom: MediaQuery.of(context).viewInsets.bottom + 20,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 46,
                    height: 5,
                    decoration: BoxDecoration(
                      color: Colors.grey.shade300,
                      borderRadius: BorderRadius.circular(20),
                    ),
                  ),
                  const SizedBox(height: 18),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(18),
                    child: truckPhotoUrl.isNotEmpty
                        ? Image.network(
                            truckPhotoUrl,
                            width: 74,
                            height: 74,
                            fit: BoxFit.cover,
                            errorBuilder: (context, error, stackTrace) =>
                                Container(
                              width: 74,
                              height: 74,
                              color: Colors.grey.shade200,
                              child: const Icon(Icons.person, size: 34),
                            ),
                          )
                        : Container(
                            width: 74,
                            height: 74,
                            color: Colors.grey.shade200,
                            child: const Icon(Icons.person, size: 34),
                          ),
                  ),
                  const SizedBox(height: 14),
                  Text(
                    fullName,
                    style: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '@$username',
                    style: TextStyle(
                      color: Colors.grey.shade700,
                      fontSize: 13.5,
                    ),
                  ),
                  if (wilaya.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Text(
                      wilaya,
                      style: const TextStyle(
                        color: Colors.deepPurple,
                        fontWeight: FontWeight.w600,
                        fontSize: 13,
                      ),
                    ),
                  ],
                  const SizedBox(height: 18),
                  TextField(
                    controller: passwordOnlyController,
                    obscureText: hidePassword,
                    decoration: InputDecoration(
                      labelText: 'Password',
                      prefixIcon: const Icon(Icons.lock_outline),
                      suffixIcon: IconButton(
                        onPressed: () {
                          setModalState(() {
                            hidePassword = !hidePassword;
                          });
                        },
                        icon: Icon(
                          hidePassword
                              ? Icons.visibility_off
                              : Icons.visibility,
                        ),
                      ),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(16),
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(16),
                        borderSide: BorderSide(color: Colors.grey.shade300),
                      ),
                      focusedBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(16),
                        borderSide: const BorderSide(
                          color: Colors.deepPurple,
                          width: 1.5,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  SizedBox(
                    width: double.infinity,
                    height: 52,
                    child: ElevatedButton(
                      onPressed: isSubmitting ? null : loginWithSavedAccount,
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Colors.deepPurple,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(16),
                        ),
                      ),
                      child: isSubmitting
                          ? const SizedBox(
                              width: 22,
                              height: 22,
                              child: CircularProgressIndicator(
                                strokeWidth: 2.2,
                                valueColor: AlwaysStoppedAnimation<Color>(
                                  Colors.white,
                                ),
                              ),
                            )
                          : const Text(
                              'Continue with saved account',
                              style: TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                    ),
                  ),
                ],
              ),
            );
          },
        );
      },
    );

    if (!mounted || result == null) return;

    final parts = result.split('|');
    final approvalStatus = parts.isNotEmpty ? parts.first : 'pending';
    final uid = parts.length > 1 ? parts[1] : '';

    if (!mounted) return;

    Navigator.pushAndRemoveUntil(
      context,
      MaterialPageRoute(
        builder: (_) => approvalStatus == 'approved'
            ? const DriverHomePage()
            : DriverPendingApprovalPage(driverUid: uid.isEmpty ? null : uid),
      ),
      (_) => false,
    );
  }

  void _showError(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message)),
    );
  }

  void _goToRegister() {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => const DriverRegisterPage(),
      ),
    );
  }

  InputDecoration _decoration(
    String label,
    IconData icon, {
    Widget? suffixIcon,
  }) {
    return InputDecoration(
      labelText: label,
      prefixIcon: Icon(icon),
      suffixIcon: suffixIcon,
      filled: true,
      fillColor: Colors.grey.shade50,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: BorderSide(color: Colors.grey.shade300),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: const BorderSide(
          color: Colors.deepPurple,
          width: 1.5,
        ),
      ),
    );
  }

  Widget _buildRememberedDriverCard() {
    if (_rememberedDriver == null) {
      return const SizedBox.shrink();
    }

    final fullName = (_rememberedDriver!['fullName'] ?? '').toString();
    final username = (_rememberedDriver!['username'] ?? '').toString();
    final truckPhotoUrl = (_rememberedDriver!['truckPhotoUrl'] ?? '').toString();
    final wilaya = (_rememberedDriver!['wilaya'] ?? '').toString();

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(22),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.045),
            blurRadius: 14,
            offset: const Offset(0, 4),
          ),
        ],
        border: Border.all(color: Colors.grey.shade200),
      ),
      child: Row(
        children: [
          InkWell(
            onTap: _showSavedDriverLoginSheet,
            borderRadius: BorderRadius.circular(16),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(16),
              child: truckPhotoUrl.isNotEmpty
                  ? Image.network(
                      truckPhotoUrl,
                      width: 64,
                      height: 64,
                      fit: BoxFit.cover,
                      errorBuilder: (context, error, stackTrace) => Container(
                        width: 64,
                        height: 64,
                        color: Colors.grey.shade200,
                        child: const Icon(Icons.person),
                      ),
                    )
                  : Container(
                      width: 64,
                      height: 64,
                      color: Colors.grey.shade200,
                      child: const Icon(Icons.person),
                    ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: InkWell(
              onTap: _showSavedDriverLoginSheet,
              borderRadius: BorderRadius.circular(16),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      fullName.isEmpty ? 'Driver' : fullName,
                      style: const TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 16,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '@$username',
                      style: TextStyle(
                        color: Colors.grey.shade700,
                        fontSize: 13,
                      ),
                    ),
                    if (wilaya.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Text(
                        wilaya,
                        style: const TextStyle(
                          color: Colors.deepPurple,
                          fontSize: 12.8,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(width: 8),
          Column(
            children: [
              IconButton(
                tooltip: 'Use saved account',
                onPressed: _showSavedDriverLoginSheet,
                style: IconButton.styleFrom(
                  backgroundColor: Colors.deepPurple.withValues(alpha: 0.08),
                ),
                icon: const Icon(
                  Icons.login_rounded,
                  color: Colors.deepPurple,
                ),
              ),
              const SizedBox(height: 8),
              IconButton(
                tooltip: 'Remove account',
                onPressed: _clearRememberedDriver,
                style: IconButton.styleFrom(
                  backgroundColor: Colors.grey.shade100,
                ),
                icon: const Icon(Icons.close_rounded),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildHeaderCard() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(22),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Colors.deepPurple, Colors.purple],
        ),
        borderRadius: BorderRadius.circular(28),
        boxShadow: [
          BoxShadow(
            color: Colors.deepPurple.withValues(alpha: 0.18),
            blurRadius: 18,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: const Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Driver Login',
            style: TextStyle(
              color: Colors.white,
              fontSize: 26,
              fontWeight: FontWeight.w800,
            ),
          ),
          SizedBox(height: 8),
          Text(
            'Access your driver account, check approval status, and continue your missions quickly.',
            style: TextStyle(
              color: Colors.white70,
              fontSize: 14,
              height: 1.35,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSectionLabel(String title, String subtitle) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: const TextStyle(
            fontSize: 17,
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          subtitle,
          style: TextStyle(
            color: Colors.grey.shade700,
            fontSize: 13,
            height: 1.35,
          ),
        ),
      ],
    );
  }

  Widget _buildStatusCard() {
    final savedName = (_rememberedDriver?['fullName'] ?? '').toString();
    final savedUsername = (_rememberedDriver?['username'] ?? '').toString();
    final hasSavedDriver = _rememberedDriver != null;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: Colors.grey.shade200),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.04),
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: Colors.deepPurple.withValues(alpha: 0.10),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: const Icon(
                  Icons.hourglass_top_rounded,
                  color: Colors.deepPurple,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _buildSectionLabel(
                  'Application Status',
                  hasSavedDriver
                      ? 'Check the approval result of your saved driver account.'
                      : 'Enter your username or use a saved account to check your application result.',
                ),
              ),
            ],
          ),
          if (hasSavedDriver) ...[
            const SizedBox(height: 14),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: Colors.deepPurple.withValues(alpha: 0.05),
                borderRadius: BorderRadius.circular(18),
                border: Border.all(
                  color: Colors.deepPurple.withValues(alpha: 0.10),
                ),
              ),
              child: Row(
                children: [
                  const Icon(
                    Icons.verified_user_outlined,
                    color: Colors.deepPurple,
                    size: 18,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      savedName.isNotEmpty
                          ? '$savedName  •  @$savedUsername'
                          : '@$savedUsername',
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        color: Colors.deepPurple,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 14),
          SizedBox(
            width: double.infinity,
            height: 52,
            child: OutlinedButton.icon(
             onPressed: _goToLastApplicationStatus,
icon: const Icon(Icons.travel_explore_rounded),
              label: Text(
                hasSavedDriver ? 'Check saved account status' : 'Check application status',
              ),
              style: OutlinedButton.styleFrom(
                foregroundColor: Colors.deepPurple,
                side: BorderSide(color: Colors.deepPurple.withValues(alpha: 0.30)),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  @override
  void dispose() {
    usernameController.dispose();
    passwordController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.grey.shade100,
      appBar: AppBar(
        backgroundColor: Colors.grey.shade100,
        foregroundColor: Colors.black87,
        elevation: 0,
        centerTitle: true,
        title: const Text(
          'Driver Login',
          style: TextStyle(
            fontWeight: FontWeight.w800,
            fontSize: 20,
          ),
        ),
        leading: Padding(
          padding: const EdgeInsets.only(left: 10),
          child: IconButton(
            style: IconButton.styleFrom(
              backgroundColor: Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
            ),
            icon: const Icon(
              Icons.arrow_back_ios_new_rounded,
              size: 18,
            ),
            onPressed: () {
              Navigator.pushReplacement(
                context,
                MaterialPageRoute(
                  builder: (_) => const RolePage(),
                ),
              );
            },
          ),
        ),
      ),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Center(
            child: SingleChildScrollView(
              child: Column(
                children: [
                  _buildHeaderCard(),
                  const SizedBox(height: 18),
                  if (_isLoadingRememberedDriver)
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 12),
                      child: CircularProgressIndicator(),
                    )
                  else if (_rememberedDriver != null) ...[
                    _buildRememberedDriverCard(),
                    const SizedBox(height: 14),
                  ],
                  _buildStatusCard(),
                  const SizedBox(height: 18),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(22),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(24),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.04),
                          blurRadius: 12,
                          offset: const Offset(0, 4),
                        ),
                      ],
                    ),
                    child: Form(
                      key: _formKey,
                      child: Column(
                        children: [
                          const Text(
                            'Login with username',
                            style: TextStyle(
                              fontSize: 22,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          const SizedBox(height: 20),
                          TextFormField(
                            controller: usernameController,
                            decoration: _decoration(
                              'Username',
                              Icons.person_outline,
                            ),
                            validator: (value) {
                              if (value == null || value.trim().isEmpty) {
                                return 'Enter username';
                              }
                              return null;
                            },
                          ),
                          const SizedBox(height: 16),
                          TextFormField(
                            controller: passwordController,
                            obscureText: _hidePassword,
                            decoration: _decoration(
                              'Password',
                              Icons.lock_outline,
                              suffixIcon: IconButton(
                                icon: Icon(
                                  _hidePassword
                                      ? Icons.visibility_off
                                      : Icons.visibility,
                                ),
                                onPressed: () {
                                  setState(() {
                                    _hidePassword = !_hidePassword;
                                  });
                                },
                              ),
                            ),
                            validator: (value) {
                              if (value == null || value.trim().isEmpty) {
                                return 'Enter password';
                              }
                              return null;
                            },
                          ),
                          const SizedBox(height: 22),
                          SizedBox(
                            width: double.infinity,
                            height: 54,
                            child: ElevatedButton(
                              onPressed: _isLoading ? null : _login,
                              style: ElevatedButton.styleFrom(
                                backgroundColor: Colors.deepPurple,
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(18),
                                ),
                              ),
                              child: _isLoading
                                  ? const SizedBox(
                                      width: 24,
                                      height: 24,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2.2,
                                        valueColor: AlwaysStoppedAnimation<Color>(
                                          Colors.white,
                                        ),
                                      ),
                                    )
                                  : const Text(
                                      'Login',
                                      style: TextStyle(
                                        color: Colors.white,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                            ),
                          ),
                          const SizedBox(height: 14),
                          TextButton(
                            onPressed: _goToRegister,
                            child: const Text('Create Driver Account'),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}