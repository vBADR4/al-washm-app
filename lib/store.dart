import 'package:flutter/material.dart';

import 'data.dart';
import 'widgets.dart';

const storeBackground = Color(0xFF112440);
const storeCard = Color(0xFF1A3253);
const storeOrange = Color(0xFFFF9B43);
const storeText = Color(0xFFF4F7FC);
const storeMuted = Color(0xFFB8C9DF);
const storeLine = Color(0xFF304B6D);

bool validProductPurchaseUrl(String value) {
  final uri = Uri.tryParse(value.trim());
  return uri != null &&
      uri.scheme == 'https' &&
      uri.host.contains('.') &&
      uri.userInfo.isEmpty &&
      !value.contains(RegExp(r'\s'));
}

int? productPriceHalalas(ContentItem item) {
  final value = item.details['price_halalas'];
  return value is int && value >= 0 ? value : null;
}

String formatProductPrice(int halalas) {
  final riyals = halalas ~/ 100;
  final fractions = halalas % 100;
  return '${fractions == 0 ? '$riyals' : '$riyals.${fractions.toString().padLeft(2, '0')}'} ر.س';
}

bool productIsAvailable(ContentItem item) => item.details['available'] == true;

class StoreScreen extends StatelessWidget {
  const StoreScreen({super.key, required this.repository});
  final ContentRepository repository;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: repository,
    builder: (context, _) {
      final products = repository.ofKind('product');
      return ColoredBox(
        color: storeBackground,
        child: RefreshIndicator(
          color: storeOrange,
          onRefresh: repository.refresh,
          child: SingleChildScrollView(
            key: const PageStorageKey('store-page'),
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(16, 20, 16, 32),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const _StoreHeader(),
                const SizedBox(height: 24),
                Row(
                  children: [
                    const Expanded(
                      child: Text(
                        'منتجات الوشم',
                        style: TextStyle(
                          color: storeText,
                          fontSize: 20,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    Text(
                      '${products.length} منتج',
                      style: const TextStyle(color: storeMuted, fontSize: 12),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                if (products.isEmpty)
                  const StoreEmptyState(
                    title: 'منتجات الوشم قريبًا',
                    message: 'ستظهر المنتجات هنا عند نشرها من إدارة المتجر.',
                  )
                else
                  LayoutBuilder(
                    builder: (context, constraints) {
                      final largeText =
                          MediaQuery.textScalerOf(context).scale(1) > 1.4;
                      final columns = constraints.maxWidth < 335 || largeText
                          ? 1
                          : 2;
                      final width =
                          (constraints.maxWidth - (columns - 1) * 12) / columns;
                      return Wrap(
                        spacing: 12,
                        runSpacing: 14,
                        children: [
                          for (final product in products)
                            SizedBox(
                              width: width,
                              child: ProductCard(
                                item: product,
                                onTap: () => Navigator.of(context).push(
                                  MaterialPageRoute<void>(
                                    builder: (_) => ProductDetailScreen(
                                      item: product,
                                      repository: repository,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                        ],
                      );
                    },
                  ),
                const SizedBox(height: 22),
                const Text(
                  'يكتمل الطلب والدفع في بلو ستور عبر رابط المنتج.',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: storeMuted,
                    fontSize: 12,
                    height: 1.6,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    },
  );
}

class _StoreHeader extends StatelessWidget {
  const _StoreHeader();

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(22),
    decoration: BoxDecoration(
      gradient: const LinearGradient(
        colors: [Color(0xFF23446E), storeCard],
        begin: Alignment.topRight,
        end: Alignment.bottomLeft,
      ),
      borderRadius: BorderRadius.circular(24),
      border: Border.all(color: storeLine),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: storeOrange,
            borderRadius: BorderRadius.circular(16),
          ),
          child: const Icon(
            Icons.shopping_bag_outlined,
            color: storeBackground,
            size: 28,
          ),
        ),
        const SizedBox(height: 18),
        const Text(
          'متجر الوشم',
          style: TextStyle(
            color: storeText,
            fontSize: 28,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 6),
        const Text(
          'انتماؤك… في كل تفصيلة',
          style: TextStyle(color: storeMuted, fontSize: 15),
        ),
        const SizedBox(height: 16),
        Container(
          height: 3,
          width: 54,
          decoration: BoxDecoration(
            color: storeOrange,
            borderRadius: BorderRadius.circular(3),
          ),
        ),
      ],
    ),
  );
}

class ProductCard extends StatelessWidget {
  const ProductCard({super.key, required this.item, required this.onTap});
  final ContentItem item;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final price = productPriceHalalas(item);
    final available = productIsAvailable(item);
    return Card(
      color: storeCard,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: const BorderSide(color: storeLine),
      ),
      child: InkWell(
        onTap: onTap,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            AspectRatio(
              aspectRatio: 1.1,
              child: ClubImage(
                url: item.imageUrl,
                semanticLabel: item.title,
                fallbackIcon: Icons.shopping_bag_outlined,
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    item.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: storeText,
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      height: 1.5,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    price == null
                        ? 'السعر غير متاح'
                        : formatProductPrice(price),
                    style: const TextStyle(
                      color: storeOrange,
                      fontSize: 19,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 9),
                  Text(
                    available ? 'متوفر الآن' : 'غير متوفر حاليًا',
                    style: TextStyle(
                      color: available ? storeMuted : const Color(0xFFFFB8A5),
                      fontSize: 11,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class ProductDetailScreen extends StatelessWidget {
  const ProductDetailScreen({
    super.key,
    required this.item,
    required this.repository,
  });
  final ContentItem item;
  final ContentRepository repository;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: repository,
    builder: (context, _) {
      final visible = repository
          .ofKind('product')
          .where((value) => value.id == item.id)
          .firstOrNull;
      final price = visible == null ? null : productPriceHalalas(visible);
      final canBuy =
          visible != null &&
          productIsAvailable(visible) &&
          price != null &&
          validProductPurchaseUrl(visible.value('purchase_url'));
      return Scaffold(
        backgroundColor: storeBackground,
        appBar: AppBar(title: const Text('تفاصيل المنتج')),
        body: SafeArea(
          child: visible == null
              ? const Padding(
                  padding: EdgeInsets.all(20),
                  child: StoreEmptyState(
                    title: 'المنتج غير متاح',
                    message: 'هذا المنتج غير منشور حاليًا.',
                  ),
                )
              : SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(18, 16, 18, 30),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      ClipRRect(
                        borderRadius: BorderRadius.circular(24),
                        child: AspectRatio(
                          aspectRatio: 1,
                          child: ClubImage(
                            url: visible.imageUrl,
                            semanticLabel: visible.title,
                            fallbackIcon: Icons.shopping_bag_outlined,
                          ),
                        ),
                      ),
                      const SizedBox(height: 24),
                      Text(
                        visible.title,
                        style: const TextStyle(
                          color: storeText,
                          fontSize: 26,
                          fontWeight: FontWeight.w700,
                          height: 1.4,
                        ),
                      ),
                      const SizedBox(height: 10),
                      Text(
                        price == null
                            ? 'السعر غير متاح'
                            : formatProductPrice(price),
                        style: const TextStyle(
                          color: storeOrange,
                          fontSize: 25,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 12),
                      Text(
                        productIsAvailable(visible)
                            ? 'متوفر الآن'
                            : 'غير متوفر حاليًا',
                        style: const TextStyle(color: storeMuted, fontSize: 14),
                      ),
                      const Padding(
                        padding: EdgeInsets.symmetric(vertical: 20),
                        child: Divider(color: storeLine),
                      ),
                      const Text(
                        'عن المنتج',
                        style: TextStyle(
                          color: storeText,
                          fontSize: 17,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 10),
                      Text(
                        visible.body,
                        style: const TextStyle(
                          color: storeMuted,
                          fontSize: 15,
                          height: 1.9,
                        ),
                      ),
                      const SizedBox(height: 28),
                      FilledButton.icon(
                        key: const ValueKey('buy-product'),
                        onPressed: canBuy
                            ? () => openContentUrl(
                                context,
                                visible.value('purchase_url'),
                              )
                            : null,
                        style: FilledButton.styleFrom(
                          backgroundColor: storeOrange,
                          foregroundColor: storeBackground,
                          disabledBackgroundColor: storeLine,
                          disabledForegroundColor: storeMuted,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 18,
                            vertical: 17,
                          ),
                        ),
                        icon: const Icon(Icons.open_in_new_rounded, size: 20),
                        label: const Text('اشترِ من بلو ستور'),
                      ),
                      const SizedBox(height: 12),
                      const Text(
                        'ستنتقل إلى بلو ستور لإكمال الطلب والدفع.',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: storeMuted,
                          fontSize: 12,
                          height: 1.7,
                        ),
                      ),
                    ],
                  ),
                ),
        ),
      );
    },
  );
}

class StoreEmptyState extends StatelessWidget {
  const StoreEmptyState({
    super.key,
    required this.title,
    required this.message,
  });
  final String title, message;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 30),
    decoration: BoxDecoration(
      color: storeCard,
      border: Border.all(color: storeLine),
      borderRadius: BorderRadius.circular(22),
    ),
    child: Column(
      children: [
        const Icon(Icons.shopping_bag_outlined, color: storeOrange, size: 38),
        const SizedBox(height: 14),
        Text(
          title,
          textAlign: TextAlign.center,
          style: const TextStyle(
            color: storeText,
            fontSize: 19,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 8),
        Text(
          message,
          textAlign: TextAlign.center,
          style: const TextStyle(color: storeMuted, fontSize: 13, height: 1.7),
        ),
      ],
    ),
  );
}
