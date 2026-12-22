import 'package:flutter/material.dart';

import 'api_service.dart';
import 'realtime_refresh.dart';
import 'platform_settings_screen.dart';

const _adminInk = Color(0xFF172B4D);

class AdminOperationsScreen extends StatefulWidget {
  const AdminOperationsScreen({super.key});
  @override
  State<AdminOperationsScreen> createState() => _AdminOperationsScreenState();
}

class _AdminOperationsScreenState extends State<AdminOperationsScreen>
    with
        SingleTickerProviderStateMixin,
        RealtimeRefreshMixin<AdminOperationsScreen> {
  late final TabController _tabs;
  final _search = TextEditingController();
  String _role = '';
  String _userStatus = '';
  String _orgStatus = 'pending';
  late Future<List<Map<String, dynamic>>> _users;
  late Future<List<Map<String, dynamic>>> _organizations;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _tabs = TabController(length: 7, vsync: this);
    _loadUsers();
    _loadOrganizations();
    startRealtimeRefresh();
  }

  @override
  bool shouldRefreshForRealtimeEvent(Map<String, dynamic> event) =>
      event['type'] == 'domain_invalidation' && event['domain'] == 'moderation';

  @override
  void onRealtimeRefresh() {
    setState(() {
      _loadUsers();
      _loadOrganizations();
    });
  }

  void _loadUsers() {
    final q = Uri.encodeQueryComponent(_search.text.trim());
    _users = api
        .get(
          '/admin/users?limit=100&offset=0'
          '${_role.isEmpty ? '' : '&role=$_role'}'
          '${_userStatus.isEmpty ? '' : '&status=$_userStatus'}'
          '${q.isEmpty ? '' : '&q=$q'}',
        )
        .then(_asRows);
  }

  void _loadOrganizations() {
    _organizations = api
        .get(
          '/admin/organizations?verificationStatus=$_orgStatus&limit=100&offset=0',
        )
        .then(_asRows);
  }

  List<Map<String, dynamic>> _asRows(dynamic value) {
    if (value is! List) throw const ApiException('Unexpected admin response.');
    return value
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .toList();
  }

  Future<void> _refreshUsers() async {
    setState(_loadUsers);
    await _users;
  }

  Future<void> _refreshOrganizations() async {
    setState(_loadOrganizations);
    await _organizations;
  }

  Future<void> _changeUser(
    Map<String, dynamic> user,
    String endpoint,
    Map<String, dynamic> body,
  ) async {
    setState(() => _busy = true);
    try {
      final result = await api.post(
        '/admin/users/${user['id']}/$endpoint',
        body,
      );
      if (result is Map) user.addAll(Map<String, dynamic>.from(result));
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('User record updated.')));
      setState(_loadUsers);
    } catch (error) {
      if (mounted)
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(error.toString())));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _editRole(Map<String, dynamic> user) async {
    const roles = ['user', 'support', 'moderator', 'govt', 'admin'];
    var selected = (user['role'] ?? 'user').toString();
    final value = await showDialog<String>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialog) => AlertDialog(
          title: const Text('Change user role'),
          content: DropdownButtonFormField<String>(
            initialValue: selected,
            items: roles
                .map((r) => DropdownMenuItem(value: r, child: Text(r)))
                .toList(),
            onChanged: (v) => setDialog(() => selected = v ?? selected),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, selected),
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );
    if (value != null && value != user['role'])
      await _changeUser(user, 'role', {'role': value});
  }

  Future<void> _editStatus(Map<String, dynamic> user) async {
    const statuses = ['active', 'suspended', 'banned', 'disabled', 'deleted'];
    var selected = (user['status'] ?? 'active').toString();
    final value = await showDialog<String>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialog) => AlertDialog(
          title: const Text('Change account status'),
          content: DropdownButtonFormField<String>(
            initialValue: selected,
            items: statuses
                .map((s) => DropdownMenuItem(value: s, child: Text(s)))
                .toList(),
            onChanged: (v) => setDialog(() => selected = v ?? selected),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, selected),
              child: const Text('Apply'),
            ),
          ],
        ),
      ),
    );
    if (value != null && value != user['status'])
      await _changeUser(user, 'status', {'status': value});
  }

  Future<void> _editJurisdiction(Map<String, dynamic> user) async {
    final state = TextEditingController(
      text: user['govtState']?.toString() ?? '',
    );
    final district = TextEditingController(
      text: user['govtDistrict']?.toString() ?? '',
    );
    final save = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Government jurisdiction'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: state,
              decoration: const InputDecoration(
                labelText: 'State',
                hintText: 'Leave empty to clear',
              ),
            ),
            TextField(
              controller: district,
              decoration: const InputDecoration(
                labelText: 'District (optional)',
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
            child: const Text('Save assignment'),
          ),
        ],
      ),
    );
    if (save == true)
      await _changeUser(user, 'jurisdiction', {
        'govtState': state.text.trim().isEmpty ? null : state.text.trim(),
        'govtDistrict': district.text.trim().isEmpty
            ? null
            : district.text.trim(),
      });
    state.dispose();
    district.dispose();
  }

  Future<void> _verifyOrganization(
    Map<String, dynamic> organization,
    String status,
  ) async {
    final note = TextEditingController();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(
          status == 'verified'
              ? 'Verify organisation?'
              : 'Reject organisation?',
        ),
        content: TextField(
          controller: note,
          minLines: 2,
          maxLines: 4,
          maxLength: 1000,
          decoration: const InputDecoration(
            labelText: 'Decision note (optional)',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Confirm decision'),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      setState(() => _busy = true);
      try {
        await api.post(
          '/admin/organizations/${organization['id']}/verification',
          {
            'status': status,
            'note': note.text.trim().isEmpty ? null : note.text.trim(),
          },
        );
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Organisation decision saved.')),
          );
          setState(_loadOrganizations);
        }
      } catch (error) {
        if (mounted)
          ScaffoldMessenger.of(context)
              .showSnackBar(SnackBar(content: Text(error.toString())));
      } finally {
        if (mounted) setState(() => _busy = false);
      }
    }
    note.dispose();
  }

  @override
  void dispose() {
    _tabs.dispose();
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text(
        'Admin operations',
        style: TextStyle(fontWeight: FontWeight.w900),
      ),
      bottom: TabBar(
        controller: _tabs,
        isScrollable: true,
        tabs: const [
          Tab(text: 'Users'),
          Tab(text: 'Organisations'),
          Tab(text: 'KYC'),
          Tab(text: 'Appeals'),
          Tab(text: 'Audit'),
          Tab(text: 'Delivery'),
          Tab(text: 'Platform'),
        ],
      ),
    ),
    body: TabBarView(
      controller: _tabs,
      children: [
        Column(
          children: [
            Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                children: [
                  TextField(
                    controller: _search,
                    decoration: InputDecoration(
                      labelText: 'Search username, name or phone',
                      prefixIcon: const Icon(Icons.search),
                      suffixIcon: IconButton(
                        onPressed: () {
                          _search.clear();
                          setState(_loadUsers);
                        },
                        icon: const Icon(Icons.clear),
                      ),
                      border: const OutlineInputBorder(),
                    ),
                    textInputAction: TextInputAction.search,
                    onSubmitted: (_) => setState(_loadUsers),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 6,
                    children: [
                      for (final role in [
                        '',
                        'user',
                        'support',
                        'moderator',
                        'govt',
                        'admin',
                      ])
                        ChoiceChip(
                          label: Text(role.isEmpty ? 'All roles' : role),
                          selected: _role == role,
                          onSelected: (_) => setState(() {
                            _role = role;
                            _loadUsers();
                          }),
                        ),
                      for (final status in [
                        '',
                        'active',
                        'suspended',
                        'banned',
                      ])
                        ChoiceChip(
                          label: Text(status.isEmpty ? 'Any status' : status),
                          selected: _userStatus == status,
                          onSelected: (_) => setState(() {
                            _userStatus = status;
                            _loadUsers();
                          }),
                        ),
                    ],
                  ),
                ],
              ),
            ),
            Expanded(
              child: FutureBuilder<List<Map<String, dynamic>>>(
                future: _users,
                builder: (context, snapshot) {
                  if (snapshot.connectionState == ConnectionState.waiting)
                    return const Center(child: CircularProgressIndicator());
                  if (snapshot.hasError)
                    return _AdminQueueState(
                      icon: Icons.cloud_off_outlined,
                      title: 'User directory unavailable',
                      message:
                          'Could not load users: ${snapshot.error}. Check your session and retry.',
                      onRetry: _refreshUsers,
                    );
                  final rows = snapshot.data ?? [];
                  if (rows.isEmpty)
                    return const _AdminQueueState(
                      icon: Icons.manage_accounts_outlined,
                      title: 'No users found',
                      message:
                          'Try changing the role, status or search filters.',
                    );
                  return RefreshIndicator(
                    onRefresh: _refreshUsers,
                    child: ListView.builder(
                      padding: const EdgeInsets.all(10),
                      itemCount: rows.length,
                      itemBuilder: (context, index) {
                        final user = rows[index];
                        final isGovt = user['role'] == 'govt';
                        return Card(
                          child: Padding(
                            padding: const EdgeInsets.all(10),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  user['displayName']?.toString() ??
                                      user['username']?.toString() ??
                                      'User',
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w800,
                                    color: _adminInk,
                                  ),
                                ),
                                Text(
                                  '@${user['username'] ?? 'unknown'} • ${user['role']} • ${user['status']}',
                                ),
                                if (isGovt)
                                  Text(
                                    'Jurisdiction: ${user['govtDistrict'] ?? 'All districts'}, ${user['govtState'] ?? 'Not assigned'}',
                                  ),
                                Wrap(
                                  spacing: 6,
                                  children: [
                                    TextButton(
                                      onPressed: _busy
                                          ? null
                                          : () => _editRole(user),
                                      child: const Text('Role'),
                                    ),
                                    TextButton(
                                      onPressed: _busy
                                          ? null
                                          : () => _editStatus(user),
                                      child: const Text('Account status'),
                                    ),
                                    if (isGovt)
                                      TextButton(
                                        onPressed: _busy
                                            ? null
                                            : () => _editJurisdiction(user),
                                        child: const Text('Jurisdiction'),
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
        Column(
          children: [
            Padding(
              padding: const EdgeInsets.all(12),
              child: Wrap(
                spacing: 8,
                children: [
                  for (final status in [
                    'pending',
                    'verified',
                    'rejected',
                    'all',
                  ])
                    ChoiceChip(
                      label: Text(status),
                      selected: _orgStatus == status,
                      onSelected: (_) => setState(() {
                        _orgStatus = status;
                        _loadOrganizations();
                      }),
                    ),
                ],
              ),
            ),
            Expanded(
              child: FutureBuilder<List<Map<String, dynamic>>>(
                future: _organizations,
                builder: (context, snapshot) {
                  if (snapshot.connectionState == ConnectionState.waiting)
                    return const Center(child: CircularProgressIndicator());
                  if (snapshot.hasError)
                    return _AdminQueueState(
                      icon: Icons.cloud_off_outlined,
                      title: 'Organisation queue unavailable',
                      message:
                          'Could not load organisations: ${snapshot.error}. Check your session and retry.',
                      onRetry: _refreshOrganizations,
                    );
                  final rows = snapshot.data ?? [];
                  if (rows.isEmpty)
                    return const _AdminQueueState(
                      icon: Icons.apartment_outlined,
                      title: 'No organisations here',
                      message: 'There are no organisations for this verification filter.',
                    );
                  return RefreshIndicator(
                    onRefresh: _refreshOrganizations,
                    child: ListView.separated(
                      padding: const EdgeInsets.all(12),
                      itemCount: rows.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 8),
                      itemBuilder: (context, index) {
                        final org = rows[index];
                        final owner = org['owner'] is Map
                            ? Map<String, dynamic>.from(org['owner'] as Map)
                            : <String, dynamic>{};
                        return Card(
                          child: Padding(
                            padding: const EdgeInsets.all(12),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  org['name']?.toString() ?? 'Organisation',
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w800,
                                    color: _adminInk,
                                  ),
                                ),
                                Text(
                                  '${(org['organizationType'] ?? 'community').toString().replaceAll('_', ' ').toUpperCase()} • ${org['district'] ?? ''}, ${org['state'] ?? ''} • ${org['verificationStatus']}',
                                ),
                                Text(
                                  'Owner: ${owner['displayName'] ?? owner['username'] ?? 'Unknown'}',
                                ),
                                if ((org['description'] ?? '')
                                    .toString()
                                    .isNotEmpty)
                                  Text(org['description'].toString()),
                                if ((org['registrationNumber'] ?? '')
                                    .toString()
                                    .isNotEmpty)
                                  Text(
                                    'Registration: ${org['registrationNumber']}',
                                  ),
                                if ((org['website'] ?? '')
                                    .toString()
                                    .isNotEmpty)
                                  Text('Website: ${org['website']}'),
                                if ((org['verificationNote'] ?? '')
                                    .toString()
                                    .isNotEmpty)
                                  Text(
                                    'Decision note: ${org['verificationNote']}',
                                  ),
                                if (org['verificationStatus'] == 'pending')
                                  Wrap(
                                    spacing: 8,
                                    children: [
                                      FilledButton(
                                        onPressed: _busy
                                            ? null
                                            : () => _verifyOrganization(
                                                org,
                                                'verified',
                                              ),
                                        child: const Text('Verify'),
                                      ),
                                      OutlinedButton(
                                        onPressed: _busy
                                            ? null
                                            : () => _verifyOrganization(
                                                org,
                                                'rejected',
                                              ),
                                        child: const Text('Reject'),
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
        _AdminQueuePage(
          path: '/admin/kyc?status=all&limit=50&offset=0',
          title: 'KYC reviews',
          kind: 'kyc_review',
        ),
        _AdminQueuePage(
          path: '/admin/kyc/appeals?status=pending&limit=50&offset=0',
          title: 'KYC appeals',
          kind: 'kyc',
        ),
        _AdminQueuePage(
          path: '/admin/audit-log?limit=100&offset=0',
          title: 'Privileged audit log',
          kind: 'audit',
        ),
        _AdminQueuePage(
          path: '/admin/notification-outbox/dead?limit=100&offset=0',
          title: 'Dead notification jobs',
          kind: 'dead',
        ),
        const PlatformSettingsScreen(),
      ],
    ),
  );
}

class _AdminQueuePage extends StatefulWidget {
  final String path, title, kind;
  const _AdminQueuePage({
    required this.path,
    required this.title,
    required this.kind,
  });
  @override
  State<_AdminQueuePage> createState() => _AdminQueuePageState();
}

class _AdminQueuePageState extends State<_AdminQueuePage>
    with RealtimeRefreshMixin<_AdminQueuePage> {
  late Future<List<Map<String, dynamic>>> future;
  final Set<String> busy = {};
  @override
  void initState() {
    super.initState();
    load();
    startRealtimeRefresh();
  }

  @override
  void onRealtimeRefresh() {
    setState(load);
  }

  void load() {
    future = api.get(widget.path).then((v) {
      final rows = v is List
          ? v
          : (v is Map && v['items'] is List ? v['items'] as List : null);
      if (rows == null) throw const ApiException('Unexpected admin response.');
      return rows
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();
    });
  }

  Future<void> refresh() async {
    setState(load);
    await future;
  }

  Future<void> act(Map<String, dynamic> row, String action) async {
    final id = row['id']?.toString() ?? '';
    if (id.isEmpty) return;
    String? decisionNote;
    if (widget.kind == 'kyc' || widget.kind == 'kyc_review') {
      final decision = await showDialog<String>(
        context: context,
        builder: (context) => _KycDecisionDialog(
          title: action == 'approve'
              ? 'Approve identity check'
              : 'Reject identity check',
          label: widget.kind == 'kyc_review'
              ? 'Review reason (required)'
              : 'Decision note (optional)',
          requiredReason: widget.kind == 'kyc_review',
        ),
      );
      if (decision == null) return;
      decisionNote = decision.trim().isEmpty ? null : decision.trim();
    }
    setState(() => busy.add(id));
    try {
      if (widget.kind == 'kyc_review') {
        await api.post('/admin/kyc/$id/review', {
          'status': action == 'approve' ? 'verified' : 'rejected',
          'note': decisionNote,
        });
      } else if (widget.kind == 'kyc') {
        await api.post('/admin/kyc/appeals/$id/review', {
          'decision': action,
          'note': decisionNote,
        });
      } else if (widget.kind == 'dead') {
        await api.post('/admin/notification-outbox/$id/retry', {});
      }
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              widget.kind == 'dead'
                  ? 'Notification queued for retry.'
                  : widget.kind == 'kyc_review'
                  ? 'KYC review saved.'
                  : 'Appeal reviewed.',
            ),
          ),
        );
        setState(load);
      }
    } catch (e) {
      if (mounted)
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(e.toString())));
    } finally {
      if (mounted) setState(() => busy.remove(id));
    }
  }

  @override
  Widget build(
    BuildContext context,
  ) => FutureBuilder<List<Map<String, dynamic>>>(
    future: future,
    builder: (context, snap) {
      if (snap.connectionState == ConnectionState.waiting)
        return const Center(child: CircularProgressIndicator());
      if (snap.hasError)
        return _AdminQueueState(
          icon: Icons.cloud_off_outlined,
          title: '${widget.title} unavailable',
          message:
              'Could not load this queue: ${snap.error}. Check your session and retry.',
          onRetry: refresh,
        );
      final rows = snap.data ?? [];
      if (rows.isEmpty)
        return RefreshIndicator(
          onRefresh: refresh,
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            children: [
              const SizedBox(height: 120),
              const Icon(
                Icons.inbox_outlined,
                size: 46,
                color: Color(0xFF16845B),
              ),
              const SizedBox(height: 14),
              Center(
                child: Text(
                  'Nothing to review',
                  style: const TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              const SizedBox(height: 7),
              Center(child: Text('No ${widget.title.toLowerCase()} found.')),
            ],
          ),
        );
      return RefreshIndicator(
        onRefresh: refresh,
        child: ListView.builder(
          itemCount: rows.length,
          itemBuilder: (context, i) {
            final row = rows[i];
            final user = row['user'] is Map
                ? Map<String, dynamic>.from(row['user'])
                : <String, dynamic>{};
            final kyc = row['kyc'] is Map
                ? Map<String, dynamic>.from(row['kyc'])
                : <String, dynamic>{};
            final actor = row['moderator'] is Map
                ? Map<String, dynamic>.from(row['moderator'])
                : <String, dynamic>{};
            final title = widget.kind == 'kyc' || widget.kind == 'kyc_review'
                ? (user['displayName'] ?? user['username'] ?? 'KYC appeal')
                      .toString()
                : widget.kind == 'audit'
                ? (row['action'] ?? 'Privileged action').toString()
                : 'Delivery attempts: ${row['attempts'] ?? 0}';
            final detail = widget.kind == 'kyc_review'
                ? 'Status: ${row['status']} • ${row['docType'] ?? 'Document'}\nName on document: ${row['nameOnDoc'] ?? row['fullName'] ?? 'Not available'}\nMasked number: ${row['maskedDocNumber'] ?? 'Unavailable'}${row['rejectionReason'] == null ? '' : '\nDecision note: ${row['rejectionReason']}'}'
                : widget.kind == 'kyc'
                ? 'Status: ${row['status']} • ${kyc['docType'] ?? 'Document'}\nReason: ${row['reason'] ?? 'Not supplied'}\nMasked number: ${kyc['maskedDocNumber'] ?? 'Unavailable'}'
                : widget.kind == 'audit'
                ? 'Actor: ${actor['displayName'] ?? actor['username'] ?? 'Unknown'}\nTarget: ${row['targetType']} / ${row['targetId']}\n${row['reason'] ?? ''}'
                : 'Job: ${row['id']}\n${row['lastError'] ?? 'No error detail'}';
            return Card(
              margin: const EdgeInsets.all(8),
              child: ListTile(
                isThreeLine: true,
                title: Text(
                  title,
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
                subtitle: Text(detail),
                trailing: widget.kind == 'audit'
                    ? null
                    : widget.kind == 'kyc' || widget.kind == 'kyc_review'
                    ? PopupMenuButton<String>(
                        enabled: !busy.contains(row['id']),
                        onSelected: (v) => act(row, v),
                        itemBuilder: (_) => const [
                          PopupMenuItem(
                            value: 'approve',
                            child: Text('Approve'),
                          ),
                          PopupMenuItem(value: 'reject', child: Text('Reject')),
                        ],
                      )
                    : TextButton(
                        onPressed: busy.contains(row['id'])
                            ? null
                            : () => act(row, 'retry'),
                        child: const Text('Retry'),
                      ),
              ),
            );
          },
        ),
      );
    },
  );
}

class _KycDecisionDialog extends StatefulWidget {
  const _KycDecisionDialog({
    required this.title,
    required this.label,
    required this.requiredReason,
  });
  final String title;
  final String label;
  final bool requiredReason;

  @override
  State<_KycDecisionDialog> createState() => _KycDecisionDialogState();
}

class _KycDecisionDialogState extends State<_KycDecisionDialog> {
  final controller = TextEditingController();

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.title),
    content: TextField(
      controller: controller,
      minLines: 2,
      maxLines: 4,
      maxLength: 1000,
      decoration: InputDecoration(labelText: widget.label),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed: () {
          final note = controller.text.trim();
          if (widget.requiredReason && note.length < 5) {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(
                content: Text('Add a review reason of at least 5 characters.'),
              ),
            );
            return;
          }
          Navigator.pop(context, note);
        },
        child: const Text('Confirm'),
      ),
    ],
  );
}

class _AdminQueueState extends StatelessWidget {
  const _AdminQueueState({
    required this.icon,
    required this.title,
    required this.message,
    this.onRetry,
  });

  final IconData icon;
  final String title;
  final String message;
  final Future<void> Function()? onRetry;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(28),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 46, color: const Color(0xFF16845B)),
          const SizedBox(height: 14),
          Text(
            title,
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 7),
          Text(message, textAlign: TextAlign.center),
          if (onRetry != null) ...[
            const SizedBox(height: 14),
            FilledButton.tonalIcon(
              onPressed: onRetry,
              icon: const Icon(Icons.refresh),
              label: const Text('Try again'),
            ),
          ],
        ],
      ),
    ),
  );
}
