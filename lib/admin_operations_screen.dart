import 'package:flutter/material.dart';

import 'api_service.dart';

const _adminInk = Color(0xFF172B4D);

class AdminOperationsScreen extends StatefulWidget {
  const AdminOperationsScreen({super.key});
  @override
  State<AdminOperationsScreen> createState() => _AdminOperationsScreenState();
}

class _AdminOperationsScreenState extends State<AdminOperationsScreen>
    with SingleTickerProviderStateMixin {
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
    _tabs = TabController(length: 2, vsync: this);
    _loadUsers();
    _loadOrganizations();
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
        tabs: const [
          Tab(text: 'Users'),
          Tab(text: 'Organisations'),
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
                    return Center(
                      child: TextButton(
                        onPressed: _refreshUsers,
                        child: const Text('Could not load users. Retry'),
                      ),
                    );
                  final rows = snapshot.data ?? [];
                  if (rows.isEmpty)
                    return const Center(
                      child: Text('No users match these filters.'),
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
                    return Center(
                      child: TextButton(
                        onPressed: _refreshOrganizations,
                        child: const Text(
                          'Could not load organisations. Retry',
                        ),
                      ),
                    );
                  final rows = snapshot.data ?? [];
                  if (rows.isEmpty)
                    return const Center(
                      child: Text('No organisations in this queue.'),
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
                                  '${org['district'] ?? ''}, ${org['state'] ?? ''} • ${org['verificationStatus']}',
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
      ],
    ),
  );
}
