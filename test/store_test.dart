import 'dart:convert';

import 'package:alwashm_app/data.dart';
import 'package:alwashm_app/product_editor.dart';
import 'package:alwashm_app/store.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _png =
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+jJxkAAAAASUVORK5CYII=';

Widget _host(Widget child, {double scale = 1}) => MaterialApp(
  locale: const Locale('ar'),
  supportedLocales: const [Locale('ar')],
  localizationsDelegates: GlobalMaterialLocalizations.delegates,
  theme: ThemeData.dark(useMaterial3: true),
  builder: (context, child) => MediaQuery(
    data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)),
    child: child!,
  ),
  home: child,
);

Future<ContentRepository> _repository(WidgetTester tester) async {
  SharedPreferences.setMockInitialValues({});
  final repository = ContentRepository(
    preferences: await SharedPreferences.getInstance(),
  );
  await tester.runAsync(repository.initialize);
  repository.enableLocalEditor();
  addTearDown(() async {
    await tester.pumpWidget(const SizedBox.shrink());
    repository.dispose();
  });
  return repository;
}

Future<void> _show(WidgetTester tester, Key key) async {
  await tester.scrollUntilVisible(
    find.byKey(key),
    220,
    scrollable: find.byType(Scrollable).first,
  );
  await tester.pumpAndSettle();
}

Future<void> _enter(WidgetTester tester, String key, String value) async {
  await _show(tester, ValueKey(key));
  await tester.enterText(find.byKey(ValueKey(key)), value);
  await tester.pump();
}

ContentItem _product({bool published = true, bool available = true}) =>
    ContentItem(
      id: 'test-store-product',
      kind: 'product',
      title: 'قميص اختبار الوشم',
      body: 'وصف منتج للاختبار فقط.',
      imageUrl: 'assets/images/club_logo.png',
      published: published,
      details: {
        'price_halalas': 14950,
        'available': available,
        'purchase_url': 'https://example.com/blue-store/product',
      },
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'product prices preserve halalas and purchase links accept only HTTPS',
    () {
      expect(parseProductPrice('149.50'), 14950);
      expect(parseProductPrice('١٤٩٫٥٠'), 14950);
      expect(parseProductPrice('12.5'), 1250);
      expect(parseProductPrice('0'), 0);
      for (final value in ['-1', '1.005', 'NaN', '', '1e3']) {
        expect(parseProductPrice(value), isNull);
      }
      expect(formatProductPrice(14950), '149.50 ر.س');
      expect(validProductPurchaseUrl('https://example.com/product/1'), isTrue);
      expect(validProductPurchaseUrl('http://example.com/product/1'), isFalse);
      expect(validProductPurchaseUrl('javascript:alert(1)'), isFalse);
      expect(
        validProductPurchaseUrl('https://user:password@example.com/product'),
        isFalse,
      );
    },
  );

  testWidgets(
    'admin adds a product with uploaded image and it appears in the fan store',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final repository = await _repository(tester);
      Future<XFile?> picker() async =>
          XFile.fromData(base64Decode(_png), name: 'test.png');
      await tester.pumpWidget(
        _host(
          Scaffold(
            appBar: AppBar(
              actions: [
                Builder(
                  builder: (context) => IconButton(
                    tooltip: 'إدارة المنتجات',
                    onPressed: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => ProductManagementScreen(
                          repository: repository,
                          imagePicker: picker,
                        ),
                      ),
                    ),
                    icon: const Icon(Icons.inventory_2_outlined),
                  ),
                ),
              ],
            ),
            body: StoreScreen(repository: repository),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('منتجات الوشم قريبًا'), findsOneWidget);
      await tester.tap(find.byTooltip('إدارة المنتجات'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('add-product')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('upload-product-image')));
      await tester.pumpAndSettle();
      await _enter(tester, 'product-name', 'قميص اختبار الوشم');
      await _enter(
        tester,
        'product-description',
        'قميص تجريبي لرحلة إضافة منتج ونشره.',
      );
      await _enter(tester, 'product-price', '149.50');
      await _enter(
        tester,
        'product-purchase-url',
        'https://example.com/blue-store/product',
      );
      tester.testTextInput.hide();
      await _show(tester, const ValueKey('product-published'));
      await tester.tap(find.byKey(const ValueKey('product-published')));
      await _show(tester, const ValueKey('save-product'));
      await tester.tap(find.byKey(const ValueKey('save-product')));
      for (
        var attempt = 0;
        attempt < 100 &&
            repository.ofKind('product', includeDrafts: true).isEmpty;
        attempt++
      ) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 25)),
        );
        await tester.pump();
      }
      await tester.pumpAndSettle();
      expect(
        repository.ofKind('product', includeDrafts: true),
        hasLength(1),
        reason: tester
            .widgetList<Text>(find.byType(Text))
            .map((text) => text.data ?? '')
            .join(' | '),
      );
      final product = repository.ofKind('product').single;
      expect(product.title, 'قميص اختبار الوشم');
      expect(product.details['price_halalas'], 14950);
      expect(product.imageUrl, startsWith('data:image/png;base64,'));
      expect(
        find.byType(ProductManagementScreen),
        findsOneWidget,
        reason: tester
            .widgetList<Text>(find.byType(Text))
            .map((text) => text.data ?? '')
            .join(' | '),
      );
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      expect(find.text('قميص اختبار الوشم'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('قميص اختبار الوشم'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.text('قميص اختبار الوشم'));
      await tester.pumpAndSettle();
      expect(find.byType(ProductDetailScreen), findsOneWidget);
      expect(find.text('149.50 ر.س'), findsOneWidget);
      expect(
        tester
            .widget<FilledButton>(find.byKey(const ValueKey('buy-product')))
            .onPressed,
        isNotNull,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'unavailable cannot be purchased and hidden product disappears from an open detail',
    (tester) async {
      tester.view.physicalSize = const Size(320, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final repository = await _repository(tester);
      await tester.runAsync(() => repository.save(_product(available: false)));
      await tester.pumpWidget(
        _host(
          ProductDetailScreen(item: _product(), repository: repository),
          scale: 2,
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('غير متوفر حاليًا'), findsOneWidget);
      expect(
        tester
            .widget<FilledButton>(find.byKey(const ValueKey('buy-product')))
            .onPressed,
        isNull,
      );
      expect(tester.takeException(), isNull);
      await tester.runAsync(() => repository.save(_product(published: false)));
      await tester.pumpAndSettle();
      expect(find.text('المنتج غير متاح'), findsOneWidget);
      expect(find.byKey(const ValueKey('buy-product')), findsNothing);
      expect(repository.ofKind('product'), isEmpty);
      expect(repository.ofKind('product', includeDrafts: true), hasLength(1));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('failed image upload preserves the existing product picture', (
    tester,
  ) async {
    final repository = await _repository(tester);
    await tester.runAsync(() => repository.save(_product()));
    await tester.pumpWidget(
      _host(
        Scaffold(
          body: Builder(
            builder: (context) => FilledButton(
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => ProductEditorScreen(
                    repository: repository,
                    item: _product(),
                    imagePicker: () async =>
                        throw StateError('تعذر رفع صورة الاختبار'),
                  ),
                ),
              ),
              child: const Text('تعديل للاختبار'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('تعديل للاختبار'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('upload-product-image')));
    await tester.pumpAndSettle();
    expect(find.text('تعذر رفع صورة الاختبار'), findsOneWidget);
    await _show(tester, const ValueKey('save-product'));
    await tester.tap(find.byKey(const ValueKey('save-product')));
    await tester.pumpAndSettle();
    expect(
      repository.ofKind('product').single.imageUrl,
      'assets/images/club_logo.png',
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'product editor denies non-admin and store remains clear at320px double text',
    (tester) async {
      tester.view.physicalSize = const Size(320, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final repository = await _repository(tester);
      repository.localEditor = false;
      await tester.pumpWidget(
        _host(ProductEditorScreen(repository: repository)),
      );
      await tester.pumpAndSettle();
      expect(find.text('الإدارة للمسؤولين فقط'), findsOneWidget);
      expect(find.byKey(const ValueKey('save-product')), findsNothing);
      repository.items = [_product(), _product(published: false)];
      await tester.pumpWidget(
        _host(Scaffold(body: StoreScreen(repository: repository)), scale: 2),
      );
      await tester.pumpAndSettle();
      expect(find.byType(ProductCard), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
