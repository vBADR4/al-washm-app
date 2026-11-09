import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import 'data.dart';
import 'store.dart';
import 'widgets.dart';

typedef ProductImagePicker = Future<XFile?> Function();

String _problem(Object error) => error is StateError
    ? error.message.toString()
    : 'تعذر حفظ التغييرات. تحقق من الاتصال وصلاحية الحساب ثم أعد المحاولة.';

/// Converts a decimal price to integer halalas without floating-point rounding.
int? parseProductPrice(String value) {
  const arabic = '٠١٢٣٤٥٦٧٨٩';
  final normalized = value
      .trim()
      .split('')
      .map((character) {
        final digit = arabic.indexOf(character);
        return digit < 0 ? character : '$digit';
      })
      .join()
      .replaceAll('٫', '.')
      .replaceAll(',', '.');
  if (!RegExp(r'^\d{1,7}(?:\.\d{1,2})?$').hasMatch(normalized)) return null;
  final parts = normalized.split('.');
  return int.parse(parts[0]) * 100 +
      (parts.length == 1 ? 0 : int.parse(parts[1].padRight(2, '0')));
}

class ProductManagementScreen extends StatelessWidget {
  const ProductManagementScreen({
    super.key,
    required this.repository,
    this.imagePicker,
  });
  final ContentRepository repository;
  final ProductImagePicker? imagePicker;

  Future<void> _edit(BuildContext context, [ContentItem? item]) =>
      Navigator.of(context).push<void>(
        MaterialPageRoute<void>(
          builder: (_) => ProductEditorScreen(
            repository: repository,
            item: item,
            imagePicker: imagePicker,
          ),
        ),
      );

  Future<void> _hide(BuildContext context, ContentItem item) async {
    try {
      await repository.save(
        ContentItem(
          id: item.id,
          kind: 'product',
          title: item.title,
          body: item.body,
          imageUrl: item.imageUrl,
          sourceDate: item.sourceDate,
          verifiedAt: item.verifiedAt,
          published: false,
          details: {...item.details, 'editor_modified': true},
        ),
      );
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('أُخفي المنتج من المتجر.')),
        );
      }
    } catch (error) {
      if (context.mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(_problem(error))));
      }
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: repository,
    builder: (context, _) {
      final canEdit =
          repository.isAdmin || (repository.isLocal && repository.localEditor);
      final products = repository.ofKind('product', includeDrafts: true);
      return Scaffold(
        backgroundColor: storeBackground,
        appBar: AppBar(title: const Text('إدارة المنتجات')),
        body: SafeArea(
          child: !canEdit
              ? const Padding(
                  padding: EdgeInsets.all(20),
                  child: StoreEmptyState(
                    title: 'الإدارة للمسؤولين فقط',
                    message: 'سجّل الدخول بحساب مسؤول معتمد لإدارة المنتجات.',
                  ),
                )
              : ListView(
                  padding: const EdgeInsets.fromLTRB(18, 18, 18, 30),
                  children: [
                    const Text(
                      'منتجات المتجر',
                      style: TextStyle(
                        color: storeText,
                        fontSize: 24,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      repository.isLocal
                          ? 'تجربة محلية؛ لا تُنشر التغييرات خارج هذا الجهاز.'
                          : 'المنتجات المنشورة فقط تظهر للمشجعين.',
                      style: const TextStyle(color: storeMuted, height: 1.7),
                    ),
                    const SizedBox(height: 18),
                    FilledButton.icon(
                      key: const ValueKey('add-product'),
                      onPressed: () => _edit(context),
                      icon: const Icon(Icons.add_rounded),
                      label: const Text('إضافة منتج'),
                    ),
                    const SizedBox(height: 20),
                    if (products.isEmpty)
                      const StoreEmptyState(
                        title: 'لا توجد منتجات بعد',
                        message: 'أضف أول منتج وحدد صورته وسعره ورابط شرائه.',
                      ),
                    for (final item in products)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 12),
                        child: Card(
                          color: storeCard,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(18),
                            side: const BorderSide(color: storeLine),
                          ),
                          child: Padding(
                            padding: const EdgeInsets.all(12),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    ClipRRect(
                                      borderRadius: BorderRadius.circular(12),
                                      child: ClubImage(
                                        url: item.imageUrl,
                                        width: 64,
                                        height: 64,
                                        fallbackIcon:
                                            Icons.shopping_bag_outlined,
                                      ),
                                    ),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            item.title,
                                            style: const TextStyle(
                                              color: storeText,
                                              fontWeight: FontWeight.w700,
                                            ),
                                          ),
                                          const SizedBox(height: 5),
                                          Text(
                                            productPriceHalalas(item) == null
                                                ? 'السعر غير محدد'
                                                : formatProductPrice(
                                                    productPriceHalalas(item)!,
                                                  ),
                                            style: const TextStyle(
                                              color: storeOrange,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 12),
                                Wrap(
                                  spacing: 12,
                                  runSpacing: 8,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  children: [
                                    Text(
                                      item.published
                                          ? 'منشور'
                                          : 'مخفي عن المشجعين',
                                      style: TextStyle(
                                        color: item.published
                                            ? storeOrange
                                            : storeMuted,
                                        fontSize: 12,
                                      ),
                                    ),
                                    Text(
                                      productIsAvailable(item)
                                          ? 'متوفر'
                                          : 'غير متوفر',
                                      style: const TextStyle(
                                        color: storeMuted,
                                        fontSize: 12,
                                      ),
                                    ),
                                    TextButton.icon(
                                      onPressed: () => _edit(context, item),
                                      icon: const Icon(
                                        Icons.edit_outlined,
                                        size: 18,
                                      ),
                                      label: const Text('تعديل'),
                                    ),
                                    if (item.published)
                                      TextButton.icon(
                                        onPressed: () => _hide(context, item),
                                        icon: const Icon(
                                          Icons.visibility_off_outlined,
                                          size: 18,
                                        ),
                                        label: const Text('إخفاء'),
                                      ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
        ),
      );
    },
  );
}

class ProductEditorScreen extends StatefulWidget {
  const ProductEditorScreen({
    super.key,
    required this.repository,
    this.item,
    this.imagePicker,
  });
  final ContentRepository repository;
  final ContentItem? item;
  final ProductImagePicker? imagePicker;

  @override
  State<ProductEditorScreen> createState() => _ProductEditorScreenState();
}

class _ProductEditorScreenState extends State<ProductEditorScreen> {
  final _form = GlobalKey<FormState>();
  late final TextEditingController _name, _description, _price, _purchaseUrl;
  String? _imageUrl;
  bool _published = false, _available = true, _busy = false;
  String? _error, _imageError;

  bool get _canEdit =>
      widget.repository.isAdmin ||
      (widget.repository.isLocal && widget.repository.localEditor);

  @override
  void initState() {
    super.initState();
    final item = widget.item;
    final halalas = item == null ? null : productPriceHalalas(item);
    _name = TextEditingController(text: item?.title ?? '');
    _description = TextEditingController(text: item?.body ?? '');
    _price = TextEditingController(
      text: halalas == null
          ? ''
          : '${halalas ~/ 100}.${(halalas % 100).toString().padLeft(2, '0')}',
    );
    _purchaseUrl = TextEditingController(
      text: item?.value('purchase_url') ?? '',
    );
    _imageUrl = item?.imageUrl;
    _published = item?.published ?? false;
    _available = item == null || productIsAvailable(item);
  }

  @override
  void dispose() {
    for (final controller in [_name, _description, _price, _purchaseUrl]) {
      controller.dispose();
    }
    super.dispose();
  }

  Future<void> _pickImage() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final file =
          await (widget.imagePicker?.call() ??
              ImagePicker().pickImage(
                source: ImageSource.gallery,
                maxWidth: 2000,
                imageQuality: 88,
              ));
      if (file == null) return;
      final uploaded = await widget.repository.uploadImage(file);
      if (mounted) {
        setState(() {
          _imageUrl = uploaded;
          _imageError = null;
        });
      }
    } catch (error) {
      // The previous image remains selected if picking or uploading fails.
      if (mounted) setState(() => _error = _problem(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  bool _validImage() {
    final image = _imageUrl?.trim() ?? '';
    if (image.isEmpty) return false;
    if (image.startsWith('assets/')) return true;
    if (widget.repository.isLocal && image.startsWith('data:image/')) {
      return true;
    }
    final uri = Uri.tryParse(image);
    return uri?.scheme == 'https' && (uri?.host.isNotEmpty ?? false);
  }

  Future<void> _save() async {
    setState(() {
      _error = null;
      _imageError = _published && !_validImage()
          ? 'ارفع صورة المنتج قبل النشر.'
          : null;
    });
    if (!_form.currentState!.validate() || _imageError != null) return;
    setState(() => _busy = true);
    try {
      final previous = widget.item;
      await widget.repository.save(
        ContentItem(
          id:
              previous?.id ??
              'product-${DateTime.now().microsecondsSinceEpoch}',
          kind: 'product',
          title: _name.text.trim(),
          body: _description.text.trim(),
          imageUrl: _imageUrl,
          sourceDate: previous?.sourceDate ?? DateTime.now().toUtc(),
          published: _published,
          details: {
            ...?previous?.details,
            'price_halalas': parseProductPrice(_price.text)!,
            'available': _available,
            'purchase_url': _purchaseUrl.text.trim(),
            'editor_modified': true,
          },
        ),
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            widget.repository.isLocal
                ? 'حُفظ المنتج على هذا الجهاز فقط.'
                : 'تم حفظ المنتج.',
          ),
        ),
      );
      Navigator.pop(context);
    } catch (error) {
      if (mounted) setState(() => _error = _problem(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _field({
    required String keyName,
    required TextEditingController controller,
    required String label,
    String? hint,
    int lines = 1,
    TextInputType? keyboard,
    String? Function(String?)? validator,
  }) => Padding(
    padding: const EdgeInsets.only(bottom: 18),
    child: TextFormField(
      key: ValueKey(keyName),
      controller: controller,
      enabled: !_busy,
      minLines: lines,
      maxLines: lines == 1 ? 1 : lines + 2,
      keyboardType: keyboard,
      validator: validator,
      style: const TextStyle(color: storeText),
      decoration: InputDecoration(
        labelText: label,
        hintText: hint,
        labelStyle: const TextStyle(color: storeMuted),
        hintStyle: const TextStyle(color: storeMuted),
        filled: true,
        fillColor: storeCard,
      ),
    ),
  );

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: storeBackground,
    appBar: AppBar(
      title: Text(widget.item == null ? 'إضافة منتج' : 'تعديل المنتج'),
    ),
    body: SafeArea(
      child: !_canEdit
          ? const Padding(
              padding: EdgeInsets.all(20),
              child: StoreEmptyState(
                title: 'الإدارة للمسؤولين فقط',
                message: 'يلزم حساب مسؤول معتمد لتعديل المنتجات.',
              ),
            )
          : Form(
              key: _form,
              child: ListView(
                padding: const EdgeInsets.fromLTRB(18, 18, 18, 30),
                children: [
                  if (_error != null)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 16),
                      child: Text(
                        _error!,
                        style: const TextStyle(color: Color(0xFFFFB8A5)),
                      ),
                    ),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(20),
                    child: ClubImage(
                      url: _imageUrl,
                      height: 190,
                      fit: BoxFit.contain,
                      fallbackIcon: Icons.add_photo_alternate_outlined,
                    ),
                  ),
                  const SizedBox(height: 10),
                  OutlinedButton.icon(
                    key: const ValueKey('upload-product-image'),
                    onPressed: _busy ? null : _pickImage,
                    icon: const Icon(Icons.add_photo_alternate_outlined),
                    label: const Text('رفع صورة المنتج'),
                  ),
                  if (_imageError != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Text(
                        _imageError!,
                        style: const TextStyle(color: Color(0xFFFFB8A5)),
                      ),
                    ),
                  const SizedBox(height: 24),
                  _field(
                    keyName: 'product-name',
                    controller: _name,
                    label: 'اسم المنتج',
                    validator: (value) => (value?.trim().isEmpty ?? true)
                        ? 'أدخل اسم المنتج.'
                        : value!.trim().length > 150
                        ? 'اختصر الاسم إلى 150 حرفًا.'
                        : null,
                  ),
                  _field(
                    keyName: 'product-description',
                    controller: _description,
                    label: 'وصف المنتج',
                    lines: 3,
                    keyboard: TextInputType.multiline,
                    validator: (value) =>
                        _published && (value?.trim().isEmpty ?? true)
                        ? 'أضف وصف المنتج قبل النشر.'
                        : (value?.length ?? 0) > 4000
                        ? 'الوصف أطول من الحد المسموح.'
                        : null,
                  ),
                  _field(
                    keyName: 'product-price',
                    controller: _price,
                    label: 'السعر بالريال السعودي',
                    hint: '149.50',
                    keyboard: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    validator: (value) => parseProductPrice(value ?? '') == null
                        ? 'أدخل سعرًا صحيحًا بمنزلتين عشريتين كحد أقصى.'
                        : null,
                  ),
                  _field(
                    keyName: 'product-purchase-url',
                    controller: _purchaseUrl,
                    label: 'رابط المنتج في بلو ستور',
                    hint: 'https://…',
                    keyboard: TextInputType.url,
                    validator: (value) =>
                        ((_published || (value?.trim().isNotEmpty ?? false)) &&
                            !validProductPurchaseUrl(value ?? ''))
                        ? 'أدخل رابط شراء HTTPS صالحًا.'
                        : null,
                  ),
                  SwitchListTile(
                    key: const ValueKey('product-available'),
                    contentPadding: EdgeInsets.zero,
                    value: _available,
                    onChanged: _busy
                        ? null
                        : (value) => setState(() => _available = value),
                    title: const Text(
                      'متوفر للشراء',
                      style: TextStyle(color: storeText),
                    ),
                    subtitle: const Text(
                      'عند إيقافه يظهر المنتج دون إتاحة الشراء.',
                      style: TextStyle(color: storeMuted),
                    ),
                  ),
                  SwitchListTile(
                    key: const ValueKey('product-published'),
                    contentPadding: EdgeInsets.zero,
                    value: _published,
                    onChanged: _busy
                        ? null
                        : (value) => setState(() => _published = value),
                    title: const Text(
                      'نشر في المتجر',
                      style: TextStyle(color: storeText),
                    ),
                    subtitle: const Text(
                      'المنتج المخفي يظهر للمسؤول المعتمد فقط.',
                      style: TextStyle(color: storeMuted),
                    ),
                  ),
                  const SizedBox(height: 20),
                  FilledButton.icon(
                    key: const ValueKey('save-product'),
                    onPressed: _busy ? null : _save,
                    icon: const Icon(Icons.save_outlined),
                    label: Text(_busy ? 'جارٍ الحفظ…' : 'حفظ المنتج'),
                  ),
                ],
              ),
            ),
    ),
  );
}
