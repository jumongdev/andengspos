import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../services/session_service.dart';
import '../services/sync_service.dart';
import '../core/app_colors.dart';

class TopNavBar extends StatefulWidget {
  final String activeRoute;

  const TopNavBar({super.key, required this.activeRoute});

  @override
  State<TopNavBar> createState() => _TopNavBarState();
}

class _TopNavBarState extends State<TopNavBar> {
  bool _isSyncing = false;

  // Logic to trigger the full local database sync
  Future<void> _handleManualSync() async {
    if (_isSyncing) return;

    setState(() => _isSyncing = true);

    try {
      // Now syncs: Products, Price Rules, Staff, and Customers
      await SyncService.syncAll();

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text("All POS data (Catalog, Staff, & Customers) updated!"),
            backgroundColor: Colors.green,
            duration: Duration(seconds: 2),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text("Sync failed: $e"),
            backgroundColor: Colors.red,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isSyncing = false);
    }
  }

  // UPDATED LOGOUT LOGIC: Clears RAM and Disk persistence
  Future<void> _handleLogout() async {
    try {
      // 1. Sign out from Supabase (Cloud)
      await Supabase.instance.client.auth.signOut();

      // 2. Clear the Session Service (RAM + SharedPreferences)
      await SessionService.clearSession();

      // 3. Reset the app to Login screen and wipe navigation history
      if (mounted) {
        Navigator.pushNamedAndRemoveUntil(context, '/login', (route) => false);
      }
    } catch (e) {
      debugPrint("Logout error: $e");
    }
  }

  void _showLogoutConfirmDialog(BuildContext context) {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: AppColors.cardBackground,
        title: const Text("Logout?", style: TextStyle(color: Colors.white)),
        content: const Text("Are you sure you want to end your current session?"),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text("CANCEL", style: TextStyle(color: Colors.white38)),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: Colors.redAccent),
            onPressed: () {
              Navigator.pop(context); // Close dialog
              _handleLogout(); // Execute logout
            },
            child: const Text("LOGOUT", style: TextStyle(color: Colors.white)),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
      color: AppColors.cardBackground,
      child: Row(
        children: [
          const Icon(Icons.storefront, color: AppColors.primary, size: 28),
          const SizedBox(width: 15),
          Text(
            SessionService.storeName?.toUpperCase() ?? "JUMONG POS",
            style: const TextStyle(
                color: Colors.white, fontSize: 18, fontWeight: FontWeight.bold),
          ),
          const SizedBox(width: 30),

          // --- NAVIGATION ICONS ---
          _navIcon(context, Icons.point_of_sale, "POS", '/pos'),
          _navIcon(context, Icons.assessment_outlined, "Reports", '/reports'),
          _navIcon(context, Icons.history, "Receipts", '/receipts'),
          _navIcon(context, Icons.inventory_2, "Inventory", '/inventory'),
          _navIcon(context, Icons.move_to_inbox_outlined, "Receiving", '/receiving'),
          _navIcon(context, Icons.people_outline, "Customers", '/customers'),
          _navIcon(context, Icons.account_balance_wallet, "Debt", '/debt'),
          _navIcon(context, Icons.settings_outlined, "Settings", '/printer-settings'),

          const Spacer(),

          // --- SYNC BUTTON ---
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 5),
            child: _isSyncing
                ? const SizedBox(
              width: 48, // Standard icon button width
              height: 48,
              child: Center(
                child: SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Colors.blueAccent
                  ),
                ),
              ),
            )
                : IconButton(
              onPressed: _handleManualSync,
              icon: const Icon(Icons.sync, color: Colors.blueAccent, size: 24),
              tooltip: "Sync All Data",
            ),
          ),

          // --- LOGOUT BUTTON ---
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 5),
            child: IconButton(
              onPressed: () => _showLogoutConfirmDialog(context),
              icon: const Icon(Icons.logout, color: Colors.redAccent, size: 24),
              tooltip: "Logout",
            ),
          ),

          const SizedBox(width: 15),

          // --- USER INFO ---
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                "User: ${SessionService.cashierName ?? 'Admin'}",
                style: const TextStyle(
                    color: Colors.white,
                    fontSize: 12,
                    fontWeight: FontWeight.bold),
              ),
              Text(
                DateFormat('MMM dd, HH:mm').format(DateTime.now()),
                style: const TextStyle(color: Colors.white24, fontSize: 10),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _navIcon(
      BuildContext context, IconData icon, String label, String route) {
    bool isActive = widget.activeRoute == route;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10),
      child: InkWell(
        onTap: () {
          if (!isActive) {
            // If navigating to POS, clear the stack to maintain performance
            if (route == '/pos') {
              Navigator.pushNamedAndRemoveUntil(context, '/pos', (r) => false);
            } else {
              Navigator.pushNamed(context, route);
            }
          }
        },
        borderRadius: BorderRadius.circular(8),
        child: Padding(
          padding: const EdgeInsets.all(4.0),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon,
                  color: isActive ? AppColors.primary : Colors.white54,
                  size: 24),
              const SizedBox(height: 4),
              Text(
                label,
                style: TextStyle(
                  color: isActive ? AppColors.primary : Colors.white54,
                  fontSize: 10,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}