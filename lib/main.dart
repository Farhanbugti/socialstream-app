import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'coin_engine.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setSystemUIOverlayStyle(
    const SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: Brightness.light,
    ),
  );
  runApp(const SocialStreamApp());
}

class PlatformConfig {
  final String id;
  final String name;
  final String url;
  final Color bgColor;
  final Color surfaceColor;
  final Color accentColor;
  final IconData icon;
  final String followLabel;

  const PlatformConfig({
    required this.id,
    required this.name,
    required this.url,
    required this.bgColor,
    required this.surfaceColor,
    required this.accentColor,
    required this.icon,
    required this.followLabel,
  });
}

const List<PlatformConfig> kPlatforms = [
  PlatformConfig(
    id: 'youtube',
    name: 'YouTube',
    url: 'https://m.youtube.com',
    bgColor: Color(0xFF0F0F0F),
    surfaceColor: Color(0xFF1F1F1F),
    accentColor: Color(0xFFFF0000),
    icon: Icons.play_arrow_rounded,
    followLabel: 'Sub',
  ),
  PlatformConfig(
    id: 'tiktok',
    name: 'TikTok',
    url: 'https://www.tiktok.com',
    bgColor: Color(0xFF000000),
    surfaceColor: Color(0xFF161823),
    accentColor: Color(0xFFFE2C55),
    icon: Icons.music_note_rounded,
    followLabel: 'Follow',
  ),
  PlatformConfig(
    id: 'instagram',
    name: 'Instagram',
    url: 'https://www.instagram.com',
    bgColor: Color(0xFF000000),
    surfaceColor: Color(0xFF181818),
    accentColor: Color(0xFFE1306C),
    icon: Icons.camera_alt_rounded,
    followLabel: 'Follow',
  ),
  PlatformConfig(
    id: 'facebook',
    name: 'Facebook',
    url: 'https://m.facebook.com',
    bgColor: Color(0xFF18191A),
    surfaceColor: Color(0xFF242526),
    accentColor: Color(0xFF1877F2),
    icon: Icons.facebook_rounded,
    followLabel: 'Follow',
  ),
  PlatformConfig(
    id: 'x',
    name: 'X',
    url: 'https://x.com',
    bgColor: Color(0xFF000000),
    surfaceColor: Color(0xFF16181C),
    accentColor: Color(0xFF1D9BF0),
    icon: Icons.close_rounded,
    followLabel: 'Follow',
  ),
];

class SocialStreamApp extends StatelessWidget {
  const SocialStreamApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'SocialStream',
      debugShowCheckedModeBanner: false,
      theme: ThemeData.dark(useMaterial3: true),
      home: const SocialStreamHome(),
    );
  }
}

class SocialStreamHome extends StatefulWidget {
  const SocialStreamHome({super.key});

  @override
  State<SocialStreamHome> createState() => _SocialStreamHomeState();
}

class _SocialStreamHomeState extends State<SocialStreamHome> {
  final CoinEngine _engine = CoinEngine();
  late final WebViewController _webController;

  int _selectedIndex = 0;
  bool _isLoadingPage = true;
  bool _isWatching = true;
  bool _showSyncDrawer = false;
  String? _alertMessage;
  bool _isAlertError = false;

  Timer? _watchTimer;
  Timer? _alertTimer;

  PlatformConfig get _currentPlatform => kPlatforms[_selectedIndex];

  @override
  void initState() {
    super.initState();
    _initEngine();
    _initWebView();
    _startWatchTimer();
  }

  Future<void> _initEngine() async {
    await _engine.loadSavedData();
    if (mounted) setState(() {});
  }

  void _initWebView() {
    _webController = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(_currentPlatform.bgColor)
      ..setNavigationDelegate(
        NavigationDelegate(
          onPageStarted: (_) {
            if (mounted) setState(() => _isLoadingPage = true);
          },
          onPageFinished: (_) {
            if (mounted) setState(() => _isLoadingPage = false);
          },
        ),
      )
      ..loadRequest(Uri.parse(_currentPlatform.url));
  }

  void _startWatchTimer() {
    _watchTimer?.cancel();
    _watchTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (_isWatching && !_showSyncDrawer && mounted) {
        setState(() {
          _engine.tickSecond();
        });
      }
    });
  }

  void _switchPlatform(int index) {
    if (index == _selectedIndex) return;
    setState(() {
      _selectedIndex = index;
      _isLoadingPage = true;
      _engine.resetSession();
    });
    _webController.setBackgroundColor(_currentPlatform.bgColor);
    _webController.loadRequest(Uri.parse(_currentPlatform.url));
  }

  void _showToast(String message, {bool isError = false}) {
    _alertTimer?.cancel();
    setState(() {
      _alertMessage = message;
      _isAlertError = isError;
    });
    _alertTimer = Timer(const Duration(seconds: 3), () {
      if (mounted) setState(() => _alertMessage = null);
    });
  }

  void _handleLike() {
    if (!_engine.canLikeOrComment) {
      _showToast('Watch ${_engine.likeUnlockRemaining}s more to unlock Like (+0.5x)');
      return;
    }
    final penalty = _engine.toggleLike();
    setState(() {});
    if (penalty != null) {
      _showToast(penalty, isError: true);
    } else if (_engine.liked) {
      _showToast('Like Bonus Active! +0.5x Multiplier');
    }
  }

  void _handleComment() {
    if (!_engine.canLikeOrComment) {
      _showToast('Watch ${_engine.likeUnlockRemaining}s more to unlock Comment (+0.5x)');
      return;
    }
    _engine.toggleComment();
    setState(() {});
    if (_engine.commented) {
      _showToast('Comment Bonus Active! +0.5x Multiplier');
    }
  }

  void _handleSubscribe() {
    if (!_engine.canSubscribe) {
      _showToast('Watch ${_engine.subUnlockRemaining}s more to unlock ${_currentPlatform.followLabel} (+1.0x)');
      return;
    }
    final penalty = _engine.toggleSubscribe();
    setState(() {});
    if (penalty != null) {
      _showToast(penalty, isError: true);
    } else if (_engine.subscribed) {
      _showToast('${_currentPlatform.followLabel} Bonus Active! +1.0x Multiplier');
    }
  }

  void _handleClaim() {
    final earned = _engine.claimSession();
    if (earned <= 0) {
      _showToast('Watch at least 5s to earn coins');
      return;
    }
    setState(() {});
    _showToast('+$earned Coins added to wallet!');
  }

  @override
  void dispose() {
    _watchTimer?.cancel();
    _alertTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final platform = _currentPlatform;
    final progress = (_engine.watchSeconds / 60.0).clamp(0.0, 1.0);

    return Scaffold(
      backgroundColor: platform.bgColor,
      body: SafeArea(
        child: Stack(
          children: [
            Column(
              children: [
                // 1. ULTRA-SLIM TOP BAR (Native Platform Switcher + Coin Balance + Auto-Sync)
                Container(
                  height: 50,
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  decoration: BoxDecoration(
                    color: platform.bgColor,
                    border: const Border(
                      bottom: BorderSide(color: Color(0xFF222222), width: 0.8),
                    ),
                  ),
                  child: Row(
                    children: [
                      // Scrollable Platform Switcher Icons
                      Expanded(
                        child: ListView.separated(
                          scrollDirection: Axis.horizontal,
                          itemCount: kPlatforms.length,
                          separatorBuilder: (_, __) => const SizedBox(width: 6),
                          itemBuilder: (context, index) {
                            final p = kPlatforms[index];
                            final active = index == _selectedIndex;
                            return GestureDetector(
                              onTap: () => _switchPlatform(index),
                              child: Center(
                                child: AnimatedContainer(
                                  duration: const Duration(milliseconds: 180),
                                  padding: EdgeInsets.symmetric(
                                    horizontal: active ? 10 : 8,
                                    vertical: 6,
                                  ),
                                  decoration: BoxDecoration(
                                    color: active ? p.accentColor : platform.surfaceColor,
                                    borderRadius: BorderRadius.circular(20),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(p.icon, size: 15, color: Colors.white),
                                      if (active) ...[
                                        const SizedBox(width: 4),
                                        Text(
                                          p.name,
                                          style: const TextStyle(
                                            color: Colors.white,
                                            fontSize: 12,
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                      ],
                                    ],
                                  ),
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                      const SizedBox(width: 6),

                      // Live Coin Pill
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                        decoration: BoxDecoration(
                          color: _engine.totalCoins < 0
                              ? const Color(0xFF4A1212)
                              : platform.surfaceColor,
                          borderRadius: BorderRadius.circular(18),
                          border: Border.all(
                            color: _engine.totalCoins < 0
                                ? Colors.redAccent
                                : const Color(0xFF333333),
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.monetization_on_rounded,
                              size: 14,
                              color: _engine.totalCoins < 0
                                  ? Colors.redAccent
                                  : const Color(0xFF22C55E),
                            ),
                            const SizedBox(width: 4),
                            Text(
                              '${_engine.totalCoins}',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.bold,
                                color: _engine.totalCoins < 0
                                    ? Colors.redAccent
                                    : Colors.white,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 6),

                      // Auto-Sync Drawer Trigger
                      GestureDetector(
                        onTap: () => setState(() => _showSyncDrawer = !_showSyncDrawer),
                        child: Container(
                          padding: const EdgeInsets.all(7),
                          decoration: BoxDecoration(
                            color: _showSyncDrawer
                                ? platform.accentColor
                                : platform.surfaceColor,
                            shape: BoxShape.circle,
                          ),
                          child: const Icon(
                            Icons.sync_rounded,
                            size: 16,
                            color: Colors.white,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),

                // 2. 80%+ FULL-SCREEN NATIVE WEBVIEW FEED
                Expanded(
                  child: Stack(
                    children: [
                      WebViewWidget(controller: _webController),
                      if (_isLoadingPage)
                        LinearProgressIndicator(
                          minHeight: 2,
                          color: platform.accentColor,
                          backgroundColor: Colors.transparent,
                        ),
                    ],
                  ),
                ),
              ],
            ),

            // 3. ANTI-CHEAT / REWARD TOAST BANNER
            if (_alertMessage != null)
              Positioned(
                top: 58,
                left: 12,
                right: 12,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                  decoration: BoxDecoration(
                    color: _isAlertError
                        ? const Color(0xFFDC2626)
                        : const Color(0xFF16A34A),
                    borderRadius: BorderRadius.circular(12),
                    boxShadow: const [
                      BoxShadow(color: Colors.black54, blurRadius: 10),
                    ],
                  ),
                  child: Row(
                    children: [
                      Icon(
                        _isAlertError
                            ? Icons.warning_amber_rounded
                            : Icons.check_circle_rounded,
                        color: Colors.white,
                        size: 18,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          _alertMessage!,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),

            // 4. ZERO-LINK AUTO-SYNC SLIDE-DOWN DRAWER
            if (_showSyncDrawer)
              Positioned(
                top: 50,
                left: 0,
                right: 0,
                child: Container(
                  margin: const EdgeInsets.all(10),
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: platform.surfaceColor,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: const Color(0xFF333333)),
                    boxShadow: const [
                      BoxShadow(color: Colors.black87, blurRadius: 18),
                    ],
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          const Text(
                            'Zero-Link Auto-Sync',
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.bold,
                              color: Colors.white,
                            ),
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                            decoration: BoxDecoration(
                              color: const Color(0xFF1E293B),
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Text(
                              'Trust: ${_engine.trustScore}%',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.bold,
                                color: _engine.trustScore >= 70
                                    ? const Color(0xFF38BDF8)
                                    : Colors.redAccent,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: kPlatforms.map((p) {
                          final synced = _engine.syncedPlatforms[p.id] ?? false;
                          return GestureDetector(
                            onTap: () => setState(() => _engine.toggleSync(p.id)),
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                              decoration: BoxDecoration(
                                color: synced ? p.accentColor : const Color(0xFF2A2A2A),
                                borderRadius: BorderRadius.circular(18),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(p.icon, size: 14, color: Colors.white),
                                  const SizedBox(width: 5),
                                  Text(
                                    '${p.name} ${synced ? "✓" : ""}',
                                    style: const TextStyle(
                                      fontSize: 12,
                                      color: Colors.white,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          );
                        }).toList(),
                      ),
                    ],
                  ),
                ),
              ),

            // 5. SLIM FLOATING EARNING PILL (Bottom Docked, Zero Dashboard Clutter)
            Positioned(
              left: 10,
              right: 10,
              bottom: 10,
              child: Container(
                padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
                decoration: BoxDecoration(
                  color: const Color(0xEB121212),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: const Color(0xFF2C2C2C)),
                  boxShadow: const [
                    BoxShadow(color: Colors.black87, blurRadius: 12),
                  ],
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // Thin Live Progress Bar
                    ClipRRect(
                      borderRadius: BorderRadius.circular(4),
                      child: LinearProgressIndicator(
                        value: progress,
                        minHeight: 3.5,
                        backgroundColor: const Color(0xFF2B2B2B),
                        color: platform.accentColor,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        // Watch Pause/Play Toggle + Timer
                        GestureDetector(
                          onTap: () => setState(() => _isWatching = !_isWatching),
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 5),
                            decoration: BoxDecoration(
                              color: const Color(0xFF222222),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  _isWatching ? Icons.pause_rounded : Icons.play_arrow_rounded,
                                  size: 14,
                                  color: Colors.white,
                                ),
                                const SizedBox(width: 3),
                                Text(
                                  '${_engine.watchSeconds}s',
                                  style: const TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.bold,
                                    color: Colors.white,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),

                        // Compact Time-Gated Action Chips
                        _ActionChip(
                          label: _engine.canLikeOrComment
                              ? 'Like'
                              : '${_engine.likeUnlockRemaining}s',
                          icon: _engine.canLikeOrComment
                              ? Icons.favorite_rounded
                              : Icons.lock_rounded,
                          active: _engine.liked,
                          unlocked: _engine.canLikeOrComment,
                          accent: platform.accentColor,
                          onTap: _handleLike,
                        ),
                        const SizedBox(width: 5),
                        _ActionChip(
                          label: _engine.canLikeOrComment
                              ? 'Cmt'
                              : '${_engine.likeUnlockRemaining}s',
                          icon: _engine.canLikeOrComment
                              ? Icons.chat_bubble_rounded
                              : Icons.lock_rounded,
                          active: _engine.commented,
                          unlocked: _engine.canLikeOrComment,
                          accent: platform.accentColor,
                          onTap: _handleComment,
                        ),
                        const SizedBox(width: 5),
                        _ActionChip(
                          label: _engine.canSubscribe
                              ? platform.followLabel
                              : '${_engine.subUnlockRemaining}s',
                          icon: _engine.canSubscribe
                              ? Icons.person_add_rounded
                              : Icons.lock_rounded,
                          active: _engine.subscribed,
                          unlocked: _engine.canSubscribe,
                          accent: platform.accentColor,
                          onTap: _handleSubscribe,
                        ),

                        const Spacer(),

                        // Multiplier + 1-Tap Claim Button
                        GestureDetector(
                          onTap: _handleClaim,
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                            decoration: BoxDecoration(
                              color: _engine.sessionReward > 0
                                  ? platform.accentColor
                                  : const Color(0xFF2A2A2A),
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Text(
                              _engine.sessionReward > 0
                                  ? '+${_engine.sessionReward} (${_engine.multiplier.toStringAsFixed(1)}x)'
                                  : '0c',
                              style: const TextStyle(
                                fontSize: 11,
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
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ActionChip extends StatelessWidget {
  final String label;
  final IconData icon;
  final bool active;
  final bool unlocked;
  final Color accent;
  final VoidCallback onTap;

  const _ActionChip({
    required this.label,
    required this.icon,
    required this.active,
    required this.unlocked,
    required this.accent,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 5),
        decoration: BoxDecoration(
          color: active
              ? accent
              : (unlocked ? const Color(0xFF262626) : const Color(0xFF1B1B1B)),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: active
                ? accent
                : (unlocked ? const Color(0xFF3E3E3E) : const Color(0xFF262626)),
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              icon,
              size: 12,
              color: active || unlocked ? Colors.white : const Color(0xFF777777),
            ),
            const SizedBox(width: 3),
            Text(
              label,
              style: TextStyle(
                fontSize: 10,
                fontWeight: FontWeight.w700,
                color: active || unlocked ? Colors.white : const Color(0xFF777777),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
