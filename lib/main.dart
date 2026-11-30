import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:firebase_core/firebase_core.dart';
import 'coin_engine.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  try {
    if (Firebase.apps.isEmpty) {
      await Firebase.initializeApp(options: CoinEngine.firebaseOptions);
    }
  } catch (_) {}
  SystemChrome.setSystemUIOverlayStyle(
    const SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: Brightness.light,
    ),
  );
  runApp(const SocialStreamApp());
}

class PlatformConfig {
  final String name;
  final String url;
  final Color accent;
  final IconData icon;

  const PlatformConfig({
    required this.name,
    required this.url,
    required this.accent,
    required this.icon,
  });
}

class SocialStreamApp extends StatelessWidget {
  const SocialStreamApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'SocialStream',
      debugShowCheckedModeBanner: false,
      theme: ThemeData.dark().copyWith(
        scaffoldBackgroundColor: const Color(0xFF0B0B0F),
      ),
      home: const StreamHomeScreen(),
    );
  }
}

class StreamHomeScreen extends StatefulWidget {
  const StreamHomeScreen({super.key});

  @override
  State<StreamHomeScreen> createState() => _StreamHomeScreenState();
}

class _StreamHomeScreenState extends State<StreamHomeScreen> {
  final CoinEngine _engine = CoinEngine();
  late final WebViewController _webController;
  int _selectedIndex = 0;
  bool _showSyncDrawer = false;
  bool _isLoadingPage = true;

  static const List<PlatformConfig> _platforms = [
    PlatformConfig(
      name: 'YouTube',
      url: 'https://m.youtube.com',
      accent: Color(0xFFFF0000),
      icon: Icons.play_arrow_rounded,
    ),
    PlatformConfig(
      name: 'TikTok',
      url: 'https://www.tiktok.com',
      accent: Color(0xFFFE2C55),
      icon: Icons.music_note_rounded,
    ),
    PlatformConfig(
      name: 'Instagram',
      url: 'https://www.instagram.com',
      accent: Color(0xFFE1306C),
      icon: Icons.camera_alt_outlined,
    ),
    PlatformConfig(
      name: 'Facebook',
      url: 'https://m.facebook.com',
      accent: Color(0xFF1877F2),
      icon: Icons.facebook_rounded,
    ),
    PlatformConfig(
      name: 'X',
      url: 'https://x.com',
      accent: Color(0xFF1D9BF0),
      icon: Icons.tag_rounded,
    ),
  ];

  PlatformConfig get _active => _platforms[_selectedIndex];

  @override
  void initState() {
    super.initState();
    _engine.init();
    _webController = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(const Color(0xFF0B0B0F))
      ..setNavigationDelegate(
        NavigationDelegate(
          onPageStarted: (_) {
            if (mounted) setState(() => _isLoadingPage = true);
          },
          onPageFinished: (url) {
            if (mounted) setState(() => _isLoadingPage = false);
            _autoDetectProfileFromUrl(url);
          },
        ),
      )
      ..loadRequest(Uri.parse(_active.url));
  }

  void _autoDetectProfileFromUrl(String url) {
    final uri = Uri.tryParse(url);
    if (uri == null || uri.pathSegments.isEmpty) return;
    final seg = uri.pathSegments.first;
    const ignored = {
      'web',
      'unified',
      'm',
      'mobile',
      'watch',
      'shorts',
      'explore',
      'reel',
      'reels',
      'home',
      'feed',
      'login',
      'accounts',
      'search',
      'results',
      'notifications',
      'messages',
      'trending',
      'gaming',
      'live',
      'foryou',
      'following',
      'settings',
      'help',
      'tos',
      'privacy',
      'i',
    };
    if (!ignored.contains(seg.toLowerCase()) && seg.length > 2) {
      final formatted = seg.startsWith('@') ? seg : '@$seg';
      _engine.updateSyncedHandle(_active.name, formatted);
    }
  }

  void _switchPlatform(int index) {
    if (_selectedIndex == index) return;
    setState(() {
      _selectedIndex = index;
      _showSyncDrawer = false;
    });
    _engine.resetSessionForNewVideo();
    _webController.loadRequest(Uri.parse(_platforms[index].url));
  }

  void _showSnack(String msg, {bool isWarning = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).clearSnackBars();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(msg, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600)),
        backgroundColor: isWarning ? const Color(0xFFD32F2F) : const Color(0xFF1E1E26),
        behavior: SnackBarBehavior.floating,
        duration: const Duration(seconds: 2),
      ),
    );
  }

  @override
  void dispose() {
    _engine.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _engine,
      builder: (context, _) {
        final isNegative = _engine.coins < 0;
        return Scaffold(
          body: SafeArea(
            child: Stack(
              children: [
                Column(
                  children: [
                    _buildTopPlatformBar(),
                    if (_isLoadingPage)
                      LinearProgressIndicator(
                        minHeight: 2,
                        color: _active.accent,
                        backgroundColor: Colors.transparent,
                      ),
                    Expanded(
                      child: WebViewWidget(controller: _webController),
                    ),
                  ],
                ),
                if (_showSyncDrawer)
                  Positioned(
                    top: 50,
                    left: 10,
                    right: 10,
                    child: _buildSyncDrawer(),
                  ),
                Positioned(
                  left: 12,
                  right: 12,
                  bottom: 12,
                  child: _buildFloatingEarningPill(isNegative),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildTopPlatformBar() {
    return Container(
      height: 46,
      padding: const EdgeInsets.symmetric(horizontal: 8),
      color: const Color(0xFF0E0E13),
      child: Row(
        children: [
          Expanded(
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: _platforms.length,
              separatorBuilder: (_, __) => const SizedBox(width: 6),
              itemBuilder: (context, index) {
                final p = _platforms[index];
                final active = index == _selectedIndex;
                return GestureDetector(
                  onTap: () => _switchPlatform(index),
                  child: Container(
                    margin: const EdgeInsets.symmetric(vertical: 6),
                    padding: const EdgeInsets.symmetric(horizontal: 11),
                    decoration: BoxDecoration(
                      color: active ? p.accent.withOpacity(0.18) : const Color(0xFF181820),
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(
                        color: active ? p.accent : Colors.white12,
                        width: 1.2,
                      ),
                    ),
                    child: Row(
                      children: [
                        Icon(p.icon, size: 15, color: active ? p.accent : Colors.white70),
                        const SizedBox(width: 5),
                        Text(
                          p.name,
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                            color: active ? Colors.white : Colors.white70,
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
          const SizedBox(width: 6),
          GestureDetector(
            onTap: () => setState(() => _showSyncDrawer = !_showSyncDrawer),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color: const Color(0xFF181820),
                borderRadius: BorderRadius.circular(18),
                border: Border.all(
                  color: _engine.isCloudSynced ? const Color(0xFF00C853) : Colors.white24,
                ),
              ),
              child: Row(
                children: [
                  Icon(
                    _engine.isCloudSynced ? Icons.cloud_done_rounded : Icons.sync_rounded,
                    size: 14,
                    color: _engine.isCloudSynced ? const Color(0xFF00C853) : Colors.white70,
                  ),
                  const SizedBox(width: 4),
                  const Text(
                    'Sync',
                    style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSyncDrawer() {
    return Material(
      color: const Color(0xFF14141C),
      elevation: 12,
      borderRadius: BorderRadius.circular(16),
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: Colors.white12),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text(
                  'Zero-Link Auto-Sync',
                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
                ),
                GestureDetector(
                  onTap: () => _engine.retryCloudSync(),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: (_engine.isCloudSynced ? const Color(0xFF00C853) : Colors.grey)
                          .withOpacity(0.18),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      _engine.syncStatus,
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: _engine.isCloudSynced ? const Color(0xFF00E676) : Colors.white70,
                      ),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              'Trust Score: ${_engine.trustScore}%  •  ID: ${_engine.deviceUid.length > 10 ? _engine.deviceUid.substring(0, 10) : _engine.deviceUid}',
              style: const TextStyle(fontSize: 11.5, color: Colors.white60),
            ),
            if (_engine.lastError.isNotEmpty) ...[
              const SizedBox(height: 4),
              Text(
                'Status: ${_engine.lastError}',
                style: const TextStyle(fontSize: 10.5, color: Colors.orangeAccent),
              ),
            ],
            const Divider(height: 16, color: Colors.white12),
            ..._platforms.map((p) {
              final handle = _engine.syncedHandles[p.name] ?? '';
              return Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(
                  children: [
                    Icon(p.icon, size: 16, color: p.accent),
                    const SizedBox(width: 8),
                    Text(p.name, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600)),
                    const Spacer(),
                    Text(
                      handle.isEmpty ? 'Browse profile to sync' : handle,
                      style: TextStyle(
                        fontSize: 12,
                        color: handle.isEmpty ? Colors.white38 : const Color(0xFF00E676),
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
  }

  Widget _buildFloatingEarningPill(bool isNegative) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: const Color(0xEE121218),
        borderRadius: BorderRadius.circular(28),
        border: Border.all(
          color: isNegative ? const Color(0xFFFF5252) : _active.accent.withOpacity(0.6),
          width: 1.2,
        ),
        boxShadow: const [
          BoxShadow(color: Colors.black54, blurRadius: 12, offset: Offset(0, 4)),
        ],
      ),
      child: Row(
        children: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                '${_engine.coins} Coins',
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w800,
                  color: isNegative ? const Color(0xFFFF5252) : Colors.white,
                ),
              ),
              Text(
                '${_engine.watchSeconds}s • ${_engine.multiplier}x',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  color: _active.accent,
                ),
              ),
            ],
          ),
          const Spacer(),
          _actionChip(
            label: 'Like',
            icon: _engine.likedCurrent ? Icons.thumb_up_alt : Icons.thumb_up_off_alt,
            unlocked: _engine.canLikeOrComment,
            active: _engine.likedCurrent,
            onTap: () async {
              final msg = await _engine.toggleLike();
              if (msg != null) _showSnack(msg, isWarning: msg.contains('-200'));
            },
          ),
          const SizedBox(width: 6),
          _actionChip(
            label: 'Sub',
            icon: _engine.subscribedCurrent ? Icons.check_circle : Icons.person_add_alt_1,
            unlocked: _engine.canSubscribeOrFollow,
            active: _engine.subscribedCurrent,
            onTap: () async {
              final msg = await _engine.toggleSubscribe();
              if (msg != null) _showSnack(msg, isWarning: msg.contains('-200'));
            },
          ),
          const SizedBox(width: 6),
          GestureDetector(
            onTap: _engine.sessionReward > 0
                ? () async {
                    final gained = _engine.sessionReward;
                    await _engine.claimCurrentSession();
                    _showSnack('+$gained Coins synced to Firebase!');
                  }
                : null,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
              decoration: BoxDecoration(
                color: _engine.sessionReward > 0 ? _active.accent : Colors.white12,
                borderRadius: BorderRadius.circular(20),
              ),
              child: Text(
                '+${_engine.sessionReward}',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w800,
                  color: _engine.sessionReward > 0 ? Colors.white : Colors.white38,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _actionChip({
    required String label,
    required IconData icon,
    required bool unlocked,
    required bool active,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
        decoration: BoxDecoration(
          color: active
              ? _active.accent.withOpacity(0.25)
              : (unlocked ? Colors.white10 : Colors.white.withOpacity(0.04)),
          borderRadius: BorderRadius.circular(18),
          border: Border.all(
            color: active ? _active.accent : (unlocked ? Colors.white24 : Colors.white10),
          ),
        ),
        child: Row(
          children: [
            Icon(
              unlocked ? icon : Icons.lock_outline,
              size: 13,
              color: active ? _active.accent : (unlocked ? Colors.white : Colors.white38),
            ),
            const SizedBox(width: 4),
            Text(
              label,
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
                color: unlocked ? Colors.white : Colors.white38,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
