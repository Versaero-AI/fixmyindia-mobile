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
              const Text(
                'Contribution claims',
                style: TextStyle(
                  color: _detailInk,
                  fontWeight: FontWeight.w900,
                  fontSize: 17,
                ),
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
                    title: Text(
                      (claim['contributorName'] ?? 'Contributor').toString(),
                    ),
                    subtitle: Text(
                      '${(claim['role'] ?? '').toString().replaceAll('_', ' ')} • ${claim['status'] ?? 'claimed'} • ${claim['evidenceCount'] ?? 0} evidence file(s)',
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
