import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../core/app_colors.dart';
import '../../widgets/top_nav_bar.dart';

class ReplenishmentPage extends StatefulWidget {
  const ReplenishmentPage({super.key});

  @override
  State<ReplenishmentPage> createState() => _ReplenishmentPageState();
}

class _ReplenishmentPageState extends State<ReplenishmentPage> {
  bool _isLoading = true;
  List<Map<String, dynamic>> _lowStockItems = [];

  @override
  void initState() {
    super.initState();
    _fetchReplenishmentList();
  }

  Future<void> _fetchReplenishmentList() async {
    try {
      // UPDATED: Now fetches items where stock_quantity <= safety_stock
      // Note: Supabase doesn't support column-to-column comparison directly in .select() filters
      // as easily as raw SQL, so we fetch and filter or use a custom RPC if the list is huge.
      final response = await Supabase.instance.client
          .from('inventory')
          .select('stock_quantity, products!inner(name, sku, cost_price, base_price, safety_stock)')
          .order('stock_quantity', ascending: true);

      // Filter locally to match items at or below their unique safety threshold
      final filtered = List<Map<String, dynamic>>.from(response).where((item) {
        final currentStock = item['stock_quantity'] as int;
        final safetyThreshold = item['products']['safety_stock'] as int? ?? 10;
        return currentStock <= safetyThreshold;
      }).toList();

      setState(() {
        _lowStockItems = filtered;
        _isLoading = false;
      });
    } catch (e) {
      debugPrint("Error: $e");
      if (mounted) setState(() => _isLoading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    // UPDATED: Calculation now uses product-specific safety_stock as the target
    double totalEstimatedRestockCost = 0;
    for (var item in _lowStockItems) {
      int safetyThreshold = item['products']['safety_stock'] as int? ?? 10;
      int currentStock = item['stock_quantity'] as int;

      // We only calculate cost for items needing replenishment
      if (currentStock < safetyThreshold) {
        int needed = safetyThreshold - currentStock;
        double cost = (item['products']['cost_price'] as num).toDouble();
        totalEstimatedRestockCost += (needed * cost);
      }
    }

    return Scaffold(
      backgroundColor: AppColors.background,
      body: Column(
        children: [
          const TopNavBar(activeRoute: '/inventory'),
          _buildSummaryHeader(totalEstimatedRestockCost),
          Expanded(
            child: _isLoading
                ? const Center(child: CircularProgressIndicator())
                : _buildRestockList(),
          ),
        ],
      ),
    );
  }

  Widget _buildSummaryHeader(double totalCost) {
    return Container(
      padding: const EdgeInsets.all(25),
      color: Colors.black12,
      child: Row(
        children: [
          const Icon(Icons.shopping_cart_checkout, color: Colors.orangeAccent, size: 30),
          const SizedBox(width: 15),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text("REPLENISHMENT PLANNER",
                  style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 18)),
              // UPDATED: Text reflects dynamic safety levels
              Text("Total Est. Cost to reach Safety Stock levels: ₱${totalCost.toStringAsFixed(2)}",
                  style: const TextStyle(color: Colors.white54, fontSize: 13)),
            ],
          ),
          const Spacer(),
          ElevatedButton.icon(
            onPressed: () {},
            icon: const Icon(Icons.picture_as_pdf),
            label: const Text("EXPORT LIST"),
            style: ElevatedButton.styleFrom(backgroundColor: Colors.blueGrey),
          )
        ],
      ),
    );
  }

  Widget _buildRestockList() {
    return ListView.builder(
      padding: const EdgeInsets.all(25),
      itemCount: _lowStockItems.length,
      itemBuilder: (context, index) {
        final item = _lowStockItems[index];
        final p = item['products'];
        final int current = item['stock_quantity'];
        final int target = p['safety_stock'] ?? 10;
        final int suggest = target - current;

        return Card(
          color: AppColors.cardBackground,
          margin: const EdgeInsets.only(bottom: 10),
          child: ListTile(
            title: Text(p['name'], style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
            // UPDATED: Show the specific threshold for this item
            subtitle: Text("SKU: ${p['sku']} | Current: $current | Threshold: $target",
                style: const TextStyle(color: Colors.white38)),
            trailing: suggest > 0
                ? Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              decoration: BoxDecoration(color: Colors.orange.withOpacity(0.1), borderRadius: BorderRadius.circular(5)),
              child: Text("Buy $suggest", style: const TextStyle(color: Colors.orangeAccent, fontWeight: FontWeight.bold)),
            )
                : const Icon(Icons.check_circle, color: Colors.greenAccent, size: 20),
          ),
        );
      },
    );
  }
}