import 'package:flutter/material.dart';
import 'package:intl/intl.dart'; // REQUIRED for formatting
import '../core/app_colors.dart';
import '../services/cart_service.dart';

class PosCartSection extends StatelessWidget {
  final List<Map<String, dynamic>> items;
  final Map<String, dynamic> Function(Map<String, dynamic>) calculateBreakdown;
  final Function(int) onRemove;
  final Function(Map<String, dynamic>) onIncrement;
  final Function(int, Map<String, dynamic>) onDecrement;
  final Function(int, Map<String, dynamic>) onQuantityTap;

  final double grandTotal;
  final VoidCallback onCharge;
  final bool isFlashing;

  // Define the standard currency formatter (1,500.00)
  final NumberFormat _formatter = NumberFormat("#,##0.00", "en_US");

  PosCartSection({
    super.key,
    required this.items,
    required this.calculateBreakdown,
    required this.onRemove,
    required this.onIncrement,
    required this.onDecrement,
    required this.onQuantityTap,
    required this.grandTotal,
    required this.onCharge,
    this.isFlashing = false,
  });

  @override
  Widget build(BuildContext context) {
    return AnimatedContainer(
      duration: const Duration(milliseconds: 200),
      margin: const EdgeInsets.fromLTRB(20, 10, 20, 20),
      decoration: BoxDecoration(
        color: AppColors.cardBackground,
        borderRadius: BorderRadius.circular(15),
        border: Border.all(
          color: isFlashing
              ? Colors.greenAccent
              : Colors.white.withValues(alpha: 0.05),
          width: 2,
        ),
        boxShadow: [
          if (isFlashing)
            BoxShadow(
              color: Colors.greenAccent.withValues(alpha: 0.4),
              blurRadius: 15,
              spreadRadius: 2,
            ),
        ],
      ),
      child: Column(
        children: [
          Expanded(
            child: items.isEmpty
                ? const _EmptyCartState()
                : ListView.separated(
              padding: const EdgeInsets.all(20),
              itemCount: items.length,
              separatorBuilder: (ctx, i) => Divider(
                  color: Colors.white.withValues(alpha: 0.05)),
              itemBuilder: (ctx, i) {
                final item = items[i];
                final breakdown = calculateBreakdown(item);
                final String currentUnit = CartService.getEffectiveUnit(item);

                return ListTile(
                  contentPadding: const EdgeInsets.symmetric(horizontal: 10),
                  leading: IconButton(
                    icon: const Icon(Icons.close, color: Colors.redAccent, size: 20),
                    onPressed: () => onRemove(i),
                    tooltip: "Remove Item",
                  ),
                  title: Row(
                    children: [
                      Expanded(
                        child: Text(
                          item['name'] ?? 'Unknown Product',
                          style: const TextStyle(
                              color: Colors.white,
                              fontSize: 18,
                              fontWeight: FontWeight.bold),
                        ),
                      ),
                      Text(
                        currentUnit,
                        style: const TextStyle(
                            color: Colors.greenAccent,
                            fontSize: 12,
                            fontWeight: FontWeight.bold),
                      ),
                    ],
                  ),
                  subtitle: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const SizedBox(height: 5),
                      ...breakdown['lines'].map((line) => Text(
                        line.toString(),
                        style: const TextStyle(
                            color: Colors.orangeAccent,
                            fontSize: 14,
                            fontWeight: FontWeight.w500),
                      )).toList()
                    ],
                  ),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      _buildActionButton(
                        icon: Icons.remove_circle,
                        onPressed: () => onDecrement(i, item),
                        label: "Decrease",
                      ),
                      GestureDetector(
                        onTap: () => onQuantityTap(i, item),
                        child: Container(
                          constraints: const BoxConstraints(minWidth: 40),
                          alignment: Alignment.center,
                          padding: const EdgeInsets.symmetric(
                              horizontal: 8, vertical: 4),
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.05),
                            borderRadius: BorderRadius.circular(4),
                          ),
                          child: Text(
                            "${item['quantity']}",
                            style: const TextStyle(
                                color: Colors.white,
                                fontSize: 22,
                                fontWeight: FontWeight.bold),
                          ),
                        ),
                      ),
                      _buildActionButton(
                        icon: Icons.add_circle,
                        onPressed: () => onIncrement(item),
                        label: "Increase",
                      ),
                      const SizedBox(width: 24),
                      SizedBox(
                        width: 140, // Increased width slightly for commas
                        child: Text(
                          "₱${_formatter.format(breakdown['total'])}", // UPDATED: Number Format
                          textAlign: TextAlign.right,
                          style: const TextStyle(
                              color: Colors.white,
                              fontSize: 22,
                              fontWeight: FontWeight.bold),
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
          _CartFooter(
            grandTotal: grandTotal,
            onCharge: onCharge,
            formatter: _formatter, // Pass formatter to footer
          ),
        ],
      ),
    );
  }

  Widget _buildActionButton(
      {required IconData icon,
        required VoidCallback onPressed,
        required String label}) {
    return IconButton(
      icon: Icon(icon, color: Colors.white24, size: 32),
      onPressed: onPressed,
      tooltip: label,
      splashRadius: 24,
    );
  }
}

class _CartFooter extends StatelessWidget {
  final double grandTotal;
  final VoidCallback onCharge;
  final NumberFormat formatter; // REQUIRED for formatting

  const _CartFooter({
    required this.grandTotal,
    required this.onCharge,
    required this.formatter,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(25),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.2),
        borderRadius: const BorderRadius.vertical(bottom: Radius.circular(15)),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text("TOTAL AMOUNT",
                  style: TextStyle(
                      color: Colors.white54, fontSize: 16, letterSpacing: 1.2)),
              Text(
                "₱${formatter.format(grandTotal)}", // UPDATED: Number Format
                style: const TextStyle(
                    color: Colors.greenAccent,
                    fontSize: 44,
                    fontWeight: FontWeight.bold),
              ),
            ],
          ),
          SizedBox(
            height: 70,
            width: 320,
            child: ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.primary,
                foregroundColor: Colors.white,
                elevation: 0,
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(15)),
              ),
              onPressed: grandTotal > 0 ? onCharge : null,
              child: const Text(
                "CHARGE (F12)",
                style: TextStyle(fontSize: 24, fontWeight: FontWeight.bold),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _EmptyCartState extends StatelessWidget {
  const _EmptyCartState();

  @override
  Widget build(BuildContext context) {
    return const Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(Icons.shopping_cart_outlined, size: 64, color: Colors.white10),
          SizedBox(height: 16),
          Text(
            "CART IS EMPTY",
            style: TextStyle(
                color: Colors.white10,
                fontSize: 18,
                fontWeight: FontWeight.bold,
                letterSpacing: 2),
          ),
        ],
      ),
    );
  }
}