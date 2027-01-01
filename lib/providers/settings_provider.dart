import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../config/flavor.dart';
import '../config/platform.dart';
import '../models/reader_settings.dart';
import '../services/api_client.dart';
import '../services/page_cleanup.dart' show pageCleanupDefault;
import 'connectivity_provider.dart';
import 'providers.dart';

class SettingsNotifier extends AsyncNotifier<ReaderSettings> {
  late ApiClient _client;

  // Device copy of the settings, so offline (or a failed fetch) keeps the
  // reader's own fit/direction instead of snapping to defaults mid-issue.
  static const _cacheKey = 'reader_settings_cache';
  // Set when a save didn't reach the server: the next online build pushes
  // the device copy rather than letting the server's stale one undo it.
  static const _dirtyKey = 'reader_settings_dirty';
  // Store app: volume keys are opted into on this device. The Go backend's
  // default sends volume_keys: true for every new device, and App Review
  // 2.5.9 wants hardware-button hijacking off until the user turns it on.
  static const _volumeOptInKey = 'volume_keys_opt_in';
  // The hand holding this device (one-handed layout). Kept on the device:
  // it's about how this iPad or phone is held, and the Gutter server's
  // settings row has no column for it, so a fetch would drop it.
  static const _thumbHandKey = 'reader_thumb_hand';
  // Single or double page layout: kept on the device like thumbHand.
  static const _pageLayoutKey = 'reader_page_layout';
  // How wide Continuous is on the Mac: about this window, not the comics.
  static const _scrollWidthKey = 'reader_scroll_width';
  static const _scrollGapKey = 'reader_scroll_gap';
  // Page-curl sound: kept on the device for the same reason.
  static const _pageSoundKey = 'reader_page_sound';
  // Page cleanup: kept on the device for the same reason.
  static const _cropKey = 'reader_crop_borders';
  static const _sharpenKey = 'reader_sharpen_pages';

  @override
  Future<ReaderSettings> build() async {
    var s = await _load();
    final prefs = await SharedPreferences.getInstance();
    s = s.copyWith(
      thumbHand: prefs.getString(_thumbHandKey) ?? s.thumbHand,
      pageLayout: prefs.getString(_pageLayoutKey) ?? s.pageLayout,
      pageSound: prefs.getBool(_pageSoundKey) ?? s.pageSound,
      cropBorders: prefs.getBool(_cropKey) ?? pageCleanupDefault,
      sharpenPages: prefs.getBool(_sharpenKey) ?? pageCleanupDefault,
      scrollWidth: prefs.getString(_scrollWidthKey),
      scrollGap: prefs.getString(_scrollGapKey),
    );
    // Settings the Mac has no control for, so none may be on: they are for a
    // device in the hand.
    if (isMac) {
      s = s.copyWith(
        tapZoneLayout: s.tapZoneLayout == 'thumb' ? 'standard' : null,
        volumeKeys: false,
        pageSound: false,
      );
    }
    if (!isStore) return s;
    return s.copyWith(
      volumeKeys: !isMac && (prefs.getBool(_volumeOptInKey) ?? false),
      // Saved by 1.2, which offered Bubbles on LCS: it zoomed nothing, and
      // used up free issues.
      zoomMode: s.bubbleZoom && !offersBubbles(gutter: true) ? 'panels' : null,
    );
  }

  Future<ReaderSettings> _load() async {
    _client = ref.watch(apiClientProvider);
    // read, not watch: a connectivity flip rebuilt this mid-read, and the
    // reader swapped itself for a spinner while it reloaded.
    final isOnline = ref.read(connectivityProvider);
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_cacheKey);
    final cached = raw == null
        ? null
        : ReaderSettings.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    if (!isOnline) return cached ?? const ReaderSettings();
    try {
      if (cached != null && (prefs.getBool(_dirtyKey) ?? false)) {
        await _client.updateSettings(cached);
        await prefs.setBool(_dirtyKey, false);
        return cached;
      }
      final fresh = await _client.getSettings();
      await prefs.setString(_cacheKey, jsonEncode(fresh.toJson()));
      return fresh;
    } catch (_) {
      return cached ?? const ReaderSettings();
    }
  }

  Future<void> save(ReaderSettings settings) async {
    state = AsyncData(settings);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_cacheKey, jsonEncode(settings.toJson()));
    if (isStore) await prefs.setBool(_volumeOptInKey, settings.volumeKeys);
    await prefs.setString(_thumbHandKey, settings.thumbHand);
    await prefs.setString(_pageLayoutKey, settings.pageLayout);
    await prefs.setBool(_pageSoundKey, settings.pageSound);
    if (isMac) {
      await prefs.setString(_scrollWidthKey, settings.scrollWidth);
      await prefs.setString(_scrollGapKey, settings.scrollGap);
    }
    await prefs.setBool(_cropKey, settings.cropBorders);
    await prefs.setBool(_sharpenKey, settings.sharpenPages);
    try {
      await _client.updateSettings(settings);
      await prefs.setBool(_dirtyKey, false);
    } catch (_) {
      await prefs.setBool(_dirtyKey, true);
    }
  }
}

final settingsProvider =
    AsyncNotifierProvider<SettingsNotifier, ReaderSettings>(
  SettingsNotifier.new,
);
