import 'dart:io';
import 'dart:convert';
import 'dart:async';
import 'dart:math' as math;

// ignore_for_file: deprecated_member_use

import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart'
    show consolidateHttpClientResponseBytes;
import 'package:camera/camera.dart';
import 'package:flutter/services.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:geocoding/geocoding.dart';
import 'package:geolocator/geolocator.dart';
import 'package:image/image.dart' as img;
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';
import 'package:uuid/uuid.dart';
import 'package:path_provider/path_provider.dart';
import 'package:video_player/video_player.dart';

import 'api_service.dart';
import 'feed_cache.dart';
import 'report_draft_store.dart';
import 'durable_action_queue.dart';
import 'pending_action_reconciler.dart';
import 'delta_sync_service.dart';
import 'delta_sync_store.dart';
import 'chat_crypto.dart';
import 'realtime_service.dart';
import 'realtime_refresh.dart';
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

final picker = ImagePicker();

const MethodChannel _keyboardMediaChannel = MethodChannel(
  'in.fixmyindia/keyboard_media',
);

Future<Uint8List?> _keyboardInsertedGifBytes(
  KeyboardInsertedContent content,
) async {
  if (content.mimeType.toLowerCase() != 'image/gif') return null;
  Uint8List? bytes = content.data;
  if (bytes == null || bytes.isEmpty) {
    final uri = content.uri;
    if (!uri.startsWith('content://')) return null;
    bytes = await _keyboardMediaChannel.invokeMethod<Uint8List>(
      'readContentUri',
      <String, Object>{'uri': uri},
    );
  }
  if (bytes == null || bytes.isEmpty || bytes.length > 10 * 1024 * 1024) {
    return null;
  }
  final isGif87a =
      bytes.length >= 6 &&
      bytes[0] == 0x47 &&
      bytes[1] == 0x49 &&
      bytes[2] == 0x46 &&
      bytes[3] == 0x38 &&
      bytes[4] == 0x37 &&
      bytes[5] == 0x61;
  final isGif89a =
      bytes.length >= 6 &&
      bytes[0] == 0x47 &&
      bytes[1] == 0x49 &&
      bytes[2] == 0x46 &&
      bytes[3] == 0x38 &&
      bytes[4] == 0x39 &&
      bytes[5] == 0x61;
  return isGif87a || isGif89a ? bytes : null;
}

const ink = Color(0xFF172B4D);
const green = Color(0xFF16845B);
const canvas = Color(0xFFF5F7F5);
final ValueNotifier<int> _homeTabRequest = ValueNotifier<int>(-1);

// Resolve stored upload paths and absolute avatar URLs consistently across
// feed cards, search results, comment threads, replies and profile screens.
ImageProvider? _avatarImage(dynamic path) {
  if (path is! String || path.trim().isEmpty) return null;
  final value = path.trim();
  final url = value.startsWith('http://') || value.startsWith('https://')
      ? value
      : '${api.apiBaseUrl}${value.startsWith('/') ? value : '/$value'}';
  return NetworkImage(url);
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final savedUrl = await ApiService.readSavedBaseUrl();
  api = ApiService(
    baseUrl: ApiService.baseUrl.isNotEmpty
        ? ApiService.baseUrl
        : (savedUrl ?? ''),
  );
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
      colorScheme: ColorScheme.fromSeed(
        seedColor: green,
        primary: green,
        surface: Colors.white,
      ),
      textTheme: const TextTheme(
        headlineSmall: TextStyle(
          color: ink,
          fontSize: 25,
          height: 1.15,
          fontWeight: FontWeight.w900,
          letterSpacing: -0.55,
        ),
        titleLarge: TextStyle(
          color: ink,
          fontSize: 20,
          fontWeight: FontWeight.w800,
          letterSpacing: -0.25,
        ),
        titleMedium: TextStyle(
          color: ink,
          fontSize: 16,
          fontWeight: FontWeight.w700,
        ),
        bodyLarge: TextStyle(color: Color(0xFF263B35), height: 1.45),
        bodyMedium: TextStyle(color: Color(0xFF52635B), height: 1.4),
        labelLarge: TextStyle(fontWeight: FontWeight.w700),
      ),
      appBarTheme: const AppBarTheme(
        backgroundColor: canvas,
        foregroundColor: ink,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        titleTextStyle: TextStyle(
          color: ink,
          fontSize: 20,
          fontWeight: FontWeight.w900,
          letterSpacing: -0.35,
        ),
        toolbarHeight: 62,
      ),
      cardTheme: CardThemeData(
        color: Colors.white,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 7),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: const BorderSide(color: Color(0xFFE8EEE9)),
        ),
      ),
      listTileTheme: const ListTileThemeData(
        iconColor: green,
        textColor: ink,
        contentPadding: EdgeInsets.symmetric(horizontal: 18, vertical: 3),
        minVerticalPadding: 10,
      ),
      dividerTheme: const DividerThemeData(
        color: Color(0xFFE8EEE9),
        thickness: 1,
        space: 1,
      ),
      chipTheme: ChipThemeData(
        backgroundColor: const Color(0xFFF0F5F1),
        selectedColor: const Color(0xFFDDF2E7),
        side: const BorderSide(color: Color(0xFFE2EAE4)),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        labelStyle: const TextStyle(color: ink, fontWeight: FontWeight.w600),
        padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 3),
      ),
      navigationBarTheme: NavigationBarThemeData(
        height: 72,
        elevation: 8,
        backgroundColor: Colors.white,
        indicatorColor: const Color(0xFFDDF2E7),
        labelTextStyle: const WidgetStatePropertyAll(
          TextStyle(fontSize: 11, fontWeight: FontWeight.w700),
        ),
        iconTheme: const WidgetStatePropertyAll(IconThemeData(size: 23)),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: ink,
        contentTextStyle: const TextStyle(
          color: Colors.white,
          fontWeight: FontWeight.w600,
        ),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: const Color(0xFFF3F8F4),
        surfaceTintColor: Colors.transparent,
        elevation: 14,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(26)),
        titleTextStyle: const TextStyle(
          color: ink,
          fontSize: 21,
          fontWeight: FontWeight.w800,
        ),
        contentTextStyle: const TextStyle(
          color: Color(0xFF475467),
          height: 1.4,
        ),
      ),
      bottomSheetTheme: const BottomSheetThemeData(
        backgroundColor: Color(0xFFF7FAF8),
        surfaceTintColor: Colors.transparent,
        showDragHandle: true,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
        ),
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: const Color(0xFFF7FAF8),
        surfaceTintColor: Colors.transparent,
        elevation: 10,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      ),
      dropdownMenuTheme: DropdownMenuThemeData(
        menuStyle: MenuStyle(
          backgroundColor: const WidgetStatePropertyAll(Color(0xFFF7FAF8)),
          surfaceTintColor: const WidgetStatePropertyAll(Colors.transparent),
          elevation: const WidgetStatePropertyAll(10),
          shape: WidgetStatePropertyAll(
            RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
          ),
        ),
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
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(size * .27),
    child: ColoredBox(
      color: ink,
      child: SizedBox(
        width: size,
        height: size,
        child: Transform.scale(
          scale: 1.28,
          child: Image.asset(
            'assets/branding/fixmyindia-app-icon.png',
            fit: BoxFit.cover,
            filterQuality: FilterQuality.high,
          ),
        ),
      ),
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
  bool checkingKyc = false;
  bool kycVerified = false;
  bool needsUsername = false;
  String? kycCheckError;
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
          checkingKyc = signedIn;
        });
        if (token != null && token.isNotEmpty) unawaited(_checkKyc());
      }
    });
  }

  Future<void> _checkKyc() async {
    if (mounted) {
      setState(() {
        checkingKyc = true;
        kycCheckError = null;
      });
    }
    try {
      final platform = await api.fetchPlatformConfig();
      final features = platform['features'] is Map
          ? Map<String, dynamic>.from(platform['features'] as Map)
          : <String, dynamic>{};
      final enabled = features['kyc'] != false;
      final profile = await api.get('/users/me');
      // Register this device's E2EE identity as part of authenticated app
      // startup, not only when the user happens to open a conversation.
      // Keep this best-effort so a temporary key-service/network failure does
      // not block the rest of the app; ChatCrypto retries when chat is opened.
      unawaited(
        ChatCrypto(api).ensureRegistered().catchError((_) {
          // Registration is retried on the next authenticated startup/chat open.
        }),
      );
      final hasUsername =
          profile is Map &&
          profile['username'] is String &&
          (profile['username'] as String).trim().isNotEmpty;
      final status = enabled ? await api.fetchKyc() : null;
      if (!mounted) return;
      setState(() {
        needsUsername = !hasUsername;
        kycVerified = !enabled || status?['status'] == 'verified';
        checkingKyc = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        kycCheckError = e.toString();
        checkingKyc = false;
      });
    }
  }

  void _signedIn() {
    setState(() {
      signedIn = true;
      checkingKyc = true;
      kycVerified = false;
      needsUsername = false;
      kycCheckError = null;
    });
    unawaited(_checkKyc());
  }

  Future<void> _signOut() async {
    await realtime.resetForAccountChange();
    await api.logout();
    if (!mounted) return;
    setState(() {
      signedIn = false;
      checkingKyc = false;
      kycVerified = false;
      kycCheckError = null;
    });
  }

  Future<void> signOut() async {
    await realtime.resetForAccountChange();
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
    if (loading || (signedIn && checkingKyc)) {
      return const Scaffold(
        body: Center(child: CircularProgressIndicator(color: green)),
      );
    }
    if (signedIn && kycCheckError != null) {
      return Scaffold(
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(
                  Icons.verified_user_outlined,
                  color: green,
                  size: 42,
                ),
                const SizedBox(height: 14),
                const Text(
                  'We need to check your identity status before opening FixMyIndia.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: ink, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 12),
                Text(kycCheckError!, textAlign: TextAlign.center),
                const SizedBox(height: 16),
                FilledButton(
                  onPressed: _checkKyc,
                  child: const Text('Try again'),
                ),
                TextButton(onPressed: _signOut, child: const Text('Sign out')),
              ],
            ),
          ),
        ),
      );
    }
    if (signedIn && needsUsername) {
      return UsernameSetupScreen(onComplete: _checkKyc, onSignOut: _signOut);
    }
    if (signedIn && !kycVerified) {
      return KycScreen(
        requiredGate: true,
        onStatusChanged: _checkKyc,
        onSignOut: _signOut,
      );
    }
    if (loading) {
      return const Scaffold(
        body: Center(child: CircularProgressIndicator(color: green)),
      );
    }
    return signedIn
        ? HomeShell(onSignOut: signOut)
        : LoginScreen(onSignedIn: _signedIn);
  }
}

class UsernameSetupScreen extends StatefulWidget {
  const UsernameSetupScreen({
    super.key,
    required this.onComplete,
    required this.onSignOut,
  });
  final Future<void> Function() onComplete;
  final Future<void> Function() onSignOut;

  @override
  State<UsernameSetupScreen> createState() => _UsernameSetupScreenState();
}

class _UsernameSetupScreenState extends State<UsernameSetupScreen> {
  final username = TextEditingController();
  Timer? checkTimer;
  bool checking = false;
  bool available = false;
  bool saving = false;
  String feedback = 'Choose a unique username for your FixMyIndia account.';

  @override
  void dispose() {
    checkTimer?.cancel();
    username.dispose();
    super.dispose();
  }

  void check(String value) {
    checkTimer?.cancel();
    final candidate = value.trim().toLowerCase();
    if (!RegExp(r'^[a-z0-9_]{3,20}$').hasMatch(candidate)) {
      setState(() {
        checking = false;
        available = false;
        feedback = candidate.isEmpty
            ? 'A username is required for every account.'
            : 'Use 3–20 lowercase letters, numbers or underscores.';
      });
      return;
    }
    setState(() {
      checking = true;
      available = false;
      feedback = 'Checking availability…';
    });
    checkTimer = Timer(const Duration(milliseconds: 400), () async {
      try {
        final result = await api.checkUsername(candidate);
        if (!mounted || username.text.trim().toLowerCase() != candidate) return;
        setState(() {
          checking = false;
          available = result['available'] == true;
          feedback = available
              ? '@$candidate is available'
              : '@$candidate is already taken';
        });
      } catch (_) {
        if (mounted && username.text.trim().toLowerCase() == candidate) {
          setState(() {
            checking = false;
            available = false;
            feedback = 'Could not check availability. Try again.';
          });
        }
      }
    });
  }

  Future<void> save() async {
    if (!available || saving) return;
    setState(() => saving = true);
    try {
      await api.updateProfile({'username': username.text.trim().toLowerCase()});
      await widget.onComplete();
    } catch (e) {
      if (mounted) {
        setState(() {
          available = false;
          feedback = e.toString();
        });
      }
    } finally {
      if (mounted) setState(() => saving = false);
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
                const Icon(
                  Icons.alternate_email_rounded,
                  color: green,
                  size: 44,
                ),
                const SizedBox(height: 22),
                const Text(
                  'Choose your username',
                  style: TextStyle(
                    color: ink,
                    fontSize: 27,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                const SizedBox(height: 8),
                const Text(
                  'Every FixMyIndia account needs a unique username. People can use it to find and message you.',
                  style: TextStyle(color: Color(0xFF667085), height: 1.45),
                ),
                const SizedBox(height: 22),
                TextField(
                  controller: username,
                  autocorrect: false,
                  textCapitalization: TextCapitalization.none,
                  maxLength: 20,
                  inputFormatters: [
                    FilteringTextInputFormatter.allow(RegExp(r'[a-zA-Z0-9_]')),
                  ],
                  onChanged: check,
                  decoration: InputDecoration(
                    labelText: 'Username',
                    prefixText: '@',
                    counterText: '',
                    helperText: feedback,
                    helperStyle: TextStyle(
                      color: available ? green : const Color(0xFF667085),
                    ),
                    suffixIcon: checking
                        ? const Padding(
                            padding: EdgeInsets.all(14),
                            child: SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            ),
                          )
                        : available
                        ? const Icon(Icons.check_circle, color: green)
                        : null,
                  ),
                ),
                const SizedBox(height: 16),
                ElevatedButton(
                  onPressed: available && !checking && !saving ? save : null,
                  child: Text(saving ? 'Saving…' : 'Continue'),
                ),
                Center(
                  child: TextButton(
                    onPressed: saving ? null : widget.onSignOut,
                    child: const Text('Sign out'),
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

class ApiSetupNotice extends StatefulWidget {
  const ApiSetupNotice({super.key});
  @override
  State<ApiSetupNotice> createState() => _ApiSetupNoticeState();
}

class _ApiSetupNoticeState extends State<ApiSetupNotice> {
  final controller = TextEditingController();
  bool saving = false;
  String? error;

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  Future<void> connect() async {
    final value = controller.text.trim().replaceFirst(RegExp(r'/+$'), '');
    if (!ApiService.isSecureApiBaseUrl(value)) {
      setState(
        () => error =
            'Enter a valid HTTPS address, for example https://api.example.in',
      );
      return;
    }
    setState(() {
      saving = true;
      error = null;
    });
    final previousUrl = api.apiBaseUrl;
    try {
      api.configureBaseUrl(value);
      await api.fetchPlatformConfig();
      await ApiService.saveBaseUrl(value);
      if (!mounted) return;
      Navigator.of(context).pushReplacement(
        MaterialPageRoute<void>(builder: (_) => const AuthGate()),
      );
    } catch (e) {
      if (ApiService.isSecureApiBaseUrl(previousUrl)) {
        api.configureBaseUrl(previousUrl);
      }
      if (mounted) {
        setState(() {
          saving = false;
          error =
              'Could not connect to this API. Check the address and server, then try again. Details: $e';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      child: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(24, 30, 24, 24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 460),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Center(child: BrandMark(size: 68)),
                const SizedBox(height: 28),
                const Text(
                  'Your community,\nconnected.',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: ink,
                    fontSize: 29,
                    height: 1.12,
                    letterSpacing: -0.7,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                const SizedBox(height: 12),
                const Text(
                  'Connect this app to the FixMyIndia service to report issues, follow progress and work with your community.',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: Color(0xFF667085),
                    fontSize: 14,
                    height: 1.55,
                  ),
                ),
                const SizedBox(height: 30),
                Container(
                  padding: const EdgeInsets.all(20),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(24),
                    border: Border.all(color: const Color(0xFFE6ECE8)),
                    boxShadow: const [
                      BoxShadow(
                        color: Color(0x0D172B4D),
                        blurRadius: 24,
                        offset: Offset(0, 10),
                      ),
                    ],
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          Container(
                            width: 38,
                            height: 38,
                            decoration: BoxDecoration(
                              color: const Color(0xFFEAF5EF),
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: const Icon(
                              Icons.link_rounded,
                              color: green,
                              size: 20,
                            ),
                          ),
                          const SizedBox(width: 12),
                          const Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Service address',
                                  style: TextStyle(
                                    color: ink,
                                    fontWeight: FontWeight.w800,
                                    fontSize: 15,
                                  ),
                                ),
                                SizedBox(height: 2),
                                Text(
                                  'Enter the official HTTPS API URL',
                                  style: TextStyle(
                                    color: Color(0xFF667085),
                                    fontSize: 12,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 18),
                      TextField(
                        controller: controller,
                        keyboardType: TextInputType.url,
                        textInputAction: TextInputAction.go,
                        autocorrect: false,
                        enableSuggestions: false,
                        decoration: const InputDecoration(
                          hintText: 'https://api.example.in',
                          prefixIcon: Icon(Icons.language_rounded),
                        ),
                        onSubmitted: (_) => saving ? null : connect(),
                      ),
                      if (error != null) ...[
                        const SizedBox(height: 12),
                        Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: const Color(0xFFFFF1F0),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Icon(
                                Icons.error_outline_rounded,
                                color: Color(0xFFB42318),
                                size: 18,
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  error!,
                                  style: const TextStyle(
                                    color: Color(0xFFB42318),
                                    fontSize: 12,
                                    height: 1.4,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                      const SizedBox(height: 18),
                      ElevatedButton.icon(
                        onPressed: saving ? null : connect,
                        icon: saving
                            ? const SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: Colors.white,
                                ),
                              )
                            : const Icon(Icons.arrow_forward_rounded),
                        label: Text(
                          saving
                              ? 'Connecting securely…'
                              : 'Connect to FixMyIndia',
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 18),
                const Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(Icons.verified_user_outlined, color: green, size: 17),
                    SizedBox(width: 7),
                    Flexible(
                      child: Text(
                        'Secure connection only',
                        style: TextStyle(
                          color: ink,
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 7),
                const Text(
                  'A publicly trusted TLS certificate is required. HTTP and self-signed certificates are not accepted.',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: Color(0xFF667085),
                    fontSize: 11,
                    height: 1.45,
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

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key, required this.onSignedIn});
  final VoidCallback onSignedIn;
  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final phone = TextEditingController();
  final otp = TextEditingController();
  final username = TextEditingController();
  Timer? _usernameTimer;
  bool _checkingUsername = false;
  bool? _usernameAvailable;
  String? _usernameFeedback;
  bool requested = false;
  bool busy = false;
  String? error;

  @override
  void dispose() {
    phone.dispose();
    otp.dispose();
    username.dispose();
    _usernameTimer?.cancel();
    super.dispose();
  }

  void _checkUsername(String value) {
    _usernameTimer?.cancel();
    final candidate = value.trim().toLowerCase();
    if (candidate.isEmpty) {
      setState(() {
        _checkingUsername = false;
        _usernameAvailable = null;
        _usernameFeedback = null;
      });
      return;
    }
    if (!RegExp(r'^[a-z0-9_]{3,20}$').hasMatch(candidate)) {
      setState(() {
        _checkingUsername = false;
        _usernameAvailable = false;
        _usernameFeedback =
            'Use 3–20 lowercase letters, numbers or underscores.';
      });
      return;
    }
    setState(() {
      _checkingUsername = true;
      _usernameAvailable = null;
      _usernameFeedback = 'Checking availability…';
    });
    _usernameTimer = Timer(const Duration(milliseconds: 400), () async {
      try {
        final result = await api.checkUsername(candidate);
        if (!mounted || username.text.trim().toLowerCase() != candidate) return;
        final available = result['available'] == true;
        setState(() {
          _checkingUsername = false;
          _usernameAvailable = available;
          _usernameFeedback = available
              ? '@$candidate is available'
              : '@$candidate is already taken';
        });
      } catch (_) {
        if (mounted && username.text.trim().toLowerCase() == candidate) {
          setState(() {
            _checkingUsername = false;
            _usernameAvailable = null;
            _usernameFeedback = 'Availability check failed. It will be checked when you continue.';
          });
        }
      }
    });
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
      await api.verifyOtp(
        phone.text.trim(),
        otp.text.trim(),
        username: username.text.trim(),
      );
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
                const SizedBox(height: 12),
                TextField(
                  controller: username,
                  enabled: !busy,
                  autocorrect: false,
                  textCapitalization: TextCapitalization.none,
                  maxLength: 20,
                  inputFormatters: [
                    FilteringTextInputFormatter.allow(RegExp(r'[a-zA-Z0-9_]')),
                  ],
                  onChanged: _checkUsername,
                  decoration: InputDecoration(
                    labelText: 'Username',
                    hintText: 'Required for new accounts',
                    prefixText: '@',
                    prefixIcon: const Icon(Icons.alternate_email_rounded),
                    counterText: '',
                    helperText: _usernameFeedback ?? 'Required the first time you sign in. You can leave it blank for an existing account.',
                    helperStyle: TextStyle(
                      color: _usernameAvailable == false
                          ? const Color(0xFFB42318)
                          : _usernameAvailable == true
                          ? green
                          : const Color(0xFF667085),
                    ),
                    suffixIcon: _checkingUsername
                        ? const Padding(
                            padding: EdgeInsets.all(14),
                            child: SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            ),
                          )
                        : _usernameAvailable == true
                        ? const Icon(Icons.check_circle, color: green)
                        : _usernameAvailable == false
                        ? const Icon(
                            Icons.error_outline,
                            color: Color(0xFFB42318),
                          )
                        : null,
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
  int inboxTab = 0;
  String? browseState;
  String? browseDistrict;
  String locationLabel = 'Detecting your location…';
  bool _locationDetectionRunning = false;
  int unreadNotifications = 0;
  int _unreadRefreshVersion = 0;
  bool _deltaSyncRunning = false;
  String? _voiceDraft;
  String? _voiceSubmissionId;
  StreamSubscription<Map<String, dynamic>>? _notificationEvents;
  StreamSubscription<bool>? _pushEvents;

  void _handleHomeTabRequest() {
    final requested = _homeTabRequest.value;
    if (requested >= 0 && requested < 5 && mounted) {
      setState(() => tab = requested);
      _homeTabRequest.value = -1;
    }
  }

  @override
  void initState() {
    super.initState();
    _homeTabRequest.addListener(_handleHomeTabRequest);
    WidgetsBinding.instance.addObserver(this);
    realtime.connect();
    unawaited(_syncDeltaFeed());
    _refreshUnread();
    _notificationEvents = realtime.events.listen((_) => _refreshUnread());
    _pushEvents = pushService.events.listen((opened) {
      if (opened && mounted) {
        setState(() {
          tab = 3;
          inboxTab = 2;
        });
      } else if (!opened && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('New notification received.'),
            duration: Duration(seconds: 3),
          ),
        );
      }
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
      if (locationLabel == 'Detecting your location…' ||
          locationLabel == 'Location unavailable' ||
          locationLabel == 'Choose your area') {
        unawaited(_detectLocation());
      }
    } else if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      unawaited(realtime.disconnect());
    }
  }

  @override
  void dispose() {
    _homeTabRequest.removeListener(_handleHomeTabRequest);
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
      tab = 2;
    });
  }

  void _reportSubmitted() {
    notifyAppDataChanged();
    setState(() {
      tab = 0;
      _voiceDraft = null;
      _voiceSubmissionId = null;
    });
  }

  Future<void> _signOut() async {
    // A push-token cleanup failure must never trap the user in a session.
    try {
      await realtime.disconnect();
    } catch (_) {}
    try {
      await pushService.unregister();
    } catch (_) {}
    await widget.onSignOut();
  }

  Future<(String, String)?> _resolveCurrentLocation() async {
    if (!await Geolocator.isLocationServiceEnabled()) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Turn on GPS/location services and try again.'),
          ),
        );
      }
      return null;
    }
    var permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
    }
    if (permission == LocationPermission.deniedForever) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Location permission is blocked. Enable it in Android Settings > Apps > FixMyIndia > Permissions.',
            ),
          ),
        );
      }
      return null;
    }
    if (permission == LocationPermission.denied) return null;
    final position = await Geolocator.getCurrentPosition(
      locationSettings: const LocationSettings(
        accuracy: LocationAccuracy.high,
        timeLimit: Duration(seconds: 20),
      ),
    );
    final marks = await Geocoding().placemarkFromCoordinates(
      position.latitude,
      position.longitude,
    );
    if (marks.isEmpty) return null;
    final place = marks.first;
    final city =
        [place.locality, place.subAdministrativeArea, place.subLocality]
            .whereType<String>()
            .map((value) => value.trim())
            .firstWhere((value) => value.isNotEmpty, orElse: () => '');
    final state = place.administrativeArea?.trim() ?? '';
    if (city.isEmpty || state.isEmpty) return null;
    return (city, state);
  }

  Future<void> _detectLocation() async {
    if (_locationDetectionRunning || !mounted) return;
    _locationDetectionRunning = true;
    try {
      final result = await _resolveCurrentLocation().timeout(
        const Duration(seconds: 30),
      );
      if (!mounted) return;
      setState(() {
        if (result == null) {
          locationLabel = 'Choose your area';
          return;
        }
        browseDistrict = result.$1;
        browseState = result.$2;
        locationLabel = '${result.$1}, ${result.$2}';
      });
    } on TimeoutException {
      if (!mounted) return;
      setState(() => locationLabel = 'Location unavailable');
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Location is taking too long. You can choose your area manually.',
          ),
        ),
      );
    } catch (_) {
      if (!mounted) return;
      setState(() => locationLabel = 'Location unavailable');
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Could not detect your location. Choose your area manually.',
          ),
        ),
      );
    } finally {
      _locationDetectionRunning = false;
    }
  }

  Future<void> _chooseCity() async {
    final stateController = TextEditingController(text: browseState ?? '');
    final cityController = TextEditingController(text: browseDistrict ?? '');
    var locating = false;
    const states = <String>[
      'Andhra Pradesh',
      'Arunachal Pradesh',
      'Assam',
      'Bihar',
      'Chhattisgarh',
      'Goa',
      'Gujarat',
      'Haryana',
      'Himachal Pradesh',
      'Jharkhand',
      'Karnataka',
      'Kerala',
      'Madhya Pradesh',
      'Maharashtra',
      'Manipur',
      'Meghalaya',
      'Mizoram',
      'Nagaland',
      'Odisha',
      'Punjab',
      'Rajasthan',
      'Sikkim',
      'Tamil Nadu',
      'Telangana',
      'Tripura',
      'Uttar Pradesh',
      'Uttarakhand',
      'West Bengal',
      'Andaman and Nicobar Islands',
      'Chandigarh',
      'Dadra and Nagar Haveli and Daman and Diu',
      'Delhi',
      'Jammu and Kashmir',
      'Ladakh',
      'Lakshadweep',
      'Puducherry',
    ];
    final selected = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) => AlertDialog(
          title: const Text('Explore another city'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Autocomplete<String>(
                initialValue: TextEditingValue(text: cityController.text),
                optionsBuilder: (value) {
                  final query = value.text.trim().toLowerCase();
                  if (query.isEmpty) return const Iterable<String>.empty();
                  const places = <String>[
                    'Pune',
                    'Mumbai',
                    'Nagpur',
                    'Nashik',
                    'Thane',
                    'Kolhapur',
                    'Aurangabad',
                    'Solapur',
                    'Bhubaneswar',
                    'Cuttack',
                    'Puri',
                    'Nayagarh',
                    'Daspalla',
                    'Rourkela',
                    'Sambalpur',
                    'Berhampur',
                    'Delhi',
                    'Bengaluru',
                    'Hyderabad',
                    'Chennai',
                    'Kolkata',
                    'Ahmedabad',
                    'Jaipur',
                    'Lucknow',
                    'Patna',
                    'Ranchi',
                  ];
                  return places.where(
                    (place) => place.toLowerCase().contains(query),
                  );
                },
                onSelected: (value) => cityController.text = value,
                fieldViewBuilder: (context, controller, focusNode, onSubmit) {
                  controller.text = cityController.text;
                  controller.addListener(
                    () => cityController.text = controller.text,
                  );
                  return TextField(
                    controller: controller,
                    focusNode: focusNode,
                    decoration: const InputDecoration(
                      labelText: 'City / district',
                    ),
                  );
                },
              ),
              const SizedBox(height: 10),
              Autocomplete<String>(
                initialValue: TextEditingValue(text: stateController.text),
                optionsBuilder: (value) {
                  final query = value.text.trim().toLowerCase();
                  if (query.isEmpty) return const Iterable<String>.empty();
                  return states.where(
                    (state) => state.toLowerCase().contains(query),
                  );
                },
                onSelected: (value) => stateController.text = value,
                fieldViewBuilder: (context, controller, focusNode, onSubmit) {
                  controller.text = stateController.text;
                  controller.addListener(
                    () => stateController.text = controller.text,
                  );
                  return TextField(
                    controller: controller,
                    focusNode: focusNode,
                    decoration: const InputDecoration(labelText: 'State'),
                  );
                },
              ),
              TextButton.icon(
                onPressed: locating
                    ? null
                    : () async {
                        setDialogState(() => locating = true);
                        try {
                          final result = await _resolveCurrentLocation();
                          if (result != null) {
                            cityController.text = result.$1;
                            stateController.text = result.$2;
                            if (dialogContext.mounted) {
                              setDialogState(() {});
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                                  content: Text(
                                    'Location found: ${result.$1}, ${result.$2}',
                                  ),
                                ),
                              );
                            }
                          }
                        } catch (error) {
                          if (dialogContext.mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                content: Text('Location lookup failed: $error'),
                              ),
                            );
                          }
                        } finally {
                          if (dialogContext.mounted)
                            setDialogState(() => locating = false);
                        }
                      },
                icon: locating
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.my_location),
                label: Text(
                  locating
                      ? 'Finding your location…'
                      : 'Use my current location',
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: const Text('Apply'),
            ),
          ],
        ),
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
    stateController.dispose();
    cityController.dispose();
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
        ReportScreen(
          onSubmitted: _reportSubmitted,
          voiceTranscript: _voiceDraft,
          voiceSubmissionId: _voiceSubmissionId,
        ),
        InboxScreen(
          onNotificationsChanged: _refreshUnread,
          initialTab: inboxTab,
        ),
        ProfileScreen(
          onSignOut: _signOut,
          onUseVoiceTranscript: _useVoiceTranscript,
        ),
      ],
    ),
    bottomNavigationBar: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        StreamBuilder<bool>(
          stream: realtime.connectionEvents,
          initialData: realtime.isConnected,
          builder: (context, snapshot) {
            final connected = snapshot.data == true;
            final tint = connected
                ? const Color(0xFF16845B)
                : const Color(0xFFB7791F);
            return Container(
              height: 30,
              width: double.infinity,
              color: connected
                  ? const Color(0xFFF0F8F3)
                  : const Color(0xFFFFF8E8),
              alignment: Alignment.center,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(
                    connected ? Icons.wifi_rounded : Icons.wifi_find_rounded,
                    size: 14,
                    color: tint,
                  ),
                  const SizedBox(width: 7),
                  Text(
                    connected
                        ? 'LIVE UPDATES ACTIVE'
                        : 'RECONNECTING TO LIVE UPDATES',
                    style: TextStyle(
                      color: tint,
                      fontSize: 9,
                      letterSpacing: 0.8,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  if (!connected) ...[
                    const SizedBox(width: 7),
                    SizedBox(
                      width: 10,
                      height: 10,
                      child: CircularProgressIndicator(
                        strokeWidth: 1.5,
                        color: tint,
                      ),
                    ),
                  ],
                ],
              ),
            );
          },
        ),
        NavigationBar(
          selectedIndex: tab,
          onDestinationSelected: (value) {
            if (value != tab) notifyAppDataChanged();
            setState(() {
              tab = value;
              if (value == 3 && unreadNotifications > 0) inboxTab = 2;
            });
          },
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

class _FeedScreenState extends State<FeedScreen>
    with RealtimeRefreshMixin<FeedScreen> {
  late Future<List<dynamic>> posts;
  final FeedCache _feedCache = FeedCache();
  int feedMode = 0; // Timeline, Nearby, Following
  bool _showingCachedFeed = false;
  @override
  void initState() {
    super.initState();
    posts = _fetch();
    startRealtimeRefresh();
  }

  @override
  bool shouldRefreshForRealtimeEvent(Map<String, dynamic> event) =>
      event['type'] == 'domain_invalidation' &&
      (event['domain'] == 'post' || event['domain'] == 'profile');

  @override
  void onRealtimeRefresh() {
    setState(() {
      posts = _fetch();
    });
  }

  @override
  void didUpdateWidget(covariant FeedScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (feedMode != 2 &&
        (oldWidget.stateName != widget.stateName ||
            oldWidget.districtName != widget.districtName)) {
      posts = _fetch();
    }
  }

  Future<List<dynamic>> _fetch({int? mode}) async {
    final selectedMode = mode ?? feedMode;
    final useFollowing = selectedMode == 2;
    if (useFollowing) {
      if (mounted) setState(() => _showingCachedFeed = false);
      return api.fetchPosts(
        state: selectedMode == 1 ? widget.stateName : null,
        district: selectedMode == 1 ? widget.districtName : null,
        following: true,
      );
    }
    try {
      final rows = await api.fetchPosts(
        state: selectedMode == 1 ? widget.stateName : null,
        district: selectedMode == 1 ? widget.districtName : null,
      );
      await _feedCache.save(
        rows,
        state: selectedMode == 1 ? widget.stateName : null,
        district: selectedMode == 1 ? widget.districtName : null,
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

  Future<void> _setFeed(int mode) async {
    if (feedMode == mode) return;
    final next = _fetch(mode: mode);
    setState(() {
      feedMode = mode;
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

  Future<void> _deleteFeedPost(Map<String, dynamic> post) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Delete this post?'),
        content: const Text('The post will be removed from public view.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    try {
      await api.delete(
        '/posts/' + Uri.encodeComponent((post['id'] ?? '').toString()),
      );
      notifyAppDataChanged();
      if (mounted)
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('Post deleted.')));
    } catch (error) {
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not delete post: $error')),
        );
    }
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
                    tooltip: 'Search FixMyIndia',
                    onPressed: () => Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => const PeopleSearchScreen(),
                      ),
                    ),
                    icon: const Icon(
                      Icons.search_rounded,
                      color: ink,
                      size: 28,
                    ),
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
                  SegmentedButton<int>(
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
                      ButtonSegment(value: 0, label: Text('Timeline')),
                      ButtonSegment(value: 1, label: Text('Nearby')),
                      ButtonSegment(value: 2, label: Text('Following')),
                    ],
                    selected: {feedMode},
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
                    if (items[itemIndex] is! Map)
                      return const SizedBox.shrink();
                    final post = Map<String, dynamic>.from(
                      items[itemIndex] as Map,
                    );
                    return IssueCard(
                      post: post,
                      onDelete: post['canDelete'] == true
                          ? () => _deleteFeedPost(post)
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
  );
}

List<List<Map<String, dynamic>>> _groupNearbyMapReports(
  List<Map<String, dynamic>> reports,
) {
  // At country/region zoom, nearby reports share a coarse geographic cell.
  // The map's zoom controls let users progressively expand dense groups.
  const cellSize = 0.025;
  final groups = <String, List<Map<String, dynamic>>>{};
  for (final report in reports) {
    final point = reportMapPoint(report);
    if (point == null) continue;
    final key =
        '${(point.latitude / cellSize).floor()}:${(point.longitude / cellSize).floor()}';
    groups.putIfAbsent(key, () => []).add(report);
  }
  return groups.values.toList();
}

Future<void> _showMapReportChoices(
  BuildContext context,
  List<Map<String, dynamic>> group, {
  LatLng? origin,
}) async {
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.white,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (sheetContext) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Container(
                width: 42,
                height: 4,
                decoration: BoxDecoration(
                  color: Colors.black26,
                  borderRadius: BorderRadius.circular(8),
                ),
              ),
            ),
            const SizedBox(height: 16),
            Text(
              '${group.length} reports at this location',
              style: const TextStyle(
                color: ink,
                fontSize: 18,
                fontWeight: FontWeight.w900,
              ),
            ),
            const SizedBox(height: 8),
            Flexible(
              child: ListView.separated(
                shrinkWrap: true,
                itemCount: group.length,
                separatorBuilder: (_, __) => const Divider(height: 1),
                itemBuilder: (itemContext, index) {
                  final post = group[index];
                  final description =
                      (post['description'] ??
                              post['title'] ??
                              'Community report')
                          .toString()
                          .trim();
                  final category = (post['category'] ?? 'Report').toString();
                  final status = (post['govtStatus'] ?? 'Not yet acknowledged')
                      .toString()
                      .replaceAll('_', ' ');
                  final createdAt = DateTime.tryParse(
                    post['createdAt']?.toString() ?? '',
                  );
                  final point = reportMapPoint(post);
                  final distance = origin != null && point != null
                      ? Geolocator.distanceBetween(
                          origin.latitude,
                          origin.longitude,
                          point.latitude,
                          point.longitude,
                        )
                      : null;
                  final details = <String>[
                    category,
                    status,
                    if (createdAt != null)
                      DateFormat('d MMM yyyy').format(createdAt.toLocal()),
                    if (distance != null)
                      distance >= 1000
                          ? '${(distance / 1000).toStringAsFixed(1)} km away'
                          : '${distance.round()} m away',
                  ];
                  return ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: CircleAvatar(
                      backgroundColor: const Color(0xFFE6F4EC),
                      child: Text(
                        '${index + 1}',
                        style: const TextStyle(
                          color: green,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                    title: Text(
                      description.isEmpty ? 'Community report' : description,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: ink,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    subtitle: Text(
                      details.join(' · '),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () {
                      final navigator = Navigator.of(context);
                      Navigator.of(sheetContext).pop();
                      navigator.push(
                        MaterialPageRoute(
                          builder: (_) => ReportDetailScreen(initialPost: post),
                        ),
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

class MapExplorerScreen extends StatefulWidget {
  const MapExplorerScreen({super.key, this.stateName, this.districtName});
  final String? stateName;
  final String? districtName;
  @override
  State<MapExplorerScreen> createState() => _MapExplorerScreenState();
}

class _MapExplorerScreenState extends State<MapExplorerScreen>
    with RealtimeRefreshMixin<MapExplorerScreen> {
  final mapController = MapController();
  late Future<List<dynamic>> reports;
  LatLng? me;
  bool mapReady = false;
  bool _locating = false;
  String? _selectedReportId;
  @override
  void initState() {
    super.initState();
    _load();
    startRealtimeRefresh();
    WidgetsBinding.instance.addPostFrameCallback((_) => _locate());
  }

  @override
  bool shouldRefreshForRealtimeEvent(Map<String, dynamic> event) =>
      event['type'] == 'domain_invalidation' &&
      event['domain'] == 'post' &&
      (event['action'] == 'report_created' ||
          event['action'] == 'post_created' ||
          event['action'] == 'govt_status_changed' ||
          event['action'] == 'govt_case_event_created');

  @override
  void onRealtimeRefresh() {
    setState(_load);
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
    if (_locating) return;
    setState(() => _locating = true);
    try {
      if (!await Geolocator.isLocationServiceEnabled()) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Turn on location services to find your position.'),
            ),
          );
        }
        return;
      }
      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
      if (permission == LocationPermission.denied ||
          permission == LocationPermission.deniedForever) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text(
                'Location permission is needed to centre the map on you.',
              ),
            ),
          );
        }
        return;
      }
      final p = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          timeLimit: Duration(seconds: 12),
        ),
      );
      if (!mounted) return;
      final position = LatLng(p.latitude, p.longitude);
      setState(() => me = position);
      if (mapReady) mapController.move(position, 14);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Could not get your location. Please try again.'),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _locating = false);
    }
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
                onPressed: _locating ? null : _locate,
                icon: _locating
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: green,
                        ),
                      )
                    : const Icon(Icons.my_location, color: green),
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
                          ..._groupNearbyMapReports(items).map((group) {
                            final first = group.first;
                            final point = reportMapPoint(first)!;
                            if (group.length == 1) {
                              return Marker(
                                point: point,
                                width: 42,
                                height: 42,
                                child: IconButton(
                                  tooltip:
                                      (first['category'] ?? 'Community report')
                                          .toString(),
                                  icon: Icon(
                                    Icons.location_on,
                                    color: _selectedReportId == first['id']
                                        ? Colors.orange
                                        : green,
                                    size: _selectedReportId == first['id']
                                        ? 40
                                        : 36,
                                  ),
                                  onPressed: () {
                                    setState(
                                      () => _selectedReportId = first['id']
                                          ?.toString(),
                                    );
                                    Navigator.of(context).push(
                                      MaterialPageRoute(
                                        builder: (_) => ReportDetailScreen(
                                          initialPost: first,
                                        ),
                                      ),
                                    );
                                  },
                                ),
                              );
                            }
                            final lat =
                                group
                                    .map((p) => reportMapPoint(p)!.latitude)
                                    .reduce((a, b) => a + b) /
                                group.length;
                            final lon =
                                group
                                    .map((p) => reportMapPoint(p)!.longitude)
                                    .reduce((a, b) => a + b) /
                                group.length;
                            return Marker(
                              point: LatLng(lat, lon),
                              width: 54,
                              height: 54,
                              child: Material(
                                color: green,
                                shape: const CircleBorder(),
                                elevation: 4,
                                child: InkWell(
                                  customBorder: const CircleBorder(),
                                  onTap: () => _showMapReportChoices(
                                    context,
                                    group,
                                    origin: me,
                                  ),
                                  child: Center(
                                    child: Text(
                                      '${group.length}',
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontWeight: FontWeight.w900,
                                        fontSize: 16,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            );
                          }),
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
                  if (snapshot.connectionState == ConnectionState.waiting)
                    const Center(
                      child: Card(
                        child: Padding(
                          padding: EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 12,
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: green,
                                ),
                              ),
                              SizedBox(width: 10),
                              Text(
                                'Loading reports…',
                                style: TextStyle(
                                  color: ink,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  if (snapshot.hasError)
                    Center(
                      child: Card(
                        child: Padding(
                          padding: const EdgeInsets.all(14),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Text(
                                'Could not load map reports',
                                style: TextStyle(color: ink),
                              ),
                              TextButton.icon(
                                onPressed: () => setState(_load),
                                icon: const Icon(Icons.refresh),
                                label: const Text('Try again'),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  if (snapshot.connectionState == ConnectionState.done &&
                      !snapshot.hasError &&
                      items.isEmpty)
                    const Center(
                      child: Card(
                        child: Padding(
                          padding: EdgeInsets.all(14),
                          child: Text(
                            'No mapped reports in this area yet.',
                            style: TextStyle(color: ink),
                          ),
                        ),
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

class ReportDetailScreen extends StatefulWidget {
  const ReportDetailScreen({super.key, required this.initialPost});
  final Map<String, dynamic> initialPost;

  @override
  State<ReportDetailScreen> createState() => _ReportDetailScreenState();
}

class _ReportDetailScreenState extends State<ReportDetailScreen>
    with RealtimeRefreshMixin<ReportDetailScreen> {
  late Map<String, dynamic> _post;
  late Future<List<dynamic>> _comments;
  late Future<List<dynamic>> _events;
  bool _canDeletePost = false;

  @override
  void initState() {
    super.initState();
    _post = Map<String, dynamic>.from(widget.initialPost);
    _load();
    startRealtimeRefresh();
  }

  @override
  bool shouldRefreshForRealtimeEvent(Map<String, dynamic> event) =>
      event['type'] == 'domain_invalidation' &&
      ((event['domain'] == 'comment' && event['postId'] == _post['id']) ||
          (event['domain'] == 'post' &&
              (event['postId'] == _post['id'] ||
                  event['action'] == 'report_created' ||
                  event['action'] == 'govt_status_changed' ||
                  event['action'] == 'govt_case_event_created' ||
                  event['action'] == 'vote_changed')));

  @override
  void onRealtimeRefresh() {
    setState(_load);
  }

  void _load() {
    final id = Uri.encodeComponent((_post['id'] ?? '').toString());
    _comments = api.get('/comments/post/$id?limit=100&offset=0').then((value) {
      if (value is! List)
        throw const ApiException('Invalid comments response.');
      return value;
    });
    _events = api.get('/govt/posts/$id/events?limit=50&offset=0').then((value) {
      if (value is! List)
        throw const ApiException('Invalid timeline response.');
      return value;
    });
    api
        .get('/posts/$id')
        .then((value) {
          if (!mounted || value is! Map) return;
          setState(() {
            _post = Map<String, dynamic>.from(value);
            _canDeletePost = value['canDelete'] == true;
          });
        })
        .catchError((_) {});
  }

  Future<void> _refresh() async {
    setState(_load);
    await Future.wait([_comments, _events]);
  }

  Future<void> _deletePost() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Delete this post?'),
        content: const Text(
          'The post will be removed from public view. This action will be recorded for moderation audit.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    try {
      await api.delete(
        '/posts/${Uri.encodeComponent((_post['id'] ?? '').toString())}',
      );
      notifyAppDataChanged();
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Post deleted.')));
      Navigator.of(context).pop(true);
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Could not delete post: $error')));
    }
  }

  Future<void> _openDiscussion() async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (_) => CommentsSheet(postId: (_post['id'] ?? '').toString()),
    );
    if (mounted) await _refresh();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Report details'),
      actions: [
        IconButton(
          tooltip: 'Report this report',
          onPressed: () =>
              _showReportPostDialog(context, (_post['id'] ?? '').toString()),
          icon: const Icon(Icons.flag_outlined),
        ),
        if (_canDeletePost)
          IconButton(
            tooltip: 'Delete post',
            onPressed: _deletePost,
            icon: const Icon(Icons.delete_outline),
          ),
      ],
    ),
    body: RefreshIndicator(
      onRefresh: _refresh,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 28),
        children: [
          IssueCard(
            post: _post,
            showOptions: false,
            onDelete: _canDeletePost ? _deletePost : null,
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 18, 8, 8),
            child: Row(
              children: [
                const Expanded(
                  child: Text(
                    'Discussion',
                    style: TextStyle(
                      color: ink,
                      fontSize: 19,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                ),
                TextButton.icon(
                  onPressed: _openDiscussion,
                  icon: const Icon(Icons.add_comment_outlined, size: 18),
                  label: const Text('Add comment'),
                ),
              ],
            ),
          ),
          FutureBuilder<List<dynamic>>(
            future: _comments,
            builder: (context, snapshot) {
              if (snapshot.connectionState == ConnectionState.waiting)
                return const Center(
                  child: Padding(
                    padding: EdgeInsets.all(18),
                    child: CircularProgressIndicator(color: green),
                  ),
                );
              if (snapshot.hasError)
                return TextButton.icon(
                  onPressed: _refresh,
                  icon: const Icon(Icons.refresh),
                  label: const Text('Comments unavailable. Retry'),
                );
              final rows = snapshot.data ?? [];
              if (rows.isEmpty)
                return const Padding(
                  padding: EdgeInsets.all(12),
                  child: Text(
                    'No comments yet. Start the discussion from the report card.',
                  ),
                );
              return Column(
                children: rows.map((item) {
                  final comment = item is Map
                      ? Map<String, dynamic>.from(item)
                      : <String, dynamic>{};
                  final commentUser = comment['user'];
                  final author = commentUser is Map
                      ? ((commentUser['displayName'] ??
                                commentUser['username'] ??
                                'Community member')
                            .toString())
                      : 'Community member';
                  final avatarPath = commentUser is Map
                      ? (commentUser['avatarPath'] ?? '').toString()
                      : '';
                  final avatar = _avatarImage(avatarPath);
                  final replies = comment['replies'] is List
                      ? comment['replies'] as List
                      : const [];
                  return Card(
                    color: Colors.white,
                    elevation: 0,
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          ListTile(
                            contentPadding: EdgeInsets.zero,
                            leading: CircleAvatar(
                              backgroundColor: const Color(0xFFE6F4EC),
                              backgroundImage: avatar,
                              child: avatar == null
                                  ? const Icon(
                                      Icons.person_outline,
                                      color: green,
                                    )
                                  : null,
                            ),
                            title: Text(
                              author,
                              style: const TextStyle(
                                color: ink,
                                fontWeight: FontWeight.w800,
                                fontSize: 13,
                              ),
                            ),
                            subtitle: Padding(
                              padding: const EdgeInsets.only(top: 5),
                              child: Text(
                                (comment['text'] ?? comment['content'] ?? '')
                                    .toString(),
                              ),
                            ),
                          ),
                          Padding(
                            padding: const EdgeInsets.only(left: 56, bottom: 5),
                            child: Row(
                              children: [
                                Text(
                                  '♡ ${comment['likeCount'] ?? 0}',
                                  style: const TextStyle(
                                    color: Colors.red,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                const SizedBox(width: 16),
                                Text(
                                  '↳ ${comment['replyCount'] ?? replies.length} replies',
                                  style: const TextStyle(
                                    color: green,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                const Spacer(),
                                TextButton(
                                  onPressed: _openDiscussion,
                                  child: const Text('Open thread'),
                                ),
                              ],
                            ),
                          ),
                          ...replies.map((rawReply) {
                            final reply = rawReply is Map
                                ? Map<String, dynamic>.from(rawReply)
                                : <String, dynamic>{};
                            final replyUser = reply['user'];
                            final replyAvatar = _avatarImage(
                              replyUser is Map ? replyUser['avatarPath'] : null,
                            );
                            final replyAuthor = replyUser is Map
                                ? (replyUser['displayName'] ??
                                          replyUser['username'] ??
                                          'Neighbour')
                                      .toString()
                                : 'Neighbour';
                            return Padding(
                              padding: const EdgeInsets.only(left: 42, top: 5),
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  CircleAvatar(
                                    radius: 14,
                                    backgroundColor: const Color(0xFFE6F4EC),
                                    backgroundImage: replyAvatar,
                                    child: replyAvatar == null
                                        ? const Icon(
                                            Icons.person_outline,
                                            size: 15,
                                            color: green,
                                          )
                                        : null,
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          replyAuthor,
                                          style: const TextStyle(
                                            fontWeight: FontWeight.w700,
                                            fontSize: 12,
                                          ),
                                        ),
                                        Text((reply['text'] ?? '').toString()),
                                        Text(
                                          '♡ ${reply['likeCount'] ?? 0}',
                                          style: const TextStyle(
                                            color: Colors.red,
                                            fontSize: 11,
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            );
                          }),
                        ],
                      ),
                    ),
                  );
                }).toList(),
              );
            },
          ),
          const Padding(
            padding: EdgeInsets.fromLTRB(8, 22, 8, 8),
            child: Text(
              'Government timeline',
              style: TextStyle(
                color: ink,
                fontSize: 19,
                fontWeight: FontWeight.w900,
              ),
            ),
          ),
          FutureBuilder<List<dynamic>>(
            future: _events,
            builder: (context, snapshot) {
              if (snapshot.connectionState == ConnectionState.waiting)
                return const Center(
                  child: Padding(
                    padding: EdgeInsets.all(18),
                    child: CircularProgressIndicator(color: green),
                  ),
                );
              if (snapshot.hasError)
                return TextButton.icon(
                  onPressed: _refresh,
                  icon: const Icon(Icons.refresh),
                  label: const Text('Timeline unavailable. Retry'),
                );
              final rows = snapshot.data ?? [];
              if (rows.isEmpty)
                return const Padding(
                  padding: EdgeInsets.all(12),
                  child: Text('No official updates have been recorded yet.'),
                );
              return Column(
                children: rows.map((item) {
                  final event = item is Map
                      ? Map<String, dynamic>.from(item)
                      : <String, dynamic>{};
                  final type = (event['eventType'] ?? 'case update')
                      .toString()
                      .replaceAll('_', ' ');
                  final date = DateTime.tryParse(
                    (event['createdAt'] ?? '').toString(),
                  )?.toLocal();
                  return Card(
                    color: Colors.white,
                    elevation: 0,
                    child: ListTile(
                      leading: const Icon(
                        Icons.verified_outlined,
                        color: green,
                      ),
                      title: Text(
                        type,
                        style: const TextStyle(
                          color: ink,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      subtitle: Text(
                        date == null
                            ? 'Date unavailable'
                            : DateFormat('d MMM yyyy · h:mm a').format(date),
                      ),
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

class MapOperationsScreen extends StatefulWidget {
  const MapOperationsScreen({super.key, this.stateName, this.districtName});
  final String? stateName;
  final String? districtName;
  @override
  State<MapOperationsScreen> createState() => _MapOperationsScreenState();
}

class _MapOperationsScreenState extends State<MapOperationsScreen>
    with RealtimeRefreshMixin<MapOperationsScreen> {
  final mapController = MapController();
  final searchController = TextEditingController();
  final searchFieldFocus = FocusNode();
  late Future<List<dynamic>> reports;
  LatLng? me;
  bool showReports = true;
  bool showMyLocation = true;
  String category = 'All categories';
  List<String> availableCategories = const ['All categories'];
  bool mapReady = false;
  String? _selectedReportId;

  @override
  void initState() {
    super.initState();
    _load();
    startRealtimeRefresh();
    WidgetsBinding.instance.addPostFrameCallback((_) => _locate());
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
    searchFieldFocus.dispose();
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
    setState(() => _selectedReportId = p['id']?.toString());
    Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => ReportDetailScreen(initialPost: p)),
    );
  }

  @override
  Widget build(BuildContext context) => Material(
    color: canvas,
    child: SafeArea(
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
                        style: TextStyle(
                          color: Color(0xFF667085),
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: 'Search reports, categories or areas',
                  onPressed: () =>
                      FocusScope.of(context).requestFocus(searchFieldFocus),
                  icon: const Icon(Icons.search_rounded, color: ink),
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
                  focusNode: searchFieldFocus,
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
                              FilterChip(
                                label: const Text('Reports'),
                                selected: showReports,
                                onSelected: (v) =>
                                    setState(() => showReports = v),
                                visualDensity: VisualDensity.compact,
                              ),
                            ],
                          ),
                        ),
                        SizedBox(
                          height: 30,
                          child: Row(
                            children: [
                              FilterChip(
                                label: const Text('Me'),
                                selected: showMyLocation,
                                onSelected: (v) =>
                                    setState(() => showMyLocation = v),
                                visualDensity: VisualDensity.compact,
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
                          userAgentPackageName:
                              'in.fixmyindia.fixmyindia_mobile',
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
                              ..._groupNearbyMapReports(items).map((group) {
                                final first = group.first;
                                final point = reportMapPoint(first)!;
                                if (group.length == 1) {
                                  return Marker(
                                    point: point,
                                    width: 42,
                                    height: 42,
                                    child: IconButton(
                                      tooltip:
                                          (first['category'] ??
                                                  'Community report')
                                              .toString(),
                                      icon: Icon(
                                        Icons.location_on,
                                        color: _selectedReportId == first['id']
                                            ? Colors.orange
                                            : green,
                                        size: _selectedReportId == first['id']
                                            ? 40
                                            : 36,
                                      ),
                                      onPressed: () => _openReport(first),
                                    ),
                                  );
                                }
                                final lat =
                                    group
                                        .map((p) => reportMapPoint(p)!.latitude)
                                        .reduce((a, b) => a + b) /
                                    group.length;
                                final lon =
                                    group
                                        .map(
                                          (p) => reportMapPoint(p)!.longitude,
                                        )
                                        .reduce((a, b) => a + b) /
                                    group.length;
                                return Marker(
                                  point: LatLng(lat, lon),
                                  width: 54,
                                  height: 54,
                                  child: Material(
                                    color: green,
                                    shape: const CircleBorder(),
                                    elevation: 4,
                                    child: InkWell(
                                      customBorder: const CircleBorder(),
                                      onTap: () => _showMapReportChoices(
                                        context,
                                        group,
                                        origin: me,
                                      ),
                                      child: Center(
                                        child: Text(
                                          '${group.length}',
                                          style: const TextStyle(
                                            color: Colors.white,
                                            fontWeight: FontWeight.w900,
                                            fontSize: 16,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                );
                              }),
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
                              BoxShadow(
                                color: Color(0x18000000),
                                blurRadius: 12,
                              ),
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
  bool peerOnline = false;
  bool peerTyping = false;
  bool _typingSent = false;
  Timer? _typingStopTimer;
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
      final type = event['type']?.toString();
      final messageId = event['messageId']?.toString();
      if (conversationId != widget.conversationId || !mounted) return;
      if (type == 'presence_snapshot') {
        final presence = event['presence'];
        if (presence is Map) {
          setState(() => peerOnline = presence[widget.peerId] == true);
        }
        return;
      }
      if (type == 'presence' && event['userId']?.toString() == widget.peerId) {
        setState(() => peerOnline = event['online'] == true);
        return;
      }
      if ((type == 'typing_start' || type == 'typing_stop') &&
          event['userId']?.toString() == widget.peerId) {
        setState(() => peerTyping = type == 'typing_start');
        return;
      }
      if (messageId != null && messageId.isNotEmpty && type != 'message_read') {
        realtime.acknowledge(messageId, read: true);
      }
      if (type == 'message' ||
          type == 'message_created' ||
          type == 'message_delivered' ||
          type == 'message_read') {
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
      realtime.subscribePresence(widget.conversationId);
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

  void _handleTyping(String value) {
    final typing = value.trim().isNotEmpty;
    if (typing && !_typingSent) {
      _typingSent = true;
      realtime.sendTyping(widget.conversationId, typing: true);
    }
    _typingStopTimer?.cancel();
    if (typing) {
      _typingStopTimer = Timer(const Duration(seconds: 3), () {
        if (_typingSent) {
          _typingSent = false;
          realtime.sendTyping(widget.conversationId, typing: false);
        }
      });
    } else if (_typingSent) {
      _typingSent = false;
      realtime.sendTyping(widget.conversationId, typing: false);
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
    final action = await _actionQueue.find(scope: scope, kind: 'text-message');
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
      _handleTyping('');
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
    _typingStopTimer?.cancel();
    if (_typingSent) realtime.sendTyping(widget.conversationId, typing: false);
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
      title: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            widget.peerName,
            style: const TextStyle(color: ink, fontWeight: FontWeight.w800),
          ),
          Text(
            peerTyping ? 'typing…' : (peerOnline ? 'online' : 'offline'),
            style: TextStyle(
              color: peerTyping ? green : const Color(0xFF667085),
              fontSize: 11,
              fontWeight: peerTyping ? FontWeight.w700 : FontWeight.w400,
            ),
          ),
        ],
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
                        onChanged: _handleTyping,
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

class PeopleSearchScreen extends StatefulWidget {
  const PeopleSearchScreen({super.key});

  @override
  State<PeopleSearchScreen> createState() => _PeopleSearchScreenState();
}

class _PeopleSearchScreenState extends State<PeopleSearchScreen> {
  ImageProvider? _searchAvatar(dynamic path) => _avatarImage(path);

  final controller = TextEditingController();
  Future<List<dynamic>> results = Future.value(const []);
  bool searched = false;
  bool busy = false;
  final List<String> recentSearches = [];
  bool recentLoaded = false;

  Future<File> _recentSearchFile() async {
    final dir = await getApplicationSupportDirectory();
    return File('${dir.path}/fmi_recent_people_searches.json');
  }

  Future<void> _loadRecentSearches() async {
    try {
      final file = await _recentSearchFile();
      if (await file.exists()) {
        final decoded = jsonDecode(await file.readAsString());
        if (decoded is List) {
          recentSearches
            ..clear()
            ..addAll(
              decoded
                  .whereType<String>()
                  .map((v) => v.trim())
                  .where((v) => v.isNotEmpty)
                  .take(8),
            );
        }
      }
    } catch (_) {}
    recentLoaded = true;
    if (mounted) setState(() {});
  }

  Future<void> _saveRecentSearches() async {
    try {
      final file = await _recentSearchFile();
      await file.writeAsString(jsonEncode(recentSearches), flush: true);
    } catch (_) {}
  }

  @override
  void initState() {
    super.initState();
    unawaited(_loadRecentSearches());
  }

  Future<void> search() async {
    final q = controller.text.trim();
    if (q.length < 2) return;
    setState(() {
      recentSearches.remove(q);
      recentSearches.insert(0, q);
      if (recentSearches.length > 8) recentSearches.removeLast();
      searched = true;
      results = api
          .get(
            '/users/search?q=${Uri.encodeQueryComponent(q)}&limit=50&offset=0',
          )
          .then((v) => v is List ? v : <dynamic>[]);
    });
    unawaited(_saveRecentSearches());
  }

  Future<void> requestMessage(Map<String, dynamic> user) async {
    setState(() => busy = true);
    try {
      await api.startConversation(user['id'].toString());
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Message request sent to ${user['displayName'] ?? user['username'] ?? 'neighbour'}.',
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
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      leading: IconButton(
        icon: const Icon(Icons.arrow_back_rounded),
        onPressed: () => Navigator.pop(context),
      ),
      titleSpacing: 0,
      title: Padding(
        padding: const EdgeInsets.only(right: 14),
        child: Container(
          height: 50,
          decoration: BoxDecoration(
            color: Theme.of(context).colorScheme.surface,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: const Color(0xFFDCE7E1)),
          ),
          child: TextField(
            controller: controller,
            autofocus: true,
            textInputAction: TextInputAction.search,
            onSubmitted: (_) => search(),
            decoration: InputDecoration(
              hintText: 'Search people, usernames...',
              border: InputBorder.none,
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 16,
                vertical: 14,
              ),
              hintStyle: const TextStyle(
                color: Color(0xFF87918D),
                fontSize: 15,
              ),
              suffixIcon: IconButton(
                tooltip: 'Search',
                onPressed: search,
                icon: const Icon(Icons.search_rounded, color: green),
              ),
            ),
          ),
        ),
      ),
    ),
    body: !searched
        ? ListView(
            padding: const EdgeInsets.fromLTRB(18, 14, 18, 24),
            children: [
              Card(
                margin: const EdgeInsets.only(bottom: 14),
                child: ListTile(
                  leading: const CircleAvatar(
                    backgroundColor: Color(0xFFDDF2E7),
                    child: Icon(Icons.groups_2_outlined, color: green),
                  ),
                  title: const Text('Discover organisations'),
                  subtitle: const Text(
                    'Find verified communities, NGOs and local groups',
                  ),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => const OrganizationDirectoryScreen(),
                    ),
                  ),
                ),
              ),
              Row(
                children: [
                  const Expanded(
                    child: Text(
                      'Recent',
                      style: TextStyle(
                        color: ink,
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  if (recentSearches.isNotEmpty)
                    TextButton(
                      onPressed: () {
                        setState(recentSearches.clear);
                        unawaited(_saveRecentSearches());
                      },
                      child: const Text('Clear all'),
                    ),
                ],
              ),
              if (recentSearches.isEmpty)
                const Padding(
                  padding: EdgeInsets.only(top: 70),
                  child: MessageState(
                    icon: Icons.search_rounded,
                    title: 'Discover your community',
                    message: 'Search by a person’s name or username to find their public profile.',
                  ),
                )
              else
                ...recentSearches.map(
                  (q) => ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const CircleAvatar(
                      backgroundColor: Color(0xFFE8F5EF),
                      child: Icon(Icons.history, color: green),
                    ),
                    title: Text(
                      q,
                      style: const TextStyle(
                        fontWeight: FontWeight.w600,
                        color: ink,
                      ),
                    ),
                    onTap: () {
                      controller.text = q;
                      search();
                    },
                    trailing: IconButton(
                      tooltip: 'Remove recent search',
                      icon: const Icon(
                        Icons.close_rounded,
                        color: Color(0xFF87918D),
                      ),
                      onPressed: () {
                        setState(() => recentSearches.remove(q));
                        unawaited(_saveRecentSearches());
                      },
                    ),
                  ),
                ),
            ],
          )
        : FutureBuilder<List<dynamic>>(
            future: results,
            builder: (context, snapshot) {
              if (snapshot.connectionState == ConnectionState.waiting)
                return const Center(
                  child: CircularProgressIndicator(color: green),
                );
              if (snapshot.hasError)
                return Center(
                  child: Text('Search unavailable: ${snapshot.error}'),
                );
              final rows = snapshot.data ?? const [];
              if (rows.isEmpty)
                return const MessageState(
                  icon: Icons.search_off_rounded,
                  title: 'No people found',
                  message: 'Try another name or username.',
                );
              return ListView.separated(
                padding: const EdgeInsets.symmetric(vertical: 8),
                itemCount: rows.length,
                separatorBuilder: (_, _) =>
                    const Divider(height: 1, indent: 70),
                itemBuilder: (context, index) {
                  final user = rows[index] is Map
                      ? Map<String, dynamic>.from(rows[index] as Map)
                      : <String, dynamic>{};
                  return ListTile(
                    onTap: user['id'] is String
                        ? () => Navigator.of(context).push(
                            MaterialPageRoute(
                              builder: (_) => PublicProfileScreen(
                                userId: user['id'] as String,
                              ),
                            ),
                          )
                        : null,
                    leading: CircleAvatar(
                      backgroundColor: const Color(0xFFDDF2E7),
                      backgroundImage: _searchAvatar(user['avatarPath']),
                      child: _searchAvatar(user['avatarPath']) == null
                          ? const Icon(Icons.person, color: green)
                          : null,
                    ),
                    title: Text(
                      (user['displayName'] ?? 'Neighbour').toString(),
                      style: const TextStyle(
                        color: ink,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    subtitle: Text('@${user['username'] ?? 'unknown'}'),
                    trailing: FilledButton.tonal(
                      onPressed: busy ? null : () => requestMessage(user),
                      child: const Text('Message'),
                    ),
                  );
                },
              );
            },
          ),
  );
}

class OrganizationDirectoryScreen extends StatefulWidget {
  const OrganizationDirectoryScreen({super.key});
  @override
  State<OrganizationDirectoryScreen> createState() =>
      _OrganizationDirectoryScreenState();
}

class _OrganizationDirectoryScreenState
    extends State<OrganizationDirectoryScreen> {
  final controller = TextEditingController();
  Future<List<dynamic>> results = api
      .get('/initiatives/organizations/directory?limit=50&offset=0')
      .then((v) => v is List ? v : <dynamic>[]);
  bool loading = false;

  void search() {
    final q = controller.text.trim();
    setState(() {
      loading = true;
      results = api
          .get(
            '/initiatives/organizations/directory?search=${Uri.encodeQueryComponent(q)}&limit=50&offset=0',
          )
          .then((v) => v is List ? v : <dynamic>[])
          .whenComplete(() {
            if (mounted) setState(() => loading = false);
          });
    });
  }

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Discover organisations')),
    body: Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
          child: TextField(
            controller: controller,
            textInputAction: TextInputAction.search,
            onSubmitted: (_) => search(),
            decoration: InputDecoration(
              hintText: 'Search communities, NGOs, schools...',
              prefixIcon: const Icon(Icons.search, color: green),
              suffixIcon: IconButton(
                onPressed: search,
                icon: const Icon(Icons.arrow_forward, color: green),
              ),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(16),
              ),
            ),
          ),
        ),
        Expanded(
          child: FutureBuilder<List<dynamic>>(
            future: results,
            builder: (context, snapshot) {
              if (snapshot.connectionState == ConnectionState.waiting ||
                  loading)
                return const Center(
                  child: CircularProgressIndicator(color: green),
                );
              if (snapshot.hasError)
                return Center(
                  child: Text(
                    'Could not load organisations: ${snapshot.error}',
                  ),
                );
              final rows = snapshot.data ?? const [];
              if (rows.isEmpty)
                return const MessageState(
                  icon: Icons.groups_outlined,
                  title: 'No verified organisations found',
                  message: 'Try another name or check back as more communities join FixMyIndia.',
                );
              return ListView.separated(
                padding: const EdgeInsets.fromLTRB(14, 4, 14, 24),
                itemCount: rows.length,
                separatorBuilder: (_, _) => const SizedBox(height: 8),
                itemBuilder: (context, index) {
                  final org = Map<String, dynamic>.from(rows[index] as Map);
                  return Card(
                    child: ListTile(
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 8,
                      ),
                      leading: const CircleAvatar(
                        backgroundColor: Color(0xFFDDF2E7),
                        child: Icon(Icons.groups_2, color: green),
                      ),
                      title: Text(
                        (org['name'] ?? 'Organisation').toString(),
                        style: const TextStyle(
                          fontWeight: FontWeight.w800,
                          color: ink,
                        ),
                      ),
                      subtitle: Text(
                        '${(org['organizationType'] ?? 'community').toString().toUpperCase()} • ${org['district'] ?? ''}, ${org['state'] ?? ''}\n${org['initiativeCount'] ?? 0} initiatives',
                      ),
                      isThreeLine: true,
                      trailing: const Icon(Icons.chevron_right_rounded),
                      onTap: () => Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => OrganizationPublicProfileScreen(
                            organizationId: org['id'].toString(),
                          ),
                        ),
                      ),
                    ),
                  );
                },
              );
            },
          ),
        ),
      ],
    ),
  );
}

class OrganizationPublicProfileScreen extends StatefulWidget {
  const OrganizationPublicProfileScreen({
    super.key,
    required this.organizationId,
  });
  final String organizationId;
  @override
  State<OrganizationPublicProfileScreen> createState() =>
      _OrganizationPublicProfileScreenState();
}

class _OrganizationPublicProfileScreenState
    extends State<OrganizationPublicProfileScreen> {
  late Future<dynamic> profile;
  @override
  void initState() {
    super.initState();
    profile = api.get('/initiatives/organizations/${widget.organizationId}');
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Community profile')),
    body: FutureBuilder<dynamic>(
      future: profile,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting)
          return const Center(child: CircularProgressIndicator(color: green));
        if (snapshot.hasError || snapshot.data is! Map)
          return MessageState(
            icon: Icons.groups_outlined,
            title: 'Organisation unavailable',
            message:
                snapshot.error?.toString() ??
                'This organisation profile is unavailable.',
          );
        final org = Map<String, dynamic>.from(snapshot.data as Map);
        final initiatives = (org['initiatives'] as List?) ?? const [];
        return ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Container(
              padding: const EdgeInsets.all(22),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(20),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const CircleAvatar(
                    radius: 34,
                    backgroundColor: Color(0xFFDDF2E7),
                    child: Icon(Icons.groups_2, color: green, size: 34),
                  ),
                  const SizedBox(height: 14),
                  Text(
                    (org['name'] ?? 'Organisation').toString(),
                    style: const TextStyle(
                      color: ink,
                      fontSize: 22,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Row(
                    children: [
                      const Icon(Icons.verified, color: green, size: 16),
                      const SizedBox(width: 5),
                      const Text(
                        'Verified organisation',
                        style: TextStyle(
                          color: green,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text((org['description'] ?? '').toString()),
                  const SizedBox(height: 12),
                  Text(
                    '${org['district'] ?? ''}, ${org['state'] ?? ''} • ${org['memberCount'] ?? 0} members • ${org['initiativeCount'] ?? 0} initiatives',
                    style: const TextStyle(color: Color(0xFF667085)),
                  ),
                  if (org['focusAreas'] is List &&
                      (org['focusAreas'] as List).isNotEmpty) ...[
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: (org['focusAreas'] as List)
                          .map((v) => Chip(label: Text(v.toString())))
                          .toList(),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 20),
            const Text(
              'Community initiatives',
              style: TextStyle(
                color: ink,
                fontSize: 18,
                fontWeight: FontWeight.w900,
              ),
            ),
            const SizedBox(height: 8),
            if (initiatives.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 20),
                child: Text(
                  'This organisation has not published any initiatives yet.',
                ),
              ),
            ...initiatives.whereType<Map>().map(
              (item) => Card(
                child: ListTile(
                  leading: const CircleAvatar(
                    backgroundColor: Color(0xFFDDF2E7),
                    child: Icon(Icons.volunteer_activism, color: green),
                  ),
                  title: Text(
                    (item['title'] ?? 'Initiative').toString(),
                    style: const TextStyle(fontWeight: FontWeight.w800),
                  ),
                  subtitle: Text((item['summary'] ?? '').toString()),
                  onTap: item['id'] is String
                      ? () => Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) => InitiativeDetailScreen(
                              initiative: Map<String, dynamic>.from(item),
                            ),
                          ),
                        )
                      : null,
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
  const InboxScreen({
    super.key,
    required this.onNotificationsChanged,
    this.initialTab = 0,
  });
  final VoidCallback onNotificationsChanged;
  final int initialTab;
  @override
  State<InboxScreen> createState() => _InboxScreenState();
}

class _InboxScreenState extends State<InboxScreen>
    with SingleTickerProviderStateMixin {
  late final TabController tabs = TabController(
    length: 3,
    vsync: this,
    initialIndex: widget.initialTab.clamp(0, 2).toInt(),
  );
  late Future<dynamic> conversations;
  late Future<dynamic> requests;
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
      final type = event['type']?.toString() ?? '';
      final isInboxEvent =
          type == 'notification' ||
          type == 'message' ||
          type == 'message_created' ||
          type == 'message_request' ||
          type == 'conversation_updated' ||
          type == 'message_delivered' ||
          type == 'message_read';
      if (isInboxEvent && mounted) setState(refresh);
    });
  }

  @override
  void didUpdateWidget(covariant InboxScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.initialTab != widget.initialTab &&
        tabs.index != widget.initialTab.clamp(0, 2).toInt()) {
      tabs.animateTo(widget.initialTab.clamp(0, 2).toInt());
      setState(refresh);
    }
  }

  String _notificationTitle(Map<String, dynamic> notification) {
    final explicit = notification['title']?.toString().trim();
    if (explicit != null && explicit.isNotEmpty) return explicit;
    const labels = {
      'kyc_review': 'Identity verification',
      'kyc_appeal_review': 'KYC appeal reviewed',
      'message_request': 'New message request',
      'dm': 'New message',
      'follow': 'New follower',
      'comment': 'New comment',
      'reply': 'New reply',
      'mention': 'You were mentioned',
    };
    final type = notification['type']?.toString() ?? '';
    if (type == 'kyc_review') {
      final data = notification['data'];
      if (data is Map && data['status'] == 'verified') {
        return 'Identity verification approved';
      }
      if (data is Map && data['status'] == 'rejected') {
        return 'Identity verification needs attention';
      }
    }
    return labels[type] ??
        type
            .replaceAll('_', ' ')
            .split(' ')
            .map((word) {
              if (word.isEmpty) return word;
              return '${word[0].toUpperCase()}${word.substring(1)}';
            })
            .join(' ');
  }

  void refresh() {
    conversations = api.get('/chat/conversations');
    requests = api.get('/chat/requests');
    notifications = _loadNotifications();
  }

  Future<void> _decideRequest(Map<String, dynamic> request, bool accept) async {
    final id = request['id']?.toString();
    final peer = request['otherUser'];
    if (id == null || peer is! Map) return;
    try {
      await api.post(
        '/chat/requests/$id/${accept ? 'accept' : 'reject'}',
        const {},
      );
      if (!mounted) return;
      setState(refresh);
      if (accept && peer['id'] is String) {
        await Navigator.of(context).push(
          MaterialPageRoute(
            builder: (_) => ChatConversationScreen(
              conversationId: id,
              peerId: peer['id'] as String,
              peerName: (peer['displayName'] ?? peer['username'] ?? 'Neighbour')
                  .toString(),
            ),
          ),
        );
      }
    } catch (e) {
      if (mounted)
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(e.toString())));
    }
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
                tooltip: 'Find people to message',
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute(builder: (_) => const PeopleSearchScreen()),
                ),
                icon: const Icon(Icons.search_rounded, color: ink),
              ),
            ],
          ),
        ),
        TabBar(
          controller: tabs,
          labelColor: green,
          tabs: const [
            Tab(text: 'Messages'),
            Tab(text: 'Requests'),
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
                future: requests,
                builder: (context, snapshot) {
                  if (snapshot.connectionState == ConnectionState.waiting) {
                    return const Center(
                      child: CircularProgressIndicator(color: green),
                    );
                  }
                  if (snapshot.hasError) {
                    return Center(
                      child: Text('Requests unavailable: ${snapshot.error}'),
                    );
                  }
                  final rows = snapshot.data is List
                      ? snapshot.data as List
                      : const [];
                  if (rows.isEmpty) {
                    return const MessageState(
                      icon: Icons.mark_chat_unread_outlined,
                      title: 'No message requests',
                      message: 'Requests from people you have not connected with will show here.',
                    );
                  }
                  return ListView.separated(
                    padding: const EdgeInsets.all(12),
                    itemCount: rows.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 8),
                    itemBuilder: (context, index) {
                      final row = rows[index] is Map
                          ? Map<String, dynamic>.from(rows[index] as Map)
                          : <String, dynamic>{};
                      final peer = row['otherUser'] is Map
                          ? Map<String, dynamic>.from(row['otherUser'] as Map)
                          : <String, dynamic>{};
                      return Card(
                        child: Padding(
                          padding: const EdgeInsets.all(12),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              ListTile(
                                contentPadding: EdgeInsets.zero,
                                leading: const CircleAvatar(
                                  backgroundColor: Color(0xFFDDF2E7),
                                  child: Icon(Icons.person, color: green),
                                ),
                                title: Text(
                                  (peer['displayName'] ??
                                          peer['username'] ??
                                          'Neighbour')
                                      .toString(),
                                  style: const TextStyle(
                                    color: ink,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                                subtitle: Text(
                                  '@${peer['username'] ?? 'neighbour'} wants to message you',
                                ),
                              ),
                              Row(
                                children: [
                                  Expanded(
                                    child: OutlinedButton(
                                      onPressed: () =>
                                          _decideRequest(row, false),
                                      child: const Text('Delete'),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: FilledButton(
                                      onPressed: () =>
                                          _decideRequest(row, true),
                                      child: const Text('Accept'),
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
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
                      final actor = n['actor'] is Map
                          ? Map<String, dynamic>.from(n['actor'] as Map)
                          : <String, dynamic>{};
                      final actorId = actor['id']?.toString();
                      final avatarPath = actor['avatarPath']?.toString() ?? '';
                      final avatar = avatarPath.isEmpty
                          ? null
                          : (avatarPath.startsWith('http')
                                ? avatarPath
                                : api.apiBaseUrl +
                                      (avatarPath.startsWith('/')
                                          ? avatarPath
                                          : '/$avatarPath'));
                      return ListTile(
                        leading: GestureDetector(
                          onTap: actorId == null
                              ? null
                              : () => Navigator.of(context).push(
                                  MaterialPageRoute(
                                    builder: (_) =>
                                        PublicProfileScreen(userId: actorId),
                                  ),
                                ),
                          child: CircleAvatar(
                            backgroundColor: green.withValues(alpha: 0.12),
                            backgroundImage: avatar != null && avatar.isNotEmpty
                                ? NetworkImage(avatar)
                                : null,
                            child: avatar == null || avatar.isEmpty
                                ? const Icon(Icons.person_outline, color: green)
                                : null,
                          ),
                        ),
                        title: Text(_notificationTitle(n)),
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
                          final data = n['data'] is Map
                              ? Map<String, dynamic>.from(n['data'] as Map)
                              : <String, dynamic>{};
                          if (actorId != null && n['type'] == 'follow') {
                            await Navigator.of(context).push(
                              MaterialPageRoute(
                                builder: (_) =>
                                    PublicProfileScreen(userId: actorId),
                              ),
                            );
                          } else if (n['type'] == 'report_update' &&
                              data['reportId'] != null) {
                            await Navigator.of(context).push(
                              MaterialPageRoute(
                                builder: (_) => ReportOutcomeScreen(
                                  reportId: data['reportId'].toString(),
                                ),
                              ),
                            );
                          } else if (n['type'] ==
                              'initiative_contribution_claim') {
                            await Navigator.of(context).push(
                              MaterialPageRoute(
                                builder: (_) =>
                                    const IncomingContributionClaimsScreen(),
                              ),
                            );
                          } else if (n['type'] ==
                              'initiative_contribution_response') {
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
                          } else if (data['postId'] != null &&
                              data['postId'].toString().isNotEmpty) {
                            try {
                              final postId = data['postId'].toString();
                              final post = await api.get(
                                '/posts/${Uri.encodeComponent(postId)}',
                              );
                              if (!context.mounted) return;
                              if (post is Map) {
                                await Navigator.of(context).push(
                                  MaterialPageRoute(
                                    builder: (_) => ReportDetailScreen(
                                      initialPost: Map<String, dynamic>.from(
                                        post,
                                      ),
                                    ),
                                  ),
                                );
                              }
                            } catch (error) {
                              if (context.mounted) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(
                                    content: Text(
                                      'Could not open this update: $error',
                                    ),
                                  ),
                                );
                              }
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

class PostMediaGallery extends StatelessWidget {
  const PostMediaGallery({super.key, required this.post});
  final Map<String, dynamic> post;

  String _url(String path) =>
      path.startsWith('http://') || path.startsWith('https://')
      ? path
      : '${api.apiBaseUrl}${path.startsWith('/') ? path : '/$path'}';

  List<Map<String, dynamic>> get _items {
    final result = <Map<String, dynamic>>[];
    final primary = (post['imageUrl'] ?? '').toString();
    if (primary.isNotEmpty) result.add({'path': primary});
    final raw = post['attachments'];
    if (raw is List) {
      for (final item in raw.whereType<Map>()) {
        final path = (item['path'] ?? '').toString();
        if (path.isEmpty || result.any((entry) => entry['path'] == path))
          continue;
        result.add(Map<String, dynamic>.from(item));
      }
    }
    return result.take(8).toList();
  }

  void _openGallery(
    BuildContext context,
    List<Map<String, dynamic>> items,
    int initialIndex,
  ) {
    showDialog<void>(
      context: context,
      barrierColor: Colors.black,
      builder: (dialogContext) => Dialog.fullscreen(
        backgroundColor: Colors.black,
        child: Stack(
          children: [
            PageView.builder(
              controller: PageController(initialPage: initialIndex),
              itemCount: items.length,
              itemBuilder: (_, index) => _FullscreenMediaPage(
                key: ValueKey(items[index]['path']),
                path: _url(items[index]['path'].toString()),
                mimeType: (items[index]['mimeType'] ?? '').toString(),
              ),
            ),
            Positioned(
              right: 12,
              top: 24,
              child: IconButton(
                onPressed: () => Navigator.of(dialogContext).pop(),
                icon: const Icon(Icons.close, color: Colors.white, size: 28),
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final items = _items;
    if (items.isEmpty) return const SizedBox.shrink();
    return Column(
      children: [
        for (var i = 0; i < items.length; i++)
          GestureDetector(
            onTap: () => _openGallery(context, items, i),
            child: _PostMediaItem(
              path: _url(items[i]['path'].toString()),
              mimeType: (items[i]['mimeType'] ?? '').toString(),
              multiple: items.length > 1,
              index: i,
              total: items.length,
            ),
          ),
      ],
    );
  }
}

class _FullscreenMediaPage extends StatefulWidget {
  const _FullscreenMediaPage({
    super.key,
    required this.path,
    required this.mimeType,
  });
  final String path;
  final String mimeType;
  @override
  State<_FullscreenMediaPage> createState() => _FullscreenMediaPageState();
}

class _FullscreenMediaPageState extends State<_FullscreenMediaPage> {
  VideoPlayerController? _controller;
  bool _failed = false;
  bool get _video =>
      widget.mimeType.startsWith('video/') ||
      RegExp(r'\.(mp4|m4v)(\?|$)', caseSensitive: false).hasMatch(widget.path);
  @override
  void initState() {
    super.initState();
    if (_video) {
      _controller = VideoPlayerController.networkUrl(Uri.parse(widget.path))
        ..initialize()
            .then((_) {
              if (mounted) setState(() {});
            })
            .catchError((_) {
              if (mounted) setState(() => _failed = true);
            });
    }
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_video) {
      final c = _controller;
      if (_failed)
        return const Center(
          child: Text(
            'Video unavailable',
            style: TextStyle(color: Colors.white),
          ),
        );
      if (c == null || !c.value.isInitialized)
        return const Center(
          child: CircularProgressIndicator(color: Colors.white),
        );
      return Center(
        child: GestureDetector(
          onTap: () => setState(() {
            c.value.isPlaying ? c.pause() : c.play();
          }),
          child: AspectRatio(
            aspectRatio: c.value.aspectRatio,
            child: Stack(
              alignment: Alignment.center,
              children: [
                VideoPlayer(c),
                if (!c.value.isPlaying)
                  const Icon(
                    Icons.play_circle_fill,
                    color: Colors.white,
                    size: 68,
                  ),
                Positioned(
                  left: 12,
                  right: 12,
                  bottom: 8,
                  child: VideoProgressIndicator(c, allowScrubbing: true),
                ),
              ],
            ),
          ),
        ),
      );
    }
    return Center(
      child: InteractiveViewer(
        minScale: 0.7,
        maxScale: 5,
        child: Image.network(
          widget.path,
          fit: BoxFit.contain,
          errorBuilder: (_, _, _) => const Text(
            'Media unavailable',
            style: TextStyle(color: Colors.white),
          ),
        ),
      ),
    );
  }
}

class _PostMediaItem extends StatefulWidget {
  const _PostMediaItem({
    required this.path,
    required this.mimeType,
    required this.multiple,
    required this.index,
    required this.total,
  });
  final String path;
  final String mimeType;
  final bool multiple;
  final int index;
  final int total;
  @override
  State<_PostMediaItem> createState() => _PostMediaItemState();
}

class _PostMediaItemState extends State<_PostMediaItem> {
  VideoPlayerController? _controller;
  bool _video = false;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _video =
        widget.mimeType.startsWith('video/') ||
        RegExp(
          r'\.(mp4|m4v)(\?|$)',
          caseSensitive: false,
        ).hasMatch(widget.path);
    if (_video) {
      final controller = VideoPlayerController.networkUrl(
        Uri.parse(widget.path),
      );
      _controller = controller;
      controller
          .initialize()
          .then((_) {
            if (mounted) setState(() {});
          })
          .catchError((_) {
            if (mounted) setState(() => _failed = true);
          });
    }
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    Widget media;
    if (_video) {
      final controller = _controller;
      media = _failed
          ? const Center(
              child: Text(
                'Video unavailable',
                style: TextStyle(color: Color(0xFF667085)),
              ),
            )
          : controller == null || !controller.value.isInitialized
          ? const Center(child: CircularProgressIndicator(color: green))
          : GestureDetector(
              onTap: () {
                setState(() {
                  controller.value.isPlaying
                      ? controller.pause()
                      : controller.play();
                });
              },
              child: Stack(
                alignment: Alignment.center,
                children: [
                  AspectRatio(
                    aspectRatio: controller.value.aspectRatio,
                    child: VideoPlayer(controller),
                  ),
                  if (!controller.value.isPlaying)
                    const Icon(
                      Icons.play_circle_fill,
                      size: 58,
                      color: Colors.white,
                    ),
                  Positioned(
                    left: 8,
                    right: 8,
                    bottom: 5,
                    child: VideoProgressIndicator(
                      controller,
                      allowScrubbing: true,
                      colors: const VideoProgressColors(
                        playedColor: green,
                        bufferedColor: Colors.white54,
                        backgroundColor: Colors.black38,
                      ),
                    ),
                  ),
                ],
              ),
            );
    } else {
      media = Image.network(
        widget.path,
        width: double.infinity,
        fit: BoxFit.fitWidth,
        filterQuality: FilterQuality.medium,
        loadingBuilder: (_, child, progress) => progress == null
            ? child
            : const SizedBox(
                height: 220,
                child: Center(child: CircularProgressIndicator(color: green)),
              ),
        errorBuilder: (_, _, _) => const SizedBox(
          height: 180,
          child: Center(
            child: Text(
              'Media unavailable',
              style: TextStyle(color: Color(0xFF667085)),
            ),
          ),
        ),
      );
    }
    return Container(
      width: double.infinity,
      color: const Color(0xFFF1F4F2),
      child: Stack(
        alignment: Alignment.center,
        children: [
          SizedBox(width: double.infinity, child: media),
          if (widget.multiple)
            Positioned(
              right: 8,
              top: 8,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: Colors.black54,
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text(
                  '${widget.index + 1}/${widget.total}',
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

Future<void> _showReportPostDialog(BuildContext context, String postId) async {
  const reasons = <String, String>{
    'spam': 'Spam or misleading promotion',
    'abuse': 'Abusive or harmful content',
    'misinformation': 'False or misleading information',
    'harassment': 'Harassment or hate',
    'inappropriate_content': 'Inappropriate content',
    'other': 'Something else',
  };
  var reasonCode = 'spam';
  final details = TextEditingController();
  final submit = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => StatefulBuilder(
      builder: (dialogContext, setDialogState) => AlertDialog(
        title: const Text('Report this report'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text('Choose the reason that best describes the problem.'),
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              value: reasonCode,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Reason'),
              items: reasons.entries
                  .map(
                    (entry) => DropdownMenuItem(
                      value: entry.key,
                      child: Text(entry.value),
                    ),
                  )
                  .toList(),
              onChanged: (value) =>
                  setDialogState(() => reasonCode = value ?? reasonCode),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: details,
              minLines: 2,
              maxLines: 4,
              maxLength: 500,
              decoration: const InputDecoration(
                labelText: 'Additional details (optional)',
                border: OutlineInputBorder(),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Submit report'),
          ),
        ],
      ),
    ),
  );
  if (submit != true || !context.mounted) {
    details.dispose();
    return;
  }
  try {
    await api.post('/moderation/report', {
      'targetType': 'post',
      'targetId': postId,
      'reasonCode': reasonCode,
      if (details.text.trim().isNotEmpty) 'reasonText': details.text.trim(),
    });
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Report submitted for moderator review.')),
      );
    }
  } catch (error) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not submit report: $error')),
      );
    }
  } finally {
    details.dispose();
  }
}

class IssueCard extends StatefulWidget {
  const IssueCard({
    super.key,
    required this.post,
    this.onOpen,
    this.onDelete,
    this.showOptions = true,
  });
  final Map<String, dynamic> post;
  final VoidCallback? onOpen;
  final VoidCallback? onDelete;
  final bool showOptions;

  @override
  State<IssueCard> createState() => _IssueCardState();
}

class _IssueCardState extends State<IssueCard> {
  Map<String, dynamic> get post => widget.post;
  late int _upvoteCount;
  int _downvoteCount = 0;
  int? _myVote;
  bool _votePending = false;
  bool _showPostOptions = false;

  @override
  void initState() {
    super.initState();
    final counts = post['_count'];
    _upvoteCount = counts is Map ? (counts['votes'] as num?)?.toInt() ?? 0 : 0;
    _downvoteCount = counts is Map
        ? (counts['downvotes'] as num?)?.toInt() ?? 0
        : 0;
    _myVote = (post['myVote'] as num?)?.toInt();
  }

  @override
  void didUpdateWidget(covariant IssueCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.post, widget.post)) {
      final counts = post['_count'];
      _upvoteCount = counts is Map
          ? (counts['votes'] as num?)?.toInt() ?? _upvoteCount
          : _upvoteCount;
      _downvoteCount = counts is Map
          ? (counts['downvotes'] as num?)?.toInt() ?? _downvoteCount
          : _downvoteCount;
      _myVote = (post['myVote'] as num?)?.toInt();
    }
  }

  Future<void> _castReportVote(int vote) async {
    if (_votePending) return;
    final previousVote = _myVote;
    final previousUp = _upvoteCount;
    final previousDown = _downvoteCount;
    final nextVote = previousVote == vote ? null : vote;
    setState(() {
      _votePending = true;
      if (previousVote == 1)
        _upvoteCount = (_upvoteCount - 1).clamp(0, 1 << 30);
      if (previousVote == -1)
        _downvoteCount = (_downvoteCount - 1).clamp(0, 1 << 30);
      if (nextVote == 1) _upvoteCount++;
      if (nextVote == -1) _downvoteCount++;
      _myVote = nextVote;
    });
    try {
      final response = await api.post('/votes/${post['id']}', {'vote': vote});
      if (!mounted) return;
      if (response is Map) {
        setState(() {
          _myVote = (response['myVote'] as num?)?.toInt();
          if (response['upvotes'] is num)
            _upvoteCount = (response['upvotes'] as num).toInt();
          if (response['downvotes'] is num)
            _downvoteCount = (response['downvotes'] as num).toInt();
          _votePending = false;
        });
      } else {
        setState(() => _votePending = false);
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _myVote = previousVote;
        _upvoteCount = previousUp;
        _downvoteCount = previousDown;
        _votePending = false;
      });
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(e.toString())));
    }
  }

  void _openDetails() {
    if (widget.onOpen != null) {
      widget.onOpen!();
      return;
    }
    Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => ReportDetailScreen(initialPost: post)),
    );
  }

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
    final score = _upvoteCount - _downvoteCount;
    final created = DateTime.tryParse((post['createdAt'] ?? '').toString());

    final avatarPath = user is Map ? (user['avatarPath'] ?? '').toString() : '';
    final avatarUrl = avatarPath.isEmpty
        ? null
        : (avatarPath.startsWith('http')
              ? avatarPath
              : api.apiBaseUrl +
                    (avatarPath.startsWith('/') ? avatarPath : '/$avatarPath'));
    return Listener(
      onPointerMove: (event) {
        if (_showPostOptions && event.delta.dy.abs() > 4) {
          setState(() => _showPostOptions = false);
        }
      },
      child: GestureDetector(
        onTap: () {
          if (_showPostOptions) {
            setState(() => _showPostOptions = false);
            return;
          }
          _openDetails();
        },
        child: Card(
          margin: const EdgeInsets.fromLTRB(0, 7, 0, 13),
          color: Colors.white,
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: const BorderSide(color: Color(0xFFE7ECE8)),
          ),
          clipBehavior: Clip.antiAlias,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 13,
                  vertical: 11,
                ),
                child: Row(
                  children: [
                    CircleAvatar(
                      radius: 17,
                      backgroundColor: const Color(0xFFDDF2E7),
                      backgroundImage: avatarUrl == null
                          ? null
                          : NetworkImage(avatarUrl),
                      child: avatarUrl == null
                          ? const Icon(Icons.person, size: 19, color: green)
                          : null,
                    ),
                    const SizedBox(width: 9),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            author,
                            style: const TextStyle(
                              color: ink,
                              fontSize: 13,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          Text(
                            location.isEmpty
                                ? 'FixMyIndia community'
                                : location,
                            style: const TextStyle(
                              color: Color(0xFF667085),
                              fontSize: 10,
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (widget.showOptions)
                      PopupMenuButton<String>(
                        tooltip: 'Post options',
                        icon: const Icon(Icons.more_horiz, color: ink),
                        position: PopupMenuPosition.over,
                        offset: const Offset(0, 42),
                        color: Colors.white,
                        elevation: 12,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(16),
                          side: const BorderSide(color: Color(0xFFE7ECE8)),
                        ),
                        onSelected: (value) {
                          if (value == 'view') _openDetails();
                          if (value == 'report' && post['id'] is String) {
                            _showReportPostDialog(
                              context,
                              post['id'] as String,
                            );
                          }
                          if (value == 'delete') widget.onDelete?.call();
                        },
                        itemBuilder: (context) => [
                          const PopupMenuItem<String>(
                            value: 'report',
                            child: Row(
                              children: [
                                Icon(
                                  Icons.flag_outlined,
                                  size: 19,
                                  color: Color(0xFFB54708),
                                ),
                                SizedBox(width: 12),
                                Text('Report this report'),
                              ],
                            ),
                          ),
                          const PopupMenuItem<String>(
                            value: 'view',
                            child: Row(
                              children: [
                                Icon(Icons.open_in_new, size: 19, color: green),
                                SizedBox(width: 12),
                                Text('View report'),
                              ],
                            ),
                          ),
                          if (widget.onDelete != null)
                            const PopupMenuItem<String>(
                              value: 'delete',
                              child: Row(
                                children: [
                                  Icon(
                                    Icons.delete_outline,
                                    size: 19,
                                    color: Color(0xFFCF4545),
                                  ),
                                  SizedBox(width: 12),
                                  Text(
                                    'Delete post',
                                    style: TextStyle(color: Color(0xFFCF4545)),
                                  ),
                                ],
                              ),
                            ),
                        ],
                      ),
                  ],
                ),
              ),
              if (imagePath.isNotEmpty ||
                  (post['attachments'] is List &&
                      (post['attachments'] as List).isNotEmpty))
                PostMediaGallery(post: post),
              Padding(
                padding: const EdgeInsets.fromLTRB(13, 10, 13, 13),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        _IssueAction(
                          icon: _myVote == 1
                              ? Icons.thumb_up
                              : Icons.thumb_up_outlined,
                          label: '$_upvoteCount',
                          onTap: post['id'] is! String || _votePending
                              ? null
                              : () => _castReportVote(1),
                        ),
                        const SizedBox(width: 5),
                        _IssueAction(
                          icon: _myVote == -1
                              ? Icons.thumb_down
                              : Icons.thumb_down_outlined,
                          label: '$_downvoteCount',
                          onTap: post['id'] is! String || _votePending
                              ? null
                              : () => _castReportVote(-1),
                        ),
                        const SizedBox(width: 5),
                        Text(
                          'Score $score',
                          style: const TextStyle(
                            color: Color(0xFF667085),
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(width: 7),
                        _IssueAction(
                          icon: Icons.mode_comment_outlined,
                          label: comments,
                          onTap: post['id'] is! String
                              ? null
                              : () => showModalBottomSheet<void>(
                                  context: context,
                                  isScrollControlled: true,
                                  builder: (_) => CommentsSheet(
                                    postId: post['id'] as String,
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
                    const SizedBox(height: 9),
                    Text(
                      description,
                      style: const TextStyle(
                        color: ink,
                        fontSize: 14,
                        height: 1.4,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 9,
                            vertical: 5,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(0xFFE6F4EC),
                            borderRadius: BorderRadius.circular(30),
                          ),
                          child: Text(
                            category,
                            style: const TextStyle(
                              color: green,
                              fontSize: 10,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                        const Spacer(),
                        _IssueAction(
                          icon: Icons.flag_outlined,
                          label: 'Report',
                          onTap: post['id'] is! String
                              ? null
                              : () => _showReportPostDialog(
                                  context,
                                  post['id'] as String,
                                ),
                        ),
                        const SizedBox(width: 6),
                        _IssueAction(
                          icon: Icons.account_balance_outlined,
                          label: 'Govt. status',
                          onTap: post['id'] is! String
                              ? null
                              : () => Navigator.of(context).push(
                                  MaterialPageRoute(
                                    builder: (_) =>
                                        GovernmentCaseScreen(post: post),
                                  ),
                                ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _IssueAction extends StatelessWidget {
  const _IssueAction({
    required this.icon,
    required this.label,
    required this.onTap,
  });
  final IconData icon;
  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Material(
    color: onTap == null ? const Color(0xFFF4F6F4) : const Color(0xFFEAF5EF),
    borderRadius: BorderRadius.circular(13),
    child: InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(13),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 17, color: onTap == null ? Colors.grey : green),
            const SizedBox(width: 7),
            Text(
              label,
              style: TextStyle(
                color: onTap == null ? Colors.grey : green,
                fontSize: 12,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

class IssueCameraScreen extends StatefulWidget {
  const IssueCameraScreen({
    super.key,
    this.videoMode = false,
    this.latitude,
    this.longitude,
    this.address = 'GPS location will be attached to this photo.',
  });

  final bool videoMode;
  final double? latitude;
  final double? longitude;
  final String address;

  @override
  State<IssueCameraScreen> createState() => _IssueCameraScreenState();
}

class _IssueCameraScreenState extends State<IssueCameraScreen>
    with WidgetsBindingObserver {
  CameraController? controller;
  List<CameraDescription> cameras = const [];
  CameraDescription? selectedCamera;
  bool loading = true;
  bool flashOn = false;
  bool _recording = false;
  Timer? _recordingLimit;
  bool _appResumed = true;
  int _cameraGeneration = 0;
  final Set<CameraController> _disposedControllers = {};
  final Map<CameraController, Future<void>> _cameraDisposals = {};
  String? error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _loadCameras();
  }

  Future<void> _loadCameras() async {
    try {
      cameras = await availableCameras();
      final rear = cameras.where(
        (c) => c.lensDirection == CameraLensDirection.back,
      );
      selectedCamera = rear.isNotEmpty
          ? rear.first
          : (cameras.isNotEmpty ? cameras.first : null);
      if (!mounted || !_appResumed) return;
      if (selectedCamera == null)
        throw const ApiException('No camera is available on this device.');
      await _initialize(selectedCamera!);
    } catch (e) {
      if (mounted)
        setState(() {
          error = e.toString();
          loading = false;
        });
    }
  }

  Future<void> _disposeCameraController(CameraController target) async {
    final pending = _cameraDisposals[target];
    if (pending != null) {
      await pending;
      return;
    }
    if (_disposedControllers.contains(target)) return;
    _disposedControllers.add(target);
    final disposal = target.dispose();
    _cameraDisposals[target] = disposal;
    try {
      await disposal;
    } finally {
      _cameraDisposals.remove(target);
    }
  }

  Future<void> _initialize(CameraDescription description) async {
    final generation = ++_cameraGeneration;
    final old = controller;
    controller = null;
    if (mounted) setState(() => loading = true);
    if (old != null) await _disposeCameraController(old);
    if (!mounted || generation != _cameraGeneration) return;
    final next = CameraController(
      description,
      // Medium is sufficient for issue evidence and opens much faster on
      // mid-range phones while keeping image detail useful for moderation.
      widget.videoMode ? ResolutionPreset.high : ResolutionPreset.medium,
      enableAudio: widget.videoMode,
      imageFormatGroup: ImageFormatGroup.jpeg,
    );
    controller = next;
    selectedCamera = description;
    try {
      await next.initialize();
      if (!mounted || generation != _cameraGeneration) {
        if (identical(controller, next)) controller = null;
        await _disposeCameraController(next);
        return;
      }
      // Flash support varies by lens/device. A flash-mode failure must not
      // tear down an otherwise usable camera preview.
      try {
        await next.setFlashMode(flashOn ? FlashMode.torch : FlashMode.off);
      } catch (_) {}
      if (!mounted || generation != _cameraGeneration) {
        if (identical(controller, next)) controller = null;
        await _disposeCameraController(next);
        return;
      }
      setState(() {
        loading = false;
        error = null;
      });
    } catch (_) {
      if (identical(controller, next)) controller = null;
      await _disposeCameraController(next);
      rethrow;
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      _appResumed = false;
      // Invalidate in-flight camera discovery, initialization and capture
      // continuations even when the controller has not been assigned yet.
      _cameraGeneration++;
      final current = controller;
      controller = null;
      if (current != null) unawaited(_disposeCameraController(current));
      if (mounted) setState(() => loading = true);
    } else if (state == AppLifecycleState.resumed) {
      _appResumed = true;
      if (selectedCamera != null) unawaited(_initialize(selectedCamera!));
    }
  }

  Future<void> _toggleFlash() async {
    final current = controller;
    if (current == null || !current.value.isInitialized) return;
    final next = !flashOn;
    try {
      await current.setFlashMode(next ? FlashMode.torch : FlashMode.off);
      if (mounted &&
          identical(controller, current) &&
          current.value.isInitialized) {
        setState(() => flashOn = next);
      }
    } catch (_) {}
  }

  Future<void> _flip() async {
    if (cameras.length < 2) return;
    final next = cameras.firstWhere(
      (c) => c.name != selectedCamera?.name,
      orElse: () => cameras.first,
    );
    setState(() => loading = true);
    try {
      await _initialize(next);
    } catch (e) {
      if (mounted)
        setState(() {
          error = e.toString();
          loading = false;
        });
    }
  }

  Future<void> _capture() async {
    final current = controller;
    if (current == null ||
        !current.value.isInitialized ||
        current.value.isTakingPicture ||
        loading) {
      return;
    }
    final generation = _cameraGeneration;
    try {
      final photo = await current.takePicture();
      if (mounted &&
          generation == _cameraGeneration &&
          identical(controller, current)) {
        Navigator.of(context).pop(File(photo.path));
      }
    } catch (e) {
      if (mounted && generation == _cameraGeneration) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Could not take photo. Please try again.'),
          ),
        );
      }
    }
  }

  Future<void> _toggleVideoRecording() async {
    final current = controller;
    if (current == null || !current.value.isInitialized || loading) return;
    final generation = _cameraGeneration;
    bool isCurrent() =>
        mounted &&
        generation == _cameraGeneration &&
        identical(controller, current);

    try {
      if (!_recording) {
        await current.prepareForVideoRecording();
        // Camera lifecycle can change while the platform prepares the
        // recorder. Never start a recording on a controller being replaced.
        if (!isCurrent() || !current.value.isInitialized) return;
        await current.startVideoRecording();
        if (!isCurrent()) {
          if (current.value.isRecordingVideo) {
            try {
              await current.stopVideoRecording();
            } catch (_) {}
          }
          return;
        }
        setState(() => _recording = true);
        _recordingLimit?.cancel();
        _recordingLimit = Timer(const Duration(seconds: 60), () {
          if (mounted && _recording) unawaited(_toggleVideoRecording());
        });
      } else {
        if (!isCurrent() || !current.value.isRecordingVideo) return;
        _recordingLimit?.cancel();
        final recorded = await current.stopVideoRecording();
        if (!isCurrent()) {
          await File(recorded.path)
              .delete()
              .catchError((_) => File(recorded.path));
          return;
        }
        setState(() => _recording = false);
        final file = File(recorded.path);
        final bytes = await file.length();
        if (!isCurrent()) {
          await file.delete().catchError((_) => file);
          return;
        }
        if (bytes <= 0 || bytes > 50 * 1024 * 1024) {
          await file.delete().catchError((_) => file);
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text(
                'Video exceeds FMI’s 50 MB evidence limit. Please record a shorter clip.',
              ),
            ),
          );
          return;
        }
        Navigator.of(context).pop(file);
      }
    } catch (_) {
      _recordingLimit?.cancel();
      if (isCurrent()) {
        setState(() => _recording = false);
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Could not record video. Check camera and microphone permissions.',
            ),
          ),
        );
      }
    }
  }

  @override
  void dispose() {
    _recordingLimit?.cancel();
    _cameraGeneration++;
    WidgetsBinding.instance.removeObserver(this);
    final current = controller;
    controller = null;
    if (current != null) unawaited(_disposeCameraController(current));
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final current = controller;
    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        fit: StackFit.expand,
        children: [
          if (current != null && current.value.isInitialized)
            LayoutBuilder(
              builder: (context, constraints) {
                final screenWidth = constraints.maxWidth;
                final screenHeight = constraints.maxHeight;
                final landscape =
                    MediaQuery.orientationOf(context) == Orientation.landscape;
                final previewRatio = landscape
                    ? current.value.aspectRatio
                    : 1 / current.value.aspectRatio;
                final coverWidth = screenWidth > screenHeight * previewRatio
                    ? screenWidth
                    : screenHeight * previewRatio;
                final coverHeight = coverWidth / previewRatio;
                return ClipRect(
                  child: SizedBox.expand(
                    child: FittedBox(
                      fit: BoxFit.cover,
                      child: SizedBox(
                        width: coverWidth,
                        height: coverHeight,
                        child: CameraPreview(current),
                      ),
                    ),
                  ),
                );
              },
            )
          else if (loading)
            const Center(child: CircularProgressIndicator(color: Colors.white))
          else
            Center(
              child: Padding(
                padding: const EdgeInsets.all(28),
                child: Text(
                  error ?? 'Camera unavailable',
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: Colors.white),
                ),
              ),
            ),
          if (current != null && current.value.isInitialized)
            Positioned(
              left: 16,
              right: 16,
              bottom: 128,
              child: IgnorePointer(
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 10,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.72),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: Colors.white38),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Text(
                        'FIXMYINDIA • GPS PHOTO',
                        style: TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w900,
                          fontSize: 12,
                          letterSpacing: 0.8,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        widget.address,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 11,
                        ),
                      ),
                      if (widget.latitude != null && widget.longitude != null)
                        Text(
                          '${widget.latitude!.toStringAsFixed(5)}, ${widget.longitude!.toStringAsFixed(5)}  •  ${DateFormat('dd MMM yyyy, HH:mm').format(DateTime.now())}',
                          style: const TextStyle(
                            color: Colors.white70,
                            fontSize: 10,
                          ),
                        )
                      else
                        const Text(
                          'GPS evidence will be attached automatically',
                          style: TextStyle(color: Colors.white70, fontSize: 10),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          SafeArea(
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 8,
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      IconButton(
                        onPressed: () => Navigator.of(context).pop(),
                        icon: const Icon(
                          Icons.close_rounded,
                          color: Colors.white,
                          size: 30,
                        ),
                      ),
                      Text(
                        widget.videoMode
                            ? 'ISSUE VIDEO • MAX 60 SEC'
                            : 'ISSUE PHOTO',
                        style: TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w900,
                          letterSpacing: 1.8,
                        ),
                      ),
                      IconButton(
                        onPressed: _toggleFlash,
                        icon: Icon(
                          flashOn
                              ? Icons.flash_on_rounded
                              : Icons.flash_off_rounded,
                          color: Colors.white,
                          size: 26,
                        ),
                      ),
                    ],
                  ),
                ),
                const Spacer(),
                Padding(
                  padding: const EdgeInsets.fromLTRB(26, 10, 26, 30),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const SizedBox(width: 48),
                      GestureDetector(
                        onTap: loading || error != null
                            ? null
                            : (widget.videoMode
                                  ? _toggleVideoRecording
                                  : _capture),
                        child: Container(
                          width: 76,
                          height: 76,
                          decoration: BoxDecoration(
                            color: Colors.white,
                            shape: BoxShape.circle,
                            border: Border.all(color: Colors.white, width: 5),
                            boxShadow: const [
                              BoxShadow(color: Colors.black38, blurRadius: 8),
                            ],
                          ),
                          child: Center(
                            child: Container(
                              width: 58,
                              height: 58,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: loading || error != null
                                    ? Colors.grey
                                    : (_recording ? Colors.red : Colors.white),
                                border: Border.all(color: green, width: 3),
                              ),
                            ),
                          ),
                        ),
                      ),
                      IconButton(
                        onPressed: _flip,
                        icon: const Icon(
                          Icons.cameraswitch_rounded,
                          color: Colors.white,
                          size: 30,
                        ),
                      ),
                    ],
                  ),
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

class _CommentsSheetState extends State<CommentsSheet>
    with RealtimeRefreshMixin<CommentsSheet> {
  final text = TextEditingController();
  late Future<dynamic> comments;
  bool sending = false;
  final Set<String> _likeRequestsInFlight = {};
  final Map<String, Map<String, dynamic>> _likeOverrides = {};
  String? _pendingRequestId;
  String? _pendingRequestText;
  List<String>? _pendingRequestAttachments;
  final ImagePicker _commentPicker = ImagePicker();
  final List<File> _commentMedia = [];
  final Map<String, String> _uploadedCommentMediaPaths = {};
  final Map<String, String> _commentMediaUploadIds = {};
  static const Uuid _commentUuid = Uuid();
  final DurableActionQueue _actionQueue = DurableActionQueue();
  String? _commentOwnerId;
  String? _replyToCommentId;
  Timer? _mentionTimer;
  List<Map<String, dynamic>> _mentionSuggestions = [];
  String _mentionQuery = '';
  late Future<void> _identityReady;

  @override
  void initState() {
    super.initState();
    comments = _loadComments();
    _identityReady = _restorePendingComment();
    startRealtimeRefresh();
  }

  @override
  bool shouldRefreshForRealtimeEvent(Map<String, dynamic> event) =>
      event['type'] == 'domain_invalidation' &&
      ((event['domain'] == 'comment' && event['postId'] == widget.postId) ||
          (event['domain'] == 'post' &&
              event['action'] == 'vote_changed' &&
              event['postId'] == widget.postId));

  @override
  void onRealtimeRefresh() {
    setState(() => comments = _loadComments());
  }

  @override
  void dispose() {
    _mentionTimer?.cancel();
    text.dispose();
    super.dispose();
  }

  void _checkMention(String value) {
    final cursor = text.selection.isValid
        ? text.selection.baseOffset
        : value.length;
    final beforeCursor = value.substring(0, cursor.clamp(0, value.length));
    final match = RegExp(r'(?:^|\s)@([a-zA-Z0-9_]{1,20})$')
        .firstMatch(beforeCursor);
    _mentionTimer?.cancel();
    if (match == null) {
      if (_mentionSuggestions.isNotEmpty && mounted)
        setState(() => _mentionSuggestions = []);
      return;
    }
    final query = match.group(1)!.toLowerCase();
    _mentionQuery = query;
    _mentionTimer = Timer(const Duration(milliseconds: 250), () async {
      try {
        final result = await api.get(
          '/users/mention-suggestions?q=${Uri.encodeQueryComponent(query)}',
        );
        if (!mounted || _mentionQuery != query) return;
        final rows = result is List
            ? result
                  .whereType<Map>()
                  .map((e) => Map<String, dynamic>.from(e))
                  .toList()
            : <Map<String, dynamic>>[];
        setState(() => _mentionSuggestions = rows);
      } catch (_) {
        if (mounted && _mentionQuery == query)
          setState(() => _mentionSuggestions = []);
      }
    });
  }

  Future<void> _openMentionProfile(String username) async {
    try {
      final result = await api.get(
        '/users/search?q=${Uri.encodeQueryComponent(username)}&limit=10&offset=0',
      );
      if (!mounted || result is! List) return;
      final matches = result.whereType<Map>().map(
        (e) => Map<String, dynamic>.from(e),
      );
      final match = matches
          .where(
            (u) =>
                (u['username'] ?? '').toString().toLowerCase() ==
                username.toLowerCase(),
          )
          .firstOrNull;
      final id = match?['id']?.toString();
      if (id == null || id.isEmpty) return;
      await Navigator.of(context).push(
        MaterialPageRoute(builder: (_) => PublicProfileScreen(userId: id)),
      );
    } catch (_) {
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not open this profile.')),
        );
    }
  }

  Widget _mentionText(String value, {TextStyle? style}) {
    final spans = <InlineSpan>[];
    final pattern = RegExp(r'@([a-zA-Z0-9_]{3,20})');
    var start = 0;
    for (final match in pattern.allMatches(value)) {
      if (match.start > start)
        spans.add(TextSpan(text: value.substring(start, match.start)));
      final username = match.group(1)!;
      spans.add(
        WidgetSpan(
          alignment: PlaceholderAlignment.baseline,
          baseline: TextBaseline.alphabetic,
          child: GestureDetector(
            onTap: () => _openMentionProfile(username),
            child: Text(
              '@$username',
              style: (style ?? const TextStyle()).copyWith(
                color: green,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ),
      );
      start = match.end;
    }
    if (start < value.length) spans.add(TextSpan(text: value.substring(start)));
    return RichText(
      text: TextSpan(
        style: style ?? DefaultTextStyle.of(context).style,
        children: spans,
      ),
    );
  }

  void _insertMention(Map<String, dynamic> user) {
    final username = user['username']?.toString();
    if (username == null || username.isEmpty) return;
    final cursor = text.selection.isValid
        ? text.selection.baseOffset
        : text.text.length;
    final before = text.text.substring(0, cursor.clamp(0, text.text.length));
    final after = text.text.substring(cursor.clamp(0, text.text.length));
    final updated =
        before.replaceFirst(RegExp(r'@[a-zA-Z0-9_]{1,20}$'), '@$username ') +
        after;
    text.value = TextEditingValue(
      text: updated,
      selection: TextSelection.collapsed(offset: updated.length - after.length),
    );
    setState(() => _mentionSuggestions = []);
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

  Future<void> _toggleCommentLike(Map<String, dynamic> item) async {
    final id = item['id']?.toString() ?? '';
    if (id.isEmpty || _likeRequestsInFlight.contains(id)) return;
    final current = _likeOverrides[id] ?? item;
    final wasLiked = current['likedByMe'] == true;
    final oldCount = (current['likeCount'] as num?)?.toInt() ?? 0;
    final nextLiked = !wasLiked;
    _likeRequestsInFlight.add(id);
    setState(() {
      _likeOverrides[id] = {
        'likedByMe': nextLiked,
        'likeCount': (oldCount + (nextLiked ? 1 : -1)).clamp(0, 1 << 30),
      };
    });
    try {
      final result = nextLiked
          ? await api.post('/comments/$id/like', {})
          : await api.delete('/comments/$id/like');
      if (result is Map) {
        _likeOverrides[id] = {
          'likedByMe': result['liked'] is bool ? result['liked'] : nextLiked,
          'likeCount': result['likeCount'] is num
              ? (result['likeCount'] as num).toInt()
              : oldCount,
        };
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _likeOverrides[id] = {'likedByMe': wasLiked, 'likeCount': oldCount};
        });
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not update like. ${e.toString()}')),
        );
      }
    } finally {
      _likeRequestsInFlight.remove(id);
      if (mounted) setState(() {});
    }
  }

  Future<void> _showCommentActions(Map<String, dynamic> item) async {
    await _identityReady;
    if (!mounted) return;
    final id = item['id']?.toString() ?? '';
    if (id.isEmpty) return;
    final author = item['user'] is Map
        ? Map<String, dynamic>.from(item['user'] as Map)
        : <String, dynamic>{};
    final mine = author['id']?.toString() == _commentOwnerId;
    final results = await Future.wait([
      api.get('/users/me'),
      api.get('/posts/${Uri.encodeComponent(widget.postId)}'),
    ]);
    final profile = results[0];
    final post = results[1];
    final admin =
        profile is Map && profile['role']?.toString().toLowerCase() == 'admin';
    // The post detail endpoint intentionally masks author IDs. Its
    // canDelete capability flag is the supported ownership signal; admins
    // are already distinguished by their role above.
    final postOwner = post is Map && post['canDelete'] == true && !admin;
    if (!mounted) return;
    final choice = await showModalBottomSheet<String>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Wrap(
          children: [
            if (mine || admin)
              ListTile(
                leading: const Icon(Icons.edit_outlined),
                title: const Text('Edit comment'),
                onTap: () => Navigator.pop(ctx, 'edit'),
              ),
            if (mine || admin || postOwner)
              ListTile(
                leading: const Icon(Icons.delete_outline),
                title: const Text('Delete comment'),
                onTap: () => Navigator.pop(ctx, 'delete'),
              ),
            if (!mine && !admin && !postOwner)
              ListTile(
                leading: const Icon(Icons.flag_outlined),
                title: const Text('Report comment'),
                onTap: () => Navigator.pop(ctx, 'report'),
              ),
          ],
        ),
      ),
    );
    if (choice == null || !mounted) return;
    try {
      if (choice == 'edit') {
        final controller = TextEditingController(
          text: item['text']?.toString() ?? '',
        );
        final ok = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: const Text('Edit comment'),
            content: TextField(
              controller: controller,
              minLines: 2,
              maxLines: 5,
              maxLength: 2000,
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('Save'),
              ),
            ],
          ),
        );
        if (ok == true && controller.text.trim().length >= 2)
          await api.patch('/comments/$id', {'text': controller.text.trim()});
        controller.dispose();
      } else if (choice == 'delete') {
        final ok = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: const Text('Delete comment?'),
            content: const Text('This comment will be removed.'),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('Delete'),
              ),
            ],
          ),
        );
        if (ok == true) await api.delete('/comments/$id');
      } else if (choice == 'report') {
        await api.post('/moderation/report', {
          'targetType': 'comment',
          'targetId': id,
          'reasonCode': 'inappropriate',
        });
        if (mounted)
          ScaffoldMessenger.of(context)
              .showSnackBar(const SnackBar(content: Text('Comment reported.')));
      }
      if (mounted) setState(() => comments = _loadComments());
    } catch (e) {
      if (mounted)
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(e.toString())));
    }
  }

  Widget _commentLikeButton(Map<String, dynamic> item, {bool compact = false}) {
    final id = item['id']?.toString() ?? '';
    final state = _likeOverrides[id] ?? item;
    final liked = state['likedByMe'] == true;
    final busy = _likeRequestsInFlight.contains(id);
    return ConstrainedBox(
      constraints: const BoxConstraints(minWidth: 52, minHeight: 36),
      child: Material(
        color: liked ? const Color(0xFFFFE8E8) : const Color(0xFFE7F5EE),
        borderRadius: BorderRadius.circular(22),
        child: InkWell(
          borderRadius: BorderRadius.circular(22),
          onTap: busy ? null : () => _toggleCommentLike(item),
          child: Padding(
            padding: EdgeInsets.symmetric(
              horizontal: compact ? 8 : 11,
              vertical: compact ? 4 : 7,
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  liked
                      ? Icons.favorite_rounded
                      : Icons.favorite_border_rounded,
                  size: compact ? 15 : 17,
                  color: liked ? Colors.redAccent : green,
                ),
                const SizedBox(width: 4),
                Text(
                  '${state['likeCount'] ?? 0}',
                  style: TextStyle(
                    color: liked ? Colors.redAccent : ink,
                    fontSize: compact ? 11 : 13,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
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
    final action = await _actionQueue.find(scope: scope, kind: 'comment');
    if (!mounted || action == null || action['payload'] is! Map) return;
    final payload = Map<String, dynamic>.from(action['payload'] as Map);
    final requestId = action['requestId']?.toString();
    final draftText = payload['text']?.toString();
    final draftAttachments = payload['attachments'] is List
        ? (payload['attachments'] as List).map((e) => e.toString()).toList()
        : <String>[];
    if (requestId == null || draftText == null) return;
    setState(() {
      _pendingRequestId = requestId;
      _pendingRequestText = draftText;
      _pendingRequestAttachments = draftAttachments;
      _replyToCommentId = payload['parentId']?.toString();
      text.text = draftText;
    });
  }

  Future<void> _pickCommentMedia() async {
    if (sending || _commentMedia.length >= 4) return;
    try {
      final picked = await _commentPicker.pickMultipleMedia(
        limit: 4 - _commentMedia.length,
      );
      for (final item in picked) {
        final file = File(item.path);
        final ext = item.path.split('.').last.toLowerCase();
        if (!{'gif', 'mp4', 'm4v', 'jpg', 'jpeg', 'png', 'webp'}.contains(ext))
          continue;
        if (await file.length() > 10 * 1024 * 1024) {
          if (mounted)
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(
                content: Text('Each attachment must be 10 MB or smaller.'),
              ),
            );
          continue;
        }
        if (_commentMedia.length < 4 && mounted)
          setState(() => _commentMedia.add(file));
      }
    } catch (e) {
      if (mounted)
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Could not select media: $e')));
    }
  }

  Future<void> _insertCommentMedia(KeyboardInsertedContent content) async {
    if (content.mimeType != 'image/gif' || _commentMedia.length >= 4) return;
    Uint8List? bytes;
    try {
      bytes = await _keyboardInsertedGifBytes(content);
    } on PlatformException catch (e) {
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(e.message ?? 'Could not read this keyboard GIF.'),
          ),
        );
      return;
    }
    if (bytes == null) {
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Could not read a valid GIF from this keyboard. Use the attachment button instead.',
            ),
          ),
        );
      return;
    }
    final directory = await getTemporaryDirectory();
    final file = File('${directory.path}/fmi_comment_${_commentUuid.v4()}.gif');
    await file.writeAsBytes(bytes, flush: true);
    if (!mounted) {
      await file.delete();
      return;
    }
    setState(() => _commentMedia.add(file));
  }

  Future<List<String>> _uploadCommentMedia() async {
    final paths = <String>[];
    for (final file in _commentMedia) {
      final path = _uploadedCommentMediaPaths[file.path] ??= await api
          .uploadPublicMedia(
            file,
            uploadRequestId: _commentMediaUploadIds.putIfAbsent(
              file.path,
              _commentUuid.v4,
            ),
          );
      paths.add(path);
    }
    return paths;
  }

  Future<void> send() async {
    await _identityReady;
    final value = text.text.trim();
    if ((value.length < 2 &&
            _commentMedia.isEmpty &&
            (_pendingRequestAttachments?.isEmpty ?? true)) ||
        sending ||
        _commentOwnerId == null)
      return;
    if (_pendingRequestId != null &&
        (_pendingRequestText != value || _commentMedia.isNotEmpty)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Retry or clear the pending comment before composing another.',
          ),
        ),
      );
      return;
    }
    setState(() => sending = true);
    try {
      final attachments = _pendingRequestId == null
          ? await _uploadCommentMedia()
          : (_pendingRequestAttachments ?? <String>[]);
      if (_pendingRequestId == null) {
        final requestId = _commentUuid.v4();
        await _actionQueue.put(
          requestId: requestId,
          scope: 'comment:$_commentOwnerId:${widget.postId}',
          kind: 'comment',
          payload: {
            'text': value,
            'parentId': _replyToCommentId,
            'attachments': attachments,
          },
        );
        _pendingRequestId = requestId;
        _pendingRequestText = value;
        _pendingRequestAttachments = attachments;
        _commentMedia.clear();
        _uploadedCommentMediaPaths.clear();
        _commentMediaUploadIds.clear();
      }
      await api.post('/comments/${widget.postId}', {
        'text': value,
        'clientRequestId': _pendingRequestId,
        'attachments': attachments,
        if (_replyToCommentId != null) 'parentId': _replyToCommentId,
      });
      await _actionQueue.remove(_pendingRequestId!);
      _pendingRequestId = null;
      _pendingRequestText = null;
      _pendingRequestAttachments = null;
      _commentMedia.clear();
      _uploadedCommentMediaPaths.clear();
      _commentMediaUploadIds.clear();
      text.clear();
      _replyToCommentId = null;
      if (mounted) setState(() => comments = _loadComments());
    } catch (e) {
      if (mounted)
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(e.toString())));
    } finally {
      if (mounted) setState(() => sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final keyboardInset = MediaQuery.viewInsetsOf(context).bottom;
    return AnimatedPadding(
      duration: const Duration(milliseconds: 180),
      curve: Curves.easeOut,
      padding: EdgeInsets.only(bottom: keyboardInset),
      child: SafeArea(
        top: false,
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
                        final c = rows[i] is Map<String, dynamic>
                            ? Map<String, dynamic>.from(rows[i] as Map)
                            : Map<String, dynamic>.from(rows[i] as Map);
                        final cId = c['id']?.toString() ?? '';
                        if (_likeOverrides.containsKey(cId)) {
                          c.addAll(_likeOverrides[cId]!);
                        }
                        final user = c['user'];
                        final avatarPath = user is Map
                            ? user['avatarPath']
                            : null;
                        final userId = user is Map
                            ? user['id']?.toString()
                            : null;
                        final avatar = _avatarImage(avatarPath);
                        final replyRows = c['replies'] is List
                            ? c['replies'] as List
                            : const [];
                        final commentId = c['id']?.toString() ?? '';
                        return Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 3,
                          ),
                          child: GestureDetector(
                            onLongPress: () => _showCommentActions(c),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Padding(
                                  padding: const EdgeInsets.fromLTRB(
                                    12,
                                    8,
                                    8,
                                    2,
                                  ),
                                  child: Row(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      InkWell(
                                        onTap: userId == null
                                            ? null
                                            : () => Navigator.of(context).push(
                                                MaterialPageRoute(
                                                  builder: (_) =>
                                                      PublicProfileScreen(
                                                        userId: userId,
                                                      ),
                                                ),
                                              ),
                                        child: CircleAvatar(
                                          backgroundImage: avatar,
                                          child: avatar == null
                                              ? const Icon(Icons.person)
                                              : null,
                                        ),
                                      ),
                                      const SizedBox(width: 10),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              (user is Map
                                                          ? (user['displayName'] ??
                                                                user['username'])
                                                          : null)
                                                      ?.toString() ??
                                                  'Neighbour',
                                              style: const TextStyle(
                                                fontWeight: FontWeight.w700,
                                              ),
                                            ),
                                            _mentionText(
                                              (c['text'] ?? '').toString(),
                                            ),
                                            if (c['updatedAt'] != null &&
                                                c['createdAt'] != null &&
                                                DateTime.tryParse(
                                                      c['updatedAt'].toString(),
                                                    )?.isAfter(
                                                      DateTime.tryParse(
                                                            c['createdAt']
                                                                .toString(),
                                                          ) ??
                                                          DateTime.now(),
                                                    ) ==
                                                    true)
                                              const Text(
                                                'Edited',
                                                style: TextStyle(
                                                  fontSize: 11,
                                                  color: Colors.grey,
                                                  fontStyle: FontStyle.italic,
                                                ),
                                              ),
                                          ],
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      _commentLikeButton(c),
                                    ],
                                  ),
                                ),
                                if (c['attachments'] is List &&
                                    (c['attachments'] as List).isNotEmpty)
                                  Padding(
                                    padding: const EdgeInsets.only(
                                      left: 68,
                                      right: 12,
                                    ),
                                    child: PostMediaGallery(
                                      post: {'attachments': c['attachments']},
                                    ),
                                  ),
                                Padding(
                                  padding: const EdgeInsets.only(
                                    left: 68,
                                    bottom: 5,
                                  ),
                                  child: Wrap(
                                    spacing: 14,
                                    children: [
                                      InkWell(
                                        onTap: () {
                                          setState(() {
                                            _replyToCommentId = commentId;
                                            text.text =
                                                '@${user is Map ? (user['username'] ?? '') : ''} ';
                                          });
                                        },
                                        child: Text(
                                          'Reply (${c['replyCount'] ?? replyRows.length})',
                                          style: const TextStyle(
                                            color: green,
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                ...replyRows.map((raw) {
                                  final reply = raw is Map<String, dynamic>
                                      ? Map<String, dynamic>.from(raw)
                                      : Map<String, dynamic>.from(raw as Map);
                                  final replyId = reply['id']?.toString() ?? '';
                                  if (_likeOverrides.containsKey(replyId)) {
                                    reply.addAll(_likeOverrides[replyId]!);
                                  }
                                  final replyUser = reply['user'];
                                  final replyName = replyUser is Map
                                      ? (replyUser['displayName'] ??
                                            replyUser['username'])
                                      : 'Neighbour';
                                  final replyAvatarPath = replyUser is Map
                                      ? (replyUser['avatarPath'] ?? '')
                                            .toString()
                                      : '';
                                  final replyAvatar = _avatarImage(
                                    replyAvatarPath,
                                  );
                                  return Padding(
                                    padding: const EdgeInsets.only(
                                      left: 54,
                                      right: 8,
                                      bottom: 5,
                                    ),
                                    child: GestureDetector(
                                      onLongPress: () =>
                                          _showCommentActions(reply),
                                      child: Row(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          CircleAvatar(
                                            radius: 15,
                                            backgroundColor: const Color(
                                              0xFFE6F4EC,
                                            ),
                                            backgroundImage: replyAvatar,
                                            child: replyAvatar == null
                                                ? const Icon(
                                                    Icons.person_outline,
                                                    size: 17,
                                                    color: green,
                                                  )
                                                : null,
                                          ),
                                          const SizedBox(width: 8),
                                          Expanded(
                                            child: Column(
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.start,
                                              children: [
                                                InkWell(
                                                  onTap:
                                                      replyUser is Map &&
                                                          replyUser['id'] !=
                                                              null
                                                      ? () => Navigator.of(context).push(
                                                          MaterialPageRoute(
                                                            builder: (_) =>
                                                                PublicProfileScreen(
                                                                  userId: replyUser['id']
                                                                      .toString(),
                                                                ),
                                                          ),
                                                        )
                                                      : null,
                                                  child: Text(
                                                    replyName.toString(),
                                                    style: const TextStyle(
                                                      fontWeight:
                                                          FontWeight.w700,
                                                    ),
                                                  ),
                                                ),
                                                _mentionText(
                                                  (reply['text'] ?? '')
                                                      .toString(),
                                                ),
                                                if (reply['updatedAt'] !=
                                                        null &&
                                                    reply['createdAt'] !=
                                                        null &&
                                                    DateTime.tryParse(
                                                          reply['updatedAt']
                                                              .toString(),
                                                        )?.isAfter(
                                                          DateTime.tryParse(
                                                                reply['createdAt']
                                                                    .toString(),
                                                              ) ??
                                                              DateTime.now(),
                                                        ) ==
                                                        true)
                                                  const Text(
                                                    'Edited',
                                                    style: TextStyle(
                                                      fontSize: 11,
                                                      color: Colors.grey,
                                                      fontStyle:
                                                          FontStyle.italic,
                                                    ),
                                                  ),
                                                Align(
                                                  alignment:
                                                      Alignment.centerLeft,
                                                  child: TextButton(
                                                    onPressed: () {
                                                      setState(() {
                                                        // Replies always stay one level deep. Reply to the
                                                        // parent comment and mention the reply author.
                                                        _replyToCommentId =
                                                            commentId;
                                                        text.text =
                                                            '@${replyUser is Map ? (replyUser['username'] ?? '') : ''} ';
                                                      });
                                                    },
                                                    child: const Text(
                                                      'Reply',
                                                      style: TextStyle(
                                                        color: green,
                                                        fontWeight:
                                                            FontWeight.w700,
                                                      ),
                                                    ),
                                                  ),
                                                ),
                                                if (reply['attachments']
                                                        is List &&
                                                    (reply['attachments']
                                                            as List)
                                                        .isNotEmpty)
                                                  Padding(
                                                    padding:
                                                        const EdgeInsets.only(
                                                          top: 6,
                                                        ),
                                                    child: PostMediaGallery(
                                                      post: {
                                                        'attachments':
                                                            reply['attachments'],
                                                      },
                                                    ),
                                                  ),
                                              ],
                                            ),
                                          ),
                                          const SizedBox(width: 7),
                                          _commentLikeButton(reply),
                                        ],
                                      ),
                                    ),
                                  );
                                }),
                              ],
                            ),
                          ),
                        );
                      },
                    );
                  },
                ),
              ),
              if (_mentionSuggestions.isNotEmpty)
                Container(
                  constraints: const BoxConstraints(maxHeight: 190),
                  margin: const EdgeInsets.fromLTRB(12, 0, 12, 4),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    border: Border.all(color: const Color(0xFFE2EAE4)),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: ListView.builder(
                    shrinkWrap: true,
                    itemCount: _mentionSuggestions.length,
                    itemBuilder: (context, index) {
                      final person = _mentionSuggestions[index];
                      return ListTile(
                        dense: true,
                        leading: const CircleAvatar(
                          radius: 15,
                          child: Icon(Icons.person, size: 17),
                        ),
                        title: Text(
                          (person['displayName'] ??
                                  person['username'] ??
                                  'User')
                              .toString(),
                        ),
                        subtitle: Text('@${person['username'] ?? ''}'),
                        onTap: () => _insertMention(person),
                      );
                    },
                  ),
                ),
              if (_commentMedia.isNotEmpty)
                SizedBox(
                  height: 74,
                  child: ListView(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    children: [
                      for (final file in _commentMedia)
                        Padding(
                          padding: const EdgeInsets.only(right: 8),
                          child: Stack(
                            children: [
                              ClipRRect(
                                borderRadius: BorderRadius.circular(10),
                                child:
                                    file.path.toLowerCase().endsWith('.mp4') ||
                                        file.path.toLowerCase().endsWith('.m4v')
                                    ? Container(
                                        width: 68,
                                        height: 68,
                                        color: const Color(0xFFE8EFEA),
                                        child: const Icon(
                                          Icons.play_circle_outline,
                                          color: green,
                                        ),
                                      )
                                    : Image.file(
                                        file,
                                        width: 68,
                                        height: 68,
                                        fit: BoxFit.cover,
                                      ),
                              ),
                              Positioned(
                                right: 0,
                                top: 0,
                                child: GestureDetector(
                                  onTap: sending
                                      ? null
                                      : () => setState(() {
                                          _commentMedia.remove(file);
                                          _uploadedCommentMediaPaths.remove(
                                            file.path,
                                          );
                                          _commentMediaUploadIds.remove(
                                            file.path,
                                          );
                                        }),
                                  child: const CircleAvatar(
                                    radius: 10,
                                    backgroundColor: Colors.black54,
                                    child: Icon(
                                      Icons.close,
                                      size: 13,
                                      color: Colors.white,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
                child: Row(
                  children: [
                    IconButton(
                      onPressed: sending || _commentMedia.length >= 4
                          ? null
                          : _pickCommentMedia,
                      icon: const Icon(Icons.attach_file, color: green),
                    ),
                    Expanded(
                      child: TextField(
                        controller: text,
                        onChanged: _checkMention,
                        contentInsertionConfiguration:
                            ContentInsertionConfiguration(
                              allowedMimeTypes: const ['image/gif'],
                              onContentInserted: _insertCommentMedia,
                            ),
                        textInputAction: TextInputAction.send,
                        minLines: 1,
                        maxLines: 4,
                        onSubmitted: (_) => sending ? null : send(),
                        decoration: InputDecoration(
                          hintText: _replyToCommentId == null
                              ? 'Write a comment'
                              : 'Write a reply',
                          contentPadding: EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 15,
                          ),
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
      ),
    );
  }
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
  final addressController = TextEditingController();
  String locationSource = 'gps_captured';
  String capturedAddress = '';
  String _gpsDetectedAddress = '';
  String capturedState = '';
  String capturedDistrict = '';
  final ReportDraftStore _draftStore = ReportDraftStore();
  static const Uuid _uuid = Uuid();
  String _clientRequestId = '';
  File? image;
  final List<File> _additionalImages = [];
  File? _issueVideo;
  String? _uploadedIssueVideoPath;
  String? _issueVideoUploadRequestId;
  Map<String, dynamic>? _issueVideoMetadata;
  final Map<String, String> _uploadedAttachmentPaths = {};
  final Map<String, String> _attachmentUploadRequestIds = {};
  String? _uploadedImagePath;
  String? _draftVoiceSubmissionId;
  bool _draftAvailable = false;
  bool _draftSubmissionPending = false;
  bool _draftBusy = false;
  Position? capturedPosition; // Immutable GPS point for the primary photo.
  Position? incidentPosition; // User-selected location of the reported issue.
  Position? _lastEvidencePosition;
  String _lastEvidenceAddress = '';
  String _lastEvidenceState = '';
  String _lastEvidenceDistrict = '';
  DateTime? _lastEvidenceCapturedAt;
  final List<Map<String, dynamic>> _evidenceMetadata = [];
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
    if (image == null || (incidentPosition ?? capturedPosition) == null) {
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
        latitude: (incidentPosition ?? capturedPosition)!.latitude,
        longitude: (incidentPosition ?? capturedPosition)!.longitude,
        state: capturedState,
        district: capturedDistrict,
        anonymous: anonymous,
        clientRequestId: _clientRequestId,
        voiceSubmissionId: _draftVoiceSubmissionId,
        uploadedPublicPath: _uploadedImagePath,
        additionalImages: _additionalImages,
        uploadedAttachmentPaths: _uploadedAttachmentPaths,
        attachmentUploadRequestIds: _additionalImages
            .map(
              (file) =>
                  _attachmentUploadRequestIds.putIfAbsent(file.path, _uuid.v4),
            )
            .toList(),
        evidenceMetadata: _evidenceMetadata,
        incidentAddress: capturedAddress,
        locationSource: locationSource,
        additionalVideo: _issueVideo,
        uploadedVideoPath: _uploadedIssueVideoPath,
        videoUploadRequestId: _issueVideoUploadRequestId,
        videoMetadata: _issueVideoMetadata,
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
        final primaryEvidence = draft.evidenceMetadata.isNotEmpty
            ? draft.evidenceMetadata.first
            : null;
        final evidenceLatitude = primaryEvidence?['latitude'];
        final evidenceLongitude = primaryEvidence?['longitude'];
        capturedPosition = evidenceLatitude is num && evidenceLongitude is num
            ? Position(
                latitude: evidenceLatitude.toDouble(),
                longitude: evidenceLongitude.toDouble(),
                timestamp:
                    DateTime.tryParse(
                      (primaryEvidence?['capturedAt'] ?? '').toString(),
                    ) ??
                    DateTime.now(),
                accuracy: 0,
                altitude: 0,
                altitudeAccuracy: 0,
                heading: 0,
                headingAccuracy: 0,
                speed: 0,
                speedAccuracy: 0,
              )
            : null;
        incidentPosition = Position(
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
        _issueVideo = draft.videoPath == null ? null : File(draft.videoPath!);
        _uploadedIssueVideoPath = draft.uploadedVideoPath;
        _issueVideoUploadRequestId = draft.videoUploadRequestId;
        _issueVideoMetadata = draft.videoMetadata;
        _additionalImages
          ..clear()
          ..addAll(draft.additionalImagePaths.map(File.new));
        _uploadedAttachmentPaths
          ..clear()
          ..addAll(draft.uploadedAttachmentPaths);
        _attachmentUploadRequestIds
          ..clear()
          ..addEntries([
            for (var i = 0; i < draft.additionalImagePaths.length; i++)
              if (i < draft.attachmentUploadRequestIds.length)
                MapEntry(
                  draft.additionalImagePaths[i],
                  draft.attachmentUploadRequestIds[i],
                ),
          ]);
        _evidenceMetadata
          ..clear()
          ..addAll(draft.evidenceMetadata);
        capturedAddress = draft.incidentAddress.isNotEmpty
            ? draft.incidentAddress
            : (_evidenceMetadata.isNotEmpty
                  ? (_evidenceMetadata.first['gpsAddress'] ?? '').toString()
                  : '');
        _gpsDetectedAddress = _evidenceMetadata.isNotEmpty
            ? (_evidenceMetadata.first['gpsAddress'] ?? '').toString()
            : capturedAddress;
        addressController.text = capturedAddress;
        locationSource = draft.locationSource;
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
    addressController.dispose();
    super.dispose();
  }

  Future<void> pickImage() async {
    setState(() => error = null);
    try {
      final captured = await _captureAndStampEvidence();
      if (captured == null || !mounted || _lastEvidencePosition == null) return;
      setState(() {
        image = captured;
        _uploadedImagePath = null;
        _uploadedAttachmentPaths.clear();
        _attachmentUploadRequestIds.clear();
        capturedPosition = _lastEvidencePosition;
        incidentPosition = _lastEvidencePosition;
        capturedAddress = _lastEvidenceAddress;
        _gpsDetectedAddress = _lastEvidenceAddress;
        addressController.text = capturedAddress;
        locationSource = 'gps_captured';
        capturedState = _lastEvidenceState;
        capturedDistrict = _lastEvidenceDistrict;
        _additionalImages.clear();
        _issueVideo = null;
        _uploadedIssueVideoPath = null;
        _issueVideoUploadRequestId = null;
        _issueVideoMetadata = null;
        _evidenceMetadata
          ..clear()
          ..add(_currentEvidenceMetadata());
      });
    } on ApiException catch (e) {
      if (mounted) setState(() => error = e.message);
    } catch (e) {
      if (mounted) setState(() => error = 'Could not capture the photo: $e');
    }
  }

  Future<void> captureIssueVideo() async {
    if (busy) return;
    try {
      final position = await getPosition();
      final marks = await Geocoding().placemarkFromCoordinates(
        position.latitude,
        position.longitude,
      );
      final place = marks.isNotEmpty ? marks.first : null;
      final address =
          [
                place?.name,
                place?.street,
                place?.subLocality,
                place?.locality,
                place?.subAdministrativeArea,
                place?.administrativeArea,
                place?.postalCode,
              ]
              .whereType<String>()
              .map((v) => v.trim())
              .where((v) => v.isNotEmpty)
              .toSet()
              .join(', ');
      if (address.isEmpty)
        throw const ApiException(
          'Could not resolve a readable GPS address for this video.',
        );
      final file = await Navigator.of(context).push<File>(
        MaterialPageRoute(
          builder: (_) => IssueCameraScreen(
            videoMode: true,
            latitude: position.latitude,
            longitude: position.longitude,
            address: address,
          ),
        ),
      );
      if (file == null || !mounted) return;
      final capturedAt = DateTime.now();
      setState(() {
        _issueVideo = file;
        _uploadedIssueVideoPath = null;
        _issueVideoUploadRequestId = _uuid.v4();
        _issueVideoMetadata = {
          'latitude': position.latitude,
          'longitude': position.longitude,
          'gpsAddress': address,
          'capturedAt': capturedAt.toIso8601String(),
        };
        error = null;
      });
    } on ApiException catch (e) {
      if (mounted) setState(() => error = e.message);
    } catch (e) {
      if (mounted)
        setState(() => error = 'Could not record evidence video: $e');
    }
  }

  Future<File?> _captureAndStampEvidence() async {
    // Start GPS acquisition, but do not make the user wait for location and
    // reverse geocoding before the camera preview appears.
    final positionFuture = getPosition().then<Position?>(
      (position) => position,
      onError: (Object _) => null,
    );
    final picked = await Navigator.of(
      context,
    ).push<File>(MaterialPageRoute(builder: (_) => const IssueCameraScreen()));
    if (picked == null || !mounted) return null;
    final position = await positionFuture;
    if (position == null) {
      throw const ApiException(
        'Could not determine the photo location. Check GPS permission and try again.',
      );
    }
    final marks = await Geocoding().placemarkFromCoordinates(
      position.latitude,
      position.longitude,
    );
    final place = marks.isNotEmpty ? marks.first : null;
    final city =
        place?.locality ?? place?.subAdministrativeArea ?? 'Unknown location';
    final state = place?.administrativeArea ?? '';
    final address =
        [
              place?.name,
              place?.street,
              place?.subLocality,
              place?.locality,
              place?.subAdministrativeArea,
              place?.administrativeArea,
              place?.postalCode,
            ]
            .whereType<String>()
            .map((v) => v.trim())
            .where((v) => v.isNotEmpty)
            .toSet()
            .join(', ');
    final capturedAt = DateTime.now();
    final decoded = img.decodeImage(await picked.readAsBytes());
    if (decoded == null)
      throw const ApiException(
        'Could not process the captured photo. Please retake it.',
      );
    // A compact evidence footer keeps the address and capture metadata
    // readable while giving the map its own space. Text never runs underneath
    // the map thumbnail, including on narrow portrait photos.
    final miniMap = await _loadEvidenceMiniMap(position);
    final panelWidth = (decoded.width * 0.23).round().clamp(88, 184).toInt();
    final panelHeight = (panelWidth * 0.64).round().clamp(54, 118).toInt();
    final bandHeight = math.max(142, panelHeight + 48).clamp(142, 190).toInt();
    final bandTop = math.max(0, decoded.height - bandHeight).toInt();
    final mapX = math.max(8, decoded.width - panelWidth - 16).toInt();
    final mapY = bandTop + 12;
    final textRight = math.max(8, mapX - 18).toInt();
    final textWidth = math.max(1, textRight - 20).toInt();
    final displayAddress = (address.isEmpty ? '$city, $state' : address).trim();
    final maxAddressChars = math.max(12, (textWidth / 7.2).floor()).toInt();
    final words = displayAddress.split(RegExp(r'\s+'));
    final addressLines = <String>[];
    var line = '';
    for (final word in words) {
      final candidate = line.isEmpty ? word : '$line $word';
      if (candidate.length > maxAddressChars && line.isNotEmpty) {
        addressLines.add(line);
        line = word;
      } else {
        line = candidate;
      }
      if (addressLines.length == 2) break;
    }
    if (addressLines.length < 2 && line.isNotEmpty) addressLines.add(line);
    if (addressLines.length > 2)
      addressLines.removeRange(2, addressLines.length);
    if (addressLines.length == 2 &&
        addressLines.last.length > maxAddressChars) {
      addressLines[1] = '${addressLines[1].substring(0, maxAddressChars - 1)}…';
    }
    img.fillRect(
      decoded,
      x1: 0,
      y1: bandTop,
      x2: decoded.width - 1,
      y2: decoded.height - 1,
      color: img.ColorRgba8(8, 22, 34, 224),
    );
    img.fillRect(
      decoded,
      x1: 0,
      y1: bandTop,
      x2: math.min(decoded.width - 1, 6),
      y2: decoded.height - 1,
      color: img.ColorRgb8(22, 132, 91),
    );
    img.drawString(
      decoded,
      'FIXMYINDIA  •  FIELD PHOTO',
      font: img.arial14,
      x: 18,
      y: bandTop + 10,
      color: img.ColorRgb8(174, 240, 211),
    );
    for (var i = 0; i < addressLines.length; i++) {
      img.drawString(
        decoded,
        addressLines[i],
        font: img.arial14,
        x: 18,
        y: bandTop + 38 + i * 22,
        color: img.ColorRgb8(255, 255, 255),
      );
    }
    final metaY = bandTop + 88;
    img.drawString(
      decoded,
      'GPS  ${position.latitude.toStringAsFixed(5)}, ${position.longitude.toStringAsFixed(5)}',
      font: img.arial14,
      x: 18,
      y: metaY,
      color: img.ColorRgb8(220, 231, 237),
    );
    img.drawString(
      decoded,
      DateFormat('dd MMM yyyy  •  HH:mm').format(capturedAt),
      font: img.arial14,
      x: 18,
      y: metaY + 19,
      color: img.ColorRgb8(220, 231, 237),
    );
    // Map tile retrieval is best-effort. The location and coordinates remain
    // visible even when offline and a neat grid map is used as a fallback.
    img.fillRect(
      decoded,
      x1: mapX - 3,
      y1: mapY - 3,
      x2: math.min(decoded.width - 1, mapX + panelWidth + 3),
      y2: math.min(decoded.height - 1, mapY + panelHeight + 18),
      color: img.ColorRgb8(245, 249, 247),
    );
    final boundedMap = miniMap == null
        ? null
        : img.copyResize(miniMap, width: panelWidth, height: panelHeight);
    if (boundedMap != null) {
      img.compositeImage(decoded, boundedMap, dstX: mapX, dstY: mapY);
    } else {
      img.fillRect(
        decoded,
        x1: mapX,
        y1: mapY,
        x2: math.min(decoded.width - 1, mapX + panelWidth - 1),
        y2: math.min(decoded.height - 1, mapY + panelHeight - 1),
        color: img.ColorRgb8(232, 239, 235),
      );
      for (var grid = 1; grid < 5; grid++) {
        final offset = (grid * panelWidth / 5).round();
        img.drawLine(
          decoded,
          x1: math.min(decoded.width - 1, mapX + offset),
          y1: mapY,
          x2: math.min(decoded.width - 1, mapX + offset),
          y2: math.min(decoded.height - 1, mapY + panelHeight - 1),
          color: img.ColorRgb8(190, 205, 196),
          thickness: 1,
        );
        img.drawLine(
          decoded,
          x1: mapX,
          y1: math.min(decoded.height - 1, mapY + offset),
          x2: math.min(decoded.width - 1, mapX + panelWidth - 1),
          y2: math.min(decoded.height - 1, mapY + offset),
          color: img.ColorRgb8(190, 205, 196),
          thickness: 1,
        );
      }
      img.drawCircle(
        decoded,
        x: math.min(decoded.width - 1, mapX + panelWidth ~/ 2),
        y: math.min(decoded.height - 1, mapY + panelHeight ~/ 2),
        radius: 6,
        color: img.ColorRgb8(210, 35, 45),
      );
    }
    img.drawString(
      decoded,
      'MAP  •  © OpenStreetMap',
      font: img.arial14,
      x: mapX + 2,
      y: math.min(decoded.height - 14, mapY + panelHeight + 3),
      color: img.ColorRgb8(28, 48, 40),
    );
    await picked.writeAsBytes(img.encodeJpg(decoded, quality: 90), flush: true);
    _lastEvidencePosition = position;
    _lastEvidenceAddress = address.isEmpty ? '$city, $state' : address;
    _lastEvidenceState = state;
    _lastEvidenceDistrict = city;
    _lastEvidenceCapturedAt = capturedAt;
    return picked;
  }

  Future<void> pickIncidentLocation() async {
    final origin = incidentPosition ?? capturedPosition;
    if (origin == null || busy) return;
    final initial = LatLng(origin.latitude, origin.longitude);
    LatLng selected = initial;
    final result = await showDialog<LatLng>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('Pin the incident location'),
          content: SizedBox(
            width: 520,
            height: 390,
            child: Column(
              children: [
                const Text(
                  'Camera GPS stays attached to each photo. Move this pin if the actual issue is somewhere else.',
                  style: TextStyle(fontSize: 12, color: Color(0xFF667085)),
                ),
                const SizedBox(height: 10),
                Expanded(
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(12),
                    child: FlutterMap(
                      options: MapOptions(
                        initialCenter: selected,
                        initialZoom: 15,
                        onTap: (_, point) =>
                            setDialogState(() => selected = point),
                      ),
                      children: [
                        TileLayer(
                          urlTemplate:
                              'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                          userAgentPackageName: 'in.fixmyindia.app',
                        ),
                        MarkerLayer(
                          markers: [
                            Marker(
                              point: selected,
                              width: 44,
                              height: 48,
                              child: const Icon(
                                Icons.location_pin,
                                color: Colors.red,
                                size: 42,
                              ),
                            ),
                          ],
                        ),
                        const RichAttributionWidget(
                          attributions: [
                            TextSourceAttribution(
                              '© OpenStreetMap contributors',
                            ),
                          ],
                        ),
                      ],
                    ),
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
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, selected),
              child: const Text('Use this location'),
            ),
          ],
        ),
      ),
    );
    if (result == null || !mounted) return;
    try {
      final marks = await Geocoding().placemarkFromCoordinates(
        result.latitude,
        result.longitude,
      );
      final place = marks.isNotEmpty ? marks.first : null;
      final city =
          place?.locality ?? place?.subAdministrativeArea ?? 'Unknown location';
      final state = place?.administrativeArea ?? '';
      final address =
          [
                place?.name,
                place?.street,
                place?.subLocality,
                place?.locality,
                place?.subAdministrativeArea,
                place?.administrativeArea,
                place?.postalCode,
              ]
              .whereType<String>()
              .map((v) => v.trim())
              .where((v) => v.isNotEmpty)
              .toSet()
              .join(', ');
      setState(() {
        incidentPosition = Position(
          latitude: result.latitude,
          longitude: result.longitude,
          timestamp: DateTime.now(),
          accuracy: 0,
          altitude: 0,
          altitudeAccuracy: 0,
          heading: 0,
          headingAccuracy: 0,
          speed: 0,
          speedAccuracy: 0,
        );
        capturedAddress = address.isEmpty ? '$city, $state' : address;
        _gpsDetectedAddress = capturedAddress;
        addressController.text = capturedAddress;
        capturedState = state;
        capturedDistrict = city;
        locationSource = 'map_selected';
      });
    } catch (e) {
      if (mounted)
        setState(
          () => error = 'Could not resolve the selected incident address: $e',
        );
    }
  }

  Future<img.Image?> _loadEvidenceMiniMap(Position position) async {
    const zoom = 16;
    final latitudeRadians = position.latitude * math.pi / 180;
    final n = math.pow(2, zoom).toDouble();
    final tileXFloat = (position.longitude + 180) / 360 * n;
    final tileYFloat =
        (1 -
            math.log(
                  math.tan(latitudeRadians) + 1 / math.cos(latitudeRadians),
                ) /
                math.pi) /
        2 *
        n;
    final tileX = tileXFloat.floor();
    final tileY = tileYFloat.floor();
    final pixelX = ((tileXFloat - tileX) * 256).round();
    final pixelY = ((tileYFloat - tileY) * 256).round();
    final client = HttpClient()
      ..userAgent =
          'FixMyIndia/1.0 (evidence map; contact: support@fixmyindia.in)';
    try {
      final request = await client
          .getUrl(
            Uri.parse('https://tile.openstreetmap.org/$zoom/$tileX/$tileY.png'),
          )
          .timeout(const Duration(seconds: 4));
      final response = await request.close().timeout(
        const Duration(seconds: 4),
      );
      if (response.statusCode != HttpStatus.ok) return null;
      final bytes = await consolidateHttpClientResponseBytes(response)
          .timeout(const Duration(seconds: 4));
      final tile = img.decodeImage(bytes);
      if (tile == null) return null;
      final preview = img.copyResize(tile, width: 168, height: 108);
      final pinX = (pixelX / 256 * 168).round().clamp(0, 167);
      final pinY = (pixelY / 256 * 108).round().clamp(0, 107);
      img.drawCircle(
        preview,
        x: pinX,
        y: pinY,
        radius: 8,
        color: img.ColorRgb8(210, 35, 45),
      );
      img.drawCircle(
        preview,
        x: pinX,
        y: pinY,
        radius: 3,
        color: img.ColorRgb8(255, 255, 255),
      );
      return preview;
    } catch (_) {
      return null;
    } finally {
      client.close(force: true);
    }
  }

  Map<String, dynamic> _currentEvidenceMetadata() => {
    'latitude': _lastEvidencePosition?.latitude,
    'longitude': _lastEvidencePosition?.longitude,
    'gpsAddress': _lastEvidenceAddress,
    'state': _lastEvidenceState,
    'district': _lastEvidenceDistrict,
    'capturedAt': (_lastEvidenceCapturedAt ?? DateTime.now())
        .toUtc()
        .toIso8601String(),
  };

  Future<void> pickAdditionalImages() async {
    if (busy) return;
    while (mounted && image != null && _additionalImages.length < 7) {
      final next = await _captureAndStampEvidence();
      if (!mounted || next == null) break;
      setState(() {
        _additionalImages.add(next);
        _evidenceMetadata.add(_currentEvidenceMetadata());
        error = null;
      });
      if (_additionalImages.length >= 7) break;
      final addAnother = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Photo added'),
          content: Text(
            '${_additionalImages.length + 1} of 8 photos captured. Take another?',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Finish'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Take another'),
            ),
          ],
        ),
      );
      if (addAnother != true) break;
    }
  }

  void removeAdditionalImage(int index) {
    if (busy) return;
    setState(() {
      final removed = _additionalImages.removeAt(index);
      _uploadedAttachmentPaths.remove(removed.path);
      _attachmentUploadRequestIds.remove(removed.path);
      if (index + 1 < _evidenceMetadata.length) {
        _evidenceMetadata.removeAt(index + 1);
      }
    });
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
    addressController.clear();
    capturedAddress = '';
    _gpsDetectedAddress = '';
    locationSource = 'gps_captured';
    capturedState = '';
    capturedDistrict = '';
    setState(() {
      image = null;
      _additionalImages.clear();
      _evidenceMetadata.clear();
      _uploadedAttachmentPaths.clear();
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
      final position = incidentPosition ?? capturedPosition!;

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
        additionalImages: _additionalImages,
        uploadedAttachmentPaths: _uploadedAttachmentPaths,
        attachmentUploadRequestIds: _additionalImages
            .map(
              (file) =>
                  _attachmentUploadRequestIds.putIfAbsent(file.path, _uuid.v4),
            )
            .toList(),
        evidenceMetadata: _evidenceMetadata,
        incidentAddress: capturedAddress,
        locationSource: locationSource,
        additionalVideo: _issueVideo,
        uploadedVideoPath: _uploadedIssueVideoPath,
        videoUploadRequestId: _issueVideoUploadRequestId,
        videoMetadata: _issueVideoMetadata,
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
      final attachmentPaths = <String>[];
      if (_issueVideo != null) {
        _uploadedIssueVideoPath ??= await api.uploadIssueVideo(
          _issueVideo!,
          uploadRequestId: _issueVideoUploadRequestId ??= _uuid.v4(),
          evidenceMetadata: _issueVideoMetadata!,
        );
        attachmentPaths.add(_uploadedIssueVideoPath!);
      }
      for (var i = 0; i < _additionalImages.length; i++) {
        final file = _additionalImages[i];
        final attachmentPath = _uploadedAttachmentPaths[file.path] ??= await api
            .uploadPublicImage(
              file,
              uploadRequestId: _attachmentUploadRequestIds.putIfAbsent(
                file.path,
                _uuid.v4,
              ),
            );
        attachmentPaths.add(attachmentPath);
      }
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
        additionalImages: _additionalImages,
        uploadedAttachmentPaths: _uploadedAttachmentPaths,
        attachmentUploadRequestIds: _additionalImages
            .map(
              (file) =>
                  _attachmentUploadRequestIds.putIfAbsent(file.path, _uuid.v4),
            )
            .toList(),
        evidenceMetadata: _evidenceMetadata,
        incidentAddress: capturedAddress,
        locationSource: locationSource,
        additionalVideo: _issueVideo,
        uploadedVideoPath: _uploadedIssueVideoPath,
        videoUploadRequestId: _issueVideoUploadRequestId,
        videoMetadata: _issueVideoMetadata,
      );
      await api.createIssue(
        imageUrl: path,
        attachments: attachmentPaths,
        description: description.text.trim(),
        category: category.text.trim(),
        latitude: position.latitude,
        longitude: position.longitude,
        state: capturedState,
        district: capturedDistrict,
        anonymous: anonymous,
        clientRequestId: _clientRequestId,
        voiceSubmissionId: _draftVoiceSubmissionId,
        evidenceMetadata: [
          ..._evidenceMetadata,
          if (_issueVideoMetadata != null) _issueVideoMetadata!,
        ],
        incidentAddress: capturedAddress,
        locationSource: locationSource,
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
        Row(
          children: [
            const Expanded(
              child: Text(
                'New report',
                style: TextStyle(
                  color: ink,
                  fontSize: 25,
                  fontWeight: FontWeight.w900,
                ),
              ),
            ),
            FilledButton.tonalIcon(
              onPressed: busy ? null : submit,
              icon: const Icon(Icons.send_rounded, size: 17),
              label: Text(busy ? 'Sharing…' : 'Share'),
            ),
          ],
        ),
        const SizedBox(height: 4),
        const Text(
          'Capture it, add a caption and share it with your community.',
          style: TextStyle(color: Color(0xFF667085), fontSize: 13),
        ),
        const SizedBox(height: 16),
        GestureDetector(
          onTap: busy ? null : pickImage,
          child: Container(
            height: 260,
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
                      Icon(Icons.add_a_photo_outlined, size: 42, color: green),
                      SizedBox(height: 9),
                      Text(
                        'Take a photo of the issue',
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
                      Image.file(
                        image!,
                        width: double.infinity,
                        fit: BoxFit.fitWidth,
                        alignment: Alignment.center,
                      ),
                      Positioned(
                        right: 8,
                        top: 8,
                        child: CircleAvatar(
                          backgroundColor: Colors.black54,
                          child: IconButton(
                            onPressed: () => setState(() {
                              image = null;
                              capturedPosition = null;
                              incidentPosition = null;
                            }),
                            icon: const Icon(Icons.close, color: Colors.white),
                          ),
                        ),
                      ),
                    ],
                  ),
          ),
        ),
        if (image != null)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Row(
              children: [
                OutlinedButton.icon(
                  onPressed: busy ? null : pickAdditionalImages,
                  icon: const Icon(Icons.add_a_photo_outlined),
                  label: Text('Add photos (${1 + _additionalImages.length}/8)'),
                ),
                const SizedBox(width: 6),
                OutlinedButton.icon(
                  onPressed: busy || _issueVideo != null
                      ? null
                      : captureIssueVideo,
                  icon: const Icon(Icons.videocam_outlined),
                  label: const Text('Record video'),
                ),
                const SizedBox(width: 8),
                const Expanded(
                  child: Text(
                    'Every photo must be captured in FMI',
                    style: TextStyle(fontSize: 11, color: Color(0xFF667085)),
                  ),
                ),
              ],
            ),
          ),
        if (_issueVideo != null)
          ListTile(
            leading: const Icon(Icons.video_file_outlined),
            title: const Text('Incident video recorded'),
            subtitle: const Text('MP4 • up to 60 seconds • 50 MB maximum'),
            trailing: IconButton(
              onPressed: busy
                  ? null
                  : () => setState(() {
                      _issueVideo = null;
                      _uploadedIssueVideoPath = null;
                      _issueVideoUploadRequestId = null;
                    }),
              icon: const Icon(Icons.close),
            ),
          ),
        if (_additionalImages.isNotEmpty)
          SizedBox(
            height: 92,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: _additionalImages.length,
              separatorBuilder: (_, _) => const SizedBox(width: 8),
              itemBuilder: (context, index) => Stack(
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(10),
                    child: Image.file(
                      _additionalImages[index],
                      width: 88,
                      height: 88,
                      fit: BoxFit.contain,
                    ),
                  ),
                  Positioned(
                    right: 0,
                    top: 0,
                    child: IconButton.filledTonal(
                      onPressed: busy
                          ? null
                          : () => removeAdditionalImage(index),
                      icon: const Icon(Icons.close, size: 15),
                      visualDensity: VisualDensity.compact,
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
                    'Photo GPS: ${capturedPosition!.latitude.toStringAsFixed(5)}, ${capturedPosition!.longitude.toStringAsFixed(5)}',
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
        if (image != null && capturedPosition != null) ...[
          const SizedBox(height: 10),
          OutlinedButton.icon(
            onPressed: busy ? null : pickIncidentLocation,
            icon: const Icon(Icons.add_location_alt_outlined),
            label: const Text('Pin exact incident location on map'),
          ),
          Text(
            locationSource == 'map_selected'
                ? 'Incident pin selected on map. Original camera GPS is preserved in photo evidence.'
                : 'Incident location currently uses the camera GPS position.',
            style: const TextStyle(fontSize: 11, color: Color(0xFF667085)),
          ),
          const SizedBox(height: 8),
          TextFormField(
            controller: addressController,
            enabled: !busy,
            minLines: 1,
            maxLines: 3,
            decoration: const InputDecoration(
              labelText: 'Incident address',
              helperText: 'You can correct the address. Original GPS coordinates stay unchanged.',
              prefixIcon: Icon(Icons.edit_location_alt_outlined, color: green),
            ),
            onChanged: (value) {
              capturedAddress = value;
              locationSource = value.trim() == _gpsDetectedAddress.trim()
                  ? 'gps_captured'
                  : 'user_corrected_address';
              capturedAddress = value.trim();
            },
          ),
          Align(
            alignment: Alignment.centerLeft,
            child: Text(
              'Location source: ${locationSource == 'gps_captured'
                  ? 'Camera GPS'
                  : locationSource == 'map_selected'
                  ? 'Map-selected incident location'
                  : 'User-corrected address'}',
              style: const TextStyle(fontSize: 11, color: Color(0xFF667085)),
            ),
          ),
        ],
        const SizedBox(height: 14),
        Form(
          key: formKey,
          child: Column(
            children: [
              TextFormField(
                controller: category,
                decoration: const InputDecoration(
                  labelText: 'Category',
                  hintText: 'Roads, waste, water…',
                  prefixIcon: Icon(Icons.sell_outlined, color: green),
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
                  labelText: 'Caption',
                  hintText: 'Describe what needs fixing and who it affects…',
                  alignLabelWithHint: true,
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
          label: Text(busy ? 'Sharing report…' : 'Share report'),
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

class ReportHistoryScreen extends StatefulWidget {
  const ReportHistoryScreen({super.key});
  @override
  State<ReportHistoryScreen> createState() => _ReportHistoryScreenState();
}

class _ReportHistoryScreenState extends State<ReportHistoryScreen> {
  late Future<List<dynamic>> reports;
  @override
  void initState() {
    super.initState();
    reports = _loadReports();
  }

  Future<List<dynamic>> _loadReports() async {
    final value = await api.get('/moderation/my-reports');
    if (value is! List)
      throw const FormatException('Unexpected report history response');
    return value;
  }

  Future<void> _refresh() async {
    final next = _loadReports();
    setState(() => reports = next);
    try {
      await next;
    } catch (_) {}
  }

  String _status(String value) {
    switch (value.toLowerCase()) {
      case 'pending':
        return 'Pending';
      case 'under_review':
      case 'in_review':
        return 'Under review';
      case 'action_taken':
      case 'resolved':
        return 'Resolved';
      default:
        return value.replaceAll('_', ' ');
    }
  }

  Color _statusColor(String value) {
    switch (value.toLowerCase()) {
      case 'pending':
        return const Color(0xFFB7791F);
      case 'under_review':
      case 'in_review':
        return const Color(0xFF2563EB);
      case 'action_taken':
      case 'resolved':
        return const Color(0xFF16834A);
      default:
        return ink;
    }
  }

  String _date(dynamic raw) {
    final d = DateTime.tryParse(raw?.toString() ?? '');
    if (d == null) return 'Date unavailable';
    final v = d.toLocal();
    return '${v.day.toString().padLeft(2, '0')}/${v.month.toString().padLeft(2, '0')}/${v.year}';
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('My reports')),
    body: FutureBuilder<List<dynamic>>(
      future: reports,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done)
          return const Center(child: CircularProgressIndicator());
        if (snapshot.hasError)
          return Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text('Could not load your reports.'),
                const SizedBox(height: 8),
                FilledButton.icon(
                  onPressed: _refresh,
                  icon: const Icon(Icons.refresh),
                  label: const Text('Try again'),
                ),
              ],
            ),
          );
        final items = snapshot.data ?? const <dynamic>[];
        if (items.isEmpty)
          return RefreshIndicator(
            onRefresh: _refresh,
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              children: const [
                SizedBox(height: 110),
                Icon(Icons.outlined_flag, size: 52, color: green),
                SizedBox(height: 16),
                Center(
                  child: Text(
                    'No reports yet',
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
                  ),
                ),
                SizedBox(height: 8),
                Center(child: Text('Reports you submit will appear here.')),
              ],
            ),
          );
        return RefreshIndicator(
          onRefresh: _refresh,
          child: ListView.separated(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 24),
            itemCount: items.length,
            separatorBuilder: (_, _) => const SizedBox(height: 8),
            itemBuilder: (context, index) {
              final raw = items[index];
              if (raw is! Map) return const SizedBox.shrink();
              final item = Map<String, dynamic>.from(raw);
              final id = item['id']?.toString() ?? '';
              final status = item['status']?.toString() ?? 'pending';
              final target = item['targetType']?.toString() ?? 'content';
              return Card(
                child: ListTile(
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 8,
                  ),
                  leading: CircleAvatar(
                    backgroundColor: _statusColor(status)
                        .withValues(alpha: .12),
                    child: Icon(
                      Icons.flag_outlined,
                      color: _statusColor(status),
                    ),
                  ),
                  title: Text(
                    '${target[0].toUpperCase()}${target.substring(1)} report',
                    style: const TextStyle(fontWeight: FontWeight.w800),
                  ),
                  subtitle: Padding(
                    padding: const EdgeInsets.only(top: 5),
                    child: Text(
                      '${item['reasonCode'] ?? 'Report'} · Submitted ${_date(item['createdAt'])}',
                    ),
                  ),
                  trailing: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(
                        _status(status),
                        style: TextStyle(
                          color: _statusColor(status),
                          fontWeight: FontWeight.w800,
                          fontSize: 12,
                        ),
                      ),
                      const Icon(Icons.chevron_right),
                    ],
                  ),
                  onTap: id.isEmpty
                      ? null
                      : () => Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) => ReportOutcomeScreen(reportId: id),
                          ),
                        ),
                ),
              );
            },
          ),
        );
      },
    ),
  );
}

class ReportOutcomeScreen extends StatefulWidget {
  const ReportOutcomeScreen({super.key, required this.reportId});
  final String reportId;
  @override
  State<ReportOutcomeScreen> createState() => _ReportOutcomeScreenState();
}

class _ReportOutcomeScreenState extends State<ReportOutcomeScreen> {
  late Future<dynamic> report;
  @override
  void initState() {
    super.initState();
    report = _loadReport();
  }

  Future<dynamic> _loadReport() =>
      api.get('/moderation/my-reports/' + Uri.encodeComponent(widget.reportId));
  String _humanize(dynamic value, {String fallback = 'Not available'}) {
    final raw = value?.toString().trim() ?? '';
    if (raw.isEmpty) return fallback;
    return raw
        .replaceAll('_', ' ')
        .split(' ')
        .where((v) => v.isNotEmpty)
        .map((v) => '${v[0].toUpperCase()}${v.substring(1)}')
        .join(' ');
  }

  String _date(dynamic raw) {
    final d = DateTime.tryParse(raw?.toString() ?? '');
    if (d == null) return 'Not available';
    final v = d.toLocal();
    return '${v.day.toString().padLeft(2, '0')}/${v.month.toString().padLeft(2, '0')}/${v.year} ${v.hour.toString().padLeft(2, '0')}:${v.minute.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Report outcome')),
    body: FutureBuilder<dynamic>(
      future: report,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done)
          return const Center(child: CircularProgressIndicator());
        if (snapshot.hasError || snapshot.data is! Map)
          return Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text('Report details are unavailable.'),
                OutlinedButton(
                  onPressed: () => setState(() => report = _loadReport()),
                  child: const Text('Retry'),
                ),
              ],
            ),
          );
        final v = Map<String, dynamic>.from(snapshot.data as Map);
        final status = v['status']?.toString() ?? 'pending';
        final resolved = status == 'action_taken' || status == 'resolved';
        final action = v['actionTaken'];
        final color = resolved
            ? const Color(0xFF16834A)
            : status == 'pending'
            ? const Color(0xFFB7791F)
            : const Color(0xFF2563EB);
        return ListView(
          padding: const EdgeInsets.all(20),
          children: [
            Card(
              child: Padding(
                padding: const EdgeInsets.all(18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(
                          resolved ? Icons.task_alt : Icons.hourglass_top,
                          color: color,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            _humanize(status),
                            style: Theme.of(context).textTheme.titleLarge
                                ?.copyWith(
                                  color: color,
                                  fontWeight: FontWeight.w800,
                                ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Text(
                      resolved
                          ? 'The moderation team has completed its review.'
                          : 'Your report is in the moderation process. Check here for updates.',
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 18),
            Text(
              'Report progress',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 12),
            _ReportProgressStep(
              title: 'Submitted',
              subtitle: _date(v['createdAt']),
              complete: true,
            ),
            _ReportProgressStep(
              title: 'Under review',
              subtitle: resolved
                  ? 'Review completed'
                  : 'Waiting for moderation review',
              complete:
                  resolved || status == 'under_review' || status == 'in_review',
            ),
            _ReportProgressStep(
              title: 'Resolved',
              subtitle: v['handledAt'] == null
                  ? 'No final decision yet'
                  : _date(v['handledAt']),
              complete: resolved,
              isLast: true,
            ),
            const Divider(height: 32),
            Text(
              'Report details',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 12),
            _ReportDetailRow(
              label: 'Reported content',
              value: _humanize(v['targetType']),
            ),
            _ReportDetailRow(
              label: 'Reason',
              value: _humanize(v['reasonCode']),
            ),
            _ReportDetailRow(
              label: 'Outcome',
              value: action == null
                  ? (resolved
                        ? 'Reviewed, no action details supplied'
                        : 'Pending')
                  : _humanize(action),
            ),
            _ReportDetailRow(label: 'Submitted', value: _date(v['createdAt'])),
            if (v['handledAt'] != null)
              _ReportDetailRow(label: 'Reviewed', value: _date(v['handledAt'])),
          ],
        );
      },
    ),
  );
}

class _ReportProgressStep extends StatelessWidget {
  const _ReportProgressStep({
    required this.title,
    required this.subtitle,
    required this.complete,
    this.isLast = false,
  });
  final String title;
  final String subtitle;
  final bool complete;
  final bool isLast;
  @override
  Widget build(BuildContext context) => IntrinsicHeight(
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          width: 28,
          child: Column(
            children: [
              Icon(
                complete ? Icons.check_circle : Icons.radio_button_unchecked,
                color: complete ? green : Colors.grey,
                size: 20,
              ),
              if (!isLast)
                Expanded(child: Container(width: 2, color: Colors.black12)),
            ],
          ),
        ),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.only(left: 8, bottom: 18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 3),
                Text(subtitle, style: const TextStyle(color: Colors.black54)),
              ],
            ),
          ),
        ),
      ],
    ),
  );
}

class _ReportDetailRow extends StatelessWidget {
  const _ReportDetailRow({required this.label, required this.value});
  final String label;
  final String value;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 7),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 116,
          child: Text(label, style: const TextStyle(color: Colors.black54)),
        ),
        Expanded(
          child: Text(
            value,
            style: const TextStyle(fontWeight: FontWeight.w600),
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
    unawaited(_redirectIfOwnProfile());
    profile = api.get('/users/${widget.userId}');
    following = api
        .get('/follow/following/me?limit=100&offset=0')
        .then((v) => v is List ? v : <dynamic>[]);
    posts = api.fetchUserPosts(widget.userId);
  }

  Future<void> _redirectIfOwnProfile() async {
    try {
      final me = await api.get('/users/me');
      if (!mounted || me is! Map || me['id']?.toString() != widget.userId)
        return;
      _homeTabRequest.value = 4;
      Navigator.of(context).popUntil((route) => route.isFirst);
    } catch (_) {}
  }

  ImageProvider? _publicAvatar(dynamic path) => _avatarImage(path);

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
      if (result['status'] == 'pending') {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('Message request sent.')));
        return;
      }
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
    body: RefreshIndicator(
      onRefresh: () async {
        setState(refresh);
        await Future.wait([profile, following, posts]);
      },
      color: green,
      child: FutureBuilder<dynamic>(
        future: profile,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting)
            return const Center(child: CircularProgressIndicator(color: green));
          if (snapshot.hasError || snapshot.data is! Map)
            return ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              children: [
                const SizedBox(height: 100),
                MessageState(
                  icon: Icons.person_off_outlined,
                  title: 'Profile unavailable',
                  message:
                      snapshot.error?.toString() ??
                      'This profile cannot be viewed.',
                ),
                Center(
                  child: TextButton.icon(
                    onPressed: () => setState(refresh),
                    icon: const Icon(Icons.refresh),
                    label: const Text('Try again'),
                  ),
                ),
              ],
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
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        GestureDetector(
                          onTap: () {
                            final avatar = _publicAvatar(p['avatarPath']);
                            if (avatar != null)
                              showDialog<void>(
                                context: context,
                                builder: (ctx) => Dialog(
                                  backgroundColor: Colors.black,
                                  child: Stack(
                                    children: [
                                      InteractiveViewer(
                                        child: Image(
                                          image: avatar,
                                          fit: BoxFit.contain,
                                        ),
                                      ),
                                      Positioned(
                                        right: 0,
                                        top: 0,
                                        child: IconButton(
                                          onPressed: () => Navigator.pop(ctx),
                                          icon: const Icon(
                                            Icons.close,
                                            color: Colors.white,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              );
                          },
                          child: CircleAvatar(
                            radius: 42,
                            backgroundColor: const Color(0xFFDDF2E7),
                            backgroundImage: _publicAvatar(p['avatarPath']),
                            child: _publicAvatar(p['avatarPath']) == null
                                ? const Icon(
                                    Icons.person,
                                    color: green,
                                    size: 44,
                                  )
                                : null,
                          ),
                        ),
                        const SizedBox(width: 18),
                        Expanded(
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.spaceAround,
                            children: [
                              _PublicStat(
                                label: 'Posts',
                                value: p['_count'] is Map
                                    ? p['_count']['posts']
                                    : 0,
                              ),
                              _PublicStat(
                                label: 'Followers',
                                value: p['_count'] is Map
                                    ? p['_count']['followers']
                                    : 0,
                              ),
                              _PublicStat(
                                label: 'Following',
                                value: p['_count'] is Map
                                    ? p['_count']['following']
                                    : 0,
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: Text(
                        name,
                        style: const TextStyle(
                          color: ink,
                          fontSize: 20,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                    ),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: Text(
                        '@${p['username'] ?? ''}',
                        style: const TextStyle(color: Color(0xFF667085)),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: Text(
                        (p['bio'] ?? 'A member of the FixMyIndia community.')
                            .toString(),
                        style: const TextStyle(color: Color(0xFF667085)),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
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
                    children: rows.whereType<Map>().map((row) {
                      final report = Map<String, dynamic>.from(row);
                      return IssueCard(
                        post: report,
                        onOpen: () => Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) =>
                                ReportDetailScreen(initialPost: report),
                          ),
                        ),
                      );
                    }).toList(),
                  );
                },
              ),
            ],
          );
        },
      ),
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

class _ProfileScreenState extends State<ProfileScreen>
    with RealtimeRefreshMixin<ProfileScreen> {
  late Future<List<dynamic>> me;
  late Future<List<dynamic>> followers;
  late Future<List<dynamic>> following;
  late Future<List<dynamic>> ownPosts;
  bool _showingCachedProfile = false;
  @override
  void initState() {
    super.initState();
    refresh();
    startRealtimeRefresh();
  }

  @override
  bool shouldRefreshForRealtimeEvent(Map<String, dynamic> event) =>
      event['type'] == 'domain_invalidation' && event['domain'] == 'post';

  @override
  void onRealtimeRefresh() {
    setState(refresh);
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
    ownPosts = _loadOwnPosts();
  }

  Future<List<dynamic>> _loadOwnPosts() async {
    final value = await api.get('/users/me');
    if (value is! Map || value['id'] is! String) return const [];
    return api.fetchUserPosts(value['id'] as String);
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

  ImageProvider? _avatarProvider(dynamic path) {
    if (path is! String || path.trim().isEmpty) return null;
    if (path.startsWith('http://') || path.startsWith('https://')) {
      return NetworkImage(path);
    }
    return NetworkImage(
      '${api.apiBaseUrl}${path.startsWith('/') ? path : '/$path'}',
    );
  }

  void _showFullAvatar(dynamic path) {
    final image = _avatarProvider(path);
    if (image == null) return;
    showDialog<void>(
      context: context,
      barrierColor: Colors.black54,
      builder: (dialogContext) => Dialog(
        insetPadding: const EdgeInsets.symmetric(horizontal: 28, vertical: 48),
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Align(
                alignment: Alignment.centerRight,
                child: IconButton(
                  tooltip: 'Close photo',
                  onPressed: () => Navigator.pop(dialogContext),
                  icon: const Icon(Icons.close, color: ink),
                ),
              ),
              ConstrainedBox(
                constraints: const BoxConstraints(
                  maxHeight: 390,
                  maxWidth: 320,
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(14),
                  child: InteractiveViewer(
                    minScale: 0.8,
                    maxScale: 5,
                    child: Image(
                      image: image,
                      fit: BoxFit.contain,
                      errorBuilder: (_, _, _) => const Icon(
                        Icons.broken_image_outlined,
                        color: ink,
                        size: 48,
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 10),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  TextButton.icon(
                    onPressed: () {
                      Navigator.pop(dialogContext);
                      changeAvatar();
                    },
                    icon: const Icon(Icons.edit_outlined),
                    label: const Text('Change'),
                  ),
                  const SizedBox(width: 12),
                  TextButton.icon(
                    onPressed: () async {
                      Navigator.pop(dialogContext);
                      await _removeAvatar();
                    },
                    style: TextButton.styleFrom(
                      foregroundColor: const Color(0xFFB42318),
                    ),
                    icon: const Icon(Icons.delete_outline),
                    label: const Text('Remove'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _removeAvatar() async {
    try {
      await api.updateProfile({'avatarPath': null});
      if (!mounted) return;
      setState(refresh);
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Profile photo removed.')));
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(e.toString())));
      }
    }
  }

  Future<void> changeAvatar() async {
    final source = await showModalBottomSheet<String>(
      context: context,
      builder: (sheetContext) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 8, 18, 18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text(
                'Profile photo',
                style: TextStyle(
                  color: ink,
                  fontSize: 19,
                  fontWeight: FontWeight.w900,
                ),
              ),
              const SizedBox(height: 10),
              ListTile(
                leading: const Icon(Icons.photo_library_outlined, color: green),
                title: const Text('Choose from gallery'),
                onTap: () => Navigator.pop(sheetContext, 'gallery'),
              ),
              ListTile(
                leading: const Icon(Icons.photo_camera_outlined, color: green),
                title: const Text('Take a photo'),
                onTap: () => Navigator.pop(sheetContext, 'camera'),
              ),
              ListTile(
                leading: const Icon(
                  Icons.delete_outline,
                  color: Color(0xFFB42318),
                ),
                title: const Text('Remove photo'),
                onTap: () => Navigator.pop(sheetContext, 'remove'),
              ),
            ],
          ),
        ),
      ),
    );
    if (!mounted || source == null) return;
    try {
      if (source == 'remove') {
        await api.updateProfile({'avatarPath': null});
      } else {
        final picked = await ImagePicker().pickImage(
          source: source == 'camera' ? ImageSource.camera : ImageSource.gallery,
          imageQuality: 86,
          maxWidth: 1800,
          preferredCameraDevice: CameraDevice.front,
        );
        if (picked == null) return;
        final path = await api.uploadPublicImage(
          File(picked.path),
          uploadRequestId: const Uuid().v4(),
        );
        await api.updateProfile({'avatarPath': path});
      }
      if (!mounted) return;
      setState(refresh);
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Profile photo updated.')));
    } catch (e) {
      if (mounted)
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(e.toString())));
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
      final originalUsername = username.text.trim().toLowerCase();
      final bio = TextEditingController(
        text: (current['bio'] ?? '').toString(),
      );
      var visibility = (current['profileVisibility'] ?? 'public').toString();
      var usernameChecking = false;
      bool? usernameAvailable = originalUsername.isNotEmpty;
      String? usernameFeedback = originalUsername.isEmpty
          ? 'A username is required for every account.'
          : 'Your current username.';
      Timer? usernameTimer;
      var dialogMounted = true;
      bool dialogContextMounted() => mounted && dialogMounted;

      void checkUsername(String value, StateSetter updateDialog) {
        usernameTimer?.cancel();
        final candidate = value.trim().toLowerCase();
        if (candidate.isEmpty) {
          updateDialog(() {
            usernameChecking = false;
            usernameAvailable = originalUsername.isNotEmpty;
            usernameFeedback = originalUsername.isEmpty
                ? 'A username is required for every account.'
                : 'Your current username.';
          });
          return;
        }
        if (candidate == originalUsername) {
          updateDialog(() {
            usernameChecking = false;
            usernameAvailable = true;
            usernameFeedback = 'This is your current username.';
          });
          return;
        }
        if (!RegExp(r'^[a-z0-9_]{3,20}$').hasMatch(candidate)) {
          updateDialog(() {
            usernameChecking = false;
            usernameAvailable = false;
            usernameFeedback =
                'Use 3–20 lowercase letters, numbers or underscores.';
          });
          return;
        }
        updateDialog(() {
          usernameChecking = true;
          usernameAvailable = null;
          usernameFeedback = 'Checking availability…';
        });
        usernameTimer = Timer(const Duration(milliseconds: 400), () async {
          try {
            final result = await api.checkUsername(candidate);
            if (!dialogContextMounted()) return;
            updateDialog(() {
              usernameChecking = false;
              usernameAvailable = result['available'] == true;
              usernameFeedback = usernameAvailable == true
                  ? '@$candidate is available'
                  : '@$candidate is already taken';
            });
          } catch (_) {
            updateDialog(() {
              usernameChecking = false;
              usernameAvailable = null;
              usernameFeedback =
                  'Could not check now. The server will check when saved.';
            });
          }
        });
      }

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
                    autocorrect: false,
                    textCapitalization: TextCapitalization.none,
                    inputFormatters: [
                      FilteringTextInputFormatter.allow(
                        RegExp(r'[a-zA-Z0-9_]'),
                      ),
                    ],
                    onChanged: (value) => checkUsername(value, updateDialog),
                    decoration: InputDecoration(
                      labelText: 'Username',
                      prefixText: '@',
                      helperText: usernameFeedback ?? 'Your unique account name. We’ll check it before saving.',
                      helperStyle: TextStyle(
                        color: usernameAvailable == false
                            ? const Color(0xFFB42318)
                            : usernameAvailable == true
                            ? green
                            : const Color(0xFF667085),
                      ),
                      suffixIcon: usernameChecking
                          ? const Padding(
                              padding: EdgeInsets.all(14),
                              child: SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              ),
                            )
                          : usernameAvailable == true &&
                                username.text.trim().toLowerCase() !=
                                    originalUsername
                          ? const Icon(Icons.check_circle, color: green)
                          : usernameAvailable == false
                          ? const Icon(
                              Icons.error_outline,
                              color: Color(0xFFB42318),
                            )
                          : null,
                    ),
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
                onPressed: usernameChecking || usernameAvailable == false
                    ? null
                    : () => Navigator.pop(dialogContext, true),
                child: const Text('Save changes'),
              ),
            ],
          ),
        ),
      );
      dialogMounted = false;
      usernameTimer?.cancel();
      if (saved != true) {
        displayName.dispose();
        username.dispose();
        bio.dispose();
        return;
      }
      final changedUsername =
          username.text.trim().toLowerCase() != originalUsername;
      await api.updateProfile({
        'displayName': displayName.text.trim(),
        if (changedUsername) 'username': username.text.trim().toLowerCase(),
        'bio': bio.text.trim(),
        'profileVisibility': visibility,
      });
      displayName.dispose();
      username.dispose();
      bio.dispose();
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
        await Future.wait([me, followers, following, ownPosts]);
      },
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(18, 12, 18, 28),
        children: [
          FutureBuilder<List<dynamic>>(
            future: me,
            builder: (context, snapshot) {
              final profile =
                  snapshot.data?.isNotEmpty == true &&
                      snapshot.data!.first is Map
                  ? Map<String, dynamic>.from(snapshot.data!.first as Map)
                  : <String, dynamic>{};
              final username = (profile['username'] ?? 'profile').toString();
              final name = (profile['displayName'] ?? 'FixMyIndia member')
                  .toString();
              final bio = (profile['bio'] ?? '').toString();
              final role = (profile['role'] ?? 'user').toString();
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          '@$username',
                          style: const TextStyle(
                            color: ink,
                            fontSize: 22,
                            fontWeight: FontWeight.w900,
                          ),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      IconButton(
                        tooltip: 'Settings',
                        onPressed: () => Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) => ProfileSettingsScreen(
                              profile: profile,
                              platformConfig: api.fetchPlatformConfig(),
                              onSignOut: widget.onSignOut,
                              onUseVoiceTranscript: widget.onUseVoiceTranscript,
                              onEditProfile: editProfile,
                              onChangeAvatar: changeAvatar,
                            ),
                          ),
                        ),
                        icon: const Icon(Icons.settings_outlined, color: ink),
                      ),
                    ],
                  ),
                  const SizedBox(height: 18),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          GestureDetector(
                            onTap: () => _showFullAvatar(profile['avatarPath']),
                            child: CircleAvatar(
                              radius: 34,
                              backgroundColor: const Color(0xFFDDF2E7),
                              backgroundImage: _avatarProvider(
                                profile['avatarPath'],
                              ),
                              child:
                                  _avatarProvider(profile['avatarPath']) == null
                                  ? const Icon(
                                      Icons.person,
                                      color: green,
                                      size: 36,
                                    )
                                  : null,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceAround,
                          children: [
                            _InstagramProfileStat(
                              label: 'Posts',
                              future: ownPosts,
                            ),
                            _InstagramProfileStat(
                              label: 'Followers',
                              future: followers,
                              onTap: () => showPeople('Followers', followers),
                            ),
                            _InstagramProfileStat(
                              label: 'Following',
                              future: following,
                              onTap: () => showPeople('Following', following),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  Text(
                    name,
                    style: const TextStyle(
                      color: ink,
                      fontSize: 16,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                  if (bio.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Text(
                        bio,
                        style: const TextStyle(
                          color: Color(0xFF475467),
                          height: 1.4,
                        ),
                      ),
                    ),
                  if (profile['kyc'] is Map &&
                      (profile['kyc']['status'] ?? '') == 'verified')
                    const Padding(
                      padding: EdgeInsets.only(top: 7),
                      child: Row(
                        children: [
                          Icon(Icons.verified, size: 16, color: green),
                          SizedBox(width: 5),
                          Text(
                            'Identity verified',
                            style: TextStyle(
                              color: green,
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ],
                      ),
                    ),
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton(
                          onPressed: editProfile,
                          child: const Text('Edit profile'),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: OutlinedButton(
                          onPressed: () => Navigator.of(context).push(
                            MaterialPageRoute(
                              builder: (_) => ProfileSettingsScreen(
                                profile: profile,
                                platformConfig: api.fetchPlatformConfig(),
                                onSignOut: widget.onSignOut,
                                onUseVoiceTranscript:
                                    widget.onUseVoiceTranscript,
                                onEditProfile: editProfile,
                                onChangeAvatar: changeAvatar,
                              ),
                            ),
                          ),
                          child: const Text('Settings'),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 18),
                  const Divider(height: 1),
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      const Expanded(
                        child: Text(
                          'Posts',
                          style: TextStyle(
                            color: ink,
                            fontWeight: FontWeight.w900,
                            fontSize: 18,
                          ),
                        ),
                      ),
                      Text(
                        role == 'user'
                            ? 'Community activity'
                            : role.toUpperCase(),
                        style: const TextStyle(
                          color: Color(0xFF667085),
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                ],
              );
            },
          ),
          FutureBuilder<List<dynamic>>(
            future: ownPosts,
            builder: (context, snapshot) {
              if (snapshot.connectionState == ConnectionState.waiting) {
                return const Padding(
                  padding: EdgeInsets.all(36),
                  child: Center(child: CircularProgressIndicator(color: green)),
                );
              }
              if (snapshot.hasError) {
                return MessageState(
                  icon: Icons.cloud_off_outlined,
                  title: 'Posts unavailable',
                  message: snapshot.error.toString(),
                );
              }
              final items = snapshot.data ?? const [];
              if (items.isEmpty) {
                return const Padding(
                  padding: EdgeInsets.only(top: 42),
                  child: MessageState(
                    icon: Icons.grid_on_outlined,
                    title: 'No posts yet',
                    message: 'Your community reports will appear here.',
                  ),
                );
              }
              return GridView.builder(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                itemCount: items.length,
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 3,
                  crossAxisSpacing: 3,
                  mainAxisSpacing: 3,
                  childAspectRatio: 1,
                ),
                itemBuilder: (context, index) {
                  final post = items[index] is Map
                      ? Map<String, dynamic>.from(items[index] as Map)
                      : <String, dynamic>{};
                  final imagePath = (post['imageUrl'] ?? '').toString();
                  return GestureDetector(
                    onTap: post['id'] is! String
                        ? null
                        : () => Navigator.of(context).push(
                            MaterialPageRoute(
                              builder: (_) =>
                                  ReportDetailScreen(initialPost: post),
                            ),
                          ),
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        if (imagePath.isNotEmpty)
                          Image.network(
                            api.apiBaseUrl +
                                (imagePath.startsWith('/')
                                    ? imagePath
                                    : '/$imagePath'),
                            fit: BoxFit.cover,
                            errorBuilder: (_, _, _) => const ColoredBox(
                              color: Color(0xFFE5F3EB),
                              child: Icon(
                                Icons.campaign_outlined,
                                color: green,
                              ),
                            ),
                          )
                        else
                          const ColoredBox(
                            color: Color(0xFFE5F3EB),
                            child: Icon(Icons.campaign_outlined, color: green),
                          ),
                        Positioned(
                          right: 4,
                          bottom: 4,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 5,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: Colors.black54,
                              borderRadius: BorderRadius.circular(5),
                            ),
                            child: Text(
                              (post['category'] ?? 'Issue').toString(),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 9,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  );
                },
              );
            },
          ),
          if (_showingCachedProfile)
            const Padding(
              padding: EdgeInsets.only(top: 14),
              child: Text(
                'Offline view: showing your last synced profile.',
                style: TextStyle(color: Color(0xFF667085), fontSize: 12),
              ),
            ),
        ],
      ),
    ),
  );
}

class ProfileSettingsScreen extends StatelessWidget {
  const ProfileSettingsScreen({
    super.key,
    required this.profile,
    required this.platformConfig,
    required this.onSignOut,
    required this.onUseVoiceTranscript,
    required this.onEditProfile,
    required this.onChangeAvatar,
  });

  final Map<String, dynamic> profile;
  final Future<Map<String, dynamic>> platformConfig;
  final Future<void> Function() onSignOut;
  final void Function(String transcript, String submissionId)
  onUseVoiceTranscript;
  final VoidCallback onEditProfile;
  final VoidCallback onChangeAvatar;

  @override
  Widget build(BuildContext context) {
    final role = (profile['role'] ?? 'user').toString().toLowerCase();
    Widget item(
      IconData icon,
      String title,
      String subtitle,
      VoidCallback onTap,
    ) => ListTile(
      leading: Icon(icon, color: green),
      title: Text(
        title,
        style: const TextStyle(color: ink, fontWeight: FontWeight.w700),
      ),
      subtitle: Text(subtitle),
      trailing: const Icon(Icons.chevron_right, color: green),
      onTap: onTap,
    );

    Future<void> openVoiceReport() async {
      final result = await Navigator.of(context)
          .push(MaterialPageRoute(builder: (_) => const VoiceReportScreen()));
      if (!context.mounted || result is! Map) return;
      final transcript = result['transcript'];
      final submissionId = result['voiceSubmissionId'];
      if (transcript is String &&
          submissionId is String &&
          transcript.trim().isNotEmpty &&
          submissionId.isNotEmpty) {
        onUseVoiceTranscript(transcript, submissionId);
        Navigator.of(context).pop();
      }
    }

    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: ListView(
        children: [
          const Padding(
            padding: EdgeInsets.fromLTRB(18, 18, 18, 8),
            child: Text(
              'Account',
              style: TextStyle(color: ink, fontWeight: FontWeight.w900),
            ),
          ),
          item(
            Icons.edit_outlined,
            'Edit profile',
            'Name, username and bio',
            () {
              Navigator.of(context).pop();
              onEditProfile();
            },
          ),
          item(
            Icons.camera_alt_outlined,
            'Change profile photo',
            'Choose a photo or take a new one',
            () {
              Navigator.of(context).pop();
              onChangeAvatar();
            },
          ),
          item(
            Icons.verified_user_outlined,
            'Identity verification / KYC',
            'Verification status and documents',
            () {
              Navigator.of(context)
                  .push(MaterialPageRoute(builder: (_) => const KycScreen()));
            },
          ),
          item(
            Icons.flag_outlined,
            'My reports',
            'Track reports you submitted and their outcomes',
            () {
              Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => const ReportHistoryScreen()),
              );
            },
          ),
          item(
            Icons.privacy_tip_outlined,
            'Privacy and account settings',
            'Profile visibility and account controls',
            () {
              Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => const PrivacySettingsScreen(),
                ),
              );
            },
          ),
          const Divider(),
          const Padding(
            padding: EdgeInsets.fromLTRB(18, 14, 18, 8),
            child: Text(
              'Explore and create',
              style: TextStyle(color: ink, fontWeight: FontWeight.w900),
            ),
          ),
          FutureBuilder<Map<String, dynamic>>(
            future: platformConfig,
            builder: (context, snapshot) {
              if (snapshot.connectionState == ConnectionState.waiting) {
                return const Padding(
                  padding: EdgeInsets.symmetric(vertical: 18),
                  child: Center(child: CircularProgressIndicator()),
                );
              }
              if (snapshot.hasError) {
                return const ListTile(
                  leading: Icon(Icons.cloud_off_outlined),
                  title: Text('Workspace unavailable'),
                  subtitle: Text('Check your connection and reopen settings.'),
                );
              }
              final raw = snapshot.data?['workspaces'];
              final roleKey = role == 'user' ? 'citizen' : role;
              final modules = raw is Map && raw[roleKey] is List
                  ? (raw[roleKey] as List).whereType<String>().toSet()
                  : <String>{};
              return Column(
                children: [
                  if (modules.contains('map'))
                    item(
                      Icons.tune_outlined,
                      'Map operations',
                      'Inspect reports and map layers',
                      () {
                        Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) => const MapOperationsScreen(),
                          ),
                        );
                      },
                    ),
                  if (modules.contains('voice_report'))
                    item(
                      Icons.mic_none,
                      'Voice report',
                      'Speak an issue and review it',
                      openVoiceReport,
                    ),
                  if (modules.contains('initiatives'))
                    item(
                      Icons.volunteer_activism,
                      'Community initiatives',
                      'Discover projects and volunteer nearby',
                      () {
                        Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) => const InitiativesScreen(),
                          ),
                        );
                      },
                    ),
                  if (modules.contains('support'))
                    item(
                      Icons.support_agent,
                      'Help and support',
                      'Create a ticket or track replies',
                      () {
                        Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) => const SupportScreen(),
                          ),
                        );
                      },
                    ),
                  if (modules.contains('admin'))
                    item(
                      Icons.admin_panel_settings_outlined,
                      'Admin operations',
                      'Accounts, roles and organisations',
                      () {
                        Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) => const AdminOperationsScreen(),
                          ),
                        );
                      },
                    ),
                  if (modules.contains('government'))
                    item(
                      Icons.account_balance_outlined,
                      'Government operations',
                      'Cases in your assigned jurisdiction',
                      () {
                        Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) => const GovernmentOperationsScreen(),
                          ),
                        );
                      },
                    ),
                  if (modules.contains('support_staff'))
                    item(
                      Icons.headset_mic_outlined,
                      'Support workspace',
                      'Review tickets and replies',
                      () {
                        Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) => const SupportStaffScreen(),
                          ),
                        );
                      },
                    ),
                  if (modules.contains('moderation'))
                    item(
                      Icons.shield_outlined,
                      'Moderation queue',
                      'Review community content',
                      () {
                        Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) => const ModerationScreen(),
                          ),
                        );
                      },
                    ),
                  if (modules.contains('government_review'))
                    item(
                      Icons.fact_check_outlined,
                      'Government resolution review',
                      'Inspect reported resolutions',
                      () {
                        Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) =>
                                const GovernmentResolutionReviewScreen(),
                          ),
                        );
                      },
                    ),
                  if (modules.contains('initiative_review'))
                    item(
                      Icons.task_alt_outlined,
                      'Initiative outcome review',
                      'Review completed outcomes',
                      () {
                        Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) =>
                                const InitiativeOutcomeReviewScreen(),
                          ),
                        );
                      },
                    ),
                ],
              );
            },
          ),
          const Divider(),
          ListTile(
            leading: const Icon(Icons.logout, color: ink),
            title: const Text('Sign out'),
            onTap: () async {
              Navigator.of(context).pop();
              await onSignOut();
            },
          ),
        ],
      ),
    );
  }
}

class _InstagramProfileStat extends StatelessWidget {
  const _InstagramProfileStat({
    required this.label,
    required this.future,
    this.onTap,
  });
  final String label;
  final Future<List<dynamic>> future;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => FutureBuilder<List<dynamic>>(
    future: future,
    builder: (context, snapshot) => InkWell(
      onTap: onTap,
      child: Column(
        children: [
          Text(
            snapshot.hasData ? '${snapshot.data!.length}' : '—',
            style: const TextStyle(
              color: ink,
              fontWeight: FontWeight.w900,
              fontSize: 18,
            ),
          ),
          Text(label, style: const TextStyle(fontSize: 11)),
        ],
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
            final mentionPolicy = (p['mentionPolicy'] ?? 'everyone').toString();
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
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.alternate_email, color: green),
                  title: const Text(
                    'Who can mention you?',
                    style: TextStyle(fontWeight: FontWeight.w700),
                  ),
                  subtitle: Text(
                    {
                          'everyone': 'Everyone can mention you in comments and report notes.',
                          'following':
                              'Only people you follow can mention you.',
                          'nobody': 'Nobody can mention you.',
                        }[mentionPolicy] ??
                        'Everyone can mention you.',
                  ),
                  trailing: DropdownButton<String>(
                    value:
                        [
                          'everyone',
                          'following',
                          'nobody',
                        ].contains(mentionPolicy)
                        ? mentionPolicy
                        : 'everyone',
                    underline: const SizedBox.shrink(),
                    items: const [
                      DropdownMenuItem(
                        value: 'everyone',
                        child: Text('Everyone'),
                      ),
                      DropdownMenuItem(
                        value: 'following',
                        child: Text('People I follow'),
                      ),
                      DropdownMenuItem(value: 'nobody', child: Text('Nobody')),
                    ],
                    onChanged: saving
                        ? null
                        : (v) {
                            if (v != null) updateSetting({'mentionPolicy': v});
                          },
                  ),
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
  const KycScreen({
    super.key,
    this.requiredGate = false,
    this.onStatusChanged,
    this.onSignOut,
  });
  final bool requiredGate;
  final Future<void> Function()? onStatusChanged;
  final Future<void> Function()? onSignOut;
  @override
  State<KycScreen> createState() => _KycScreenState();
}

class _KycScreenState extends State<KycScreen> {
  final name = TextEditingController();
  final number = TextEditingController();
  final appealReason = TextEditingController();
  String docType = 'aadhaar';
  File? document;
  Map<String, dynamic>? status;
  bool loading = true;
  bool submitting = false;
  bool kycDisabled = false;
  String? error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final platform = await api.fetchPlatformConfig();
      final features = platform['features'] is Map
          ? Map<String, dynamic>.from(platform['features'] as Map)
          : <String, dynamic>{};
      if (features['kyc'] == false) {
        if (mounted)
          setState(() {
            kycDisabled = true;
            loading = false;
          });
        return;
      }
      final value = await api.fetchKyc();
      if (mounted)
        setState(() {
          status = value;
          loading = false;
          if (value != null) name.text = (value['fullName'] ?? '').toString();
        });
      if (value?['status'] == 'verified') await widget.onStatusChanged?.call();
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
      if (result['status'] == 'verified') await widget.onStatusChanged?.call();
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
    appBar: AppBar(
      automaticallyImplyLeading: !widget.requiredGate,
      title: const Text('Identity verification'),
      actions: [
        if (widget.requiredGate && widget.onSignOut != null)
          TextButton(
            onPressed: widget.onSignOut,
            child: const Text('Sign out'),
          ),
      ],
    ),
    body: loading
        ? const Center(child: CircularProgressIndicator(color: green))
        : kycDisabled
        ? const MessageState(
            icon: Icons.pause_circle_outline,
            title: 'Identity verification is paused',
            message: 'KYC is temporarily disabled by FixMyIndia. Existing verification records are retained, and you can continue using the platform.',
          )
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
                      'KYC status: ${(status?['status'] ?? 'not_started').toString().replaceAll('_', ' ').split(' ').map((word) => word.isEmpty ? word : '${word[0].toUpperCase()}${word.substring(1).toLowerCase()}').join(' ')}',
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
              if (widget.requiredGate && status?['status'] == 'pending')
                const Padding(
                  padding: EdgeInsets.only(top: 18),
                  child: Text(
                    'Your documents are under review. FixMyIndia will open when verification is approved.',
                    style: TextStyle(color: ink, height: 1.45),
                  ),
                ),
              if (status == null) ...[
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
                  isExpanded: true,
                  itemHeight: 52,
                  menuMaxHeight: 280,
                  borderRadius: BorderRadius.circular(16),
                  dropdownColor: Colors.white,
                  elevation: 8,
                  style: const TextStyle(
                    color: ink,
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                  ),
                  decoration: const InputDecoration(
                    labelText: 'Document type',
                    contentPadding: EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 16,
                    ),
                  ),
                  items: const [
                    DropdownMenuItem(value: 'aadhaar', child: Text('Aadhaar')),
                    DropdownMenuItem(value: 'pan', child: Text('PAN card')),
                    DropdownMenuItem(
                      value: 'dl',
                      child: Text('Driving licence'),
                    ),
                    DropdownMenuItem(value: 'voter', child: Text('Voter ID')),
                    DropdownMenuItem(
                      value: 'passport',
                      child: Text('Passport'),
                    ),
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
