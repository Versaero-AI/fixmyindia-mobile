import 'package:flutter/material.dart';

import 'api_service.dart';

const _govOpsGreen = Color(0xFF16845B);
const _govOpsInk = Color(0xFF172B4D);

class GovernmentOperationsScreen extends StatefulWidget {
  const GovernmentOperationsScreen({super.key});

  @override
  State<GovernmentOperationsScreen> createState() =>
      _GovernmentOperationsScreenState();
}

class _GovernmentOperationsScreenState
    extends State<GovernmentOperationsScreen> {
  String _govtStatus = '';
  late Future<List<Map<String, dynamic>>> _posts;

  @override
  void initState() {
    super.initState();
    _load();
  }

  void _load() {
    final query =
        '/govt/posts?status=active&limit=100&offset=0'
        '${_govtStatus.isEmpty ? '' : '&govtStatus=$_govtStatus'}';
    _posts = api.get(query).then((value) {
      if (value is! List)
        throw const ApiException('Unexpected government queue response.');
      return value
          .whereType<Map>()
          .map((item) => Map<String, dynamic>.from(item))
          .toList();
    });
  }

  Future<void> _refresh() async {
    setState(_load);
    await _posts;
  }

  Future<void> _open(Map<String, dynamic> post) async {
    await Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => _GovernmentCaseOperations(post: post)),
    );
    if (mounted) setState(_load);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text(
        'Government operations',
        style: TextStyle(fontWeight: FontWeight.w900),
      ),
    ),
    body: Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              ChoiceChip(
                label: const Text('All cases'),
                selected: _govtStatus.isEmpty,
                onSelected: (_) => setState(() {
                  _govtStatus = '';
                  _load();
                }),
              ),
              for (final status in [
                'acknowledged',
                'in_progress',
                'pending_verification',
                'resolved',
                'rejected',
              ])
                ChoiceChip(
                  label: Text(status.replaceAll('_', ' ')),
                  selected: _govtStatus == status,
                  onSelected: (_) => setState(() {
                    _govtStatus = status;
                    _load();
                  }),
                ),
            ],
          ),
        ),
        Expanded(
          child: FutureBuilder<List<Map<String, dynamic>>>(
            future: _posts,
            builder: (context, snapshot) {
              if (snapshot.connectionState == ConnectionState.waiting)
                return const Center(child: CircularProgressIndicator());
              if (snapshot.hasError)
                return Center(
                  child: TextButton(
                    onPressed: _refresh,
                    child: const Text(
                      'Could not load jurisdiction queue. Retry',
                    ),
                  ),
                );
              final posts = snapshot.data ?? [];
              if (posts.isEmpty)
                return const Center(
                  child: Text('No active cases in this queue.'),
                );
              return RefreshIndicator(
                onRefresh: _refresh,
                child: ListView.separated(
                  padding: const EdgeInsets.all(12),
                  itemCount: posts.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 8),
                  itemBuilder: (context, index) {
                    final post = posts[index];
                    final counts = post['_count'] is Map
                        ? Map<String, dynamic>.from(post['_count'] as Map)
                        : <String, dynamic>{};
                    return Card(
                      child: ListTile(
                        title: Text(
                          post['description']?.toString() ?? 'Community issue',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontWeight: FontWeight.w800,
                            color: _govOpsInk,
                          ),
                        ),
                        subtitle: Text(
                          '${post['district'] ?? 'District not set'}, ${post['state'] ?? 'State not set'}\nStatus: ${post['govtStatus'] ?? 'Not yet acknowledged'} • ${counts['votes'] ?? 0} votes',
                        ),
                        isThreeLine: true,
                        trailing: const Icon(
                          Icons.chevron_right,
                          color: _govOpsGreen,
                        ),
                        onTap: () => _open(post),
                      ),
                    );
                  },
                ),
              );
            },
          ),
        ),
      ],
    ),
  );
}

class _GovernmentCaseOperations extends StatefulWidget {
  const _GovernmentCaseOperations({required this.post});
  final Map<String, dynamic> post;
  @override
  State<_GovernmentCaseOperations> createState() =>
      _GovernmentCaseOperationsState();
}

class _GovernmentCaseOperationsState extends State<_GovernmentCaseOperations> {
  late Future<List<dynamic>> _events;
  String _status = '';
  final _note = TextEditingController();
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _status = (widget.post['govtStatus'] ?? '').toString();
    _note.text = (widget.post['govtNote'] ?? '').toString();
    _load();
  }

  void _load() {
    _events = api
        .get('/govt/posts/${widget.post['id']}/events?limit=50&offset=0')
        .then((value) {
          if (value is! List)
            throw const ApiException('Unexpected case timeline response.');
          return value;
        });
  }

  Future<void> _update() async {
    if (_status.isEmpty || _saving) return;
    setState(() => _saving = true);
    try {
      final result = await api.post('/govt/posts/${widget.post['id']}/status', {
        'govtStatus': _status,
        'govtNote': _note.text.trim().isEmpty ? null : _note.text.trim(),
      });
      if (result is Map) {
        widget.post['govtStatus'] = result['govtStatus'];
        widget.post['govtNote'] = result['govtNote'];
      }
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Government case status updated.')),
      );
      setState(_load);
    } catch (error) {
      if (mounted)
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(error.toString())));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Case operations')),
    body: ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Text(
          widget.post['description']?.toString() ?? 'Community issue',
          style: const TextStyle(
            fontSize: 20,
            fontWeight: FontWeight.w900,
            color: _govOpsInk,
          ),
        ),
        const SizedBox(height: 6),
        Text('${widget.post['district'] ?? ''}, ${widget.post['state'] ?? ''}'),
        const SizedBox(height: 18),
        const Text(
          'Update official status',
          style: TextStyle(fontWeight: FontWeight.w800, color: _govOpsInk),
        ),
        const SizedBox(height: 8),
        DropdownButtonFormField<String>(
          value: _status.isEmpty ? null : _status,
          decoration: const InputDecoration(
            border: OutlineInputBorder(),
            labelText: 'Government status',
          ),
          items:
              [
                    'acknowledged',
                    'in_progress',
                    'pending_verification',
                    'resolved',
                    'rejected',
                  ]
                  .map(
                    (value) => DropdownMenuItem(
                      value: value,
                      child: Text(value.replaceAll('_', ' ')),
                    ),
                  )
                  .toList(),
          onChanged: _saving
              ? null
              : (value) => setState(() => _status = value ?? ''),
        ),
        const SizedBox(height: 10),
        TextField(
          controller: _note,
          maxLength: 1000,
          minLines: 2,
          maxLines: 4,
          decoration: const InputDecoration(
            labelText: 'Public update for citizens',
            border: OutlineInputBorder(),
          ),
        ),
        const SizedBox(height: 8),
        FilledButton.icon(
          onPressed: _saving ? null : _update,
          icon: const Icon(Icons.save_outlined),
          label: Text(_saving ? 'Saving…' : 'Save case update'),
        ),
        const Divider(height: 32),
        const Text(
          'Evidence-backed case timeline',
          style: TextStyle(
            fontSize: 17,
            fontWeight: FontWeight.w900,
            color: _govOpsInk,
          ),
        ),
        const SizedBox(height: 8),
        FutureBuilder<List<dynamic>>(
          future: _events,
          builder: (context, snapshot) {
            if (snapshot.connectionState == ConnectionState.waiting)
              return const Padding(
                padding: EdgeInsets.all(20),
                child: Center(child: CircularProgressIndicator()),
              );
            if (snapshot.hasError)
              return TextButton(
                onPressed: () => setState(_load),
                child: const Text('Could not load timeline. Retry'),
              );
            final events = snapshot.data ?? [];
            if (events.isEmpty)
              return const Text('No formal case events recorded yet.');
            return Column(
              children: [
                for (final event in events.whereType<Map>())
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(
                      Icons.verified_outlined,
                      color: _govOpsGreen,
                    ),
                    title: Text(
                      event['eventType']?.toString().replaceAll('_', ' ') ??
                          'Case event',
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                    subtitle: Text(event['createdAt']?.toString() ?? ''),
                  ),
              ],
            );
          },
        ),
        const SizedBox(height: 10),
        const Text(
          'Formal delivery, assignment and resolution evidence events are not created here. They require their own evidence-upload workflow.',
          style: TextStyle(color: Color(0xFF64748B), fontSize: 12),
        ),
      ],
    ),
  );
}
