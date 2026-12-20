import 'dart:io';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import 'api_service.dart';

const _detailGreen = Color(0xFF16845B);
const _detailInk = Color(0xFF172B4D);

class InitiativeDetailManagementScreen extends StatefulWidget {
  const InitiativeDetailManagementScreen({
    super.key,
    required this.initiativeId,
  });
  final String initiativeId;

  @override
  State<InitiativeDetailManagementScreen> createState() =>
      _InitiativeDetailManagementScreenState();
}

class _InitiativeDetailManagementScreenState
    extends State<InitiativeDetailManagementScreen> {
  late Future<Map<String, dynamic>> _details;
  final Set<String> _busy = {};
  final _picker = ImagePicker();

  @override
  void initState() {
    super.initState();
    _load();
  }

  void _load() {
    _details = api.get('/initiatives/${widget.initiativeId}/management').then((
      value,
    ) {
      if (value is! Map) {
        throw const ApiException('Unexpected initiative management response.');
      }
      return Map<String, dynamic>.from(value);
    });
  }

  Future<void> _refresh() async {
    setState(_load);
    await _details;
  }

  Future<void> _createMilestone() async {
    final formKey = GlobalKey<FormState>();
    final title = TextEditingController();
    final description = TextEditingController();
    final target = TextEditingController();
    final messenger = ScaffoldMessenger.of(context);
    try {
      final accepted = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('Add milestone'),
          content: SizedBox(
            width: 440,
            child: Form(
              key: formKey,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextFormField(
                    controller: title,
                    maxLength: 160,
                    decoration: const InputDecoration(
                      labelText: 'Milestone title',
                    ),
                    validator: (v) => (v ?? '').trim().length < 3
                        ? 'Enter at least 3 characters.'
                        : null,
                  ),
                  TextFormField(
                    controller: description,
                    maxLength: 2000,
                    minLines: 2,
                    maxLines: 4,
                    decoration: const InputDecoration(
                      labelText: 'Description (optional)',
                    ),
                  ),
                  TextFormField(
                    controller: target,
                    maxLength: 10,
                    decoration: const InputDecoration(
                      labelText: 'Target date (YYYY-MM-DD, optional)',
                    ),
                    validator: (v) =>
                        (v ?? '').trim().isNotEmpty &&
                            !RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(v!.trim())
                        ? 'Use YYYY-MM-DD.'
                        : null,
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () {
                if (formKey.currentState!.validate())
                  Navigator.pop(dialogContext, true);
              },
              child: const Text('Add milestone'),
            ),
          ],
        ),
      );
      if (accepted != true || !mounted) return;
      final date = target.text.trim();
      await api.post('/initiatives/${widget.initiativeId}/milestones', {
        'title': title.text.trim(),
        'description': description.text.trim(),
        if (date.isNotEmpty) 'targetDate': date,
      });
      await _refresh();
      if (mounted)
        messenger.showSnackBar(
          const SnackBar(content: Text('Milestone added.')),
        );
    } catch (error) {
      if (mounted)
        messenger.showSnackBar(SnackBar(content: Text(error.toString())));
    } finally {
      title.dispose();
      description.dispose();
      target.dispose();
    }
  }

  Future<void> _changeMilestoneStatus(
    Map<String, dynamic> milestone,
    String status,
  ) async {
    final id = milestone['id'].toString();
    if (_busy.contains(id)) return;
    setState(() => _busy.add(id));
    try {
      await api.patch('/initiatives/${widget.initiativeId}/milestones/$id', {
        'status': status,
      });
      if (!mounted) return;
      setState(_load);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Milestone marked ${status.replaceAll('_', ' ')}.'),
        ),
      );
    } catch (error) {
      if (mounted)
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(error.toString())));
    } finally {
      if (mounted) setState(() => _busy.remove(id));
    }
  }

  Future<void> _attachEvidence(Map<String, dynamic> milestone) async {
    final id = milestone['id'].toString();
    try {
      final picked = await _picker.pickImage(
        source: ImageSource.gallery,
        imageQuality: 88,
      );
      if (picked == null || !mounted) return;
      setState(() => _busy.add(id));
      final uploadId = await api.uploadPrivateEvidence(File(picked.path));
      await api.post(
        '/initiatives/${widget.initiativeId}/milestones/$id/evidence',
        {'uploadId': uploadId},
      );
      if (!mounted) return;
      setState(_load);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Private milestone evidence attached.')),
      );
    } catch (error) {
      if (mounted)
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(error.toString())));
    } finally {
      if (mounted) setState(() => _busy.remove(id));
    }
  }

  Future<void> _requestVerification(Map<String, dynamic> milestone) async {
    final note = TextEditingController();
    try {
      final accepted = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('Request independent verification'),
          content: TextField(
            controller: note,
            minLines: 2,
            maxLines: 4,
            maxLength: 1000,
            decoration: const InputDecoration(
              labelText: 'What should reviewers know? (optional)',
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: const Text('Submit for review'),
            ),
          ],
        ),
      );
      if (accepted != true || !mounted) return;
      final id = milestone['id'].toString();
      setState(() => _busy.add(id));
      await api.post(
        '/initiatives/${widget.initiativeId}/milestones/$id/verification',
        {'note': note.text.trim()},
      );
      if (!mounted) return;
      setState(_load);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Outcome submitted for independent review.'),
        ),
      );
    } catch (error) {
      if (mounted)
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(error.toString())));
    } finally {
      note.dispose();
      if (mounted) setState(() => _busy.remove(milestone['id'].toString()));
    }
  }

  Future<Map<String, dynamic>?> _pickPartnerOrganization() async {
    final search = TextEditingController();
    var results = <Map<String, dynamic>>[];
    var loading = true;
    var started = false;
    String? error;

    Future<void> runSearch(StateSetter setDialogState) async {
      setDialogState(() {
        loading = true;
        error = null;
      });
      try {
        final query = Uri.encodeQueryComponent(search.text.trim());
        final result = await api.get(
          '/initiatives/organizations/directory?limit=30&search=$query',
        );
        if (result is! List) {
          throw const ApiException(
            'Unexpected organisation directory response.',
          );
        }
        results = result
            .whereType<Map>()
            .map((row) => Map<String, dynamic>.from(row))
            .toList();
      } catch (exception) {
        error = exception.toString();
      } finally {
        setDialogState(() => loading = false);
      }
    }

    try {
      return await showDialog<Map<String, dynamic>>(
        context: context,
        builder: (dialogContext) => StatefulBuilder(
          builder: (context, setDialogState) {
            if (!started) {
              started = true;
              Future.microtask(() => runSearch(setDialogState));
            }
            return AlertDialog(
              title: const Text('Choose a verified partner'),
              content: SizedBox(
                width: 480,
                height: 420,
                child: Column(
                  children: [
                    TextField(
                      controller: search,
                      autofocus: true,
                      decoration: InputDecoration(
                        labelText: 'Search organisation name',
                        prefixIcon: const Icon(Icons.search),
                        suffixIcon: IconButton(
                          onPressed: () => runSearch(setDialogState),
                          icon: const Icon(Icons.arrow_forward),
                        ),
                        border: const OutlineInputBorder(),
                      ),
                      onSubmitted: (_) => runSearch(setDialogState),
                    ),
                    const SizedBox(height: 12),
                    Expanded(
                      child: loading
                          ? const Center(child: CircularProgressIndicator())
                          : error != null
                          ? Center(child: Text(error!))
                          : results.isEmpty
                          ? const Center(
                              child: Text('No verified organisations found.'),
                            )
                          : ListView.separated(
                              itemCount: results.length,
                              separatorBuilder: (_, _) =>
                                  const Divider(height: 1),
                              itemBuilder: (context, index) {
                                final row = results[index];
                                final place = [row['district'], row['state']]
                                    .where(
                                      (value) =>
                                          value != null &&
                                          value.toString().isNotEmpty,
                                    )
                                    .join(', ');
                                return ListTile(
                                  leading: const CircleAvatar(
                                    child: Icon(Icons.verified_outlined),
                                  ),
                                  title: Text(
                                    row['name']?.toString() ?? 'Organisation',
                                  ),
                                  subtitle: Text(
                                    place.isEmpty
                                        ? 'Verified organisation'
                                        : place,
                                  ),
                                  trailing: const Icon(Icons.chevron_right),
                                  onTap: () =>
                                      Navigator.pop(dialogContext, row),
                                );
                              },
                            ),
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(dialogContext),
                  child: const Text('Cancel'),
                ),
              ],
            );
          },
        ),
      );
    } finally {
      search.dispose();
    }
  }

  Future<void> _createContribution() async {
    final formKey = GlobalKey<FormState>();
    final name = TextEditingController();
    final description = TextEditingController();
    final partnerId = TextEditingController();
    var selectedPartnerName = '';
    var type = 'organization';
    var role = 'supported_by';
    try {
      final accepted = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => StatefulBuilder(
          builder: (context, setDialogState) => AlertDialog(
            title: const Text('Record a contribution'),
            content: SizedBox(
              width: 440,
              child: SingleChildScrollView(
                child: Form(
                  key: formKey,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      TextFormField(
                        controller: name,
                        maxLength: 160,
                        decoration: const InputDecoration(
                          labelText: 'Contributor name',
                        ),
                        validator: (v) => (v ?? '').trim().length < 2
                            ? 'Enter a contributor name.'
                            : null,
                      ),
                      DropdownButtonFormField<String>(
                        initialValue: type,
                        decoration: const InputDecoration(
                          labelText: 'Contributor type',
                        ),
                        items: const [
                          DropdownMenuItem(
                            value: 'organization',
                            child: Text('Organisation'),
                          ),
                          DropdownMenuItem(
                            value: 'business',
                            child: Text('Business'),
                          ),
                          DropdownMenuItem(
                            value: 'government',
                            child: Text('Government'),
                          ),
                        ],
                        onChanged: (v) =>
                            setDialogState(() => type = v ?? type),
                      ),
                      DropdownButtonFormField<String>(
                        initialValue: role,
                        decoration: const InputDecoration(
                          labelText: 'Contribution role',
                        ),
                        items: const [
                          DropdownMenuItem(
                            value: 'initiated_by',
                            child: Text('Initiated by'),
                          ),
                          DropdownMenuItem(
                            value: 'funded_by',
                            child: Text('Funded by'),
                          ),
                          DropdownMenuItem(
                            value: 'facilitated_by',
                            child: Text('Facilitated by'),
                          ),
                          DropdownMenuItem(
                            value: 'executed_by',
                            child: Text('Executed by'),
                          ),
                          DropdownMenuItem(
                            value: 'supported_by',
                            child: Text('Supported by'),
                          ),
                        ],
                        onChanged: (v) =>
                            setDialogState(() => role = v ?? role),
                      ),
                      if (type == 'organization') ...[
                        Align(
                          alignment: Alignment.centerLeft,
                          child: OutlinedButton.icon(
                            onPressed: () async {
                              final selected = await _pickPartnerOrganization();
                              if (selected == null || !context.mounted) return;
                              setDialogState(() {
                                partnerId.text = selected['id'].toString();
                                name.text = selected['name'].toString();
                                selectedPartnerName = selected['name']
                                    .toString();
                              });
                            },
                            icon: const Icon(Icons.search),
                            label: const Text('Find verified organisation'),
                          ),
                        ),
                        if (selectedPartnerName.isNotEmpty)
                          Align(
                            alignment: Alignment.centerLeft,
                            child: Text(
                              'Selected: $selectedPartnerName',
                              style: const TextStyle(
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        TextFormField(
                          controller: partnerId,
                          maxLength: 64,
                          decoration: const InputDecoration(
                            labelText: 'Partner organisation ID',
                            helperText: 'Choose a verified organisation above or paste its ID.',
                          ),
                          validator: (v) =>
                              type == 'organization' && (v ?? '').trim().isEmpty
                              ? 'Partner organisation is required.'
                              : null,
                        ),
                      ],
                      TextFormField(
                        controller: description,
                        maxLength: 1200,
                        minLines: 2,
                        maxLines: 4,
                        decoration: const InputDecoration(
                          labelText: 'Contribution details (optional)',
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext, false),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: () {
                  if (formKey.currentState!.validate())
                    Navigator.pop(dialogContext, true);
                },
                child: const Text('Record claim'),
              ),
            ],
          ),
        ),
      );
      if (accepted != true || !mounted) return;
      await api.post('/initiatives/${widget.initiativeId}/contributions', {
        'contributorName': name.text.trim(),
        'contributorType': type,
        'role': role,
        'description': description.text.trim(),
        if (type == 'organization')
          'contributorOrganizationId': partnerId.text.trim(),
      });
      if (!mounted) return;
      setState(_load);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Contribution claim recorded.')),
      );
    } catch (error) {
      if (mounted)
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(error.toString())));
    } finally {
      name.dispose();
      description.dispose();
      partnerId.dispose();
    }
  }

  Future<void> _viewContributionEvidence(Map<String, dynamic> claim) async {
    final id = claim['id'].toString();
    try {
      final result = await api.get(
        '/initiatives/${widget.initiativeId}/contributions/$id/evidence',
      );
      if (result is! List) {
        throw const ApiException('Unexpected contribution evidence response.');
      }
      if (!mounted) return;
      final evidence = result
          .whereType<Map>()
          .map((row) => Map<String, dynamic>.from(row))
          .toList();
      if (evidence.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('No evidence has been attached yet.')),
        );
        return;
      }
      await showDialog<void>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('Private contribution evidence'),
          content: SizedBox(
            width: 460,
            child: ListView.separated(
              shrinkWrap: true,
              itemCount: evidence.length,
              separatorBuilder: (_, _) => const Divider(height: 1),
              itemBuilder: (context, index) {
                final row = evidence[index];
                final upload = row['upload'] is Map
                    ? Map<String, dynamic>.from(row['upload'] as Map)
                    : <String, dynamic>{};
                final mime = (upload['mimeType'] ?? 'File').toString();
                return ListTile(
                  leading: Icon(
                    mime.startsWith('image/')
                        ? Icons.image_outlined
                        : Icons.attach_file,
                  ),
                  title: Text(mime),
                  subtitle: Text('${upload['sizeBytes'] ?? 'Unknown'} bytes'),
                  trailing: const Icon(Icons.visibility_outlined),
                  onTap: () => _previewContributionEvidence(row),
                );
              },
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Close'),
            ),
          ],
        ),
      );
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(error.toString())));
      }
    }
  }

  Future<void> _previewContributionEvidence(
    Map<String, dynamic> evidence,
  ) async {
    final upload = evidence['upload'] is Map
        ? Map<String, dynamic>.from(evidence['upload'] as Map)
        : <String, dynamic>{};
    final path = (upload['path'] ?? '').toString();
    final mime = (upload['mimeType'] ?? '').toString();
    if (path.isEmpty) return;
    try {
      final bytes = await api.getBytes(path);
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (dialogContext) => Dialog(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                ListTile(
                  leading: const Icon(Icons.lock_outline),
                  title: const Text('Private evidence file'),
                  subtitle: Text(
                    '$mime • ${upload['sizeBytes'] ?? 'Unknown'} bytes',
                  ),
                ),
                Flexible(
                  child: mime.startsWith('image/')
                      ? InteractiveViewer(
                          child: Image.memory(bytes, fit: BoxFit.contain),
                        )
                      : const Padding(
                          padding: EdgeInsets.all(24),
                          child: Text(
                            'Secure retrieval succeeded. Preview is available for image evidence.',
                          ),
                        ),
                ),
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton(
                    onPressed: () => Navigator.pop(dialogContext),
                    child: const Text('Close'),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(error.toString())));
      }
    }
  }

  Future<void> _attachContributionEvidence(Map<String, dynamic> claim) async {
    final id = claim['id'].toString();
    if (_busy.contains(id)) return;
    try {
      final picked = await _picker.pickImage(
        source: ImageSource.gallery,
        imageQuality: 88,
      );
      if (picked == null || !mounted) return;
      setState(() => _busy.add(id));
      final uploadId = await api.uploadPrivateEvidence(File(picked.path));
      await api.post(
        '/initiatives/${widget.initiativeId}/contributions/$id/evidence',
        {'uploadId': uploadId},
      );
      if (!mounted) return;
      setState(_load);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Private contribution evidence attached.'),
        ),
      );
    } catch (error) {
      if (mounted)
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(error.toString())));
    } finally {
      if (mounted) setState(() => _busy.remove(id));
    }
  }

  Future<void> _reviewVolunteer(
    Map<String, dynamic> application,
    String status,
  ) async {
    final id = application['id'].toString();
    final note = TextEditingController();
    try {
      final accepted = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: Text(
            '${status[0].toUpperCase()}${status.substring(1)} volunteer',
          ),
          content: TextField(
            controller: note,
            minLines: 2,
            maxLines: 4,
            maxLength: 1000,
            decoration: const InputDecoration(
              labelText: 'Review note (optional)',
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: const Text('Confirm'),
            ),
          ],
        ),
      );
      if (accepted != true || !mounted) return;
      setState(() => _busy.add(id));
      await api.patch(
        '/initiatives/${widget.initiativeId}/volunteer-applications/$id',
        {'status': status, 'note': note.text.trim()},
      );
      if (!mounted) return;
      setState(_load);
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Volunteer application $status.')));
    } catch (error) {
      if (mounted)
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(error.toString())));
    } finally {
      note.dispose();
      if (mounted) setState(() => _busy.remove(id));
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Project operations')),
    floatingActionButton: FloatingActionButton.extended(
      onPressed: _createMilestone,
      backgroundColor: _detailGreen,
      foregroundColor: Colors.white,
      icon: const Icon(Icons.add_task),
      label: const Text('Add milestone'),
    ),
    body: RefreshIndicator(
      onRefresh: _refresh,
      child: FutureBuilder<Map<String, dynamic>>(
        future: _details,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting)
            return const Center(child: CircularProgressIndicator());
          if (snapshot.hasError)
            return ListView(
              padding: const EdgeInsets.all(24),
              children: [
                const Text(
                  'Could not load project operations.',
                  textAlign: TextAlign.center,
                ),
                TextButton(onPressed: _refresh, child: const Text('Retry')),
              ],
            );
          final data = snapshot.data ?? {};
          final initiative = data['initiative'] is Map
              ? Map<String, dynamic>.from(data['initiative'] as Map)
              : <String, dynamic>{};
          final milestones = data['milestones'] is List
              ? (data['milestones'] as List)
                    .whereType<Map>()
                    .map((v) => Map<String, dynamic>.from(v))
                    .toList()
              : <Map<String, dynamic>>[];
          final volunteers = data['volunteerApplications'] is List
              ? (data['volunteerApplications'] as List)
                    .whereType<Map>()
                    .map((v) => Map<String, dynamic>.from(v))
                    .toList()
              : <Map<String, dynamic>>[];
          final contributions = data['contributions'] is List
              ? (data['contributions'] as List)
                    .whereType<Map>()
                    .map((v) => Map<String, dynamic>.from(v))
                    .toList()
              : <Map<String, dynamic>>[];
          return ListView(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 100),
            children: [
              Text(
                (initiative['title'] ?? 'Initiative').toString(),
                style: const TextStyle(
                  color: _detailInk,
                  fontSize: 20,
                  fontWeight: FontWeight.w900,
                ),
              ),
              const SizedBox(height: 6),
              Text((initiative['description'] ?? '').toString()),
              const SizedBox(height: 18),
              const Text(
                'Milestones and evidence',
                style: TextStyle(
                  color: _detailInk,
                  fontWeight: FontWeight.w900,
                  fontSize: 17,
                ),
              ),
              const SizedBox(height: 8),
              if (milestones.isEmpty)
                const Card(
                  child: Padding(
                    padding: EdgeInsets.all(16),
                    child: Text(
                      'No milestones yet. Add the first delivery milestone.',
                    ),
                  ),
                ),
              ...milestones.map((milestone) {
                final status = (milestone['status'] ?? 'planned').toString();
                final verification = milestone['verification'] is Map
                    ? Map<String, dynamic>.from(
                        milestone['verification'] as Map,
                      )
                    : <String, dynamic>{};
                final evidenceCount =
                    (milestone['evidenceCount'] as num?)?.toInt() ?? 0;
                final id = milestone['id'].toString();
                final next = status == 'planned'
                    ? ['in_progress', 'completed']
                    : status == 'in_progress'
                    ? ['completed']
                    : <String>[];
                final reviewStatus = (verification['status'] ?? '').toString();
                return Card(
                  margin: const EdgeInsets.only(bottom: 8),
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          (milestone['title'] ?? 'Milestone').toString(),
                          style: const TextStyle(
                            fontWeight: FontWeight.w800,
                            color: _detailInk,
                          ),
                        ),
                        if ((milestone['description'] ?? '')
                            .toString()
                            .isNotEmpty)
                          Text(milestone['description'].toString()),
                        const SizedBox(height: 7),
                        Wrap(
                          spacing: 7,
                          runSpacing: 6,
                          children: [
                            Chip(
                              label: Text(
                                status.replaceAll('_', ' ').toUpperCase(),
                              ),
                            ),
                            Chip(
                              label: Text(
                                '$evidenceCount private evidence file(s)',
                              ),
                            ),
                            if (reviewStatus.isNotEmpty)
                              Chip(
                                label: Text(
                                  'Review: ${reviewStatus.replaceAll('_', ' ')}',
                                ),
                              ),
                          ],
                        ),
                        Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: [
                            OutlinedButton.icon(
                              onPressed:
                                  _busy.contains(id) || status == 'completed'
                                  ? null
                                  : () => _attachEvidence(milestone),
                              icon: const Icon(Icons.attach_file),
                              label: const Text('Attach evidence'),
                            ),
                            if (status == 'completed' &&
                                evidenceCount > 0 &&
                                reviewStatus.isEmpty)
                              FilledButton.tonal(
                                onPressed: _busy.contains(id)
                                    ? null
                                    : () => _requestVerification(milestone),
                                child: const Text('Request verification'),
                              ),
                            for (final nextStatus in next)
                              TextButton(
                                onPressed: _busy.contains(id)
                                    ? null
                                    : () => _changeMilestoneStatus(
                                        milestone,
                                        nextStatus,
                                      ),
                                child: Text(nextStatus.replaceAll('_', ' ')),
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                );
              }),
              const SizedBox(height: 18),
              const Text(
                'Volunteer applications',
                style: TextStyle(
                  color: _detailInk,
                  fontWeight: FontWeight.w900,
                  fontSize: 17,
                ),
              ),
              const SizedBox(height: 8),
              if (volunteers.isEmpty)
                const Card(
                  child: Padding(
                    padding: EdgeInsets.all(16),
                    child: Text('No volunteer applications yet.'),
                  ),
                ),
              ...volunteers.map((application) {
                final applicant = application['applicant'] is Map
                    ? Map<String, dynamic>.from(application['applicant'] as Map)
                    : <String, dynamic>{};
                final status = (application['status'] ?? 'applied').toString();
                final id = application['id'].toString();
                return Card(
                  child: ListTile(
                    title: Text(
                      (applicant['displayName'] ??
                              applicant['username'] ??
                              'Volunteer')
                          .toString(),
                    ),
                    subtitle: Text(
                      '${status.replaceAll('_', ' ')}${(application['message'] ?? '').toString().isEmpty ? '' : '\n${application['message']}'}',
                    ),
                    isThreeLine: (application['message'] ?? '')
                        .toString()
                        .isNotEmpty,
                    trailing: status == 'applied'
                        ? PopupMenuButton<String>(
                            enabled: !_busy.contains(id),
                            onSelected: (value) =>
                                _reviewVolunteer(application, value),
                            itemBuilder: (_) => const [
                              PopupMenuItem(
                                value: 'approved',
                                child: Text('Approve'),
                              ),
                              PopupMenuItem(
                                value: 'rejected',
                                child: Text('Reject'),
                              ),
                            ],
                          )
                        : status == 'approved'
                        ? TextButton(
                            onPressed: _busy.contains(id)
                                ? null
                                : () => _reviewVolunteer(
                                    application,
                                    'completed',
                                  ),
                            child: const Text('Mark complete'),
                          )
                        : null,
                  ),
                );
              }),
              const SizedBox(height: 18),
              Row(
                children: [
                  const Expanded(
                    child: Text(
                      'Contribution claims',
                      style: TextStyle(
                        color: _detailInk,
                        fontWeight: FontWeight.w900,
                        fontSize: 17,
                      ),
                    ),
                  ),
                  TextButton.icon(
                    onPressed: _createContribution,
                    icon: const Icon(Icons.add),
                    label: const Text('Record'),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              if (contributions.isEmpty)
                const Card(
                  child: Padding(
                    padding: EdgeInsets.all(16),
                    child: Text('No contribution claims recorded yet.'),
                  ),
                ),
              ...contributions.map(
                (claim) => Card(
                  child: ListTile(
                    isThreeLine: (claim['responseNote'] ?? '')
                        .toString()
                        .isNotEmpty,
                    title: Text(
                      (claim['contributorName'] ?? 'Contributor').toString(),
                    ),
                    subtitle: Text(
                      [
                        '${(claim['role'] ?? '').toString().replaceAll('_', ' ')} • ${claim['status'] ?? 'claimed'} • ${claim['evidenceCount'] ?? 0} evidence file(s)',
                        if ((claim['responseNote'] ?? '').toString().isNotEmpty)
                          'Partner response: ${claim['responseNote']}',
                      ].join('\n'),
                    ),
                    trailing: Wrap(
                      spacing: 2,
                      children: [
                        if ((claim['evidenceCount'] as num?)?.toInt()
                            case final count? when count > 0)
                          IconButton(
                            tooltip: 'Review private evidence',
                            onPressed: () => _viewContributionEvidence(claim),
                            icon: const Icon(Icons.visibility_outlined),
                          ),
                        if (claim['status'] == 'claimed')
                          IconButton(
                            tooltip: 'Attach private evidence',
                            onPressed: _busy.contains(claim['id'].toString())
                                ? null
                                : () => _attachContributionEvidence(claim),
                            icon: const Icon(Icons.attach_file),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    ),
  );
}
