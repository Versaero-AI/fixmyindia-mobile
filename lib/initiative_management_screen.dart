import 'package:flutter/material.dart';

import 'api_service.dart';
import 'initiative_detail_management_screen.dart';

const _managerGreen = Color(0xFF16845B);
const _managerInk = Color(0xFF172B4D);

class InitiativeManagementScreen extends StatefulWidget {
  const InitiativeManagementScreen({
    super.key,
    required this.organizationId,
    required this.organizationName,
    required this.state,
    this.district,
  });

  final String organizationId;
  final String organizationName;
  final String state;
  final String? district;

  @override
  State<InitiativeManagementScreen> createState() =>
      _InitiativeManagementScreenState();
}

class _InitiativeManagementScreenState
    extends State<InitiativeManagementScreen> {
  late Future<List<Map<String, dynamic>>> _initiatives;
  final Set<String> _busy = {};

  @override
  void initState() {
    super.initState();
    _load();
  }

  void _load() {
    _initiatives = api.get('/initiatives/managed?limit=100&offset=0').then((
      value,
    ) {
      if (value is! List) {
        throw const ApiException('Unexpected managed initiative response.');
      }
      return value
          .whereType<Map>()
          .map((row) => Map<String, dynamic>.from(row))
          .where((row) => row['organizationId'] == widget.organizationId)
          .toList();
    });
  }

  Future<void> _refresh() async {
    setState(_load);
    await _initiatives;
  }

  Future<void> _create() async {
    final formKey = GlobalKey<FormState>();
    final title = TextEditingController();
    final summary = TextEditingController();
    final description = TextEditingController();
    final state = TextEditingController(text: widget.state);
    final district = TextEditingController(text: widget.district ?? '');
    final startDate = TextEditingController();
    final targetDate = TextEditingController();
    var sending = false;
    try {
      await showDialog<void>(
        context: context,
        builder: (dialogContext) => StatefulBuilder(
          builder: (context, setDialogState) => AlertDialog(
            title: const Text('Create an initiative'),
            content: SizedBox(
              width: 480,
              child: SingleChildScrollView(
                child: Form(
                  key: formKey,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      _field(title, 'Initiative title', min: 4, max: 160),
                      _field(
                        summary,
                        'Short summary',
                        min: 20,
                        max: 500,
                        lines: 2,
                      ),
                      _field(
                        description,
                        'Full description',
                        min: 20,
                        max: 8000,
                        lines: 4,
                      ),
                      _field(state, 'State', min: 2, max: 100),
                      _field(district, 'District', max: 100, required: false),
                      _field(
                        startDate,
                        'Start date (YYYY-MM-DD)',
                        max: 10,
                        required: false,
                      ),
                      _field(
                        targetDate,
                        'Target date (YYYY-MM-DD)',
                        max: 10,
                        required: false,
                      ),
                      const Text(
                        'New initiatives are saved as drafts. You can publish them after reviewing the details.',
                        style: TextStyle(fontSize: 12, color: Colors.black54),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: sending ? null : () => Navigator.pop(dialogContext),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: sending
                    ? null
                    : () async {
                        if (!formKey.currentState!.validate()) return;
                        final start = startDate.text.trim();
                        final target = targetDate.text.trim();
                        if ((start.isNotEmpty &&
                                DateTime.tryParse(start) == null) ||
                            (target.isNotEmpty &&
                                DateTime.tryParse(target) == null)) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                              content: Text(
                                'Dates must use YYYY-MM-DD format.',
                              ),
                            ),
                          );
                          return;
                        }
                        if (start.isNotEmpty &&
                            target.isNotEmpty &&
                            target.compareTo(start) < 0) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                              content: Text(
                                'Target date cannot be before the start date.',
                              ),
                            ),
                          );
                          return;
                        }
                        setDialogState(() => sending = true);
                        try {
                          await api.post('/initiatives', {
                            'organizationId': widget.organizationId,
                            'title': title.text.trim(),
                            'summary': summary.text.trim(),
                            'description': description.text.trim(),
                            'state': state.text.trim(),
                            'district': district.text.trim(),
                            if (start.isNotEmpty) 'startDate': start,
                            if (target.isNotEmpty) 'targetDate': target,
                            'status': 'draft',
                          });
                          if (!mounted || !dialogContext.mounted) return;
                          Navigator.pop(dialogContext);
                          await _refresh();
                          if (!mounted) return;
                          ScaffoldMessenger.of(this.context).showSnackBar(
                            const SnackBar(
                              content: Text('Initiative draft created.'),
                            ),
                          );
                        } catch (error) {
                          setDialogState(() => sending = false);
                          ScaffoldMessenger.of(this.context).showSnackBar(
                            SnackBar(content: Text(error.toString())),
                          );
                        }
                      },
                child: sending
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Text('Save draft'),
              ),
            ],
          ),
        ),
      );
    } finally {
      title.dispose();
      summary.dispose();
      description.dispose();
      state.dispose();
      district.dispose();
      startDate.dispose();
      targetDate.dispose();
    }
  }

  Future<void> _changeStatus(Map<String, dynamic> item, String status) async {
    final id = item['id'].toString();
    setState(() => _busy.add(id));
    try {
      await api.patch('/initiatives/$id/status', {'status': status});
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Initiative status changed to ${status.replaceAll('_', ' ')}.',
          ),
        ),
      );
      setState(_load);
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(error.toString())));
      }
    } finally {
      if (mounted) setState(() => _busy.remove(id));
    }
  }

  List<String> _nextStatuses(String current) => switch (current) {
    'draft' => ['published', 'cancelled'],
    'published' => ['paused', 'completed', 'cancelled'],
    'paused' => ['published', 'completed', 'cancelled'],
    _ => const [],
  };

  Widget _field(
    TextEditingController controller,
    String label, {
    int min = 0,
    required int max,
    bool required = true,
    int lines = 1,
  }) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: TextFormField(
      controller: controller,
      maxLength: max,
      maxLines: lines,
      decoration: InputDecoration(
        labelText: label,
        border: const OutlineInputBorder(),
        counterText: '',
      ),
      validator: (value) {
        final text = (value ?? '').trim();
        if (required && text.length < min)
          return 'Enter at least $min characters.';
        if (text.length > max) return 'Maximum $max characters.';
        if (label.contains('date') &&
            text.isNotEmpty &&
            !RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(text)) {
          return 'Use YYYY-MM-DD.';
        }
        return null;
      },
    ),
  );

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Initiative workspace')),
    floatingActionButton: FloatingActionButton.extended(
      onPressed: _create,
      backgroundColor: _managerGreen,
      foregroundColor: Colors.white,
      icon: const Icon(Icons.add),
      label: const Text('New initiative'),
    ),
    body: RefreshIndicator(
      onRefresh: _refresh,
      child: FutureBuilder<List<Map<String, dynamic>>>(
        future: _initiatives,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(
              child: CircularProgressIndicator(color: _managerGreen),
            );
          }
          if (snapshot.hasError) {
            return ListView(
              padding: const EdgeInsets.all(24),
              children: [
                const Text(
                  'Could not load managed initiatives.',
                  textAlign: TextAlign.center,
                ),
                TextButton(onPressed: _refresh, child: const Text('Retry')),
              ],
            );
          }
          final rows = snapshot.data ?? [];
          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 100),
            children: [
              Text(
                widget.organizationName,
                style: const TextStyle(
                  color: _managerInk,
                  fontSize: 20,
                  fontWeight: FontWeight.w900,
                ),
              ),
              const SizedBox(height: 6),
              const Text(
                'Create and publish community projects, then track their lifecycle.',
              ),
              const SizedBox(height: 14),
              if (rows.isEmpty)
                const Card(
                  child: Padding(
                    padding: EdgeInsets.all(20),
                    child: Text(
                      'No initiatives created by this organisation yet.',
                    ),
                  ),
                ),
              ...rows.map((item) {
                final status = (item['status'] ?? 'draft').toString();
                final count = item['_count'] is Map
                    ? item['_count'] as Map
                    : const {};
                final next = _nextStatuses(status);
                final busy = _busy.contains(item['id'].toString());
                final colour = status == 'published'
                    ? _managerGreen
                    : status == 'completed'
                    ? Colors.blueGrey
                    : status == 'cancelled'
                    ? Colors.red
                    : Colors.orange.shade800;
                return Card(
                  margin: const EdgeInsets.only(bottom: 10),
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          (item['title'] ?? 'Initiative').toString(),
                          style: const TextStyle(
                            color: _managerInk,
                            fontWeight: FontWeight.w800,
                            fontSize: 16,
                          ),
                        ),
                        const SizedBox(height: 7),
                        Text(
                          (item['summary'] ?? '').toString(),
                          maxLines: 3,
                          overflow: TextOverflow.ellipsis,
                        ),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            Chip(
                              label: Text(status.toUpperCase()),
                              labelStyle: TextStyle(
                                color: colour,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            Chip(
                              label: Text(
                                '${count['milestones'] ?? 0} milestones',
                              ),
                            ),
                            Chip(
                              label: Text(
                                '${count['issues'] ?? 0} linked issues',
                              ),
                            ),
                          ],
                        ),
                        TextButton.icon(
                          onPressed: () => Navigator.of(context).push(
                            MaterialPageRoute(
                              builder: (_) => InitiativeDetailManagementScreen(
                                initiativeId: item['id'].toString(),
                              ),
                            ),
                          ),
                          icon: const Icon(Icons.tune),
                          label: const Text('Open project operations'),
                        ),
                        if (next.isNotEmpty)
                          Align(
                            alignment: Alignment.centerRight,
                            child: PopupMenuButton<String>(
                              enabled: !busy,
                              onSelected: (value) => _changeStatus(item, value),
                              itemBuilder: (_) => next
                                  .map(
                                    (value) => PopupMenuItem(
                                      value: value,
                                      child: Text(
                                        value
                                            .replaceAll('_', ' ')
                                            .toUpperCase(),
                                      ),
                                    ),
                                  )
                                  .toList(),
                              child: const Padding(
                                padding: EdgeInsets.all(8),
                                child: Text(
                                  'Change status',
                                  style: TextStyle(
                                    color: _managerGreen,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                );
              }),
            ],
          );
        },
      ),
    ),
  );
}
