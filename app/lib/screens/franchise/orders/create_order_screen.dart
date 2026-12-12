import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../../services/tap_vibration_settings.dart';
import 'package:provider/provider.dart';
import '../../../core/constants/app_constants.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/utils/formatters.dart';
import '../../../providers/order_provider.dart';
import '../../../providers/product_provider.dart';
import '../../../widgets/common/app_button.dart';
import '../../../widgets/common/app_card.dart';
import '../../../widgets/common/error_view.dart';
import '../../../widgets/common/loading_view.dart';
import '../../../services/notification_service.dart';
import 'order_detail_screen.dart';

class CreateOrderScreen extends StatefulWidget {
  const CreateOrderScreen({super.key, this.initialSearch = ''});

  final String initialSearch;

  @override
  State<CreateOrderScreen> createState() => _CreateOrderScreenState();
}

class _CreateOrderScreenState extends State<CreateOrderScreen> {
  bool _isSubmitting = false;
  late bool _choosingProducts;
  late final TextEditingController _search;

  @override
  void initState() {
    super.initState();
    _search = TextEditingController(text: widget.initialSearch);
    _choosingProducts =
        widget.initialSearch.isNotEmpty ||
        context.read<OrderProvider>().cartItems.isEmpty;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        context.read<ProductProvider>().loadProducts(resetFilters: false);
      }
    });
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  /// 'credit' = pay later within the credit limit; 'cash' = pay (mobile
  /// money / bank) before the warehouse dispatches.
  String _paymentTerms = 'credit';

  Widget _paymentChoice(String value, String label) {
    final selected = _paymentTerms == value;
    return ChoiceChip(
      label: Text(label),
      selected: selected,
      showCheckmark: false,
      labelStyle: TextStyle(
        color: selected ? Colors.white : AppColors.textPrimary,
        fontWeight: FontWeight.w600,
      ),
      selectedColor: AppColors.primaryGreen,
      backgroundColor: Colors.white,
      side: const BorderSide(color: AppColors.primaryGreen),
      onSelected: (_) {
        nonAndroidTapFeedback(HapticFeedback.selectionClick);
        setState(() => _paymentTerms = value);
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Create Order'),
        actions: [
          IconButton(
            icon: Icon(
              _choosingProducts ? Icons.shopping_cart_outlined : Icons.add,
            ),
            onPressed: () =>
                setState(() => _choosingProducts = !_choosingProducts),
            tooltip: _choosingProducts ? 'Review order' : 'Add products',
          ),
        ],
      ),
      body: LoadingOverlay(
        isLoading: _isSubmitting,
        child: Column(
          children: [
            Expanded(
              child: _choosingProducts
                  ? _buildProductChoices()
                  : _buildCartBody(),
            ),
            if (!_choosingProducts) _buildOrderSummary(),
          ],
        ),
      ),
    );
  }

  Widget _buildProductChoices() {
    final provider = context.watch<ProductProvider>();
    final orders = context.watch<OrderProvider>();
    final products = provider.allProducts
        .where((product) => product.matchesCatalogue(_search.text))
        .toList();
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.all(16),
          child: TextField(
            controller: _search,
            onChanged: (_) => setState(() {}),
            decoration: const InputDecoration(
              labelText: 'Search by trade name or SKU',
              prefixIcon: Icon(Icons.search),
            ),
          ),
        ),
        if (provider.isLoading) const LinearProgressIndicator(),
        if (provider.error != null)
          TextButton(
            onPressed: () => provider.loadProducts(resetFilters: false),
            child: const Text('Retry loading products'),
          ),
        Expanded(
          child: products.isEmpty && !provider.isLoading
              ? const Center(child: Text('No matching products'))
              : ListView.builder(
                  itemCount: products.length,
                  itemBuilder: (_, index) {
                    final p = products[index];
                    final count = orders.cartItems[p.id];
                    return ListTile(
                      title: Text(p.displayTradeName),
                      subtitle: Text(
                        [
                          if (p.sku?.isNotEmpty == true) p.sku!,
                          if (p.displayPackSize.isNotEmpty) p.displayPackSize,
                          Formatters.currency(p.getPriceForQuantity(1)),
                        ].join(' · '),
                      ),
                      trailing: TextButton(
                        onPressed: () => orders.addToCart(p.id, 1),
                        child: Text(count == null ? 'Add' : 'Add ($count)'),
                      ),
                    );
                  },
                ),
        ),
        if (orders.cartItems.isNotEmpty)
          SafeArea(
            minimum: const EdgeInsets.all(16),
            child: FilledButton(
              onPressed: () => setState(() => _choosingProducts = false),
              child: const Text('Review order'),
            ),
          ),
      ],
    );
  }

  Widget _buildCartBody() {
    return Consumer<OrderProvider>(
      builder: (context, provider, _) {
        final entries = provider.cartItems.entries.toList();

        if (entries.isEmpty) {
          return const EmptyView(
            message: 'Your cart is empty. Browse products to add items.',
            title: 'No Items in Cart',
            icon: Icons.shopping_cart_outlined,
          );
        }

        return ListView.separated(
          padding: const EdgeInsets.all(AppConstants.defaultPadding),
          itemCount: entries.length,
          separatorBuilder: (context, index) => const SizedBox(height: 8),
          itemBuilder: (context, index) =>
              _buildCartItemCard(context, entries[index]),
        );
      },
    );
  }

  Widget _buildCartItemCard(
    BuildContext context,
    MapEntry<String, int> cartEntry,
  ) {
    final productId = cartEntry.key;
    final quantity = cartEntry.value;
    final products = context.read<ProductProvider>().allProducts;
    final product = products.where((p) => p.id == productId).firstOrNull;
    final applicableSlab = product?.getApplicableSlab(quantity);
    final unitPrice = product?.getPriceForQuantity(quantity) ?? 0;
    final totalPrice = unitPrice * quantity;
    final productName = product?.displayTradeName ?? 'Unknown Product';
    final packLabel = [
      product?.sku,
      product?.displayPackSize,
    ].whereType<String>().where((value) => value.isNotEmpty).join(' · ');

    return AppCard(
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      productName,
                      style: const TextStyle(
                        fontWeight: FontWeight.w600,
                        fontSize: 14,
                        color: AppColors.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      packLabel,
                      style: const TextStyle(
                        fontSize: 12,
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              IconButton(
                icon: const Icon(
                  Icons.delete_outline,
                  size: 20,
                  color: AppColors.error,
                ),
                onPressed: () =>
                    context.read<OrderProvider>().removeFromCart(productId),
              ),
            ],
          ),
          if (applicableSlab != null) ...[
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              decoration: BoxDecoration(
                color: AppColors.primaryGreen.withAlpha(26),
                borderRadius: BorderRadius.circular(6),
              ),
              child: Text(
                'Slab: ${applicableSlab.displayLabel} @ ${Formatters.currency(applicableSlab.pricePerUnit)}/unit',
                style: const TextStyle(
                  fontSize: 11,
                  color: AppColors.primaryGreen,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
          ],
          const SizedBox(height: 12),
          Row(
            children: [
              _buildQuantitySelector(context, productId, quantity),
              const Spacer(),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  if (applicableSlab != null)
                    Text(
                      Formatters.currency(product?.standardPrice ?? 0),
                      style: const TextStyle(
                        fontSize: 11,
                        color: AppColors.textLight,
                        decoration: TextDecoration.lineThrough,
                      ),
                    ),
                  Text(
                    Formatters.currency(totalPrice),
                    style: const TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 15,
                      color: AppColors.primaryGreen,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildQuantitySelector(
    BuildContext context,
    String productId,
    int currentQuantity,
  ) {
    return Container(
      decoration: BoxDecoration(
        border: Border.all(color: AppColors.border),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          InkWell(
            onTap: currentQuantity > 1
                ? () => context.read<OrderProvider>().updateCartQuantity(
                    productId,
                    currentQuantity - 1,
                  )
                : null,
            child: Container(
              padding: const EdgeInsets.all(6),
              child: Icon(
                Icons.remove,
                size: 16,
                color: currentQuantity > 1
                    ? AppColors.primaryGreen
                    : AppColors.textLight,
              ),
            ),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Text(
              '$currentQuantity',
              style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
            ),
          ),
          InkWell(
            onTap: () => context.read<OrderProvider>().updateCartQuantity(
              productId,
              currentQuantity + 1,
            ),
            child: Container(
              padding: const EdgeInsets.all(6),
              child: const Icon(
                Icons.add,
                size: 16,
                color: AppColors.primaryGreen,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildOrderSummary() {
    return Consumer<OrderProvider>(
      builder: (context, provider, _) {
        final items = provider.cartItems;
        final products = context.read<ProductProvider>().allProducts;
        final total = provider.getCartTotal(products);

        return Container(
          padding: const EdgeInsets.all(AppConstants.defaultPadding),
          decoration: const BoxDecoration(
            color: Colors.white,
            boxShadow: [
              BoxShadow(
                color: AppColors.shadow,
                blurRadius: 8,
                offset: Offset(0, -2),
              ),
            ],
          ),
          child: SafeArea(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  spacing: 12,
                  children: [
                    Expanded(
                      child: Text(
                        'Total (${items.length} items)',
                        style: const TextStyle(
                          fontSize: 14,
                          color: AppColors.textSecondary,
                        ),
                      ),
                    ),
                    Flexible(
                      child: Text(
                        Formatters.currency(total),
                        textAlign: TextAlign.end,
                        style: const TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w700,
                          color: AppColors.textPrimary,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Wrap(
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 8,
                  children: [
                    const Text(
                      'Payment:',
                      style: TextStyle(
                        fontSize: 13,
                        color: AppColors.textSecondary,
                      ),
                    ),
                    _paymentChoice('credit', 'Credit'),
                    _paymentChoice('cash', 'Cash'),
                  ],
                ),
                const SizedBox(height: 12),
                SizedBox(
                  width: double.infinity,
                  child: AppButton(
                    label: 'Submit Order',
                    isLoading: _isSubmitting,
                    onPressed: items.isEmpty ? null : _submitOrder,
                    icon: Icons.send,
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Future<void> _submitOrder() async {
    setState(() => _isSubmitting = true);

    try {
      final provider = context.read<OrderProvider>();
      final products = context.read<ProductProvider>().products;
      final cartItems = provider.getCartItems();
      final items = cartItems.map((entry) {
        final product = products
            .where((p) => p.id == entry['product_id'])
            .firstOrNull;
        final qty = (entry['quantity'] as num).toInt();
        final unitPrice = product?.getPriceForQuantity(qty) ?? 0;
        return {
          'product_id': entry['product_id'],
          'quantity': qty,
          'unit_price': unitPrice,
          'total_price': unitPrice * qty,
          'product_name': product?.name ?? '',
          'category_name': product?.categoryName ?? '',
        };
      }).toList();
      final totalAmount = provider.getCartTotal(products);

      final success = await provider.createOrder({
        'items': items,
        'total_amount': totalAmount,
        'payment_terms': _paymentTerms,
      });
      if (!mounted) return;

      if (success) {
        final created = provider.lastCreatedOrder;
        final navigator = Navigator.of(context);
        AppNotify.orderUpdate(
          context,
          'Order placed! We\u2019ll review and confirm it shortly.',
        );
        navigator.pop();
        if (created != null) {
          navigator.push(
            MaterialPageRoute(
              builder: (_) => OrderDetailScreen(orderId: created.id),
            ),
          );
        }
      } else {
        AppNotify.error(
          context,
          'Order Failed',
          provider.error ?? 'Failed to submit order. Please try again.',
        );
      }
    } catch (e) {
      if (!mounted) return;
      AppNotify.error(
        context,
        'Order Error',
        'Something went wrong: ${e.toString().replaceFirst('Exception: ', '')}',
      );
    } finally {
      if (mounted) setState(() => _isSubmitting = false);
    }
  }
}
