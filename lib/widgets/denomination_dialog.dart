import 'package:flutter/material.dart';
import '../core/app_colors.dart';

class DenominationDialog extends StatefulWidget {
  const DenominationDialog({super.key});

  @override
  State<DenominationDialog> createState() => _DenominationDialogState();
}

class _DenominationDialogState extends State<DenominationDialog> {
  final Map<String, int> denominations = {
    '1000': 0, '500': 0, '200': 0, '100': 0, '50': 0,
    '20': 0, '10': 0, '5': 0, '1': 0, '0.25': 0
  };

  double get totalCash => denominations.entries
      .map((e) => double.parse(e.key) * e.value)
      .reduce((a, b) => a + b);

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: const Color(0xFF0F172A),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      title: const Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text("Cash Count", style: TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.bold)),
          SizedBox(height: 4),
          Text("Count physical cash in drawer", style: TextStyle(color: Colors.white38, fontSize: 13)),
        ],
      ),
      content: SizedBox(
        width: 380,
        child: SingleChildScrollView(
          child: Column(
            children: denominations.keys.map((key) {
              return Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Row(
                  children: [
                    // Bill/Coin Label
                    Container(
                      width: 80,
                      padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 12),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.03),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        "₱$key",
                        style: const TextStyle(color: Colors.white70, fontWeight: FontWeight.w600),
                        textAlign: TextAlign.center,
                      ),
                    ),
                    const SizedBox(width: 15),
                    // Quantity Input
                    Expanded(
                      child: TextField(
                        style: const TextStyle(color: Colors.white, fontSize: 16),
                        keyboardType: TextInputType.number,
                        decoration: InputDecoration(
                          hintText: "Qty",
                          hintStyle: const TextStyle(color: Colors.white24),
                          isDense: true,
                          filled: true,
                          fillColor: Colors.white.withValues(alpha: 0.05), // Modern 3.27+ Syntax
                          contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(8),
                            borderSide: BorderSide.none,
                          ),
                          focusedBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(8),
                            borderSide: BorderSide(color: AppColors.primary.withValues(alpha: 0.5)),
                          ),
                        ),
                        onChanged: (val) {
                          setState(() {
                            denominations[key] = int.tryParse(val) ?? 0;
                          });
                        },
                      ),
                    ),
                  ],
                ),
              );
            }).toList(),
          ),
        ),
      ),
      actionsPadding: const EdgeInsets.fromLTRB(24, 0, 24, 20),
      actions: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text("TOTAL COUNTED", style: TextStyle(color: Colors.white38, fontSize: 10, letterSpacing: 0.5)),
                Text(
                  "₱${totalCash.toStringAsFixed(2)}",
                  style: const TextStyle(color: Colors.greenAccent, fontSize: 20, fontWeight: FontWeight.bold),
                ),
              ],
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.primary,
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 16),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                elevation: 0,
              ),
              onPressed: () => Navigator.pop(context, {'total': totalCash, 'bills': denominations}),
              child: const Text("Next", style: TextStyle(fontWeight: FontWeight.bold)),
            ),
          ],
        ),
      ],
    );
  }
}