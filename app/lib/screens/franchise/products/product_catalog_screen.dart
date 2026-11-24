import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../../core/constants/app_constants.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/utils/formatters.dart';
import '../../../models/product.dart';
import '../../../providers/order_provider.dart';
import '../../../providers/product_provider.dart';
import '../../../widgets/common/app_button.dart';
import '../../../widgets/common/app_text_field.dart';
import '../../../widgets/common/error_view.dart';
import '../../../widgets/common/loading_view.dart';
import '../../../widgets/common/dashboard_ui.dart';
import '../../../widgets/common/product_catalog_views.dart';
import '../../../services/notification_service.dart';
import '../orders/create_order_screen.dart';

class ProductCatalogScreen extends StatefulWidget {
  const ProductCatalogScreen({super.key});

  @override
  State<ProductCatalogScreen> createState() => _ProductCatalogScreenState();
}

class _ProductCatalogScreenState extends State<ProductCatalogScreen> {
  final _searchController = TextEditingController();

  @override
  void initState() {
    super.initState();
    final provider = context.read<ProductProvider>();
    if (provider.categories.isEmpty) {
      provider.loadCategories();
    }
    provider.loadProducts(
      categoryId: provider.selectedCategory,
      silent: provider.products.isNotEmpty,
      resetFilters: false,
    );
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: dashboardCanvas,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppConstants.defaultPadding,
              AppConstants.defaultPadding,
              AppConstants.defaultPadding,
              0,
            ),
            child: AppSearchField(
              controller: _searchController,
              hint: 'Search products...',
              onChanged: (q) =>
                  context.read<ProductProvider>().filterProducts(q),
              onClear: () => context.read<ProductProvider>().filterProducts(''),
            ),
          ),
          const SizedBox(height: AppConstants.smallPadding),
          _buildCategoryChips(),
          const SizedBox(height: AppConstants.smallPadding),
          Expanded(child: _buildProductList()),
          _buildMiniCartBar(),
        ],
      ),
    );
  }

  Widget _buildCategoryChips() {
    return Consumer<ProductProvider>(
      builder: (context, provider, _) {
        if (provider.categories.isEmpty) return const SizedBox.shrink();

        return SizedBox(
          height: 40,
          child: ListView.separated(
            padding: const EdgeInsets.symmetric(
              horizontal: AppConstants.defaultPadding,
            ),
            scrollDirection: Axis.horizontal,
            itemCount: provider.categories.length + 1,
            separatorBuilder: (context, index) => const SizedBox(width: 8),
            itemBuilder: (context, index) {
              if (index == 0) {
                final isSelected = provider.selectedCategory == null;
                return FilterChip(
                  label: const Text('All'),
                  selected: isSelected,
                  onSelected: (_) => provider.selectCategory(null),
                  selectedColor: AppColors.primaryGreen,
                  labelStyle: TextStyle(
                    color: isSelected ? Colors.white : AppColors.textPrimary,
                    fontWeight: FontWeight.w500,
                    fontSize: 12,
                  ),
                  checkmarkColor: Colors.white,
                  side: BorderSide.none,
                );
              }

              final cat = provider.categories[index - 1];
              final isSelected = provider.selectedCategory == cat.id;
              return FilterChip(
                label: Text(cat.name),
                selected: isSelected,
                onSelected: (_) => provider.selectCategory(cat.id),
                selectedColor: AppColors.primaryGreen,
                labelStyle: TextStyle(
                  color: isSelected ? Colors.white : AppColors.textPrimary,
                  fontWeight: FontWeight.w500,
                  fontSize: 12,
                ),
                checkmarkColor: Colors.white,
                side: BorderSide.none,
              );
            },
          ),
        );
      },
    );
  }

  Widget _buildProductList() {
    return Consumer<ProductProvider>(
      builder: (context, provider, _) {
        if (provider.isLoading) {
          return const LoadingView(message: 'Loading products...');
        }

        if (provider.error != null) {
          return ErrorView(
            message: provider.error!,
            onRetry: () =>
                provider.loadProducts(categoryId: provider.selectedCategory),
          );
        }

        if (provider.products.isEmpty) {
          return const EmptyView(
            message: 'No products found',
            title: 'No Products',
            icon: Icons.inventory_2_outlined,
          );
        }

        return RefreshIndicator(
          onRefresh: () =>
              provider.loadProducts(categoryId: provider.selectedCategory),
          child: LayoutBuilder(
            builder: (context, constraints) {
              final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
              final columns = ((constraints.maxWidth - 32) / (146 * scale))
                  .floor()
                  .clamp(1, 4);
              return GridView.builder(
                padding: const EdgeInsets.fromLTRB(
                  AppConstants.defaultPadding,
                  0,
                  AppConstants.defaultPadding,
                  AppConstants.defaultPadding + 80,
                ),
                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: columns,
                  mainAxisSpacing: 12,
                  crossAxisSpacing: 12,
                  mainAxisExtent: 298.0 + ((scale - 1).clamp(0, 3) * 145),
                ),
                itemCount: provider.products.length,
                itemBuilder: (context, index) =>
                    _buildProductCard(provider.products[index]),
              );
            },
          ),
        );
      },
    );
  }

  Widget _buildProductCard(Product product) => ProductCatalogueCard(
    product: product,
    onOpen: () => _openProduct(product),
    footer: _orderControls(product),
  );

  Widget _orderControls(Product product) => Consumer<OrderProvider>(
    builder: (context, provider, _) {
      final quantity = provider.cartItems[product.id] ?? 0;
      if (quantity > 0) return _buildStepper(product.id, quantity);
      return FilledButton(
        onPressed: () => _addToOrder(product),
        style: FilledButton.styleFrom(
          minimumSize: const Size(0, 44),
          backgroundColor: dashboardForest,
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
          ),
        ),
        child: const Text(
          'Add to cart',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
        ),
      );
    },
  );

  Widget _buildStepper(String productId, int quantity) {
    final provider = context.read<OrderProvider>();
    return Container(
      height: 44,
      decoration: BoxDecoration(
        color: AppColors.primaryGreen.withAlpha(18),
        border: Border.all(color: AppColors.primaryGreen.withAlpha(80)),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          // Minus button
          Material(
            color: Colors.transparent,
            child: InkWell(
              onTap: () => provider.updateCartQuantity(productId, quantity - 1),
              borderRadius: const BorderRadius.only(
                topLeft: Radius.circular(7),
                bottomLeft: Radius.circular(7),
              ),
              child: const SizedBox(
                width: 44,
                height: 44,
                child: Icon(
                  Icons.remove_rounded,
                  size: 16,
                  color: AppColors.primaryGreen,
                ),
              ),
            ),
          ),
          // Quantity display
          Expanded(
            child: Text(
              '$quantity',
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontWeight: FontWeight.w800,
                fontSize: 13,
                color: AppColors.primaryGreen,
              ),
            ),
          ),
          // Plus button
          Material(
            color: AppColors.primaryGreen,
            borderRadius: const BorderRadius.only(
              topRight: Radius.circular(7),
              bottomRight: Radius.circular(7),
            ),
            child: InkWell(
              onTap: () => provider.updateCartQuantity(productId, quantity + 1),
              borderRadius: const BorderRadius.only(
                topRight: Radius.circular(7),
                bottomRight: Radius.circular(7),
              ),
              child: const SizedBox(
                width: 44,
                height: 44,
                child: Icon(Icons.add_rounded, size: 16, color: Colors.white),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMiniCartBar() {
    return Consumer<OrderProvider>(
      builder: (context, provider, _) {
        if (provider.cartItems.isEmpty) return const SizedBox.shrink();

        final products = context.read<ProductProvider>().allProducts;
        final total = provider.getCartTotal(products);
        final count = provider.cartItems.values.fold(
          0,
          (sum, qty) => sum + qty,
        );

        return Container(
          width: double.infinity,
          padding: const EdgeInsets.all(AppConstants.defaultPadding),
          decoration: const BoxDecoration(
            color: Colors.white,
            boxShadow: [
              BoxShadow(
                color: AppColors.shadow,
                blurRadius: 10,
                offset: Offset(0, -3),
              ),
            ],
          ),
          child: SafeArea(
            top: false,
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: AppColors.primaryGreen.withAlpha(26),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: const Icon(
                    Icons.shopping_cart,
                    color: AppColors.primaryGreen,
                    size: 20,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '$count item${count == 1 ? '' : 's'} in cart',
                        style: const TextStyle(
                          fontSize: 12,
                          color: AppColors.textSecondary,
                        ),
                      ),
                      Text(
                        Formatters.currency(total),
                        style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          color: AppColors.textPrimary,
                        ),
                      ),
                    ],
                  ),
                ),
                AppButton(
                  label: 'View Cart',
                  onPressed: () => _openCart(),
                  icon: Icons.arrow_forward,
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  void _openCart() {
    Navigator.of(
      context,
    ).push(MaterialPageRoute(builder: (_) => const CreateOrderScreen()));
  }

  void _addToOrder(Product product) {
    context.read<OrderProvider>().addToCart(product.id, 1);
    AppNotify.success(
      context,
      '${product.name} added',
      'Item added to cart. Tap to view cart.',
      onTap: _openCart,
    );
  }

  void _openProduct(Product product) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => ProductDetailsScreen(
          product: product,
          orderControls: (_) => _orderControls(product),
        ),
      ),
    );
  }
}
