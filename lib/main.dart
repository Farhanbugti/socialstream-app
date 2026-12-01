import 'dart:async';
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
  final TextEditingController _inviteController = TextEditingController();
  late final WebViewController _webController;
  Timer? _urlPollTimer;
  String _lastPolledUrl = '';
  String _activeCreatorChannelPrefix = '';
  int _selectedIndex = 0;
  bool _showSyncDrawer = false;
  bool _isLoadingPage = true;
  bool _isRedirectingCreator = false;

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

  bool _isSignInFlow(String url) {
    final lower = url.toLowerCase();
    return lower.contains('accounts.google.') ||
        lower.contains('signin') ||
        lower.contains('login') ||
        lower.contains('oauth') ||
        lower.contains('servicelogin');
  }

  bool _isPlatformHomeUrl(String url) {
    final clean = url.toLowerCase().replaceAll(RegExp(r'/$'), '');
    final base = _active.url.toLowerCase().replaceAll(RegExp(r'/$'), '');
    return clean == base || clean == '$base/feed' || clean == '$base/foryou';
  }

  bool _isAllowedCreatorUrl(String url) {
    if (_isSignInFlow(url) || _isPlatformHomeUrl(url)) return true;
    final lower = url.toLowerCase();
    final creator = _engine.activeCreator;
    if (creator != null) {
      final target = creator.targetUrl.toLowerCase();
      final handle = creator.handle.toLowerCase();
      if (target.isNotEmpty && lower.contains(target)) return true;
      if (handle.isNotEmpty && lower.contains(handle)) return true;
    }
    if (_activeCreatorChannelPrefix.isNotEmpty &&
        lower.contains(_activeCreatorChannelPrefix)) {
      return true;
    }
    if ((lower.contains('/watch?') || lower.contains('/shorts/') || lower.contains('/video/')) &&
        _activeCreatorChannelPrefix.isNotEmpty &&
        _lastPolledUrl.toLowerCase().contains(_activeCreatorChannelPrefix)) {
      return true;
    }
    return false;
  }

  Future<void> _enforceCircleOnlyIfNeeded(String url) async {
    if (!_engine.autoCircle || _isRedirectingCreator) return;
    if (_isAllowedCreatorUrl(url)) return;

    _isRedirectingCreator = true;
    try {
      var creator = _engine.activeCreator;
      creator ??= await _engine.skipToNextCreator(_active.name);
      if (creator != null && creator.targetUrl.isNotEmpty) {
        _setCreatorTarget(creator.targetUrl, creator.handle);
        await _engine.onWebUrlUpdated(_active.name, creator.targetUrl);
        _webController.loadRequest(Uri.parse(creator.targetUrl));
        _showSnack('Circle ON: Showing creators only (turn Circle OFF to browse any channel)');
      }
    } finally {
      Future.delayed(const Duration(seconds: 2), () {
        _isRedirectingCreator = false;
      });
    }
  }

  void _setCreatorTarget(String targetUrl, String handle) {
    _lastPolledUrl = targetUrl;
    if (handle.trim().isNotEmpty) {
      _activeCreatorChannelPrefix = handle.trim().toLowerCase();
    } else {
      _activeCreatorChannelPrefix = targetUrl.toLowerCase();
    }
  }

  @override
  void initState() {
    super.initState();
    _engine.onAutoClaimed = (res) {
      if (!mounted) return;
      if (_engine.autoCircle &&
          res.creator != null &&
          !_isSignInFlow(_lastPolledUrl)) {
        _setCreatorTarget(res.creator!.targetUrl, res.creator!.handle);
        _webController.loadRequest(Uri.parse(res.creator!.targetUrl));
      }
      _showSnack(
        res.transferred && res.fromHandle.isNotEmpty
            ? '+${res.gained} Coins auto-deposited from ${res.fromHandle}!'
            : '+${res.gained} Coins auto-deposited to your wallet!',
      );
    };

    _webController = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(const Color(0xFF0B0B0F))
      ..setNavigationDelegate(
        NavigationDelegate(
          onPageStarted: (url) {
            _lastPolledUrl = url;
            _engine.onWebUrlUpdated(_active.name, url);
            if (mounted) setState(() => _isLoadingPage = true);
          },
          onPageFinished: (url) {
            _lastPolledUrl = url;
            _engine.onWebUrlUpdated(_active.name, url);
            if (mounted) setState(() => _isLoadingPage = false);
            _autoDetectProfileFromUrl(url);
            _enforceCircleOnlyIfNeeded(url);
          },
        ),
      );
    _bootPlatform(_active.name);
    _startSpaUrlWatcher();
  }

  void _startSpaUrlWatcher() {
    _urlPollTimer?.cancel();
    _urlPollTimer = Timer.periodic(const Duration(seconds: 2), (_) async {
      try {
        final currentUrl = await _webController.currentUrl();
        if (currentUrl != null &&
            currentUrl.isNotEmpty &&
            currentUrl != _lastPolledUrl) {
          _lastPolledUrl = currentUrl;
          await _engine.onWebUrlUpdated(_active.name, currentUrl);
          await _autoDetectProfileFromUrl(currentUrl);
          await _enforceCircleOnlyIfNeeded(currentUrl);
        }
      } catch (_) {}
    });
  }

  Future<void> _bootPlatform(String platformName) async {
    await _engine.init(initialPlatform: platformName);
    if (_engine.autoCircle) {
      var creator = _engine.activeCreator;
      creator ??= await _engine.skipToNextCreator(platformName);
      if (creator != null && creator.targetUrl.isNotEmpty) {
        _setCreatorTarget(creator.targetUrl, creator.handle);
        await _engine.onWebUrlUpdated(platformName, creator.targetUrl);
        _webController.loadRequest(Uri.parse(creator.targetUrl));
        return;
      }
    }
    _activeCreatorChannelPrefix = '';
    final target = _active.url;
    _lastPolledUrl = target;
    await _engine.onWebUrlUpdated(platformName, target);
    _webController.loadRequest(Uri.parse(target));
  }

  Future<void> _handleToggleCircle() async {
    await Future.sync(() => _engine.toggleAutoCircle());
    if (mounted) {
      setState(() => _showSyncDrawer = false);
    }

    if (_engine.autoCircle) {
      await _engine.loadPoolForPlatform(_active.name);
      var creator = _engine.activeCreator;
      creator ??= await _engine.skipToNextCreator(_active.name);
      if (creator != null && creator.targetUrl.isNotEmpty) {
        _setCreatorTarget(creator.targetUrl, creator.handle);
        await _engine.onWebUrlUpdated(_active.name, creator.targetUrl);
        _webController.loadRequest(Uri.parse(creator.targetUrl));
        _showSnack('Circle ON: Showing creators only (${creator.handle})');
      } else {
        _showSnack('Circle ON: Creators-only mode active');
      }
    } else {
      _activeCreatorChannelPrefix = '';
      _engine.resetSessionForNewVideo();
      final target = _active.url;
      _lastPolledUrl = target;
      await _engine.onWebUrlUpdated(_active.name, target);
      _webController.loadRequest(Uri.parse(target));
      _showSnack('Circle OFF: Free browsing — watch any channel');
    }
  }

  Future<void> _autoDetectProfileFromUrl(String url) async {
    if (_isSignInFlow(url)) return;

    final poolCreatorHandle = _engine.activeCreator?.handle.toLowerCase() ?? '';
    if (poolCreatorHandle.isNotEmpty &&
        url.toLowerCase().contains(poolCreatorHandle)) {
      return;
    }

    if ((_engine.syncedHandles[_active.name] ?? '').isNotEmpty) {
      return;
    }

    final uri = Uri.tryParse(url);
    if (uri == null || uri.pathSegments.isEmpty) return;
    final seg = uri.pathSegments.first;

    if (_active.name == 'YouTube' || _active.name == 'TikTok') {
      if (seg.startsWith('@') && seg.length > 2) {
        final msg = await _engine.updateSyncedHandle(_active.name, seg, url);
        if (msg != null) _showSnack(msg);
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
      final msg = await _engine.updateSyncedHandle(_active.name, formatted, url);
      if (msg != null) _showSnack(msg);
    }
  }

  Future<void> _triggerWebAutoEngage({required bool isSubscribe}) async {
    final js = isSubscribe
        ? """
          (function() {
            function fireClick(el) {
              if (!el) return;
              try {
                el.dispatchEvent(new PointerEvent('pointerdown', {bubbles: true, cancelable: true}));
                el.dispatchEvent(new MouseEvent('mousedown', {bubbles: true, cancelable: true}));
                el.dispatchEvent(new PointerEvent('pointerup', {bubbles: true, cancelable: true}));
                el.dispatchEvent(new MouseEvent('mouseup', {bubbles: true, cancelable: true}));
              } catch (e) {}
              el.click();
            }
            var btns = document.querySelectorAll('button, [role="button"]');
            for (var i = 0; i < btns.length; i++) {
              var txt = (btns[i].innerText || btns[i].getAttribute('aria-label') || '').trim().toLowerCase();
              if (txt === 'subscribe' || txt === 'follow' || txt.indexOf('subscribe to') === 0) {
                fireClick(btns[i]);
                return 'CLICKED';
              }
            }
            var bodyTxt = (document.body.innerText || '').toLowerCase();
            if (bodyTxt.indexOf('sign in') !== -1 && bodyTxt.indexOf('subscribed') === -1) {
              return 'SIGN_IN_NEEDED';
            }
            return 'NOT_FOUND';
          })();
        """
        : """
          (function() {
            function fireClick(el) {
              if (!el) return;
              try {
                el.dispatchEvent(new PointerEvent('pointerdown', {bubbles: true, cancelable: true}));
                el.dispatchEvent(new MouseEvent('mousedown', {bubbles: true, cancelable: true}));
                el.dispatchEvent(new PointerEvent('pointerup', {bubbles: true, cancelable: true}));
                el.dispatchEvent(new MouseEvent('mouseup', {bubbles: true, cancelable: true}));
              } catch (e) {}
              el.click();
            }

            var directSelectors = [
              'like-button-view-model button',
              'segmented-like-dislike-button-view-model button:first-of-type',
              'ytm-segmented-like-dislike-button-renderer button:first-of-type',
              '#like-button button',
              'button[aria-label*="like this video" i]',
              'button[aria-label*="i like this" i]'
            ];
            for (var s = 0; s < directSelectors.length; s++) {
              var el = document.querySelector(directSelectors[s]);
              if (el) {
                if (el.getAttribute('aria-pressed') === 'true') return 'ALREADY_LIKED';
                fireClick(el);
                return 'CLICKED';
              }
            }

            var btns = document.querySelectorAll('button, [role="button"]');
            for (var i = 0; i < btns.length; i++) {
              var lbl = (btns[i].getAttribute('aria-label') || btns[i].innerText || '').trim().toLowerCase();
              if (!lbl || lbl.indexOf('dislike') !== -1 || lbl.indexOf('comment') !== -1) continue;
              if (btns[i].getAttribute('aria-pressed') === 'true') return 'ALREADY_LIKED';
              if (lbl.indexOf('like this') !== -1 || lbl === 'like') {
                fireClick(btns[i]);
                return 'CLICKED';
              }
            }

            var bodyTxt = (document.body.innerText || '').toLowerCase();
            if (bodyTxt.indexOf('sign in') !== -1) {
              return 'SIGN_IN_NEEDED';
            }
            return 'NOT_FOUND';
          })();
        """;

    try {
      final res = await _webController.runJavaScriptReturningResult(js);
      final status = res.toString().replaceAll('"', '');
      if (status == 'SIGN_IN_NEEDED') {
        _showSnack('Bonus applied! Sign in on ${_active.name} so real likes & subs count too.');
      }
    } catch (_) {}
  }

  Future<void> _handleSkipNext() async {
    final nextCreator = await _engine.skipToNextCreator(_active.name);
    if (nextCreator != null) {
      _setCreatorTarget(nextCreator.targetUrl, nextCreator.handle);
      await _engine.onWebUrlUpdated(_active.name, nextCreator.targetUrl);
      _webController.loadRequest(Uri.parse(nextCreator.targetUrl));
      _showSnack('Skipped to ${nextCreator.handle}');
    } else {
      _activeCreatorChannelPrefix = '';
      _lastPolledUrl = _active.url;
      await _engine.onWebUrlUpdated(_active.name, _active.url);
      _webController.loadRequest(Uri.parse(_active.url));
      _showSnack('Loaded fresh ${_active.name} feed');
    }
  }

  Future<void> _switchPlatform(int index) async {
    if (_selectedIndex == index) return;
    setState(() {
      _selectedIndex = index;
      _showSyncDrawer = false;
    });
    _engine.resetSessionForNewVideo();
    final pName = _platforms[index].name;
    await _engine.loadPoolForPlatform(pName);

    if (_engine.autoCircle) {
      var creator = _engine.activeCreator;
      creator ??= await _engine.skipToNextCreator(pName);
      if (creator != null && creator.targetUrl.isNotEmpty) {
        _setCreatorTarget(creator.targetUrl, creator.handle);
        await _engine.onWebUrlUpdated(pName, creator.targetUrl);
        _webController.loadRequest(Uri.parse(creator.targetUrl));
        return;
      }
    }

    _activeCreatorChannelPrefix = '';
    final target = _platforms[index].url;
    _lastPolledUrl = target;
    await _engine.onWebUrlUpdated(pName, target);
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
        duration: const Duration(seconds: 3),
      ),
    );
  }

  void _openSetHandleDialog(PlatformConfig p) {
    final existing = _engine.syncedHandles[p.name] ?? '';
    final ctrl = TextEditingController(text: existing);
    showDialog(
      context: context,
      builder: (ctx) {
        return AlertDialog(
          backgroundColor: const Color(0xFF16161E),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          title: Text('Your ${p.name} Channel / Handle', style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
          content: TextField(
            controller: ctrl,
            autofocus: true,
            style: const TextStyle(fontSize: 13.5, color: Colors.white),
            decoration: InputDecoration(
              hintText: '@yourhandle',
              hintStyle: const TextStyle(color: Colors.white38),
              filled: true,
              fillColor: const Color(0xFF1F1F2B),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide.none,
              ),
            ),
          ),
          actions: [
            if (existing.isNotEmpty)
              TextButton(
                onPressed: () async {
                  await _engine.clearSyncedHandle(p.name);
                  if (ctx.mounted) Navigator.pop(ctx);
                  _showSnack('${p.name} handle cleared');
                },
                child: const Text('Clear', style: TextStyle(color: Color(0xFFFF5252))),
              ),
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancel', style: TextStyle(color: Colors.white54)),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(backgroundColor: p.accent),
              onPressed: () async {
                final msg = await _engine.updateSyncedHandle(p.name, ctrl.text, '');
                if (ctx.mounted) Navigator.pop(ctx);
                if (msg != null) _showSnack(msg);
              },
              child: const Text('Save', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
            ),
          ],
        );
      },
    );
  }

  void _openRecoveryPinDialog() {
    final pinCtrl = TextEditingController(text: _engine.recoveryPin);
    final restoreHandleCtrl = TextEditingController();
    final restorePinCtrl = TextEditingController();
    bool restoring = false;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: const Color(0xFF14141C),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setModalState) {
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
                  const Text(
                    '4-Digit Coins Recovery PIN',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
                  ),
                  const SizedBox(height: 6),
                  const Text(
                    'Set a 4-digit secret PIN so you can restore your coins if you reinstall the app or change phones.',
                    style: TextStyle(fontSize: 11.5, color: Colors.white60),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: pinCtrl,
                          keyboardType: TextInputType.number,
                          maxLength: 4,
                          style: const TextStyle(fontSize: 14, color: Colors.white, letterSpacing: 4),
                          decoration: InputDecoration(
                            counterText: '',
                            hintText: 'Enter 4-digit PIN',
                            hintStyle: const TextStyle(color: Colors.white38, letterSpacing: 0),
                            filled: true,
                            fillColor: const Color(0xFF1B1B24),
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(12),
                              borderSide: BorderSide.none,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      ElevatedButton(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF00C853),
                          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                        ),
                        onPressed: () async {
                          final msg = await _engine.setRecoveryPin(pinCtrl.text);
                          if (ctx.mounted) Navigator.pop(ctx);
                          _showSnack(msg, isWarning: !msg.contains('saved'));
                        },
                        child: const Text('Save PIN', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
                      ),
                    ],
                  ),
                  const Divider(height: 22, color: Colors.white12),
                  const Text(
                    'Restore Old Wallet on This Phone',
                    style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: restoreHandleCtrl,
                    style: const TextStyle(fontSize: 13, color: Colors.white),
                    decoration: InputDecoration(
                      hintText: 'Your synced @handle (e.g. @yourchannel)',
                      hintStyle: const TextStyle(color: Colors.white38, fontSize: 12),
                      filled: true,
                      fillColor: const Color(0xFF1B1B24),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: BorderSide.none,
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: restorePinCtrl,
                          keyboardType: TextInputType.number,
                          maxLength: 4,
                          style: const TextStyle(fontSize: 13.5, color: Colors.white, letterSpacing: 4),
                          decoration: InputDecoration(
                            counterText: '',
                            hintText: 'Old 4-digit PIN',
                            hintStyle: const TextStyle(color: Colors.white38, letterSpacing: 0, fontSize: 12),
                            filled: true,
                            fillColor: const Color(0xFF1B1B24),
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(12),
                              borderSide: BorderSide.none,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      ElevatedButton(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFFFFB300),
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
                        ),
                        onPressed: restoring
                            ? null
                            : () async {
                                setModalState(() => restoring = true);
                                final msg = await _engine.restoreWalletByHandleAndPin(
                                  restoreHandleCtrl.text,
                                  restorePinCtrl.text,
                                );
                                setModalState(() => restoring = false);
                                if (msg.startsWith('Success')) {
                                  if (ctx.mounted) Navigator.pop(ctx);
                                  _showSnack(msg);
                                } else {
                                  _showSnack(msg, isWarning: true);
                                }
                              },
                        child: Text(
                          restoring ? '...' : 'Restore',
                          style: const TextStyle(color: Colors.black, fontWeight: FontWeight.w800),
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
              {'coins': '1,000 Coins', 'boosts': 'Up to 33 Real Engagements', 'tag': 'Starter'},
              {'coins': '3,000 Coins', 'boosts': 'Up to 100 Real Engagements', 'tag': 'Creator'},
              {'coins': '10,000 Coins', 'boosts': 'Up to 330 Real Engagements', 'tag': 'Viral'},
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
                    'Coins circulate directly between users: earn by watching videos, or top up to keep your synced accounts LIVE.',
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
    _urlPollTimer?.cancel();
    _voucherController.dispose();
    _inviteController.dispose();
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
                    if (_isLoadingPage || _engine.isLoadingPool)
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
                  left: 10,
                  right: 10,
                  bottom: 66,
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
                    padding: const EdgeInsets.symmetric(horizontal: 10),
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
                        const SizedBox(width: 4),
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
          const SizedBox(width: 5),
          GestureDetector(
            onTap: _handleToggleCircle,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
              decoration: BoxDecoration(
                color: _engine.autoCircle
                    ? const Color(0xFFFFB300).withOpacity(0.22)
                    : const Color(0xFF181820),
                borderRadius: BorderRadius.circular(18),
                border: Border.all(
                  color: _engine.autoCircle ? const Color(0xFFFFB300) : Colors.white24,
                ),
              ),
              child: Row(
                children: [
                  Icon(
                    _engine.autoCircle ? Icons.radio_button_checked : Icons.radio_button_off,
                    size: 13,
                    color: _engine.autoCircle ? const Color(0xFFFFD54F) : Colors.white60,
                  ),
                  const SizedBox(width: 4),
                  Text(
                    _engine.autoCircle ? 'Circle ON' : 'Circle OFF',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: _engine.autoCircle ? const Color(0xFFFFD54F) : Colors.white70,
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(width: 5),
          GestureDetector(
            onTap: () => setState(() => _showSyncDrawer = !_showSyncDrawer),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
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
    final userLive = _engine.isUserLiveInPool;
    final statusLabel = userLive
        ? 'LIVE (Sharing Coins)'
        : (_engine.coins >= CoinEngine.minPoolCoins && !_engine.autoCircle
            ? 'Turn Circle ON to go LIVE'
            : 'Need 30 Coins');

    return ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.of(context).size.height * 0.66,
      ),
      child: Material(
        color: const Color(0xFF14141C),
        elevation: 12,
        borderRadius: BorderRadius.circular(16),
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: Colors.white12),
          ),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text(
                      'Live Mutual Circle',
                      style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
                    ),
                    Row(
                      children: [
                        GestureDetector(
                          onTap: _handleToggleCircle,
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                            decoration: BoxDecoration(
                              color: (_engine.autoCircle ? const Color(0xFFFFB300) : Colors.white12)
                                  .withOpacity(0.22),
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(
                                color: _engine.autoCircle ? const Color(0xFFFFB300) : Colors.white24,
                              ),
                            ),
                            child: Text(
                              _engine.autoCircle ? 'Circle: ON' : 'Circle: OFF',
                              style: TextStyle(
                                fontSize: 10.5,
                                fontWeight: FontWeight.w700,
                                color: _engine.autoCircle ? const Color(0xFFFFD54F) : Colors.white60,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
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
                                fontSize: 10.5,
                                fontWeight: FontWeight.w600,
                                color: _engine.isCloudSynced ? const Color(0xFF00E676) : Colors.white70,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  'Trust: ${_engine.trustScore}%  •  Creators: ${_engine.liveCreatorsCount}  •  $statusLabel',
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
                        if (handle.isNotEmpty) ...[
                          ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 115),
                            child: Text(
                              handle,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontSize: 11.5, color: Color(0xFF00E676)),
                            ),
                          ),
                          const SizedBox(width: 6),
                          if (userLive)
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                              decoration: BoxDecoration(
                                color: const Color(0x2600E676),
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: const Text(
                                'LIVE',
                                style: TextStyle(
                                  fontSize: 9.5,
                                  fontWeight: FontWeight.w800,
                                  color: Color(0xFF00E676),
                                ),
                              ),
                            ),
                          const SizedBox(width: 5),
                        ],
                        GestureDetector(
                          onTap: () => _openSetHandleDialog(p),
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                            decoration: BoxDecoration(
                              color: Colors.white10,
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(color: Colors.white12),
                            ),
                            child: Text(
                              handle.isEmpty ? 'Set' : 'Edit',
                              style: const TextStyle(
                                fontSize: 10.5,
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
                Row(
                  children: [
                    Expanded(
                      child: GestureDetector(
                        onTap: _openRecoveryPinDialog,
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                          decoration: BoxDecoration(
                            color: const Color(0xFF1C1C26),
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: Colors.white12),
                          ),
                          child: Row(
                            children: [
                              const Icon(Icons.lock_reset_rounded, size: 15, color: Color(0xFFFFD54F)),
                              const SizedBox(width: 6),
                              Text(
                                _engine.recoveryPin.isEmpty
                                    ? 'Set 4-Digit PIN'
                                    : 'PIN: ${_engine.recoveryPin}',
                                style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: GestureDetector(
                        onTap: () {
                          Clipboard.setData(ClipboardData(text: _engine.myInviteCode));
                          _showSnack('Invite Code copied: ${_engine.myInviteCode} (+50 Coins per friend!)');
                        },
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                          decoration: BoxDecoration(
                            color: const Color(0xFF1C1C26),
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: Colors.white12),
                          ),
                          child: Row(
                            children: [
                              const Icon(Icons.card_giftcard_rounded, size: 15, color: Color(0xFF00E676)),
                              const SizedBox(width: 6),
                              Expanded(
                                child: Text(
                                  'Invite: ${_engine.myInviteCode}',
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                if (!_engine.referralRewardGranted && _engine.referredByCode.isEmpty) ...[
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: SizedBox(
                          height: 36,
                          child: TextField(
                            controller: _inviteController,
                            textCapitalization: TextCapitalization.characters,
                            style: const TextStyle(fontSize: 12, color: Colors.white),
                            decoration: InputDecoration(
                              hintText: 'Friend Invite Code (SS-XXXXXX)',
                              hintStyle: const TextStyle(color: Colors.white38, fontSize: 11),
                              filled: true,
                              fillColor: const Color(0xFF1B1B24),
                              contentPadding: const EdgeInsets.symmetric(horizontal: 10),
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(10),
                                borderSide: BorderSide.none,
                              ),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      GestureDetector(
                        onTap: () async {
                          final msg = await _engine.applyInviteCode(_inviteController.text);
                          _inviteController.clear();
                          _showSnack(msg, isWarning: !msg.contains('Bonus') && !msg.contains('linked'));
                        },
                        child: Container(
                          height: 36,
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: const Color(0xFF00C853),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: const Text(
                            '+50 Claim',
                            style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: Colors.white),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
                const Divider(height: 18, color: Colors.white12),
                const Text(
                  'Live Activity History',
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: Colors.white70),
                ),
                const SizedBox(height: 6),
                if (_engine.activityLogs.isEmpty)
                  const Text(
                    'No transfers yet — watch a video or go LIVE to see real-time logs.',
                    style: TextStyle(fontSize: 11, color: Colors.white38),
                  )
                else
                  ..._engine.activityLogs.take(6).map((log) {
                    final isGain = log.startsWith('+');
                    return Padding(
                      padding: const EdgeInsets.symmetric(vertical: 2.5),
                      child: Row(
                        children: [
                          Icon(
                            isGain ? Icons.arrow_downward_rounded : Icons.arrow_upward_rounded,
                            size: 13,
                            color: isGain ? const Color(0xFF00E676) : const Color(0xFFFFB300),
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              log,
                              style: const TextStyle(fontSize: 11, color: Colors.white70),
                            ),
                          ),
                        ],
                      ),
                    );
                  }),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildFloatingEarningPill(bool isNegative) {
    final modeTag = _engine.isShortVideo ? 'Short' : 'Long';
    final subStatusText = !_engine.autoCircle
        ? 'Circle OFF • Free Browse'
        : (_engine.isWatchingEligibleContent
            ? '$modeTag ${_engine.watchSeconds}/${_engine.targetSeconds}s • ${_engine.multiplier}x'
            : 'Open a creator video');

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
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
                        fontSize: 13,
                        fontWeight: FontWeight.w800,
                        color: isNegative ? const Color(0xFFFF5252) : Colors.white,
                      ),
                    ),
                    const SizedBox(width: 3),
                    const Icon(Icons.add_circle, size: 13, color: Color(0xFF00E676)),
                  ],
                ),
                Text(
                  subStatusText,
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w600,
                    color: _engine.autoCircle && _engine.isWatchingEligibleContent
                        ? _active.accent
                        : Colors.white54,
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
              final wasLiked = _engine.likedCurrent;
              final msg = await _engine.toggleLike();
              if (msg != null) {
                _showSnack(msg, isWarning: msg.contains('-200'));
              } else if (!wasLiked) {
                await _triggerWebAutoEngage(isSubscribe: false);
              }
            },
          ),
          const SizedBox(width: 5),
          _actionChip(
            label: 'Sub',
            icon: _engine.subscribedCurrent ? Icons.check_circle : Icons.person_add_alt_1,
            unlocked: _engine.canSubscribeOrFollow,
            active: _engine.subscribedCurrent,
            onTap: () async {
              final wasSubbed = _engine.subscribedCurrent;
              final msg = await _engine.toggleSubscribe();
              if (msg != null) {
                _showSnack(msg, isWarning: msg.contains('-200'));
              } else if (!wasSubbed) {
                await _triggerWebAutoEngage(isSubscribe: true);
              }
            },
          ),
          const SizedBox(width: 5),
          GestureDetector(
            onTap: _engine.sessionReward > 0
                ? () async {
                    final res = await _engine.claimCurrentSession(_active.name);
                    if (_engine.autoCircle &&
                        res.creator != null &&
                        !_isSignInFlow(_lastPolledUrl)) {
                      _setCreatorTarget(res.creator!.targetUrl, res.creator!.handle);
                      _webController.loadRequest(Uri.parse(res.creator!.targetUrl));
                    }
                    _showSnack(
                      res.transferred && res.fromHandle.isNotEmpty
                          ? '+${res.gained} Coins transferred from ${res.fromHandle}!'
                          : '+${res.gained} Coins added to your wallet!',
                    );
                  }
                : null,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color: _engine.sessionReward > 0 ? _active.accent : Colors.white12,
                borderRadius: BorderRadius.circular(18),
              ),
              child: Text(
                '+${_engine.sessionReward}',
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w800,
                  color: _engine.sessionReward > 0 ? Colors.white : Colors.white38,
                ),
              ),
            ),
          ),
          const SizedBox(width: 5),
          GestureDetector(
            onTap: _handleSkipNext,
            child: Container(
              padding: const EdgeInsets.all(6),
              decoration: BoxDecoration(
                color: Colors.white10,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: Colors.white12),
              ),
              child: const Icon(Icons.skip_next_rounded, size: 16, color: Colors.white),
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
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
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
              size: 12.5,
              color: active ? _active.accent : (unlocked ? Colors.white : Colors.white38),
            ),
            const SizedBox(width: 3),
            Text(
              label,
              style: TextStyle(
                fontSize: 11,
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
