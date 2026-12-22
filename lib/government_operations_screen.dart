import 'dart:io';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import 'api_service.dart';
import 'realtime_refresh.dart';

const _govOpsGreen = Color(0xFF16845B);
const _govOpsInk = Color(0xFF172B4D);

class GovernmentOperationsScreen extends StatefulWidget {
  const GovernmentOperationsScreen({super.key});

  @override
  State<GovernmentOperationsScreen> createState() =>
      _GovernmentOperationsScreenState();
}

class _GovernmentOperationsScreenState extends State<GovernmentOperationsScreen>
    with RealtimeRefreshMixin<GovernmentOperationsScreen> {
  String _govtStatus = '';
  late Future<List<Map<String, dynamic>>> _posts;

  @override
  void initState() {
    super.initState();
    _load();
    startRealtimeRefresh();
  }

  @override
  bool shouldRefreshForRealtimeEvent(Map<String, dynamic> event) =>
      event['type'] == 'domain_invalidation' &&
      event['domain'] == 'post' &&
      (event['action'] == 'report_created' ||
          event['action'] == 'govt_status_changed' ||
          event['action'] == 'govt_case_event_created');

  @override
  void onRealtimeRefresh() {
    setState(_load);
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
                  child: Padding(
                    padding: const EdgeInsets.all(28),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(
                          Icons.cloud_off_outlined,
                          size: 42,
                          color: _govOpsGreen,
                        ),
                        const SizedBox(height: 12),
                        const Text(
                          'Cases could not be loaded',
                          style: TextStyle(
                            fontWeight: FontWeight.w800,
                            fontSize: 17,
                          ),
                        ),
                        const SizedBox(height: 6),
                        const Text(
                          'Check your connection and try again.',
                          textAlign: TextAlign.center,
                        ),
                        const SizedBox(height: 8),
                        FilledButton.tonalIcon(
                          onPressed: _refresh,
                          icon: const Icon(Icons.refresh),
                          label: const Text('Try again'),
                        ),
                      ],
                    ),
                  ),
                );
              final posts = snapshot.data ?? [];
              if (posts.isEmpty)
                return ListView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  children: const [
                    SizedBox(height: 100),
                    Icon(
                      Icons.assignment_turned_in_outlined,
                      size: 48,
                      color: _govOpsGreen,
                    ),
                    SizedBox(height: 12),
                    Center(
                      child: Text(
                        'No active cases',
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                    SizedBox(height: 6),
                    Center(
                      child: Text(
                        'Cases assigned to your jurisdiction will appear here.',
                      ),
                    ),
                  ],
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

class _GovernmentCaseOperationsState extends State<_GovernmentCaseOperations>
    with RealtimeRefreshMixin<_GovernmentCaseOperations> {
  late Future<List<dynamic>> _events;
  String _status = '';
  final _note = TextEditingController();
  bool _saving = false;
  final _picker = ImagePicker();

  @override
  void initState() {
    super.initState();
    _status = (widget.post['govtStatus'] ?? 'none').toString();
    _note.text = (widget.post['govtNote'] ?? '').toString();
    _load();
    startRealtimeRefresh();
  }

  @override
  void onRealtimeRefresh() {
    setState(_load);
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

  String get _currentStatus => (widget.post['govtStatus'] ?? 'none').toString();

  List<String> get _nextStatuses {
    const transitions = <String, List<String>>{
      'none': ['acknowledged', 'rejected'],
      'acknowledged': ['in_progress', 'rejected'],
      'in_progress': ['pending_verification', 'rejected'],
      'pending_verification': ['in_progress', 'resolved', 'rejected'],
      'resolved': [],
      'rejected': [],
    };
    return transitions[_currentStatus] ?? const [];
  }

  bool _hasEvent(List<dynamic> rows, String type) =>
      rows.any((row) => row is Map && row['eventType'] == type);

  bool _canSelectStatus(String status, List<dynamic> rows) {
    if (status == _currentStatus) return false;
    switch (status) {
      case 'acknowledged':
        return _hasEvent(rows, 'delivery_recorded') &&
            _hasEvent(rows, 'acknowledged');
      case 'in_progress':
        return _hasEvent(rows, 'assigned') &&
            _hasEvent(rows, 'action_reported');
      case 'pending_verification':
        return _hasEvent(rows, 'resolution_reported');
      case 'resolved':
        return _hasEvent(rows, 'verified_resolved');
      case 'rejected':
        return _note.text.trim().isNotEmpty;
      default:
        return false;
    }
  }

  String _statusGuidance(List<dynamic> rows) {
    switch (_currentStatus) {
      case 'none':
        return _hasEvent(rows, 'acknowledged')
            ? 'Delivery and acknowledgement are recorded. You can now set the case to Acknowledged.'
            : 'First record delivery with evidence and a reference, then record the authority acknowledgement. Only then can the status become Acknowledged.';
      case 'acknowledged':
        return 'Record the authority assignment, then record the action taken. Both events are required before setting In progress.';
      case 'in_progress':
        return 'After work is completed, report the resolution and attach private evidence. The case can then move to Pending verification.';
      case 'pending_verification':
        return 'An independent reviewer must verify the resolution before the case can be marked Resolved.';
      case 'resolved':
        return 'This case is resolved. Its status is final.';
      case 'rejected':
        return 'This case was rejected. Its status is final.';
      default:
        return 'Follow the evidence-backed case steps below.';
    }
  }

  bool _canRecordEvent(String type, List<dynamic> rows) {
    final has = (String event) => _hasEvent(rows, event);
    switch (type) {
      case 'delivery_recorded':
        return !has('delivery_recorded');
      case 'acknowledged':
        return has('delivery_recorded') &&
            !has('acknowledged') &&
            !has('no_response_recorded');
      case 'assigned':
        return has('acknowledged') && !has('assigned');
      case 'action_reported':
        return has('assigned') && !has('action_reported');
      case 'resolution_reported':
        return has('action_reported') && !has('resolution_reported');
      case 'no_response_recorded':
        final delivery = rows
            .whereType<Map>()
            .where((row) => row['eventType'] == 'delivery_recorded')
            .firstOrNull;
        final created = delivery == null
            ? null
            : DateTime.tryParse((delivery['createdAt'] ?? '').toString());
        return created != null &&
            DateTime.now().difference(created.toLocal()) >=
                const Duration(days: 7) &&
            !has('acknowledged') &&
            !has('no_response_recorded');
      default:
        return false;
    }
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

  Future<void> _recordEvent(String eventType) async {
    final authority = TextEditingController();
    final channel = TextEditingController();
    final reference = TextEditingController();
    final note = TextEditingController();
    String? uploadId;
    final needsEvidence =
        eventType == 'delivery_recorded' || eventType == 'resolution_reported';
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialog) => AlertDialog(
          title: Text(eventType.replaceAll('_', ' ')),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (eventType != 'no_response_recorded')
                  TextField(
                    controller: authority,
                    maxLength: 180,
                    decoration: const InputDecoration(
                      labelText: 'Authority / department (required)',
                    ),
                  ),
                if (eventType == 'delivery_recorded') ...[
                  TextField(
                    controller: channel,
                    maxLength: 80,
                    decoration: const InputDecoration(
                      labelText: 'Delivery channel (required)',
                    ),
                  ),
                  TextField(
                    controller: reference,
                    maxLength: 160,
                    decoration: const InputDecoration(
                      labelText: 'Delivery reference (required)',
                    ),
                  ),
                ],
                TextField(
                  controller: note,
                  maxLength: 1500,
                  minLines: 2,
                  maxLines: 4,
                  decoration: const InputDecoration(
                    labelText: 'Note (optional)',
                  ),
                ),
                if (needsEvidence)
                  Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: OutlinedButton.icon(
                      onPressed: () async {
                        final picked = await _picker.pickImage(
                          source: ImageSource.gallery,
                          imageQuality: 85,
                        );
                        if (picked == null) return;
                        try {
                          final id = await api.uploadPrivateEvidence(
                            File(picked.path),
                          );
                          setDialog(() => uploadId = id);
                        } catch (e) {
                          if (mounted)
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(content: Text(e.toString())),
                            );
                        }
                      },
                      icon: Icon(
                        uploadId == null ? Icons.attach_file : Icons.verified,
                      ),
                      label: Text(
                        uploadId == null
                            ? 'Attach private evidence photo'
                            : 'Evidence attached',
                      ),
                    ),
                  ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Record event'),
            ),
          ],
        ),
      ),
    );
    if (confirmed == true) {
      final authorityValue = authority.text.trim();
      final channelValue = channel.text.trim();
      final referenceValue = reference.text.trim();
      final noteValue = note.text.trim();
      String? validationMessage;
      if (eventType != 'no_response_recorded' &&
          (authorityValue.length < 2 || authorityValue.length > 180)) {
        validationMessage =
            'Enter an authority name between 2 and 180 characters.';
      } else if (eventType == 'delivery_recorded' &&
          (channelValue.length < 2 || channelValue.length > 80)) {
        validationMessage =
            'Enter a delivery channel between 2 and 80 characters.';
      } else if (eventType == 'delivery_recorded' &&
          (referenceValue.length < 2 || referenceValue.length > 160)) {
        validationMessage =
            'Enter a delivery reference between 2 and 160 characters.';
      } else if (noteValue.length > 1500) {
        validationMessage = 'The note must be 1,500 characters or fewer.';
      }
      if (validationMessage != null) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(validationMessage)));
      } else if (needsEvidence && uploadId == null) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Private evidence is required for this event.'),
          ),
        );
      } else {
        setState(() => _saving = true);
        try {
          await api.post('/govt/posts/${widget.post['id']}/events', {
            'eventType': eventType,
            'authorityName': authorityValue.isEmpty ? null : authorityValue,
            'channel': channelValue.isEmpty ? null : channelValue,
            'reference': referenceValue.isEmpty ? null : referenceValue,
            'note': noteValue.isEmpty ? null : noteValue,
            'uploadId': uploadId,
          });
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(content: Text('Case event recorded.')),
            );
            setState(_load);
          }
        } catch (e) {
          if (mounted)
            ScaffoldMessenger.of(context)
                .showSnackBar(SnackBar(content: Text(e.toString())));
        } finally {
          if (mounted) setState(() => _saving = false);
        }
      }
    }
    authority.dispose();
    channel.dispose();
    reference.dispose();
    note.dispose();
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
        FutureBuilder<List<dynamic>>(
          future: _events,
          builder: (context, snapshot) {
            final rows = snapshot.data ?? const <dynamic>[];
            final options = <String>[_currentStatus, ..._nextStatuses];
            final selected = options.contains(_status)
                ? _status
                : _currentStatus;
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                DropdownButtonFormField<String>(
                  value: selected,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    border: OutlineInputBorder(),
                    labelText: 'Government status',
                  ),
                  items: options.map((status) {
                    final isCurrent = status == _currentStatus;
                    final enabled =
                        !isCurrent && _canSelectStatus(status, rows);
                    final label = status == 'none'
                        ? 'Not started'
                        : status.replaceAll('_', ' ');
                    return DropdownMenuItem<String>(
                      value: status,
                      enabled: enabled,
                      child: Text(isCurrent ? '$label · current' : label),
                    );
                  }).toList(),
                  onChanged:
                      _saving ||
                          snapshot.connectionState != ConnectionState.done
                      ? null
                      : (value) =>
                            setState(() => _status = value ?? _currentStatus),
                ),
                const SizedBox(height: 8),
                Text(
                  snapshot.hasError
                      ? 'Case prerequisites could not be loaded. Refresh the timeline before changing status.'
                      : _statusGuidance(rows),
                  style: const TextStyle(
                    color: Color(0xFF526477),
                    fontSize: 12,
                    height: 1.4,
                  ),
                ),
                if (_status == 'rejected')
                  const Padding(
                    padding: EdgeInsets.only(top: 5),
                    child: Text(
                      'A rejection reason is required in the public update field.',
                      style: TextStyle(color: Color(0xFFB54708), fontSize: 12),
                    ),
                  ),
              ],
            );
          },
        ),
        const SizedBox(height: 10),
        TextField(
          controller: _note,
          maxLength: 1000,
          minLines: 2,
          maxLines: 4,
          onChanged: (_) => setState(() {}),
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
          'Record formal case events',
          style: TextStyle(
            fontSize: 17,
            fontWeight: FontWeight.w900,
            color: _govOpsInk,
          ),
        ),
        const SizedBox(height: 6),
        const Text(
          'Complete the steps in order. Each event is recorded in the evidence-backed timeline; unavailable steps stay disabled until their prerequisites are met.',
          style: TextStyle(color: Color(0xFF526477), fontSize: 12, height: 1.4),
        ),
        const SizedBox(height: 10),
        FutureBuilder<List<dynamic>>(
          future: _events,
          builder: (context, snapshot) {
            final rows = snapshot.data ?? const <dynamic>[];
            final eventLabels = const [
              ('delivery_recorded', '1. Record delivery'),
              ('acknowledged', '2. Acknowledge'),
              ('assigned', '3. Record assignment'),
              ('action_reported', '4. Report action'),
              ('resolution_reported', '5. Report resolution'),
              ('no_response_recorded', 'No response (after 7 days)'),
            ];
            return Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final item in eventLabels)
                  Tooltip(
                    message: _canRecordEvent(item.$1, rows)
                        ? 'Record this case event'
                        : 'Complete the earlier required steps first',
                    child: OutlinedButton(
                      onPressed:
                          _saving ||
                              snapshot.connectionState !=
                                  ConnectionState.done ||
                              !_canRecordEvent(item.$1, rows)
                          ? null
                          : () => _recordEvent(item.$1),
                      child: Text(item.$2),
                    ),
                  ),
              ],
            );
          },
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
      ],
    ),
  );
}
