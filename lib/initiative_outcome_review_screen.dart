import 'package:flutter/material.dart';

import 'api_service.dart';

const _outcomeGreen = Color(0xFF16845B);
const _outcomeInk = Color(0xFF172B4D);

class InitiativeOutcomeReviewScreen extends StatefulWidget {
  const InitiativeOutcomeReviewScreen({super.key});

  @override
  State<InitiativeOutcomeReviewScreen> createState() =>
      _InitiativeOutcomeReviewScreenState();
}

class _InitiativeOutcomeReviewScreenState
    extends State<InitiativeOutcomeReviewScreen> {
  late Future<List<Map<String, dynamic>>> _queue;
  final Set<String> _busy = {};

  @override
  void initState() {
    super.initState();
    _load();
  }

  void _load() {
    _queue = api.get('/initiatives/verification/queue?limit=50&offset=0').then((
      value,
    ) {
      if (value is! List) {
        throw const ApiException(
          'Unexpected initiative review queue response.',
        );
      }
      return value
          .whereType<Map>()
          .map((row) => Map<String, dynamic>.from(row))
          .toList();
    });
  }

  Future<void> _refresh() async {
    setState(_load);
    await _queue;
  }

  Future<void> _viewEvidence(Map<String, dynamic> evidence) async {
    final upload = evidence['upload'] is Map
        ? Map<String, dynamic>.from(evidence['upload'] as Map)
        : <String, dynamic>{};
    final path = (upload['path'] ?? '').toString();
    final mime = (upload['mimeType'] ?? '').toString();
    if (path.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Evidence file reference is unavailable.'),
        ),
      );
      return;
    }
    try {
      final bytes = await api.getBytes(path);
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (context) => Dialog(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                ListTile(
                  leading: const Icon(Icons.lock_outline, color: _outcomeGreen),
                  title: const Text('Private milestone evidence'),
                  subtitle: Text(
                    '$mime • ${upload['sizeBytes'] ?? 'Size unavailable'} bytes',
                  ),
                ),
                Flexible(
                  child: mime.startsWith('image/')
                      ? InteractiveViewer(
                          child: Image.memory(bytes, fit: BoxFit.contain),
                        )
                      : const Padding(
                          padding: EdgeInsets.all(24),
                          child: Text(
                            'This file is securely retrieved, but this preview supports image evidence only.',
                          ),
                        ),
                ),
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton(
                    onPressed: () => Navigator.pop(context),
                    child: const Text('Close'),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(error.toString())));
      }
    }
  }

  Future<void> _decide(Map<String, dynamic> item, String status) async {
    final id = item['id'].toString();
    final note = TextEditingController();
    final accepted = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(status.replaceAll('_', ' ').toUpperCase()),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text(
              'Record the independent review findings. This decision cannot be changed after submission.',
            ),
            const SizedBox(height: 12),
            TextField(
              controller: note,
              minLines: 2,
              maxLines: 4,
              maxLength: 1500,
              decoration: const InputDecoration(
                labelText: 'Review findings (required)',
                border: OutlineInputBorder(),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Submit decision'),
          ),
        ],
      ),
    );
    if (accepted != true || !mounted) {
      note.dispose();
      return;
    }
    final reviewNote = note.text.trim();
    note.dispose();
    if (reviewNote.length < 3 || reviewNote.length > 1500) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Review findings must be 3 to 1,500 characters.'),
        ),
      );
      return;
    }
    setState(() => _busy.add(id));
    try {
      await api.patch('/initiatives/verification/$id', {
        'status': status,
        'note': reviewNote,
      });
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Outcome review recorded: ${status.replaceAll('_', ' ')}.',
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

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Initiative outcome review'),
      actions: [
        IconButton(onPressed: _refresh, icon: const Icon(Icons.refresh)),
      ],
    ),
    body: FutureBuilder<List<Map<String, dynamic>>>(
      future: _queue,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Center(child: CircularProgressIndicator());
        }
        if (snapshot.hasError) {
          return Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(snapshot.error.toString(), textAlign: TextAlign.center),
                  TextButton(onPressed: _refresh, child: const Text('Retry')),
                ],
              ),
            ),
          );
        }
        final rows = snapshot.data ?? [];
        if (rows.isEmpty) {
          return const Center(
            child: Padding(
              padding: EdgeInsets.all(28),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.task_alt_outlined, size: 48, color: _outcomeGreen),
                  SizedBox(height: 12),
                  Text(
                    'No initiative outcomes awaiting review.',
                    style: TextStyle(
                      fontWeight: FontWeight.w800,
                      color: _outcomeInk,
                    ),
                  ),
                  SizedBox(height: 6),
                  Text(
                    'Completed milestones submitted by verified organisations will appear here.',
                  ),
                ],
              ),
            ),
          );
        }
        return RefreshIndicator(
          onRefresh: _refresh,
          child: ListView.separated(
            padding: const EdgeInsets.all(12),
            itemCount: rows.length,
            separatorBuilder: (_, _) => const SizedBox(height: 10),
            itemBuilder: (context, index) {
              final item = rows[index];
              final milestone = item['milestone'] is Map
                  ? Map<String, dynamic>.from(item['milestone'] as Map)
                  : <String, dynamic>{};
              final initiative = milestone['initiative'] is Map
                  ? Map<String, dynamic>.from(milestone['initiative'] as Map)
                  : <String, dynamic>{};
              final organization = initiative['organization'] is Map
                  ? Map<String, dynamic>.from(initiative['organization'] as Map)
                  : <String, dynamic>{};
              final evidence =
                  item['milestone'] is Map && milestone['evidence'] is List
                  ? (milestone['evidence'] as List)
                        .whereType<Map>()
                        .map((v) => Map<String, dynamic>.from(v))
                        .toList()
                  : <Map<String, dynamic>>[];
              final id = item['id'].toString();
              final busy = _busy.contains(id);
              return Card(
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          const Icon(
                            Icons.fact_check_outlined,
                            color: _outcomeGreen,
                          ),
                          const SizedBox(width: 8),
                          const Expanded(
                            child: Text(
                              'PENDING INDEPENDENT REVIEW',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w900,
                                color: _outcomeGreen,
                              ),
                            ),
                          ),
                          Text(
                            '${evidence.length} evidence file(s)',
                            style: const TextStyle(fontSize: 11),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Text(
                        (initiative['title'] ?? 'Community initiative')
                            .toString(),
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w900,
                          color: _outcomeInk,
                        ),
                      ),
                      Text(
                        (milestone['title'] ?? 'Completed milestone')
                            .toString(),
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                      if ((organization['name'] ?? '').toString().isNotEmpty)
                        Text('Organisation: ${organization['name']}'),
                      if ((item['requestNote'] ?? '')
                          .toString()
                          .isNotEmpty) ...[
                        const SizedBox(height: 6),
                        Text('Submission: ${item['requestNote']}'),
                      ],
                      const SizedBox(height: 8),
                      for (final file in evidence)
                        ListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          leading: const Icon(
                            Icons.attach_file,
                            color: _outcomeGreen,
                          ),
                          title: Text(
                            (file['upload'] is Map
                                    ? (file['upload']['mimeType'] ??
                                          'Evidence file')
                                    : 'Evidence file')
                                .toString(),
                          ),
                          subtitle: Text(
                            'Added ${file['createdAt'] ?? 'date unavailable'}',
                          ),
                          trailing: IconButton(
                            tooltip: 'Inspect private evidence',
                            onPressed: busy ? null : () => _viewEvidence(file),
                            icon: const Icon(Icons.visibility_outlined),
                          ),
                        ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          OutlinedButton(
                            onPressed: busy
                                ? null
                                : () => _decide(item, 'needs_more_evidence'),
                            child: const Text('Request more evidence'),
                          ),
                          OutlinedButton(
                            onPressed: busy
                                ? null
                                : () => _decide(item, 'rejected'),
                            child: const Text('Reject claim'),
                          ),
                          FilledButton.icon(
                            onPressed: busy
                                ? null
                                : () => _decide(item, 'verified'),
                            icon: busy
                                ? const SizedBox(
                                    width: 16,
                                    height: 16,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                    ),
                                  )
                                : const Icon(Icons.verified),
                            label: const Text('Verify outcome'),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        );
      },
    ),
  );
}
