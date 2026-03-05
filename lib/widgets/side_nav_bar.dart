import 'package:flutter/material.dart';
import '../core/app_colors.dart';

class SideNavBar extends StatelessWidget {
  const SideNavBar({super.key});

  @override
  Widget build(BuildContext context) {
    // Detects the current active route name
    final String? currentRoute = ModalRoute.of(context)?.settings.name;

    return Container(
      color: AppColors.cardBackground,
      padding: const EdgeInsets.symmetric(vertical: 24),
      child: Column(
        children: [
          // LOGO (Top)
          _buildNavIcon(
            icon: Icons.storefront_rounded,
            label: "Jumong",
            isActive: false,
            onTap: () {},
          ),
          const SizedBox(height: 10),
          const Divider(color: Colors.white10, indent: 15, endIndent: 15),

          Expanded(
            child: SingleChildScrollView(
              child: Column(
                children: [
                  // 1. POS / HOME
                  _buildNavIcon(
                    icon: Icons.home_filled,
                    label: "POS",
                    isActive: currentRoute == '/' || currentRoute == null,
                    onTap: () {
                      if (currentRoute != '/' && currentRoute != null) {
                        Navigator.pushNamedAndRemoveUntil(context, '/', (route) => false);
                      }
                    },
                  ),

                  // 2. INVENTORY / STOCK
                  _buildNavIcon(
                    icon: Icons.inventory_2_outlined,
                    label: "Stock",
                    isActive: currentRoute == '/inventory',
                    onTap: () {
                      if (currentRoute != '/inventory') {
                        Navigator.pushNamed(context, '/inventory');
                      }
                    },
                  ),

                  // 3. REPORTS
                  _buildNavIcon(
                    icon: Icons.assessment_outlined,
                    label: "Reports",
                    isActive: currentRoute == '/reports',
                    onTap: () {
                      if (currentRoute != '/reports') {
                        Navigator.pushNamed(context, '/reports');
                      }
                    },
                  ),

                  // 4. RECEIVING
                  _buildNavIcon(
                    icon: Icons.add_business_rounded,
                    label: "Receive",
                    isActive: currentRoute == '/receiving',
                    onTap: () {
                      if (currentRoute != '/receiving') {
                        Navigator.pushNamed(context, '/receiving');
                      }
                    },
                  ),

                  // 5. SALES HISTORY
                  _buildNavIcon(
                    icon: Icons.receipt_long,
                    label: "Sales",
                    isActive: currentRoute == '/receipts',
                    onTap: () {
                      if (currentRoute != '/receipts') {
                        Navigator.pushNamed(context, '/receipts');
                      }
                    },
                  ),

                  // 6. PRINTER SETTINGS (ADD THIS)
                  _buildNavIcon(
                    icon: Icons.print_outlined,
                    label: "Printer",
                    isActive: currentRoute == '/printer-settings',
                    onTap: () {
                      if (currentRoute != '/printer-settings') {
                        Navigator.pushNamed(context, '/printer-settings');
                      }
                    },
                  ),
                ],
              ),
            ),
          ),

          // Version Info
          const Padding(
            padding: EdgeInsets.only(bottom: 10),
            child: Text("v1.0.4", style: TextStyle(color: Colors.white10, fontSize: 10)),
          )
        ],
      ),
    );
  }

  Widget _buildNavIcon({
    required IconData icon,
    required String label,
    required bool isActive,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        width: 65,
        padding: const EdgeInsets.symmetric(vertical: 12),
        margin: const EdgeInsets.symmetric(vertical: 4),
        decoration: BoxDecoration(
          color: isActive ? AppColors.primary : Colors.transparent,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
                icon,
                color: isActive ? Colors.white : Colors.white54,
                size: 22
            ),
            const SizedBox(height: 4),
            Text(
              label,
              style: TextStyle(
                color: isActive ? Colors.white : Colors.white54,
                fontSize: 10,
                fontWeight: isActive ? FontWeight.bold : FontWeight.normal,
              ),
            ),
          ],
        ),
      ),
    );
  }
}