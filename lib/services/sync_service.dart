import 'package:drift/drift.dart' as drift;
import 'package:supabase_flutter/supabase_flutter.dart';
import 'local_db.dart';
import 'session_service.dart';
import 'package:logging/logging.dart';

class SyncService {
  static final _log = Logger('SyncService');
  static final supabase = Supabase.instance.client;

  /// Runs all sync operations sequentially.
  /// CRITICAL: PUSH local truth BEFORE pulling cloud data.
  static Future<void> syncAll() async {
    _log.info("--- Starting Full Sync (Aligned to Invoice Number) ---");

    try {
      // 1. PUSH LOCAL TRUTH
      await pushLocalStockToCloud();
      await uploadStockMovements();
      await pushOfflineCustomerBalances();
      await uploadPendingDebtPayments();
      await uploadPendingSales();

      // 2. SYNC REFERENCE DATA
      await syncCategoriesFromCloud();
      await syncUnitsFromCloud();
      await syncStaffFromCloud();
      await pullPaymentChannels(); // ADDED HERE

      // 3. PULL FRESH DATA
      await syncProductsFromCloud();
      await syncPriceRulesFromCloud();
      await syncCustomersFromCloud();

      _log.info("--- Full Sync Completed ---");
    } catch (e) {
      _log.severe("CRITICAL: Full Sync failed: $e");
    }
  }

  /// Pushes changed local stock levels to cloud.
  static Future<void> pushLocalStockToCloud() async {
    final storeId = SessionService.storeId;
    if (storeId == null) return;

    try {
      final dirtyProducts = await (localDb.select(localDb.localProducts)
        ..where((t) => t.isDirty.equals(true)))
          .get();

      if (dirtyProducts.isEmpty) {
        _log.info("No local stock changes to push.");
        return;
      }

      for (var product in dirtyProducts) {
        await supabase.from('inventory').upsert({
          'product_id': product.id,
          'store_id': storeId,
          'stock_quantity': product.stockQuantity,
        }, onConflict: 'product_id, store_id');

        await (localDb.update(localDb.localProducts)
          ..where((t) => t.id.equals(product.id)))
            .write(const LocalProductsCompanion(isDirty: drift.Value(false)));
      }
      _log.info("Cloud stock alignment complete.");
    } catch (e) {
      _log.severe("ERROR pushing stock: $e");
    }
  }

  /// Uploads Pending Sales with FULL SaleItems and Customer tracking.
  static Future<void> uploadPendingSales() async {
    try {
      final pendingSales = await (localDb.select(localDb.localSales)
        ..where((t) => t.isSynced.equals(false)))
          .get();

      if (pendingSales.isEmpty) return;

      for (final sale in pendingSales) {
        if (sale.status == 'VOIDED') {
          await supabase.rpc('void_sale_v2', params: {
            'p_invoice_no': sale.invoiceNumber, // AHQ-XXXXXX
            'p_store_id': sale.storeId,
            'p_is_void': sale.isVoid,
          });
        } else {
          // FETCH ITEMS LINKED TO THIS SALE
          final items = await (localDb.select(localDb.localSaleItems)
            ..where((t) => t.saleId.equals(sale.id))) // Linked by UUID
              .get();

          // UPLOAD VIA HARDENED OFFLINE FUNCTION
          await supabase.rpc('process_unified_sale_v3', params: {
            'p_sale_id': sale.id,
            'p_invoice_number': sale.invoiceNumber,
            'p_store_id': sale.storeId,
            'p_cashier_id': sale.cashierId,
            'p_total': sale.totalAmount,
            'p_subtotal': sale.totalAmount,
            'p_payment_method': sale.paymentMethod,
            'p_customer_id': sale.customerId,
            'p_tendered': sale.totalAmount,
            'p_change': 0.0,
            'p_created_at': sale.createdAt.toIso8601String(), // Uses the original offline time
            'p_items': items.map((i) => {
              'product_id': i.productId,
              'quantity': i.quantity,
              'price': i.priceAtSale,
            }).toList(),
          });
        }

        // Mark as synced locally
        await (localDb.update(localDb.localSales)
          ..where((t) => t.id.equals(sale.id)))
            .write(const LocalSalesCompanion(isSynced: drift.Value(true)));
      }
      _log.info("Offline Sales sync successful.");
    } catch (e) {
      _log.severe("Offline Sales Sync failed: $e");
    }
  }

  /// Uploads stock movements (Audit Trail).
  static Future<void> uploadStockMovements() async {
    try {
      final pending = await (localDb.select(localDb.localStockMovements)
        ..where((t) => t.isSynced.equals(false)))
          .get();

      if (pending.isEmpty) return;

      for (var move in pending) {
        await supabase.from('stock_movements').insert({
          'id': move.id,
          'store_id': move.storeId,
          'product_id': move.productId,
          'change_amount': move.changeAmount,
          'reason': move.reason,
          'reference_id': move.referenceId, // This correctly stores the Invoice Number
          'user_id': move.userId ?? SessionService.cashierId,
          'notes': move.notes,
          'created_at': move.createdAt.toIso8601String(),
        });

        await (localDb.update(localDb.localStockMovements)
          ..where((t) => t.id.equals(move.id)))
            .write(const LocalStockMovementsCompanion(isSynced: drift.Value(true)));
      }
      _log.info("Stock movements alignment complete.");
    } catch (e) {
      _log.severe("Failed to sync stock movements: $e");
    }
  }

  /// PULLS products from Cloud.
  static Future<void> syncProductsFromCloud() async {
    try {
      final storeId = SessionService.storeId;
      if (storeId == null) return;

      final response = await supabase
          .from('inventory')
          .select('stock_quantity, products(id, name, sku, base_price, cost_price, safety_stock, category_id, unit_id, is_active)')
          .eq('store_id', storeId);

      for (var row in response) {
        final p = row['products'];
        final String productId = p['id'].toString();

        final local = await (localDb.select(localDb.localProducts)
          ..where((t) => t.id.equals(productId)))
            .getSingleOrNull();

        if (local == null || !local.isDirty) {
          await localDb.into(localDb.localProducts).insertOnConflictUpdate(
            LocalProductsCompanion.insert(
              id: productId,
              name: p['name'].toString(),
              sku: p['sku'].toString(),
              price: (p['base_price'] as num).toDouble(),
              costPrice: drift.Value((p['cost_price'] as num?)?.toDouble() ?? 0.0),
              safetyStock: drift.Value((p['safety_stock'] as num?)?.toInt() ?? 10),
              stockQuantity: (row['stock_quantity'] as num).toInt(),
              categoryId: drift.Value(p['category_id']?.toString()),
              unitId: drift.Value(p['unit_id']?.toString()),
              isActive: drift.Value(p['is_active'] ?? true),
              isDirty: const drift.Value(false),
            ),
          );
        }
      }
      _log.info("Product pull completed.");
    } catch (e) {
      _log.warning("Products pull failed: $e");
    }
  }

  static Future<void> pushOfflineCustomerBalances() async {
    try {
      final dirtyCustomers = await (localDb.select(localDb.localCustomers)
        ..where((t) => t.isDirty.equals(true)))
          .get();

      if (dirtyCustomers.isEmpty) return;

      for (var customer in dirtyCustomers) {
        await supabase
            .from('customers')
            .update({'current_balance': customer.currentBalance})
            .eq('id', customer.id);

        await (localDb.update(localDb.localCustomers)
          ..where((t) => t.id.equals(customer.id)))
            .write(const LocalCustomersCompanion(isDirty: drift.Value(false)));
      }
      _log.info("Customer balances successfully synced to cloud.");
    } catch (e) {
      _log.severe("Balance push failed: $e");
    }
  }

  static Future<void> syncCategoriesFromCloud() async {
    try {
      final response = await supabase.from('categories').select('id, name');
      final List data = response as List;
      await localDb.batch((batch) {
        batch.insertAll(localDb.localCategories, data.map((c) => LocalCategoriesCompanion.insert(id: c['id'].toString(), name: c['name'].toString())).toList(), mode: drift.InsertMode.insertOrReplace);
      });
    } catch (e) { _log.warning("Categories failed: $e"); }
  }

  static Future<void> syncUnitsFromCloud() async {
    try {
      final response = await supabase.from('units').select('id, name');
      final List data = response as List;
      await localDb.batch((batch) {
        batch.insertAll(localDb.localUnits, data.map((u) => LocalUnitsCompanion.insert(id: u['id'].toString(), name: u['name'].toString())).toList(), mode: drift.InsertMode.insertOrReplace);
      });
    } catch (e) { _log.warning("Units failed: $e"); }
  }

  static Future<void> syncPriceRulesFromCloud() async {
    try {
      final response = await supabase.from('price_rules').select('product_id, min_quantity, unit_price, units(name)');
      final List data = response as List;
      await localDb.delete(localDb.localPriceRules).go();
      for (var row in data) {
        final unitJoin = row['units'] as Map<String, dynamic>?;
        await localDb.into(localDb.localPriceRules).insert(LocalPriceRulesCompanion.insert(
            productId: row['product_id'].toString(),
            minQuantity: (row['min_quantity'] as num).toInt(),
            unitPrice: (row['unit_price'] as num).toDouble(),
            unitName: drift.Value(unitJoin?['name']?.toString() ?? 'Pack')));
      }
    } catch (e) { _log.warning("Price rules failed: $e"); }
  }

  static Future<void> syncCustomersFromCloud() async {
    try {
      final storeId = SessionService.storeId;
      if (storeId == null) return;

      final response = await supabase.from('customers').select('*').eq('store_id', storeId);
      final List data = response as List? ?? [];

      for (var row in data) {
        final String customerId = row['id'].toString();
        final local = await (localDb.select(localDb.localCustomers)..where((t) => t.id.equals(customerId))).getSingleOrNull();

        if (local == null || !local.isDirty) {
          await localDb.into(localDb.localCustomers).insertOnConflictUpdate(
            LocalCustomersCompanion.insert(
              id: customerId,
              fullName: row['full_name']?.toString() ?? 'Unnamed',
              phoneNumber: drift.Value(row['phone_number']?.toString()),
              email: drift.Value(row['email']?.toString()),
              address: drift.Value(row['address']?.toString()),
              creditLimit: drift.Value((row['credit_limit'] as num?)?.toDouble() ?? 0.0),
              currentBalance: drift.Value((row['current_balance'] as num?)?.toDouble() ?? 0.0),
              points: drift.Value((row['points'] as num?)?.toDouble() ?? 0.0),
              isActive: drift.Value(row['is_active'] ?? true),
              storeId: drift.Value(row['store_id']?.toString()),
              isDirty: const drift.Value(false),
            ),
          );
        }
      }
    } catch (e) { _log.severe("Customer pull failed: $e"); }
  }

  static Future<void> syncStaffFromCloud() async {
    final storeId = SessionService.storeId;
    if (storeId == null) return;
    try {
      final response = await supabase.from('staff_assignments').select('profile_id, profiles(full_name, login_pin)').eq('store_id', storeId);
      for (var row in response) {
        final profile = row['profiles'] as Map<String, dynamic>?;
        if (profile == null) continue;
        await localDb.into(localDb.localStaff).insertOnConflictUpdate(LocalStaffCompanion.insert(
            id: row['profile_id'].toString(),
            fullName: profile['full_name']?.toString() ?? 'Unknown',
            pin: profile['login_pin']?.toString() ?? '1234',
            storeId: storeId));
      }
    } catch (e) { _log.warning("Staff sync failed: $e"); }
  }

  static Future<void> pullPaymentChannels() async {
    final storeId = SessionService.storeId;
    if (storeId == null) return;

    try {
      final response = await supabase
          .from('payment_channels')
          .select()
          .eq('store_id', storeId);

      final List channels = response as List;

      await localDb.batch((batch) {
        for (var ch in channels) {
          batch.insert(
            localDb.localPaymentChannels,
            LocalPaymentChannelsCompanion.insert(
              id: drift.Value(ch['id']),
              storeId: drift.Value(ch['store_id']?.toString()),
              name: ch['name'].toString(),
              accountNumber: drift.Value(ch['account_number']?.toString()),
              accountName: drift.Value(ch['account_name']?.toString()),
              isActive: drift.Value(ch['is_active'] ?? true),
              // CRITICAL: This line allows the QR image to be saved locally
              qrUrl: drift.Value(ch['qr_url']?.toString()),
            ),
            mode: drift.InsertMode.insertOrReplace,
          );
        }
      });
      _log.info("Payment channels pull completed with QR URLs.");
    } catch (e) {
      _log.warning("Payment Channel Sync Error: $e");
    }
  }

  static Future<void> uploadPendingDebtPayments() async {
    try {
      final pendingPayments = await localDb.select(localDb.localDebtPayments).get();
      if (pendingPayments.isEmpty) return;
      for (final payment in pendingPayments) {
        await supabase.from('debt_payments').upsert({
          'id': payment.id, 'customer_id': payment.customerId,
          'store_id': payment.storeId, 'cashier_id': payment.cashierId,
          'amount_paid': payment.amountPaid, 'new_balance': payment.newBalance,
          'created_at': payment.createdAt.toIso8601String()});
      }
    } catch (e) { _log.severe("Debt push failed: $e"); }
  }


}