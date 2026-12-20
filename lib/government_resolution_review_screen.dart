import 'package:flutter/material.dart';

import 'api_service.dart';

const _reviewGreen = Color(0xFF16845B);
const _reviewInk = Color(0xFF172B4D);

class GovernmentResolutionReviewScreen extends StatefulWidget {
  const GovernmentResolutionReviewScreen({super.key});

  @override
  State<GovernmentResolutionReviewScreen> createState() =>
      _GovernmentResolutionReviewScreenState();
}

class _GovernmentResolutionReviewScreenState
    extends State<GovernmentResolutionReviewScreen> {
  late Future<List<Map<String, dynamic>>> _queue;
  final Set<String> _busy = {};

  @override
  void initState() {
    super.initState();
    _load();
  }

  void _load() {
    _queue = api.get('/govt/review/pending?limit=50&offset=0').then((value) {
      if (value is! Map || value['items'] is! List) {
        throw const ApiException('Unexpected resolution review response.');
      }
      return (value['items'] as List)
          .whereType<Map>()
          .map((row) => Map<String, dynamic>.from(row))
          .toList();
    });
  }

  Future<void> _refresh() async {
    setState(_load);
    await _queue;
  }

  Future<void> _viewEvidence(String postId, String eventId) async {
    try {
      final result = await api.get(
        '/govt/posts/$postId/events/$eventId/evidence',
      );
      if (!mounted) return;
      if (result is! Map ||
          result['path'] is! String ||
          result['visibility'] != 'private') {
        throw const ApiException('The evidence reference was invalid.');
      }
      final bytes = await api.getBytes(result['path'] as String);
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (context) => Dialog(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const ListTile(
                  leading: Icon(Icons.lock_outline, color: _reviewGreen),
                  title: Text('Private resolution evidence'),
                  subtitle: Text('Visible to authorised reviewers only.'),
                ),
                Flexible(
                  child: InteractiveViewer(
                    child: Image.memory(
                      bytes,
                      fit: BoxFit.contain,
                      errorBuilder: (_, _, _) => const Padding(
                        padding: EdgeInsets.all(24),
                        child: Text(
                          'This evidence is not a previewable image.',
                        ),
                      ),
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

  Future<void> _verify(Map<String, dynamic> item) async {
    final post = Map<String, dynamic>.from(item['post'] as Map);
    final postId = post['id'].toString();
    final note = TextEditingController();
    final accepted = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Verify resolution'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text(
              'Confirm that the submitted evidence independently demonstrates that the reported issue has been resolved. This action is final and audited.',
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
            child: const Text('Verify resolution'),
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
    setState(() => _busy.add(postId));
    try {
      await api.post('/govt/posts/$postId/events/verify-resolution', {
        'note': reviewNote,
      });
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Resolution independently verified.')),
      );
      setState(_load);
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(error.toString())));
      }
    } finally {
      if (mounted) setState(() => _busy.remove(postId));
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Resolution verification'),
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
                  Icon(Icons.verified_outlined, size: 48, color: _reviewGreen),
                  SizedBox(height: 12),
                  Text(
                    'No resolutions awaiting verification.',
                    style: TextStyle(
                      fontWeight: FontWeight.w800,
                      color: _reviewInk,
                    ),
                  ),
                  SizedBox(height: 6),
                  Text(
                    'New government resolution claims with private evidence will appear here.',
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
              final post = Map<String, dynamic>.from(item['post'] as Map);
              final event = Map<String, dynamic>.from(
                item['resolutionEvent'] as Map,
              );
              final id = post['id'].toString();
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
                            color: _reviewGreen,
                          ),
                          const SizedBox(width: 8),
                          const Expanded(
                            child: Text(
                              'PENDING INDEPENDENT REVIEW',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w900,
                                color: _reviewGreen,
                              ),
                            ),
                          ),
                          Text(
                            '${post['district'] ?? ''}, ${post['state'] ?? ''}',
                            style: const TextStyle(fontSize: 11),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Text(
                        (post['description'] ?? 'Community issue').toString(),
                        style: const TextStyle(
                          fontWeight: FontWeight.w800,
                          fontSize: 16,
                          color: _reviewInk,
                        ),
                      ),
                      if ((event['authorityName'] ?? '')
                          .toString()
                          .isNotEmpty) ...[
                        const SizedBox(height: 6),
                        Text('Authority: ${event['authorityName']}'),
                      ],
                      if ((event['note'] ?? '').toString().isNotEmpty) ...[
                        const SizedBox(height: 4),
                        Text(event['note'].toString()),
                      ],
                      const SizedBox(height: 4),
                      Text(
                        'Reported: ${event['createdAt'] ?? 'Date unavailable'}',
                        style: const TextStyle(
                          fontSize: 11,
                          color: Colors.black54,
                        ),
                      ),
                      const SizedBox(height: 12),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          OutlinedButton.icon(
                            onPressed: busy
                                ? null
                                : () =>
                                      _viewEvidence(id, event['id'].toString()),
                            icon: const Icon(Icons.lock_outline),
                            label: const Text('Inspect private evidence'),
                          ),
                          FilledButton.icon(
                            onPressed: busy ? null : () => _verify(item),
                            icon: busy
                                ? const SizedBox(
                                    width: 16,
                                    height: 16,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                    ),
                                  )
                                : const Icon(Icons.verified),
                            label: Text(
                              busy ? 'Verifying…' : 'Verify resolution',
                            ),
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
