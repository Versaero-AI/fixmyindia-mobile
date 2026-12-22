import 'package:flutter/material.dart';

import 'api_service.dart';
import 'initiative_management_screen.dart';
import 'incoming_contribution_claims_screen.dart';

const _orgGreen = Color(0xFF16845B);
const _orgInk = Color(0xFF172B4D);

class OrganizationManagementScreen extends StatefulWidget {
  const OrganizationManagementScreen({super.key});

  @override
  State<OrganizationManagementScreen> createState() =>
      _OrganizationManagementScreenState();
}

class _OrganizationManagementScreenState
    extends State<OrganizationManagementScreen> {
  late Future<List<dynamic>> _organizations;

  @override
  void initState() {
    super.initState();
    _organizations = _load();
  }

  Future<List<dynamic>> _load() async {
    final result = await api.get('/initiatives/organizations/me');
    if (result is! List) {
      throw const ApiException('Unexpected organisation response.');
    }
    return result;
  }

  Future<void> _refresh() async {
    final next = _load();
    setState(() => _organizations = next);
    await next;
  }

  Future<void> _createOrganization() async {
    final messenger = ScaffoldMessenger.of(context);
    final formKey = GlobalKey<FormState>();
    final name = TextEditingController();
    var organizationType = 'community';
    final description = TextEditingController();
    final state = TextEditingController();
    final district = TextEditingController();
    final email = TextEditingController();
    final phone = TextEditingController();
    final website = TextEditingController();
    final registration = TextEditingController();
    final focusAreas = TextEditingController();
    var sending = false;

    try {
      await showDialog<void>(
        context: context,
        builder: (dialogContext) => StatefulBuilder(
          builder: (context, setDialogState) => AlertDialog(
            title: const Text('Register an organisation'),
            content: SizedBox(
              width: 480,
              child: SingleChildScrollView(
                child: Form(
                  key: formKey,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      _field(name, 'Organisation name', min: 2, max: 160),
                      DropdownButtonFormField<String>(
                        value: organizationType,
                        decoration: const InputDecoration(
                          labelText: 'Organisation type',
                          border: OutlineInputBorder(),
                        ),
                        items: const [
                          DropdownMenuItem(
                            value: 'ngo',
                            child: Text('NGO / Non-profit'),
                          ),
                          DropdownMenuItem(
                            value: 'company',
                            child: Text('Company / Business'),
                          ),
                          DropdownMenuItem(
                            value: 'government',
                            child: Text('Government department'),
                          ),
                          DropdownMenuItem(
                            value: 'school',
                            child: Text('School / Educational institution'),
                          ),
                          DropdownMenuItem(
                            value: 'community',
                            child: Text('Community group'),
                          ),
                          DropdownMenuItem(
                            value: 'other',
                            child: Text('Other'),
                          ),
                        ],
                        onChanged: sending
                            ? null
                            : (value) {
                                if (value != null)
                                  setDialogState(
                                    () => organizationType = value,
                                  );
                              },
                      ),
                      const SizedBox(height: 10),
                      _field(
                        description,
                        'About the organisation',
                        min: 20,
                        max: 4000,
                        lines: 4,
                      ),
                      _field(state, 'State', min: 2, max: 100),
                      _field(district, 'District', max: 100, required: false),
                      _field(
                        email,
                        'Contact email',
                        max: 254,
                        required: false,
                        type: TextInputType.emailAddress,
                      ),
                      _field(
                        phone,
                        'Contact phone',
                        max: 20,
                        required: false,
                        type: TextInputType.phone,
                      ),
                      _field(
                        website,
                        'Website URL',
                        max: 500,
                        required: false,
                        type: TextInputType.url,
                      ),
                      _field(
                        registration,
                        'Registration number',
                        max: 100,
                        required: false,
                      ),
                      _field(
                        focusAreas,
                        'Focus areas (comma separated)',
                        max: 800,
                        required: false,
                      ),
                      const SizedBox(height: 8),
                      const Text(
                        'Basic registration is free. Your organisation will be reviewed before it can publish initiatives. Supporting documents may be requested during review.',
                        style: TextStyle(color: Colors.black54, fontSize: 12),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: sending ? null : () => Navigator.pop(dialogContext),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: sending
                    ? null
                    : () async {
                        if (!formKey.currentState!.validate()) return;
                        final areas = focusAreas.text
                            .split(',')
                            .map((value) => value.trim())
                            .where((value) => value.isNotEmpty)
                            .toSet()
                            .toList();
                        if (areas.length > 12 ||
                            areas.any((v) => v.length > 60)) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                              content: Text(
                                'Use at most 12 focus areas, each up to 60 characters.',
                              ),
                            ),
                          );
                          return;
                        }
                        setDialogState(() => sending = true);
                        try {
                          await api.post('/initiatives/organizations', {
                            'name': name.text.trim(),
                            'organizationType': organizationType,
                            'description': description.text.trim(),
                            'state': state.text.trim(),
                            'district': district.text.trim(),
                            'contactEmail': email.text.trim(),
                            'contactPhone': phone.text.trim(),
                            'website': website.text.trim(),
                            'registrationNumber': registration.text.trim(),
                            'focusAreas': areas,
                          });
                          if (!mounted || !dialogContext.mounted) return;
                          Navigator.pop(dialogContext);
                          await _refresh();
                          if (!mounted) return;
                          messenger.showSnackBar(
                            const SnackBar(
                              content: Text(
                                'Organisation submitted for verification.',
                              ),
                            ),
                          );
                        } on ApiException catch (error) {
                          setDialogState(() => sending = false);
                          messenger.showSnackBar(
                            SnackBar(content: Text(error.message)),
                          );
                        } catch (_) {
                          setDialogState(() => sending = false);
                          messenger.showSnackBar(
                            const SnackBar(
                              content: Text(
                                'Could not submit organisation. Please try again.',
                              ),
                            ),
                          );
                        }
                      },
                child: sending
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Text('Submit for review'),
              ),
            ],
          ),
        ),
      );
    } finally {
      name.dispose();
      description.dispose();
      state.dispose();
      district.dispose();
      email.dispose();
      phone.dispose();
      website.dispose();
      registration.dispose();
      focusAreas.dispose();
    }
  }

  Widget _field(
    TextEditingController controller,
    String label, {
    int min = 0,
    required int max,
    bool required = true,
    int lines = 1,
    TextInputType type = TextInputType.text,
  }) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: TextFormField(
      controller: controller,
      keyboardType: type,
      maxLines: lines,
      maxLength: max,
      decoration: InputDecoration(
        labelText: label,
        border: const OutlineInputBorder(),
        counterText: '',
      ),
      validator: (value) {
        final text = (value ?? '').trim();
        if (required && text.length < min) {
          return min > 0
              ? 'Enter at least $min characters.'
              : 'This field is required.';
        }
        if (text.length > max) return 'Maximum $max characters.';
        if (label == 'Contact email' &&
            text.isNotEmpty &&
            !RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(text)) {
          return 'Enter a valid email address.';
        }
        if (label == 'Website URL' && text.isNotEmpty) {
          final uri = Uri.tryParse(text);
          if (uri == null ||
              !['http', 'https'].contains(uri.scheme) ||
              uri.host.isEmpty) {
            return 'Enter a valid HTTP or HTTPS URL.';
          }
        }
        return null;
      },
    ),
  );

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('My organisations')),
    body: RefreshIndicator(
      onRefresh: _refresh,
      child: FutureBuilder<List<dynamic>>(
        future: _organizations,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(
              child: CircularProgressIndicator(color: _orgGreen),
            );
          }
          if (snapshot.hasError) {
            return ListView(
              padding: const EdgeInsets.all(24),
              children: [
                const Icon(
                  Icons.cloud_off_outlined,
                  size: 42,
                  color: Colors.black38,
                ),
                const SizedBox(height: 12),
                const Text(
                  'Could not load your organisations.',
                  textAlign: TextAlign.center,
                ),
                TextButton(onPressed: _refresh, child: const Text('Try again')),
              ],
            );
          }
          final rows = snapshot.data ?? const [];
          return ListView(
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
                      'Build with your organisation',
                      style: TextStyle(
                        color: _orgInk,
                        fontSize: 20,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                    SizedBox(height: 6),
                    Text(
                      'Register an NGO, business, government department, school or community group. Basic registration is free. Verified organisations can publish initiatives.',
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              OutlinedButton.icon(
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => const IncomingContributionClaimsScreen(),
                  ),
                ),
                icon: const Icon(Icons.fact_check_outlined),
                label: const Text('Review incoming contribution claims'),
              ),
              const SizedBox(height: 12),
              if (rows.isEmpty)
                const Card(
                  child: Padding(
                    padding: EdgeInsets.all(20),
                    child: Text('You have not registered an organisation yet.'),
                  ),
                ),
              ...rows.whereType<Map>().map((raw) {
                final item = Map<String, dynamic>.from(raw);
                final status = (item['verificationStatus'] ?? 'pending')
                    .toString();
                final members = item['members'];
                final role =
                    members is List &&
                        members.isNotEmpty &&
                        members.first is Map
                    ? (members.first['role'] ?? '').toString()
                    : '';
                final name = (item['name'] ?? 'Organisation').toString();
                final statusColor = status == 'verified'
                    ? _orgGreen
                    : status == 'rejected'
                    ? Colors.red.shade700
                    : Colors.orange.shade800;
                return Card(
                  margin: const EdgeInsets.only(bottom: 12),
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          name,
                          style: const TextStyle(
                            color: _orgInk,
                            fontWeight: FontWeight.w800,
                            fontSize: 17,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            Chip(
                              label: Text(
                                status.replaceAll('_', ' ').toUpperCase(),
                              ),
                              labelStyle: TextStyle(
                                color: statusColor,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            if (role.isNotEmpty)
                              Chip(label: Text(role.toUpperCase())),
                          ],
                        ),
                        Text(
                          (item['organizationType'] ?? 'community')
                              .toString()
                              .replaceAll('_', ' ')
                              .toUpperCase(),
                          style: const TextStyle(
                            color: Colors.black54,
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        if ((item['state'] ?? '').toString().isNotEmpty)
                          Text(
                            '${item['district'] ?? ''}${item['district'] == null ? '' : ', '}${item['state']}',
                          ),
                        if (item['_count'] is Map &&
                            item['_count']['initiatives'] is num)
                          Text('Initiatives: ${item['_count']['initiatives']}'),
                        if (status == 'pending')
                          const Text(
                            'Your organisation is awaiting verification.',
                            style: TextStyle(color: Colors.black54),
                          ),
                        if (status == 'rejected')
                          Text(
                            (item['verificationNote'] ??
                                    'This submission was not approved. You can contact support or submit a corrected application.')
                                .toString(),
                            style: TextStyle(color: Colors.red),
                          ),
                        if (status == 'verified')
                          Padding(
                            padding: const EdgeInsets.only(top: 10),
                            child: SizedBox(
                              width: double.infinity,
                              child: OutlinedButton.icon(
                                onPressed: () => Navigator.of(context).push(
                                  MaterialPageRoute(
                                    builder: (_) => InitiativeManagementScreen(
                                      organizationId: item['id'].toString(),
                                      organizationName: name,
                                      state: (item['state'] ?? '').toString(),
                                      district: item['district']?.toString(),
                                    ),
                                  ),
                                ),
                                icon: const Icon(
                                  Icons.dashboard_customize_outlined,
                                ),
                                label: const Text('Manage initiatives'),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                );
              }),
              const SizedBox(height: 12),
              FilledButton.icon(
                onPressed:
                    rows.any(
                      (row) =>
                          row is Map &&
                          (row['verificationStatus'] == 'pending' ||
                              row['verificationStatus'] == 'verified'),
                    )
                    ? null
                    : _createOrganization,
                icon: const Icon(Icons.add_business_outlined),
                label: const Text('Register an organisation'),
              ),
              if (rows.isNotEmpty)
                const Padding(
                  padding: EdgeInsets.only(top: 8),
                  child: Text(
                    'One organisation submission per account is allowed while it is pending or verified.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: Colors.black54, fontSize: 12),
                  ),
                ),
            ],
          );
        },
      ),
    ),
  );
}
