import 'dart:async';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:logging/logging.dart';
import 'dart:ui'; // Add this
import 'utils/app_logger.dart';

// Services
import 'core/app_colors.dart';
import 'services/session_service.dart';
import 'services/error_logging_service.dart';
import 'services/sync_service.dart';

// Pages
import 'pages/auth/login_page.dart';
import 'pages/pos/pos_page.dart';
import 'pages/inventory/products_page.dart';
import 'pages/inventory/receiving_page.dart';
import 'pages/inventory/inventory_page.dart';
import 'pages/reports/reports_page.dart';
import 'pages/settings/printer_settings_page.dart';
import 'pages/customer/customer_page.dart';
import 'pages/inventory/stock_history_page.dart';
import 'pages/inventory/replenishment_page.dart';
import 'pages/reports/receipt_history_page.dart';
import 'pages/customer/debt_page.dart';


final supabase = Supabase.instance.client;

Future<void> main() async {
  runZonedGuarded(() async {
    WidgetsFlutterBinding.ensureInitialized();


    // 1. Initialize Logging
    Logger.root.level = Level.ALL;
    Logger.root.onRecord.listen((record) {
      debugPrint('${record.level.name}: ${record.time}: ${record.message}');
    });

    // 1. Catch Flutter-specific errors (building, rendering)
    FlutterError.onError = (details) {
      FlutterError.presentError(details);
      appLogger.e("FLUTTER ERROR: ${details.exceptionAsString()}", stackTrace: details.stack);
    };

    // 2. Catch platform/async errors (Supabase connection, File IO)
    PlatformDispatcher.instance.onError = (error, stack) {
      appLogger.e("PLATFORM ERROR: $error", stackTrace: stack);
      return true;
    };

    // 2. Initialize Supabase Connection
    await Supabase.initialize(
      url: 'https://isshdvprjdwtvcxgjldl.supabase.co',
      anonKey: 'eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZSIsInJlZiI6Imlzc2hkdnByamR3dHZjeGdqbGRsIiwicm9sZSI6ImFub24iLCJpYXQiOjE3NjQ3MTAxNTUsImV4cCI6MjA4MDI4NjE1NX0.XBCjtRi9tRr571En8g5JWyyc2v_Ve72RPrJf8UWY3mU',
    );

    // 3. Restore Local Session Data (Crucial for persistence)
    await SessionService.init();

    // 4. Catch UI Errors
    FlutterError.onError = (FlutterErrorDetails details) {
      FlutterError.presentError(details);
      ErrorLoggingService.logError(details.exception, details.stack);
    };

    runApp(const MyApp());

  }, (error, stack) {
    ErrorLoggingService.logError(error, stack);
  });
}

class MyApp extends StatefulWidget {
  const MyApp({super.key});

  @override
  State<MyApp> createState() => _MyAppState();
}

class _MyAppState extends State<MyApp> {
  late final StreamSubscription<AuthState> _authSubscription;

  @override
  void initState() {
    super.initState();
    _initializeAuthListener();
  }

  void _initializeAuthListener() {
    _authSubscription = supabase.auth.onAuthStateChange.listen((data) async {
      final session = data.session;
      if (session != null && !session.isExpired) {
        // If static variables are empty but we have a session, restore them
        if (SessionService.storeId == null) {
          await SessionService.startCloudSession(SessionService.openingBalance);
        }
      } else {
        // Clear if session is gone
        SessionService.clearSession();
      }
    });
  }

  @override
  void dispose() {
    _authSubscription.cancel();
    super.dispose();
  }

  Future<Widget> _getInitialScreen() async {
    final session = supabase.auth.currentSession;

    if (session == null || session.isExpired) {
      return const LoginPage();
    }

    // If session exists and service is already populated, go straight to POS
    if (SessionService.isActive) {
      unawaited(SyncService.syncProductsFromCloud());
      return const PosPage();
    }

    // Otherwise, attempt to populate and then go to POS
    try {
      await SessionService.startCloudSession(0.0);
      if (SessionService.isActive) {
        unawaited(SyncService.syncProductsFromCloud());
        return const PosPage();
      }
    } catch (e, stack) {
      ErrorLoggingService.logError(e, stack);
    }

    return const LoginPage();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Andeng\'s POS',
      debugShowCheckedModeBanner: false,
      scrollBehavior: MyCustomScrollBehavior(),
      theme: ThemeData(
        useMaterial3: true,
        brightness: Brightness.dark,
        primaryColor: AppColors.primary,
        scaffoldBackgroundColor: AppColors.background,
      ),
      home: FutureBuilder<Widget>(
        future: _getInitialScreen(),
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Scaffold(body: Center(child: CircularProgressIndicator()));
          }
          return snapshot.data ?? const LoginPage();
        },
      ),
      routes: {
        '/login': (context) => const LoginPage(),
        '/pos': (context) => const PosPage(),
        '/products': (context) => ProductsPage(),
        '/receiving': (context) => const ReceivingPage(),
        '/receipts': (context) => const ReceiptHistoryPage(),
        '/inventory': (context) => const InventoryPage(),
        '/stock-history': (context) => StockHistoryPage(),
        '/replenishment': (context) => const ReplenishmentPage(),
        '/reports': (context) => const ReportsPage(),
        '/customers': (context) => const CustomerPage(),
        '/debt': (context) => const DebtPage(),
        '/printer-settings': (context) => const PrinterSettingsPage(),
        '/transaction-history': (context) => const ReceiptHistoryPage(),
      },
    );
  }
}

class MyCustomScrollBehavior extends MaterialScrollBehavior {
  @override
  Set<PointerDeviceKind> get dragDevices => {
    PointerDeviceKind.touch,
    PointerDeviceKind.mouse,
    PointerDeviceKind.trackpad,
  };
}