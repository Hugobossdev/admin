import 'package:flutter/material.dart';

import '../../core/admin_api.dart';
import '../../core/operations_api.dart';

Future<Map<String, dynamic>?> pickResource(
  BuildContext context,
  AdminApiClient api,
  AdminResource resource,
) => showDialog<Map<String, dynamic>>(
  context: context,
  builder: (_) => _ResourcePicker(api: api, resource: resource),
);

class _ResourcePicker extends StatefulWidget {
  const _ResourcePicker({required this.api, required this.resource});
  final AdminApiClient api;
  final AdminResource resource;
  @override
  State<_ResourcePicker> createState() => _ResourcePickerState();
}

class _ResourcePickerState extends State<_ResourcePicker> {
  final search = TextEditingController();
  int page = 1, generation = 0;
  late final int revision, session;
  bool busy = true, more = false;
  String? error;
  List<Map<String, dynamic>> rows = [];
  bool get current =>
      mounted &&
      revision == widget.api.kitchenScope.revision &&
      session == widget.api.sessionVersion.value;
  @override
  void initState() {
    super.initState();
    revision = widget.api.kitchenScope.revision;
    session = widget.api.sessionVersion.value;
    load();
  }

  @override
  void dispose() {
    search.dispose();
    super.dispose();
  }

  Future<void> load() async {
    final run = ++generation;
    setState(() {
      busy = true;
      error = null;
      rows = [];
    });
    try {
      final result = await widget.api.fetchResource(
        widget.resource,
        page: page,
        search: search.text.trim(),
      );
      if (!current || run != generation) return;
      setState(() {
        rows = result.items;
        more = result.hasMore;
      });
    } catch (e) {
      if (current) {
        setState(
          () => error = e is AdminApiException
              ? e.message
              : 'Liste indisponible.',
        );
      }
    } finally {
      if (mounted && run == generation) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    backgroundColor: Colors.white,
    surfaceTintColor: Colors.transparent,
    title: Text(widget.resource.title),
    content: SizedBox(
      width: 480,
      height: 440,
      child: Column(
        children: [
          TextField(
            controller: search,
            decoration: InputDecoration(
              labelText: 'Rechercher',
              suffixIcon: IconButton(
                tooltip: 'Rechercher',
                onPressed: busy
                    ? null
                    : () {
                        page = 1;
                        load();
                      },
                icon: const Icon(Icons.search),
              ),
            ),
            onSubmitted: (_) {
              page = 1;
              load();
            },
          ),
          if (busy) const LinearProgressIndicator(),
          if (error != null) Text(error!),
          Expanded(
            child: ListView(
              children: [
                if (!busy && rows.isEmpty)
                  const ListTile(title: Text('Aucun résultat.')),
                for (final row in rows)
                  ListTile(
                    title: Text('${row['name']}'),
                    subtitle: row['unit'] == null
                        ? null
                        : Text('Unité : ${row['unit']}'),
                    onTap: current && !busy
                        ? () => Navigator.pop(context, row)
                        : null,
                  ),
              ],
            ),
          ),
          Wrap(
            children: [
              TextButton(
                onPressed: busy || page <= 1
                    ? null
                    : () {
                        page--;
                        load();
                      },
                child: const Text('Précédent'),
              ),
              TextButton(
                onPressed: busy || !more
                    ? null
                    : () {
                        page++;
                        load();
                      },
                child: const Text('Suivant'),
              ),
            ],
          ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Fermer'),
      ),
    ],
  );
}
