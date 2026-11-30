import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';

class CoinEngine extends ChangeNotifier {
  static const FirebaseOptions firebaseOptions = FirebaseOptions(
    apiKey: 'AIzaSyBn1-VRjo43nqL3918pbNiTvW1XIf9KNY8',
    appId: '1:1087913514045:android:7bfa79fefb313ada5f8654',
    messagingSenderId: '1087913514045',
    projectId: 'socialstream-live',
    storageBucket: 'socialstream-live.firebasestorage.app',
  );

  int coins = 0;
  int watchSeconds = 0;
  int trustScore = 100;
  bool likedCurrent = false;
  bool subscribedCurrent = false;
  bool isCloudSynced = false;
  String syncStatus = 'Connecting...';
  String deviceUid = 'local';

  final Map<String, String> syncedHandles = {
    'YouTube': '',
    'TikTok': '',
    'Instagram': '',
    'Facebook': '',
    'X': '',
  };

  Timer? _timer;

  int get baseCoins {
    if (watchSeconds >= 60) return 80;
    if (watchSeconds >= 50) return 65;
    if (watchSeconds >= 25) return 30;
    if (watchSeconds >= 10) return 12;
    if (watchSeconds >= 5) return 5;
    return 0;
  }

  double get multiplier {
    double m = 1.0;
    if (watchSeconds >= 60) {
      m = 2.25;
    } else if (watchSeconds >= 50) {
      m = 1.8;
    } else if (watchSeconds >= 25) {
      m = 1.4;
    } else if (watchSeconds >= 10) {
      m = 1.15;
    }
    if (likedCurrent) m += 0.35;
    if (subscribedCurrent) m += 0.40;
    return m > 3.0 ? 3.0 : double.parse(m.toStringAsFixed(2));
  }

  int get sessionReward => (baseCoins * multiplier).round();
  bool get canLikeOrComment => watchSeconds >= 25;
  bool get canSubscribeOrFollow => watchSeconds >= 50;

  Future<void> init() async {
    final prefs = await SharedPreferences.getInstance();
    coins = prefs.getInt('ss_coins') ?? 0;
    trustScore = prefs.getInt('ss_trust') ?? 100;
    for (final key in syncedHandles.keys) {
      final saved = prefs.getString('ss_handle_$key') ?? '';
      if (saved.toLowerCase() == '@web') {
        syncedHandles[key] = '';
        await prefs.remove('ss_handle_$key');
      } else {
        syncedHandles[key] = saved;
      }
    }
    notifyListeners();

    await retryCloudSync();
    startTimer();
  }

  Future<void> _ensureFirebaseReady() async {
    if (Firebase.apps.isEmpty) {
      await Firebase.initializeApp(options: firebaseOptions);
    }
  }

  Future<void> retryCloudSync() async {
    syncStatus = 'Connecting...';
    notifyListeners();
    try {
      await _ensureFirebaseReady();
      final prefs = await SharedPreferences.getInstance();

      User? user = FirebaseAuth.instance.currentUser;
      if (user == null) {
        final cred = await FirebaseAuth.instance
            .signInAnonymously()
            .timeout(const Duration(seconds: 20));
        user = cred.user;
      }

      if (user != null) {
        deviceUid = user.uid;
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
              if (val.isNotEmpty && val.toLowerCase() != '@web') {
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
        notifyListeners();
      }
    } catch (e) {
      isCloudSynced = false;
      final err = e.toString().toLowerCase();
      if (err.contains('permission-denied')) {
        syncStatus = 'Rules Locked';
      } else if (err.contains('operation-not-allowed')) {
        syncStatus = 'Enable Anon Auth';
      } else if (err.contains('timeout') || err.contains('network') || err.contains('unavailable')) {
        syncStatus = 'Slow Net (Tap)';
      } else {
        syncStatus = 'Retry Sync';
      }
      notifyListeners();
    }
  }

  void startTimer() {
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (watchSeconds < 60) {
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

  Future<void> claimCurrentSession() async {
    final earned = sessionReward;
    if (earned <= 0) return;
    coins += earned;
    resetSessionForNewVideo();
    await _persist();
  }

  Future<String?> toggleLike() async {
    if (!canLikeOrComment) return 'Watch 25s to unlock Like & Comment';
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
    if (!canSubscribeOrFollow) return 'Watch 50s to unlock Sub & Follow';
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
    if (clean.isEmpty || clean.toLowerCase() == '@web' || syncedHandles[platform] == clean) {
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
