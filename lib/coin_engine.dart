import 'dart:async';
import 'dart:math';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';

class PoolCreator {
  final String uid;
  final String platform;
  final String handle;
  final String targetUrl;
  final int availableCoins;

  const PoolCreator({
    required this.uid,
    required this.platform,
    required this.handle,
    required this.targetUrl,
    required this.availableCoins,
  });
}

class ClaimResult {
  final PoolCreator? creator;
  final bool transferred;
  final int gained;
  final String fromHandle;
  final bool autoDeposited;

  const ClaimResult({
    this.creator,
    this.transferred = false,
    this.gained = 0,
    this.fromHandle = '',
    this.autoDeposited = false,
  });
}

class CoinEngine extends ChangeNotifier {
  static const FirebaseOptions firebaseOptions = FirebaseOptions(
    apiKey: 'AIzaSyBn1-VRjo43nqL3918pbNiTvW1XIf9KNY8',
    appId: '1:1087913514045:android:7bfa79fefb313ada5f8654',
    messagingSenderId: '1087913514045',
    projectId: 'socialstream-live',
    storageBucket: 'socialstream-live.firebasestorage.app',
  );

  static const Set<String> _invalidHandles = {
    '@web',
    '@unified',
    '@detail',
    '@discover',
    '@video',
    '@tag',
    '@music',
    '@friends',
    '@foryou',
    '@following',
    '@reels',
    '@stories',
    '@explore',
    '@watch',
    '@shorts',
    '@status',
    '@share',
  };

  static const int minPoolCoins = 30;

  int coins = 0;
  int watchSeconds = 0;
  int trustScore = 100;
  bool isShortVideo = false;
  bool likedCurrent = false;
  bool subscribedCurrent = false;
  bool isWatchingEligibleContent = false;
  bool isCloudSynced = false;
  bool isLoadingPool = false;
  bool autoCircle = true;
  String syncStatus = 'Connecting...';
  String lastError = '';
  String deviceUid = 'local';
  String activePlatform = 'YouTube';
  String recoveryPin = '';
  String referredByCode = '';
  bool referralRewardGranted = false;
  String _currentContentUrl = '';
  bool _isClaiming = false;

  PoolCreator? activeCreator;
  int liveCreatorsCount = 0;
  final Set<String> _viewedCreatorKeys = {};
  List<String> activityLogs = [];

  void Function(ClaimResult result)? onAutoClaimed;

  final Map<String, String> syncedHandles = {
    'YouTube': '',
    'TikTok': '',
    'Instagram': '',
    'Facebook': '',
    'X': '',
  };

  final Map<String, String> syncedUrls = {
    'YouTube': '',
    'TikTok': '',
    'Instagram': '',
    'Facebook': '',
    'X': '',
  };

  Timer? _timer;

  int get targetSeconds => isShortVideo ? 30 : 60;
  int get likeUnlockSeconds => isShortVideo ? 15 : 25;
  int get subUnlockSeconds => isShortVideo ? 25 : 50;

  String get myInviteCode {
    final clean = deviceUid.replaceAll(RegExp(r'[^a-zA-Z0-9]'), '').toUpperCase();
    if (clean.isEmpty || clean == 'LOCAL') return 'SS-WAIT';
    final padded = clean.padRight(6, 'X');
    return 'SS-${padded.substring(0, 6)}';
  }

  int get baseCoins {
    if (isShortVideo) {
      if (watchSeconds >= 30) return 15;
      if (watchSeconds >= 20) return 10;
      if (watchSeconds >= 10) return 5;
      if (watchSeconds >= 5) return 2;
      return 0;
    } else {
      if (watchSeconds >= 60) return 25;
      if (watchSeconds >= 45) return 18;
      if (watchSeconds >= 25) return 10;
      if (watchSeconds >= 10) return 5;
      if (watchSeconds >= 5) return 2;
      return 0;
    }
  }

  double get multiplier {
    double m = 1.0;
    if (watchSeconds >= targetSeconds) {
      m = 1.2;
    }
    if (likedCurrent) m += 0.4;
    if (subscribedCurrent) m += 0.4;
    return double.parse(m.toStringAsFixed(2));
  }

  int get sessionReward => (baseCoins * multiplier).round();
  bool get canLikeOrComment => autoCircle && watchSeconds >= likeUnlockSeconds;
  bool get canSubscribeOrFollow => autoCircle && watchSeconds >= subUnlockSeconds;
  bool get isUserLiveInPool => autoCircle && coins >= minPoolCoins;

  void _addLocalLog(String entry) {
    activityLogs.insert(0, entry);
    if (activityLogs.length > 15) {
      activityLogs = activityLogs.sublist(0, 15);
    }
  }

  String _myPrimaryTag() {
    for (final val in syncedHandles.values) {
      if (val.isNotEmpty) return val;
    }
    return myInviteCode;
  }

  String _handleKey(String platform, String handle) {
    return '${platform.toLowerCase()}:${handle.trim().toLowerCase()}';
  }

  Future<void> _markCreatorViewed(PoolCreator creator) async {
    _viewedCreatorKeys.add(creator.uid);
    _viewedCreatorKeys.add(_handleKey(creator.platform, creator.handle));
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList('ss_viewed_creators', _viewedCreatorKeys.toList());
  }

  Future<void> toggleAutoCircle() async {
    autoCircle = !autoCircle;
    if (!autoCircle) {
      activeCreator = null;
      isWatchingEligibleContent = false;
      watchSeconds = 0;
      likedCurrent = false;
      subscribedCurrent = false;
    }
    notifyListeners();
    await _persist();
  }

  bool _checkEligibleUrl(String platform, String url) {
    if (!autoCircle) return false;
    if (activeCreator != null) return true;
    final lower = url.toLowerCase();
    if (lower.contains('accounts.google.') ||
        lower.contains('signin') ||
        lower.contains('login')) {
      return false;
    }
    if (lower.contains('/watch') ||
        lower.contains('/shorts') ||
        lower.contains('/reel') ||
        lower.contains('/video') ||
        lower.contains('/status/') ||
        lower.contains('/p/') ||
        lower.contains('/tv/') ||
        lower.contains('vm.tiktok.com') ||
        lower.contains('vt.tiktok.com')) {
      return true;
    }
    final uri = Uri.tryParse(url);
    if (uri != null && uri.pathSegments.isNotEmpty) {
      final first = uri.pathSegments.first;
      if (first.startsWith('@') && first.length > 2) {
        return true;
      }
    }
    return false;
  }

  Future<void> onWebUrlUpdated(String platform, String url) async {
    activePlatform = platform;
    if (!autoCircle) {
      _currentContentUrl = url;
      isWatchingEligibleContent = false;
      notifyListeners();
      return;
    }

    final lower = url.toLowerCase();
    final detectedShort = platform == 'TikTok' ||
        lower.contains('/shorts') ||
        lower.contains('/reel');

    if (_currentContentUrl.isNotEmpty &&
        _currentContentUrl != url &&
        sessionReward > 0 &&
        !_isClaiming) {
      final res = await claimCurrentSession(platform, isAuto: true);
      if (res.gained > 0 && onAutoClaimed != null) {
        onAutoClaimed!(res);
      }
    }

    _currentContentUrl = url;
    isWatchingEligibleContent = _checkEligibleUrl(platform, url);
    if (isShortVideo != detectedShort) {
      isShortVideo = detectedShort;
      if (watchSeconds > targetSeconds) {
        watchSeconds = targetSeconds;
      }
    }
    notifyListeners();
  }

  Future<void> init({String initialPlatform = 'YouTube'}) async {
    activePlatform = initialPlatform;
    final prefs = await SharedPreferences.getInstance();
    coins = prefs.getInt('ss_coins') ?? 0;
    trustScore = prefs.getInt('ss_trust') ?? 100;
    autoCircle = prefs.getBool('ss_auto_circle') ?? true;
    deviceUid = prefs.getString('ss_device_uid') ?? 'local';
    recoveryPin = prefs.getString('ss_recovery_pin') ?? '';
    referredByCode = prefs.getString('ss_referred_by') ?? '';
    referralRewardGranted = prefs.getBool('ss_ref_granted') ?? false;
    activityLogs = prefs.getStringList('ss_activity_logs') ?? [];

    final savedViewed = prefs.getStringList('ss_viewed_creators') ?? [];
    _viewedCreatorKeys
      ..clear()
      ..addAll(savedViewed);

    bool cleanedAny = false;
    for (final key in syncedHandles.keys) {
      final saved = prefs.getString('ss_handle_$key') ?? '';
      final savedUrl = prefs.getString('ss_url_$key') ?? '';
      if (_invalidHandles.contains(saved.toLowerCase())) {
        syncedHandles[key] = '';
        syncedUrls[key] = '';
        await prefs.remove('ss_handle_$key');
        await prefs.remove('ss_url_$key');
        cleanedAny = true;
      } else {
        syncedHandles[key] = saved;
        syncedUrls[key] = savedUrl;
      }
    }
    notifyListeners();

    await retryCloudSync();
    if (cleanedAny) {
      await _persist();
    }
    await loadPoolForPlatform(initialPlatform);
    startTimer();
  }

  Future<void> _ensureFirebaseReady() async {
    if (Firebase.apps.isEmpty) {
      await Firebase.initializeApp(options: firebaseOptions);
    }
  }

  Future<String> _resolveDeviceId(SharedPreferences prefs) async {
    try {
      User? user = FirebaseAuth.instance.currentUser;
      if (user == null) {
        final cred = await FirebaseAuth.instance
            .signInAnonymously()
            .timeout(const Duration(seconds: 10));
        user = cred.user;
      }
      if (user != null && user.uid.isNotEmpty) {
        await prefs.setString('ss_device_uid', user.uid);
        return user.uid;
      }
    } catch (_) {}

    String? savedId = prefs.getString('ss_device_uid');
    if (savedId == null || savedId.isEmpty || savedId == 'local') {
      final rand = Random.secure().nextInt(899999) + 100000;
      savedId = 'dev_${DateTime.now().millisecondsSinceEpoch}_$rand';
      await prefs.setString('ss_device_uid', savedId);
    }
    return savedId;
  }

  Future<void> retryCloudSync() async {
    syncStatus = 'Connecting...';
    lastError = '';
    notifyListeners();

    try {
      await _ensureFirebaseReady();
      final prefs = await SharedPreferences.getInstance();
      deviceUid = await _resolveDeviceId(prefs);
      notifyListeners();

      final docRef = FirebaseFirestore.instance.collection('users').doc(deviceUid);
      final snap = await docRef.get().timeout(const Duration(seconds: 20));

      if (snap.exists && snap.data() != null) {
        final data = snap.data()!;
        coins = (data['coins'] as num?)?.toInt() ?? coins;
        trustScore = (data['trustScore'] as num?)?.toInt() ?? trustScore;
        if (data['autoCircle'] is bool) {
          autoCircle = data['autoCircle'] as bool;
        }
        if (data['recoveryPin'] is String && (data['recoveryPin'] as String).isNotEmpty) {
          recoveryPin = data['recoveryPin'] as String;
        }
        if (data['referredByCode'] is String && (data['referredByCode'] as String).isNotEmpty) {
          referredByCode = data['referredByCode'] as String;
        }
        if (data['referralRewardGranted'] is bool) {
          referralRewardGranted = data['referralRewardGranted'] as bool;
        }
        if (data['activityLogs'] is List) {
          activityLogs = List<String>.from(data['activityLogs']);
        }

        if (data['syncedHandles'] is Map) {
          final map = Map<String, dynamic>.from(data['syncedHandles']);
          for (final k in syncedHandles.keys) {
            final val = (map[k] ?? '').toString();
            if (!_invalidHandles.contains(val.toLowerCase())) {
              syncedHandles[k] = val;
              await prefs.setString('ss_handle_$k', val);
            }
          }
        }
        if (data['syncedUrls'] is Map) {
          final urlMap = Map<String, dynamic>.from(data['syncedUrls']);
          for (final k in syncedUrls.keys) {
            final u = (urlMap[k] ?? '').toString();
            syncedUrls[k] = u;
            await prefs.setString('ss_url_$k', u);
          }
        }
        await prefs.setInt('ss_coins', coins);
        await prefs.setInt('ss_trust', trustScore);
        await prefs.setString('ss_recovery_pin', recoveryPin);
        await prefs.setStringList('ss_activity_logs', activityLogs);
      } else {
        await docRef.set({
          'coins': coins,
          'trustScore': trustScore,
          'autoCircle': autoCircle,
          'inviteCode': myInviteCode,
          'recoveryPin': recoveryPin,
          'referredByCode': referredByCode,
          'referralRewardGranted': referralRewardGranted,
          'activityLogs': activityLogs,
          'syncedHandles': syncedHandles,
          'syncedUrls': syncedUrls,
          'createdAt': FieldValue.serverTimestamp(),
          'updatedAt': FieldValue.serverTimestamp(),
        }, SetOptions(merge: true)).timeout(const Duration(seconds: 20));
      }

      isCloudSynced = true;
      syncStatus = 'Firebase Locked';
      lastError = '';
      notifyListeners();
    } on FirebaseException catch (e) {
      isCloudSynced = false;
      lastError = e.code;
      syncStatus = e.code == 'permission-denied' ? 'Rules Locked' : 'Slow Net (Tap)';
      notifyListeners();
    } catch (e) {
      isCloudSynced = false;
      final raw = e.toString().replaceAll('Exception:', '').trim();
      lastError = raw.length > 34 ? raw.substring(0, 34) : raw;
      syncStatus = 'Retry Sync';
      notifyListeners();
    }
  }

  String _buildTargetUrl(String platform, String handle, String savedUrl) {
    final cleanHandle = handle.startsWith('@') ? handle : '@$handle';
    final plainUser = cleanHandle.replaceFirst('@', '');
    final uri = Uri.tryParse(savedUrl);

    if (uri != null && uri.pathSegments.isNotEmpty) {
      final host = uri.host.toLowerCase();
      final first = uri.pathSegments.first.toLowerCase();
      final isGeneric = {
        'web',
        'unified',
        'detail',
        'home',
        'feed',
        'explore',
        'login',
        'accounts'
      }.contains(first);
      if (!isGeneric) {
        if (platform == 'YouTube' && host.contains('youtube.com')) return savedUrl;
        if (platform == 'TikTok' && host.contains('tiktok.com')) return savedUrl;
        if (platform == 'Instagram' && host.contains('instagram.com')) return savedUrl;
        if (platform == 'Facebook' && host.contains('facebook.com')) return savedUrl;
        if (platform == 'X' && (host.contains('x.com') || host.contains('twitter.com'))) return savedUrl;
      }
    }

    switch (platform) {
      case 'YouTube':
        return 'https://m.youtube.com/$cleanHandle';
      case 'TikTok':
        return 'https://www.tiktok.com/$cleanHandle';
      case 'Instagram':
        return 'https://www.instagram.com/$plainUser/';
      case 'Facebook':
        return 'https://m.facebook.com/$plainUser';
      case 'X':
        return 'https://x.com/$plainUser';
      default:
        return 'https://m.youtube.com/$cleanHandle';
    }
  }

  Future<PoolCreator?> loadPoolForPlatform(String platform) async {
    activePlatform = platform;
    isLoadingPool = true;
    notifyListeners();
    try {
      await _ensureFirebaseReady();
      final snap = await FirebaseFirestore.instance
          .collection('users')
          .limit(120)
          .get()
          .timeout(const Duration(seconds: 15));

      final List<PoolCreator> activeList = [];
      final Set<String> seenHandlesInPool = {};
      final myOwnHandle = (syncedHandles[platform] ?? '').trim().toLowerCase();

      for (final doc in snap.docs) {
        if (doc.id == deviceUid) continue;
        final data = doc.data();
        final userCoins = (data['coins'] as num?)?.toInt() ?? 0;
        final circleEnabled = data['autoCircle'] != false;
        if (!circleEnabled || userCoins < minPoolCoins) continue;

        if (data['syncedHandles'] is Map) {
          final handlesMap = Map<String, dynamic>.from(data['syncedHandles']);
          final handle = (handlesMap[platform] ?? '').toString().trim();
          final lowerHandle = handle.toLowerCase();
          if (handle.isNotEmpty &&
              !_invalidHandles.contains(lowerHandle) &&
              lowerHandle != myOwnHandle &&
              !seenHandlesInPool.contains(lowerHandle)) {
            seenHandlesInPool.add(lowerHandle);
            String savedUrl = '';
            if (data['syncedUrls'] is Map) {
              final urlsMap = Map<String, dynamic>.from(data['syncedUrls']);
              savedUrl = (urlsMap[platform] ?? '').toString().trim();
            }
            activeList.add(
              PoolCreator(
                uid: doc.id,
                platform: platform,
                handle: handle,
                targetUrl: _buildTargetUrl(platform, handle, savedUrl),
                availableCoins: userCoins,
              ),
            );
          }
        }
      }

      activeList.sort((a, b) => a.handle.toLowerCase().compareTo(b.handle.toLowerCase()));
      liveCreatorsCount = activeList.length;

      if (!autoCircle || activeList.isEmpty) {
        activeCreator = null;
        isWatchingEligibleContent = false;
      } else {
        final previousHandle = activeCreator?.handle.toLowerCase() ?? '';
        var unseen = activeList
            .where((c) =>
                !_viewedCreatorKeys.contains(c.uid) &&
                !_viewedCreatorKeys.contains(_handleKey(platform, c.handle)))
            .toList();

        if (unseen.isEmpty) {
          for (final c in activeList) {
            _viewedCreatorKeys.remove(c.uid);
            _viewedCreatorKeys.remove(_handleKey(platform, c.handle));
          }
          unseen = List<PoolCreator>.from(activeList);
          if (unseen.length > 1 && previousHandle.isNotEmpty) {
            unseen.removeWhere((c) => c.handle.toLowerCase() == previousHandle);
          }
          final prefs = await SharedPreferences.getInstance();
          await prefs.setStringList('ss_viewed_creators', _viewedCreatorKeys.toList());
        }

        activeCreator = unseen.first;
        isWatchingEligibleContent = true;
      }
    } catch (_) {
      activeCreator = null;
      liveCreatorsCount = 0;
    }
    isLoadingPool = false;
    notifyListeners();
    return activeCreator;
  }

  Future<PoolCreator?> skipToNextCreator(String currentPlatform) async {
    if (activeCreator != null) {
      await _markCreatorViewed(activeCreator!);
    }
    resetSessionForNewVideo();
    return await loadPoolForPlatform(currentPlatform);
  }

  Future<String> setRecoveryPin(String rawPin) async {
    final pin = rawPin.trim();
    if (!RegExp(r'^\d{4}$').hasMatch(pin)) {
      return 'Enter an exact 4-digit number PIN';
    }
    recoveryPin = pin;
    await _persist();
    return '4-Digit Recovery PIN saved!';
  }

  Future<String> restoreWalletByHandleAndPin(String rawHandle, String rawPin) async {
    final cleanHandle = rawHandle.trim().toLowerCase().replaceFirst('@', '');
    final pin = rawPin.trim();
    if (cleanHandle.isEmpty || !RegExp(r'^\d{4}$').hasMatch(pin)) {
      return 'Enter your synced @handle and 4-digit PIN';
    }

    try {
      await _ensureFirebaseReady();
      final snap = await FirebaseFirestore.instance
          .collection('users')
          .limit(100)
          .get()
          .timeout(const Duration(seconds: 15));

      for (final doc in snap.docs) {
        final data = doc.data();
        final docPin = (data['recoveryPin'] ?? '').toString();
        if (docPin != pin) continue;

        if (data['syncedHandles'] is Map) {
          final handlesMap = Map<String, dynamic>.from(data['syncedHandles']);
          bool matched = false;
          for (final val in handlesMap.values) {
            final normalized = val.toString().trim().toLowerCase().replaceFirst('@', '');
            if (normalized.isNotEmpty && normalized == cleanHandle) {
              matched = true;
              break;
            }
          }
          if (matched) {
            final restoredCoins = (data['coins'] as num?)?.toInt() ?? 0;
            coins = restoredCoins;
            trustScore = (data['trustScore'] as num?)?.toInt() ?? 100;
            recoveryPin = pin;
            for (final k in syncedHandles.keys) {
              final h = (handlesMap[k] ?? '').toString();
              if (h.isNotEmpty) syncedHandles[k] = h;
            }
            if (data['syncedUrls'] is Map) {
              final urlMap = Map<String, dynamic>.from(data['syncedUrls']);
              for (final k in syncedUrls.keys) {
                final u = (urlMap[k] ?? '').toString();
                if (u.isNotEmpty) syncedUrls[k] = u;
              }
            }
            if (data['activityLogs'] is List) {
              activityLogs = List<String>.from(data['activityLogs']);
            }
            _addLocalLog('Wallet restored ($coins Coins)');
            await _persist();
            return 'Success! Restored $coins Coins to this phone.';
          }
        }
      }
      return 'No wallet matched that @handle and PIN';
    } catch (_) {
      return 'Network error while restoring wallet';
    }
  }

  Future<String> applyInviteCode(String rawCode) async {
    final code = rawCode.trim().toUpperCase();
    if (code.isEmpty || !code.startsWith('SS-')) {
      return 'Enter a valid invite code (e.g. SS-XXXXXX)';
    }
    if (code == myInviteCode) {
      return 'You cannot use your own invite code';
    }
    if (referralRewardGranted || referredByCode.isNotEmpty) {
      return 'Invite code already applied on this device';
    }

    referredByCode = code;
    await _persist();
    await _checkAndGrantReferralBonus();
    return referralRewardGranted
        ? '+50 Bonus Coins unlocked for both you and your friend!'
        : 'Invite code linked! Earn 30 Coins to unlock +50 Bonus Coins.';
  }

  Future<void> _checkAndGrantReferralBonus() async {
    if (referralRewardGranted || referredByCode.isEmpty || coins < minPoolCoins) {
      return;
    }
    try {
      await _ensureFirebaseReady();
      final snap = await FirebaseFirestore.instance
          .collection('users')
          .where('inviteCode', isEqualTo: referredByCode)
          .limit(1)
          .get()
          .timeout(const Duration(seconds: 12));

      if (snap.docs.isNotEmpty) {
        final refDoc = snap.docs.first;
        if (refDoc.id != deviceUid) {
          await FirebaseFirestore.instance.runTransaction((tx) async {
            final fresh = await tx.get(refDoc.reference);
            if (fresh.exists && fresh.data() != null) {
              final rCoins = (fresh.data()!['coins'] as num?)?.toInt() ?? 0;
              final rLogs = fresh.data()!['activityLogs'] is List
                  ? List<String>.from(fresh.data()!['activityLogs'])
                  : <String>[];
              rLogs.insert(0, '+50 Coins • Friend (${_myPrimaryTag()}) reached 30 Coins!');
              if (rLogs.length > 15) rLogs.removeRange(15, rLogs.length);
              tx.update(refDoc.reference, {
                'coins': rCoins + 50,
                'activityLogs': rLogs,
                'updatedAt': FieldValue.serverTimestamp(),
              });
            }
          });
        }
      }

      coins += 50;
      referralRewardGranted = true;
      _addLocalLog('+50 Coins • Invite referral bonus');
      await _persist();
    } catch (_) {}
  }

  Future<String> redeemVoucherCode(String rawCode) async {
    final code = rawCode.trim().toUpperCase();
    if (code.isEmpty) return 'Enter a valid voucher code';
    if (deviceUid == 'local') return 'Wait for Firebase Locked status first';

    try {
      await _ensureFirebaseReady();
      final voucherRef = FirebaseFirestore.instance.collection('vouchers').doc(code);
      int addedCoins = 0;

      await FirebaseFirestore.instance.runTransaction((tx) async {
        final snap = await tx.get(voucherRef);
        if (!snap.exists || snap.data() == null) {
          throw Exception('Invalid voucher code');
        }
        final data = snap.data()!;
        if (data['used'] == true) {
          throw Exception('Voucher code already redeemed');
        }
        addedCoins = (data['coins'] as num?)?.toInt() ?? 0;
        if (addedCoins <= 0) {
          throw Exception('Invalid coin amount in voucher');
        }
        tx.update(voucherRef, {
          'used': true,
          'usedBy': deviceUid,
          'usedAt': FieldValue.serverTimestamp(),
        });
      }).timeout(const Duration(seconds: 15));

      coins += addedCoins;
      _addLocalLog('+$addedCoins Coins • Voucher ($code)');
      await _persist();
      await _checkAndGrantReferralBonus();
      return '+$addedCoins Coins added! Your synced profiles are LIVE in the circle.';
    } catch (e) {
      final msg = e.toString().replaceAll('Exception:', '').trim();
      return msg.isEmpty ? 'Could not redeem code' : msg;
    }
  }

  void startTimer() {
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!autoCircle || _isClaiming || !isWatchingEligibleContent) return;
      if (watchSeconds < targetSeconds) {
        watchSeconds++;
        notifyListeners();
        if (watchSeconds >= targetSeconds) {
          _handleAutoTargetReached();
        }
      }
    });
  }

  Future<void> _handleAutoTargetReached() async {
    if (_isClaiming) return;
    final res = await claimCurrentSession(activePlatform, isAuto: true);
    if (res.gained > 0 && onAutoClaimed != null) {
      onAutoClaimed!(res);
    }
  }

  void resetSessionForNewVideo() {
    watchSeconds = 0;
    likedCurrent = false;
    subscribedCurrent = false;
    notifyListeners();
  }

  Future<ClaimResult> claimCurrentSession(String currentPlatform, {bool isAuto = false}) async {
    if (_isClaiming) {
      return ClaimResult(creator: activeCreator);
    }
    final earned = sessionReward;
    if (earned <= 0) {
      return ClaimResult(creator: activeCreator);
    }

    _isClaiming = true;
    final supportedCreator = activeCreator;
    final wasLiked = likedCurrent;
    final wasSubbed = subscribedCurrent;
    final targetLabel = supportedCreator != null
        ? supportedCreator.handle
        : '$currentPlatform video';

    coins += earned;
    _addLocalLog('+$earned Coins • Watched $targetLabel');
    resetSessionForNewVideo();
    await _persist();
    await _checkAndGrantReferralBonus();

    bool transferredFromCreator = false;
    if (supportedCreator != null) {
      await _markCreatorViewed(supportedCreator);
      final viewerTag = _myPrimaryTag();
      final actionDesc = wasSubbed
          ? 'watched & subbed'
          : (wasLiked ? 'watched & liked' : 'watched');
      try {
        await _ensureFirebaseReady();
        final creatorRef = FirebaseFirestore.instance.collection('users').doc(supportedCreator.uid);
        await FirebaseFirestore.instance.runTransaction((tx) async {
          final snap = await tx.get(creatorRef);
          if (snap.exists && snap.data() != null) {
            final currentOtherCoins = (snap.data()!['coins'] as num?)?.toInt() ?? 0;
            final updatedOtherCoins = (currentOtherCoins - earned).clamp(0, 999999999);
            final cLogs = snap.data()!['activityLogs'] is List
                ? List<String>.from(snap.data()!['activityLogs'])
                : <String>[];
            cLogs.insert(0, '-$earned Coins • $viewerTag $actionDesc ($currentPlatform)');
            if (cLogs.length > 15) cLogs.removeRange(15, cLogs.length);

            tx.update(creatorRef, {
              'coins': updatedOtherCoins,
              'activityLogs': cLogs,
              'updatedAt': FieldValue.serverTimestamp(),
            });
          }
        }).timeout(const Duration(seconds: 12));
        transferredFromCreator = true;
      } catch (_) {}
    }

    final nextCreator = await loadPoolForPlatform(currentPlatform);
    _isClaiming = false;
    return ClaimResult(
      creator: nextCreator,
      transferred: transferredFromCreator,
      gained: earned,
      fromHandle: supportedCreator?.handle ?? '',
      autoDeposited: isAuto,
    );
  }

  Future<String?> toggleLike() async {
    if (!autoCircle) return 'Turn Circle ON to earn & unlock Like';
    if (!canLikeOrComment) return 'Watch ${likeUnlockSeconds}s to unlock Like & Comment';
    if (!likedCurrent) {
      likedCurrent = true;
      notifyListeners();
      return null;
    } else {
      likedCurrent = false;
      coins -= 200;
      trustScore = (trustScore - 15).clamp(0, 100);
      _addLocalLog('-200 Coins • Anti-cheat unlike penalty');
      await _persist();
      return 'Anti-Cheat: -200 coins for unliking!';
    }
  }

  Future<String?> toggleSubscribe() async {
    if (!autoCircle) return 'Turn Circle ON to earn & unlock Sub';
    if (!canSubscribeOrFollow) return 'Watch ${subUnlockSeconds}s to unlock Sub & Follow';
    if (!subscribedCurrent) {
      subscribedCurrent = true;
      notifyListeners();
      return null;
    } else {
      subscribedCurrent = false;
      coins -= 200;
      trustScore = (trustScore - 20).clamp(0, 100);
      _addLocalLog('-200 Coins • Anti-cheat unfollow penalty');
      await _persist();
      return 'Anti-Cheat: -200 coins for unfollowing!';
    }
  }

  Future<void> clearSyncedHandle(String platform) async {
    syncedHandles[platform] = '';
    syncedUrls[platform] = '';
    notifyListeners();
    await _persist();
  }

  Future<String?> updateSyncedHandle(String platform, String rawHandle, String profileUrl) async {
    var clean = rawHandle.trim().replaceAll(' ', '');
    if (clean.isEmpty) return null;
    if (!clean.startsWith('@')) {
      clean = '@$clean';
    }
    if (_invalidHandles.contains(clean.toLowerCase())) {
      return null;
    }
    final isNew = syncedHandles[platform] != clean;
    syncedHandles[platform] = clean;
    syncedUrls[platform] = profileUrl.isNotEmpty
        ? profileUrl
        : _buildTargetUrl(platform, clean, '');
    notifyListeners();
    await _persist();

    if (isNew) {
      if (isUserLiveInPool) {
        return '$platform synced ($clean) — LIVE in Circle!';
      }
      if (coins >= minPoolCoins && !autoCircle) {
        return '$platform synced ($clean) — Turn Circle ON to go LIVE!';
      }
      return '$platform synced ($clean) — Earn 30 Coins to go LIVE!';
    }
    return null;
  }

  Future<void> _persist() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt('ss_coins', coins);
    await prefs.setInt('ss_trust', trustScore);
    await prefs.setBool('ss_auto_circle', autoCircle);
    await prefs.setString('ss_recovery_pin', recoveryPin);
    await prefs.setString('ss_referred_by', referredByCode);
    await prefs.setBool('ss_ref_granted', referralRewardGranted);
    await prefs.setStringList('ss_activity_logs', activityLogs);
    for (final e in syncedHandles.entries) {
      await prefs.setString('ss_handle_${e.key}', e.value);
    }
    for (final e in syncedUrls.entries) {
      await prefs.setString('ss_url_${e.key}', e.value);
    }
    notifyListeners();

    if (deviceUid != 'local') {
      try {
        await _ensureFirebaseReady();
        await FirebaseFirestore.instance.collection('users').doc(deviceUid).set({
          'coins': coins,
          'trustScore': trustScore,
          'autoCircle': autoCircle,
          'inviteCode': myInviteCode,
          'recoveryPin': recoveryPin,
          'referredByCode': referredByCode,
          'referralRewardGranted': referralRewardGranted,
          'activityLogs': activityLogs,
          'syncedHandles': syncedHandles,
          'syncedUrls': syncedUrls,
          'updatedAt': FieldValue.serverTimestamp(),
        }, SetOptions(merge: true));
        isCloudSynced = true;
        syncStatus = 'Firebase Locked';
        lastError = '';
      } catch (_) {
        isCloudSynced = false;
        syncStatus = 'Retry Sync';
      }
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }
}
