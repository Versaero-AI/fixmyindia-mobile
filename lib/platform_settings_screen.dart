import 'package:flutter/material.dart';

import 'api_service.dart';

class PlatformSettingsScreen extends StatefulWidget {
  const PlatformSettingsScreen({super.key});

  @override
  State<PlatformSettingsScreen> createState() => _PlatformSettingsScreenState();
}

class _PlatformSettingsScreenState extends State<PlatformSettingsScreen> {
  final _clientId = TextEditingController();
  final _clientSecret = TextEditingController();
  final _costPaise = TextEditingController();
  final _imageKitPrivateKey = TextEditingController();
  final _imageKitPublicKey = TextEditingController();
  final _imageKitEndpoint = TextEditingController();
  Map<String, dynamic> _usage = {};
  Map<String, dynamic> _settings = {};
  Map<String, List<String>> _workspaces = {};
  bool _loading = true;
  bool _saving = false;
  String? _error;
  String _baseUrl = 'https://sandbox.cashfree.com';

  Map<String, dynamic> get _features => _settings['features'] is Map
      ? Map<String, dynamic>.from(_settings['features'] as Map)
      : <String, dynamic>{};

  Map<String, dynamic> get _integrations => _settings['integrations'] is Map
      ? Map<String, dynamic>.from(_settings['integrations'] as Map)
      : <String, dynamic>{};

  Map<String, dynamic> get _cashfree => _settings['cashfree'] is Map
      ? Map<String, dynamic>.from(_settings['cashfree'] as Map)
      : <String, dynamic>{};

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _clientId.dispose();
    _clientSecret.dispose();
    _costPaise.dispose();
    _imageKitPrivateKey.dispose();
    _imageKitPublicKey.dispose();
    _imageKitEndpoint.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      // Workspace and platform controls must remain usable even when the
      // optional provider-usage endpoint is temporarily unavailable.
      final value = await api.get('/admin/platform-settings');
      dynamic usage;
      try {
        usage = await api.get('/admin/provider-usage');
      } catch (_) {
        usage = null;
      }
      if (!mounted) return;
      setState(() {
        _settings = value is Map
            ? Map<String, dynamic>.from(value)
            : <String, dynamic>{};
        final rawWorkspaces = _settings['workspaces'];
        _workspaces = rawWorkspaces is Map
            ? rawWorkspaces.map(
                (key, value) => MapEntry(
                  key.toString(),
                  value is List
                      ? value.whereType<String>().toList()
                      : <String>[],
                ),
              )
            : <String, List<String>>{};
        _usage = usage is Map
            ? Map<String, dynamic>.from(usage)
            : <String, dynamic>{};
        _costPaise.text = (_cashfree['estimatedCostPaise'] ?? 0).toString();
        final base = _cashfree['baseUrl']?.toString();
        if (base == 'https://api.cashfree.com' ||
            base == 'https://sandbox.cashfree.com') {
          _baseUrl = base!;
        }
        _loading = false;
        _error = null;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = error.toString();
      });
    }
  }

  Future<void> _update(Map<String, dynamic> changes, {String? success}) async {
    if (_saving) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await api.patch('/admin/platform-settings', changes);
      await _load();
      if (mounted && success != null) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(success)));
      }
    } catch (error) {
      if (mounted) {
        setState(() => _error = error.toString());
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Widget _toggle({
    required String title,
    required String subtitle,
    required bool value,
    required String field,
  }) {
    return SwitchListTile.adaptive(
      value: value,
      onChanged: _saving
          ? null
          : (next) => _update({field: next}, success: '$title updated.'),
      title: Text(title, style: const TextStyle(fontWeight: FontWeight.w800)),
      subtitle: Text(subtitle),
      activeThumbColor: const Color(0xFF16845B),
      contentPadding: EdgeInsets.zero,
    );
  }

  Future<void> _setWorkspaceModule(
    String role,
    String module,
    bool enabled,
  ) async {
    final next = <String, List<String>>{
      for (final entry in _workspaces.entries)
        entry.key: List<String>.from(entry.value),
    };
    final modules = next[role] ?? <String>[];
    if (enabled && !modules.contains(module)) modules.add(module);
    if (!enabled) modules.remove(module);
    next[role] = modules;
    await _update({
      'workspaceConfig': next,
    }, success: 'Workspace permissions updated.');
  }

  Widget _workspaceControls() {
    const roles = <String, String>{
      'citizen': 'Citizen workspace',
      'moderator': 'Moderator workspace',
      'admin': 'Admin workspace',
      'govt': 'Government workspace',
      'support': 'Support workspace',
    };
    const modules = <String, String>{
      'feed': 'Community feed',
      'map': 'Map operations',
      'voice_report': 'Voice reports',
      'initiatives': 'Community initiatives',
      'support': 'Citizen support',
      'moderation': 'Moderation queue',
      'government_review': 'Government resolution review',
      'initiative_review': 'Initiative outcome review',
      'support_staff': 'Support staff workspace',
      'admin': 'Admin operations',
      'government': 'Government operations',
    };
    if (_workspaces.isEmpty) {
      return const Text('Workspace configuration is not available.');
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Workspace access',
          style: TextStyle(fontSize: 17, fontWeight: FontWeight.w900),
        ),
        const SizedBox(height: 4),
        const Text(
          'Controls which modules appear for each role. API permissions remain enforced by the backend.',
        ),
        for (final role in roles.entries) ...[
          const SizedBox(height: 10),
          Text(role.value, style: const TextStyle(fontWeight: FontWeight.w800)),
          for (final module in modules.entries)
            SwitchListTile.adaptive(
              dense: true,
              contentPadding: EdgeInsets.zero,
              title: Text(module.value),
              value: (_workspaces[role.key] ?? const <String>[]).contains(
                module.key,
              ),
              onChanged: _saving
                  ? null
                  : (enabled) =>
                        _setWorkspaceModule(role.key, module.key, enabled),
            ),
        ],
      ],
    );
  }

  Widget _usageMetric(String label, String value) {
    return SizedBox(
      width: 130,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            value,
            style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w900),
          ),
          Text(
            label,
            style: const TextStyle(color: Color(0xFF667085), fontSize: 12),
          ),
        ],
      ),
    );
  }

  Map<String, dynamic> get _imagekit => _settings['imagekit'] is Map
      ? Map<String, dynamic>.from(_settings['imagekit'] as Map)
      : <String, dynamic>{};

  Future<void> _saveImageKit() async {
    final privateKey = _imageKitPrivateKey.text.trim();
    final publicKey = _imageKitPublicKey.text.trim();
    final endpoint = _imageKitEndpoint.text.trim();
    final changes = <String, dynamic>{};
    if (privateKey.isNotEmpty) changes['imageKitPrivateKey'] = privateKey;
    if (publicKey.isNotEmpty) changes['imageKitPublicKey'] = publicKey;
    if (endpoint.isNotEmpty) changes['imageKitUrlEndpoint'] = endpoint;
    if (changes.isEmpty) {
      setState(() => _error = 'Enter at least one new ImageKit setting.');
      return;
    }
    await _update(changes, success: 'ImageKit configuration saved securely.');
    if (mounted) {
      _imageKitPrivateKey.clear();
      _imageKitPublicKey.clear();
      _imageKitEndpoint.clear();
    }
  }

  Future<void> _saveCashfree() async {
    final id = _clientId.text.trim();
    final secret = _clientSecret.text;
    final cost = int.tryParse(_costPaise.text.trim());
    if (cost == null || cost < 0 || cost > 1000000) {
      setState(
        () => _error = 'Estimated cost must be a whole number of paise.',
      );
      return;
    }
    final changes = <String, dynamic>{
      'cashfreeBaseUrl': _baseUrl,
      'cashfreeCostPaise': cost,
    };
    if (id.isNotEmpty) changes['cashfreeClientId'] = id;
    if (secret.isNotEmpty) changes['cashfreeClientSecret'] = secret;
    if (changes.length == 1) {
      setState(
        () => _error = 'Enter a Client ID or a new Client Secret first.',
      );
      return;
    }
    await _update(changes, success: 'Cashfree configuration saved securely.');
    if (mounted) {
      _clientId.clear();
      _clientSecret.clear();
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_error != null && _settings.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.cloud_off_outlined, size: 42),
              const SizedBox(height: 12),
              const Text(
                'Could not load platform settings',
                style: TextStyle(fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 8),
              Text(_error!, textAlign: TextAlign.center),
              const SizedBox(height: 12),
              FilledButton.icon(
                onPressed: _load,
                icon: const Icon(Icons.refresh),
                label: const Text('Try again'),
              ),
            ],
          ),
        ),
      );
    }

    final cashfree = _cashfree;
    final configured = cashfree['configured'] == true;
    final maskedId = cashfree['clientId']?.toString() ?? 'Not configured';

    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const Text(
            'Platform controls',
            style: TextStyle(
              fontSize: 21,
              fontWeight: FontWeight.w900,
              color: Color(0xFF172B4D),
            ),
          ),
          const SizedBox(height: 5),
          const Text(
            'Changes apply from the backend without an app release or API restart.',
            style: TextStyle(color: Color(0xFF667085)),
          ),
          const SizedBox(height: 14),
          Card(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              child: Column(
                children: [
                  _toggle(
                    title: 'All paid integrations',
                    subtitle: 'Emergency switch. Disables Cashfree and any future paid provider integrations immediately.',
                    value: _integrations['all'] != false,
                    field: 'integrationsEnabled',
                  ),
                  const Divider(height: 1),
                  _toggle(
                    title: 'KYC verification',
                    subtitle: 'When off, users can use protected features without a verified KYC record. Existing records are retained.',
                    value: _features['kyc'] == true,
                    field: 'kycEnabled',
                  ),
                  const Divider(height: 1),
                  _toggle(
                    title: 'Cashfree integration',
                    subtitle: 'Controls new Cashfree KYC provider requests.',
                    value: _integrations['cashfree'] == true,
                    field: 'cashfreeEnabled',
                  ),
                  const Divider(height: 1),
                  _toggle(
                    title: 'Video uploads',
                    subtitle: 'Reserved for the future video publishing feature. No video processing starts while disabled.',
                    value: _features['videoUploads'] == true,
                    field: 'videoUploadsEnabled',
                  ),
                  const Divider(height: 1),
                  _toggle(
                    title: 'Live streaming',
                    subtitle: 'Reserved for future live sessions. Streaming infrastructure remains inactive while disabled.',
                    value: _features['liveStreaming'] == true,
                    field: 'liveStreamingEnabled',
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 14),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: _workspaceControls(),
            ),
          ),
          const SizedBox(height: 14),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Cashfree usage · last 30 days',
                    style: TextStyle(fontSize: 17, fontWeight: FontWeight.w900),
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 18,
                    runSpacing: 12,
                    children: [
                      _usageMetric('Requests', '${_usage['total'] ?? 0}'),
                      _usageMetric(
                        'Successful',
                        '${_usage['successful'] ?? 0}',
                      ),
                      _usageMetric('Failed', '${_usage['failed'] ?? 0}'),
                      _usageMetric(
                        'Estimated spend',
                        '₹${(((_usage['estimatedCostPaise'] as num?)?.toDouble() ?? 0) / 100).toStringAsFixed(2)}',
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  const Text(
                    'Estimate based on your configured per-request cost, not provider billing.',
                    style: TextStyle(color: Color(0xFF667085), fontSize: 12),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 14),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'ImageKit media storage',
                    style: TextStyle(fontSize: 17, fontWeight: FontWeight.w900),
                  ),
                  const SizedBox(height: 5),
                  Text(
                    _imagekit['configured'] == true
                        ? 'Configured • ${_imagekit['urlEndpoint'] ?? 'ImageKit endpoint saved'}'
                        : 'Not configured. Incident video uploads will remain unavailable until all credentials are saved.',
                    style: const TextStyle(color: Color(0xFF667085)),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _imageKitPrivateKey,
                    obscureText: true,
                    autocorrect: false,
                    enableSuggestions: false,
                    decoration: const InputDecoration(
                      labelText: 'ImageKit Private Key',
                      hintText: 'Enter a private key to set or rotate it',
                      helperText: 'Encrypted on the backend. Never returned to this app.',
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: _imageKitPublicKey,
                    autocorrect: false,
                    decoration: InputDecoration(
                      labelText: 'ImageKit Public Key',
                      hintText:
                          _imagekit['publicKey']?.toString() ?? 'public_…',
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: _imageKitEndpoint,
                    autocorrect: false,
                    keyboardType: TextInputType.url,
                    decoration: InputDecoration(
                      labelText: 'ImageKit URL Endpoint',
                      hintText:
                          _imagekit['urlEndpoint']?.toString() ??
                          'https://ik.imagekit.io/your_id',
                    ),
                  ),
                  const SizedBox(height: 14),
                  FilledButton.icon(
                    onPressed: _saving ? null : _saveImageKit,
                    icon: const Icon(Icons.cloud_upload_outlined),
                    label: Text(_saving ? 'Saving…' : 'Save ImageKit settings'),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 14),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Cashfree credentials',
                    style: TextStyle(fontSize: 17, fontWeight: FontWeight.w900),
                  ),
                  const SizedBox(height: 5),
                  Text(
                    configured ? 'Configured • Client ID: $maskedId' : 'Not fully configured. Environment credentials remain a fallback.',
                    style: const TextStyle(color: Color(0xFF667085)),
                  ),
                  const SizedBox(height: 14),
                  TextField(
                    controller: _clientId,
                    autocorrect: false,
                    decoration: InputDecoration(
                      labelText: 'Cashfree Client ID',
                      hintText: maskedId,
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: _clientSecret,
                    obscureText: true,
                    autocorrect: false,
                    decoration: const InputDecoration(
                      labelText: 'Cashfree Client Secret',
                      hintText: 'Enter a new secret to rotate it',
                      helperText: 'The existing secret is never displayed or sent back to the app.',
                    ),
                  ),
                  const SizedBox(height: 10),
                  DropdownButtonFormField<String>(
                    initialValue: _baseUrl,
                    decoration: const InputDecoration(
                      labelText: 'Cashfree environment',
                    ),
                    items: const [
                      DropdownMenuItem(
                        value: 'https://sandbox.cashfree.com',
                        child: Text('Sandbox'),
                      ),
                      DropdownMenuItem(
                        value: 'https://api.cashfree.com',
                        child: Text('Production'),
                      ),
                    ],
                    onChanged: _saving
                        ? null
                        : (value) =>
                              setState(() => _baseUrl = value ?? _baseUrl),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: _costPaise,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: 'Estimated cost per successful KYC (paise)',
                      helperText: 'Enter provider cost for internal estimates. This is not a live Cashfree invoice.',
                    ),
                  ),
                  const SizedBox(height: 14),
                  FilledButton.icon(
                    onPressed: _saving ? null : _saveCashfree,
                    icon: const Icon(Icons.lock_outline),
                    label: Text(_saving ? 'Saving…' : 'Save provider settings'),
                  ),
                ],
              ),
            ),
          ),
          if (_error != null) ...[
            const SizedBox(height: 10),
            Text(_error!, style: const TextStyle(color: Colors.red)),
          ],
          const SizedBox(height: 20),
        ],
      ),
    );
  }
}
