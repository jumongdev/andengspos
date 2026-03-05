import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'session_service.dart'; // To get store_id/cashier info

class ErrorLoggingService {
  static final supabase = Supabase.instance.client;

  static Future<void> logError(Object error, StackTrace? stackTrace) async {
    // 1. Print to console for development
    if (kDebugMode) {
      print("🔴 CAUGHT ERROR: $error");
      print(stackTrace);
    }

    try {
      // 2. Prepare the data
      final userId = supabase.auth.currentUser?.id;
      final storeId = SessionService.storeId;

      // 3. Send to Supabase
      await supabase.from('error_logs').insert({
        'user_id': userId,
        'store_id': storeId,
        'error_message': error.toString(),
        'stack_trace': stackTrace?.toString() ?? 'No stack trace',
        'device_info': '${defaultTargetPlatform.name} (Build: ${kReleaseMode ? "Release" : "Debug"})',
      });

    } catch (e) {
      // If logging fails, just print it so we don't cause an infinite error loop
      debugPrint("Failed to send error log to Supabase: $e");
    }
  }
}