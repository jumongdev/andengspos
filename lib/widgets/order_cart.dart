// lib/widgets/order_cart.dart

import 'package:flutter/material.dart';
import '../core/app_colors.dart';

class OrderCart extends StatelessWidget {
  final List<Map<String, dynamic>> cartItems;
  final VoidCallback onSaleSuccessCallback;
  final Function(Map<String, dynamic>) onIncrement;
  final Function(Map<String, dynamic>) onDecrement;
  final Function(Map<String, dynamic>) onRemove;
  final VoidCallback onCharge; // Triggered when the Charge button is pressed

  const OrderCart({
    super.key,
    required this.cartItems,
    required this.onSaleSuccessCallback,
    required this.onIncrement,
    required this.onDecrement,
    required this.onRemove,
    required this.onCharge,
  });

  @override
  Widget build(BuildContext context) {
    double total = 0;
    for (var item in cartItems) {
      // Logic for price calculation (matching your POS page logic)
      final price = (item['base_price'] as num?) ?? 0.0;
      final quantity = (item['quantity'] as num?) ?? 0;
      total += price * quantity;
    }

    return Container(
      color: AppColors.cardBackground,
      padding: const EdgeInsets.fromLTRB(24, 32, 24, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Current Order',
            style: TextStyle(
                color: AppColors.textLight,
                fontSize: 24,
                fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 24),
          const Divider(color: AppColors.textFaded),
          Expanded(
            child: cartItems.isEmpty
                ? const Center(
                child: Text('No items in cart',
                    style: TextStyle(
                        color: AppColors.textFaded, fontSize: 16)))
                : ListView.builder(
              itemCount: cartItems.length,
              itemBuilder: (context, index) {
                final item = cartItems[index];
                return Padding(
                  padding: const EdgeInsets.symmetric(vertical: 12.0),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              item['name'] ?? 'Unknown Item',
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                  color: AppColors.textLight,
                                  fontSize: 16,
                                  fontWeight: FontWeight.bold),
                            ),
                            Text(
                              '₱${((item['base_price'] as num?) ?? 0.0).toStringAsFixed(2)}',
                              style: const TextStyle(
                                  color: AppColors.textFaded,
                                  fontSize: 14),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 16),
                      _buildQuantityButton(
                          icon: Icons.remove,
                          onTap: () => onDecrement(item)),
                      SizedBox(
                          width: 40,
                          child: Text(
                              '${item['quantity'] as num? ?? 0}',
                              textAlign: TextAlign.center,
                              style: const TextStyle(
                                  color: AppColors.textLight,
                                  fontSize: 18,
                                  fontWeight: FontWeight.bold))),
                      _buildQuantityButton(
                          icon: Icons.add,
                          onTap: () => onIncrement(item)),
                      const SizedBox(width: 12),
                      _buildQuantityButton(
                          icon: Icons.delete_outline,
                          onTap: () => onRemove(item),
                          color: Colors.red.shade400),
                    ],
                  ),
                );
              },
            ),
          ),
          const Divider(color: AppColors.textFaded),
          const SizedBox(height: 16),
          _buildTotalRow('Total', total, isTotal: true),
          const SizedBox(height: 24),
          SizedBox(
            width: double.infinity,
            child: ElevatedButton(
              onPressed: cartItems.isEmpty ? null : onCharge,
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.primary,
                padding: const EdgeInsets.symmetric(vertical: 20),
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12)),
              ),
              child: const Text('Charge',
                  style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                      color: Colors.white)),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildQuantityButton(
      {required IconData icon, required VoidCallback onTap, Color? color}) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(20),
      child: Container(
        padding: const EdgeInsets.all(4),
        decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(
                color: color ?? AppColors.textFaded, width: 1.5)),
        child: Icon(icon, color: color ?? AppColors.textLight, size: 18),
      ),
    );
  }

  Widget _buildTotalRow(String label, double value, {bool isTotal = false}) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(label,
            style: TextStyle(
                color: isTotal ? AppColors.textLight : AppColors.textFaded,
                fontSize: isTotal ? 20 : 16,
                fontWeight: isTotal ? FontWeight.bold : FontWeight.normal)),
        Text('₱${value.toStringAsFixed(2)}',
            style: TextStyle(
                color: isTotal ? AppColors.textLight : AppColors.textFaded,
                fontSize: isTotal ? 20 : 16,
                fontWeight: isTotal ? FontWeight.bold : FontWeight.w600)),
      ],
    );
  }
}