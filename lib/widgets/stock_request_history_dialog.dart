import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../services/session_service.dart';
import '../core/app_colors.dart';

class StockRequestHistoryDialog extends StatefulWidget {
  const StockRequestHistoryDialog({super.key});

  @override
  State<StockRequestHistoryDialog> createState() => _StockRequestHistoryDialogState();
}

class _StockRequestHistoryDialogState extends State<StockRequestHistoryDialog> {
  // Method to update the JSON items in Supabase
  Future<void> _updateQuantity(Map<String, dynamic> request, int itemIndex, int newQty) async {
    try {
      List items = List.from(request['items']);
      items[itemIndex]['quantity'] = newQty;

      await Supabase.instance.client
          .from('stock_requests')
          .update({'items': items})
          .eq('id', request['id']);

      if (mounted) setState(() {}); // Refresh the UI
    } catch (e) {
      debugPrint("Update Error: $e");
    }
  }

  // Dialog to input new quantity
  void _showEditQtyDialog(BuildContext context, Map<String, dynamic> request, int itemIndex, String itemName, int currentQty) {
    final controller = TextEditingController(text: currentQty.toString());
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppColors.cardBackground,
        title: Text("Edit Quantity: $itemName", style: const TextStyle(color: Colors.white, fontSize: 16)),
        content: TextField(
          controller: controller,
          autofocus: true,
          keyboardType: TextInputType.number,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
          style: const TextStyle(color: Colors.white),
          decoration: const InputDecoration(filled: true, fillColor: Colors.black26),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text("Cancel")),
          ElevatedButton(
            onPressed: () {
              int? val = int.tryParse(controller.text);
              if (val != null && val > 0) {
                _updateQuantity(request, itemIndex, val);
                Navigator.pop(ctx);
              }
            },
            child: const Text("Save Change"),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: AppColors.cardBackground,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: Container(
        width: 800,
        height: 600,
        padding: const EdgeInsets.all(25),
        child: Column(
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text("STOCK REQUEST STATUS",
                    style: TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.bold)),
                IconButton(onPressed: () => Navigator.pop(context),
                    icon: const Icon(Icons.close, color: Colors.white54)),
              ],
            ),
            const Divider(color: Colors.white10, height: 30),
            Expanded(
              child: FutureBuilder(
                future: Supabase.instance.client
                    .from('stock_requests')
                    .select()
                    .eq('store_id', SessionService.storeId ?? '')
                    .order('created_at', ascending: false)
                    .limit(20),
                builder: (context, snapshot) {
                  if (snapshot.connectionState == ConnectionState.waiting) {
                    return const Center(child: CircularProgressIndicator());
                  }
                  final data = snapshot.data as List<dynamic>? ?? [];

                  if (data.isEmpty) {
                    return const Center(child: Text("No requests found",
                        style: TextStyle(color: Colors.white24)));
                  }

                  return ListView.builder(
                    itemCount: data.length,
                    itemBuilder: (context, i) {
                      final req = data[i];
                      final status = req['status'].toString().toUpperCase();
                      final List items = req['items'] as List? ?? [];
                      bool isPending = status == 'PENDING';

                      Color statusColor = isPending
                          ? Colors.orangeAccent
                          : (status == 'APPROVED' ? Colors.greenAccent : Colors.redAccent);

                      return Container(
                        margin: const EdgeInsets.only(bottom: 10),
                        decoration: BoxDecoration(
                          color: Colors.black26,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: Colors.white10),
                        ),
                        child: ExpansionTile(
                          iconColor: Colors.white54,
                          collapsedIconColor: Colors.white24,
                          title: Text("DR: ${req['dr_number']} - ${req['delivery_name']}",
                              style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 14)),
                          subtitle: Text("Status: $status | ${items.length} Items",
                              style: TextStyle(color: statusColor.withOpacity(0.7), fontSize: 12)),
                          children: [
                            const Divider(color: Colors.white10, indent: 15, endIndent: 15),
                            ...List.generate(items.length, (idx) {
                              final item = items[idx];
                              return ListTile(
                                dense: true,
                                leading: const Icon(Icons.inventory_2_outlined, size: 16, color: Colors.white24),
                                title: Text(item['name'] ?? 'Unknown',
                                    style: const TextStyle(color: Colors.white70, fontSize: 13)),
                                subtitle: Text("SKU: ${item['sku']}",
                                    style: const TextStyle(color: Colors.white24, fontSize: 11)),
                                trailing: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Text("Qty: ${item['quantity']}",
                                        style: const TextStyle(color: Colors.greenAccent, fontWeight: FontWeight.bold)),
                                    if (isPending)
                                      IconButton(
                                        icon: const Icon(Icons.edit, size: 16, color: Colors.indigoAccent),
                                        onPressed: () => _showEditQtyDialog(context, req, idx, item['name'], item['quantity']),
                                      ),
                                  ],
                                ),
                              );
                            }),
                            const SizedBox(height: 10),
                          ],
                        ),
                      );
                    },
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}