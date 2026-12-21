import 'package:flutter/material.dart';

import 'api_service.dart';
import 'realtime_refresh.dart';

const _staffGreen = Color(0xFF16845B);
const _staffInk = Color(0xFF172B4D);

class SupportStaffScreen extends StatefulWidget {
  const SupportStaffScreen({super.key});

  @override
  State<SupportStaffScreen> createState() => _SupportStaffScreenState();
}

class _SupportStaffScreenState extends State<SupportStaffScreen>
    with RealtimeRefreshMixin<SupportStaffScreen> {
  String _status = '';
  bool _unassigned = false;
  bool _busy = false;
  late Future<List<Map<String, dynamic>>> _tickets;

  @override
  void initState() {
    super.initState();
    _load();
    startRealtimeRefresh();
  }

  @override
  bool shouldRefreshForRealtimeEvent(Map<String, dynamic> event) =>
      event['type'] == 'domain_invalidation' && event['domain'] == 'support';

  @override
  void onRealtimeRefresh() {
    setState(_load);
  }

  void _load() {
    final query =
        '/support/staff/tickets?limit=100&offset=0'
        '${_status.isEmpty ? '' : '&status=$_status'}'
        '${_unassigned ? '&unassignedOnly=true' : ''}';
    _tickets = api.get(query).then((value) {
      if (value is! List)
        throw const ApiException('Unexpected staff ticket response.');
      return value
          .whereType<Map>()
          .map((item) => Map<String, dynamic>.from(item))
          .toList();
    });
  }

  Future<void> _refresh() async {
    setState(_load);
    await _tickets;
  }

  Future<void> _act(
    Map<String, dynamic> ticket,
    String action, {
    String? status,
  }) async {
    setState(() => _busy = true);
    try {
      if (action == 'assign') {
        await api.post('/support/tickets/${ticket['id']}/assign', {});
      } else if (action == 'status') {
        await api.post('/support/tickets/${ticket['id']}/status', {
          'status': status,
        });
      }
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Ticket updated.')));
      setState(_load);
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(error.toString())));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _openTicket(Map<String, dynamic> ticket) async {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => _StaffTicketDetail(ticketId: ticket['id'].toString()),
      ),
    );
    if (mounted) setState(_load);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text(
        'Support workspace',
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
                label: const Text('All'),
                selected: _status.isEmpty,
                onSelected: (_) => setState(() {
                  _status = '';
                  _load();
                }),
              ),
              for (final status in [
                'open',
                'in_progress',
                'escalated',
                'resolved',
                'closed',
              ])
                ChoiceChip(
                  label: Text(status.replaceAll('_', ' ')),
                  selected: _status == status,
                  onSelected: (_) => setState(() {
                    _status = status;
                    _load();
                  }),
                ),
              FilterChip(
                label: const Text('Unassigned only'),
                selected: _unassigned,
                onSelected: (value) => setState(() {
                  _unassigned = value;
                  _load();
                }),
              ),
            ],
          ),
        ),
        Expanded(
          child: FutureBuilder<List<Map<String, dynamic>>>(
            future: _tickets,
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
                          color: _staffInk,
                        ),
                        const SizedBox(height: 12),
                        const Text(
                          'Support inbox unavailable',
                          style: TextStyle(
                            fontWeight: FontWeight.w800,
                            fontSize: 17,
                          ),
                        ),
                        const SizedBox(height: 6),
                        const Text(
                          'Check your connection and retry loading tickets.',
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
              final tickets = snapshot.data ?? [];
              if (tickets.isEmpty)
                return ListView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  children: const [
                    SizedBox(height: 100),
                    Icon(Icons.inbox_outlined, size: 48, color: _staffInk),
                    SizedBox(height: 12),
                    Center(
                      child: Text(
                        'Inbox is clear',
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                    SizedBox(height: 6),
                    Center(
                      child: Text('No tickets match the current filters.'),
                    ),
                  ],
                );
              return RefreshIndicator(
                onRefresh: _refresh,
                child: ListView.separated(
                  padding: const EdgeInsets.all(12),
                  itemCount: tickets.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 8),
                  itemBuilder: (context, index) {
                    final ticket = tickets[index];
                    final owner = ticket['user'] is Map
                        ? Map<String, dynamic>.from(ticket['user'] as Map)
                        : <String, dynamic>{};
                    final assignee = ticket['assignedTo'] is Map
                        ? Map<String, dynamic>.from(ticket['assignedTo'] as Map)
                        : <String, dynamic>{};
                    return Card(
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    ticket['subject']?.toString() ??
                                        'Support ticket',
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w800,
                                      color: _staffInk,
                                    ),
                                  ),
                                ),
                                Chip(
                                  label: Text(
                                    ticket['status']?.toString() ?? 'open',
                                  ),
                                ),
                              ],
                            ),
                            Text(
                              'From: ${owner['displayName'] ?? owner['username'] ?? 'Citizen'}',
                            ),
                            Text(
                              'Assigned: ${assignee['displayName'] ?? 'Unassigned'}',
                            ),
                            const SizedBox(height: 8),
                            Wrap(
                              spacing: 8,
                              children: [
                                OutlinedButton(
                                  onPressed: _busy
                                      ? null
                                      : () => _openTicket(ticket),
                                  child: const Text('Open conversation'),
                                ),
                                if (ticket['assignedToId'] == null)
                                  OutlinedButton(
                                    onPressed: _busy
                                        ? null
                                        : () => _act(ticket, 'assign'),
                                    child: const Text('Assign to me'),
                                  ),
                                PopupMenuButton<String>(
                                  enabled: !_busy,
                                  onSelected: (value) =>
                                      _act(ticket, 'status', status: value),
                                  itemBuilder: (_) =>
                                      [
                                            'open',
                                            'in_progress',
                                            'escalated',
                                            'resolved',
                                            'closed',
                                          ]
                                          .map(
                                            (s) => PopupMenuItem(
                                              value: s,
                                              child: Text(
                                                s.replaceAll('_', ' '),
                                              ),
                                            ),
                                          )
                                          .toList(),
                                  child: const Padding(
                                    padding: EdgeInsets.all(10),
                                    child: Text('Change status'),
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
        ),
      ],
    ),
  );
}

class _StaffTicketDetail extends StatefulWidget {
  const _StaffTicketDetail({required this.ticketId});
  final String ticketId;
  @override
  State<_StaffTicketDetail> createState() => _StaffTicketDetailState();
}

class _StaffTicketDetailState extends State<_StaffTicketDetail> {
  late Future<Map<String, dynamic>> _ticket;
  final _reply = TextEditingController();
  final _note = TextEditingController();
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  void _load() {
    _ticket = api.get('/support/tickets/${widget.ticketId}').then((v) {
      if (v is! Map)
        throw const ApiException('Unexpected ticket detail response.');
      return Map<String, dynamic>.from(v);
    });
  }

  Future<void> _send(String endpoint, TextEditingController controller) async {
    final text = controller.text.trim();
    if (_busy) return;
    if (text.length < 2 || text.length > 5000) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Message must be between 2 and 5,000 characters.'),
        ),
      );
      return;
    }
    setState(() => _busy = true);
    try {
      await api.post('/support/tickets/${widget.ticketId}/$endpoint', {
        'text': text,
      });
      if (!mounted) return;
      controller.clear();
      setState(_load);
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(error.toString())));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  void dispose() {
    _reply.dispose();
    _note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Ticket conversation')),
    body: FutureBuilder<Map<String, dynamic>>(
      future: _ticket,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Center(child: CircularProgressIndicator());
        }
        if (snapshot.hasError) {
          return Center(
            child: TextButton(
              onPressed: () => setState(_load),
              child: const Text('Retry'),
            ),
          );
        }
        final ticket = snapshot.data!;
        final messages = ticket['messages'] is List
            ? ticket['messages'] as List
            : [];
        return ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Text(
              ticket['subject']?.toString() ?? 'Support ticket',
              style: const TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.w900,
                color: _staffInk,
              ),
            ),
            const SizedBox(height: 12),
            for (final item in messages.whereType<Map>())
              Card(
                color: item['internal'] == true
                    ? const Color(0xFFFFF4DD)
                    : Colors.white,
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        item['internal'] == true
                            ? 'INTERNAL NOTE'
                            : 'PUBLIC MESSAGE',
                        style: const TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w900,
                          color: _staffGreen,
                        ),
                      ),
                      const SizedBox(height: 5),
                      Text(item['text']?.toString() ?? ''),
                    ],
                  ),
                ),
              ),
            const SizedBox(height: 12),
            TextField(
              controller: _reply,
              maxLength: 5000,
              minLines: 2,
              maxLines: 4,
              decoration: const InputDecoration(
                labelText: 'Reply to citizen',
                border: OutlineInputBorder(),
              ),
            ),
            Align(
              alignment: Alignment.centerRight,
              child: FilledButton(
                onPressed: _busy ? null : () => _send('messages', _reply),
                child: const Text('Send public reply'),
              ),
            ),
            const Divider(height: 28),
            TextField(
              controller: _note,
              maxLength: 5000,
              minLines: 2,
              maxLines: 4,
              decoration: const InputDecoration(
                labelText: 'Internal staff note',
                border: OutlineInputBorder(),
              ),
            ),
            Align(
              alignment: Alignment.centerRight,
              child: OutlinedButton(
                onPressed: _busy ? null : () => _send('internal-note', _note),
                child: const Text('Add internal note'),
              ),
            ),
          ],
        );
      },
    ),
  );
}
