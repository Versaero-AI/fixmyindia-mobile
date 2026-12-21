import 'package:flutter/material.dart';

import 'api_service.dart';
import 'realtime_refresh.dart';

const _govGreen = Color(0xFF16845B);
const _govInk = Color(0xFF172B4D);

class GovernmentCaseScreen extends StatefulWidget {
  const GovernmentCaseScreen({super.key, required this.post});
  final Map<String, dynamic> post;
  @override
  State<GovernmentCaseScreen> createState() => _GovernmentCaseScreenState();
}

class _GovernmentCaseScreenState extends State<GovernmentCaseScreen>
    with RealtimeRefreshMixin<GovernmentCaseScreen> {
  late Future<List<dynamic>> _events;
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
    _events = api
        .get('/govt/posts/${widget.post['id']}/events?limit=50&offset=0')
        .then((value) {
          if (value is! List)
            throw const ApiException(
              'Unexpected government case timeline response.',
            );
          return value;
        });
  }

  Future<void> _refresh() async {
    setState(_load);
    await _events;
  }

  String get _status =>
      (widget.post['govtStatus'] ?? 'not_yet_acknowledged').toString();

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Government case tracking')),
    body: RefreshIndicator(
      onRefresh: _refresh,
      child: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Container(
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              color: const Color(0xFFE5F3EB),
              borderRadius: BorderRadius.circular(18),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Official case progress',
                  style: TextStyle(
                    color: _govInk,
                    fontSize: 20,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  (widget.post['description'] ?? 'Community report').toString(),
                  maxLines: 4,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: Color(0xFF526477)),
                ),
                const SizedBox(height: 14),
                const Text(
                  'Current government status',
                  style: TextStyle(color: Color(0xFF526477), fontSize: 12),
                ),
                const SizedBox(height: 5),
                Text(
                  _status.replaceAll('_', ' ').toUpperCase(),
                  style: const TextStyle(
                    color: _govGreen,
                    fontSize: 16,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                if ((widget.post['govtNote'] ?? '')
                    .toString()
                    .trim()
                    .isNotEmpty) ...[
                  const SizedBox(height: 9),
                  Text(
                    widget.post['govtNote'].toString(),
                    style: const TextStyle(color: _govInk, height: 1.4),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 22),
          const Text(
            'Case timeline',
            style: TextStyle(
              color: _govInk,
              fontSize: 18,
              fontWeight: FontWeight.w900,
            ),
          ),
          const SizedBox(height: 8),
          FutureBuilder<List<dynamic>>(
            future: _events,
            builder: (context, s) {
              if (s.connectionState == ConnectionState.waiting)
                return const Padding(
                  padding: EdgeInsets.all(24),
                  child: Center(
                    child: CircularProgressIndicator(color: _govGreen),
                  ),
                );
              if (s.hasError)
                return Center(
                  child: TextButton.icon(
                    onPressed: _refresh,
                    icon: const Icon(Icons.refresh),
                    label: const Text('Timeline unavailable. Retry'),
                  ),
                );
              final rows = s.data ?? [];
              if (rows.isEmpty)
                return const Padding(
                  padding: EdgeInsets.all(16),
                  child: Text(
                    'No public government actions have been recorded for this report yet. The timeline will appear here when an authority records an update.',
                  ),
                );
              return Column(
                children: rows.map((value) {
                  final event = value is Map
                      ? Map<String, dynamic>.from(value)
                      : <String, dynamic>{};
                  final type = (event['eventType'] ?? 'case_update').toString();
                  final note = (event['note'] ?? '').toString();
                  final authority = (event['authorityName'] ?? '').toString();
                  return Container(
                    margin: const EdgeInsets.only(bottom: 10),
                    padding: const EdgeInsets.all(15),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: const Color(0xFFE7ECE8)),
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Padding(
                          padding: EdgeInsets.only(top: 2),
                          child: Icon(
                            Icons.verified_outlined,
                            color: _govGreen,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                type.replaceAll('_', ' ').toUpperCase(),
                                style: const TextStyle(
                                  color: _govInk,
                                  fontWeight: FontWeight.w900,
                                  fontSize: 12,
                                ),
                              ),
                              if (authority.isNotEmpty)
                                Padding(
                                  padding: const EdgeInsets.only(top: 4),
                                  child: Text(
                                    authority,
                                    style: const TextStyle(
                                      color: _govGreen,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                              if (note.isNotEmpty)
                                Padding(
                                  padding: const EdgeInsets.only(top: 6),
                                  child: Text(
                                    note,
                                    style: const TextStyle(height: 1.4),
                                  ),
                                ),
                              const SizedBox(height: 6),
                              Text(
                                _formatDate(event['createdAt']),
                                style: const TextStyle(
                                  color: Colors.black45,
                                  fontSize: 11,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  );
                }).toList(),
              );
            },
          ),
          const SizedBox(height: 55),
        ],
      ),
    ),
  );
}

String _formatDate(dynamic raw) {
  final date = DateTime.tryParse((raw ?? '').toString())?.toLocal();
  if (date == null) return 'Date unavailable';
  return '${date.day.toString().padLeft(2, '0')}/${date.month.toString().padLeft(2, '0')}/${date.year} · ${date.hour.toString().padLeft(2, '0')}:${date.minute.toString().padLeft(2, '0')}';
}
