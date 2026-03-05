// lib/pages/products_page.dart

import 'package:flutter/material.dart';
import '../../core/app_colors.dart'; // Assuming you have your AppColors defined
import '../../widgets/side_nav_bar.dart'; // We'll reuse the side navigation

class ProductsPage extends StatefulWidget {
  const ProductsPage({super.key});

  @override
  State<ProductsPage> createState() => _ProductsPage();
}

class _ProductsPage extends State<ProductsPage> {

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      body: Row(
        children: [
          const SideNavBar(), // Your existing navigation bar
          Expanded(
            child: Padding(
              padding: const EdgeInsets.all(32.0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Page Header
                  Text(
                    'Product Management',
                    style: TextStyle(
                      fontSize: 28,
                      fontWeight: FontWeight.bold,
                      color: AppColors.textLight,
                    ),
                  ),
                  const SizedBox(height: 24),

                  const SizedBox(height: 24),
                  // TODO: Add product list here

                  const Center(
                    child: Text(
                      'Product List will be displayed here.',
                      style: TextStyle(color: AppColors.textFaded),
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
