import 'package:flutter/material.dart';

import 'api_service.dart';
import 'realtime_refresh.dart';
import 'organization_management_screen.dart';

const _green = Color(0xFF16845B);
const _ink = Color(0xFF172B4D);

class InitiativesScreen extends StatefulWidget {
  const InitiativesScreen({super.key});
  @override
  State<InitiativesScreen> createState() => _InitiativesScreenState();
}

class _InitiativesScreenState extends State<InitiativesScreen>
    with RealtimeRefreshMixin<InitiativesScreen> {
  late Future<List<dynamic>> _initiatives;
  late Future<List<dynamic>> _applications;

  @override
  void initState() {
    super.initState();
    _refresh();
    startRealtimeRefresh();
  }

  @override
  bool shouldRefreshForRealtimeEvent(Map<String, dynamic> event) => false;

  @override
  void onRealtimeRefresh() {
    setState(_refresh);
  }

  void _refresh() {
    _initiatives = _fetch('/initiatives?limit=50&offset=0');
    _applications = _fetch(
      '/initiatives/volunteer-applications/me?limit=50&offset=0',
    );
  }

  Future<List<dynamic>> _fetch(String path) async {
    final result = await api.get(path);
    if (result is! List)
      throw const ApiException('Unexpected initiatives response.');
    return result;
  }

  Future<void> _reload() async {
    setState(_refresh);
    await Future.wait([_initiatives, _applications]);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Community initiatives')),
    body: RefreshIndicator(
      onRefresh: _reload,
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
                  'Make change together',
                  style: TextStyle(
                    color: _ink,
                    fontSize: 21,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                SizedBox(height: 6),
                Text(
                  'Discover verified community projects, follow their progress, and apply to volunteer.',
                  style: TextStyle(color: Color(0xFF526477), height: 1.4),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          Card(
            child: ListTile(
              leading: const CircleAvatar(
                backgroundColor: Color(0xFFE5F3EB),
                child: Icon(Icons.apartment_outlined, color: _green),
              ),
              title: const Text(
                'Manage your organisation',
                style: TextStyle(fontWeight: FontWeight.w800, color: _ink),
              ),
              subtitle: const Text(
                'Register an organisation or check its verification status.',
              ),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => const OrganizationManagementScreen(),
                ),
              ),
            ),
          ),
          const SizedBox(height: 22),
          const Text(
            'Explore initiatives',
            style: TextStyle(
              color: _ink,
              fontSize: 18,
              fontWeight: FontWeight.w900,
            ),
          ),
          const SizedBox(height: 10),
          FutureBuilder<List<dynamic>>(
            future: _initiatives,
            builder: (context, snapshot) {
              if (snapshot.connectionState == ConnectionState.waiting)
                return const Padding(
                  padding: EdgeInsets.all(28),
                  child: Center(
                    child: CircularProgressIndicator(color: _green),
                  ),
                );
              if (snapshot.hasError)
                return _RetryPanel(
                  message: 'Could not load initiatives.',
                  onRetry: _reload,
                );
              final rows = snapshot.data ?? [];
              if (rows.isEmpty)
                return const _EmptyPanel(
                  message: 'No published initiatives in this area yet.',
                );
              return Column(
                children: rows.map((row) {
                  final item = row is Map
                      ? Map<String, dynamic>.from(row)
                      : <String, dynamic>{};
                  return _InitiativeCard(
                    item: item,
                    onTap: () =>
                        Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) =>
                                InitiativeDetailScreen(initiative: item),
                          ),
                        ).then((_) {
                          if (mounted) _reload();
                        }),
                  );
                }).toList(),
              );
            },
          ),
          const SizedBox(height: 22),
          const Text(
            'Your volunteer applications',
            style: TextStyle(
              color: _ink,
              fontSize: 18,
              fontWeight: FontWeight.w900,
            ),
          ),
          const SizedBox(height: 10),
          FutureBuilder<List<dynamic>>(
            future: _applications,
            builder: (context, snapshot) {
              if (snapshot.connectionState == ConnectionState.waiting)
                return const LinearProgressIndicator(color: _green);
              if (snapshot.hasError)
                return const Text(
                  'Application history is temporarily unavailable.',
                );
              final rows = snapshot.data ?? [];
              if (rows.isEmpty)
                return const _EmptyPanel(
                  message: 'You have not applied to volunteer yet.',
                );
              return Column(
                children: rows.map((row) {
                  final app = row is Map
                      ? Map<String, dynamic>.from(row)
                      : <String, dynamic>{};
                  final initiative = app['initiative'] is Map
                      ? Map<String, dynamic>.from(app['initiative'] as Map)
                      : <String, dynamic>{};
                  return Card(
                    color: Colors.white,
                    child: ListTile(
                      leading: const Icon(
                        Icons.volunteer_activism_outlined,
                        color: _green,
                      ),
                      title: Text(
                        (initiative['title'] ?? 'Initiative').toString(),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                      subtitle: Text('Status: ${app['status'] ?? 'pending'}'),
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

class _InitiativeCard extends StatelessWidget {
  const _InitiativeCard({required this.item, required this.onTap});
  final Map<String, dynamic> item;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    final organization = item['organization'] is Map
        ? Map<String, dynamic>.from(item['organization'] as Map)
        : <String, dynamic>{};
    final area = [
      item['district'],
      item['state'],
    ].whereType<String>().where((v) => v.isNotEmpty).join(', ');
    return Card(
      color: Colors.white,
      margin: const EdgeInsets.only(bottom: 10),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: ListTile(
        contentPadding: const EdgeInsets.all(15),
        title: Text(
          (item['title'] ?? 'Community initiative').toString(),
          style: const TextStyle(color: _ink, fontWeight: FontWeight.w800),
        ),
        subtitle: Padding(
          padding: const EdgeInsets.only(top: 7),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                (item['summary'] ?? '').toString(),
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
              ),
              const SizedBox(height: 7),
              Text(
                '${organization['name'] ?? 'Verified organisation'} • $area',
                style: const TextStyle(
                  color: _green,
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ),
        trailing: const Icon(Icons.chevron_right, color: _green),
        onTap: onTap,
      ),
    );
  }
}

class InitiativeDetailScreen extends StatefulWidget {
  const InitiativeDetailScreen({super.key, required this.initiative});
  final Map<String, dynamic> initiative;
  @override
  State<InitiativeDetailScreen> createState() => _InitiativeDetailScreenState();
}

class _InitiativeDetailScreenState extends State<InitiativeDetailScreen> {
  late Future<List<dynamic>> _milestones;
  late Future<List<dynamic>> _contributions;
  bool _applying = false;

  String get _id => (widget.initiative['id'] ?? '').toString();

  @override
  void initState() {
    super.initState();
    _milestones = _list('/initiatives/$_id/milestones?limit=50&offset=0');
    _contributions = _list('/initiatives/$_id/contributions?limit=50&offset=0');
  }

  Future<List<dynamic>> _list(String path) async {
    final result = await api.get(path);
    if (result is! List)
      throw const ApiException('Unexpected initiative details response.');
    return result;
  }

  Future<void> _apply() async {
    final message = TextEditingController();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Apply to volunteer'),
        content: TextField(
          controller: message,
          maxLength: 1000,
          minLines: 3,
          maxLines: 5,
          decoration: const InputDecoration(
            labelText: 'A short message (optional)',
            hintText: 'Tell the organisers how you can help',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Submit application'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _applying = true);
    try {
      await api.post('/initiatives/$_id/volunteer-applications', {
        'message': message.text.trim(),
      });
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Volunteer application submitted.')),
      );
    } catch (error) {
      if (mounted)
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(error.toString())));
    } finally {
      message.dispose();
      if (mounted) setState(() => _applying = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final item = widget.initiative;
    final organization = item['organization'] is Map
        ? Map<String, dynamic>.from(item['organization'] as Map)
        : <String, dynamic>{};
    return Scaffold(
      appBar: AppBar(title: const Text('Initiative details')),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Text(
            (item['title'] ?? 'Initiative').toString(),
            style: const TextStyle(
              color: _ink,
              fontSize: 25,
              fontWeight: FontWeight.w900,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            'By ${organization['name'] ?? 'Verified organisation'}',
            style: const TextStyle(color: _green, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 14),
          Text(
            (item['summary'] ?? '').toString(),
            style: const TextStyle(fontSize: 16, height: 1.5),
          ),
          const SizedBox(height: 12),
          Text(
            (item['description'] ?? '').toString(),
            style: const TextStyle(height: 1.5),
          ),
          const SizedBox(height: 12),
          Text(
            [
              item['district'],
              item['state'],
            ].whereType<String>().where((v) => v.isNotEmpty).join(', '),
            style: const TextStyle(color: Colors.black54),
          ),
          const SizedBox(height: 20),
          FilledButton.icon(
            onPressed: _applying ? null : _apply,
            icon: const Icon(Icons.volunteer_activism),
            label: Text(_applying ? 'Submitting…' : 'Apply to volunteer'),
          ),
          const SizedBox(height: 25),
          const Text(
            'Project milestones',
            style: TextStyle(
              color: _ink,
              fontSize: 18,
              fontWeight: FontWeight.w900,
            ),
          ),
          FutureBuilder<List<dynamic>>(
            future: _milestones,
            builder: (context, s) {
              if (s.connectionState == ConnectionState.waiting)
                return const LinearProgressIndicator();
              if (s.hasError)
                return const Text('Milestones could not be loaded.');
              final rows = s.data ?? [];
              if (rows.isEmpty)
                return const Text('No milestones published yet.');
              return Column(
                children: rows.map((v) {
                  final m = v is Map
                      ? Map<String, dynamic>.from(v)
                      : <String, dynamic>{};
                  return ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.flag_outlined, color: _green),
                    title: Text((m['title'] ?? '').toString()),
                    subtitle: Text((m['description'] ?? '').toString()),
                    trailing: Text((m['status'] ?? 'planned').toString()),
                  );
                }).toList(),
              );
            },
          ),
          const SizedBox(height: 18),
          const Text(
            'Contributors',
            style: TextStyle(
              color: _ink,
              fontSize: 18,
              fontWeight: FontWeight.w900,
            ),
          ),
          FutureBuilder<List<dynamic>>(
            future: _contributions,
            builder: (context, s) {
              if (s.connectionState == ConnectionState.waiting)
                return const LinearProgressIndicator();
              if (s.hasError)
                return const Text('Contributors could not be loaded.');
              final rows = s.data ?? [];
              if (rows.isEmpty)
                return const Text('No contributions listed yet.');
              return Column(
                children: rows.map((v) {
                  final c = v is Map
                      ? Map<String, dynamic>.from(v)
                      : <String, dynamic>{};
                  return ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(
                      Icons.handshake_outlined,
                      color: _green,
                    ),
                    title: Text(
                      (c['contributorName'] ?? 'Contributor').toString(),
                    ),
                    subtitle: Text('${c['role'] ?? ''} • ${c['status'] ?? ''}'),
                  );
                }).toList(),
              );
            },
          ),
        ],
      ),
    );
  }
}

class _EmptyPanel extends StatelessWidget {
  const _EmptyPanel({required this.message});
  final String message;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(18),
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(14),
    ),
    child: Text(message, style: const TextStyle(color: Colors.black54)),
  );
}

class _RetryPanel extends StatelessWidget {
  const _RetryPanel({required this.message, required this.onRetry});
  final String message;
  final VoidCallback onRetry;
  @override
  Widget build(BuildContext context) => Column(
    children: [
      Text(message),
      TextButton.icon(
        onPressed: onRetry,
        icon: const Icon(Icons.refresh),
        label: const Text('Retry'),
      ),
    ],
  );
}
