import 'package:flutter/material.dart';

import 'api_service.dart';
import 'realtime_refresh.dart';

const _supportGreen = Color(0xFF16845B);
const _supportInk = Color(0xFF172B4D);

class SupportScreen extends StatefulWidget {
  const SupportScreen({super.key});
  @override
  State<SupportScreen> createState() => _SupportScreenState();
}

class _SupportScreenState extends State<SupportScreen>
    with RealtimeRefreshMixin<SupportScreen> {
  late Future<List<dynamic>> _tickets;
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
    _tickets = api.get('/support/tickets?limit=50&offset=0').then((v) {
      if (v is! List) throw const ApiException('Unexpected support response.');
      return v;
    });
  }

  Future<void> _refresh() async {
    setState(_load);
    await _tickets;
  }

  Future<void> _createTicket() async {
    final subject = TextEditingController();
    final category = TextEditingController();
    final message = TextEditingController();
    final submit = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Create support ticket'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: subject,
                maxLength: 200,
                decoration: const InputDecoration(
                  labelText: 'Subject (5 to 200 characters)',
                ),
              ),
              TextField(
                controller: category,
                maxLength: 40,
                decoration: const InputDecoration(
                  labelText: 'Category (optional)',
                ),
              ),
              TextField(
                controller: message,
                maxLength: 5000,
                minLines: 3,
                maxLines: 6,
                decoration: const InputDecoration(
                  labelText: 'Describe your issue',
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
            child: const Text('Create ticket'),
          ),
        ],
      ),
    );
    if (submit != true || !mounted) {
      subject.dispose();
      category.dispose();
      message.dispose();
      return;
    }
    final subjectText = subject.text.trim();
    final categoryText = category.text.trim();
    final messageText = message.text.trim();
    String? validationError;
    if (subjectText.length < 5 || subjectText.length > 200) {
      validationError = 'Subject must be between 5 and 200 characters.';
    } else if (categoryText.length > 40) {
      validationError = 'Category must be 40 characters or fewer.';
    } else if (messageText.length < 2 || messageText.length > 5000) {
      validationError = 'Message must be between 2 and 5,000 characters.';
    }
    if (validationError != null) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(validationError)));
      subject.dispose();
      category.dispose();
      message.dispose();
      return;
    }
    try {
      await api.post('/support/tickets', {
        'subject': subjectText,
        'category': categoryText.isEmpty ? null : categoryText,
        'message': messageText,
      });
      if (!mounted) return;
      Navigator.pop(context);
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Support ticket created.')));
      await _refresh();
    } catch (e) {
      if (mounted)
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(e.toString())));
    } finally {
      subject.dispose();
      category.dispose();
      message.dispose();
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Help & support')),
    floatingActionButton: FloatingActionButton.extended(
      onPressed: _createTicket,
      backgroundColor: _supportGreen,
      foregroundColor: Colors.white,
      icon: const Icon(Icons.add),
      label: const Text('New ticket'),
    ),
    body: RefreshIndicator(
      onRefresh: _refresh,
      child: ListView(
        padding: const EdgeInsets.all(18),
        children: [
          Container(
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              color: const Color(0xFFE5F3EB),
              borderRadius: BorderRadius.circular(18),
            ),
            child: const Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'We’re here to help',
                  style: TextStyle(
                    color: _supportInk,
                    fontSize: 21,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                SizedBox(height: 6),
                Text(
                  'Create a ticket and keep the conversation in one place. You can follow replies and status updates here.',
                  style: TextStyle(color: Color(0xFF526477), height: 1.4),
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),
          const Text(
            'Your tickets',
            style: TextStyle(
              color: _supportInk,
              fontSize: 18,
              fontWeight: FontWeight.w900,
            ),
          ),
          const SizedBox(height: 10),
          FutureBuilder<List<dynamic>>(
            future: _tickets,
            builder: (context, s) {
              if (s.connectionState == ConnectionState.waiting)
                return const Padding(
                  padding: EdgeInsets.all(25),
                  child: Center(
                    child: CircularProgressIndicator(color: _supportGreen),
                  ),
                );
              if (s.hasError)
                return Center(
                  child: TextButton.icon(
                    onPressed: _refresh,
                    icon: const Icon(Icons.refresh),
                    label: const Text('Could not load tickets. Retry'),
                  ),
                );
              final rows = s.data ?? [];
              if (rows.isEmpty)
                return const Padding(
                  padding: EdgeInsets.all(20),
                  child: Text(
                    'No support tickets yet. Tap New ticket if you need a hand.',
                  ),
                );
              return Column(
                children: rows.map((row) {
                  final t = row is Map
                      ? Map<String, dynamic>.from(row)
                      : <String, dynamic>{};
                  return Card(
                    color: Colors.white,
                    child: ListTile(
                      leading: const CircleAvatar(
                        backgroundColor: Color(0xFFE5F3EB),
                        child: Icon(Icons.support_agent, color: _supportGreen),
                      ),
                      title: Text(
                        (t['subject'] ?? 'Support ticket').toString(),
                        style: const TextStyle(fontWeight: FontWeight.w800),
                      ),
                      subtitle: Text(
                        '${t['category'] ?? 'General'} • Updated ${_date(t['updatedAt'])}',
                      ),
                      trailing: _StatusChip(
                        status: (t['status'] ?? 'open').toString(),
                      ),
                      onTap: () =>
                          Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (_) => SupportTicketScreen(
                                ticketId: (t['id'] ?? '').toString(),
                              ),
                            ),
                          ).then((_) {
                            if (mounted) _refresh();
                          }),
                    ),
                  );
                }).toList(),
              );
            },
          ),
        ],
      ),
    ),
  );
}

String _date(dynamic value) {
  final date = DateTime.tryParse((value ?? '').toString());
  if (date == null) return 'recently';
  return '${date.day.toString().padLeft(2, '0')}/${date.month.toString().padLeft(2, '0')}/${date.year}';
}

class _StatusChip extends StatelessWidget {
  const _StatusChip({required this.status});
  final String status;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
    decoration: BoxDecoration(
      color: const Color(0xFFE5F3EB),
      borderRadius: BorderRadius.circular(20),
    ),
    child: Text(
      status.replaceAll('_', ' '),
      style: const TextStyle(
        color: _supportGreen,
        fontSize: 11,
        fontWeight: FontWeight.w800,
      ),
    ),
  );
}

class SupportTicketScreen extends StatefulWidget {
  const SupportTicketScreen({super.key, required this.ticketId});
  final String ticketId;
  @override
  State<SupportTicketScreen> createState() => _SupportTicketScreenState();
}

class _SupportTicketScreenState extends State<SupportTicketScreen>
    with RealtimeRefreshMixin<SupportTicketScreen> {
  late Future<Map<String, dynamic>> _ticket;
  bool _sending = false;
  @override
  void initState() {
    super.initState();
    _load();
    startRealtimeRefresh();
  }

  @override
  void onRealtimeRefresh() {
    setState(_load);
  }

  void _load() {
    _ticket = api.get('/support/tickets/${widget.ticketId}').then((v) {
      if (v is! Map) throw const ApiException('Unexpected ticket response.');
      return Map<String, dynamic>.from(v);
    });
  }

  Future<void> _refresh() async {
    setState(_load);
    await _ticket;
  }

  Future<void> _reply() async {
    final controller = TextEditingController();
    final submit = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Send a reply'),
        content: TextField(
          controller: controller,
          autofocus: true,
          minLines: 3,
          maxLines: 6,
          maxLength: 5000,
          decoration: const InputDecoration(hintText: 'Write your message'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Send'),
          ),
        ],
      ),
    );
    if (submit != true || controller.text.trim().length < 2 || !mounted) {
      controller.dispose();
      return;
    }
    setState(() => _sending = true);
    try {
      await api.post('/support/tickets/${widget.ticketId}/messages', {
        'text': controller.text.trim(),
      });
      await _refresh();
    } catch (e) {
      if (mounted)
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(e.toString())));
    } finally {
      controller.dispose();
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Ticket conversation')),
    floatingActionButton: FloatingActionButton.extended(
      onPressed: _sending ? null : _reply,
      backgroundColor: _supportGreen,
      foregroundColor: Colors.white,
      icon: const Icon(Icons.reply),
      label: Text(_sending ? 'Sending…' : 'Reply'),
    ),
    body: FutureBuilder<Map<String, dynamic>>(
      future: _ticket,
      builder: (context, s) {
        if (s.connectionState == ConnectionState.waiting)
          return const Center(
            child: CircularProgressIndicator(color: _supportGreen),
          );
        if (s.hasError || !s.hasData)
          return Center(
            child: TextButton(
              onPressed: _refresh,
              child: const Text('Could not load ticket. Retry'),
            ),
          );
        final t = s.data!;
        final messages = t['messages'] is List
            ? t['messages'] as List
            : <dynamic>[];
        final closed = [
          'resolved',
          'closed',
        ].contains((t['status'] ?? '').toString());
        return RefreshIndicator(
          onRefresh: _refresh,
          child: ListView(
            padding: const EdgeInsets.all(18),
            children: [
              Text(
                (t['subject'] ?? 'Support ticket').toString(),
                style: const TextStyle(
                  color: _supportInk,
                  fontSize: 23,
                  fontWeight: FontWeight.w900,
                ),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  _StatusChip(status: (t['status'] ?? 'open').toString()),
                  const SizedBox(width: 8),
                  Text(
                    (t['category'] ?? 'General').toString(),
                    style: const TextStyle(color: Colors.black54),
                  ),
                ],
              ),
              if (closed)
                const Padding(
                  padding: EdgeInsets.only(top: 12),
                  child: Text(
                    'This ticket is closed or resolved. You can still read the conversation.',
                    style: TextStyle(color: Colors.black54),
                  ),
                ),
              const SizedBox(height: 18),
              ...messages.map((value) {
                final m = value is Map
                    ? Map<String, dynamic>.from(value)
                    : <String, dynamic>{};
                return Container(
                  margin: const EdgeInsets.only(bottom: 10),
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF0F4F2),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        (m['sender'] is Map
                                ? (m['sender'] as Map)['displayName']
                                : null) ??
                            'Support conversation',
                        style: const TextStyle(
                          color: _supportGreen,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        (m['text'] ?? '').toString(),
                        style: const TextStyle(height: 1.4),
                      ),
                      const SizedBox(height: 5),
                      Align(
                        alignment: Alignment.centerRight,
                        child: Text(
                          _date(m['createdAt']),
                          style: const TextStyle(
                            color: Colors.black45,
                            fontSize: 11,
                          ),
                        ),
                      ),
                    ],
                  ),
                );
              }),
              if (messages.isEmpty) const Text('No messages yet.'),
              if (closed) const SizedBox(height: 55),
            ],
          ),
        );
      },
    ),
  );
}
