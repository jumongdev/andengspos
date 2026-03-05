import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class SessionService {
  static String? cashierId;
  static String? cashierName;
  static String? storeId;
  static String? storeName;
  static double openingBalance = 0.0;
  static DateTime? shiftStartTime;

  /// Call this in main.dart to restore session from disk on startup
  static Future<void> init() async {
    final prefs = await SharedPreferences.getInstance();
    cashierId = prefs.getString('session_cashierId');
    cashierName = prefs.getString('session_cashierName');
    storeId = prefs.getString('session_storeId');
    storeName = prefs.getString('session_storeName');
    openingBalance = prefs.getDouble('session_openingBalance') ?? 0.0;
  }

  /// Saves session data to disk
  static Future<void> _persist() async {
    final prefs = await SharedPreferences.getInstance();
    if (cashierId != null) await prefs.setString('session_cashierId', cashierId!);
    if (cashierName != null) await prefs.setString('session_cashierName', cashierName!);
    if (storeId != null) await prefs.setString('session_storeId', storeId!);
    if (storeName != null) await prefs.setString('session_storeName', storeName!);
    await prefs.setDouble('session_openingBalance', openingBalance);
  }

  static void setSession(String name, String id, double opening) {
    // ... existing logic ...
    shiftStartTime = DateTime.now(); // Capture the exact start of the shift
  }

  static Future<void> startLocalSession({
    required String id,
    required String name,
    required String sId,
    double startCash = 0.0,
  }) async {
    cashierId = id;
    cashierName = name;
    storeId = sId;
    openingBalance = startCash;
    await _persist();
  }

  static Future<void> startCloudSession(double startingCash) async {
    final supabase = Supabase.instance.client;
    final user = supabase.auth.currentUser;
    if (user == null) throw Exception("No authenticated user found.");

    try {
      cashierId = user.id;
      final response = await supabase
          .from('staff_assignments')
          .select('store_id, stores(name), profiles:profile_id(full_name)')
          .eq('profile_id', user.id)
          .maybeSingle();

      if (response != null) {
        storeId = response['store_id'];
        storeName = response['stores']?['name'];
        cashierName = response['profiles']?['full_name'];
      }
      openingBalance = startingCash;
      await _persist();
    } catch (e) {
      cashierId = user.id;
      openingBalance = startingCash;
      await _persist();
    }
  }

  static Future<void> clearSession() async {
    cashierId = null;
    cashierName = null;
    storeName = null;
    storeId = null;
    openingBalance = 0.0;

    final prefs = await SharedPreferences.getInstance();
    // STOP: Do not use prefs.clear()!
    await prefs.remove('cashierId');
    await prefs.remove('cashierName');
    await prefs.remove('storeId');
    await prefs.remove('storeName');
    await prefs.remove('openingBalance');
  }

  static bool get isActive => cashierId != null && storeId != null;
}