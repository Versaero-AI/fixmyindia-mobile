import 'package:flutter/material.dart';

import 'api_service.dart';

class IncomingContributionClaimsScreen extends StatefulWidget {
  const IncomingContributionClaimsScreen({super.key});

  @override
  State<IncomingContributionClaimsScreen> createState() =>
      _IncomingContributionClaimsScreenState();
}

class _IncomingContributionClaimsScreenState
    extends State<IncomingContributionClaimsScreen> {
  late Future<List<dynamic>> _claims;
  bool _submitting = false;

  @override
  void initState() {
    super.initState();
    _claims = _load();
  }

  Future<List<dynamic>> _load() async {
    final result = await api.get('/initiatives/contributions/incoming');
    if (result is! List) {
      throw const ApiException('Unexpected contribution claims response.');
    }
    return result;
  }

  Future<void> _refresh() async {
    final next = _load();
    setState(() => _claims = next);
    await next;
  }

  Future<void> _viewEvidence(Map<String, dynamic> claim) async {
    try {
      final result = await api.get(
        '/initiatives/${claim['initiativeId']}/contributions/${claim['id']}/evidence',
      );
      if (result is! List) {
        throw const ApiException('Unexpected contribution evidence response.');
      }
      if (!mounted) return;
      final evidence = result
          .whereType<Map>()
          .map((row) => Map<String, dynamic>.from(row))
          .toList();
      if (evidence.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('No evidence has been attached yet.')),
        );
        return;
      }
      await showDialog<void>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('Private contribution evidence'),
          content: SizedBox(
            width: 460,
            child: ListView.separated(
              shrinkWrap: true,
              itemCount: evidence.length,
              separatorBuilder: (_, _) => const Divider(height: 1),
              itemBuilder: (context, index) {
                final row = evidence[index];
                final upload = row['upload'] is Map
                    ? Map<String, dynamic>.from(row['upload'] as Map)
                    : <String, dynamic>{};
                final mime = (upload['mimeType'] ?? 'File').toString();
                return ListTile(
                  leading: Icon(
                    mime.startsWith('image/')
                        ? Icons.image_outlined
                        : Icons.attach_file,
                  ),
                  title: Text(mime),
                  subtitle: Text('${upload['sizeBytes'] ?? 'Unknown'} bytes'),
                  trailing: const Icon(Icons.visibility_outlined),
                  onTap: () => _previewEvidence(row),
                );
              },
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Close'),
            ),
          ],
        ),
      );
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(error.toString())));
      }
    }
  }

  Future<void> _previewEvidence(Map<String, dynamic> evidence) async {
    final upload = evidence['upload'] is Map
        ? Map<String, dynamic>.from(evidence['upload'] as Map)
        : <String, dynamic>{};
    final path = (upload['path'] ?? '').toString();
    final mime = (upload['mimeType'] ?? '').toString();
    if (path.isEmpty) return;
    try {
      final bytes = await api.getBytes(path);
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (dialogContext) => Dialog(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                ListTile(
                  leading: const Icon(Icons.lock_outline),
                  title: const Text('Private evidence file'),
                  subtitle: Text(
                    '$mime • ${upload['sizeBytes'] ?? 'Unknown'} bytes',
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
                            'Secure retrieval succeeded. Preview is available for image evidence.',
                          ),
                        ),
                ),
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton(
                    onPressed: () => Navigator.pop(dialogContext),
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

  Future<void> _respond(Map<String, dynamic> claim, String status) async {
    final note = TextEditingController();
    final title = status == 'confirmed'
        ? 'Confirm contribution'
        : 'Dispute contribution';
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(title),
        content: SizedBox(
          width: 420,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'This response will be recorded against “${claim['initiative']?['title'] ?? 'the initiative'}”.',
              ),
              const SizedBox(height: 14),
              TextField(
                controller: note,
                maxLength: 1000,
                maxLines: 3,
                decoration: const InputDecoration(
                  labelText: 'Note (optional)',
                  hintText: 'Add context for the initiative owner',
                  border: OutlineInputBorder(),
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text(status == 'confirmed' ? 'Confirm' : 'Submit dispute'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) {
      note.dispose();
      return;
    }
    setState(() => _submitting = true);
    try {
      await api.patch(
        '/initiatives/${claim['initiativeId']}/contributions/${claim['id']}/response',
        {'status': status, 'note': note.text.trim()},
      );
      if (!mounted) return;
      await _refresh();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            status == 'confirmed'
                ? 'Contribution confirmed.'
                : 'Contribution disputed.',
          ),
        ),
      );
    } on ApiException catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(error.message)));
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Could not submit the response. Please try again.'),
          ),
        );
      }
    } finally {
      note.dispose();
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Incoming contribution claims')),
    body: RefreshIndicator(
      onRefresh: _refresh,
      child: FutureBuilder<List<dynamic>>(
        future: _claims,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snapshot.hasError) {
            return ListView(
              padding: const EdgeInsets.all(24),
              children: [
                const Icon(Icons.cloud_off_outlined, size: 42),
                const SizedBox(height: 12),
                const Text(
                  'Could not load incoming claims.',
                  textAlign: TextAlign.center,
                ),
                TextButton(onPressed: _refresh, child: const Text('Try again')),
              ],
            );
          }
          final claims = snapshot.data ?? const [];
          if (claims.isEmpty) {
            return ListView(
              padding: const EdgeInsets.all(24),
              children: const [
                SizedBox(height: 70),
                Icon(
                  Icons.verified_user_outlined,
                  size: 48,
                  color: Colors.black38,
                ),
                SizedBox(height: 12),
                Text(
                  'No contribution claims need your response.',
                  textAlign: TextAlign.center,
                ),
              ],
            );
          }
          return ListView.separated(
            padding: const EdgeInsets.all(16),
            itemCount: claims.length,
            separatorBuilder: (_, _) => const SizedBox(height: 10),
            itemBuilder: (context, index) {
              final claim = Map<String, dynamic>.from(claims[index] as Map);
              final initiative = claim['initiative'] is Map
                  ? Map<String, dynamic>.from(claim['initiative'] as Map)
                  : <String, dynamic>{};
              final location = [initiative['district'], initiative['state']]
                  .where(
                    (value) => value != null && value.toString().isNotEmpty,
                  )
                  .join(', ');
              return Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          const Icon(
                            Icons.handshake_outlined,
                            color: Color(0xFF16845B),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              initiative['title']?.toString() ?? 'Initiative',
                              style: const TextStyle(
                                fontWeight: FontWeight.w800,
                                fontSize: 16,
                              ),
                            ),
                          ),
                          const Chip(label: Text('ACTION NEEDED')),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Text(
                        'Initiative owner: ${initiative['organization']?['name'] ?? 'Organisation'}',
                      ),
                      if (location.isNotEmpty)
                        Text(
                          location,
                          style: const TextStyle(color: Colors.black54),
                        ),
                      const SizedBox(height: 10),
                      Text(
                        (claim['role'] ?? 'supported_by')
                            .toString()
                            .replaceAll('_', ' ')
                            .toUpperCase(),
                        style: const TextStyle(
                          fontWeight: FontWeight.w700,
                          color: Color(0xFF16845B),
                        ),
                      ),
                      if ((claim['description'] ?? '')
                          .toString()
                          .isNotEmpty) ...[
                        const SizedBox(height: 6),
                        Text(claim['description'].toString()),
                      ],
                      const SizedBox(height: 6),
                      Text(
                        'Evidence attached: ${claim['evidenceCount'] ?? 0}',
                        style: const TextStyle(color: Colors.black54),
                      ),
                      const SizedBox(height: 14),
                      if ((claim['evidenceCount'] ?? 0) is num &&
                          (claim['evidenceCount'] as num) > 0)
                        Align(
                          alignment: Alignment.centerLeft,
                          child: TextButton.icon(
                            onPressed: () => _viewEvidence(claim),
                            icon: const Icon(Icons.visibility_outlined),
                            label: const Text('Review attached evidence'),
                          ),
                        ),
                      if (_submitting)
                        const LinearProgressIndicator()
                      else
                        Wrap(
                          spacing: 10,
                          runSpacing: 8,
                          children: [
                            FilledButton.icon(
                              onPressed: () => _respond(claim, 'confirmed'),
                              icon: const Icon(Icons.check_circle_outline),
                              label: const Text('Confirm'),
                            ),
                            OutlinedButton.icon(
                              onPressed: () => _respond(claim, 'disputed'),
                              icon: const Icon(Icons.flag_outlined),
                              label: const Text('Dispute'),
                            ),
                          ],
                        ),
                    ],
                  ),
                ),
              );
            },
          );
        },
      ),
    ),
  );
}
