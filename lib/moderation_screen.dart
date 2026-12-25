import 'package:flutter/material.dart';

import 'api_service.dart';
import 'realtime_refresh.dart';

const _moderationGreen = Color(0xFF16845B);
const _moderationInk = Color(0xFF172B4D);

class ModerationScreen extends StatefulWidget {
  const ModerationScreen({super.key});

  @override
  State<ModerationScreen> createState() => _ModerationScreenState();
}

class _ModerationScreenState extends State<ModerationScreen>
    with RealtimeRefreshMixin<ModerationScreen> {
  late Future<List<Map<String, dynamic>>> _reports;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _load();
    startRealtimeRefresh();
  }

  @override
  bool shouldRefreshForRealtimeEvent(Map<String, dynamic> event) =>
      event['type'] == 'domain_invalidation' && event['domain'] == 'moderation';

  @override
  void onRealtimeRefresh() {
    setState(_load);
  }

  void _load() {
    _reports = api.get('/moderation/reports?limit=100&offset=0').then((value) {
      if (value is! List) {
        throw const ApiException(
          'The moderation queue returned an invalid response.',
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
    await _reports;
  }

  String _label(dynamic value) => (value ?? 'Not provided').toString();

  String _statusLabel(dynamic value) => switch (value?.toString()) {
    'pending' => 'Pending',
    'under_review' => 'Under review',
    'action_taken' => 'Resolved',
    _ => _label(value).replaceAll('_', ' '),
  };

  Future<void> _resolve(Map<String, dynamic> report, String action) async {
    final note = TextEditingController();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(action.replaceAll('_', ' ').toUpperCase()),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('This decision will be recorded in the moderation audit log.'),
            const SizedBox(height: 12),
            TextField(
              controller: note,
              maxLength: 500,
              minLines: 2,
              maxLines: 4,
              decoration: const InputDecoration(
                labelText: 'Moderator note (optional)',
                hintText: 'Add context for this decision',
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Confirm decision'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _busy = true);
    try {
      await api.post('/moderation/reports/${report['id']}/resolve', {
        'action': action,
        if (note.text.trim().isNotEmpty) 'note': note.text.trim(),
      });
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Report resolved.')));
      setState(_load);
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(error.toString())));
    } finally {
      note.dispose();
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _startReview(Map<String, dynamic> report) async {
    if (_busy || report['status'] != 'pending') return;
    setState(() => _busy = true);
    try {
      await api.post('/moderation/reports/${report['id']}/review', const {});
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Report moved to Under review. The reporter was notified.',
          ),
        ),
      );
      setState(_load);
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(error.toString())));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  List<Widget> _actions(Map<String, dynamic> report) {
    final type = report['targetType'];
    final actions = switch (type) {
      'post' => const [
        ('approve_post', 'Approve post', Icons.check_circle_outline),
        ('remove_post', 'Remove post', Icons.delete_outline),
      ],
      'comment' => const [
        ('remove_comment', 'Remove comment', Icons.delete_outline),
      ],
      'user' => const [('ban_user', 'Ban account', Icons.block)],
      _ => const <(String, String, IconData)>[],
    };
    return actions
        .map(
          (item) => OutlinedButton.icon(
            onPressed: _busy ? null : () => _resolve(report, item.$1),
            icon: Icon(item.$3, size: 17),
            label: Text(item.$2),
          ),
        )
        .toList();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text(
        'Moderation queue',
        style: TextStyle(fontWeight: FontWeight.w900),
      ),
      actions: [
        IconButton(
          onPressed: _busy ? null : _refresh,
          icon: const Icon(Icons.refresh),
        ),
      ],
    ),
    body: FutureBuilder<List<Map<String, dynamic>>>(
      future: _reports,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Center(
            child: CircularProgressIndicator(color: _moderationGreen),
          );
        }
        if (snapshot.hasError) {
          return Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(
                    Icons.shield_outlined,
                    size: 42,
                    color: _moderationGreen,
                  ),
                  const SizedBox(height: 12),
                  const Text(
                    'Could not load the moderation queue',
                    style: TextStyle(
                      fontWeight: FontWeight.w800,
                      color: _moderationInk,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(snapshot.error.toString(), textAlign: TextAlign.center),
                  TextButton(
                    onPressed: _refresh,
                    child: const Text('Try again'),
                  ),
                ],
              ),
            ),
          );
        }
        final reports = snapshot.data ?? [];
        if (reports.isEmpty) {
          return RefreshIndicator(
            onRefresh: _refresh,
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              children: const [
                SizedBox(height: 120),
                Icon(
                  Icons.verified_outlined,
                  size: 48,
                  color: _moderationGreen,
                ),
                SizedBox(height: 12),
                Center(
                  child: Text(
                    'Queue is clear',
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w900,
                      color: _moderationInk,
                    ),
                  ),
                ),
                SizedBox(height: 5),
                Center(
                  child: Text(
                    'There are no reports waiting for moderation right now.',
                  ),
                ),
              ],
            ),
          );
        }
        return RefreshIndicator(
          onRefresh: _refresh,
          child: ListView.separated(
            padding: const EdgeInsets.all(16),
            itemCount: reports.length,
            separatorBuilder: (_, _) => const SizedBox(height: 10),
            itemBuilder: (context, index) {
              final report = reports[index];
              final reporter = report['reporter'] is Map
                  ? Map<String, dynamic>.from(report['reporter'] as Map)
                  : <String, dynamic>{};
              final target = report['targetContext'] is Map
                  ? Map<String, dynamic>.from(report['targetContext'] as Map)
                  : <String, dynamic>{};
              final targetUser = target['user'] is Map
                  ? Map<String, dynamic>.from(target['user'] as Map)
                  : <String, dynamic>{};
              final parentPost = target['post'] is Map
                  ? Map<String, dynamic>.from(target['post'] as Map)
                  : <String, dynamic>{};
              return Card(
                color: Colors.white,
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              '${_label(report['targetType']).toUpperCase()} REPORT',
                              style: const TextStyle(
                                color: _moderationInk,
                                fontWeight: FontWeight.w900,
                              ),
                            ),
                          ),
                          Chip(label: Text(_statusLabel(report['status']))),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Text(
                        'Reason: ${_label(report['reasonCode'])}',
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                      if ((report['reasonText'] ?? '')
                          .toString()
                          .trim()
                          .isNotEmpty)
                        Text(report['reasonText'].toString()),
                      const SizedBox(height: 10),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: const Color(0xFFF4F7F5),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'REPORTED CONTENT',
                              style: TextStyle(
                                fontSize: 10,
                                letterSpacing: .8,
                                fontWeight: FontWeight.w900,
                                color: _moderationGreen,
                              ),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              _label(
                                target['description'] ??
                                    target['text'] ??
                                    target['displayName'],
                              ),
                              style: const TextStyle(
                                color: _moderationInk,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            if (target['category'] != null)
                              Text('Category: ${target['category']}'),
                            if (parentPost.isNotEmpty)
                              Text(
                                'On post: ${_label(parentPost['description'])}',
                              ),
                            if (target['status'] != null)
                              Text('Current status: ${target['status']}'),
                            if (targetUser.isNotEmpty)
                              Text(
                                'Author: ${_label(targetUser['displayName'])}',
                              ),
                            if (target.isEmpty)
                              const Text(
                                'Target content is no longer available.',
                              ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 8),
                      SelectableText(
                        'Target ID: ${_label(report['targetId'])}',
                        style: const TextStyle(fontSize: 12),
                      ),
                      Text(
                        'Reported by: ${_label(reporter['displayName'])}',
                        style: const TextStyle(
                          color: Colors.black54,
                          fontSize: 12,
                        ),
                      ),
                      const SizedBox(height: 12),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          if (report['status'] == 'pending')
                            OutlinedButton.icon(
                              onPressed: _busy
                                  ? null
                                  : () => _startReview(report),
                              icon: const Icon(
                                Icons.visibility_outlined,
                                size: 17,
                              ),
                              label: const Text('Start review'),
                            ),
                          ..._actions(report),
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
