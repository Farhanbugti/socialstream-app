import 'dart:async';
import 'dart:math';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';

class CampaignItem {
  final String id;
  final String ownerUid;
  final String platform;
  final String handle;
  final String targetUrl;
  final int remainingViews;

  const CampaignItem({
    required this.id,
    required this.ownerUid,
    required this.platform,
    required this.handle,
    required this.targetUrl,
    required this.remainingViews,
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

  static const int boostCost = 250;
  static const int viewsPerBoost = 5;

  int coins = 0;
  int watchSeconds = 0;
  int trustScore = 100;
  bool isShortVideo = false;
  bool likedCurrent = false;
  bool subscribedCurrent = false;
  bool isCloudSynced = false;
  bool isLoadingPool = false;
  bool isTimerPaused = true;
  String syncStatus = 'Connecting...';
  String lastError = '';
  String deviceUid = 'local';

  CampaignItem? activeCampaign;
  int activeCampaignCount = 0;
  final Set<String> _viewedCampaignIds = {};

  final Map<String, String> syncedHandles = {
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
  bool get canLikeOrComment => watchSeconds >= likeUnlockSeconds;
  bool get canSubscribeOrFollow => watchSeconds >= subUnlockSeconds;

  void setTimerPaused(bool paused) {
    isTimerPaused = paused;
  }

  void updateVideoFormat(String platform, String url) {
    final lower = url.toLowerCase();
    final detectedShort = platform == 'TikTok' ||
        lower.contains('/shorts') ||
        lower.contains('/reel');
    if (isShortVideo != detectedShort) {
      isShortVideo = detectedShort;
      if (watchSeconds > targetSeconds) {
        watchSeconds = targetSeconds;
      }
      notifyListeners();
    }
  }

  Future<void> init({String initialPlatform = 'YouTube'}) async {
    final prefs = await SharedPreferences.getInstance();
    coins = prefs.getInt('ss_coins') ?? 0;
    trustScore = prefs.getInt('ss_trust') ?? 100;
    deviceUid = prefs.getString('ss_device_uid') ?? 'local';

    bool cleanedAny = false;
    for (final key in syncedHandles.keys) {
      final saved = prefs.getString('ss_handle_$key') ?? '';
      if (_invalidHandles.contains(saved.toLowerCase())) {
        syncedHandles[key] = '';
        await prefs.remove('ss_handle_$key');
        cleanedAny = true;
      } else {
        syncedHandles[key] = saved;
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
        final cloudCoins = (data['coins'] as num?)?.toInt() ?? coins;
        final cloudTrust = (data['trustScore'] as num?)?.toInt() ?? trustScore;
        coins = cloudCoins;
        trustScore = cloudTrust;

        if (data['syncedHandles'] is Map) {
          final map = Map<String, dynamic>.from(data['syncedHandles']);
          for (final k in syncedHandles.keys) {
            final val = (map[k] ?? '').toString();
            if (val.isNotEmpty && !_invalidHandles.contains(val.toLowerCase())) {
              syncedHandles[k] = val;
              await prefs.setString('ss_handle_$k', val);
            }
          }
        }
        await prefs.setInt('ss_coins', coins);
        await prefs.setInt('ss_trust', trustScore);
      } else {
        await docRef.set({
          'coins': coins,
          'trustScore': trustScore,
          'syncedHandles': syncedHandles,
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

  Future<CampaignItem?> loadPoolForPlatform(String platform) async {
    isLoadingPool = true;
    notifyListeners();
    try {
      await _ensureFirebaseReady();
      final snap = await FirebaseFirestore.instance
          .collection('campaigns')
          .limit(50)
          .get()
          .timeout(const Duration(seconds: 15));

      final List<CampaignItem> matching = [];
      for (final doc in snap.docs) {
        final data = doc.data();
        final p = (data['platform'] ?? '').toString();
        final rem = (data['remainingViews'] as num?)?.toInt() ?? 0;
        final url = (data['targetUrl'] ?? '').toString();
        if (p == platform && rem > 0 && url.isNotEmpty) {
          matching.add(
            CampaignItem(
              id: doc.id,
              ownerUid: (data['ownerUid'] ?? '').toString(),
              platform: p,
              handle: (data['handle'] ?? '').toString(),
              targetUrl: url,
              remainingViews: rem,
            ),
          );
        }
      }

      activeCampaignCount = matching.length;
      if (matching.isEmpty) {
        activeCampaign = null;
        isTimerPaused = true;
      } else {
        final unseen = matching.where((c) => !_viewedCampaignIds.contains(c.id)).toList();
        final pool = unseen.isNotEmpty ? unseen : matching;
        activeCampaign = pool[Random().nextInt(pool.length)];
        isTimerPaused = false;
        updateVideoFormat(platform, activeCampaign!.targetUrl);
      }
    } catch (_) {
      activeCampaign = null;
      activeCampaignCount = 0;
      isTimerPaused = true;
    }
    isLoadingPool = false;
    notifyListeners();
    return activeCampaign;
  }

  String _buildTargetUrl(String platform, String handle, String currentUrl) {
    final cleanHandle = handle.startsWith('@') ? handle : '@$handle';
    final plainUser = cleanHandle.replaceFirst('@', '');
    final uri = Uri.tryParse(currentUrl);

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
        if (platform == 'YouTube' && host.contains('youtube.com')) return currentUrl;
        if (platform == 'TikTok' && host.contains('tiktok.com')) return currentUrl;
        if (platform == 'Instagram' && host.contains('instagram.com')) return currentUrl;
        if (platform == 'Facebook' && host.contains('facebook.com')) return currentUrl;
        if (platform == 'X' && (host.contains('x.com') || host.contains('twitter.com'))) return currentUrl;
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

  Future<String> createZeroLinkBoost(String platform, String currentUrl) async {
    final handle = syncedHandles[platform] ?? '';
    if (handle.isEmpty) {
      return 'Open your $platform profile first to auto-sync!';
    }
    if (coins < boostCost) {
      return 'Need $boostCost Coins to Boost (You have $coins)';
    }

    try {
      await _ensureFirebaseReady();
      final targetUrl = _buildTargetUrl(platform, handle, currentUrl);

      coins -= boostCost;
      await _persist();

      await FirebaseFirestore.instance.collection('campaigns').add({
        'ownerUid': deviceUid,
        'platform': platform,
        'handle': handle,
        'targetUrl': targetUrl,
        'remainingViews': viewsPerBoost,
        'totalViews': viewsPerBoost,
        'coinsSpent': boostCost,
        'createdAt': FieldValue.serverTimestamp(),
      }).timeout(const Duration(seconds: 15));

      await loadPoolForPlatform(platform);
      return 'Boost Live! $handle added to $platform Pool ($viewsPerBoost views)';
    } catch (_) {
      return 'Network slow—check connection and retry Boost';
    }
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
      await _persist();
      return '+$addedCoins Universal Coins added to your wallet!';
    } catch (e) {
      final msg = e.toString().replaceAll('Exception:', '').trim();
      return msg.isEmpty ? 'Could not redeem code' : msg;
    }
  }

  void startTimer() {
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!isTimerPaused && watchSeconds < targetSeconds) {
        watchSeconds++;
        notifyListeners();
      }
    });
  }

  void resetSessionForNewVideo() {
    watchSeconds = 0;
    likedCurrent = false;
    subscribedCurrent = false;
    notifyListeners();
  }

  Future<CampaignItem?> claimCurrentSession(String currentPlatform) async {
    final earned = sessionReward;
    if (earned <= 0) return activeCampaign;

    final completedCampaign = activeCampaign;
    coins += earned;
    resetSessionForNewVideo();
    await _persist();

    if (completedCampaign != null) {
      _viewedCampaignIds.add(completedCampaign.id);
      try {
        await _ensureFirebaseReady();
        final nextRem = (completedCampaign.remainingViews - 1).clamp(0, 999999);
        await FirebaseFirestore.instance
            .collection('campaigns')
            .doc(completedCampaign.id)
            .update({'remainingViews': nextRem});
      } catch (_) {}
    }

    return await loadPoolForPlatform(currentPlatform);
  }

  Future<String?> toggleLike() async {
    if (!canLikeOrComment) return 'Watch ${likeUnlockSeconds}s to unlock Like';
    if (!likedCurrent) {
      likedCurrent = true;
      notifyListeners();
      return null;
    } else {
      likedCurrent = false;
      coins -= 200;
      trustScore = (trustScore - 15).clamp(0, 100);
      await _persist();
      return 'Anti-Cheat: -200 coins for unliking!';
    }
  }

  Future<String?> toggleSubscribe() async {
    if (!canSubscribeOrFollow) return 'Watch ${subUnlockSeconds}s to unlock Sub';
    if (!subscribedCurrent) {
      subscribedCurrent = true;
      notifyListeners();
      return null;
    } else {
      subscribedCurrent = false;
      coins -= 200;
      trustScore = (trustScore - 20).clamp(0, 100);
      await _persist();
      return 'Anti-Cheat: -200 coins for unfollowing!';
    }
  }

  Future<void> updateSyncedHandle(String platform, String handle) async {
    final clean = handle.trim();
    if (clean.isEmpty ||
        _invalidHandles.contains(clean.toLowerCase()) ||
        syncedHandles[platform] == clean) {
      return;
    }
    syncedHandles[platform] = clean;
    notifyListeners();
    await _persist();
  }

  Future<void> _persist() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt('ss_coins', coins);
    await prefs.setInt('ss_trust', trustScore);
    for (final e in syncedHandles.entries) {
      await prefs.setString('ss_handle_${e.key}', e.value);
    }
    notifyListeners();

    if (deviceUid != 'local') {
      try {
        await _ensureFirebaseReady();
        await FirebaseFirestore.instance.collection('users').doc(deviceUid).set({
          'coins': coins,
          'trustScore': trustScore,
          'syncedHandles': syncedHandles,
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
