import 'dart:io';

// ignore_for_file: deprecated_member_use

import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';

import 'api_service.dart';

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

  @override
  void initState() {
    super.initState();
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
    if (phone.text.trim().length < 10) {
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
    if (otp.text.trim().length < 4) {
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

class _HomeShellState extends State<HomeShell> {
  int tab = 0;

  @override
  Widget build(BuildContext context) => Scaffold(
    body: IndexedStack(
      index: tab,
      children: [
        const FeedScreen(),
        ReportScreen(onSubmitted: () => setState(() => tab = 0)),
        ProfileScreen(onSignOut: widget.onSignOut),
      ],
    ),
    bottomNavigationBar: NavigationBar(
      selectedIndex: tab,
      onDestinationSelected: (value) => setState(() => tab = value),
      backgroundColor: Colors.white,
      indicatorColor: const Color(0xFFDDF2E7),
      destinations: const [
        NavigationDestination(
          icon: Icon(Icons.dynamic_feed_outlined),
          selectedIcon: Icon(Icons.dynamic_feed),
          label: 'Updates',
        ),
        NavigationDestination(
          icon: Icon(Icons.add_a_photo_outlined),
          selectedIcon: Icon(Icons.add_a_photo),
          label: 'Report',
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

class FeedScreen extends StatefulWidget {
  const FeedScreen({super.key});
  @override
  State<FeedScreen> createState() => _FeedScreenState();
}

class _FeedScreenState extends State<FeedScreen> {
  late Future<List<dynamic>> posts;
  @override
  void initState() {
    super.initState();
    posts = api.fetchPosts();
  }

  Future<void> refresh() async {
    final next = api.fetchPosts();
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
          const SliverPadding(
            padding: EdgeInsets.fromLTRB(20, 4, 20, 10),
            sliver: SliverToBoxAdapter(
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      'Community reports',
                      style: TextStyle(
                        color: ink,
                        fontSize: 19,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  Text(
                    'LATEST',
                    style: TextStyle(
                      color: green,
                      fontSize: 10,
                      fontWeight: FontWeight.w900,
                      letterSpacing: 1.2,
                    ),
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
                  itemCount: items.length,
                  itemBuilder: (context, index) => items[index] is Map
                      ? IssueCard(
                          post: Map<String, dynamic>.from(items[index] as Map),
                        )
                      : const SizedBox.shrink(),
                );
              },
            ),
          ),
        ],
      ),
    ),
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
                      child: Text(
                        author,
                        style: const TextStyle(
                          color: Color(0xFF667085),
                          fontSize: 11,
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
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class ReportScreen extends StatefulWidget {
  const ReportScreen({super.key, required this.onSubmitted});
  final VoidCallback onSubmitted;
  @override
  State<ReportScreen> createState() => _ReportScreenState();
}

class _ReportScreenState extends State<ReportScreen> {
  final formKey = GlobalKey<FormState>();
  final category = TextEditingController();
  final description = TextEditingController();
  final stateName = TextEditingController();
  final district = TextEditingController();
  final picker = ImagePicker();
  File? image;
  Position? capturedPosition;
  bool anonymous = true;
  bool busy = false;
  String? error;

  @override
  void dispose() {
    category.dispose();
    description.dispose();
    stateName.dispose();
    district.dispose();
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
        setState(() {
          image = File(picked.path);
          capturedPosition = position;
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
      final path = await api.uploadPublicImage(image!);
      await api.createIssue(
        imageUrl: path,
        description: description.text.trim(),
        category: category.text.trim(),
        latitude: position.latitude,
        longitude: position.longitude,
        state: stateName.text.trim(),
        district: district.text.trim(),
        anonymous: anonymous,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Report submitted. Thank you for speaking up.'),
        ),
      );
      formKey.currentState!.reset();
      category.clear();
      description.clear();
      stateName.clear();
      district.clear();
      setState(() {
        image = null;
        capturedPosition = null;
        anonymous = true;
      });
      widget.onSubmitted();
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
                    style: const TextStyle(color: green, fontSize: 11, fontWeight: FontWeight.w600),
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
              const SizedBox(height: 12),
              TextFormField(
                controller: stateName,
                decoration: const InputDecoration(
                  labelText: 'State',
                  hintText: 'e.g. Odisha',
                ),
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: district,
                decoration: const InputDecoration(
                  labelText: 'District / city',
                  hintText: 'e.g. Bhubaneswar',
                ),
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

class ProfileScreen extends StatelessWidget {
  const ProfileScreen({super.key, required this.onSignOut});
  final Future<void> Function() onSignOut;

  @override
  Widget build(BuildContext context) => SafeArea(
    child: ListView(
      padding: const EdgeInsets.all(22),
      children: [
        const Text(
          'Your account',
          style: TextStyle(
            color: ink,
            fontSize: 26,
            fontWeight: FontWeight.w900,
          ),
        ),
        const SizedBox(height: 20),
        Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(20),
          ),
          child: const Row(
            children: [
              BrandMark(size: 50),
              SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'FixMyIndia member',
                      style: TextStyle(
                        color: ink,
                        fontWeight: FontWeight.w800,
                        fontSize: 16,
                      ),
                    ),
                    SizedBox(height: 4),
                    Text(
                      'Your voice can move your neighbourhood forward.',
                      style: TextStyle(
                        color: Color(0xFF667085),
                        fontSize: 12,
                        height: 1.4,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const ListTile(
          leading: Icon(Icons.verified_user_outlined, color: green),
          title: Text('Identity verification'),
          subtitle: Text(
            'Verified accounts can publish reports and interact with the community.',
          ),
        ),
        const ListTile(
          leading: Icon(Icons.privacy_tip_outlined, color: green),
          title: Text('Privacy by design'),
          subtitle: Text(
            'Anonymous reports hide your identity and approximate public location.',
          ),
        ),
        const SizedBox(height: 18),
        OutlinedButton.icon(
          onPressed: onSignOut,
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
