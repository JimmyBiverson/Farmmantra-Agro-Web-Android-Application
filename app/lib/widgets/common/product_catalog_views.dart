import 'package:flutter/material.dart';

import '../../core/utils/formatters.dart';
import '../../models/product.dart';
import 'dashboard_ui.dart';
import 'product_image.dart';

class ProductCatalogueCard extends StatelessWidget {
  const ProductCatalogueCard({
    super.key,
    required this.product,
    required this.onOpen,
    this.footer,
    this.horizontal = false,
  });

  final Product product;
  final VoidCallback onOpen;
  final Widget? footer;
  final bool horizontal;

  @override
  Widget build(BuildContext context) {
    final photo = ProductImage(
      imageUrl: product.imageUrl,
      productName: product.name,
      height: horizontal ? 112 : 124,
      width: horizontal ? 100 : double.infinity,
      fit: BoxFit.contain,
      backgroundColor: const Color(0xffeaf0df),
      borderRadius: horizontal ? 12 : 0,
    );
    final text = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      spacing: 5,
      children: [
        Text(
          product.categoryName.isEmpty ? 'Product' : product.categoryName,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(
            color: Color(0xff41624e),
            fontSize: 11,
            fontWeight: FontWeight.w700,
          ),
        ),
        Text(
          product.name,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(
            color: dashboardForest,
            fontSize: 16,
            fontWeight: FontWeight.w800,
            height: 1.12,
          ),
        ),
        if (product.packagingDetails?.isNotEmpty == true ||
            product.unitOfMeasure.isNotEmpty)
          Text(
            product.packagingDetails?.isNotEmpty == true
                ? product.packagingDetails!
                : 'Per ${product.unitOfMeasure.toLowerCase()}',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(color: Color(0xff536359), fontSize: 12),
          ),
        Text(
          Formatters.currency(product.standardPrice),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(
            color: dashboardForest,
            fontWeight: FontWeight.w800,
            fontSize: 15,
          ),
        ),
        if (horizontal && product.sku?.isNotEmpty == true)
          Text(
            product.sku!,
            style: const TextStyle(color: Color(0xff536359), fontSize: 11),
          ),
      ],
    );
    return Material(
      color: const Color(0xfffffff8),
      shape: RoundedRectangleBorder(
        side: const BorderSide(color: Color(0xffdae2d3)),
        borderRadius: BorderRadius.circular(18),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onOpen,
        child: horizontal
            ? Padding(
                padding: const EdgeInsets.all(12),
                child: Row(
                  spacing: 12,
                  children: [
                    photo,
                    Expanded(child: text),
                    const Icon(
                      Icons.chevron_right,
                      color: dashboardForest,
                      size: 20,
                    ),
                  ],
                ),
              )
            : Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Stack(
                    children: [
                      photo,
                      if (product.priceSlabs.isNotEmpty)
                        const Positioned(
                          top: 8,
                          left: 8,
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              color: dashboardLime,
                              borderRadius: BorderRadius.all(
                                Radius.circular(25),
                              ),
                            ),
                            child: Padding(
                              padding: EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 4,
                              ),
                              child: Text(
                                'Volume pricing',
                                style: TextStyle(
                                  color: dashboardForest,
                                  fontSize: 9,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.all(10),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [text, ?footer],
                      ),
                    ),
                  ),
                ],
              ),
      ),
    );
  }
}

class ProductDetailsScreen extends StatefulWidget {
  const ProductDetailsScreen({
    super.key,
    required this.product,
    this.orderControls,
  });

  final Product product;
  final WidgetBuilder? orderControls;

  @override
  State<ProductDetailsScreen> createState() => _ProductDetailsScreenState();
}

class _ProductDetailsScreenState extends State<ProductDetailsScreen> {
  int _selectedImage = 0;
  final _gallery = PageController();

  @override
  void dispose() {
    _gallery.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final product = widget.product;
    final urls = {
      ?product.imageUrl,
      ...product.imageUrls,
    }.where((url) => url.isNotEmpty).toList();
    final details = [
      ('Product code', product.sku),
      ('Pack size', product.packagingDetails),
      ('Unit', product.unitOfMeasure),
      ('Active ingredient', product.activeIngredient),
      ('Batch number', product.batchNumber),
      ('Manufactured', Formatters.date(product.manufacturedAt)),
      ('Expiry date', Formatters.date(product.expiresAt)),
    ].where((detail) => detail.$2?.trim().isNotEmpty == true);

    return Scaffold(
      backgroundColor: dashboardCanvas,
      appBar: AppBar(title: const Text('Product details')),
      body: Column(
        children: [
          Expanded(
            child: DashboardScaffold(
              children: [
                DashboardPanel(
                  color: const Color(0xffeaf0df),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    spacing: 10,
                    children: [
                      SizedBox(
                        height: 222,
                        child: PageView.builder(
                          controller: _gallery,
                          itemCount: urls.isEmpty ? 1 : urls.length,
                          onPageChanged: (index) =>
                              setState(() => _selectedImage = index),
                          itemBuilder: (context, index) => ProductImage(
                            imageUrl: urls.isEmpty ? null : urls[index],
                            productName: product.name,
                            height: 222,
                            fit: BoxFit.contain,
                            backgroundColor: const Color(0xffeaf0df),
                          ),
                        ),
                      ),
                      if (urls.length > 1)
                        SizedBox(
                          height: 54,
                          child: ListView.separated(
                            scrollDirection: Axis.horizontal,
                            itemCount: urls.length,
                            separatorBuilder: (_, _) =>
                                const SizedBox(width: 8),
                            itemBuilder: (_, index) => Tooltip(
                              message: 'Photo ${index + 1}',
                              child: InkWell(
                                borderRadius: BorderRadius.circular(8),
                                onTap: () => _gallery.animateToPage(
                                  index,
                                  duration: const Duration(milliseconds: 200),
                                  curve: Curves.easeOut,
                                ),
                                child: Container(
                                  padding: const EdgeInsets.all(2),
                                  decoration: BoxDecoration(
                                    border: Border.all(
                                      color: _selectedImage == index
                                          ? dashboardForest
                                          : Colors.transparent,
                                      width: 2,
                                    ),
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  child: ProductImage(
                                    imageUrl: urls[index],
                                    height: 46,
                                    width: 46,
                                    fit: BoxFit.contain,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                if (product.categoryName.isNotEmpty)
                  Text(
                    product.categoryName,
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: Color(0xff41624e),
                    ),
                  ),
                Semantics(
                  header: true,
                  child: Text(
                    product.name,
                    style: const TextStyle(
                      color: dashboardForest,
                      fontSize: 29,
                      fontWeight: FontWeight.w800,
                      height: 1.1,
                    ),
                  ),
                ),
                DashboardHero(
                  label: 'Franchise price',
                  value: Formatters.currency(product.standardPrice),
                  subtitle: product.packagingDetails?.isNotEmpty == true
                      ? product.packagingDetails
                      : null,
                ),
                DashboardPanel(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: 10,
                    children: [
                      const DashboardHeading('Selling prices'),
                      Row(
                        spacing: 10,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            child: DashboardMetric(
                              'Retailer',
                              Formatters.currency(product.retailPrice),
                            ),
                          ),
                          Expanded(
                            child: DashboardMetric(
                              'Farmer',
                              Formatters.currency(product.farmerPrice),
                            ),
                          ),
                        ],
                      ),
                      if (Formatters.date(product.priceChangedAt).isNotEmpty)
                        Text(
                          'Prices updated ${Formatters.date(product.priceChangedAt)}',
                        ),
                    ],
                  ),
                ),
                if (product.priceSlabs.isNotEmpty)
                  DashboardPanel(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: 10,
                      children: [
                        const DashboardHeading('Volume pricing'),
                        for (final slab in product.priceSlabs)
                          _ProductDetailRow(
                            slab.displayLabel,
                            '${Formatters.currency(slab.pricePerUnit)} / unit',
                          ),
                      ],
                    ),
                  ),
                if (details.isNotEmpty ||
                    product.description?.trim().isNotEmpty == true)
                  DashboardPanel(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: 10,
                      children: [
                        const DashboardHeading('Product information'),
                        for (final detail in details)
                          _ProductDetailRow(detail.$1, detail.$2!),
                        if (product.description?.trim().isNotEmpty == true)
                          Text(
                            product.description!,
                            style: const TextStyle(height: 1.4),
                          ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
          if (widget.orderControls != null)
            Material(
              color: const Color(0xfffffff8),
              elevation: 1,
              child: SafeArea(
                top: false,
                minimum: const EdgeInsets.fromLTRB(16, 10, 16, 8),
                child: SizedBox(
                  width: double.infinity,
                  child: widget.orderControls!(context),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _ProductDetailRow extends StatelessWidget {
  const _ProductDetailRow(this.label, this.value);

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Row(
    spacing: 10,
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Expanded(
        child: Text(label, style: const TextStyle(fontWeight: FontWeight.w700)),
      ),
      Expanded(flex: 2, child: Text(value, textAlign: TextAlign.end)),
    ],
  );
}
