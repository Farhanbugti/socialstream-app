latform == 'Facebook' && host.contains('facebook.com')) return savedUrl;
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
  
  }

  Future<PoolCreator?> loadPoolForPlatform(String platform) async {
    isLoadingPool = true;
    notifyListeners();
    try {
      await _ensureFirebaseReady();
      final snap = await FirebaseFirestore.instance
          .collection('users')
          .limit(60)
          .get()
          .timeout(const Duration(seconds: 15));

      final List<PoolCreator> activeList = [];
      for (final doc in snap.docs) {
        if (doc.id == deviceUid) continue;
        final data = doc.data();
        final userCoins = (data['coins'] as num?)?.toInt() ?? 0;
        final circleEnabled = data['autoCircle'] != false;
        if (!circleEnabled || userCoins < minPoolCoins) continue;

        if (data['syncedHandles'] is Map) {
          final handlesMap = Map<String, dynamic>.from(data['syncedHandles']);
          final handle = (handlesMap[platform] ?? '').toString().trim();
          if (handle.isNotEmpty && !_invalidHandles.contains(handle.toLowerCase())) {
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

      liveCreatorsCount = activeList.length;
      if (activeList.isEmpty) {
        activeCreator = null;
      } else {
        final unseen = activeList.where((c) => !_viewedCreatorUids.contains(c.uid)).toList();
        final pool = unseen.isNotEmpty ? unseen : activeList;
        activeCreator = pool[Random().nextInt(pool.length)];
        updateVideoFormat(platform, activeCreator!.targetUrl);
      }
    } catch (_) {
      activeCreator = null;
      liveCreatorsCount = 0;
    }
    isLoadingPool = false;
    notifyListeners();
    return activeCreator;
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
      return '+$addedCoins Coins added! Your synced profiles are LIVE in the circle.';
    } catch (e) {
      final msg = e.toString().replaceAll('Exception:', '').trim();
      return msg.isEmpty ? 'Could not redeem code' : msg;
    }
  }

  void startTimer() {
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (watchSeconds < targetSeconds) {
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

  Future> claimCurrentSession(String currentPlatform) async {
    final earned = sessionReward;
    if (earned <= 0) {
      return {'creator': activeCreator, 'transferred': false, 'gained': 0};
    }

    final supportedCreator = activeCreator;
    coins += earned;
    resetSessionForNewVideo();
    await _persist();

    bool transferredFromCreator = false;
    if (supportedCreator != null) {
      _viewedCreatorUids.add(supportedCreator.uid);
      try {
        await _ensureFirebaseReady();
        final creatorRef = FirebaseFirestore.instance.collection('users').doc(supportedCreator.uid);
        await FirebaseFirestore.instance.runTransaction((tx) async {
          final snap = await tx.get(creatorRef);
          if (snap.exists && snap.data() != null) {
            final currentOtherCoins = (snap.data()!['coins'] as num?)?.toInt() ?? 0;
            final updatedOtherCoins = (currentOtherCoins - earned).clamp(0, 999999999);
            tx.update(creatorRef, {
              'coins': updatedOtherCoins,
              'updatedAt': FieldValue.serverTimestamp(),
            });
          }
        }).timeout(const Duration(seconds: 12));
        transferredFromCreator = true;
      } catch (_) {}
    }

    final nextCreator = await loadPoolForPlatform(currentPlatform);
    return {
      'creator': nextCreator,
      'transferred': transferredFromCreator,
      'gained': earned,
      'fromHandle': supportedCreator?.handle ?? '',
    };
  }

  Future<String?> toggleLike() async {
    if (!canLikeOrComment) return 'Watch ${likeUnlockSeconds}s to unlock Like & Comment';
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
    if (!canSubscribeOrFollow) return 'Watch ${subUnlockSeconds}s to unlock Sub & Follow';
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

  Future<String?> updateSyncedHandle(String platform, String handle, String profileUrl) async {
    final clean = handle.trim();
    if (clean.isEmpty || _invalidHandles.contains(clean.toLowerCase())) {
      return null;
    }
    final isNew = syncedHandles[platform] != clean;
    syncedHandles[platform] = clean;
    syncedUrls[platform] = profileUrl;
    notifyListeners();
    await _persist();

    if (isNew) {
      return isUserLiveInPool
          ? '$platform synced ($clean) — LIVE in Circle!'
          : '$platform synced ($clean) — Earn 30 Coins to go LIVE!';
    }
    return null;
  }

  Future<void> _persist() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt('ss_coins', coins);
    await prefs.setInt('ss_trust', trustScore);
    await prefs.setBool('ss_auto_circle', autoCircle);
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
