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
  final TextEditingController _voucherController = TextEditingController();
  late final WebViewController _webController;
  int _selectedIndex = 0;
  bool _showSyncDrawer = false;
  bool _isLoadingPage = true;
  bool _manualBrowseMode = false;
  String _currentWebUrl = 'https://m.youtube.com';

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
    _webController = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(const Color(0xFF0B0B0F))
      ..setNavigationDelegate(
        NavigationDelegate(
          onPageStarted: (url) {
            _currentWebUrl = url;
            _engine.updateVideoFormat(_active.name, url);
            if (mounted) setState(() => _isLoadingPage = true);
          },
          onPageFinished: (url) {
            _currentWebUrl = url;
            _engine.updateVideoFormat(_active.name, url);
            if (mounted) setState(() => _isLoadingPage = false);
            _autoDetectProfileFromUrl(url);
          },
        ),
      );
    _bootPlatform(_active.name);
  }

  Future<void> _bootPlatform(String platformName) async {
    await _engine.init(initialPlatform: platformName);
    final camp = _engine.activeCampaign;
    if (camp != null) {
      _currentWebUrl = camp.targetUrl;
      _engine.updateVideoFormat(platformName, camp.targetUrl);
      _webController.loadRequest(Uri.parse(camp.targetUrl));
    } else {
      _currentWebUrl = _active.url;
      _engine.updateVideoFormat(platformName, _active.url);
      _webController.loadRequest(Uri.parse(_active.url));
    }
  }

  void _autoDetectProfileFromUrl(String url) {
    final uri = Uri.tryParse(url);
    if (uri == null || uri.pathSegments.isEmpty) return;
    final seg = uri.pathSegments.first;

    if (_active.name == 'YouTube' || _active.name == 'TikTok') {
      if (seg.startsWith('@') && seg.length > 2) {
        _engine.updateSyncedHandle(_active.name, seg);
      }
      return;
    }

    const ignored = {
      'web',
      'unified',
      'detail',
      'discover',
      'video',
      'videos',
      'tag',
      'tags',
      'music',
      'friends',
      'm',
      'mobile',
      'watch',
      'shorts',
      'explore',
      'reel',
      'reels',
      'stories',
      'story',
      'p',
      'tv',
      'home',
      'feed',
      'login',
      'accounts',
      'search',
      'results',
      'notifications',
      'messages',
      'direct',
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
      'intent',
      'share',
      'sharer',
      'status',
      'hashtag',
      'bookmarks',
      'lists',
      'communities',
      'premium',
      'pages',
      'groups',
      'events',
      'marketplace',
    };
    if (!ignored.contains(seg.toLowerCase()) && !seg.contains('.') && seg.length > 2) {
      final formatted = seg.startsWith('@') ? seg : '@$seg';
      _engine.updateSyncedHandle(_active.name, formatted);
    }
  }

  Future<void> _switchPlatform(int index) async {
    if (_selectedIndex == index) return;
    setState(() {
      _selectedIndex = index;
      _showSyncDrawer = false;
      _manualBrowseMode = false;
    });
    _engine.resetSessionForNewVideo();
    final pName = _platforms[index].name;
    final camp = await _engine.loadPoolForPlatform(pName);
    final target = camp?.targetUrl ?? _platforms[index].url;
    _currentWebUrl = target;
    _engine.updateVideoFormat(pName, target);
    _webController.loadRequest(Uri.parse(target));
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

  void _openCoinStoreSheet() {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: const Color(0xFF14141C),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (ctx) {
        bool redeeming = false;
        return StatefulBuilder(
          builder: (ctx, setModalState) {
            final packs = [
              {'coins': '1,000 Coins', 'boosts': '4 Boosts (20 Views)', 'tag': 'Starter'},
              {'coins': '3,000 Coins', 'boosts': '12 Boosts (60 Views)', 'tag': 'Creator'},
              {'coins': '10,000 Coins', 'boosts': '40 Boosts (200 Views)', 'tag': 'Viral'},
            ];
            return Padding(
              padding: EdgeInsets.only(
                left: 16,
                right: 16,
                top: 16,
                bottom: MediaQuery.of(ctx).viewInsets.bottom + 20,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text(
                        'Universal Coin Store',
                        style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
                      ),
                      GestureDetector(
                        onTap: () {
                          Clipboard.setData(ClipboardData(text: _engine.deviceUid));
                          _showSnack('Device ID copied: ${_engine.deviceUid}');
                        },
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                          decoration: BoxDecoration(
                            color: Colors.white10,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Text(
                            'Copy ID: ${_engine.deviceUid.length > 10 ? _engine.deviceUid.substring(0, 10) : _engine.deviceUid}',
                            style: const TextStyle(fontSize: 11, color: Color(0xFF00E676)),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  const Text(
                    'All coins share the exact same value & circular pool (250 Coins = 1 Boost / 5 Views).',
                    style: TextStyle(fontSize: 11.5, color: Colors.white60),
                  ),
                  const SizedBox(height: 12),
                  ...packs.map((pk) {
                    return Container(
                      margin: const EdgeInsets.only(bottom: 8),
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                      decoration: BoxDecoration(
                        color: const Color(0xFF1B1B24),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: Colors.white12),
                      ),
                      child: Row(
                        children: [
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                pk['coins']!,
                                style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800),
                              ),
                              Text(
                                pk['boosts']!,
                                style: const TextStyle(fontSize: 11, color: Colors.white60),
                              ),
                            ],
                          ),
                          const Spacer(),
                          GestureDetector(
                            onTap: () {
                              final orderText =
                                  'SocialStream Top-Up: ${pk['coins']} | Device ID: ${_engine.deviceUid}';
                              Clipboard.setData(ClipboardData(text: orderText));
                              Navigator.pop(ctx);
                              _showSnack('Order details copied! Send to Admin for JazzCash/EasyPaisa/USDT.');
                            },
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                              decoration: BoxDecoration(
                                color: _active.accent,
                                borderRadius: BorderRadius.circular(16),
                              ),
                              child: Text(
                                'Buy (${pk['tag']})',
                                style: const TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w700,
                                  color: Colors.white,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    );
                  }),
                  const Divider(height: 18, color: Colors.white12),
                  const Text(
                    'Redeem Top-Up Voucher Code',
                    style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _voucherController,
                          textCapitalization: TextCapitalization.characters,
                          style: const TextStyle(fontSize: 13, color: Colors.white),
                          decoration: InputDecoration(
                            hintText: 'Enter voucher code',
                            hintStyle: const TextStyle(color: Colors.white38, fontSize: 12.5),
                            filled: true,
                            fillColor: const Color(0xFF1B1B24),
                            contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(12),
                              borderSide: BorderSide.none,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      GestureDetector(
                        onTap: redeeming
                            ? null
                            : () async {
                                setModalState(() => redeeming = true);
                                final res = await _engine.redeemVoucherCode(_voucherController.text);
                                setModalState(() => redeeming = false);
                                if (res.startsWith('+')) {
                                  _voucherController.clear();
                                  if (ctx.mounted) Navigator.pop(ctx);
                                  _showSnack(res);
                                } else {
                                  _showSnack(res, isWarning: true);
                                }
                              },
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                          decoration: BoxDecoration(
                            color: const Color(0xFF00C853),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Text(
                            redeeming ? '...' : 'Redeem',
                            style: const TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w800,
                              color: Colors.white,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  @override
  void dispose() {
    _voucherController.dispose();
    _engine.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _engine,
      builder: (context, _) {
        final isNegative = _engine.coins < 0;
        final showEmptyPoolGate =
            !_engine.isLoadingPool && _engine.activeCampaign == null && !_manualBrowseMode;

        return Scaffold(
          body: SafeArea(
            child: Stack(
              children: [
                Column(
                  children: [
                    _buildTopPlatformBar(),
                    if (_isLoadingPage || _engine.isLoadingPool)
                      LinearProgressIndicator(
                        minHeight: 2,
                        color: _active.accent,
                        backgroundColor: Colors.transparent,
                      ),
                    Expanded(
                      child: Stack(
                        children: [
                          WebViewWidget(controller: _webController),
                          if (showEmptyPoolGate) _buildEmptyPoolGate(),
                        ],
                      ),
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

  Widget _buildEmptyPoolGate() {
    final syncedHandle = _engine.syncedHandles[_active.name] ?? '';
    return Container(
      color: const Color(0xF50B0B0F),
      padding: const EdgeInsets.symmetric(horizontal: 24),
      child: Center(
        child: Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            color: const Color(0xFF14141C),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: _active.accent.withOpacity(0.45)),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(_active.icon, size: 36, color: _active.accent),
              const SizedBox(height: 10),
              Text(
                '${_active.name} Creator Pool Empty',
                style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 6),
              const Text(
                'Free videos are blocked here. Only creators who spend 250 Coins appear in this circular pool.',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 12.5, color: Colors.white60, height: 1.4),
              ),
              const SizedBox(height: 16),
              GestureDetector(
                onTap: () {
                  setState(() => _manualBrowseMode = true);
                  _engine.setTimerPaused(false);
                  _webController.loadRequest(Uri.parse(_active.url));
                  _showSnack(
                    syncedHandle.isEmpty
                        ? 'Open your ${_active.name} profile to auto-sync!'
                        : 'Open Sync drawer to Boost $syncedHandle!',
                  );
                },
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 11),
                  decoration: BoxDecoration(
                    color: _active.accent,
                    borderRadius: BorderRadius.circular(24),
                  ),
                  child: Text(
                    syncedHandle.isEmpty
                        ? 'Open ${_active.name} to Sync My Profile'
                        : 'Browse ${_active.name} / Boost $syncedHandle',
                    style: const TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      color: Colors.white,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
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
                  'Zero-Link Auto-Sync & Boost',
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
              'Trust: ${_engine.trustScore}%  •  Pool: ${_engine.activeCampaignCount} live  •  ID: ${_engine.deviceUid.length > 10 ? _engine.deviceUid.substring(0, 10) : _engine.deviceUid}',
              style: const TextStyle(fontSize: 11, color: Colors.white60),
            ),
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
                    if (handle.isEmpty)
                      const Text(
                        'Browse profile to sync',
                        style: TextStyle(fontSize: 11.5, color: Colors.white38),
                      )
                    else ...[
                      Text(
                        handle,
                        style: const TextStyle(fontSize: 12, color: Color(0xFF00E676)),
                      ),
                      const SizedBox(width: 8),
                      GestureDetector(
                        onTap: () async {
                          final msg = await _engine.createZeroLinkBoost(p.name, _currentWebUrl);
                          setState(() {
                            _showSyncDrawer = false;
                            _manualBrowseMode = false;
                          });
                          if (_engine.activeCampaign != null) {
                            _webController.loadRequest(Uri.parse(_engine.activeCampaign!.targetUrl));
                          }
                          _showSnack(msg, isWarning: msg.startsWith('Need'));
                        },
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                          decoration: BoxDecoration(
                            color: p.accent,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: const Text(
                            'Boost 250',
                            style: TextStyle(
                              fontSize: 10.5,
                              fontWeight: FontWeight.w800,
                              color: Colors.white,
                            ),
                          ),
                        ),
                      ),
                    ],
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
    final modeTag = _engine.isShortVideo ? 'Short' : 'Long';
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
          GestureDetector(
            onTap: _openCoinStoreSheet,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    Text(
                      '${_engine.coins} Coins',
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w800,
                        color: isNegative ? const Color(0xFFFF5252) : Colors.white,
                      ),
                    ),
                    const SizedBox(width: 4),
                    const Icon(Icons.add_circle, size: 13, color: Color(0xFF00E676)),
                  ],
                ),
                Text(
                  '$modeTag ${_engine.watchSeconds}/${_engine.targetSeconds}s • ${_engine.multiplier}x',
                  style: TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w600,
                    color: _active.accent,
                  ),
                ),
              ],
            ),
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
                    final nextCamp = await _engine.claimCurrentSession(_active.name);
                    if (nextCamp != null) {
                      _webController.loadRequest(Uri.parse(nextCamp.targetUrl));
                    }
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
