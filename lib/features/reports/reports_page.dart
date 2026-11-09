import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../../core/admin_api.dart';
import '../../core/report_download.dart';
import '../shell/operation_form.dart' show validOperationDate;
import '../dispatch/dispatch_labels.dart';

String reportValue(dynamic value, String unit) {
  if (value == null) return 'Indisponible';
  final number = '$value'.replaceAllMapped(
    RegExp(r'\B(?=(\d{3})+(?!\d))'),
    (_) => ' ',
  );
  final label = unit == 'XOF'
      ? 'FCFA'
      : value == 1 && unit.endsWith('s')
      ? unit.substring(0, unit.length - 1)
      : unit;
  return '$number $label';
}

class ReportsPanel extends StatefulWidget {
  const ReportsPanel({
    super.key,
    required this.api,
    this.download = downloadReport,
  });
  final AdminApiClient api;
  final void Function(String, String, Uint8List) download;
  @override
  State<ReportsPanel> createState() => _ReportsPanelState();
}

class _ReportsPanelState extends State<ReportsPanel> {
  Map<String, dynamic>? data;
  bool loading = true, exporting = false;
  String? error, receipt;
  int generation = 0, menuVersion = 0;
  AdminReportSelection get selection => widget.api.reportsPeriod;
  @override
  void initState() {
    super.initState();
    widget.api.kitchenScope.addListener(changed);
    widget.api.sessionVersion.addListener(changed);
    load();
  }

  @override
  void dispose() {
    generation++;
    widget.api.kitchenScope.removeListener(changed);
    widget.api.sessionVersion.removeListener(changed);
    super.dispose();
  }

  void changed() {
    receipt = null;
    load();
  }

  Map<String, String> get query => {
    if (selection.from != null) 'from': selection.from!,
    if (selection.to != null) 'to': selection.to!,
    if (selection.from == null && selection.to == null)
      'range': selection.preset,
  };
  Future<void> load() async {
    final version = ++generation;
    setState(() {
      loading = true;
      data = null;
      error = null;
      receipt = null;
    });
    try {
      if (!widget.api.allows('reports.read')) {
        throw const AdminApiException(
          403,
          'FORBIDDEN',
          'Permission de rapports requise.',
        );
      }
      final value = await widget.api.get(
        '/admin/reports?${Uri(queryParameters: query).query}',
        authenticated: true,
      );
      if (!mounted || version != generation) return;
      if (value is! Map<String, dynamic> ||
          AdminReportPeriod.parse(value['period']) == null ||
          value['metrics'] is! List ||
          value['previous'] is! Map) {
        throw const FormatException();
      }
      selection.accept(AdminReportPeriod.parse(value['period'])!);
      setState(() => data = value);
    } catch (e) {
      if (mounted && version == generation) {
        setState(
          () => error = e is AdminApiException
              ? e.message
              : 'Rapport indisponible. Actualisez pour réessayer.',
        );
      }
    } finally {
      if (mounted && version == generation) setState(() => loading = false);
    }
  }

  Future<void> bounds() async {
    final from = TextEditingController(text: selection.from ?? '');
    final to = TextEditingController(text: selection.to ?? '');
    final form = GlobalKey<FormState>();
    final route = DialogRoute<bool>(
      context: context,
      builder: (c) => AlertDialog(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Text('Période personnalisée'),
        content: SizedBox(
          width: 480,
          child: SingleChildScrollView(
            child: Form(
              key: form,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (final entry in {
                    'Début UTC': from,
                    'Fin UTC': to,
                  }.entries)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 16),
                      child: TextFormField(
                        controller: entry.value,
                        decoration: InputDecoration(
                          labelText: entry.key,
                          border: const OutlineInputBorder(),
                          helperText: 'Exemple : 2026-10-01T00:00:00Z',
                          helperMaxLines: 2,
                        ),
                        validator: (v) =>
                            v != null &&
                                validOperationDate(v) &&
                                RegExp(
                                  r'T\d{2}:\d{2}:\d{2}(?:\.\d+)?(Z|[+-]\d{2}:\d{2})$',
                                ).hasMatch(v)
                            ? null
                            : 'Date complète et fuseau requis.',
                      ),
                    ),
                  const Text(
                    'Bornes inclusives, 366 jours maximum. Le serveur conserve le fuseau métier.',
                  ),
                ],
              ),
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('Fermer'),
          ),
          FilledButton(
            onPressed: () {
              if (form.currentState!.validate()) Navigator.pop(c, true);
            },
            child: const Text('Appliquer'),
          ),
        ],
      ),
    );
    final chosen = await Navigator.of(context).push(route);
    await route.completed;
    if (chosen == true && mounted) {
      selection.chooseBounds(from: from.text.trim(), to: to.text.trim());
      await load();
    }
    if (mounted) setState(() => menuVersion++);
    from.dispose();
    to.dispose();
  }

  Future<void> export() async {
    final snapshot = data;
    if (snapshot == null) return;
    final version = generation;
    final reason = TextEditingController();
    final form = GlobalKey<FormState>();
    String dataset = 'summary', format = 'csv';
    final route = DialogRoute<bool>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, set) => AlertDialog(
          backgroundColor: Colors.white,
          surfaceTintColor: Colors.transparent,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
          title: const Text('Exporter le rapport'),
          content: SizedBox(
            width: 480,
            child: SingleChildScrollView(
              child: Form(
                key: form,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    DropdownButtonFormField<String>(
                      isExpanded: true,
                      initialValue: dataset,
                      itemHeight: null,
                      decoration: const InputDecoration(
                        labelText: 'Contenu',
                        border: OutlineInputBorder(),
                      ),
                      items: [
                        const DropdownMenuItem(
                          value: 'summary',
                          child: Text('Synthèse'),
                        ),
                        if (widget.api.allows('orders.read'))
                          const DropdownMenuItem(
                            value: 'orders',
                            child: Text('Commandes'),
                          ),
                        if (widget.api.allows('finance.read'))
                          const DropdownMenuItem(
                            value: 'ledger',
                            child: Text('Registre'),
                          ),
                      ],
                      onChanged: (v) => set(() => dataset = v!),
                    ),
                    const SizedBox(height: 8),
                    Text(switch (dataset) {
                      'orders' => 'Commandes, sans coordonnées client.',
                      'ledger' => 'Écritures du registre financier.',
                      _ => 'Indicateurs et comparaison de périodes.',
                    }),
                    const SizedBox(height: 16),
                    DropdownButtonFormField<String>(
                      isExpanded: true,
                      initialValue: format,
                      decoration: const InputDecoration(
                        labelText: 'Format',
                        border: OutlineInputBorder(),
                      ),
                      items: const [
                        DropdownMenuItem(value: 'csv', child: Text('CSV')),
                        DropdownMenuItem(value: 'pdf', child: Text('PDF')),
                      ],
                      onChanged: (v) => set(() => format = v!),
                    ),
                    const SizedBox(height: 16),
                    TextFormField(
                      controller: reason,
                      decoration: const InputDecoration(
                        labelText: 'Motif de l’export',
                        border: OutlineInputBorder(),
                      ),
                      maxLength: 500,
                      validator: (v) => (v?.trim().length ?? 0) < 3
                          ? 'Au moins 3 caractères.'
                          : null,
                    ),
                    const Text(
                      'Calcul aux mêmes dates que le rapport affiché. Maximum : 5 000 lignes CSV ou 500 lignes PDF. Réduisez la période si nécessaire. Aucune coordonnée client incluse.',
                    ),
                  ],
                ),
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: const Text('Fermer'),
            ),
            FilledButton(
              onPressed: () {
                if (form.currentState!.validate()) Navigator.pop(c, true);
              },
              child: const Text('Télécharger'),
            ),
          ],
        ),
      ),
    );
    final chosen = await Navigator.of(context).push(route);
    await route.completed;
    final reasonValue = reason.text.trim();
    reason.dispose();
    if (chosen != true || !mounted || version != generation) return;
    setState(() {
      exporting = true;
      error = null;
      receipt = null;
    });
    try {
      final result = await widget.api.post(
        '/admin/reports/export',
        authenticated: true,
        body: {
          'dataset': dataset,
          'format': format,
          'reason': reasonValue,
          'from': snapshot['period']['from'],
          'to': snapshot['period']['to'],
          if (snapshot['kitchenId'] != null) 'kitchenId': snapshot['kitchenId'],
        },
      );
      if (!mounted || version != generation) return;
      widget.download(
        result['filename'] as String,
        result['mimeType'] as String,
        base64Decode(result['contentBase64'] as String),
      );
      setState(
        () => receipt =
            'Export préparé : ${result['rowCount']} lignes. Référence ${result['id']}.',
      );
    } catch (e) {
      if (mounted && version == generation) {
        setState(
          () => error = e is AdminApiException
              ? e.message
              : 'Téléchargement impossible. Réessayez.',
        );
      }
    } finally {
      if (mounted) setState(() => exporting = false);
    }
  }

  Widget metrics(
    List<dynamic> values, {
    List<dynamic>? previous,
  }) => LayoutBuilder(
    builder: (context, c) {
      final old = {for (final m in previous ?? []) m['key']: m};
      if (c.maxWidth >= 720) {
        return DataTable(
          columnSpacing: 20,
          dataRowMinHeight: 72,
          dataRowMaxHeight: double.infinity,
          columns: [
            const DataColumn(label: Text('Indicateur')),
            const DataColumn(label: Text('Valeur')),
            if (previous != null) const DataColumn(label: Text('Précédente')),
          ],
          rows: [
            for (final m in values)
              DataRow(
                cells: [
                  DataCell(
                    SizedBox(
                      width: c.maxWidth * .45,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '${m['label']}',
                            style: const TextStyle(fontWeight: FontWeight.w600),
                          ),
                          Text(
                            '${m['basis']}',
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                        ],
                      ),
                    ),
                  ),
                  DataCell(Text(reportValue(m['value'], '${m['unit']}'))),
                  if (previous != null)
                    DataCell(
                      Text(
                        old[m['key']] == null
                            ? 'Non comparé'
                            : reportValue(
                                old[m['key']]['value'],
                                '${m['unit']}',
                              ),
                      ),
                    ),
                ],
              ),
          ],
        );
      }
      return Column(
        children: [
          for (final m in values)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${m['label']}',
                    style: Theme.of(context).textTheme.titleSmall,
                  ),
                  const SizedBox(height: 4),
                  Text(reportValue(m['value'], '${m['unit']}')),
                  if (previous != null)
                    Text(
                      'Précédente : ${old[m['key']] == null ? 'Non comparé' : reportValue(old[m['key']]['value'], '${m['unit']}')}',
                    ),
                  const SizedBox(height: 4),
                  Text(
                    '${m['basis']}',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                  const Divider(),
                ],
              ),
            ),
        ],
      );
    },
  );
  @override
  Widget build(BuildContext context) {
    final d = data;
    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        Text(
          'Rapports et exports',
          style: Theme.of(context).textTheme.headlineSmall,
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 12,
          runSpacing: 12,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            SizedBox(
              width: 210,
              child: DropdownButtonFormField<String>(
                isExpanded: true,
                key: ValueKey(
                  '${selection.preset}:${selection.revision}:$menuVersion',
                ),
                initialValue: selection.custom ? 'custom' : selection.preset,
                decoration: const InputDecoration(
                  labelText: 'Période',
                  border: OutlineInputBorder(),
                ),
                items: const [
                  DropdownMenuItem(value: 'today', child: Text('Aujourd’hui')),
                  DropdownMenuItem(value: '7d', child: Text('7 jours')),
                  DropdownMenuItem(value: '30d', child: Text('30 jours')),
                  DropdownMenuItem(value: '90d', child: Text('90 jours')),
                  DropdownMenuItem(
                    value: 'custom',
                    child: Text('Personnalisée'),
                  ),
                ],
                onChanged: loading || exporting
                    ? null
                    : (v) {
                        if (v == 'custom') {
                          bounds();
                          return;
                        }
                        selection.choosePreset(v!);
                        load();
                      },
              ),
            ),
            OutlinedButton(
              onPressed: loading || exporting ? null : bounds,
              child: const Text('Dates précises'),
            ),
            IconButton(
              tooltip: 'Actualiser',
              onPressed: loading || exporting ? null : load,
              icon: const Icon(Icons.refresh),
            ),
            if (widget.api.allows('reports.export'))
              FilledButton.icon(
                onPressed: loading || exporting || d == null ? null : export,
                icon: const Icon(Icons.download_outlined),
                label: Text(exporting ? 'Export en cours…' : 'Exporter'),
              ),
          ],
        ),
        if (loading)
          const Padding(
            padding: EdgeInsets.all(24),
            child: LinearProgressIndicator(),
          ),
        if (error != null)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 16),
            child: Text(
              error!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ),
        if (receipt != null)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: SelectableText(receipt!),
          ),
        if (d != null) ...[
          const SizedBox(height: 16),
          Text(
            '${d['scopeLabel']}',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          Text('${d['period']['label']}'),
          Text('Comparaison : ${d['previous']['period']['label']}'),
          Text('Calculé le ${d['generatedAt']}'),
          const SizedBox(height: 16),
          metrics(
            d['metrics'] as List,
            previous: d['previous']['metrics'] as List,
          ),
          if ((d['currentSnapshot'] as List).isNotEmpty) ...[
            const SizedBox(height: 24),
            Text(
              'État courant — hors période',
              style: Theme.of(context).textTheme.titleLarge,
            ),
            metrics(d['currentSnapshot'] as List),
          ],
          for (final section in d['distributions'] as List) ...[
            const SizedBox(height: 24),
            Text(
              '${section['label']}',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            if ((section['items'] as List).isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 12),
                child: Text('Aucune donnée pour cette période.'),
              ),
            for (final row in section['items'] as List)
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(dispatchLabel(row['label'])),
                trailing: Text('${row['count']}'),
              ),
          ],
          const SizedBox(height: 24),
          Text(
            'Définitions et limites',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          for (final limitation in d['limitations'] as List)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text('$limitation'),
            ),
        ],
      ],
    );
  }
}
