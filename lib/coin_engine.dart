import 'package:shared_preferences/shared_preferences.dart';

class CoinEngine {
  int totalCoins = 1250;
  int trustScore = 100;

  int watchSeconds = 0;
  bool liked = false;
  bool commented = false;
  bool subscribed = false;

  Map<String, bool> syncedPlatforms = {
    'youtube': true,
    'tiktok': true,
    'instagram': false,
    'facebook': false,
    'x': false,
  };

  Future<void> loadSavedData() async {
    final prefs = await SharedPreferences.getInstance();
    totalCoins = prefs.getInt('ss_coins') ?? 1250;
    trustScore = prefs.getInt('ss_trust') ?? 100;
    for (final key in syncedPlatforms.keys) {
      syncedPlatforms[key] = prefs.getBool('ss_sync_$key') ?? syncedPlatforms[key]!;
    }
  }

  Future<void> _saveData() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt('ss_coins', totalCoins);
    await prefs.setInt('ss_trust', trustScore);
    for (final entry in syncedPlatforms.entries) {
      await prefs.setBool('ss_sync_${entry.key}', entry.value);
    }
  }

  void toggleSync(String platformId) {
    syncedPlatforms[platformId] = !(syncedPlatforms[platformId] ?? false);
    _saveData();
  }

  // Progressive Base Coins: 5s=5, 10s=12, 25s=30, 50s=65, 60s=80
  int get baseCoins {
    if (watchSeconds >= 60) return 80;
    if (watchSeconds >= 50) return 65;
    if (watchSeconds >= 25) return 30;
    if (watchSeconds >= 10) return 12;
    if (watchSeconds >= 5) return 5;
    return 0;
  }

  // Multiplier: Base 1.0x + Like (0.5x) + Comment (0.5x) + Sub/Follow (1.0x) = Max 3.0x
  double get multiplier {
    double m = 1.0;
    if (liked) m += 0.5;
    if (commented) m += 0.5;
    if (subscribed) m += 1.0;
    return m;
  }

  // Capped at 180 coins at 60s with 3.0x full combo
  int get sessionReward {
    if (baseCoins == 0) return 0;
    if (watchSeconds >= 60 && multiplier >= 3.0) return 180;
    final calc = (baseCoins * multiplier).round();
    return calc > 180 ? 180 : calc;
  }

  bool get canLikeOrComment => watchSeconds >= 25;
  bool get canSubscribe => watchSeconds >= 50;

  int get likeUnlockRemaining => (25 - watchSeconds).clamp(0, 25);
  int get subUnlockRemaining => (50 - watchSeconds).clamp(0, 50);

  void tickSecond() {
    if (watchSeconds < 60) {
      watchSeconds++;
    }
  }

  // Returns penalty message if anti-cheat triggered, otherwise null
  String? toggleLike() {
    if (!canLikeOrComment) return null;
    if (liked) {
      liked = false;
      return _applyAntiCheatPenalty('Unlike detected! -200 Coins & -15% Trust');
    } else {
      liked = true;
      return null;
    }
  }

  String? toggleComment() {
    if (!canLikeOrComment) return null;
    commented = !commented;
    return null;
  }

  String? toggleSubscribe() {
    if (!canSubscribe) return null;
    if (subscribed) {
      subscribed = false;
      return _applyAntiCheatPenalty('Unfollow/Unsub detected! -200 Coins & -15% Trust');
    } else {
      subscribed = true;
      return null;
    }
  }

  String _applyAntiCheatPenalty(String reason) {
    totalCoins -= 200; // Negative balance supported
    trustScore = (trustScore - 15).clamp(0, 100);
    _saveData();
    return reason;
  }

  int claimSession() {
    final earned = sessionReward;
    if (earned <= 0) return 0;
    totalCoins += earned;
    resetSession();
    _saveData();
    return earned;
  }

  void resetSession() {
    watchSeconds = 0;
    liked = false;
    commented = false;
    subscribed = false;
  }
}
