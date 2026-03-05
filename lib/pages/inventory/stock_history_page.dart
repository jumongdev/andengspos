import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:intl/intl.dart';
import '../../core/app_colors.dart';
import '../../widgets/top_nav_bar.dart';

class StockHistoryPage extends StatefulWidget {
  const StockHistoryPage({super.key});

  @override
  State<StockHistoryPage> createState() => _StockHistoryPageState();
}

class _StockHistoryPageState extends State<StockHistoryPage> {
  bool _isLoading = true;
  List<dynamic> _movements = [];

  @override
  void initState() {
    super.initState();
    _fetchHistory();
  }

  Future<void> _fetchHistory() async {
    try {
      final response = await Supabase.instance.client
          .from('stock_movements')
          .select('*, products(name, sku)')
          .order('created_at', ascending: false)
          .limit(50);

      setState(() {
        _movements = response;
        _isLoading = false;
      });
    } catch (e) {
      debugPrint("Error fetching history: $e");
      if (mounted) setState(() => _isLoading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      body: Column(
        children: [
          const TopNavBar(activeRoute: '/inventory'), // Keeps navigation consistent
          Expanded(
            child: _isLoading
                ? const Center(child: CircularProgressIndicator())
                : Padding(
              padding: const EdgeInsets.all(24.0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text("DEDUCTION TRAIL / STOCK HISTORY",
                      style: TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.bold)),
                  const SizedBox(height: 20),
                  Expanded(
                    child: ListView.builder(
                      itemCount: _movements.length,
                      itemBuilder: (context, index) {
                        final m = _movements[index];
                        final isDeduction = (m['change_amount'] as int) < 0;

                        return Card(
                          color: AppColors.cardBackground,
                          margin: const EdgeInsets.only(bottom: 8),
                          child: ListTile(
                            leading: Icon(
                              isDeduction ? Icons.remove_circle_outline : Icons.add_circle_outline,
                              color: isDeduction ? Colors.redAccent : Colors.greenAccent,
                            ),
                            title: Text(m['products']['name'] ?? 'Unknown Product',
                                style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
                            subtitle: Text("Reason: ${m['reason']} | ${m['products']['sku']}",
                                style: const TextStyle(color: Colors.white54, fontSize: 12)),
                            trailing: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              crossAxisAlignment: CrossAxisAlignment.end,
                              children: [
                                Text("${isDeduction ? '' : '+'}${m['change_amount']} units",
                                    style: TextStyle(
                                        color: isDeduction ? Colors.redAccent : Colors.greenAccent,
                                        fontWeight: FontWeight.bold,
                                        fontSize: 16
                                    )),
                                Text(DateFormat('MMM dd, hh:mm a').format(DateTime.parse(m['created_at'])),
                                    style: const TextStyle(color: Colors.white24, fontSize: 10)),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}