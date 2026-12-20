import 'dart:io';
import 'dart:async';

// ignore_for_file: deprecated_member_use

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:geocoding/geocoding.dart';
import 'package:geolocator/geolocator.dart';
import 'package:image_picker/image_picker.dart';
import 'package:image/image.dart' as img;
import 'package:intl/intl.dart';
import 'package:uuid/uuid.dart';

import 'api_service.dart';
import 'feed_cache.dart';
import 'report_draft_store.dart';
import 'durable_action_queue.dart';
import 'pending_action_reconciler.dart';
import 'delta_sync_service.dart';
import 'delta_sync_store.dart';
import 'chat_crypto.dart';
import 'realtime_service.dart';
import 'push_service.dart';
import 'input_validation.dart';
import 'map_utils.dart';
import 'initiatives_screen.dart';
import 'initiative_outcome_review_screen.dart';
import 'incoming_contribution_claims_screen.dart';
import 'initiative_detail_management_screen.dart';
import 'support_screen.dart';
import 'government_case_screen.dart';
import 'government_operations_screen.dart';
import 'government_resolution_review_screen.dart';
import 'admin_operations_screen.dart';
import 'voice_report_screen.dart';
import 'moderation_screen.dart';
import 'support_staff_screen.dart';

const ink = Color(0xFF172B4D);
const green = Color(0xFF16845B);
const canvas = Color(0xFFF5F7F5);

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const FixMyIndiaApp());
}

class FixMyIndiaApp extends StatelessWidget {
  const FixMyIndiaApp({super.key});

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'FixMyIndia',
    debugShowCheckedModeBanner: false,
    theme: ThemeData(
      useMaterial3: true,
      scaffoldBackgroundColor: canvas,
      colorScheme: ColorScheme.fromSeed(seedColor: green, primary: green),
      appBarTheme: const AppBarTheme(
        backgroundColor: canvas,
        foregroundColor: ink,
        elevation: 0,
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: Colors.white,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(15),
          borderSide: const BorderSide(color: Color(0xFFE2E8E4)),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(15),
          borderSide: const BorderSide(color: Color(0xFFE2E8E4)),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(15),
          borderSide: const BorderSide(color: green, width: 1.5),
        ),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: green,
          foregroundColor: Colors.white,
          minimumSize: const Size.fromHeight(52),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(15),
          ),
          textStyle: const TextStyle(fontWeight: FontWeight.w800),
        ),
      ),
    ),
    home: const AuthGate(),
  );
}

class BrandMark extends StatelessWidget {
  const BrandMark({super.key, this.size = 44});
  final double size;

  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    decoration: BoxDecoration(
      color: green,
      borderRadius: BorderRadius.circular(size * .27),
    ),
    child: Icon(
      Icons.location_city_rounded,
      color: Colors.white,
      size: size * .58,
    ),
  );
}

class AuthGate extends StatefulWidget {
  const AuthGate({super.key});
  @override
  State<AuthGate> createState() => _AuthGateState();
}

class _AuthGateState extends State<AuthGate> {
  bool loading = true;
  bool signedIn = false;
  StreamSubscription<void>? _authExpirySubscription;

  @override
  void initState() {
    super.initState();
    _authExpirySubscription = api.authExpired.listen((_) {
      unawaited(realtime.disconnect());
      unawaited(pushService.unregister());
      if (mounted) setState(() => signedIn = false);
    });
    api.readToken().then((token) {
      if (mounted) {
        setState(() {
          signedIn = token != null && token.isNotEmpty;
          loading = false;
        });
      }
    });
  }

  Future<void> signOut() async {
    await api.logout();
    if (mounted) setState(() => signedIn = false);
  }

  @override
  void dispose() {
    _authExpirySubscription?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!api.isConfigured) return const ApiSetupNotice();
    if (loading) {
      return const Scaffold(
        body: Center(child: CircularProgressIndicator(color: green)),
      );
    }
    return signedIn
        ? HomeShell(onSignOut: signOut)
        : LoginScreen(onSignedIn: () => setState(() => signedIn = true));
  }
}

class ApiSetupNotice extends StatelessWidget {
  const ApiSetupNotice({super.key});
  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      child: Center(
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const BrandMark(size: 72),
              const SizedBox(height: 22),
              const Text(
                'Connect the service',
                style: TextStyle(
                  color: ink,
                  fontSize: 25,
                  fontWeight: FontWeight.w900,
                ),
              ),
              const SizedBox(height: 10),
              const Text(
                'FixMyIndia only connects to a valid HTTPS API address. A domain is optional: a publicly trusted certificate can secure the server IP directly.',
                textAlign: TextAlign.center,
                style: TextStyle(color: Color(0xFF667085), height: 1.5),
              ),
              const SizedBox(height: 20),
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: const SelectableText(
                  'flutter run --dart-define=API_BASE_URL=https://YOUR_PUBLIC_IP',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 12, color: ink),
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key, required this.onSignedIn});
  final VoidCallback onSignedIn;
  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final phone = TextEditingController();
  final otp = TextEditingController();
  bool requested = false;
  bool busy = false;
  String? error;

  @override
  void dispose() {
    phone.dispose();
    otp.dispose();
    super.dispose();
  }

  Future<void> requestCode() async {
    if (!isValidIndianMobile(phone.text)) {
      setState(() => error = 'Enter a valid 10-digit mobile number.');
      return;
    }
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await api.requestOtp(phone.text.trim());
      if (mounted) setState(() => requested = true);
    } on ApiException catch (e) {
      if (mounted) setState(() => error = e.message);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> verifyCode() async {
    if (!isValidOtp(otp.text)) {
      setState(() => error = 'Enter the verification code.');
      return;
    }
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await api.verifyOtp(phone.text.trim(), otp.text.trim());
      if (mounted) widget.onSignedIn();
    } on ApiException catch (e) {
      if (mounted) setState(() => error = e.message);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      child: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(26),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 440),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const BrandMark(size: 58),
                const SizedBox(height: 34),
                const Text(
                  'Your city.\nYour voice.',
                  style: TextStyle(
                    color: ink,
                    fontSize: 39,
                    height: 1.06,
                    fontWeight: FontWeight.w900,
                    letterSpacing: -1.1,
                  ),
                ),
                const SizedBox(height: 14),
                const Text(
                  'Report local issues, follow what changes, and help make your neighbourhood better.',
                  style: TextStyle(
                    color: Color(0xFF667085),
                    fontSize: 15,
                    height: 1.5,
                  ),
                ),
                const SizedBox(height: 32),
                Text(
                  requested ? 'Verify your number' : 'Sign in with your mobile',
                  style: const TextStyle(
                    color: ink,
                    fontWeight: FontWeight.w800,
                    fontSize: 18,
                  ),
                ),
                const SizedBox(height: 14),
                TextField(
                  controller: phone,
                  enabled: !requested && !busy,
                  keyboardType: TextInputType.phone,
                  maxLength: 10,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  decoration: const InputDecoration(
                    labelText: 'Mobile number',
                    prefixText: '+91  ',
                    prefixIcon: Icon(Icons.phone_rounded),
                    counterText: '',
                  ),
                ),
                if (requested) ...[
                  const SizedBox(height: 10),
                  TextField(
                    controller: otp,
                    keyboardType: TextInputType.number,
                    maxLength: 6,
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                    decoration: const InputDecoration(
                      labelText: 'One-time password',
                      prefixIcon: Icon(Icons.lock_outline),
                      counterText: '',
                    ),
                  ),
                ],
                if (error != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 10),
                    child: Text(
                      error!,
                      style: const TextStyle(color: Colors.red, fontSize: 13),
                    ),
                  ),
                const SizedBox(height: 18),
                ElevatedButton(
                  onPressed: busy
                      ? null
                      : (requested ? verifyCode : requestCode),
                  child: busy
                      ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : Text(
                          requested
                              ? 'Verify and continue'
                              : 'Send verification code',
                        ),
                ),
                if (requested)
                  TextButton(
                    onPressed: busy
                        ? null
                        : () => setState(() {
                            requested = false;
                            otp.clear();
                            error = null;
                          }),
                    child: const Text('Change mobile number'),
                  ),
                const SizedBox(height: 18),
                const Text(
                  'Anonymous reports hide your identity and approximate your public location.',
                  style: TextStyle(
                    color: Color(0xFF98A2B3),
                    fontSize: 11,
                    height: 1.5,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

class HomeShell extends StatefulWidget {
  const HomeShell({super.key, required this.onSignOut});
  final Future<void> Function() onSignOut;
  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> with WidgetsBindingObserver {
  int tab = 0;
  String? browseState;
  String? browseDistrict;
  String locationLabel = 'Detecting your location…';
  int unreadNotifications = 0;
  int _unreadRefreshVersion = 0;
  bool _deltaSyncRunning = false;
  String? _voiceDraft;
  String? _voiceSubmissionId;
  StreamSubscription<Map<String, dynamic>>? _notificationEvents;
  StreamSubscription<bool>? _pushEvents;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    realtime.connect();
    unawaited(_syncDeltaFeed());
    _refreshUnread();
    _notificationEvents = realtime.events.listen((_) => _refreshUnread());
    _pushEvents = pushService.events.listen((opened) {
      if (opened && mounted) setState(() => tab = 4);
      _refreshUnread();
    });
    unawaited(pushService.initialize());
    _detectLocation();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      realtime.connect();
      unawaited(_syncDeltaFeed());
      _refreshUnread();
      unawaited(pushService.initialize());
    } else if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      unawaited(realtime.disconnect());
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _notificationEvents?.cancel();
    _pushEvents?.cancel();
    unawaited(realtime.disconnect());
    super.dispose();
  }

  Future<void> _syncDeltaFeed() async {
    if (_deltaSyncRunning) return;
    _deltaSyncRunning = true;
    try {
      final store = await DeltaSyncStore.forCurrentAccount();
      if (store == null) return;
      final service = DeltaSyncService(
        api,
        cursorReader: store.readCursor,
        pageCommitter: store.commitPage,
      );
      await service.sync(apply: (_) async {}, maxPages: 10);
    } catch (_) {
      // Delta sync is a best-effort background refresh. Cached data remains
      // available and the unchanged cursor makes failed pages retryable.
    } finally {
      _deltaSyncRunning = false;
    }
  }

  Future<void> _refreshUnread() async {
    final requestVersion = ++_unreadRefreshVersion;
    try {
      final count = await api.unreadNotificationCount();
      // Multiple realtime events can trigger overlapping count requests. Only
      // the newest response may update the badge, otherwise a slow stale
      // response can overwrite a newer unread count.
      if (mounted && requestVersion == _unreadRefreshVersion) {
        setState(() => unreadNotifications = count);
      }
    } catch (_) {}
  }

  void _useVoiceTranscript(String transcript, String submissionId) {
    setState(() {
      _voiceDraft = transcript;
      _voiceSubmissionId = submissionId;
      tab = 3;
    });
  }

  void _reportSubmitted() {
    setState(() {
      tab = 0;
      _voiceDraft = null;
      _voiceSubmissionId = null;
    });
  }

  Future<void> _signOut() async {
    await realtime.disconnect();
    await pushService.unregister();
    await widget.onSignOut();
  }

  Future<void> _detectLocation() async {
    try {
      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied)
        permission = await Geolocator.requestPermission();
      if (permission == LocationPermission.denied ||
          permission == LocationPermission.deniedForever) {
        if (mounted) setState(() => locationLabel = 'Choose your city');
        return;
      }
      final p = await Geolocator.getCurrentPosition();
      final marks = await Geocoding().placemarkFromCoordinates(
        p.latitude,
        p.longitude,
      );
      final place = marks.isNotEmpty ? marks.first : null;
      final city = place?.locality?.trim().isNotEmpty == true
          ? place!.locality!.trim()
          : (place?.subAdministrativeArea ?? 'Your area');
      final state = place?.administrativeArea ?? '';
      if (!mounted) return;
      setState(() {
        locationLabel = [
          city,
          state,
        ].whereType<String>().where((v) => v.isNotEmpty).join(', ');
        browseDistrict ??= city;
        browseState ??= state;
      });
    } catch (_) {
      if (mounted) setState(() => locationLabel = 'Choose your city');
    }
  }

  Future<void> _chooseCity() async {
    final stateController = TextEditingController(text: browseState ?? '');
    final cityController = TextEditingController(text: browseDistrict ?? '');
    final selected = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Explore another city'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: cityController,
              decoration: const InputDecoration(labelText: 'City / district'),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: stateController,
              decoration: const InputDecoration(labelText: 'State'),
            ),
            TextButton.icon(
              onPressed: () {
                Navigator.pop(context, false);
                _detectLocation();
              },
              icon: const Icon(Icons.my_location),
              label: const Text('Use my current location'),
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
            child: const Text('Apply'),
          ),
        ],
      ),
    );
    if (selected == true &&
        cityController.text.trim().isNotEmpty &&
        stateController.text.trim().isNotEmpty &&
        mounted) {
      setState(() {
        browseDistrict = cityController.text.trim();
        browseState = stateController.text.trim();
        locationLabel = '${browseDistrict!}, ${browseState!}';
      });
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: IndexedStack(
      index: tab,
      children: [
        FeedScreen(
          stateName: browseState,
          districtName: browseDistrict,
          locationLabel: locationLabel,
          onChooseCity: _chooseCity,
        ),
        MapExplorerScreen(stateName: browseState, districtName: browseDistrict),
        MapOperationsScreen(
          stateName: browseState,
          districtName: browseDistrict,
        ),
        ReportScreen(
          onSubmitted: _reportSubmitted,
          voiceTranscript: _voiceDraft,
          voiceSubmissionId: _voiceSubmissionId,
        ),
        InboxScreen(onNotificationsChanged: _refreshUnread),
        ProfileScreen(
          onSignOut: _signOut,
          onUseVoiceTranscript: _useVoiceTranscript,
        ),
      ],
    ),
    bottomNavigationBar: NavigationBar(
      selectedIndex: tab,
      onDestinationSelected: (value) => setState(() => tab = value),
      backgroundColor: Colors.white,
      indicatorColor: const Color(0xFFDDF2E7),
      destinations: [
        NavigationDestination(
          icon: Icon(Icons.dynamic_feed_outlined),
          selectedIcon: Icon(Icons.dynamic_feed),
          label: 'Updates',
        ),
        NavigationDestination(
          icon: Icon(Icons.map_outlined),
          selectedIcon: Icon(Icons.map),
          label: 'Map',
        ),
        NavigationDestination(
          icon: Icon(Icons.tune_outlined),
          selectedIcon: Icon(Icons.tune),
          label: 'Map Ops',
        ),
        NavigationDestination(
          icon: Icon(Icons.add_a_photo_outlined),
          selectedIcon: Icon(Icons.add_a_photo),
          label: 'Create',
        ),
        NavigationDestination(
          icon: _InboxNavIcon(count: unreadNotifications, selected: false),
          selectedIcon: _InboxNavIcon(
            count: unreadNotifications,
            selected: true,
          ),
          label: 'Inbox',
        ),
        NavigationDestination(
          icon: Icon(Icons.person_outline),
          selectedIcon: Icon(Icons.person),
          label: 'Profile',
        ),
      ],
    ),
  );
}

class _InboxNavIcon extends StatelessWidget {
  const _InboxNavIcon({required this.count, required this.selected});
  final int count;
  final bool selected;
  @override
  Widget build(BuildContext context) => Stack(
    clipBehavior: Clip.none,
    children: [
      Icon(selected ? Icons.forum : Icons.forum_outlined),
      if (count > 0)
        Positioned(
          right: -9,
          top: -7,
          child: Container(
            constraints: const BoxConstraints(minWidth: 17, minHeight: 17),
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
            decoration: const BoxDecoration(
              color: Color(0xFFD94848),
              shape: BoxShape.circle,
            ),
            child: Text(
              count > 99 ? '99+' : '$count',
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 9,
                fontWeight: FontWeight.w900,
              ),
            ),
          ),
        ),
    ],
  );
}

class FeedScreen extends StatefulWidget {
  const FeedScreen({
    super.key,
    required this.stateName,
    required this.districtName,
    required this.locationLabel,
    required this.onChooseCity,
  });
  final String? stateName;
  final String? districtName;
  final String locationLabel;
  final VoidCallback onChooseCity;
  @override
  State<FeedScreen> createState() => _FeedScreenState();
}

class _FeedScreenState extends State<FeedScreen> {
  late Future<List<dynamic>> posts;
  final FeedCache _feedCache = FeedCache();
  bool followingOnly = false;
  bool _showingCachedFeed = false;
  @override
  void initState() {
    super.initState();
    posts = _fetch();
  }

  @override
  void didUpdateWidget(covariant FeedScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!followingOnly &&
        (oldWidget.stateName != widget.stateName ||
            oldWidget.districtName != widget.districtName)) {
      posts = _fetch();
    }
  }

  Future<List<dynamic>> _fetch({bool? following}) async {
    final useFollowing = following ?? followingOnly;
    if (useFollowing) {
      if (mounted) setState(() => _showingCachedFeed = false);
      return api.fetchPosts(
        state: widget.stateName,
        district: widget.districtName,
        following: true,
      );
    }
    try {
      final rows = await api.fetchPosts(
        state: widget.stateName,
        district: widget.districtName,
      );
      await _feedCache.save(
        rows,
        state: widget.stateName,
        district: widget.districtName,
      );
      if (mounted) setState(() => _showingCachedFeed = false);
      return rows;
    } catch (_) {
      final cached = await _feedCache.load(
        state: widget.stateName,
        district: widget.districtName,
      );
      if (cached != null && cached.isNotEmpty) {
        if (mounted) setState(() => _showingCachedFeed = true);
        return cached;
      }
      final store = await DeltaSyncStore.forCurrentAccount();
      final synced = await store?.readRows('posts') ?? [];
      final deltaFallback = FeedCache.deltaFallbackForLocation(
        synced,
        state: widget.stateName,
        district: widget.districtName,
      );
      if (deltaFallback.isNotEmpty) {
        if (mounted) setState(() => _showingCachedFeed = true);
        return deltaFallback;
      }
      rethrow;
    }
  }

  Future<void> _setFeed(bool following) async {
    if (followingOnly == following) return;
    final next = _fetch(following: following);
    setState(() {
      followingOnly = following;
      posts = next;
    });
    try {
      await next;
    } catch (_) {}
  }

  Future<void> refresh() async {
    final next = _fetch();
    setState(() => posts = next);
    await next;
  }

  @override
  Widget build(BuildContext context) => SafeArea(
    child: RefreshIndicator(
      onRefresh: refresh,
      color: green,
      child: CustomScrollView(
        slivers: [
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(20, 14, 20, 18),
            sliver: SliverToBoxAdapter(
              child: Row(
                children: [
                  const BrandMark(),
                  const SizedBox(width: 12),
                  const Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'FixMyIndia',
                          style: TextStyle(
                            color: ink,
                            fontSize: 20,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                        Text(
                          'Local issues. Visible action.',
                          style: TextStyle(
                            color: Color(0xFF667085),
                            fontSize: 12,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    onPressed: refresh,
                    icon: const Icon(Icons.refresh_rounded, color: ink),
                  ),
                ],
              ),
            ),
          ),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
            sliver: SliverToBoxAdapter(
              child: InkWell(
                onTap: widget.onChooseCity,
                borderRadius: BorderRadius.circular(14),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 11,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: const Color(0xFFE1E9E3)),
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.location_on_rounded, color: green),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'SHOWING REPORTS IN',
                              style: TextStyle(
                                fontSize: 9,
                                color: Color(0xFF7A8790),
                                fontWeight: FontWeight.w800,
                                letterSpacing: 1,
                              ),
                            ),
                            Text(
                              widget.locationLabel,
                              style: const TextStyle(
                                color: ink,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const Text(
                        'CHANGE',
                        style: TextStyle(
                          color: green,
                          fontWeight: FontWeight.w900,
                          fontSize: 10,
                        ),
                      ),
                      const Icon(Icons.chevron_right, color: green),
                    ],
                  ),
                ),
              ),
            ),
          ),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 14),
            sliver: SliverToBoxAdapter(
              child: Container(
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  color: ink,
                  borderRadius: BorderRadius.circular(22),
                ),
                child: const Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'MAKE YOUR\nNEIGHBOURHOOD BETTER',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 22,
                        height: 1.15,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                    SizedBox(height: 9),
                    Text(
                      'Spot something that needs fixing? Put it on the map.',
                      style: TextStyle(color: Color(0xFFD6E2EF), fontSize: 13),
                    ),
                  ],
                ),
              ),
            ),
          ),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 10),
            sliver: SliverToBoxAdapter(
              child: Row(
                children: [
                  const Expanded(
                    child: Text(
                      'Community reports',
                      style: TextStyle(
                        color: ink,
                        fontSize: 19,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  SegmentedButton<bool>(
                    showSelectedIcon: false,
                    style: SegmentedButton.styleFrom(
                      textStyle: const TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                      ),
                      visualDensity: VisualDensity.compact,
                      padding: const EdgeInsets.symmetric(horizontal: 9),
                    ),
                    segments: const [
                      ButtonSegment(value: false, label: Text('Nearby')),
                      ButtonSegment(value: true, label: Text('Following')),
                    ],
                    selected: {followingOnly},
                    onSelectionChanged: (value) => _setFeed(value.first),
                  ),
                ],
              ),
            ),
          ),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
            sliver: FutureBuilder<List<dynamic>>(
              future: posts,
              builder: (context, snapshot) {
                if (snapshot.connectionState == ConnectionState.waiting) {
                  return const SliverFillRemaining(
                    hasScrollBody: false,
                    child: Center(
                      child: CircularProgressIndicator(color: green),
                    ),
                  );
                }
                if (snapshot.hasError) {
                  return SliverFillRemaining(
                    hasScrollBody: false,
                    child: MessageState(
                      icon: Icons.cloud_off_rounded,
                      title: 'Could not load reports',
                      message: snapshot.error.toString(),
                      action: TextButton(
                        onPressed: refresh,
                        child: const Text('Try again'),
                      ),
                    ),
                  );
                }
                final items = snapshot.data ?? [];
                if (items.isEmpty) {
                  return const SliverFillRemaining(
                    hasScrollBody: false,
                    child: MessageState(
                      icon: Icons.campaign_outlined,
                      title: 'A clean slate',
                      message: 'No reports yet. Be the first to raise an issue in your area.',
                    ),
                  );
                }
                return SliverList.builder(
                  itemCount: items.length + (_showingCachedFeed ? 1 : 0),
                  itemBuilder: (context, index) {
                    if (_showingCachedFeed && index == 0) {
                      return Container(
                        margin: const EdgeInsets.only(bottom: 12),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 11,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xFFFFF4D8),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: const Color(0xFFE7C56B)),
                        ),
                        child: const Row(
                          children: [
                            Icon(
                              Icons.cloud_off_outlined,
                              size: 18,
                              color: Color(0xFF805B12),
                            ),
                            SizedBox(width: 9),
                            Expanded(
                              child: Text(
                                'Offline view: showing your last saved nearby reports. Pull down to retry.',
                                style: TextStyle(
                                  color: Color(0xFF805B12),
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ],
                        ),
                      );
                    }
                    final itemIndex = index - (_showingCachedFeed ? 1 : 0);
                    return items[itemIndex] is Map
                        ? IssueCard(
                            post: Map<String, dynamic>.from(
                              items[itemIndex] as Map,
                            ),
                          )
                        : const SizedBox.shrink();
                  },
                );
              },
            ),
          ),
        ],
      ),
    ),
  );
}

class MapExplorerScreen extends StatefulWidget {
  const MapExplorerScreen({super.key, this.stateName, this.districtName});
  final String? stateName;
  final String? districtName;
  @override
  State<MapExplorerScreen> createState() => _MapExplorerScreenState();
}

class _MapExplorerScreenState extends State<MapExplorerScreen> {
  final mapController = MapController();
  late Future<List<dynamic>> reports;
  LatLng? me;
  bool mapReady = false;
  @override
  void initState() {
    super.initState();
    _load();
    WidgetsBinding.instance.addPostFrameCallback((_) => _locate());
  }

  @override
  void didUpdateWidget(covariant MapExplorerScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.stateName != widget.stateName ||
        oldWidget.districtName != widget.districtName)
      _load();
  }

  void _load() {
    reports = api.fetchPosts(
      state: widget.stateName,
      district: widget.districtName,
      loadAllPages: true,
    );
  }

  Future<void> _locate() async {
    try {
      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied)
        permission = await Geolocator.requestPermission();
      if (permission == LocationPermission.denied ||
          permission == LocationPermission.deniedForever)
        return;
      final p = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          timeLimit: Duration(seconds: 12),
        ),
      );
      if (!mounted) return;
      setState(() => me = LatLng(p.latitude, p.longitude));
      if (mapReady) mapController.move(me!, 14);
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) => SafeArea(
    child: Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(18, 14, 18, 10),
          child: Row(
            children: [
              const Expanded(
                child: Text(
                  'Explore the map',
                  style: TextStyle(
                    color: ink,
                    fontSize: 25,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ),
              IconButton(
                tooltip: 'My location',
                onPressed: _locate,
                icon: const Icon(Icons.my_location, color: green),
              ),
              IconButton(
                tooltip: 'Refresh reports',
                onPressed: () => setState(_load),
                icon: const Icon(Icons.refresh, color: ink),
              ),
            ],
          ),
        ),
        Expanded(
          child: FutureBuilder<List<dynamic>>(
            future: reports,
            builder: (context, snapshot) {
              final items = (snapshot.data ?? [])
                  .whereType<Map>()
                  .map((e) => Map<String, dynamic>.from(e))
                  .where((e) => reportMapPoint(e) != null)
                  .toList();
              final center =
                  me ??
                  (items.isNotEmpty
                      ? reportMapPoint(items.first)!
                      : const LatLng(20.5937, 78.9629));
              return Stack(
                children: [
                  FlutterMap(
                    mapController: mapController,
                    options: MapOptions(
                      initialCenter: center,
                      initialZoom: me == null ? 5 : 13,
                      onMapReady: () {
                        mapReady = true;
                        if (me != null) mapController.move(me!, 14);
                      },
                    ),
                    children: [
                      TileLayer(
                        urlTemplate:
                            'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                        userAgentPackageName: 'in.fixmyindia.fixmyindia_mobile',
                      ),
                      MarkerLayer(
                        markers: [
                          if (me != null)
                            Marker(
                              point: me!,
                              width: 48,
                              height: 48,
                              child: Container(
                                decoration: BoxDecoration(
                                  color: Colors.blue.withValues(alpha: .16),
                                  shape: BoxShape.circle,
                                  border: Border.all(
                                    color: Colors.blue,
                                    width: 2,
                                  ),
                                ),
                                child: const Icon(
                                  Icons.person_pin_circle,
                                  color: Colors.blue,
                                  size: 34,
                                ),
                              ),
                            ),
                          ...items.map(
                            (p) => Marker(
                              point: reportMapPoint(p)!,
                              width: 42,
                              height: 42,
                              child: IconButton(
                                icon: const Icon(
                                  Icons.location_on,
                                  color: green,
                                  size: 36,
                                ),
                                onPressed: () => showModalBottomSheet<void>(
                                  context: context,
                                  builder: (context) => SafeArea(
                                    child: Padding(
                                      padding: const EdgeInsets.all(20),
                                      child: Column(
                                        mainAxisSize: MainAxisSize.min,
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            (p['category'] ??
                                                    'Community report')
                                                .toString(),
                                            style: const TextStyle(
                                              color: ink,
                                              fontSize: 19,
                                              fontWeight: FontWeight.w900,
                                            ),
                                          ),
                                          const SizedBox(height: 8),
                                          Text(
                                            (p['description'] ?? '').toString(),
                                          ),
                                          const SizedBox(height: 8),
                                          Text(
                                            '${p['district'] ?? ''}, ${p['state'] ?? ''}',
                                            style: const TextStyle(
                                              color: green,
                                              fontWeight: FontWeight.w700,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                  Positioned(
                    top: 12,
                    left: 12,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Text(
                        '${items.length} reports · ${widget.districtName ?? 'India'}',
                        style: const TextStyle(
                          color: ink,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ),
                  if (snapshot.hasError)
                    const Center(
                      child: Text(
                        'Could not load map reports',
                        style: TextStyle(color: ink),
                      ),
                    ),
                  const Positioned(
                    right: 6,
                    bottom: 4,
                    child: Text(
                      '© OpenStreetMap contributors',
                      style: TextStyle(
                        fontSize: 9,
                        backgroundColor: Colors.white,
                      ),
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ],
    ),
  );
}

class MapOperationsScreen extends StatefulWidget {
  const MapOperationsScreen({super.key, this.stateName, this.districtName});
  final String? stateName;
  final String? districtName;
  @override
  State<MapOperationsScreen> createState() => _MapOperationsScreenState();
}

class _MapOperationsScreenState extends State<MapOperationsScreen> {
  final mapController = MapController();
  final searchController = TextEditingController();
  late Future<List<dynamic>> reports;
  LatLng? me;
  bool showReports = true;
  bool showMyLocation = true;
  String category = 'All categories';
  List<String> availableCategories = const ['All categories'];
  bool mapReady = false;

  @override
  void initState() {
    super.initState();
    _load();
    WidgetsBinding.instance.addPostFrameCallback((_) => _locate());
  }

  @override
  void didUpdateWidget(covariant MapOperationsScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.stateName != widget.stateName ||
        oldWidget.districtName != widget.districtName)
      _load();
  }

  @override
  void dispose() {
    searchController.dispose();
    super.dispose();
  }

  void _load() {
    reports = api
        .fetchPosts(
          state: widget.stateName,
          district: widget.districtName,
          loadAllPages: true,
        )
        .then((rows) {
          final categories =
              rows
                  .whereType<Map>()
                  .map((row) => Map<String, dynamic>.from(row))
                  .where((row) => reportMapPoint(row) != null)
                  .map((row) => (row['category'] ?? '').toString().trim())
                  .where((value) => value.isNotEmpty)
                  .toSet()
                  .toList()
                ..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
          if (mounted) {
            setState(() {
              availableCategories = ['All categories', ...categories];
              if (!availableCategories.contains(category)) {
                category = 'All categories';
              }
            });
          }
          return rows;
        });
  }

  Future<void> _locate() async {
    try {
      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied)
        permission = await Geolocator.requestPermission();
      if (permission == LocationPermission.denied ||
          permission == LocationPermission.deniedForever) {
        if (mounted)
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text(
                'Location permission is needed to show your position.',
              ),
            ),
          );
        return;
      }
      final p = await Geolocator.getCurrentPosition();
      if (!mounted) return;
      final point = LatLng(p.latitude, p.longitude);
      setState(() {
        me = point;
        showMyLocation = true;
      });
      if (mapReady) mapController.move(point, 14);
    } catch (e) {
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not get your location: $e')),
        );
    }
  }

  void _openReport(Map<String, dynamic> p) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (context) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                (p['category'] ?? 'Community report').toString(),
                style: const TextStyle(
                  color: ink,
                  fontSize: 20,
                  fontWeight: FontWeight.w900,
                ),
              ),
              const SizedBox(height: 8),
              Text((p['description'] ?? '').toString()),
              const SizedBox(height: 10),
              Text(
                [
                  p['district'],
                  p['state'],
                ].where((v) => v != null && v.toString().isNotEmpty).join(', '),
                style: const TextStyle(
                  color: green,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                'Status: ${(p['status'] ?? 'Active').toString()}',
                style: const TextStyle(color: Color(0xFF667085), fontSize: 12),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => SafeArea(
    child: Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(18, 12, 18, 8),
          child: Row(
            children: [
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Map operations',
                      style: TextStyle(
                        color: ink,
                        fontSize: 24,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                    Text(
                      'Control layers and inspect reports',
                      style: TextStyle(color: Color(0xFF667085), fontSize: 12),
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: 'Refresh map data',
                onPressed: () => setState(_load),
                icon: const Icon(Icons.refresh_rounded, color: ink),
              ),
              IconButton(
                tooltip: 'Find my location',
                onPressed: _locate,
                icon: const Icon(Icons.my_location, color: green),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Column(
            children: [
              TextField(
                controller: searchController,
                onChanged: (_) => setState(() {}),
                decoration: InputDecoration(
                  isDense: true,
                  hintText: 'Search reports, categories or areas',
                  prefixIcon: const Icon(Icons.search),
                  suffixIcon: searchController.text.isEmpty
                      ? null
                      : IconButton(
                          onPressed: () {
                            searchController.clear();
                            setState(() {});
                          },
                          icon: const Icon(Icons.close),
                        ),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: DropdownButtonFormField<String>(
                      value: category,
                      isDense: true,
                      decoration: InputDecoration(
                        labelText: 'Report layer',
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 10,
                        ),
                      ),
                      initialValue: availableCategories.contains(category)
                          ? category
                          : 'All categories',
                      items: availableCategories.map((value) {
                        return DropdownMenuItem<String>(
                          value: value,
                          child: Text(value, overflow: TextOverflow.ellipsis),
                        );
                      }).toList(),
                      onChanged: (v) =>
                          setState(() => category = v ?? 'All categories'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SizedBox(
                        height: 30,
                        child: Row(
                          children: [
                            Switch(
                              value: showReports,
                              onChanged: (v) => setState(() => showReports = v),
                              materialTapTargetSize:
                                  MaterialTapTargetSize.shrinkWrap,
                            ),
                            const Text(
                              'Reports',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ),
                      ),
                      SizedBox(
                        height: 30,
                        child: Row(
                          children: [
                            Switch(
                              value: showMyLocation,
                              onChanged: (v) =>
                                  setState(() => showMyLocation = v),
                              materialTapTargetSize:
                                  MaterialTapTargetSize.shrinkWrap,
                            ),
                            const Text(
                              'Me',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        Expanded(
          child: FutureBuilder<List<dynamic>>(
            future: reports,
            builder: (context, snapshot) {
              final all = (snapshot.data ?? [])
                  .whereType<Map>()
                  .map((e) => Map<String, dynamic>.from(e))
                  .where((e) => reportMapPoint(e) != null)
                  .toList();
              final q = searchController.text.trim().toLowerCase();
              final items = all.where((p) {
                final matchesCategory =
                    category == 'All categories' ||
                    (p['category'] ?? '').toString().toLowerCase().contains(
                      category.toLowerCase(),
                    );
                final haystack = [
                  p['description'],
                  p['category'],
                  p['district'],
                  p['state'],
                ].join(' ').toLowerCase();
                return matchesCategory && (q.isEmpty || haystack.contains(q));
              }).toList();
              final center =
                  me ??
                  (items.isNotEmpty
                      ? reportMapPoint(items.first)!
                      : const LatLng(20.5937, 78.9629));
              return Stack(
                children: [
                  FlutterMap(
                    mapController: mapController,
                    options: MapOptions(
                      initialCenter: center,
                      initialZoom: me == null ? 5 : 13,
                      onMapReady: () {
                        mapReady = true;
                        if (me != null) mapController.move(me!, 14);
                      },
                    ),
                    children: [
                      TileLayer(
                        urlTemplate:
                            'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                        userAgentPackageName: 'in.fixmyindia.fixmyindia_mobile',
                      ),
                      MarkerLayer(
                        markers: [
                          if (showMyLocation && me != null)
                            Marker(
                              point: me!,
                              width: 54,
                              height: 54,
                              child: Container(
                                decoration: BoxDecoration(
                                  color: Colors.blue.withValues(alpha: .16),
                                  shape: BoxShape.circle,
                                  border: Border.all(
                                    color: Colors.blue,
                                    width: 2,
                                  ),
                                ),
                                child: const Icon(
                                  Icons.person_pin_circle,
                                  color: Colors.blue,
                                  size: 38,
                                ),
                              ),
                            ),
                          if (showReports)
                            ...items.map(
                              (p) => Marker(
                                point: reportMapPoint(p)!,
                                width: 44,
                                height: 44,
                                child: IconButton(
                                  tooltip: (p['category'] ?? 'Community report')
                                      .toString(),
                                  onPressed: () => _openReport(p),
                                  icon: const Icon(
                                    Icons.location_on,
                                    color: green,
                                    size: 36,
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ],
                  ),
                  Positioned(
                    left: 10,
                    top: 10,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 11,
                        vertical: 8,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(12),
                        boxShadow: const [
                          BoxShadow(color: Color(0x22000000), blurRadius: 8),
                        ],
                      ),
                      child: Text(
                        '${showReports ? items.length : 0} visible / ${all.length} reports',
                        style: const TextStyle(
                          color: ink,
                          fontWeight: FontWeight.w800,
                          fontSize: 12,
                        ),
                      ),
                    ),
                  ),
                  Positioned(
                    right: 10,
                    bottom: 26,
                    child: Column(
                      children: [
                        FloatingActionButton.small(
                          heroTag: 'mapops_zoom_in',
                          onPressed: () => mapController.move(
                            mapController.camera.center,
                            mapController.camera.zoom + 1,
                          ),
                          child: const Icon(Icons.add),
                        ),
                        const SizedBox(height: 6),
                        FloatingActionButton.small(
                          heroTag: 'mapops_zoom_out',
                          onPressed: () => mapController.move(
                            mapController.camera.center,
                            mapController.camera.zoom - 1,
                          ),
                          child: const Icon(Icons.remove),
                        ),
                        const SizedBox(height: 6),
                        FloatingActionButton.small(
                          heroTag: 'mapops_recenter',
                          onPressed: me == null
                              ? _locate
                              : () => mapController.move(me!, 14),
                          child: const Icon(Icons.gps_fixed),
                        ),
                      ],
                    ),
                  ),
                  if (snapshot.connectionState == ConnectionState.waiting)
                    const Center(
                      child: CircularProgressIndicator(color: green),
                    ),
                  if (snapshot.connectionState == ConnectionState.done &&
                      !snapshot.hasError &&
                      items.isEmpty)
                    Center(
                      child: Container(
                        margin: const EdgeInsets.all(24),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 18,
                          vertical: 14,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: .96),
                          borderRadius: BorderRadius.circular(14),
                          boxShadow: const [
                            BoxShadow(color: Color(0x18000000), blurRadius: 12),
                          ],
                        ),
                        child: Text(
                          all.isEmpty
                              ? 'No reports with valid map locations yet.'
                              : 'No reports match these filters.',
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            color: ink,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ),
                  if (snapshot.hasError)
                    Center(
                      child: Container(
                        padding: const EdgeInsets.all(16),
                        color: Colors.white,
                        child: const Text(
                          'Could not load map reports. Use refresh to retry.',
                        ),
                      ),
                    ),
                  Positioned(
                    left: 10,
                    bottom: 8,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: const Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.person_pin_circle,
                            color: Colors.blue,
                            size: 17,
                          ),
                          SizedBox(width: 4),
                          Text('You', style: TextStyle(fontSize: 10)),
                          SizedBox(width: 10),
                          Icon(Icons.location_on, color: green, size: 17),
                          SizedBox(width: 4),
                          Text('Reports', style: TextStyle(fontSize: 10)),
                          SizedBox(width: 8),
                          Text(
                            '© OpenStreetMap',
                            style: TextStyle(
                              fontSize: 9,
                              color: Color(0xFF667085),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ],
    ),
  );
}

class ChatConversationScreen extends StatefulWidget {
  const ChatConversationScreen({
    super.key,
    required this.conversationId,
    required this.peerId,
    required this.peerName,
  });
  final String conversationId, peerId, peerName;
  @override
  State<ChatConversationScreen> createState() => _ChatConversationScreenState();
}

class _ChatConversationScreenState extends State<ChatConversationScreen> {
  final controller = TextEditingController();
  final crypto = ChatCrypto(api);
  late Future<void> setup;
  late Future<List<dynamic>> messages;
  String? peerKey, myId, error;
  bool sending = false;
  String? _pendingMessageRequestId;
  String? _pendingMessageText;
  String? _pendingEncryptedMessage;
  static const Uuid _messageUuid = Uuid();
  final DurableActionQueue _actionQueue = DurableActionQueue();
  bool muted = false;
  bool changingMute = false;
  bool loadingOlder = false;
  String? olderCursor;
  bool hasOlderMessages = true;
  final ScrollController _messageScroll = ScrollController();
  StreamSubscription<Map<String, dynamic>>? _realtimeSub;
  @override
  void initState() {
    super.initState();
    setup = _setup();
    messages = Future.value([]);
    unawaited(_restorePendingMessage());
    _messageScroll.addListener(_onMessageScroll);
    _realtimeSub = realtime.events.listen((event) {
      final conversationId = event['conversationId']?.toString();
      final messageId = event['messageId']?.toString();
      if (conversationId == widget.conversationId && mounted) {
        if (messageId != null &&
            messageId.isNotEmpty &&
            event['type'] != 'message_read') {
          realtime.acknowledge(messageId, read: true);
        }
        unawaited(_refreshLatestMessages());
      }
    });
  }

  Future<void> _setup() async {
    try {
      await crypto.ensureRegistered();
      final profile = await api.get('/users/me');
      if (profile is Map) myId = profile['id']?.toString();
      final muteState = await api.get(
        '/chat/conversations/${widget.conversationId}/mute',
      );
      if (muteState is Map) muted = muteState['muted'] == true;
      final keys = await api.get(
        '/users/keys/${widget.peerId}?limit=100&offset=0',
      );
      if (keys is List) {
        for (final k in keys) {
          if (k is Map &&
              k['algorithm'] == 'X25519-HKDF-SHA256-AES256GCM-v1' &&
              k['publicKey'] is String) {
            peerKey = k['publicKey'] as String;
            break;
          }
        }
      }
      if (peerKey == null)
        throw const ApiException(
          'This person has not registered an encryption key yet. Ask them to update and open FixMyIndia.',
        );
      await _load();
    } catch (e) {
      error = e.toString();
    }
  }

  Future<void> _load() async {
    final data = await api.get(
      '/chat/conversations/${widget.conversationId}/messages?limit=100&cursor=latest',
    );
    final rows = data is Map && data['messages'] is List
        ? List<dynamic>.from(data['messages'] as List)
        : data is List
        ? data
        : <dynamic>[];
    olderCursor = data is Map ? data['nextCursor']?.toString() : null;
    hasOlderMessages = olderCursor != null && olderCursor!.isNotEmpty;
    // Opening a conversation means every already-loaded incoming message has
    // been seen, not just messages that arrive while this screen is open.
    for (final row in rows) {
      if (row is! Map || row['senderId']?.toString() == myId) continue;
      final id = row['id']?.toString();
      if (id != null && id.isNotEmpty) realtime.acknowledge(id, read: true);
    }
    messages = Future.value(rows);
  }

  Future<void> _refreshLatestMessages() async {
    try {
      final data = await api.get(
        '/chat/conversations/${widget.conversationId}/messages?limit=100&cursor=latest',
      );
      if (!mounted) return;
      final latest = data is Map && data['messages'] is List
          ? List<dynamic>.from(data['messages'] as List)
          : data is List
          ? data
          : <dynamic>[];
      final current = await messages;
      final byId = <String, dynamic>{};
      for (final row in current) {
        if (row is Map && row['id'] != null) byId[row['id'].toString()] = row;
      }
      for (final row in latest) {
        if (row is Map && row['id'] != null) {
          byId[row['id'].toString()] = row;
          if (row['senderId']?.toString() != myId) {
            realtime.acknowledge(row['id'].toString(), read: true);
          }
        }
      }
      final merged = byId.values.toList()
        ..sort((a, b) {
          final at =
              DateTime.tryParse(a['createdAt']?.toString() ?? '') ??
              DateTime(1970);
          final bt =
              DateTime.tryParse(b['createdAt']?.toString() ?? '') ??
              DateTime(1970);
          final byTime = at.compareTo(bt);
          return byTime != 0
              ? byTime
              : (a['id']?.toString() ?? '').compareTo(
                  b['id']?.toString() ?? '',
                );
        });
      if (data is Map && current.isEmpty) {
        olderCursor = data['nextCursor']?.toString();
        hasOlderMessages = olderCursor != null && olderCursor!.isNotEmpty;
      }
      if (merged.length != current.length || latest.isNotEmpty) {
        final wasNearBottom =
            _messageScroll.hasClients &&
            _messageScroll.position.maxScrollExtent -
                    _messageScroll.position.pixels <
                120;
        setState(() => messages = Future.value(merged));
        if (wasNearBottom) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (_messageScroll.hasClients && mounted) {
              _messageScroll.jumpTo(_messageScroll.position.maxScrollExtent);
            }
          });
        }
      }
    } catch (_) {
      // Keep the already-rendered conversation available during transient
      // network failures; a later realtime event or explicit send retries.
    }
  }

  void _onMessageScroll() {
    if (_messageScroll.hasClients && _messageScroll.position.pixels <= 80) {
      unawaited(_loadOlderMessages());
    }
  }

  Future<void> _loadOlderMessages() async {
    final cursor = olderCursor;
    if (loadingOlder || !hasOlderMessages || cursor == null || cursor.isEmpty)
      return;
    loadingOlder = true;
    try {
      final data = await api.get(
        '/chat/conversations/${widget.conversationId}/messages?limit=100&cursor=${Uri.encodeQueryComponent(cursor)}',
      );
      if (!mounted || data is! Map || data['messages'] is! List) return;
      final older = List<dynamic>.from(data['messages'] as List);
      final current = await messages;
      final known = current
          .whereType<Map>()
          .map((m) => m['id']?.toString())
          .toSet();
      final unique = older
          .where((m) => m is Map && !known.contains(m['id']?.toString()))
          .toList();
      for (final row in unique) {
        if (row is! Map || row['senderId']?.toString() == myId) continue;
        final id = row['id']?.toString();
        if (id != null && id.isNotEmpty) realtime.acknowledge(id, read: true);
      }
      olderCursor = data['nextCursor']?.toString();
      hasOlderMessages = olderCursor != null && olderCursor!.isNotEmpty;
      if (unique.isNotEmpty) {
        final previousExtent = _messageScroll.hasClients
            ? _messageScroll.position.maxScrollExtent
            : 0.0;
        setState(() => messages = Future.value([...unique, ...current]));
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!_messageScroll.hasClients || !mounted) return;
          final addedExtent =
              _messageScroll.position.maxScrollExtent - previousExtent;
          _messageScroll.jumpTo(
            (_messageScroll.position.pixels + addedExtent).clamp(
              0.0,
              _messageScroll.position.maxScrollExtent,
            ),
          );
        });
      }
    } catch (e) {
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not load older messages: $e')),
        );
    } finally {
      loadingOlder = false;
    }
  }

  Future<void> _toggleMute() async {
    if (changingMute) return;
    setState(() => changingMute = true);
    try {
      if (muted) {
        await api.delete('/chat/conversations/${widget.conversationId}/mute');
      } else {
        await api.post(
          '/chat/conversations/${widget.conversationId}/mute',
          const {},
        );
      }
      if (mounted) setState(() => muted = !muted);
    } catch (e) {
      if (mounted)
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(e.toString())));
    } finally {
      if (mounted) setState(() => changingMute = false);
    }
  }

  Future<void> _restorePendingMessage() async {
    await setup;
    if (myId == null || peerKey == null) return;
    final scope = 'chat:$myId:${widget.conversationId}';
    final reconciled = await PendingActionReconciler(_actionQueue).reconcile(
      scope: scope,
      kind: 'text-message',
      isCommitted: (requestId) async {
        final result = await api.get(
          '/chat/conversations/${widget.conversationId}/messages/submissions/${Uri.encodeComponent(requestId)}',
        );
        return result is Map && result['committed'] == true;
      },
    );
    if (reconciled) {
      await _refreshLatestMessages();
      return;
    }
    final action = await _actionQueue.find(
      scope: scope,
      kind: 'text-message',
    );
    if (!mounted || action == null || action['payload'] is! Map) return;
    final payload = Map<String, dynamic>.from(action['payload'] as Map);
    final requestId = action['requestId']?.toString();
    final ciphertext = payload['ciphertext']?.toString();
    if (requestId == null || ciphertext == null) return;
    final draftText = await crypto.decrypt(
      widget.conversationId,
      peerKey!,
      ciphertext,
    );
    if (!mounted) return;
    setState(() {
      _pendingMessageRequestId = requestId;
      _pendingMessageText = draftText;
      _pendingEncryptedMessage = ciphertext;
      controller.text = draftText;
    });
  }

  Future<void> _send() async {
    final text = controller.text.trim();
    if (text.isEmpty || sending || peerKey == null) return;
    if (_pendingMessageRequestId != null && _pendingMessageText != text) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Retry or clear the pending message before composing another.',
          ),
        ),
      );
      return;
    }
    if (_pendingMessageRequestId == null) {
      _pendingMessageRequestId = _messageUuid.v4();
      _pendingMessageText = text;
      _pendingEncryptedMessage = await crypto.encrypt(
        widget.conversationId,
        peerKey!,
        text,
      );
      await _actionQueue.put(
        requestId: _pendingMessageRequestId!,
        scope: 'chat:$myId:${widget.conversationId}',
        kind: 'text-message',
        payload: {'ciphertext': _pendingEncryptedMessage},
      );
    }
    setState(() => sending = true);
    try {
      await api.post('/chat/conversations/${widget.conversationId}/messages', {
        'type': 'text',
        'ciphertext': _pendingEncryptedMessage,
        'clientRequestId': _pendingMessageRequestId,
      });
      await _actionQueue.remove(_pendingMessageRequestId!);
      _pendingMessageRequestId = null;
      _pendingMessageText = null;
      _pendingEncryptedMessage = null;
      controller.clear();
      await _refreshLatestMessages();
    } catch (e) {
      if (mounted)
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(e.toString())));
    } finally {
      if (mounted) setState(() => sending = false);
    }
  }

  Future<String> _messageText(Map<String, dynamic> m) async {
    final sender = m['senderId']?.toString();
    final key = sender == myId ? await crypto.myPublicKey : peerKey;
    if (key == null) return '[Encryption key unavailable]';
    try {
      return await crypto.decrypt(
        widget.conversationId,
        key,
        m['ciphertext'] as String,
      );
    } catch (_) {
      return '[Unable to decrypt this message]';
    }
  }

  @override
  void dispose() {
    _realtimeSub?.cancel();
    _messageScroll.removeListener(_onMessageScroll);
    _messageScroll.dispose();
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: const Color(0xFFF1F7F3),
    appBar: AppBar(
      title: Text(
        widget.peerName,
        style: const TextStyle(color: ink, fontWeight: FontWeight.w800),
      ),
      backgroundColor: const Color(0xFFF1F7F3),
      iconTheme: const IconThemeData(color: ink),
      actions: [
        IconButton(
          tooltip: muted ? 'Unmute conversation' : 'Mute conversation',
          onPressed: changingMute ? null : _toggleMute,
          icon: Icon(
            muted
                ? Icons.notifications_off_outlined
                : Icons.notifications_active_outlined,
            color: green,
          ),
        ),
      ],
    ),
    body: FutureBuilder<void>(
      future: setup,
      builder: (context, s) {
        if (s.connectionState == ConnectionState.waiting)
          return const Center(child: CircularProgressIndicator(color: green));
        if (error != null)
          return Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Text(
                error!,
                textAlign: TextAlign.center,
                style: const TextStyle(color: ink),
              ),
            ),
          );
        return Column(
          children: [
            Expanded(
              child: FutureBuilder<List<dynamic>>(
                future: messages,
                builder: (context, s) {
                  if (s.connectionState == ConnectionState.waiting)
                    return const Center(
                      child: CircularProgressIndicator(color: green),
                    );
                  final rows = s.data ?? [];
                  if (rows.isEmpty)
                    return const MessageState(
                      icon: Icons.lock_outline,
                      title: 'Private conversation',
                      message: 'Messages are encrypted on your device before they leave it.',
                    );
                  return ListView.builder(
                    controller: _messageScroll,
                    reverse: false,
                    padding: const EdgeInsets.all(14),
                    itemCount: rows.length,
                    itemBuilder: (context, i) {
                      final m = rows[i] is Map
                          ? Map<String, dynamic>.from(rows[i] as Map)
                          : <String, dynamic>{};
                      return FutureBuilder<String>(
                        future: _messageText(m),
                        builder: (context, t) => Align(
                          alignment: m['senderId'] == myId
                              ? Alignment.centerRight
                              : Alignment.centerLeft,
                          child: Container(
                            margin: const EdgeInsets.symmetric(vertical: 4),
                            padding: const EdgeInsets.all(12),
                            constraints: const BoxConstraints(maxWidth: 300),
                            decoration: BoxDecoration(
                              color: m['senderId'] == myId
                                  ? const Color(0xFFD8F2E5)
                                  : Colors.white,
                              borderRadius: BorderRadius.circular(16),
                            ),
                            child: Text(
                              t.data ?? 'Decrypting…',
                              style: const TextStyle(color: ink),
                            ),
                          ),
                        ),
                      );
                    },
                  );
                },
              ),
            ),
            SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
                child: Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: controller,
                        minLines: 1,
                        maxLines: 4,
                        decoration: InputDecoration(
                          hintText: 'Message securely',
                          filled: true,
                          fillColor: Colors.white,
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(22),
                            borderSide: BorderSide.none,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    IconButton.filled(
                      onPressed: sending ? null : _send,
                      style: IconButton.styleFrom(backgroundColor: green),
                      icon: sending
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.white,
                              ),
                            )
                          : const Icon(Icons.send, color: Colors.white),
                    ),
                  ],
                ),
              ),
            ),
          ],
        );
      },
    ),
  );
}

class InboxScreen extends StatefulWidget {
  const InboxScreen({super.key, required this.onNotificationsChanged});
  final VoidCallback onNotificationsChanged;
  @override
  State<InboxScreen> createState() => _InboxScreenState();
}

class _InboxScreenState extends State<InboxScreen>
    with SingleTickerProviderStateMixin {
  late final TabController tabs = TabController(length: 2, vsync: this);
  late Future<dynamic> conversations;
  late Future<dynamic> notifications;
  StreamSubscription<Map<String, dynamic>>? _realtimeSub;
  @override
  void initState() {
    super.initState();
    refresh();
    _realtimeSub = realtime.events.listen((event) {
      final messageId = event['messageId']?.toString();
      if (messageId != null &&
          messageId.isNotEmpty &&
          event['type'] != 'message_read') {
        realtime.acknowledge(messageId);
      }
      if (mounted) setState(refresh);
    });
  }

  void refresh() {
    conversations = api.get('/chat/conversations');
    notifications = _loadNotifications();
  }

  Future<dynamic> _loadNotifications() async {
    try {
      return await api.get('/notifications?limit=50&offset=0');
    } catch (_) {
      final store = await DeltaSyncStore.forCurrentAccount();
      final cached = await store?.readRows('notifications') ?? [];
      if (cached.isNotEmpty) return cached;
      rethrow;
    }
  }

  Future<void> markAllRead() async {
    try {
      await api.markNotificationsRead();
      if (mounted) {
        setState(refresh);
        widget.onNotificationsChanged();
      }
    } catch (e) {
      if (mounted)
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(e.toString())));
    }
  }

  @override
  void dispose() {
    _realtimeSub?.cancel();
    tabs.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SafeArea(
    child: Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 12, 8),
          child: Row(
            children: [
              const Expanded(
                child: Text(
                  'Inbox',
                  style: TextStyle(
                    color: ink,
                    fontSize: 26,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ),
              IconButton(
                tooltip: 'Mark all notifications as read',
                onPressed: markAllRead,
                icon: const Icon(Icons.done_all_rounded, color: green),
              ),
              IconButton(
                tooltip: 'Refresh inbox',
                onPressed: () => setState(refresh),
                icon: const Icon(Icons.refresh_rounded, color: ink),
              ),
            ],
          ),
        ),
        TabBar(
          controller: tabs,
          labelColor: green,
          tabs: const [
            Tab(text: 'Messages'),
            Tab(text: 'Notifications'),
          ],
        ),
        Expanded(
          child: TabBarView(
            controller: tabs,
            children: [
              FutureBuilder<dynamic>(
                future: conversations,
                builder: (context, s) {
                  if (s.connectionState == ConnectionState.waiting)
                    return const Center(
                      child: CircularProgressIndicator(color: green),
                    );
                  if (s.hasError)
                    return Center(
                      child: Text('Messages unavailable: ${s.error}'),
                    );
                  final list = s.data is List ? s.data as List : [];
                  if (list.isEmpty)
                    return const MessageState(
                      icon: Icons.forum_outlined,
                      title: 'Your conversations',
                      message: 'When you connect with neighbours, your messages will appear here.',
                    );
                  return ListView.builder(
                    itemCount: list.length,
                    itemBuilder: (context, i) {
                      final c = list[i] is Map
                          ? Map<String, dynamic>.from(list[i] as Map)
                          : <String, dynamic>{};
                      final peer = c['otherUser'];
                      return ListTile(
                        leading: const CircleAvatar(child: Icon(Icons.person)),
                        title: Text(
                          (peer is Map ? peer['displayName'] : null)
                                  ?.toString() ??
                              'Conversation',
                        ),
                        subtitle: const Text('End-to-end encrypted chat'),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: () {
                          if (peer is! Map ||
                              peer['id'] is! String ||
                              c['id'] == null)
                            return;
                          Navigator.of(context).push(
                            MaterialPageRoute(
                              builder: (_) => ChatConversationScreen(
                                conversationId: c['id'].toString(),
                                peerId: peer['id'] as String,
                                peerName: (peer['displayName'] ?? 'Neighbour')
                                    .toString(),
                              ),
                            ),
                          );
                        },
                      );
                    },
                  );
                },
              ),
              FutureBuilder<dynamic>(
                future: notifications,
                builder: (context, s) {
                  if (s.connectionState == ConnectionState.waiting)
                    return const Center(
                      child: CircularProgressIndicator(color: green),
                    );
                  if (s.hasError)
                    return Center(
                      child: Text('Notifications unavailable: ${s.error}'),
                    );
                  final list = s.data is List ? s.data as List : [];
                  if (list.isEmpty)
                    return const MessageState(
                      icon: Icons.notifications_none,
                      title: 'All caught up',
                      message: 'Likes, comments, follows and community activity will appear here.',
                    );
                  return ListView.builder(
                    itemCount: list.length,
                    itemBuilder: (context, i) {
                      final n = list[i] is Map
                          ? Map<String, dynamic>.from(list[i] as Map)
                          : <String, dynamic>{};
                      return ListTile(
                        leading: const Icon(
                          Icons.notifications_active_outlined,
                          color: green,
                        ),
                        title: Text(
                          (n['title'] ?? n['type'] ?? 'Activity').toString(),
                        ),
                        subtitle: Text(
                          (n['body'] ?? n['message'] ?? 'New activity')
                              .toString(),
                        ),
                        trailing: n['isRead'] == true
                            ? null
                            : const Icon(Icons.circle, color: green, size: 9),
                        onTap: () async {
                          if (n['id'] is String && n['isRead'] != true) {
                            try {
                              await api.post('/notifications/mark-read', {
                                'ids': [n['id']],
                              });
                              if (mounted) {
                                setState(refresh);
                                widget.onNotificationsChanged();
                              }
                            } catch (e) {
                              if (context.mounted) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(content: Text(e.toString())),
                                );
                                return;
                              }
                            }
                          }
                          if (!context.mounted) return;
                          if (n['type'] == 'initiative_contribution_claim') {
                            await Navigator.of(context).push(
                              MaterialPageRoute(
                                builder: (_) =>
                                    const IncomingContributionClaimsScreen(),
                              ),
                            );
                          } else if (n['type'] ==
                              'initiative_contribution_response') {
                            final data = n['data'] is Map
                                ? Map<String, dynamic>.from(n['data'] as Map)
                                : <String, dynamic>{};
                            final initiativeId = data['initiativeId']
                                ?.toString();
                            if (initiativeId != null &&
                                initiativeId.isNotEmpty) {
                              await Navigator.of(context).push(
                                MaterialPageRoute(
                                  builder: (_) =>
                                      InitiativeDetailManagementScreen(
                                        initiativeId: initiativeId,
                                      ),
                                ),
                              );
                            }
                          }
                        },
                      );
                    },
                  );
                },
              ),
            ],
          ),
        ),
      ],
    ),
  );
}

class ReportsMap extends StatefulWidget {
  const ReportsMap({super.key, this.stateName, this.districtName});
  final String? stateName;
  final String? districtName;
  @override
  State<ReportsMap> createState() => _ReportsMapState();
}

class _ReportsMapState extends State<ReportsMap> {
  late Future<List<dynamic>> _reports;
  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant ReportsMap oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.stateName != widget.stateName ||
        oldWidget.districtName != widget.districtName)
      _load();
  }

  void _load() {
    _reports = api.fetchPosts(
      state: widget.stateName,
      district: widget.districtName,
      loadAllPages: true,
    );
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<List<dynamic>>(
    future: _reports,
    builder: (context, snapshot) {
      final points = (snapshot.data ?? [])
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .where((e) => e['lat'] is num && e['lng'] is num)
          .toList();
      final center = points.isNotEmpty
          ? LatLng(
              (points.first['lat'] as num).toDouble(),
              (points.first['lng'] as num).toDouble(),
            )
          : const LatLng(18.5204, 73.8567);
      return Container(
        height: 230,
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: const Color(0xFFE1E9E3)),
        ),
        clipBehavior: Clip.antiAlias,
        child: Stack(
          children: [
            FlutterMap(
              options: MapOptions(
                initialCenter: center,
                initialZoom: points.isEmpty ? 10 : 12,
              ),
              children: [
                TileLayer(
                  urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                  userAgentPackageName: 'in.fixmyindia.fixmyindia_mobile',
                ),
                MarkerLayer(
                  markers: points
                      .map(
                        (p) => Marker(
                          point: LatLng(
                            (p['lat'] as num).toDouble(),
                            (p['lng'] as num).toDouble(),
                          ),
                          width: 38,
                          height: 38,
                          child: const Icon(
                            Icons.location_on,
                            color: green,
                            size: 34,
                          ),
                        ),
                      )
                      .toList(),
                ),
              ],
            ),
            Positioned(
              left: 12,
              top: 12,
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 11,
                  vertical: 7,
                ),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(10),
                  boxShadow: const [
                    BoxShadow(color: Color(0x22000000), blurRadius: 8),
                  ],
                ),
                child: Text(
                  '${points.length} community locations',
                  style: const TextStyle(
                    color: ink,
                    fontWeight: FontWeight.w800,
                    fontSize: 11,
                  ),
                ),
              ),
            ),
            const Positioned(
              right: 4,
              bottom: 2,
              child: Text(
                '© OpenStreetMap contributors',
                style: TextStyle(
                  color: ink,
                  fontSize: 8,
                  backgroundColor: Colors.white,
                ),
              ),
            ),
            if (snapshot.hasError)
              const Positioned(
                bottom: 8,
                left: 10,
                child: Text(
                  'Map reports unavailable',
                  style: TextStyle(color: ink, fontSize: 11),
                ),
              ),
          ],
        ),
      );
    },
  );
}

class IssueCard extends StatelessWidget {
  const IssueCard({super.key, required this.post});
  final Map<String, dynamic> post;

  @override
  Widget build(BuildContext context) {
    final description = (post['description'] ?? 'Community report').toString();
    final category = (post['category'] ?? 'Local issue').toString();
    final district = (post['district'] ?? '').toString();
    final state = (post['state'] ?? '').toString();
    final location = [
      district,
      state,
    ].where((v) => v.isNotEmpty && v != 'Unknown').join(', ');
    final imagePath = (post['imageUrl'] ?? '').toString();
    final user = post['user'];
    final author = user is Map
        ? (user['displayName'] ?? user['username'] ?? 'Community member')
              .toString()
        : 'Community member';
    final counts = post['_count'];
    final comments = counts is Map ? (counts['comments'] ?? 0).toString() : '0';
    final created = DateTime.tryParse((post['createdAt'] ?? '').toString());

    return Card(
      margin: const EdgeInsets.fromLTRB(4, 6, 4, 10),
      color: Colors.white,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: const BorderSide(color: Color(0xFFE7ECE8)),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (imagePath.isNotEmpty)
            Image.network(
              ApiService.baseUrl +
                  (imagePath.startsWith('/') ? imagePath : '/$imagePath'),
              height: 190,
              width: double.infinity,
              fit: BoxFit.cover,
              errorBuilder: (context, error, stackTrace) =>
                  const SizedBox(height: 8),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 15, 16, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xFFE6F4EC),
                        borderRadius: BorderRadius.circular(30),
                      ),
                      child: Text(
                        category,
                        style: const TextStyle(
                          color: green,
                          fontSize: 11,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                    const Spacer(),
                    if (created != null)
                      Text(
                        DateFormat('d MMM').format(created),
                        style: const TextStyle(
                          color: Color(0xFF98A2B3),
                          fontSize: 11,
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 10),
                Text(
                  description,
                  style: const TextStyle(
                    color: ink,
                    fontSize: 15,
                    height: 1.45,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 13),
                Row(
                  children: [
                    const Icon(
                      Icons.person_outline,
                      size: 15,
                      color: Color(0xFF98A2B3),
                    ),
                    const SizedBox(width: 5),
                    Expanded(
                      child: InkWell(
                        onTap: user is Map && user['id'] is String
                            ? () => Navigator.of(context).push(
                                MaterialPageRoute(
                                  builder: (_) => PublicProfileScreen(
                                    userId: user['id'] as String,
                                  ),
                                ),
                              )
                            : null,
                        child: Text(
                          author,
                          style: const TextStyle(
                            color: Color(0xFF667085),
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ),
                    if (location.isNotEmpty) ...[
                      const Icon(
                        Icons.place_outlined,
                        size: 14,
                        color: Color(0xFF98A2B3),
                      ),
                      const SizedBox(width: 3),
                      Flexible(
                        child: Text(
                          location,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Color(0xFF667085),
                            fontSize: 11,
                          ),
                        ),
                      ),
                    ],
                    const SizedBox(width: 10),
                    const Icon(
                      Icons.mode_comment_outlined,
                      size: 14,
                      color: Color(0xFF98A2B3),
                    ),
                    const SizedBox(width: 4),
                    Text(
                      comments,
                      style: const TextStyle(
                        color: Color(0xFF667085),
                        fontSize: 11,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    TextButton.icon(
                      onPressed: post['id'] is! String
                          ? null
                          : () async {
                              try {
                                await api.post('/votes/${post['id']}', {
                                  'vote': 1,
                                });
                                if (context.mounted)
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    const SnackBar(
                                      content: Text('You supported this issue'),
                                    ),
                                  );
                              } catch (e) {
                                if (context.mounted)
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(content: Text(e.toString())),
                                  );
                              }
                            },
                      icon: const Icon(Icons.thumb_up_alt_outlined, size: 17),
                      label: const Text('Support'),
                    ),
                    const SizedBox(width: 8),
                    TextButton.icon(
                      onPressed: post['id'] is! String
                          ? null
                          : () => showModalBottomSheet<void>(
                              context: context,
                              isScrollControlled: true,
                              builder: (_) =>
                                  CommentsSheet(postId: post['id'] as String),
                            ),
                      icon: const Icon(Icons.mode_comment_outlined, size: 17),
                      label: Text('Comment · $comments'),
                    ),
                    const SizedBox(width: 2),
                    TextButton.icon(
                      onPressed: post['id'] is! String
                          ? null
                          : () => Navigator.of(context).push(
                              MaterialPageRoute(
                                builder: (_) =>
                                    GovernmentCaseScreen(post: post),
                              ),
                            ),
                      icon: const Icon(
                        Icons.account_balance_outlined,
                        size: 17,
                      ),
                      label: const Text('Govt. status'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class CommentsSheet extends StatefulWidget {
  const CommentsSheet({super.key, required this.postId});
  final String postId;
  @override
  State<CommentsSheet> createState() => _CommentsSheetState();
}

class _CommentsSheetState extends State<CommentsSheet> {
  final text = TextEditingController();
  late Future<dynamic> comments;
  bool sending = false;
  String? _pendingRequestId;
  String? _pendingRequestText;
  static const Uuid _commentUuid = Uuid();
  final DurableActionQueue _actionQueue = DurableActionQueue();
  String? _commentOwnerId;
  late Future<void> _identityReady;

  @override
  void initState() {
    super.initState();
    comments = _loadComments();
    _identityReady = _restorePendingComment();
  }

  @override
  void dispose() {
    text.dispose();
    super.dispose();
  }

  Future<dynamic> _loadComments() async {
    try {
      return await api.get(
        '/comments/post/${widget.postId}?limit=100&offset=0',
      );
    } catch (_) {
      final store = await DeltaSyncStore.forCurrentAccount();
      final cached = await store?.readCommentsForPost(widget.postId) ?? [];
      if (cached.isNotEmpty) return cached;
      rethrow;
    }
  }

  Future<void> _restorePendingComment() async {
    final profile = await api.get('/users/me');
    if (profile is! Map || profile['id'] == null) return;
    _commentOwnerId = profile['id'].toString();
    final scope = 'comment:$_commentOwnerId:${widget.postId}';
    final reconciled = await PendingActionReconciler(_actionQueue).reconcile(
      scope: scope,
      kind: 'comment',
      isCommitted: (requestId) async {
        final result = await api.get(
          '/comments/submissions/${Uri.encodeComponent(requestId)}',
        );
        return result is Map && result['committed'] == true;
      },
    );
    if (reconciled) {
      if (mounted) setState(() => comments = _loadComments());
      return;
    }
    final action = await _actionQueue.find(
      scope: scope,
      kind: 'comment',
    );
    if (!mounted || action == null || action['payload'] is! Map) return;
    final payload = Map<String, dynamic>.from(action['payload'] as Map);
    final requestId = action['requestId']?.toString();
    final draftText = payload['text']?.toString();
    if (requestId == null || draftText == null) return;
    setState(() {
      _pendingRequestId = requestId;
      _pendingRequestText = draftText;
      text.text = draftText;
    });
  }

  Future<void> send() async {
    await _identityReady;
    final value = text.text.trim();
    if (value.length < 2 || sending || _commentOwnerId == null) return;
    if (_pendingRequestId != null && _pendingRequestText != value) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Retry or clear the pending comment before composing another.',
          ),
        ),
      );
      return;
    }
    if (_pendingRequestId == null) {
      _pendingRequestId = _commentUuid.v4();
      _pendingRequestText = value;
      await _actionQueue.put(
        requestId: _pendingRequestId!,
        scope: 'comment:$_commentOwnerId:${widget.postId}',
        kind: 'comment',
        payload: {'text': value},
      );
    }
    setState(() => sending = true);
    try {
      await api.post('/comments/${widget.postId}', {
        'text': value,
        'clientRequestId': _pendingRequestId,
      });
      await _actionQueue.remove(_pendingRequestId!);
      _pendingRequestId = null;
      _pendingRequestText = null;
      text.clear();
      setState(() => comments = _loadComments());
    } catch (e) {
      if (mounted)
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(e.toString())));
    } finally {
      if (mounted) setState(() => sending = false);
    }
  }

  @override
  Widget build(BuildContext context) => SafeArea(
    child: SizedBox(
      height: MediaQuery.sizeOf(context).height * .75,
      child: Column(
        children: [
          const Padding(
            padding: EdgeInsets.all(18),
            child: Text(
              'Comments',
              style: TextStyle(
                color: ink,
                fontSize: 20,
                fontWeight: FontWeight.w900,
              ),
            ),
          ),
          Expanded(
            child: FutureBuilder<dynamic>(
              future: comments,
              builder: (context, s) {
                if (s.connectionState == ConnectionState.waiting)
                  return const Center(
                    child: CircularProgressIndicator(color: green),
                  );
                final rows = s.data is List ? s.data as List : [];
                if (rows.isEmpty)
                  return const Center(
                    child: Text('No comments yet. Start the conversation.'),
                  );
                return ListView.builder(
                  itemCount: rows.length,
                  itemBuilder: (context, i) {
                    final c = rows[i] is Map
                        ? Map<String, dynamic>.from(rows[i] as Map)
                        : <String, dynamic>{};
                    final user = c['user'];
                    return ListTile(
                      leading: const CircleAvatar(child: Icon(Icons.person)),
                      title: Text(
                        (user is Map
                                    ? (user['displayName'] ?? user['username'])
                                    : null)
                                ?.toString() ??
                            'Neighbour',
                      ),
                      subtitle: Text((c['text'] ?? '').toString()),
                    );
                  },
                );
              },
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: text,
                    decoration: const InputDecoration(
                      hintText: 'Write a comment',
                    ),
                  ),
                ),
                IconButton(
                  onPressed: sending ? null : send,
                  icon: const Icon(Icons.send, color: green),
                ),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}

class ReportScreen extends StatefulWidget {
  const ReportScreen({
    super.key,
    required this.onSubmitted,
    this.voiceTranscript,
    this.voiceSubmissionId,
  });
  final VoidCallback onSubmitted;
  final String? voiceTranscript;
  final String? voiceSubmissionId;
  @override
  State<ReportScreen> createState() => _ReportScreenState();
}

class _ReportScreenState extends State<ReportScreen> {
  final formKey = GlobalKey<FormState>();
  final category = TextEditingController();
  final description = TextEditingController();
  String capturedState = '';
  String capturedDistrict = '';
  final picker = ImagePicker();
  final ReportDraftStore _draftStore = ReportDraftStore();
  static const Uuid _uuid = Uuid();
  String _clientRequestId = '';
  File? image;
  String? _uploadedImagePath;
  String? _draftVoiceSubmissionId;
  bool _draftAvailable = false;
  bool _draftSubmissionPending = false;
  bool _draftBusy = false;
  Position? capturedPosition;
  bool anonymous = true;
  bool busy = false;
  String? error;

  @override
  void initState() {
    super.initState();
    if (widget.voiceTranscript != null) {
      description.text = widget.voiceTranscript!;
    }
    _draftVoiceSubmissionId = widget.voiceSubmissionId;
    _clientRequestId = _uuid.v4();
    _loadReportDefaults();
    _checkSavedDraft();
  }

  Future<void> _checkSavedDraft() async {
    final draft = await _draftStore.load();
    if (mounted) {
      setState(() {
        _draftAvailable = draft != null;
        _draftSubmissionPending = draft?.submissionPending ?? false;
      });
    }
  }

  Future<void> _saveDraft() async {
    if (image == null || capturedPosition == null) {
      setState(
        () =>
            error = 'Take an issue photo with location before saving a draft.',
      );
      return;
    }
    setState(() {
      _draftBusy = true;
      error = null;
    });
    try {
      await _draftStore.save(
        category: category.text.trim(),
        description: description.text.trim(),
        image: image!,
        latitude: capturedPosition!.latitude,
        longitude: capturedPosition!.longitude,
        state: capturedState,
        district: capturedDistrict,
        anonymous: anonymous,
        clientRequestId: _clientRequestId,
        voiceSubmissionId: _draftVoiceSubmissionId,
        uploadedPublicPath: _uploadedImagePath,
      );
      if (!mounted) return;
      setState(() {
        _draftAvailable = true;
        _draftSubmissionPending = false;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Report draft saved securely on this device.'),
        ),
      );
    } catch (e) {
      if (mounted) setState(() => error = 'Could not save the draft: $e');
    } finally {
      if (mounted) setState(() => _draftBusy = false);
    }
  }

  Future<void> _restoreDraft() async {
    setState(() => _draftBusy = true);
    try {
      final draft = await _draftStore.load();
      if (draft == null) {
        if (mounted) setState(() => _draftAvailable = false);
        return;
      }
      if (!mounted) return;
      category.text = draft.category;
      description.text = draft.description;
      setState(() {
        image = File(draft.imagePath);
        capturedPosition = Position(
          latitude: draft.latitude,
          longitude: draft.longitude,
          timestamp: DateTime.now(),
          accuracy: 0,
          altitude: 0,
          altitudeAccuracy: 0,
          heading: 0,
          headingAccuracy: 0,
          speed: 0,
          speedAccuracy: 0,
        );
        capturedState = draft.state;
        capturedDistrict = draft.district;
        anonymous = draft.anonymous;
        _draftVoiceSubmissionId = draft.voiceSubmissionId;
        _clientRequestId = draft.clientRequestId.isNotEmpty
            ? draft.clientRequestId
            : _uuid.v4();
        _uploadedImagePath = draft.uploadedPublicPath;
        _draftSubmissionPending = draft.submissionPending;
        _draftAvailable = false;
        error = null;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Saved report draft restored.')),
      );
    } catch (e) {
      if (mounted) setState(() => error = 'Could not restore the draft: $e');
    } finally {
      if (mounted) setState(() => _draftBusy = false);
    }
  }

  @override
  void didUpdateWidget(covariant ReportScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.voiceSubmissionId != null &&
        widget.voiceSubmissionId != oldWidget.voiceSubmissionId) {
      description.text = widget.voiceTranscript ?? '';
      _draftVoiceSubmissionId = widget.voiceSubmissionId;
      error = null;
    }
  }

  Future<void> _loadReportDefaults() async {
    try {
      final profile = await api.get('/users/me');
      if (mounted && profile is Map) {
        setState(() => anonymous = profile['defaultAnonymous'] == true);
      }
    } catch (_) {}
  }

  @override
  void dispose() {
    category.dispose();
    description.dispose();
    super.dispose();
  }

  Future<void> pickImage() async {
    setState(() => error = null);
    try {
      // Capture the location immediately before opening the camera so the
      // report's coordinates describe where the evidence was taken.
      final position = await getPosition();
      final picked = await picker.pickImage(
        source: ImageSource.camera,
        imageQuality: 82,
        maxWidth: 1800,
        preferredCameraDevice: CameraDevice.rear,
      );
      if (picked != null && mounted) {
        final marks = await Geocoding().placemarkFromCoordinates(
          position.latitude,
          position.longitude,
        );
        final place = marks.isNotEmpty ? marks.first : null;
        final city =
            place?.locality ??
            place?.subAdministrativeArea ??
            'Unknown location';
        final state = place?.administrativeArea ?? '';
        final bytes = await File(picked.path).readAsBytes();
        final decoded = img.decodeImage(bytes);
        if (decoded == null)
          throw const ApiException(
            'Could not process the captured photo. Please retake it.',
          );
        final line1 = 'FIXMYINDIA  •  $city, $state';
        final line2 =
            '${position.latitude.toStringAsFixed(5)}, ${position.longitude.toStringAsFixed(5)}  •  ${DateFormat('dd MMM yyyy, HH:mm').format(DateTime.now())}';
        final y = decoded.height - 76;
        img.fillRect(
          decoded,
          x1: 0,
          y1: y,
          x2: decoded.width - 1,
          y2: decoded.height - 1,
          color: img.ColorRgba8(0, 0, 0, 190),
        );
        img.drawString(
          decoded,
          line1,
          font: img.arial24,
          x: 18,
          y: y + 8,
          color: img.ColorRgb8(255, 255, 255),
        );
        img.drawString(
          decoded,
          line2,
          font: img.arial24,
          x: 18,
          y: y + 42,
          color: img.ColorRgb8(255, 255, 255),
        );
        final stamped = File(picked.path)
          ..writeAsBytesSync(img.encodeJpg(decoded, quality: 90));
        if (mounted)
          setState(() {
            image = stamped;
            // A newly captured photo must never reuse a previous upload path.
            _uploadedImagePath = null;
            capturedPosition = position;
            capturedState = state;
            capturedDistrict = city;
          });
      }
    } on ApiException catch (e) {
      if (mounted) setState(() => error = e.message);
    } catch (e) {
      if (mounted) setState(() => error = 'Could not capture the photo: $e');
    }
  }

  Future<Position> getPosition() async {
    if (!await Geolocator.isLocationServiceEnabled()) {
      throw const ApiException(
        'Turn on location services to attach the report location.',
      );
    }
    var permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
    }
    if (permission == LocationPermission.denied ||
        permission == LocationPermission.deniedForever) {
      throw const ApiException(
        'Location permission is needed to place this report.',
      );
    }
    return Geolocator.getCurrentPosition(
      locationSettings: const LocationSettings(accuracy: LocationAccuracy.high),
    );
  }

  Future<void> _completeSubmission() async {
    await _draftStore.clear();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Report submitted. Thank you for speaking up.'),
      ),
    );
    formKey.currentState!.reset();
    category.clear();
    description.clear();
    capturedState = '';
    capturedDistrict = '';
    setState(() {
      image = null;
      _uploadedImagePath = null;
      capturedPosition = null;
      anonymous = true;
      _draftAvailable = false;
      _draftSubmissionPending = false;
      _draftVoiceSubmissionId = null;
      _clientRequestId = _uuid.v4();
    });
    widget.onSubmitted();
  }

  Future<void> submit() async {
    if (!formKey.currentState!.validate()) return;
    if (image == null) {
      setState(
        () => error = 'Add a photo so the community can understand the issue.',
      );
      return;
    }
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final position = capturedPosition!;
      // Persist the explicit submit intent before the first network operation.
      // A restart or lost connection can then surface this as a pending action.
      await _draftStore.save(
        category: category.text.trim(),
        description: description.text.trim(),
        image: image!,
        latitude: position.latitude,
        longitude: position.longitude,
        state: capturedState,
        district: capturedDistrict,
        anonymous: anonymous,
        clientRequestId: _clientRequestId,
        submissionPending: true,
        voiceSubmissionId: _draftVoiceSubmissionId,
        uploadedPublicPath: _uploadedImagePath,
      );
      // Resolve an earlier ambiguous attempt before uploading evidence again.
      // This is especially important after restoring a saved draft on restart.
      final alreadySubmitted = await api.findIssueSubmission(_clientRequestId);
      if (alreadySubmitted != null) {
        await _completeSubmission();
        return;
      }
      // Preserve the successful upload path if post creation fails. A retry
      // then submits the same evidence instead of uploading duplicate files.
      final path = _uploadedImagePath ??= await api.uploadPublicImage(
        image!,
        uploadRequestId: _clientRequestId,
      );
      await _draftStore.save(
        category: category.text.trim(),
        description: description.text.trim(),
        image: image!,
        latitude: position.latitude,
        longitude: position.longitude,
        state: capturedState,
        district: capturedDistrict,
        anonymous: anonymous,
        clientRequestId: _clientRequestId,
        submissionPending: true,
        voiceSubmissionId: _draftVoiceSubmissionId,
        uploadedPublicPath: path,
      );
      await api.createIssue(
        imageUrl: path,
        description: description.text.trim(),
        category: category.text.trim(),
        latitude: position.latitude,
        longitude: position.longitude,
        state: capturedState,
        district: capturedDistrict,
        anonymous: anonymous,
        clientRequestId: _clientRequestId,
        voiceSubmissionId: _draftVoiceSubmissionId,
      );
      await _completeSubmission();
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(
        () => error = e.statusCode == 403
            ? 'Your account needs verified identity before it can publish reports. Complete KYC first.'
            : e.message,
      );
    } catch (e) {
      if (mounted) setState(() => error = 'Could not submit this report: $e');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => SafeArea(
    child: ListView(
      padding: const EdgeInsets.fromLTRB(20, 18, 20, 30),
      children: [
        const Text(
          'Raise an issue',
          style: TextStyle(
            color: ink,
            fontSize: 26,
            fontWeight: FontWeight.w900,
          ),
        ),
        const SizedBox(height: 6),
        const Text(
          'A clear photo and location help the right people act.',
          style: TextStyle(color: Color(0xFF667085)),
        ),
        const SizedBox(height: 20),
        GestureDetector(
          onTap: busy ? null : pickImage,
          child: Container(
            height: 185,
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: const Color(0xFFDCE6DF)),
            ),
            clipBehavior: Clip.antiAlias,
            child: image == null
                ? const Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(Icons.add_a_photo_outlined, size: 36, color: green),
                      SizedBox(height: 9),
                      Text(
                        'Take an issue photo',
                        style: TextStyle(
                          color: ink,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      SizedBox(height: 4),
                      Text(
                        'Camera capture required • GPS location attached',
                        style: TextStyle(
                          color: Color(0xFF98A2B3),
                          fontSize: 12,
                        ),
                      ),
                    ],
                  )
                : Stack(
                    fit: StackFit.expand,
                    children: [
                      Image.file(image!, fit: BoxFit.cover),
                      Positioned(
                        right: 8,
                        top: 8,
                        child: CircleAvatar(
                          backgroundColor: Colors.black54,
                          child: IconButton(
                            onPressed: () => setState(() {
                              image = null;
                              capturedPosition = null;
                            }),
                            icon: const Icon(Icons.close, color: Colors.white),
                          ),
                        ),
                      ),
                    ],
                  ),
          ),
        ),
        if (image != null && capturedPosition != null)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Row(
              children: [
                const Icon(Icons.location_on_rounded, color: green, size: 17),
                const SizedBox(width: 5),
                Expanded(
                  child: Text(
                    'GPS evidence attached · ${capturedPosition!.latitude.toStringAsFixed(5)}, ${capturedPosition!.longitude.toStringAsFixed(5)}',
                    style: const TextStyle(
                      color: green,
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
          ),
        const SizedBox(height: 18),
        Form(
          key: formKey,
          child: Column(
            children: [
              TextFormField(
                controller: category,
                decoration: const InputDecoration(
                  labelText: 'Issue category',
                  hintText: 'Road damage, waste, water…',
                ),
                validator: (v) =>
                    v == null || v.trim().isEmpty ? 'Enter a category.' : null,
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: description,
                minLines: 3,
                maxLines: 5,
                maxLength: 2000,
                decoration: const InputDecoration(
                  labelText: 'What needs fixing?',
                  hintText: 'Describe the issue and who it affects.',
                ),
                validator: (v) => v == null || v.trim().length < 8
                    ? 'Add a little more detail.'
                    : null,
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        SwitchListTile(
          contentPadding: const EdgeInsets.symmetric(horizontal: 4),
          value: anonymous,
          activeThumbColor: green,
          onChanged: busy ? null : (value) => setState(() => anonymous = value),
          title: const Text(
            'Post anonymously',
            style: TextStyle(color: ink, fontWeight: FontWeight.w700),
          ),
          subtitle: const Text(
            'Your identity stays hidden in the public report.',
            style: TextStyle(fontSize: 12),
          ),
        ),
        if (error != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Text(
              error!,
              style: const TextStyle(color: Colors.red, fontSize: 13),
            ),
          ),
        if (error != null && error!.toLowerCase().contains('kyc'))
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: () => Navigator.of(context)
                  .push(MaterialPageRoute(builder: (_) => const KycScreen())),
              icon: const Icon(Icons.verified_user_outlined),
              label: const Text('Complete identity verification'),
            ),
          ),
        if (_draftAvailable)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: busy || _draftBusy ? null : _restoreDraft,
              icon: const Icon(Icons.restore_rounded),
              label: Text(
                _draftSubmissionPending
                    ? 'Resume pending report submission'
                    : 'Restore saved draft',
              ),
            ),
          ),
        OutlinedButton.icon(
          onPressed: busy || _draftBusy ? null : _saveDraft,
          icon: _draftBusy
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Icon(Icons.save_outlined),
          label: Text(
            _draftBusy ? 'Saving draft…' : 'Save draft on this device',
          ),
        ),
        const SizedBox(height: 8),
        ElevatedButton.icon(
          onPressed: busy ? null : submit,
          icon: busy
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: Colors.white,
                  ),
                )
              : const Icon(Icons.send_rounded),
          label: Text(busy ? 'Submitting report…' : 'Submit report'),
        ),
        const SizedBox(height: 10),
        const Text(
          'Publishing requires a verified account. Public images are sanitised to remove embedded location metadata.',
          textAlign: TextAlign.center,
          style: TextStyle(
            color: Color(0xFF98A2B3),
            fontSize: 11,
            height: 1.45,
          ),
        ),
      ],
    ),
  );
}

class PublicProfileScreen extends StatefulWidget {
  const PublicProfileScreen({super.key, required this.userId});
  final String userId;
  @override
  State<PublicProfileScreen> createState() => _PublicProfileScreenState();
}

class _PublicProfileScreenState extends State<PublicProfileScreen> {
  late Future<dynamic> profile;
  late Future<List<dynamic>> following;
  late Future<List<dynamic>> posts;
  bool busy = false;
  @override
  void initState() {
    super.initState();
    refresh();
  }

  void refresh() {
    profile = api.get('/users/${widget.userId}');
    following = api
        .get('/follow/following/me?limit=100&offset=0')
        .then((v) => v is List ? v : <dynamic>[]);
  }

  Future<void> toggleFollow(bool isFollowing) async {
    setState(() => busy = true);
    try {
      if (isFollowing) {
        await api.unfollowUser(widget.userId);
      } else {
        await api.followUser(widget.userId);
      }
      if (mounted) setState(refresh);
    } catch (e) {
      if (mounted)
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(e.toString())));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> blockUser(String displayName) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Block this account?'),
        content: Text(
          '$displayName will no longer be able to interact with you. You can unblock them later in Privacy and safety.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Block account'),
          ),
        ],
      ),
    );
    if (confirm != true) return;
    try {
      await api.post('/users/block/${widget.userId}', const {});
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('Account blocked')));
        Navigator.of(context).pop();
      }
    } catch (e) {
      if (mounted)
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(e.toString())));
    }
  }

  Future<void> message(String displayName) async {
    setState(() => busy = true);
    try {
      final result = await api.startConversation(widget.userId);
      if (result is! Map || result['id'] == null)
        throw const ApiException('Could not start this conversation.');
      if (!mounted) return;
      await Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => ChatConversationScreen(
            conversationId: result['id'].toString(),
            peerId: widget.userId,
            peerName: displayName,
          ),
        ),
      );
    } catch (e) {
      if (mounted)
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(e.toString())));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Community profile'),
      actions: [
        PopupMenuButton<String>(
          onSelected: (value) {
            if (value == 'block') {
              final data = profile;
              data.then((p) {
                if (mounted && p is Map)
                  blockUser((p['displayName'] ?? 'This account').toString());
              });
            }
          },
          itemBuilder: (_) => const [
            PopupMenuItem(value: 'block', child: Text('Block account')),
          ],
        ),
      ],
    ),
    body: FutureBuilder<dynamic>(
      future: profile,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting)
          return const Center(child: CircularProgressIndicator(color: green));
        if (snapshot.hasError || snapshot.data is! Map)
          return MessageState(
            icon: Icons.person_off_outlined,
            title: 'Profile unavailable',
            message:
                snapshot.error?.toString() ?? 'This profile cannot be viewed.',
          );
        final p = Map<String, dynamic>.from(snapshot.data as Map);
        final name = (p['displayName'] ?? 'FixMyIndia member').toString();
        return ListView(
          padding: const EdgeInsets.all(20),
          children: [
            Container(
              padding: const EdgeInsets.all(22),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(20),
              ),
              child: Column(
                children: [
                  const CircleAvatar(
                    radius: 38,
                    backgroundColor: Color(0xFFDDF2E7),
                    child: Icon(Icons.person, color: green, size: 42),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    name,
                    style: const TextStyle(
                      color: ink,
                      fontSize: 21,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                  Text(
                    '@${p['username'] ?? ''}',
                    style: const TextStyle(color: Color(0xFF667085)),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    (p['bio'] ?? 'A member of the FixMyIndia community.')
                        .toString(),
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: Color(0xFF667085)),
                  ),
                  const SizedBox(height: 16),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      _PublicStat(
                        label: 'Reports',
                        value: p['_count'] is Map ? p['_count']['posts'] : 0,
                      ),
                      const SizedBox(width: 28),
                      _PublicStat(
                        label: 'Followers',
                        value: p['_count'] is Map
                            ? p['_count']['followers']
                            : 0,
                      ),
                      const SizedBox(width: 28),
                      _PublicStat(
                        label: 'Following',
                        value: p['_count'] is Map
                            ? p['_count']['following']
                            : 0,
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            const SizedBox(height: 22),
            const Align(
              alignment: Alignment.centerLeft,
              child: Text(
                'Community reports',
                style: TextStyle(
                  color: ink,
                  fontSize: 18,
                  fontWeight: FontWeight.w900,
                ),
              ),
            ),
            const SizedBox(height: 8),
            FutureBuilder<List<dynamic>>(
              future: posts,
              builder: (context, reportSnapshot) {
                if (reportSnapshot.connectionState == ConnectionState.waiting)
                  return const Padding(
                    padding: EdgeInsets.all(20),
                    child: Center(
                      child: CircularProgressIndicator(color: green),
                    ),
                  );
                if (reportSnapshot.hasError)
                  return Text(
                    'Could not load reports: ${reportSnapshot.error}',
                  );
                final rows = reportSnapshot.data ?? [];
                if (rows.isEmpty)
                  return const Padding(
                    padding: EdgeInsets.symmetric(vertical: 18),
                    child: Text('No public reports yet.'),
                  );
                return Column(
                  children: rows
                      .whereType<Map>()
                      .map(
                        (row) =>
                            IssueCard(post: Map<String, dynamic>.from(row)),
                      )
                      .toList(),
                );
              },
            ),
            FutureBuilder<List<dynamic>>(
              future: following,
              builder: (context, f) {
                final isFollowing = (f.data ?? []).whereType<Map>().any(
                  (row) => row['id'] == widget.userId,
                );
                return Row(
                  children: [
                    Expanded(
                      child: FilledButton.icon(
                        onPressed: busy
                            ? null
                            : () => toggleFollow(isFollowing),
                        icon: Icon(
                          isFollowing
                              ? Icons.person_remove_outlined
                              : Icons.person_add_alt_1,
                        ),
                        label: Text(isFollowing ? 'Following' : 'Follow'),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: busy ? null : () => message(name),
                        icon: const Icon(Icons.lock_outline),
                        label: const Text('Message'),
                      ),
                    ),
                  ],
                );
              },
            ),
          ],
        );
      },
    ),
  );
}

class _PublicStat extends StatelessWidget {
  const _PublicStat({required this.label, required this.value});
  final String label;
  final dynamic value;
  @override
  Widget build(BuildContext context) => Column(
    children: [
      Text(
        (value ?? 0).toString(),
        style: const TextStyle(
          color: ink,
          fontWeight: FontWeight.w900,
          fontSize: 19,
        ),
      ),
      Text(
        label,
        style: const TextStyle(
          color: green,
          fontSize: 11,
          fontWeight: FontWeight.w700,
        ),
      ),
    ],
  );
}

class ProfileScreen extends StatefulWidget {
  const ProfileScreen({
    super.key,
    required this.onSignOut,
    required this.onUseVoiceTranscript,
  });
  final Future<void> Function() onSignOut;
  final void Function(String transcript, String submissionId)
  onUseVoiceTranscript;
  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  late Future<List<dynamic>> me;
  late Future<List<dynamic>> followers;
  late Future<List<dynamic>> following;
  bool _showingCachedProfile = false;
  @override
  void initState() {
    super.initState();
    refresh();
  }

  void refresh() {
    _showingCachedProfile = false;
    me = _loadProfile();
    followers = api
        .get('/follow/followers/me?limit=100&offset=0')
        .then((v) => v is List ? v : <dynamic>[]);
    following = api
        .get('/follow/following/me?limit=100&offset=0')
        .then((v) => v is List ? v : <dynamic>[]);
  }

  Future<List<dynamic>> _loadProfile() async {
    try {
      final value = await api.get('/users/me');
      if (value is Map) return [Map<String, dynamic>.from(value)];
      throw const ApiException('The profile response was invalid.');
    } catch (_) {
      final store = await DeltaSyncStore.forCurrentAccount();
      final cached = await store?.readProfile();
      if (cached != null) {
        if (mounted) setState(() => _showingCachedProfile = true);
        return [cached];
      }
      rethrow;
    }
  }

  Future<void> editProfile() async {
    try {
      final current = await api.get('/users/me');
      if (!mounted || current is! Map) return;
      final displayName = TextEditingController(
        text: (current['displayName'] ?? '').toString(),
      );
      final username = TextEditingController(
        text: (current['username'] ?? '').toString(),
      );
      final bio = TextEditingController(
        text: (current['bio'] ?? '').toString(),
      );
      var visibility = (current['profileVisibility'] ?? 'public').toString();
      final saved = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => StatefulBuilder(
          builder: (dialogContext, updateDialog) => AlertDialog(
            title: const Text('Edit your profile'),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                    controller: displayName,
                    maxLength: 60,
                    decoration: const InputDecoration(
                      labelText: 'Display name',
                    ),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: username,
                    maxLength: 20,
                    decoration: const InputDecoration(labelText: 'Username'),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: bio,
                    maxLength: 240,
                    minLines: 2,
                    maxLines: 4,
                    decoration: const InputDecoration(labelText: 'About you'),
                  ),
                  const SizedBox(height: 8),
                  DropdownButtonFormField<String>(
                    value: visibility,
                    decoration: const InputDecoration(
                      labelText: 'Profile visibility',
                    ),
                    items: const [
                      DropdownMenuItem(value: 'public', child: Text('Public')),
                      DropdownMenuItem(
                        value: 'private',
                        child: Text('Private'),
                      ),
                    ],
                    onChanged: (value) {
                      if (value != null) updateDialog(() => visibility = value);
                    },
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext, false),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(dialogContext, true),
                child: const Text('Save changes'),
              ),
            ],
          ),
        ),
      );
      if (saved != true) return;
      await api.updateProfile({
        'displayName': displayName.text.trim(),
        'username': username.text.trim().toLowerCase(),
        'bio': bio.text.trim(),
        'profileVisibility': visibility,
      });
      if (!mounted) return;
      setState(refresh);
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Profile updated')));
    } catch (e) {
      if (mounted)
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(e.toString())));
    }
  }

  void showPeople(String title, Future<List<dynamic>> future) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (context) => SafeArea(
        child: SizedBox(
          height: MediaQuery.sizeOf(context).height * .7,
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.all(18),
                child: Text(
                  title,
                  style: const TextStyle(
                    color: ink,
                    fontSize: 20,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ),
              Expanded(
                child: FutureBuilder<List<dynamic>>(
                  future: future,
                  builder: (context, s) {
                    if (s.connectionState == ConnectionState.waiting)
                      return const Center(
                        child: CircularProgressIndicator(color: green),
                      );
                    if (s.hasError)
                      return Center(child: Text('Could not load $title'));
                    final rows = s.data ?? [];
                    if (rows.isEmpty)
                      return Center(child: Text('No $title yet'));
                    return ListView.builder(
                      itemCount: rows.length,
                      itemBuilder: (context, i) {
                        final p = rows[i] is Map
                            ? Map<String, dynamic>.from(rows[i] as Map)
                            : <String, dynamic>{};
                        return ListTile(
                          leading: const CircleAvatar(
                            child: Icon(Icons.person),
                          ),
                          onTap: p['id'] is String
                              ? () => Navigator.of(this.context).push(
                                  MaterialPageRoute(
                                    builder: (_) => PublicProfileScreen(
                                      userId: p['id'] as String,
                                    ),
                                  ),
                                )
                              : null,
                          title: Text(
                            (p['displayName'] ?? 'FixMyIndia member')
                                .toString(),
                          ),
                          subtitle: Text('@${p['username'] ?? ''}'),
                          trailing: title == 'Followers' && p['id'] is String
                              ? TextButton(
                                  onPressed: () async {
                                    try {
                                      await api.post('/follow/${p['id']}', {});
                                      if (mounted)
                                        ScaffoldMessenger.of(this.context)
                                            .showSnackBar(
                                              const SnackBar(
                                                content: Text(
                                                  'Following this neighbour',
                                                ),
                                              ),
                                            );
                                    } catch (e) {
                                      if (mounted)
                                        ScaffoldMessenger.of(
                                          this.context,
                                        ).showSnackBar(
                                          SnackBar(content: Text(e.toString())),
                                        );
                                    }
                                  },
                                  child: const Text('Follow'),
                                )
                              : null,
                        );
                      },
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => SafeArea(
    child: RefreshIndicator(
      onRefresh: () async {
        setState(refresh);
        await Future.wait([me, followers, following]);
      },
      child: ListView(
        padding: const EdgeInsets.all(22),
        children: [
          FutureBuilder<List<dynamic>>(
            future: me,
            builder: (context, snapshot) {
              final profile =
                  snapshot.data?.isNotEmpty == true &&
                      snapshot.data!.first is Map
                  ? Map<String, dynamic>.from(snapshot.data!.first as Map)
                  : <String, dynamic>{};
              if ((profile['role'] ?? '').toString().toLowerCase() != 'admin')
                return const SizedBox.shrink();
              return Card(
                color: const Color(0xFFE5F3EB),
                child: ListTile(
                  leading: const Icon(
                    Icons.admin_panel_settings_outlined,
                    color: green,
                  ),
                  title: const Text(
                    'Admin operations',
                    style: TextStyle(color: ink, fontWeight: FontWeight.w800),
                  ),
                  subtitle: const Text(
                    'Manage accounts, roles, jurisdiction and organisations',
                  ),
                  trailing: const Icon(Icons.chevron_right, color: green),
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => const AdminOperationsScreen(),
                    ),
                  ),
                ),
              );
            },
          ),
          const SizedBox(height: 10),
          FutureBuilder<List<dynamic>>(
            future: me,
            builder: (context, snapshot) {
              final profile =
                  snapshot.data?.isNotEmpty == true &&
                      snapshot.data!.first is Map
                  ? Map<String, dynamic>.from(snapshot.data!.first as Map)
                  : <String, dynamic>{};
              final role = (profile['role'] ?? '').toString().toLowerCase();
              if (!['govt', 'admin'].contains(role))
                return const SizedBox.shrink();
              return Card(
                color: const Color(0xFFE5F3EB),
                child: ListTile(
                  leading: const Icon(
                    Icons.account_balance_outlined,
                    color: green,
                  ),
                  title: const Text(
                    'Government operations',
                    style: TextStyle(color: ink, fontWeight: FontWeight.w800),
                  ),
                  subtitle: const Text(
                    'Manage cases within your assigned jurisdiction',
                  ),
                  trailing: const Icon(Icons.chevron_right, color: green),
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => const GovernmentOperationsScreen(),
                    ),
                  ),
                ),
              );
            },
          ),
          const SizedBox(height: 10),
          FutureBuilder<List<dynamic>>(
            future: me,
            builder: (context, snapshot) {
              final profile =
                  snapshot.data?.isNotEmpty == true &&
                      snapshot.data!.first is Map
                  ? Map<String, dynamic>.from(snapshot.data!.first as Map)
                  : <String, dynamic>{};
              final role = (profile['role'] ?? '').toString().toLowerCase();
              if (!['support', 'moderator', 'admin'].contains(role))
                return const SizedBox.shrink();
              return Card(
                color: const Color(0xFFE5F3EB),
                child: ListTile(
                  leading: const Icon(Icons.headset_mic_outlined, color: green),
                  title: const Text(
                    'Support workspace',
                    style: TextStyle(color: ink, fontWeight: FontWeight.w800),
                  ),
                  subtitle: const Text(
                    'Review tickets, reply and manage status',
                  ),
                  trailing: const Icon(Icons.chevron_right, color: green),
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => const SupportStaffScreen(),
                    ),
                  ),
                ),
              );
            },
          ),
          const SizedBox(height: 10),
          FutureBuilder<List<dynamic>>(
            future: me,
            builder: (context, snapshot) {
              final profile =
                  snapshot.data?.isNotEmpty == true &&
                      snapshot.data!.first is Map
                  ? Map<String, dynamic>.from(snapshot.data!.first as Map)
                  : <String, dynamic>{};
              if ((profile['role'] ?? '').toString().toLowerCase() !=
                  'moderator') {
                return const SizedBox.shrink();
              }
              return Card(
                color: const Color(0xFFE5F3EB),
                child: ListTile(
                  leading: const Icon(Icons.shield_outlined, color: green),
                  title: const Text(
                    'Moderation queue',
                    style: TextStyle(color: ink, fontWeight: FontWeight.w800),
                  ),
                  subtitle: const Text(
                    'Review community reports and take action',
                  ),
                  trailing: const Icon(Icons.chevron_right, color: green),
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute(builder: (_) => const ModerationScreen()),
                  ),
                ),
              );
            },
          ),
          const SizedBox(height: 10),
          FutureBuilder<List<dynamic>>(
            future: me,
            builder: (context, snapshot) {
              final profile =
                  snapshot.data?.isNotEmpty == true &&
                      snapshot.data!.first is Map
                  ? Map<String, dynamic>.from(snapshot.data!.first as Map)
                  : <String, dynamic>{};
              final role = (profile['role'] ?? '').toString().toLowerCase();
              if (!['moderator', 'admin'].contains(role))
                return const SizedBox.shrink();
              return Card(
                color: const Color(0xFFE5F3EB),
                child: ListTile(
                  leading: const Icon(Icons.fact_check_outlined, color: green),
                  title: const Text(
                    'Government resolution review',
                    style: TextStyle(color: ink, fontWeight: FontWeight.w800),
                  ),
                  subtitle: const Text(
                    'Inspect private evidence and independently verify reported resolutions',
                  ),
                  trailing: const Icon(Icons.chevron_right, color: green),
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => const GovernmentResolutionReviewScreen(),
                    ),
                  ),
                ),
              );
            },
          ),
          const SizedBox(height: 10),
          FutureBuilder<List<dynamic>>(
            future: me,
            builder: (context, snapshot) {
              final profile =
                  snapshot.data?.isNotEmpty == true &&
                      snapshot.data!.first is Map
                  ? Map<String, dynamic>.from(snapshot.data!.first as Map)
                  : <String, dynamic>{};
              final role = (profile['role'] ?? '').toString().toLowerCase();
              if (!['moderator', 'admin'].contains(role))
                return const SizedBox.shrink();
              return Card(
                color: const Color(0xFFE5F3EB),
                child: ListTile(
                  leading: const Icon(Icons.task_alt_outlined, color: green),
                  title: const Text(
                    'Initiative outcome review',
                    style: TextStyle(color: ink, fontWeight: FontWeight.w800),
                  ),
                  subtitle: const Text(
                    'Inspect milestone evidence and review completed outcomes',
                  ),
                  trailing: const Icon(Icons.chevron_right, color: green),
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => const InitiativeOutcomeReviewScreen(),
                    ),
                  ),
                ),
              );
            },
          ),
          const SizedBox(height: 10),
          Card(
            color: Colors.white,
            child: ListTile(
              leading: const Icon(Icons.support_agent, color: green),
              title: const Text(
                'Help & support',
                style: TextStyle(color: ink, fontWeight: FontWeight.w800),
              ),
              subtitle: const Text('Create tickets and track replies'),
              trailing: const Icon(Icons.chevron_right, color: green),
              onTap: () => Navigator.of(
                context,
              ).push(MaterialPageRoute(builder: (_) => const SupportScreen())),
            ),
          ),
          const SizedBox(height: 10),
          Card(
            color: const Color(0xFFE5F3EB),
            child: ListTile(
              leading: const Icon(Icons.volunteer_activism, color: green),
              title: const Text(
                'Community initiatives',
                style: TextStyle(color: ink, fontWeight: FontWeight.w800),
              ),
              subtitle: const Text(
                'Discover projects and volunteer in your area',
              ),
              trailing: const Icon(Icons.chevron_right, color: green),
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => const InitiativesScreen()),
              ),
            ),
          ),
          const SizedBox(height: 10),
          Card(
            color: Colors.white,
            child: ListTile(
              leading: const Icon(Icons.mic_none, color: green),
              title: const Text(
                'Voice report',
                style: TextStyle(color: ink, fontWeight: FontWeight.w800),
              ),
              subtitle: const Text('Speak an issue and review its transcript'),
              trailing: const Icon(Icons.chevron_right, color: green),
              onTap: () async {
                final result = await Navigator.of(context).push(
                  MaterialPageRoute(builder: (_) => const VoiceReportScreen()),
                );
                if (!mounted || result is! Map) return;
                final transcript = result['transcript'];
                final submissionId = result['voiceSubmissionId'];
                if (transcript is String &&
                    submissionId is String &&
                    transcript.trim().isNotEmpty &&
                    submissionId.isNotEmpty) {
                  widget.onUseVoiceTranscript(transcript, submissionId);
                }
              },
            ),
          ),
          const SizedBox(height: 10),
          const Text(
            'Your profile',
            style: TextStyle(
              color: ink,
              fontSize: 26,
              fontWeight: FontWeight.w900,
            ),
          ),
          const SizedBox(height: 18),
          if (_showingCachedProfile)
            const Padding(
              padding: EdgeInsets.only(bottom: 12),
              child: Text(
                'Offline view: showing your last synced profile. Profile changes need a connection.',
                style: TextStyle(color: Color(0xFF667085), fontSize: 12),
              ),
            ),
          FutureBuilder<List<dynamic>>(
            future: me,
            builder: (context, s) {
              final p = s.data?.isNotEmpty == true && s.data!.first is Map
                  ? Map<String, dynamic>.from(s.data!.first as Map)
                  : <String, dynamic>{};
              return Container(
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Row(
                  children: [
                    const CircleAvatar(
                      radius: 30,
                      backgroundColor: Color(0xFFDDF2E7),
                      child: Icon(Icons.person, color: green, size: 32),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            (p['displayName'] ?? 'FixMyIndia member')
                                .toString(),
                            style: const TextStyle(
                              color: ink,
                              fontWeight: FontWeight.w900,
                              fontSize: 17,
                            ),
                          ),
                          Text(
                            '@${p['username'] ?? 'username'}',
                            style: const TextStyle(color: Color(0xFF667085)),
                          ),
                          Text(
                            (p['bio'] ??
                                    'Your voice can move your neighbourhood forward.')
                                .toString(),
                            style: const TextStyle(
                              color: Color(0xFF667085),
                              fontSize: 12,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: _ProfileCount(
                  label: 'Followers',
                  future: followers,
                  onTap: () => showPeople('Followers', followers),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _ProfileCount(
                  label: 'Following',
                  future: following,
                  onTap: () => showPeople('Following', following),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Card(
            color: Colors.white,
            child: ListTile(
              leading: const Icon(Icons.edit_outlined, color: green),
              title: const Text('Edit profile'),
              subtitle: const Text(
                'Update your name, username, bio and visibility.',
              ),
              trailing: const Icon(Icons.chevron_right),
              onTap: editProfile,
            ),
          ),
          Card(
            color: Colors.white,
            child: ListTile(
              leading: const Icon(Icons.verified_user_outlined, color: green),
              title: const Text('Identity verification / KYC'),
              subtitle: const Text('Start verification or check your status.'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => Navigator.of(context)
                  .push(MaterialPageRoute(builder: (_) => const KycScreen())),
            ),
          ),
          Card(
            color: Colors.white,
            child: ListTile(
              leading: const Icon(Icons.privacy_tip_outlined, color: green),
              title: const Text('Privacy and account settings'),
              subtitle: const Text('Manage your profile and privacy.'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => const PrivacySettingsScreen(),
                ),
              ),
            ),
          ),
          const SizedBox(height: 18),
          OutlinedButton.icon(
            onPressed: widget.onSignOut,
            icon: const Icon(Icons.logout_rounded),
            label: const Text('Sign out'),
            style: OutlinedButton.styleFrom(
              foregroundColor: ink,
              minimumSize: const Size.fromHeight(52),
              side: const BorderSide(color: Color(0xFFDCE6DF)),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(15),
              ),
            ),
          ),
        ],
      ),
    ),
  );
}

class _ProfileCount extends StatelessWidget {
  const _ProfileCount({
    required this.label,
    required this.future,
    required this.onTap,
  });
  final String label;
  final Future<List<dynamic>> future;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => FutureBuilder<List<dynamic>>(
    future: future,
    builder: (context, s) => InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(16),
        ),
        child: Column(
          children: [
            Text(
              s.hasData ? '${s.data!.length}' : '—',
              style: const TextStyle(
                color: ink,
                fontSize: 22,
                fontWeight: FontWeight.w900,
              ),
            ),
            Text(
              label,
              style: const TextStyle(color: green, fontWeight: FontWeight.w700),
            ),
          ],
        ),
      ),
    ),
  );
}

class PrivacySettingsScreen extends StatefulWidget {
  const PrivacySettingsScreen({super.key});
  @override
  State<PrivacySettingsScreen> createState() => _PrivacySettingsScreenState();
}

class _PrivacySettingsScreenState extends State<PrivacySettingsScreen> {
  late Future<dynamic> profile;
  late Future<List<dynamic>> blocked;
  bool saving = false;
  @override
  void initState() {
    super.initState();
    refresh();
  }

  void refresh() {
    profile = api.get('/users/me');
    blocked = api
        .get('/users/blocked?limit=100&offset=0')
        .then((v) => v is List ? v : <dynamic>[]);
  }

  Future<void> updateSetting(Map<String, dynamic> changes) async {
    setState(() => saving = true);
    try {
      await api.updateProfile(changes);
      if (mounted) setState(refresh);
    } catch (e) {
      if (mounted)
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(e.toString())));
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  Future<void> unblock(String id) async {
    try {
      await api.delete('/users/block/$id');
      if (mounted) setState(refresh);
    } catch (e) {
      if (mounted)
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(e.toString())));
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Privacy and safety')),
    body: ListView(
      padding: const EdgeInsets.all(18),
      children: [
        const Text(
          'Your visibility',
          style: TextStyle(
            color: ink,
            fontSize: 21,
            fontWeight: FontWeight.w900,
          ),
        ),
        const SizedBox(height: 10),
        FutureBuilder<dynamic>(
          future: profile,
          builder: (context, s) {
            if (s.connectionState == ConnectionState.waiting)
              return const LinearProgressIndicator(color: green);
            if (s.data is! Map)
              return Text(
                s.error?.toString() ?? 'Could not load privacy settings',
              );
            final p = Map<String, dynamic>.from(s.data as Map);
            final isPrivate = p['profileVisibility'] == 'private';
            final anonymous = p['defaultAnonymous'] == true;
            return Column(
              children: [
                SwitchListTile(
                  value: isPrivate,
                  activeColor: green,
                  title: const Text('Private profile'),
                  subtitle: const Text(
                    'Only you and authorised staff can view your profile.',
                  ),
                  onChanged: saving
                      ? null
                      : (v) => updateSetting({
                          'profileVisibility': v ? 'private' : 'public',
                        }),
                ),
                SwitchListTile(
                  value: anonymous,
                  activeColor: green,
                  title: const Text('Post reports anonymously by default'),
                  subtitle: const Text(
                    'You can still change this for each report.',
                  ),
                  onChanged: saving
                      ? null
                      : (v) => updateSetting({'defaultAnonymous': v}),
                ),
              ],
            );
          },
        ),
        const Divider(height: 30),
        const Text(
          'Blocked accounts',
          style: TextStyle(
            color: ink,
            fontSize: 21,
            fontWeight: FontWeight.w900,
          ),
        ),
        const SizedBox(height: 8),
        FutureBuilder<List<dynamic>>(
          future: blocked,
          builder: (context, s) {
            if (s.connectionState == ConnectionState.waiting)
              return const LinearProgressIndicator(color: green);
            if (s.hasError)
              return Text('Could not load blocked accounts: ${s.error}');
            final rows = s.data ?? [];
            if (rows.isEmpty)
              return const Padding(
                padding: EdgeInsets.symmetric(vertical: 18),
                child: Text('You have not blocked anyone.'),
              );
            return Column(
              children: rows.whereType<Map>().map((raw) {
                final user = Map<String, dynamic>.from(raw);
                final id = user['id']?.toString() ?? '';
                return ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const CircleAvatar(
                    child: Icon(Icons.person_off_outlined),
                  ),
                  title: Text(
                    (user['displayName'] ?? 'FixMyIndia member').toString(),
                  ),
                  subtitle: Text('@${user['username'] ?? ''}'),
                  trailing: TextButton(
                    onPressed: id.isEmpty ? null : () => unblock(id),
                    child: const Text('Unblock'),
                  ),
                );
              }).toList(),
            );
          },
        ),
        const SizedBox(height: 18),
        const Text(
          'Privacy controls are applied by the server to profile and follow access, not just hidden in the app.',
          style: TextStyle(color: Color(0xFF667085), height: 1.45),
        ),
      ],
    ),
  );
}

class KycScreen extends StatefulWidget {
  const KycScreen({super.key});
  @override
  State<KycScreen> createState() => _KycScreenState();
}

class _KycScreenState extends State<KycScreen> {
  final name = TextEditingController();
  final number = TextEditingController();
  final appealReason = TextEditingController();
  final picker = ImagePicker();
  String docType = 'aadhaar';
  File? document;
  Map<String, dynamic>? status;
  bool loading = true;
  bool submitting = false;
  String? error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final value = await api.fetchKyc();
      if (mounted)
        setState(() {
          status = value;
          loading = false;
          if (value != null) name.text = (value['fullName'] ?? '').toString();
        });
    } catch (e) {
      if (mounted)
        setState(() {
          error = e.toString();
          loading = false;
        });
    }
  }

  Future<void> _captureDocument() async {
    final photo = await picker.pickImage(
      source: ImageSource.camera,
      imageQuality: 88,
      maxWidth: 2000,
    );
    if (photo != null && mounted) setState(() => document = File(photo.path));
  }

  Future<void> _submitAppeal() async {
    final reason = appealReason.text.trim();
    if (reason.length < 10) {
      setState(
        () => error = 'Please explain the issue in at least 10 characters.',
      );
      return;
    }
    setState(() {
      submitting = true;
      error = null;
    });
    try {
      await api.post('/users/kyc/appeal', {'reason': reason});
      await _load();
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('KYC appeal submitted for review')),
        );
    } catch (e) {
      if (mounted) setState(() => error = e.toString());
    } finally {
      if (mounted) setState(() => submitting = false);
    }
  }

  Future<void> _submit() async {
    if (document == null ||
        name.text.trim().isEmpty ||
        number.text.trim().isEmpty) {
      setState(
        () => error = 'Enter your name and document number, then photograph your document.',
      );
      return;
    }
    setState(() {
      submitting = true;
      error = null;
    });
    try {
      final result = await api.submitKyc(
        docType: docType,
        docNumber: number.text.trim(),
        fullName: name.text.trim(),
        document: document!,
      );
      if (mounted)
        setState(() {
          status = result;
          submitting = false;
        });
    } catch (e) {
      if (mounted)
        setState(() {
          error = e.toString();
          submitting = false;
        });
    }
  }

  @override
  void dispose() {
    name.dispose();
    number.dispose();
    appealReason.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Identity verification')),
    body: loading
        ? const Center(child: CircularProgressIndicator(color: green))
        : ListView(
            padding: const EdgeInsets.all(20),
            children: [
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'KYC status: ${(status?['status'] ?? 'not_started').toString().toUpperCase()}',
                      style: const TextStyle(
                        color: ink,
                        fontWeight: FontWeight.w900,
                        fontSize: 17,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      status == null
                          ? 'Verify your identity to publish reports and participate in community actions.'
                          : 'Document: ${(status?['docType'] ?? '').toString().toUpperCase()} · ${(status?['maskedDocNumber'] ?? '').toString()}',
                      style: const TextStyle(
                        color: Color(0xFF667085),
                        height: 1.4,
                      ),
                    ),
                    if (status?['rejectionReason'] != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Text(
                          'Reason: ${status!['rejectionReason']}',
                          style: const TextStyle(color: Colors.red),
                        ),
                      ),
                    if (status?['status'] == 'rejected') ...[
                      const SizedBox(height: 12),
                      if ((status?['appeal'] is Map) &&
                          status?['appeal']['status'] == 'pending')
                        const Text(
                          'Your appeal is pending review.',
                          style: TextStyle(
                            color: green,
                            fontWeight: FontWeight.w700,
                          ),
                        )
                      else ...[
                        TextField(
                          controller: appealReason,
                          minLines: 2,
                          maxLines: 4,
                          maxLength: 1000,
                          decoration: const InputDecoration(
                            labelText: 'Request a review',
                            hintText: 'Explain why you believe this decision should be reviewed.',
                          ),
                        ),
                        OutlinedButton.icon(
                          onPressed: submitting ? null : _submitAppeal,
                          icon: const Icon(Icons.rate_review_outlined),
                          label: const Text('Submit KYC appeal'),
                        ),
                      ],
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 18),
              const Text(
                'Verify with an identity document',
                style: TextStyle(
                  color: ink,
                  fontWeight: FontWeight.w900,
                  fontSize: 18,
                ),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                initialValue: docType,
                decoration: const InputDecoration(labelText: 'Document type'),
                items: const [
                  DropdownMenuItem(value: 'aadhaar', child: Text('Aadhaar')),
                  DropdownMenuItem(value: 'pan', child: Text('PAN card')),
                  DropdownMenuItem(value: 'dl', child: Text('Driving licence')),
                  DropdownMenuItem(value: 'voter', child: Text('Voter ID')),
                  DropdownMenuItem(value: 'passport', child: Text('Passport')),
                ],
                onChanged: (v) => setState(() => docType = v ?? 'aadhaar'),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: name,
                decoration: const InputDecoration(
                  labelText: 'Full name as on document',
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: number,
                decoration: InputDecoration(
                  labelText: docType == 'aadhaar'
                      ? 'Aadhaar number'
                      : 'Document number',
                ),
                keyboardType: docType == 'aadhaar'
                    ? TextInputType.number
                    : TextInputType.text,
              ),
              const SizedBox(height: 12),
              OutlinedButton.icon(
                onPressed: _captureDocument,
                icon: const Icon(Icons.camera_alt),
                label: Text(
                  document == null
                      ? 'Photograph identity document'
                      : 'Retake document photo',
                ),
              ),
              if (document != null)
                const Padding(
                  padding: EdgeInsets.only(top: 8),
                  child: Text(
                    'Document photo captured. It will be sent securely for verification.',
                    style: TextStyle(color: green, fontSize: 12),
                  ),
                ),
              if (error != null)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Text(
                    error!,
                    style: const TextStyle(color: Colors.red),
                  ),
                ),
              const SizedBox(height: 18),
              ElevatedButton(
                onPressed: submitting ? null : _submit,
                child: Text(
                  submitting
                      ? 'Submitting securely…'
                      : 'Submit for verification',
                ),
              ),
              const SizedBox(height: 10),
              const Text(
                'Your identity document is submitted to the configured verification provider. Never share your OTP with anyone.',
                style: TextStyle(
                  color: Color(0xFF667085),
                  fontSize: 11,
                  height: 1.4,
                ),
              ),
            ],
          ),
  );
}

class MessageState extends StatelessWidget {
  const MessageState({
    super.key,
    required this.icon,
    required this.title,
    required this.message,
    this.action,
  });
  final IconData icon;
  final String title;
  final String message;
  final Widget? action;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(28),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, color: green, size: 42),
          const SizedBox(height: 14),
          Text(
            title,
            style: const TextStyle(
              color: ink,
              fontWeight: FontWeight.w800,
              fontSize: 17,
            ),
          ),
          const SizedBox(height: 7),
          Text(
            message,
            textAlign: TextAlign.center,
            style: const TextStyle(
              color: Color(0xFF667085),
              height: 1.45,
              fontSize: 13,
            ),
          ),
          if (action != null) ...[const SizedBox(height: 10), action!],
        ],
      ),
    ),
  );
}
