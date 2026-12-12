import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../../providers/auth_provider.dart';
import '../../../core/enums/user_role.dart';
import '../../../core/utils/formatters.dart';
import '../../../widgets/common/franchise_photo_source.dart';
import '../data/operations_api.dart';
import 'workspace_ui.dart';

class ReturnsScreen extends StatefulWidget {
  const ReturnsScreen({super.key});
  @override
  State<ReturnsScreen> createState() => _ReturnsScreenState();
}

class _ReturnsScreenState extends State<ReturnsScreen> {
  final key = GlobalKey<RemoteRecordsState>();
  final Set<String> busy = {};
  @override
  Widget build(BuildContext context) {
    final role = context.watch<AuthProvider>().userRole;
    return WorkspacePage(
      title: 'Goods returns',
      actions: [
        if (role == UserRole.franchisePartner)
          IconButton(
            tooltip: 'Request goods return',
            icon: const Icon(Icons.add_circle_outline),
            onPressed: () async {
              await Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const ReturnFormScreen()),
              );
              key.currentState?.reload();
            },
          ),
      ],
      child: RemoteRecords(
        key: key,
        path: 'operations/returns',
        emptyTitle: 'No goods returns',
        emptyMessage:
            'After Sales Head and Admin approval, dispatch the goods for Central Warehouse to confirm receipt.',
        builder: (context, r, reload) {
          final stage = r['status'];
          final canDispatch =
              stage == 'warehouse' && role == UserRole.franchisePartner;
          final canAct =
              (stage == 'sales_head' && role == UserRole.salesHead) ||
              (stage == 'admin' && role == UserRole.systemAdministrator) ||
              ((stage == 'warehouse' || stage == 'in_transit') &&
                  role == UserRole.warehouse);
          return Card(
            margin: const EdgeInsets.only(bottom: 16),
            elevation: 0,
            child: Padding(
              padding: const EdgeInsets.all(18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  StatusPill(switch (stage) {
                    'warehouse' => 'Awaiting dispatch',
                    'in_transit' => 'In transit',
                    'received' => 'Returned successfully',
                    _ => stage,
                  }),
                  const SizedBox(height: 12),
                  Text(
                    r['number'],
                    style: const TextStyle(fontWeight: FontWeight.w800),
                  ),
                  Text(
                    'Order ${r['order']?['order_number'] ?? r['order_id']} · ${r['franchise']?['name'] ?? ''}',
                  ),
                  const Divider(height: 28),
                  Text(r['reason']),
                  Text('Transport: ${r['transport']}'),
                  const SizedBox(height: 12),
                  for (final item in r['items'] ?? [])
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      child: Text(
                        '${item['product_name']} · ${item['quantity']} × ${Formatters.currency(item['unit_price'])}\nBatch: ${item['batch_number'] ?? 'Not recorded'} · Expiry: ${item['expires_at'] ?? 'Not recorded'}',
                      ),
                    ),
                  if ((r['photos'] as List?)?.isNotEmpty ?? false)
                    Wrap(
                      spacing: 8,
                      children: [
                        for (var i = 0; i < (r['photos'] as List).length; i++)
                          _ReturnPhoto(returnId: r['id'].toString(), index: i),
                      ],
                    ),
                  for (final h in r['history'] ?? [])
                    Padding(
                      padding: const EdgeInsets.only(top: 10),
                      child: Text(
                        '${h['stage']} · ${h['name']}\n${h['notes']}',
                        style: const TextStyle(
                          fontSize: 12,
                          color: Color(0xff637269),
                        ),
                      ),
                    ),
                  if (canDispatch)
                    FilledButton(
                      onPressed: busy.contains(r['id'].toString())
                          ? null
                          : () => _dispatch(r, reload),
                      child: const Text('Dispatch return'),
                    ),
                  if (canAct)
                    Padding(
                      padding: const EdgeInsets.only(top: 16),
                      child: Wrap(
                        spacing: 10,
                        children: [
                          if (stage != 'in_transit')
                            OutlinedButton(
                              onPressed: busy.contains(r['id'].toString())
                                  ? null
                                  : () => _review(r, false, reload),
                              child: const Text('Decline'),
                            ),
                          if (stage != 'warehouse')
                            FilledButton(
                              onPressed: busy.contains(r['id'].toString())
                                  ? null
                                  : () => _review(r, true, reload),
                              child: Text(
                                stage == 'in_transit'
                                    ? 'Confirm physically received'
                                    : 'Approve return',
                              ),
                            ),
                        ],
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

  Future<void> _dispatch(
    Map<String, dynamic> record,
    VoidCallback reload,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: const Text('Dispatch goods return?'),
        content: const Text(
          'Confirm the goods have left the outlet. The listed quantities will be deducted from outlet stock and marked in transit.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialog, true),
            child: const Text('Confirm dispatch'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    final id = record['id'].toString();
    final api = operationsApi(context);
    setState(() => busy.add(id));
    try {
      await api.post('operations/returns/$id/dispatch', {});
      if (mounted) reload();
    } catch (error) {
      if (mounted) showOperationError(context, error);
    } finally {
      api.dispose();
      if (mounted) setState(() => busy.remove(id));
    }
  }

  Future<void> _review(
    Map<String, dynamic> r,
    bool approve,
    VoidCallback reload,
  ) async {
    final data = await reviewNotes(
      context,
      title: r['status'] == 'in_transit'
          ? 'Confirm physical receipt'
          : 'Review goods return',
    );
    if (data == null || !mounted) return;
    final api = operationsApi(context);
    setState(() => busy.add(r['id'].toString()));
    try {
      await api.post('operations/returns/${r['id']}/review', {
        'approve': approve,
        'notes': data['notes'],
      });
      reload();
    } catch (e) {
      if (mounted) showOperationError(context, e);
    } finally {
      api.dispose();
      if (mounted) setState(() => busy.remove(r['id'].toString()));
    }
  }
}

class _ReturnPhoto extends StatelessWidget {
  final String returnId;
  final int index;
  const _ReturnPhoto({required this.returnId, required this.index});
  @override
  Widget build(BuildContext context) {
    final api = operationsApi(context);
    final url = api
        .uri('operations/returns/$returnId/photos/$index')
        .toString();
    final headers = api.headers;
    api.dispose();
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(12),
        child: Image.network(
          url,
          headers: headers,
          width: 100,
          height: 100,
          fit: BoxFit.cover,
          errorBuilder: (_, error, stack) => const SizedBox(
            width: 100,
            height: 100,
            child: Icon(Icons.broken_image_outlined),
          ),
        ),
      ),
    );
  }
}

class ReturnFormScreen extends StatefulWidget {
  const ReturnFormScreen({super.key});
  @override
  State<ReturnFormScreen> createState() => _ReturnFormScreenState();
}

class _ReturnFormScreenState extends State<ReturnFormScreen> {
  final key = GlobalKey<FormState>();
  final reason = TextEditingController(), transport = TextEditingController();
  final Map<String, TextEditingController> quantities = {};
  List<Map<String, dynamic>> orders = [];
  int page = 0;
  bool moreOrders = false;
  Map<String, dynamic>? order;
  List<OperationsFile> photos = [];
  bool loading = true, saving = false;
  String? error;
  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final api = operationsApi(context);
    try {
      final response = await api.get(
        'operations/returns/eligible-orders?page=${page + 1}',
      );
      if (!mounted) return;
      setState(() {
        final result = response['data'] as Map;
        orders.addAll(OperationsApi.rows(response));
        page = result['current_page'] as int;
        moreOrders = page < (result['last_page'] as int);
        error = null;
      });
    } catch (e) {
      if (mounted) setState(() => error = operationError(e));
    } finally {
      api.dispose();
      if (mounted) setState(() => loading = false);
    }
  }

  @override
  void dispose() {
    reason.dispose();
    transport.dispose();
    for (final c in quantities.values) {
      c.dispose();
    }
    super.dispose();
  }

  void _select(String? id) {
    for (final c in quantities.values) {
      c.dispose();
    }
    quantities.clear();
    setState(() {
      order = orders.firstWhere((r) => r['id'].toString() == id);
      for (final item in order!['items']) {
        quantities[item['product_id'].toString()] = TextEditingController();
      }
    });
  }

  num _received(dynamic lineId) {
    final rows = order?['stock_receipt']?['items'] as List? ?? [];
    return rows
        .where((row) => row['order_item_id'] == lineId)
        .fold<num>(
          0,
          (sum, row) =>
              sum + (num.tryParse(row['received_quantity'].toString()) ?? 0),
        );
  }

  @override
  Widget build(BuildContext context) => WorkspacePage(
    title: 'Request a return',
    child: loading
        ? const Center(child: CircularProgressIndicator())
        : error != null
        ? Center(
            child: TextButton(onPressed: _load, child: Text('$error · Retry')),
          )
        : orders.isEmpty
        ? const WorkspaceEmpty(
            title: 'No received orders yet',
            message: 'Accept a delivery before requesting a return against it.',
          )
        : Form(
            key: key,
            child: ListView(
              padding: const EdgeInsets.all(22),
              children: [
                Text(
                  'Return the right items, with a clear record.',
                  style: Theme.of(context).textTheme.headlineSmall,
                ),
                const SizedBox(height: 12),
                const Text(
                  'Select a received order, enter quantities, attach photographs and describe transport. Stock and credit are updated after warehouse receipt.',
                ),
                const SizedBox(height: 22),
                DropdownButtonFormField<String>(
                  initialValue: order?['id']?.toString(),
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: 'Received order',
                  ),
                  items: orders
                      .map(
                        (r) => DropdownMenuItem(
                          value: r['id'].toString(),
                          child: Text(r['order_number']),
                        ),
                      )
                      .toList(),
                  onChanged: _select,
                  validator: (v) =>
                      v == null ? 'Choose a received order' : null,
                ),
                if (moreOrders)
                  TextButton(
                    onPressed: loading
                        ? null
                        : () {
                            setState(() => loading = true);
                            _load();
                          },
                    child: const Text('Load older received orders'),
                  ),
                if (order != null) ...[
                  const SizedBox(height: 16),
                  for (final item in order!['items'])
                    Card(
                      elevation: 0,
                      margin: const EdgeInsets.only(bottom: 12),
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              item['product']?['name'] ?? 'Product',
                              style: const TextStyle(
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            Text(
                              'Received: ${_received(item['id'])} · ${Formatters.currency(item['unit_price'])} · Batch ${item['dispatch_lot']?['batch'] ?? 'Not recorded'} · Expiry ${item['dispatch_lot']?['expiry'] ?? 'Not recorded'}',
                            ),
                            const SizedBox(height: 12),
                            TextFormField(
                              controller:
                                  quantities[item['product_id'].toString()],
                              keyboardType:
                                  const TextInputType.numberWithOptions(
                                    decimal: true,
                                  ),
                              decoration: const InputDecoration(
                                labelText:
                                    'Quantity to return (leave blank to skip)',
                              ),
                              validator: (v) {
                                if (v == null || v.isEmpty) return null;
                                final q = double.tryParse(v);
                                return q == null || q <= 0
                                    ? 'Enter a positive quantity'
                                    : null;
                              },
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
                const SizedBox(height: 16),
                TextFormField(
                  controller: reason,
                  maxLines: 3,
                  decoration: const InputDecoration(
                    labelText: 'Reason for return',
                  ),
                  validator: (v) =>
                      (v?.trim().isEmpty ?? true) ? 'Enter the reason' : null,
                ),
                const SizedBox(height: 16),
                TextFormField(
                  controller: transport,
                  decoration: const InputDecoration(
                    labelText: 'Transport mode and details',
                  ),
                  validator: (v) => (v?.trim().isEmpty ?? true)
                      ? 'Enter transport details'
                      : null,
                ),
                const SizedBox(height: 16),
                OutlinedButton.icon(
                  onPressed: saving || photos.length >= 5
                      ? null
                      : () async {
                          try {
                            final photo = await pickFranchisePhoto(
                              context,
                              maximumDimension: 1800,
                            );
                            if (photo == null) return;
                            final bytes = await photo.readAsBytes();
                            if (mounted && photos.length < 5) {
                              setState(
                                () => photos = [
                                  ...photos,
                                  OperationsFile(photo.name, bytes),
                                ],
                              );
                            }
                          } catch (error) {
                            if (context.mounted) {
                              showOperationError(context, error);
                            }
                          }
                        },
                  icon: const Icon(Icons.add_photo_alternate_outlined),
                  label: Text(
                    photos.isEmpty
                        ? 'Attach return photographs'
                        : '${photos.length} photographs selected',
                  ),
                ),
                if (photos.isNotEmpty)
                  Wrap(
                    spacing: 8,
                    children: photos
                        .map(
                          (f) => Image.memory(
                            Uint8List.fromList(f.bytes),
                            width: 70,
                            height: 70,
                            fit: BoxFit.cover,
                          ),
                        )
                        .toList(),
                  ),
                const SizedBox(height: 24),
                FilledButton(
                  onPressed: saving ? null : _save,
                  child: Text(saving ? 'Submitting…' : 'Submit return request'),
                ),
                const SizedBox(height: 30),
              ],
            ),
          ),
  );
  Future<void> _save() async {
    if (!key.currentState!.validate()) return;
    final items = quantities.entries
        .where((e) => (double.tryParse(e.value.text) ?? 0) > 0)
        .map(
          (e) => {'product_id': e.key, 'quantity': double.parse(e.value.text)},
        )
        .toList();
    if (items.isEmpty || photos.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Add at least one product quantity and one photograph.',
          ),
        ),
      );
      return;
    }
    setState(() => saving = true);
    final api = operationsApi(context);
    try {
      await api.upload(
        'operations/returns',
        {
          'order_id': order!['id'],
          'items': items,
          'reason': reason.text.trim(),
          'transport': transport.text.trim(),
        },
        files: {'photos[]': photos},
      );
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) showOperationError(context, e);
    } finally {
      api.dispose();
      if (mounted) setState(() => saving = false);
    }
  }
}
