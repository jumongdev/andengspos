import 'dart:async';
import 'package:flutter/material.dart';
import 'package:drift/drift.dart' as drift;
import '../../main.dart';
import '../../core/app_colors.dart';
import '../../services/session_service.dart';
import '../../services/local_db.dart';
import '../../services/sync_service.dart';
import 'package:flutter/services.dart';

class LoginPage extends StatefulWidget {
  const LoginPage({super.key});

  @override
  State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage> {
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  bool _isLoading = false;
  bool _isPinMode = true; // Default to fast PIN login for daily use
  String _enteredPin = "";

  // --- LOCAL PIN AUTHENTICATION ---
  // Queries the local Windows database for instant, offline login
  Future<void> _handlePinLogin(String pin) async {
    setState(() => _isLoading = true);
    try {
      // 1. Query local SQLite for the PIN
      final staff = await (localDb.select(localDb.localStaff)
        ..where((t) => t.pin.equals(pin) & t.isActive.equals(true)))
          .getSingleOrNull();

      if (staff != null) {
        // 2. Start the local session.
        // IMPORTANT: Ensure startLocalSession sets SessionService.shiftStartTime = DateTime.now()
        SessionService.startLocalSession(
          id: staff.id,
          name: staff.fullName,
          sId: staff.storeId,
        );

        // 3. Refresh product catalog in background
        unawaited(SyncService.syncAll());

        // 4. Navigate to the POS
        if (mounted) Navigator.pushReplacementNamed(context, '/pos');
      } else {
        throw 'Invalid Staff PIN. Please try again.';
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(e.toString()),
            backgroundColor: Colors.redAccent,
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
      setState(() => _enteredPin = ""); // Reset dots on error
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  // --- CLOUD AUTHENTICATION (Initial Setup) ---
  // Used for first-time setup or to re-sync staff data from Supabase
  Future<void> _signIn() async {
    if (_emailController.text.isEmpty || _passwordController.text.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text("Please fill in all fields")),
      );
      return;
    }

    setState(() => _isLoading = true);
    try {
      final response = await supabase.auth.signInWithPassword(
        email: _emailController.text.trim(),
        password: _passwordController.text.trim(),
      );

      if (response.user != null) {
        final userData = await supabase.from('profiles').select('''
              full_name,
              staff_assignments (store_id, stores (name))
            ''').eq('id', response.user!.id).maybeSingle();

        if (userData != null && userData['staff_assignments'] != null) {
          final rawData = userData['staff_assignments'];
          Map<String, dynamic>? assignment;

          if (rawData is List && rawData.isNotEmpty) {
            assignment = rawData.first as Map<String, dynamic>;
          } else if (rawData is Map) {
            assignment = rawData as Map<String, dynamic>;
          }

          if (assignment != null) {
            // Update Session Service with Admin login data
            SessionService.storeId = assignment['store_id'].toString();
            SessionService.cashierName = userData['full_name'] ?? 'Cashier';
            SessionService.storeName = assignment['stores']?['name'] ?? 'Unknown Store';
            SessionService.shiftStartTime = DateTime.now(); // Ensure start time is set

            // Initial deep sync to populate the local database
            await SyncService.syncAll();

            if (mounted) Navigator.pushReplacementNamed(context, '/pos');
            return;
          }
        }
        await supabase.auth.signOut();
        throw 'No store assignment found. Contact Admin.';
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.toString()), backgroundColor: Colors.redAccent),
        );
      }
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Focus(
      autofocus: true,
      onKeyEvent: (node, event) {
        if (event is KeyDownEvent && _isPinMode && !_isLoading) {
          final key = event.logicalKey;

          final String? digit = _getDigitFromKey(key);
          if (digit != null && _enteredPin.length < 4) {
            setState(() => _enteredPin += digit);
            if (_enteredPin.length == 4) _handlePinLogin(_enteredPin);
            return KeyEventResult.handled;
          }

          if (key == LogicalKeyboardKey.backspace && _enteredPin.isNotEmpty) {
            setState(() => _enteredPin = _enteredPin.substring(0, _enteredPin.length - 1));
            return KeyEventResult.handled;
          }
        }
        return KeyEventResult.ignored;
      },
      child: Scaffold(
        backgroundColor: const Color(0xFF0F172A),
        body: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(vertical: 20),
            child: Container(
              width: 350,
              padding: const EdgeInsets.all(25),
              decoration: BoxDecoration(
                color: AppColors.cardBackground,
                borderRadius: BorderRadius.circular(24),
                border: Border.all(color: Colors.white10),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Image.asset('assets/images/jumong_logo.png', height: 140, fit: BoxFit.contain),
                  const SizedBox(height: 30),

                  if (_isPinMode) ...[
                    const Text("ENTER STAFF PIN",
                        style: TextStyle(color: Colors.white70, fontSize: 16, fontWeight: FontWeight.bold)),
                    const SizedBox(height: 16),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: List.generate(4, (i) => Container(
                        margin: const EdgeInsets.symmetric(horizontal: 8),
                        width: 15, height: 15,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: i < _enteredPin.length ? AppColors.primary : Colors.white.withOpacity(0.1),
                        ),
                      )),
                    ),
                    const SizedBox(height: 24),
                    _buildPinPad(),
                  ] else ...[
                    TextField(
                      controller: _emailController,
                      style: const TextStyle(color: Colors.white),
                      decoration: const InputDecoration(
                        labelText: 'Admin Email',
                        prefixIcon: Icon(Icons.email_outlined),
                      ),
                    ),
                    const SizedBox(height: 16),
                    TextField(
                      controller: _passwordController,
                      obscureText: true,
                      style: const TextStyle(color: Colors.white),
                      decoration: const InputDecoration(
                        labelText: 'Password',
                        prefixIcon: Icon(Icons.lock_outline),
                      ),
                    ),
                    const SizedBox(height: 24),
                    SizedBox(
                      width: double.infinity,
                      height: 54,
                      child: ElevatedButton(
                        onPressed: _isLoading ? null : _signIn,
                        style: ElevatedButton.styleFrom(backgroundColor: AppColors.primary),
                        child: _isLoading
                            ? const CircularProgressIndicator(color: Colors.white)
                            : const Text("INITIALIZE CLOUD SYNC",
                            style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
                      ),
                    ),
                  ],

                  const SizedBox(height: 16),
                  TextButton(
                    onPressed: () => setState(() {
                      _isPinMode = !_isPinMode;
                      _enteredPin = "";
                    }),
                    child: Text(
                      _isPinMode ? "Switch to Admin Login" : "Switch to Staff PIN Login",
                      style: const TextStyle(color: Colors.white38),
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

  String? _getDigitFromKey(LogicalKeyboardKey key) {
    if (key == LogicalKeyboardKey.digit0 || key == LogicalKeyboardKey.numpad0) return "0";
    if (key == LogicalKeyboardKey.digit1 || key == LogicalKeyboardKey.numpad1) return "1";
    if (key == LogicalKeyboardKey.digit2 || key == LogicalKeyboardKey.numpad2) return "2";
    if (key == LogicalKeyboardKey.digit3 || key == LogicalKeyboardKey.numpad3) return "3";
    if (key == LogicalKeyboardKey.digit4 || key == LogicalKeyboardKey.numpad4) return "4";
    if (key == LogicalKeyboardKey.digit5 || key == LogicalKeyboardKey.numpad5) return "5";
    if (key == LogicalKeyboardKey.digit6 || key == LogicalKeyboardKey.numpad6) return "6";
    if (key == LogicalKeyboardKey.digit7 || key == LogicalKeyboardKey.numpad7) return "7";
    if (key == LogicalKeyboardKey.digit8 || key == LogicalKeyboardKey.numpad8) return "8";
    if (key == LogicalKeyboardKey.digit9 || key == LogicalKeyboardKey.numpad9) return "9";
    return null;
  }

  Widget _buildPinPad() {
    return GridView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 3,
        crossAxisSpacing: 10,
        mainAxisSpacing: 10,
      ),
      itemCount: 12,
      itemBuilder: (context, i) {
        String label = "";
        if (i < 9) label = "${i + 1}";
        if (i == 10) label = "0";

        if (i == 9) {
          return IconButton(
            onPressed: () => setState(() {
              if (_enteredPin.isNotEmpty) {
                _enteredPin = _enteredPin.substring(0, _enteredPin.length - 1);
              }
            }),
            icon: const Icon(Icons.backspace_outlined, color: Colors.white30),
          );
        }
        if (i == 11) {
          return IconButton(
            onPressed: () => setState(() => _enteredPin = ""),
            icon: const Icon(Icons.clear_all, color: Colors.redAccent),
          );
        }

        return ElevatedButton(
          style: ElevatedButton.styleFrom(
            backgroundColor: Colors.white.withOpacity(0.05),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          ),
          onPressed: _isLoading ? null : () {
            if (_enteredPin.length < 4) {
              setState(() => _enteredPin += label);
              if (_enteredPin.length == 4) _handlePinLogin(_enteredPin);
            }
          },
          child: Text(label, style: const TextStyle(fontSize: 22, color: Colors.white)),
        );
      },
    );
  }
}