import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:drift/drift.dart' as drift;
import 'local_db.dart'; // REQUIRED: Link to your Drift database
import 'session_service.dart'; // REQUIRED: To get global store/cashier info

class CartService {
  static final List<Map<String, dynamic>> cartItems = [];

  // Formatter for currency with commas and 2 decimals (1,500.00)
  static final NumberFormat _formatter = NumberFormat("#,##0.00", "en_US");

  // Persistent storage for the selected customer
  static Map<String, dynamic>? selectedCustomer;

  // ===========================================================================
  // ===  1. DATABASE LOGIC: LOCAL MIRRORING  ===
  // ===========================================================================

  /// Saves the current cart to the Local Drift Database.
  /// Call this immediately after a successful Supabase checkout.
  static Future<void> saveSaleLocally({
    required String saleId,
    required String storeId,
    required String cashierId,
  }) async {
    try {
      // Convert formatted total string back to double
      final double grandTotal = double.parse(getFormattedTotal().replaceAll(',', ''));

      await localDb.transaction(() async {
        // 1. Insert into local_sales (Header)
        await localDb.into(localDb.localSales).insert(
          LocalSalesCompanion.insert(
            id: saleId,
            cashierId: cashierId,
            storeId: storeId,
            totalAmount: grandTotal,
            createdAt: drift.Value(DateTime.now()),
            isSynced: const drift.Value(true), // Assuming cloud save succeeded
          ),
        );

        // 2. Insert into local_sale_items (Products)
        for (var item in cartItems) {
          final breakdown = calculateBreakdown(item);

          await localDb.into(localDb.localSaleItems).insert(
            LocalSaleItemsCompanion.insert(
              saleId: saleId,
              productId: item['id'].toString(),
              productName: item['name'] ?? 'Unknown Item',
              quantity: (item['quantity'] as num).toInt(),
              priceAtSale: (breakdown['total'] / item['quantity']).toDouble(),
            ),
          );
        }
      });
      debugPrint("✅ Sale mirrored to Local DB: $saleId");
    } catch (e) {
      debugPrint("❌ Error mirroring sale locally: $e");
    }
  }

  // ===========================================================================
  // ===  2. CART MANAGEMENT LOGIC  ===
  // ===========================================================================

  static void addToCart(Map<String, dynamic> product, [int quantity = 1]) {
    final index = cartItems.indexWhere((item) => item['id'] == product['id']);
    if (index != -1) {
      final int currentQty = (cartItems[index]['quantity'] as num).toInt();
      cartItems[index]['quantity'] = currentQty + quantity;
      final item = cartItems.removeAt(index);
      cartItems.insert(0, item);
    } else {
      cartItems.insert(0, {
        ...product,
        'quantity': quantity,
        'base_price': (product['base_price'] as num? ?? 0.0).toDouble(),
        'price_rules': product['price_rules'] ?? [],
      });
    }
  }

  static void updateQuantity(int index, int newQty) {
    if (index >= 0 && index < cartItems.length) {
      if (newQty <= 0) {
        cartItems.removeAt(index);
      } else {
        cartItems[index]['quantity'] = newQty;
      }
    }
  }

  static Map<String, dynamic> calculateBreakdown(Map<String, dynamic> item) {
    int qty = (item['quantity'] as num).toInt();
    double total = 0;
    List<String> lines = [];

    List rules = List.from(item['price_rules'] ?? []);
    rules.sort((a, b) => (b['min_quantity'] as num).compareTo(a['min_quantity'] as num));

    int remaining = qty;
    for (var rule in rules) {
      int minQty = (rule['min_quantity'] as num).toInt();
      double rulePrice = (rule['unit_price'] as num).toDouble();

      if (remaining >= minQty) {
        int units = remaining ~/ minQty;
        double subTotal = units * rulePrice;
        total += subTotal;
        remaining %= minQty;

        lines.add("$units ${rule['unit_name'] ?? 'Pack'} ($minQty pc) @${_formatter.format(rulePrice)}");
      }
    }

    if (remaining > 0) {
      double base = (item['base_price'] as num).toDouble();
      double subTotal = remaining * base;
      total += subTotal;
      lines.add("$remaining pc @${_formatter.format(base)}");
    }
    return {'total': total, 'lines': lines};
  }

  static String getEffectiveUnit(Map<String, dynamic> item) {
    String unitName = "pc";
    final int qty = (item['quantity'] as num? ?? 1).toInt();
    final List rules = List.from(item['price_rules'] ?? []);

    if (rules.isNotEmpty) {
      rules.sort((a, b) => (b['min_quantity'] as num).compareTo(a['min_quantity'] as num));
      for (var rule in rules) {
        if (qty >= (rule['min_quantity'] as num)) {
          return rule['unit_name'] ?? 'Pack';
        }
      }
    }
    return unitName;
  }

  static void clearCart() {
    cartItems.clear();
    selectedCustomer = null;
  }

  static String getFormattedTotal() {
    double total = 0;
    for (var item in cartItems) {
      total += calculateBreakdown(item)['total'];
    }
    return _formatter.format(total);
  }
}

Future<Map<String, dynamic>> getLocalSaleWithItems(String saleId) async {
  return await localDb.transaction(() async {
    // 1. Fetch the Sale Header
    final sale = await (localDb.select(localDb.localSales)
      ..where((t) => t.id.equals(saleId)))
        .getSingleOrNull();

    if (sale == null) throw Exception("Sale not found locally.");

    // 2. Fetch the Sale Items
    final items = await (localDb.select(localDb.localSaleItems)
      ..where((t) => t.saleId.equals(saleId)))
        .get();

    // 3. Combine them into a single object
    return {
      'header': sale,
      'items': items,
    };
  });
}