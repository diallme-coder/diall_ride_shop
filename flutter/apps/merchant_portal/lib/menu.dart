import 'package:flutter/material.dart';
import 'package:swiftride_core/swiftride_core.dart';

class MenuScreen extends StatelessWidget {
  const MenuScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final api = SwiftScope.of(context).api;
    return Loader<Map<String, dynamic>>(
      load: () async => asMap(await api.get('/merchant/menu')),
      builder: (context, data, reload) {
        final categories = asMapList(data['categories']);
        final items = asMapList(data['items']).map(MenuItemModel.new).toList();
        final groups = [
          for (final c in categories) (c, items.where((i) => i.categoryId == c['id']).toList()),
          if (items.any((i) => i.categoryId == null)) (<String, dynamic>{'id': null, 'name': 'Uncategorised'}, items.where((i) => i.categoryId == null).toList()),
        ];
        return Scaffold(
          floatingActionButton: FloatingActionButton.extended(
            onPressed: () => _editItem(context, null, categories, reload),
            icon: const Icon(Icons.add),
            label: const Text('Add item'),
          ),
          body: ResponsiveCenter(
            maxWidth: 900,
            child: ListView(children: [
              Row(children: [
                Expanded(child: Text('${items.length} items in ${categories.length} categories', style: Theme.of(context).textTheme.titleMedium)),
                OutlinedButton.icon(onPressed: () => _addCategory(context, reload), icon: const Icon(Icons.create_new_folder_outlined), label: const Text('New category')),
              ]),
              const SizedBox(height: 12),
              if (items.isEmpty && categories.isEmpty)
                const EmptyState(icon: Icons.restaurant_menu, title: 'Your menu is empty', message: 'Add a category (like “Burgers”), then add items to it.'),
              for (final (cat, list) in groups) ...[
                SectionCard(
                  title: '${cat['name']}',
                  trailing: cat['id'] == null
                      ? null
                      : PopupMenuButton<String>(
                          onSelected: (v) => v == 'rename' ? _renameCategory(context, cat, reload) : _deleteCategory(context, cat, reload),
                          itemBuilder: (_) => const [
                            PopupMenuItem(value: 'rename', child: Text('Rename')),
                            PopupMenuItem(value: 'delete', child: Text('Delete category')),
                          ],
                        ),
                  child: Column(children: [
                    if (list.isEmpty) const Align(alignment: Alignment.centerLeft, child: Text('No items yet')),
                    for (final item in list)
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(item.name),
                        subtitle: Text([money(item.priceCents), if (item.description.isNotEmpty) item.description].join(' · '), maxLines: 2),
                        leading: Switch(
                          value: item.isAvailable,
                          onChanged: (v) async {
                            try {
                              await api.patch('/merchant/menu/items/${item.id}', {'isAvailable': v});
                              await reload();
                            } catch (e) {
                              if (context.mounted) showError(context, e);
                            }
                          },
                        ),
                        trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                          IconButton(tooltip: 'Edit', icon: const Icon(Icons.edit_outlined), onPressed: () => _editItem(context, item, categories, reload)),
                          IconButton(
                            tooltip: 'Delete',
                            icon: const Icon(Icons.delete_outline),
                            onPressed: () async {
                              if (!await confirm(context, title: 'Delete ${item.name}?', message: 'This removes it from your menu.', confirmLabel: 'Delete', destructive: true)) return;
                              try {
                                await api.delete('/merchant/menu/items/${item.id}');
                                await reload();
                              } catch (e) {
                                if (context.mounted) showError(context, e);
                              }
                            },
                          ),
                        ]),
                      ),
                  ]),
                ),
                const SizedBox(height: 12),
              ],
              const SizedBox(height: 72),
            ]),
          ),
        );
      },
    );
  }

  Future<void> _addCategory(BuildContext context, Future<void> Function() reload) async {
    final name = await promptText(context, title: 'New category', label: 'Name (e.g. Burgers)', confirmLabel: 'Create');
    if (name == null || !context.mounted) return;
    try {
      await SwiftScope.of(context).api.post('/merchant/menu/categories', {'name': name});
      await reload();
    } catch (e) {
      if (context.mounted) showError(context, e);
    }
  }

  Future<void> _renameCategory(BuildContext context, Map<String, dynamic> cat, Future<void> Function() reload) async {
    final name = await promptText(context, title: 'Rename category', label: 'Name', initial: '${cat['name']}');
    if (name == null || !context.mounted) return;
    try {
      await SwiftScope.of(context).api.patch('/merchant/menu/categories/${cat['id']}', {'name': name});
      await reload();
    } catch (e) {
      if (context.mounted) showError(context, e);
    }
  }

  Future<void> _deleteCategory(BuildContext context, Map<String, dynamic> cat, Future<void> Function() reload) async {
    if (!await confirm(context, title: 'Delete “${cat['name']}”?', message: 'Its items stay on the menu without a category.', confirmLabel: 'Delete', destructive: true)) return;
    if (!context.mounted) return;
    try {
      await SwiftScope.of(context).api.delete('/merchant/menu/categories/${cat['id']}');
      await reload();
    } catch (e) {
      if (context.mounted) showError(context, e);
    }
  }

  Future<void> _editItem(BuildContext context, MenuItemModel? item, List<Map<String, dynamic>> categories, Future<void> Function() reload) async {
    final saved = await showDialog<bool>(context: context, builder: (_) => _ItemDialog(item: item, categories: categories));
    if (saved == true) await reload();
  }
}

class _ItemDialog extends StatefulWidget {
  const _ItemDialog({this.item, required this.categories});
  final MenuItemModel? item;
  final List<Map<String, dynamic>> categories;

  @override
  State<_ItemDialog> createState() => _ItemDialogState();
}

class _ItemDialogState extends State<_ItemDialog> {
  final _form = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.item?.name);
  late final _description = TextEditingController(text: widget.item?.description);
  late final _price = TextEditingController(text: widget.item == null ? '' : (widget.item!.priceCents / 100).toStringAsFixed(2));
  late final _image = TextEditingController(text: widget.item?.imageUrl);
  late String? _categoryId = widget.item?.categoryId ?? (widget.categories.isEmpty ? null : '${widget.categories.first['id']}');
  bool _busy = false;

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    setState(() => _busy = true);
    final body = {
      'name': _name.text.trim(),
      'description': _description.text.trim(),
      'priceCents': (double.parse(_price.text.trim()) * 100).round(),
      'categoryId': _categoryId,
      if (_image.text.trim().isNotEmpty) 'imageUrl': _image.text.trim(),
    };
    try {
      final api = SwiftScope.of(context).api;
      if (widget.item == null) {
        await api.post('/merchant/menu/items', body);
      } else {
        await api.patch('/merchant/menu/items/${widget.item!.id}', body);
      }
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.item == null ? 'Add item' : 'Edit item'),
      content: SizedBox(
        width: 440,
        child: Form(
          key: _form,
          child: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              TextFormField(controller: _name, decoration: const InputDecoration(labelText: 'Name'), validator: (v) => (v ?? '').trim().isEmpty ? 'Required' : null),
              TextFormField(controller: _description, decoration: const InputDecoration(labelText: 'Description'), maxLines: 2),
              TextFormField(
                controller: _price,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(labelText: 'Price', prefixText: '\$ '),
                validator: (v) {
                  final p = double.tryParse((v ?? '').trim());
                  return p == null || p < 0 || p > 1000 ? 'Enter a price between 0 and 1000' : null;
                },
              ),
              TextFormField(controller: _image, decoration: const InputDecoration(labelText: 'Photo link (optional)')),
              const SizedBox(height: 16),
              if (widget.categories.isNotEmpty) ...[
                const Text('Category'),
                const SizedBox(height: 8),
                Wrap(spacing: 8, runSpacing: 8, children: [
                  for (final c in widget.categories)
                    ChoiceChip(label: Text('${c['name']}'), selected: _categoryId == c['id'], onSelected: (_) => setState(() => _categoryId = '${c['id']}')),
                ]),
              ],
            ]),
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
        FilledButton(onPressed: _busy ? null : _save, child: const Text('Save')),
      ],
    );
  }
}
