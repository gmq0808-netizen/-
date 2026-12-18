part of '../controller.dart';

extension AppControllerProxies on AppController {
  List<Group> getCurrentGroups() {
    return _ref.read(currentGroupsStateProvider.select((state) => state.value));
  }

  String getRealTestUrl(String? url) {
    return _ref.read(getRealTestUrlProvider(url));
  }

  int getProxiesColumns() {
    return _ref.read(getProxiesColumnsProvider);
  }

  dynamic addSortNum() {
    _ref.read(delayDataSourceProvider.notifier).flush();
    return _ref.read(sortNumProvider.notifier).add();
  }

  String? getCurrentGroupName() {
    final currentGroupName = _ref.read(
      currentProfileProvider.select((state) => state?.currentGroupName),
    );
    return currentGroupName;
  }

  ProxyCardState getProxyCardState(String proxyName) {
    return resolveProxyCardState(
      _ref.read(groupsProvider),
      _ref.read(selectedMapProvider),
      ProxyCardState(proxyName: proxyName),
    );
  }

  String? getSelectedProxyName(String groupName) {
    return _ref.read(getSelectedProxyNameProvider(groupName));
  }

  void updateCurrentGroupName(String groupName) {
    final profile = _ref.read(currentProfileProvider);
    if (profile == null || profile.currentGroupName == groupName) {
      return;
    }
    setProfile(profile.copyWith(currentGroupName: groupName));
  }

  Future<void> updateGroups() {
    return _coreLifecycleLock.synchronized(_updateGroups);
  }

  Future<List<Group>> _retryGetProxiesGroups() async {
    for (var attempt = 0; attempt < _kGroupRetryDelays.length; attempt++) {
      if (attempt > 0) {
        await Future.delayed(_kGroupRetryDelays[attempt]);
      }
      final groups = await clashCore.getProxiesGroups();
      if (groups.isNotEmpty) return groups;
    }
    return [];
  }

  void _handleUpdateGroupsError(int generation, dynamic e) {
    if (generation != _coreGeneration) {
      return;
    }
    final currentGroups = _ref.read(groupsProvider);
    final isInitialLoad = currentGroups.isEmpty;
    final maxRetryRounds = isInitialLoad ? 6 : 4;
    final retryDelay = isInitialLoad
        ? const Duration(seconds: 2)
        : const Duration(seconds: 3);
    if (currentGroups.isNotEmpty) {
      commonPrint.warn('Update groups failed: $e');
      return;
    }

    if (_updateGroupsRetryCount >= maxRetryRounds) {
      _updateGroupsRetryCount = 0;
      return;
    }
    _updateGroupsRetryCount++;
    _updateGroupsRetryTimer?.cancel();
    _updateGroupsRetryTimer = Timer(retryDelay, () {
      if (generation != _coreGeneration) return;
      Zone.root.run(() {
        unawaited(updateGroups());
      });
    });
  }

  Future<void> _updateGroups() async {
    if (_isUpdatingGroups) {
      commonPrint.debug('Update groups busy, skipped');
      return;
    }
    _isUpdatingGroups = true;
    final generation = _coreGeneration;

    try {
      final currentGroups = _ref.read(groupsProvider);

      final newGroups = await _retryGetProxiesGroups();

      if (newGroups.isEmpty) {
        _handleUpdateGroupsError(
          generation,
          'getProxiesGroups returned empty after inner retries',
        );
        return;
      }

      try {
        final activeMode = await clashCore.getMode();
        final currentMode = _ref.read(patchClashConfigProvider).mode;
        if (activeMode != currentMode) {
          if (DateTime.now().difference(_lastModeChangeTime) >
              const Duration(seconds: 2)) {
            _ref
                .read(patchClashConfigProvider.notifier)
                .updateState((state) => state.copyWith(mode: activeMode));
            if (activeMode == Mode.global) {
              updateCurrentGroupName(GroupName.GLOBAL.name);
            }
            addCheckIpNumDebounce();
          }
        }
      } catch (e) {
        commonPrint.warn('Sync mode failed: $e');
      }

      final currentProfile = _ref.read(currentProfileProvider);
      if (currentProfile != null) {
        final selectedMap = Map<String, String>.from(
          currentProfile.selectedMap,
        );
        bool hasChanged = false;

        for (final newGroup in newGroups) {
          final oldGroup = currentGroups.firstWhereOrNull(
            (g) => g.name == newGroup.name,
          );
          if (oldGroup != null &&
              newGroup.type == GroupType.Selector &&
              newGroup.now != oldGroup.now) {
            if (selectedMap[newGroup.name] != newGroup.realNow) {
              selectedMap[newGroup.name] = newGroup.realNow;
              hasChanged = true;
            }
          }
        }

        if (hasChanged) {
          _ref
              .read(profilesProvider.notifier)
              .setProfile(currentProfile.copyWith(selectedMap: selectedMap));
        }
      }

      if (currentGroups.isNotEmpty) {
        bool activeProxyChanged = false;
        for (final newGroup in newGroups) {
          final oldGroup = currentGroups.firstWhereOrNull(
            (g) => g.name == newGroup.name,
          );
          if (oldGroup != null && oldGroup.now != newGroup.now) {
            activeProxyChanged = true;
            break;
          }
        }
        if (activeProxyChanged) {
          addCheckIpNumDebounce();
        }
      }

      _applyManagedProxiesStyle();
      applyListIconStyle(newGroups);

      if (!listEquals(currentGroups, newGroups)) {
        _ref.read(groupsProvider.notifier).value = newGroups;
      }
      _updateGroupsRetryCount = 0;
      _updateGroupsRetryTimer?.cancel();
      _updateGroupsRetryTimer = null;
      return;
    } catch (e) {
      _handleUpdateGroupsError(generation, e);
    } finally {
      _isUpdatingGroups = false;
    }
  }

  void _applyManagedProxiesStyle() {
    final profile = _ref.read(currentProfileProvider);
    if (profile == null || !profile.isManaged || profile.managedStyleApplied) {
      return;
    }
    _ref
        .read(profilesProvider.notifier)
        .updateProfile(
          profile.id,
          (state) => state.copyWith(managedStyleApplied: true),
        );
    _ref.read(proxiesStyleSettingProvider.notifier).updateState((state) {
      return state.copyWith(
        type: ProxiesType.list,
        iconStyle: ProxiesIconStyle.icon,
        hasCustomizedStyle: true,
      );
    });
  }

  void applyListIconStyle([List<Group>? groups]) {
    final style = _ref.read(proxiesStyleSettingProvider);
    if (style.hasCustomizedStyle || style.type != ProxiesType.list) return;
    final List<Group> current = groups ?? _ref.read(groupsProvider);
    if (!current.any((group) => group.icon.trim().isNotEmpty)) return;
    _ref.read(proxiesStyleSettingProvider.notifier).updateState((state) {
      return state.copyWith(
        iconStyle: ProxiesIconStyle.icon,
        hasCustomizedStyle: true,
      );
    });
  }

  Future<void> changeProxy({
    required String groupName,
    required String proxyName,
  }) async {
    await clashCore.changeProxy(
      ChangeProxyParams(groupName: groupName, proxyName: proxyName),
    );
    if (_closeConnectionsOnSwitch) {
      await clashCore.closeGroupConnections(groupName);
    }
    addCheckIp();
  }

  void setDelay(Delay delay) {
    _ref.read(delayDataSourceProvider.notifier).setDelay(delay);
  }

  int? getTrayProxyDelay({required String proxyName, String? testUrl}) {
    return _ref.read(getDelayProvider(proxyName: proxyName, testUrl: testUrl));
  }

  Future<List<Proxy>> getSortProxies({
    required List<Proxy> proxies,
    required ProxiesSortType sortType,
    required String groupName,
    String? testUrl,
  }) async {
    if (sortType == ProxiesSortType.stability) {
      try {
        final ranking = await clashCore
            .getDelayRanking(_ref.read(delayRankTargetsProvider(groupName)))
            .timeout(const Duration(seconds: 2));
        return sortProxiesByRanking(proxies, ranking);
      } catch (_) {
        return proxies;
      }
    }
    if (sortType != ProxiesSortType.delay) {
      return sortProxies(proxies, sortType);
    }
    final delayOf = createDelayLookup(
      groups: _ref.read(groupsProvider),
      selectedMap: _ref.read(selectedMapProvider),
      delayMap: _ref.read(delayDataSourceProvider),
      defaultTestUrl: _ref.read(appSettingProvider).testUrl,
      overrideTestUrl: _ref.read(appSettingProvider).overrideTestUrl,
    );
    return sortProxies(
      proxies,
      sortType,
      delayOf: (proxyName) => delayOf(proxyName, testUrl),
    );
  }

  void updateCurrentSelectedMap(String groupName, String proxyName) {
    final currentProfile = _ref.read(currentProfileProvider);
    if (currentProfile != null &&
        currentProfile.selectedMap[groupName] != proxyName) {
      final SelectedMap selectedMap = Map.from(currentProfile.selectedMap)
        ..[groupName] = proxyName;
      _ref
          .read(profilesProvider.notifier)
          .setProfile(currentProfile.copyWith(selectedMap: selectedMap));
    }
  }

  void updateCurrentUnfoldSet(Set<String> value) {
    final currentProfile = _ref.read(currentProfileProvider);
    if (currentProfile == null) {
      return;
    }
    _ref
        .read(profilesProvider.notifier)
        .setProfile(currentProfile.copyWith(unfoldSet: value));
  }

  void changeMode(Mode mode) {
    _lastModeChangeTime = DateTime.now();
    _ref
        .read(patchClashConfigProvider.notifier)
        .updateState((state) => state.copyWith(mode: mode));
    if (mode == Mode.global) {
      updateCurrentGroupName(GroupName.GLOBAL.name);
    }
    if (system.isLinux && globalState.backgroundMode.value) {
      unawaited(updateClashConfig());
    } else {
      updateClashConfigDebounce();
    }
    updateGroupsDebounce();
    addCheckIpNumDebounce();
  }

  /// Apply a scene preset: switch mode and, when a proxy group name
  /// matches the scene keywords, point the current group at it and
  /// select its auto/fastest member when available.
  /// Returns the matched group name, or null when only mode changed.
  Future<String?> applyScenePreset(ScenePreset scene) async {
    changeMode(scene.mode);
    final groups = _ref.read(groupsProvider);
    Group? matched;
    for (final keyword in scene.groupKeywords) {
      for (final group in groups) {
        if (group.name.toLowerCase().contains(keyword)) {
          matched = group;
          break;
        }
      }
      if (matched != null) break;
    }
    if (matched == null) return null;
    updateCurrentGroupName(matched.name);
    // Prefer an auto-select (url-test/fallback) member for self-healing.
    final auto = matched.all.where((proxy) {
      final t = proxy.type.toLowerCase();
      return t.contains('urltest') ||
          t.contains('url-test') ||
          t.contains('fallback') ||
          proxy.name.contains('自动');
    }).firstOrNull;
    if (auto != null && matched.type == GroupType.Selector) {
      try {
        await changeProxy(groupName: matched.name, proxyName: auto.name);
        updateCurrentSelectedMap(matched.name, auto.name);
      } catch (e) {
        commonPrint.warn('Scene preset select failed: $e');
      }
    }
    return matched.name;
  }

  void updateMode() {
    final mode = _ref.read(patchClashConfigProvider).mode;
    changeMode(Mode.values[(mode.index + 1) % Mode.values.length]);
  }

  /// Start periodic auto-fastest checks (every 10 minutes) plus an
  /// initial delayed run after launch. Safe to call repeatedly.
  void startAutoSelectFastest() {
    _autoFastestTimer?.cancel();
    _autoFastestTimer = Timer.periodic(const Duration(minutes: 10), (_) {
      unawaited(autoSelectFastestNode(reason: 'periodic'));
    });
    Timer(const Duration(seconds: 8), () {
      unawaited(autoSelectFastestNode(reason: 'startup'));
    });
  }

  /// Debounced trigger, e.g. after a network change.
  void scheduleAutoSelectFastest() {
    _autoFastestDebounceTimer?.cancel();
    _autoFastestDebounceTimer = Timer(const Duration(seconds: 3), () {
      unawaited(autoSelectFastestNode(reason: 'network'));
    });
  }

  /// Test delays of the current selector group's nodes and switch to
  /// the fastest available one. Skips url-test/fallback/load-balance
  /// groups (already automatic), keeps the current node when all
  /// tests fail, and only switches when the candidate is faster by
  /// at least 50ms and 20% to avoid flapping.
  Future<void> autoSelectFastestNode({String reason = 'manual'}) async {
    if (_isAutoFastestRunning) return;
    if (!_ref.read(appSettingProvider).autoSelectFastestNode) return;
    final groups = _ref.read(groupsProvider);
    if (groups.isEmpty) return;
    final mode = _ref.read(patchClashConfigProvider).mode;
    if (mode == Mode.direct) return;
    final groupName = mode == Mode.global
        ? GroupName.GLOBAL.name
        : getCurrentGroupName();
    if (groupName == null || groupName.isEmpty) return;
    final group = groups.getGroup(groupName);
    if (group == null || group.type != GroupType.Selector) return;
    final groupNames = groups.map((g) => g.name).toSet();
    final candidates = group.all.where((proxy) {
      final name = proxy.name.toUpperCase();
      return name != 'REJECT' &&
          name != 'REJECT-DROP' &&
          name != 'PASS' &&
          proxy.type.toUpperCase() != 'REMATCH' &&
          !groupNames.contains(proxy.name);
    }).toList();
    if (candidates.length < 2) return;
    _isAutoFastestRunning = true;
    try {
      final testUrl = getRealTestUrl(
        (group.testUrl ?? '').isNotEmpty
            ? group.testUrl
            : _ref.read(appSettingProvider).testUrl,
      );
      final delays = await clashCore.getDelays([
        for (final proxy in candidates) (name: proxy.name, url: testUrl),
      ], concurrency: globalState.config.proxiesStyle.concurrencyLimit);
      for (final delay in delays) {
        setDelay(delay);
      }
      addSortNum();
      final available = delays.where((d) => (d.value ?? -1) > 0).toList()
        ..sort((a, b) => (a.value ?? 0).compareTo(b.value ?? 0));
      if (available.isEmpty) {
        commonPrint.log(
          'Auto fastest ($reason): all delay tests failed, keep current',
        );
        return;
      }
      final best = available.first;
      final currentName = group.realNow;
      if (best.name == currentName) return;
      final currentDelay = delays
          .where((d) => d.name == currentName)
          .map((d) => d.value)
          .firstOrNull;
      if (currentDelay != null && currentDelay > 0) {
        final margin = currentDelay * 0.2 > 50 ? currentDelay * 0.2 : 50;
        if ((best.value ?? 0) >= currentDelay - margin) return;
      }
      await changeProxy(groupName: groupName, proxyName: best.name);
      updateCurrentSelectedMap(groupName, best.name);
      commonPrint.log(
        'Auto fastest ($reason): $currentName -> ${best.name} (${best.value}ms)',
      );
      final context = globalState.navigatorKey.currentContext;
      if (context != null && context.mounted) {
        context.showSnackBar('已自动切换到最快节点：${best.name}（${best.value}ms）');
      }
    } catch (e) {
      commonPrint.warn('Auto fastest ($reason) failed: $e');
    } finally {
      _isAutoFastestRunning = false;
    }
  }
}
