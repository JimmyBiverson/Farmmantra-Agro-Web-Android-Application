import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../../core/refresh/auto_refresh_mixin.dart';
import '../../core/utils/formatters.dart';
import '../../features/operations/data/operations_api.dart';
import '../../features/operations/presentation/workspace_ui.dart';
import '../../models/product.dart';
import '../../services/api/api_service.dart';

const _sources = {'import': 'Import', 'local_purchase': 'Local Purchase'};
const _receiptPath = 'staff/warehouse-receipts';
final _isoDate = DateFormat('yyyy-MM-dd');

class WarehouseReceivingScreen extends StatefulWidget {
  const WarehouseReceivingScreen({super.key, this.api});

  final OperationsApi? api;

  @override
  State<WarehouseReceivingScreen> createState() =>
      _WarehouseReceivingScreenState();
}

class _WarehouseReceivingScreenState extends State<WarehouseReceivingScreen> {
  final _form = GlobalKey<FormState>();
  final _supplier = TextEditingController();
  final _reference = TextEditingController();
  final _notes = TextEditingController();
  final _items = [_StockLine()];
  final _receiptKey =
      'android-${DateTime.now().microsecondsSinceEpoch}-${Random.secure().nextInt(1 << 30)}';
  late final OperationsApi _api;
  late Future<List<Product>> _products;
  String _source = 'import';
  DateTime _received = DateTime.now();
  bool _posting = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _api = widget.api ?? operationsApi(context);
    _products = context.read<ApiService>().getProducts();
  }

  @override
  void dispose() {
    _api.dispose();
    _supplier.dispose();
    _reference.dispose();
    _notes.dispose();
    for (final item in _items) {
      item.dispose();
    }
    super.dispose();
  }

  Future<void> _post() async {
    if (_posting || !_form.currentState!.validate()) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Confirm physical receipt'),
        content: const Text(
          'Confirm the accepted quantities are physically at the central warehouse. Posting adds those quantities to stock.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Review'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Post receipt'),
          ),
        ],
      ),
    );
    if (!mounted || confirmed != true || _posting) return;
    setState(() {
      _posting = true;
      _error = null;
    });
    try {
      final response = await _api.post(_receiptPath, {
        'source': _source,
        'supplier': _supplier.text.trim(),
        'reference': _reference.text.trim(),
        'received_at': _isoDate.format(_received),
        'idempotency_key': _receiptKey,
        if (_notes.text.trim().isNotEmpty) 'notes': _notes.text.trim(),
        'items': _items.map((line) => line.payload).toList(),
      });
      BusinessDataRefresh.publish('stock');
      if (!mounted) return;
      final receipt = response['data'];
      final number = receipt is Map ? receipt['receipt_number'] : null;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            number == null
                ? 'Warehouse receipt posted'
                : 'Receipt $number posted',
          ),
        ),
      );
      setState(() => _posting = false);
      Navigator.of(context).pop();
    } catch (error) {
      if (mounted) {
        setState(() {
          _error = operationError(error);
          _posting = false;
        });
      }
    }
  }

  void _remove(int index) {
    final removed = _items[index];
    setState(() => _items.removeAt(index));
    WidgetsBinding.instance.addPostFrameCallback((_) => removed.dispose());
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: !_posting,
      child: FutureBuilder<List<Product>>(
        future: _products,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          final products = snapshot.data;
          if (products == null) {
            return Center(
              child: OutlinedButton.icon(
                onPressed: () => setState(
                  () => _products = context.read<ApiService>().getProducts(),
                ),
                icon: const Icon(Icons.refresh),
                label: const Text('Retry loading products'),
              ),
            );
          }
          if (products.isEmpty) {
            return const Center(
              child: Text('No active products are available.'),
            );
          }
          return Form(
            key: _form,
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'Central warehouse',
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                  const SizedBox(height: 6),
                  const Text(
                    'Record goods that have arrived from an import or a local supplier.',
                  ),
                  const SizedBox(height: 14),
                  DropdownButtonFormField<String>(
                    initialValue: _source,
                    decoration: const InputDecoration(labelText: 'Source'),
                    items: _sources.entries
                        .map(
                          (source) => DropdownMenuItem(
                            value: source.key,
                            child: Text(source.value),
                          ),
                        )
                        .toList(),
                    onChanged: _posting
                        ? null
                        : (value) => setState(() => _source = value!),
                  ),
                  _textField(
                    _supplier,
                    'Supplier',
                    enabled: !_posting,
                    mandatory: true,
                  ),
                  _textField(
                    _reference,
                    _source == 'import'
                        ? 'Shipment reference'
                        : 'Invoice reference',
                    enabled: !_posting,
                    mandatory: true,
                  ),
                  _dateField(
                    context,
                    'Date received',
                    _received,
                    _posting
                        ? null
                        : (value) => setState(() => _received = value),
                  ),
                  _textField(
                    _notes,
                    'Receipt notes',
                    enabled: !_posting,
                    maxLength: 2000,
                  ),
                  const SizedBox(height: 18),
                  for (var i = 0; i < _items.length; i++)
                    _StockLineFields(
                      key: ObjectKey(_items[i]),
                      line: _items[i],
                      index: i,
                      products: products,
                      enabled: !_posting,
                      onRemove: _items.length > 1 && !_posting
                          ? () => _remove(i)
                          : null,
                    ),
                  OutlinedButton.icon(
                    onPressed: !_posting && _items.length < 50
                        ? () => setState(() => _items.add(_StockLine()))
                        : null,
                    icon: const Icon(Icons.add),
                    label: const Text('Add product or batch'),
                  ),
                  if (_error != null) ...[
                    const SizedBox(height: 10),
                    Text(
                      _error!,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                  ],
                  const SizedBox(height: 14),
                  FilledButton.icon(
                    onPressed: _posting ? null : _post,
                    icon: const Icon(Icons.inventory_2_outlined),
                    label: Text(
                      _posting ? 'Posting receipt…' : 'Review and post',
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

class _StockLine {
  final batch = TextEditingController();
  final received = TextEditingController();
  final accepted = TextEditingController();
  final cost = TextEditingController();
  final notes = TextEditingController();
  String? productId;
  DateTime? expiry;

  Map<String, Object> get payload => {
    'product_id': productId!,
    'batch_number': batch.text.trim(),
    'received_quantity': received.text.trim(),
    'accepted_quantity': accepted.text.trim(),
    if (expiry != null) 'expires_at': _isoDate.format(expiry!),
    if (cost.text.trim().isNotEmpty) 'unit_cost': cost.text.trim(),
    if (notes.text.trim().isNotEmpty) 'notes': notes.text.trim(),
  };

  void dispose() {
    batch.dispose();
    received.dispose();
    accepted.dispose();
    cost.dispose();
    notes.dispose();
  }
}

class _StockLineFields extends StatefulWidget {
  const _StockLineFields({
    super.key,
    required this.line,
    required this.index,
    required this.products,
    required this.enabled,
    this.onRemove,
  });

  final _StockLine line;
  final int index;
  final List<Product> products;
  final bool enabled;
  final VoidCallback? onRemove;

  @override
  State<_StockLineFields> createState() => _StockLineFieldsState();
}

class _StockLineFieldsState extends State<_StockLineFields> {
  @override
  Widget build(BuildContext context) {
    final line = widget.line;
    final received = double.tryParse(line.received.text.trim());
    final accepted = double.tryParse(line.accepted.text.trim());
    final shortfall =
        received != null && accepted != null && received > accepted;
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Product line ${widget.index + 1}',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
                if (widget.onRemove != null)
                  IconButton(
                    tooltip: 'Remove line',
                    onPressed: widget.onRemove,
                    icon: const Icon(Icons.close),
                  ),
              ],
            ),
            DropdownButtonFormField<String>(
              initialValue: line.productId,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Product / SKU'),
              items: [
                for (final product in widget.products)
                  DropdownMenuItem(
                    value: product.id,
                    child: Text(
                      [
                        product.name,
                        if (product.sku != null) product.sku!,
                      ].join(' · '),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
              ],
              validator: (value) => value == null ? 'Select a product' : null,
              onChanged: widget.enabled
                  ? (value) => line.productId = value
                  : null,
            ),
            _textField(
              line.batch,
              'Batch / lot',
              enabled: widget.enabled,
              mandatory: true,
            ),
            _dateField(
              context,
              'Expiry (optional)',
              line.expiry,
              widget.enabled
                  ? (value) => setState(() => line.expiry = value)
                  : null,
            ),
            _quantityField(line.received, 'Quantity received', minimum: 0.01),
            _quantityField(
              line.accepted,
              'Quantity accepted',
              check: (value) => received != null && value > received
                  ? 'Cannot exceed quantity received'
                  : null,
            ),
            if (shortfall)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  'Not accepted · ${Formatters.quantity(received - accepted)}',
                ),
              ),
            _textField(
              line.notes,
              shortfall ? 'Damage or discrepancy reason' : 'Line notes',
              enabled: widget.enabled,
              mandatory: shortfall,
              maxLength: 1000,
            ),
            _quantityField(
              line.cost,
              'Unit cost (UGX, optional)',
              isOptional: true,
            ),
          ],
        ),
      ),
    );
  }

  Widget _quantityField(
    TextEditingController controller,
    String label, {
    double minimum = 0,
    bool isOptional = false,
    String? Function(double)? check,
  }) => Padding(
    padding: const EdgeInsets.only(top: 10),
    child: TextFormField(
      controller: controller,
      enabled: widget.enabled,
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      decoration: InputDecoration(labelText: label),
      onChanged: (_) => setState(() {}),
      validator: (value) {
        final text = value?.trim() ?? '';
        if (isOptional && text.isEmpty) return null;
        final number = double.tryParse(text);
        if (number == null ||
            !number.isFinite ||
            number < minimum ||
            !RegExp(r'^\d+(\.\d{1,2})?$').hasMatch(text)) {
          return 'Enter a quantity with up to two decimal places';
        }
        return check?.call(number);
      },
    ),
  );
}

Widget _textField(
  TextEditingController controller,
  String label, {
  required bool enabled,
  bool mandatory = false,
  int maxLength = 255,
}) => Padding(
  padding: const EdgeInsets.only(top: 10),
  child: TextFormField(
    controller: controller,
    enabled: enabled,
    maxLength: maxLength,
    decoration: InputDecoration(labelText: label, counterText: ''),
    validator: (value) =>
        mandatory && (value?.trim().isEmpty ?? true) ? 'Enter $label' : null,
  ),
);

Widget _dateField(
  BuildContext context,
  String label,
  DateTime? date,
  ValueChanged<DateTime>? onChanged,
) {
  final today = DateTime.now();
  final latest = label == 'Date received'
      ? today
      : DateTime(today.year + 25, 12, 31);
  return ListTile(
    contentPadding: EdgeInsets.zero,
    title: Text(label),
    subtitle: Text(date == null ? 'Choose date' : _isoDate.format(date)),
    trailing: const Icon(Icons.calendar_today_outlined),
    enabled: onChanged != null,
    onTap: onChanged == null
        ? null
        : () async {
            final chosen = await showDatePicker(
              context: context,
              initialDate: date ?? today,
              firstDate: DateTime(2000),
              lastDate: latest,
            );
            if (chosen != null && context.mounted) onChanged(chosen);
          },
  );
}

class WarehouseReceiptHistory extends StatefulWidget {
  const WarehouseReceiptHistory({super.key});

  @override
  State<WarehouseReceiptHistory> createState() =>
      _WarehouseReceiptHistoryState();
}

class _WarehouseReceiptHistoryState extends State<WarehouseReceiptHistory>
    with AutoRefreshMixin<WarehouseReceiptHistory> {
  late final OperationsApi _api;
  final _rows = <Map<String, dynamic>>[];
  int _page = 0;
  bool _hasMore = false;
  bool _loading = false;
  String? _error;

  @override
  Set<BusinessDataArea> get autoRefreshAreas => const {BusinessDataArea.stock};

  @override
  void initState() {
    super.initState();
    _api = operationsApi(context);
    startAutoRefresh();
    unawaited(_load());
  }

  @override
  void dispose() {
    _api.dispose();
    super.dispose();
  }

  @override
  void onAutoRefresh() {
    if (_page <= 1 && ModalRoute.of(context)?.isCurrent == true) {
      unawaited(_load());
    }
  }

  Future<void> _load({bool more = false}) async {
    if (_loading) return;
    setState(() => _loading = true);
    try {
      final page = more ? _page + 1 : 1;
      final response = await _api.get('$_receiptPath?page=$page');
      final rows = (response['data'] as List).whereType<Map>().map(
        (row) => Map<String, dynamic>.from(row),
      );
      if (!mounted) return;
      setState(() {
        if (!more) _rows.clear();
        _rows.addAll(rows);
        _page = page;
        _hasMore = response['next_page_url'] != null;
        _error = null;
      });
    } catch (error) {
      if (mounted) setState(() => _error = operationError(error));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _details(Map<String, dynamic> row) {
    final request = _api.get('$_receiptPath/${row['id']}');
    showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(row['receipt_number']?.toString() ?? 'Stock receipt'),
        content: SizedBox(
          width: 380,
          child: FutureBuilder<Map<String, dynamic>>(
            future: request,
            builder: (context, snapshot) {
              if (snapshot.hasError) {
                return Text(operationError(snapshot.error!));
              }
              final receipt = snapshot.data?['data'];
              if (receipt is! Map) {
                return const Center(
                  heightFactor: 1,
                  child: CircularProgressIndicator(),
                );
              }
              return SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('${receipt['supplier']} · ${receipt['reference']}'),
                    if (receipt['reversed_at'] != null) const Text('Reversed'),
                    if (receipt['notes'] != null)
                      Text(receipt['notes'].toString()),
                    for (final line
                        in (receipt['items'] as List? ?? []).whereType<Map>())
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(_productName(line['product'])),
                        subtitle: Text(
                          'Batch ${line['batch_number']} · Accepted ${Formatters.quantity(line['accepted_quantity'])} of ${Formatters.quantity(line['received_quantity'])}',
                        ),
                      ),
                  ],
                ),
              );
            },
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(16),
        children: [
          if (_loading && _rows.isEmpty) const LinearProgressIndicator(),
          if (_error != null)
            ListTile(
              title: Text(_error!),
              onTap: _load,
              trailing: const Icon(Icons.refresh),
            ),
          if (!_loading && _error == null && _rows.isEmpty)
            const Text('No warehouse receipts posted yet.'),
          for (final row in _rows)
            Card(
              child: ListTile(
                title: Text(
                  row['receipt_number']?.toString() ?? 'Stock receipt',
                ),
                subtitle: Text(
                  '${_sources[row['source']] ?? 'Stock in'} · ${row['supplier']}\n${row['received_at']} · ${row['reference']}',
                ),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => _details(row),
              ),
            ),
          if (_hasMore)
            OutlinedButton(
              onPressed: _loading ? null : () => _load(more: true),
              child: const Text('Load more receipts'),
            ),
        ],
      ),
    );
  }
}

String _productName(Object? product) =>
    product is Map ? product['name']?.toString() ?? 'Product' : 'Product';
