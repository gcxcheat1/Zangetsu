import 'dart:async';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/cache/app_image_cache.dart';
import '../../core/di/injector.dart';
import '../../core/download/download_manager.dart';
import '../../core/download/download_prefs.dart';
import '../../core/download/download_record.dart';
import '../../core/download/download_size_estimate.dart';
import '../../core/models/episode.dart';
import '../../core/models/video_source.dart';
import '../../core/playback/resume_store.dart';
import '../../core/storage/storage_info.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_text.dart';

const String _kAutoServer = '__auto__';
const String _kAllLangs = '__all_langs__';

/// Entry flow for Smart Batch Download: asks "Download All" vs "Select Episodes"
/// first, then opens either the full popup (with From/To range) or the red-
/// highlighted episode picker modal followed by the popup without From/To.
Future<void> showSmartBatchEntryFlow(
  BuildContext context, {
  required String sourceId,
  required String showId,
  required String showTitle,
  required String showUrl,
  required String coverUrl,
  Map<String, String>? coverHeaders,
  int? malId,
  required Map<int, List<Episode>> episodesBySeason,
  required int initialSeason,
  required String initialCategory,
  required List<String> availableCategories,
  required Set<int> fillerEpisodes,
  required Future<List<VideoSource>> Function(Episode) resolve,
  required Future<Map<int, List<Episode>>> Function(String category)
  resolveEpisodes,
}) async {
  final choice = await showModalBottomSheet<String>(
    context: context,
    backgroundColor: AppColors.surface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
    ),
    builder: (ctx) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 36,
              height: 4,
              margin: const EdgeInsets.only(bottom: 14),
              decoration: BoxDecoration(
                color: AppColors.textTertiary.withValues(alpha: 0.45),
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            ListTile(
              leading: Icon(Icons.download_for_offline_rounded, color: AppColors.accent),
              title: Text('Download All', style: AppText.headline),
              subtitle: Text(
                'Configure quality, server, range & skip filler',
                style: AppText.caption,
              ),
              onTap: () => Navigator.pop(ctx, 'all'),
            ),
            const Divider(color: AppColors.hairline, height: 1),
            ListTile(
              leading: Icon(Icons.checklist_rounded, color: AppColors.accent),
              title: Text('Select Episodes', style: AppText.headline),
              subtitle: Text(
                'Pick specific episodes with checkboxes',
                style: AppText.caption,
              ),
              onTap: () => Navigator.pop(ctx, 'select'),
            ),
          ],
        ),
      ),
    ),
  );
  if (choice == null || !context.mounted) return;

  List<Episode>? preselected;
  var chosenSeason = initialSeason;
  if (choice == 'select') {
    final picked = await showDialog<({int season, List<Episode> episodes})>(
      context: context,
      barrierDismissible: true,
      barrierColor: Colors.black87,
      builder: (_) => _SelectEpisodesDialog(
        showTitle: showTitle,
        episodesBySeason: episodesBySeason,
        initialSeason: initialSeason,
      ),
    );
    if (picked == null || picked.episodes.isEmpty || !context.mounted) return;
    chosenSeason = picked.season;
    preselected = picked.episodes;
  }

  await showSmartBatchDownloadPopup(
    context,
    sourceId: sourceId,
    showId: showId,
    showTitle: showTitle,
    showUrl: showUrl,
    coverUrl: coverUrl,
    coverHeaders: coverHeaders,
    malId: malId,
    episodesBySeason: episodesBySeason,
    initialSeason: chosenSeason,
    initialCategory: initialCategory,
    availableCategories: availableCategories,
    fillerEpisodes: fillerEpisodes,
    preselectedEpisodes: preselected,
    resolve: resolve,
    resolveEpisodes: resolveEpisodes,
  );
}

/// Smart popup batch download dialog matching the popup reference UI.
/// Detects qualities, audio languages, and working servers dynamically, groups
/// episodes by (server, quality, audio), falls back across servers when an
/// episode is missing on the primary server, and surfaces any unmatchable
/// episodes in a separate Missing section with their available alternatives.
Future<void> showSmartBatchDownloadPopup(
  BuildContext context, {
  required String sourceId,
  required String showId,
  required String showTitle,
  required String showUrl,
  required String coverUrl,
  Map<String, String>? coverHeaders,
  int? malId,
  required Map<int, List<Episode>> episodesBySeason,
  required int initialSeason,
  required String initialCategory,
  required List<String> availableCategories,
  required Set<int> fillerEpisodes,
  List<Episode>? preselectedEpisodes,
  required Future<List<VideoSource>> Function(Episode) resolve,
  required Future<Map<int, List<Episode>>> Function(String category)
  resolveEpisodes,
}) async {
  await showDialog<void>(
    context: context,
    barrierDismissible: true,
    barrierColor: Colors.black87,
    builder: (_) => _SmartBatchDownloadDialog(
      sourceId: sourceId,
      showId: showId,
      showTitle: showTitle,
      showUrl: showUrl,
      coverUrl: coverUrl,
      coverHeaders: coverHeaders,
      malId: malId,
      episodesBySeason: episodesBySeason,
      initialSeason: initialSeason,
      initialCategory: initialCategory,
      availableCategories: availableCategories,
      fillerEpisodes: fillerEpisodes,
      preselectedEpisodes: preselectedEpisodes,
      resolve: resolve,
      resolveEpisodes: resolveEpisodes,
    ),
  );
}

class _MissingEpisodeInfo {
  const _MissingEpisodeInfo({
    required this.episode,
    required this.availableSources,
    required this.qualities,
    required this.languages,
    required this.servers,
  });

  final Episode episode;
  final List<VideoSource> availableSources;
  final List<String> qualities;
  final List<String> languages;
  final List<String> servers;
}

class _MatchedEpisode {
  const _MatchedEpisode({
    required this.episode,
    required this.source,
    required this.fallbacks,
    required this.server,
    required this.quality,
    required this.language,
  });

  final Episode episode;
  final VideoSource source;
  final List<VideoSource> fallbacks;
  final String server;
  final String quality;
  final String language;
}

class _SmartBatchDownloadDialog extends StatefulWidget {
  const _SmartBatchDownloadDialog({
    required this.sourceId,
    required this.showId,
    required this.showTitle,
    required this.showUrl,
    required this.coverUrl,
    required this.coverHeaders,
    required this.malId,
    required this.episodesBySeason,
    required this.initialSeason,
    required this.initialCategory,
    required this.availableCategories,
    required this.fillerEpisodes,
    this.preselectedEpisodes,
    required this.resolve,
    required this.resolveEpisodes,
  });

  final String sourceId;
  final String showId;
  final String showTitle;
  final String showUrl;
  final String coverUrl;
  final Map<String, String>? coverHeaders;
  final int? malId;
  final Map<int, List<Episode>> episodesBySeason;
  final int initialSeason;
  final String initialCategory;
  final List<String> availableCategories;
  final Set<int> fillerEpisodes;
  final List<Episode>? preselectedEpisodes;
  final Future<List<VideoSource>> Function(Episode) resolve;
  final Future<Map<int, List<Episode>>> Function(String category)
  resolveEpisodes;

  @override
  State<_SmartBatchDownloadDialog> createState() =>
      _SmartBatchDownloadDialogState();
}

class _SmartBatchDownloadDialogState extends State<_SmartBatchDownloadDialog> {
  late String _category;
  late int _season;
  late Map<int, List<Episode>> _episodesBySeason;

  String _selectedServer = _kAutoServer;
  String _selectedQuality = 'best';
  String _selectedLang = _kAllLangs;

  bool _unwatchedOnly = false;
  bool _skipFiller = false;

  late TextEditingController _fromCtrl;
  late TextEditingController _toCtrl;
  int _fromEp = 1;
  int _toEp = 1;

  // Per-(category, ep.url) source cache to avoid redundant API calls.
  final Map<String, List<VideoSource>> _sourceCache = {};
  final Map<String, int> _serverLatencyMs = {};

  bool _probing = true;
  bool _queueing = false;
  bool _canceled = false;
  int _resolvedCount = 0;
  int _totalToResolve = 0;
  String? _statusNote;

  List<String> _detectedServers = const [];
  List<String> _detectedQualities = const ['Best', '1080p', '720p', '480p', '360p'];
  List<String> _detectedLanguages = const [];

  int? _sizePerEpBytes;
  int? _freeBytes;

  @override
  void initState() {
    super.initState();
    _category = widget.initialCategory;
    _season = widget.initialSeason;
    _episodesBySeason = Map<int, List<Episode>>.from(widget.episodesBySeason);
    _fromCtrl = TextEditingController();
    _toCtrl = TextEditingController();
    _resetRangeToSeason();
    _loadStorageAndProbe();
  }

  @override
  void dispose() {
    _fromCtrl.dispose();
    _toCtrl.dispose();
    super.dispose();
  }

  List<Episode> get _seasonEpisodes {
    final list = List<Episode>.from(_episodesBySeason[_season] ?? const []);
    list.sort((a, b) => (a.number ?? 0).compareTo(b.number ?? 0));
    return list;
  }

  int _epNum(Episode e, int fallbackIdx) =>
      e.number?.round() ?? (fallbackIdx + 1);

  void _resetRangeToSeason() {
    final eps = _seasonEpisodes;
    if (eps.isEmpty) {
      _fromEp = 1;
      _toEp = 1;
    } else {
      _fromEp = _epNum(eps.first, 0);
      _toEp = _epNum(eps.last, eps.length - 1);
    }
    _fromCtrl.text = '$_fromEp';
    _toCtrl.text = '$_toEp';
  }

  bool _isWatched(Episode ep) {
    if (!sl.isRegistered<ResumeStore>()) return false;
    return sl<ResumeStore>()
            .get(widget.sourceId, widget.showUrl, ep.id)
            ?.finished ==
        true;
  }

  bool _isFiller(Episode ep, int idx) {
    if (ep.filler) return true;
    final n = ep.number?.round() ?? (idx + 1);
    return widget.fillerEpisodes.contains(n);
  }

  List<Episode> get _selectedEpisodes {
    if (widget.preselectedEpisodes != null) {
      final out = <Episode>[];
      for (var i = 0; i < widget.preselectedEpisodes!.length; i++) {
        final ep = widget.preselectedEpisodes![i];
        if (_unwatchedOnly && _isWatched(ep)) continue;
        if (_skipFiller && _isFiller(ep, i)) continue;
        out.add(ep);
      }
      return out;
    }
    final eps = _seasonEpisodes;
    final lo = _fromEp <= _toEp ? _fromEp : _toEp;
    final hi = _fromEp <= _toEp ? _toEp : _fromEp;
    final out = <Episode>[];
    for (var i = 0; i < eps.length; i++) {
      final ep = eps[i];
      final num = _epNum(ep, i);
      if (num < lo || num > hi) continue;
      if (_unwatchedOnly && _isWatched(ep)) continue;
      if (_skipFiller && _isFiller(ep, i)) continue;
      out.add(ep);
    }
    return out;
  }

  static String _serverNameOf(VideoSource s) {
    final lbl = s.label?.trim();
    if (lbl != null && lbl.isNotEmpty) {
      // Strip bracketed metadata like "[1080p]" or "(MP4)" to group cleanly.
      final cleaned = lbl
          .replaceAll(RegExp(r'\b(1080p|720p|480p|360p|4k|2160p)\b', caseSensitive: false), '')
          .replaceAll(RegExp(r'\s+'), ' ')
          .trim();
      if (cleaned.isNotEmpty) return cleaned;
    }
    final host = (Uri.tryParse(s.url)?.host ?? '').replaceFirst('www.', '');
    return host.isNotEmpty ? host : 'Default server';
  }

  static String? _languageOf(VideoSource s) {
    final raw = s.audioLang?.trim();
    if (raw != null && raw.isNotEmpty) return _titleCase(raw);
    final lbl = (s.label ?? '').toLowerCase();
    for (final lang in const [
      'hindi',
      'english',
      'bengali',
      'bangla',
      'japanese',
      'tamil',
      'telugu',
      'malayalam',
      'spanish',
      'french',
      'german',
      'korean',
      'indonesian',
      'arabic',
    ]) {
      if (RegExp('\\b$lang\\b').hasMatch(lbl)) {
        return lang == 'bangla' ? 'Bengali' : _titleCase(lang);
      }
    }
    return null;
  }

  static String _titleCase(String s) =>
      s.isEmpty ? s : '${s[0].toUpperCase()}${s.substring(1).toLowerCase()}';

  static String _normQuality(String? q) {
    final t = (q ?? '').trim().toLowerCase();
    if (t.isEmpty || t == 'auto' || t == 'best') return 'Best';
    final m = RegExp(r'(\d{3,4})p?').firstMatch(t);
    return m != null ? '${m.group(1)}p' : t;
  }

  static int _qualityHeight(String q) {
    final m = RegExp(r'(\d{3,4})').firstMatch(q);
    return m != null ? int.parse(m.group(1)!) : 0;
  }

  Future<List<VideoSource>> _resolveCached(Episode ep) async {
    final key = '$_category::${ep.url}';
    final hit = _sourceCache[key];
    if (hit != null) return hit;
    try {
      final list = await widget
          .resolve(ep)
          .timeout(const Duration(seconds: 8));
      _sourceCache[key] = list;
      return list;
    } catch (_) {
      return const [];
    }
  }

  Future<void> _loadStorageAndProbe() async {
    setState(() {
      _probing = true;
      _statusNote = 'Checking servers & storage...';
    });
    final prefs = sl<DownloadPrefs>();
    final freeFuture = StorageInfo.freeBytes(
      destination: prefs.locationUri,
      privateStorage: prefs.keepPrivate,
    );

    final eps = _seasonEpisodes;
    List<VideoSource> sample = const [];
    Episode? sampleEp;
    if (eps.isNotEmpty) {
      sampleEp = eps.first;
      sample = await _resolveCached(sampleEp);
      if (_canceled || !mounted) return;
      // Probe servers concurrently with lightweight HEAD checks for fastest server.
      unawaited(_probeServerSpeeds(sample));
    }

    final free = await freeFuture;
    if (_canceled || !mounted) return;
    _absorbMetadata(sample);
    setState(() {
      _freeBytes = free;
      _probing = false;
      _statusNote = null;
    });

    if (sample.isNotEmpty) {
      final est = await estimateEpisodeBytes(
        sample.first,
        runtimeMinutes: sampleEp?.runtimeMinutes,
      ).timeout(const Duration(seconds: 3), onTimeout: () => null);
      if (mounted && !_canceled && est != null) {
        setState(() => _sizePerEpBytes = est.bytes);
      }
    }
  }

  void _absorbMetadata(List<VideoSource> sources) {
    if (sources.isEmpty) return;
    final servers = <String>{};
    final langs = <String>{};
    final qualities = <String>{'Best'};
    for (final s in sources) {
      if (s.container == SourceContainer.torrent) continue;
      servers.add(_serverNameOf(s));
      final lang = _languageOf(s);
      if (lang != null) langs.add(lang);
      final q = _normQuality(s.quality);
      if (q != 'Best') qualities.add(q);
    }
    final sortedQualities = qualities.toList()
      ..sort((a, b) {
        if (a == 'Best') return -1;
        if (b == 'Best') return 1;
        return _qualityHeight(b).compareTo(_qualityHeight(a));
      });
    _detectedServers = servers.toList();
    _detectedLanguages = langs.toList()..sort();
    if (sortedQualities.length > 1) {
      _detectedQualities = sortedQualities;
    }
    if (_selectedServer != _kAutoServer &&
        !_detectedServers.contains(_selectedServer)) {
      _selectedServer = _kAutoServer;
    }
    if (!_detectedQualities
        .any((q) => q.toLowerCase() == _selectedQuality.toLowerCase())) {
      _selectedQuality = 'best';
    }
  }

  Future<void> _probeServerSpeeds(List<VideoSource> sources) async {
    final byServer = <String, VideoSource>{};
    for (final s in sources) {
      if (s.container == SourceContainer.torrent) continue;
      byServer.putIfAbsent(_serverNameOf(s), () => s);
    }
    final dio = Dio(
      BaseOptions(
        connectTimeout: const Duration(milliseconds: 2500),
        receiveTimeout: const Duration(milliseconds: 2500),
      ),
    );
    await Future.wait(
      byServer.entries.map((entry) async {
        final sw = Stopwatch()..start();
        try {
          final headers = {
            ...?entry.value.headers,
            'Range': 'bytes=0-0',
          };
          final res = await dio.get<dynamic>(
            entry.value.url,
            options: Options(
              headers: headers,
              responseType: ResponseType.stream,
              validateStatus: (c) => c != null && c < 500,
            ),
          );
          sw.stop();
          try {
            await (res.data as ResponseBody?)?.stream.drain<void>();
          } catch (_) {}
          final code = res.statusCode ?? 500;
          _serverLatencyMs[entry.key] =
              code < 400 ? sw.elapsedMilliseconds : 999999;
        } catch (_) {
          _serverLatencyMs[entry.key] = 999999;
        }
      }),
    );
  }

  Future<void> _switchCategory(String cat) async {
    if (cat == _category || _queueing) return;
    setState(() {
      _category = cat;
      _probing = true;
    });
    final updated = await widget.resolveEpisodes(cat);
    if (!mounted) return;
    setState(() {
      _episodesBySeason = updated;
      _resetRangeToSeason();
    });
    await _loadStorageAndProbe();
  }

  int _scoreSource(VideoSource s, {required bool allowServerFallback}) {
    final server = _serverNameOf(s);
    final lang = _languageOf(s);
    final q = _normQuality(s.quality);

    // Language filter: strict if user explicitly picked a language.
    if (_selectedLang != _kAllLangs) {
      if (lang == null || lang.toLowerCase() != _selectedLang.toLowerCase()) {
        return -1;
      }
    }

    // Quality filter: strict if user picked a specific quality (unless 'best').
    final wantQ = _selectedQuality.toLowerCase();
    if (wantQ != 'best') {
      if (q.toLowerCase() != wantQ) return -1;
    }

    // Server preference: if user chose a specific server and fallback is off,
    // require it; when fallback is allowed, strongly prefer it.
    var score = 1000;
    if (_selectedServer != _kAutoServer) {
      if (server == _selectedServer) {
        score += 5000;
      } else if (!allowServerFallback) {
        return -1;
      }
    }

    // Prefer non-HLS direct files over HLS when Automatic server is used.
    final isHls = s.container == SourceContainer.hls ||
        s.url.toLowerCase().contains('.m3u8');
    if (!isHls && _selectedServer == _kAutoServer) {
      score += 2000;
    }

    // Prefer fastest working server (from latency probe), then highest quality.
    final latency = _serverLatencyMs[server];
    if (latency != null && latency < 900000) {
      score += (1000 - latency.clamp(0, 1000));
    }
    score += _qualityHeight(q);
    return score;
  }

  Future<void> _startSmartQueue() async {
    final episodes = _selectedEpisodes;
    if (episodes.isEmpty || _queueing) return;

    final mgr = sl<DownloadManager>();
    // Duplicate prevention: skip episodes already downloaded or active.
    final toProcess = <Episode>[];
    var skippedDuplicates = 0;
    for (final ep in episodes) {
      final existing = mgr.recordFor(widget.sourceId, widget.showId, ep.id);
      if (existing != null &&
          (existing.status == DownloadStatus.done || existing.isActive)) {
        skippedDuplicates++;
        continue;
      }
      toProcess.add(ep);
    }

    if (toProcess.isEmpty) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              skippedDuplicates > 0
                  ? 'All $skippedDuplicates selected episodes are already downloaded or queued.'
                  : 'No episodes selected.',
            ),
          ),
        );
      }
      return;
    }

    setState(() {
      _queueing = true;
      _resolvedCount = 0;
      _totalToResolve = toProcess.length;
      _statusNote = 'Detecting servers & sources...';
    });

    final matched = <_MatchedEpisode>[];
    final missing = <_MissingEpisodeInfo>[];

    // Bounded concurrent resolution pool (4 at a time) for speed + reliability.
    var cursor = 0;
    Future<void> worker() async {
      while (true) {
        if (_canceled || !mounted) return;
        final idx = cursor++;
        if (idx >= toProcess.length) return;
        final ep = toProcess[idx];
        final rawSources = await _resolveCached(ep);
        if (_canceled || !mounted) return;
        final playable = rawSources
            .where((s) => s.container != SourceContainer.torrent)
            .toList();

        // Try strict server match first, then automatic server fallback.
        VideoSource? best;
        var bestScore = -1;
        for (final allowFallback in [false, true]) {
          for (final s in playable) {
            final sc = _scoreSource(s, allowServerFallback: allowFallback);
            if (sc > bestScore) {
              bestScore = sc;
              best = s;
            }
          }
          if (best != null) break;
        }

        if (best != null) {
          final fallbacks = playable
              .where((s) => s.url != best!.url)
              .toList(growable: false);
          matched.add(
            _MatchedEpisode(
              episode: ep,
              source: best,
              fallbacks: fallbacks,
              server: _serverNameOf(best),
              quality: _normQuality(best.quality),
              language: _languageOf(best) ?? _category.toUpperCase(),
            ),
          );
        } else {
          final qs = <String>{};
          final ls = <String>{};
          final ss = <String>{};
          for (final s in playable) {
            qs.add(_normQuality(s.quality));
            final l = _languageOf(s);
            if (l != null) ls.add(l);
            ss.add(_serverNameOf(s));
          }
          missing.add(
            _MissingEpisodeInfo(
              episode: ep,
              availableSources: playable,
              qualities: qs.toList(),
              languages: ls.toList(),
              servers: ss.toList(),
            ),
          );
        }

        if (mounted) {
          setState(() {
            _resolvedCount++;
            _statusNote =
                'Resolved $_resolvedCount / $_totalToResolve episodes...';
          });
        }
      }
    }

    await Future.wait(List.generate(4, (_) => worker()));
    if (!mounted) return;

    // Group matched episodes sharing the same (server, quality, language)
    // before enqueueing, and keep episode order inside each group.
    final groups = <String, List<_MatchedEpisode>>{};
    for (final m in matched) {
      final gk = '${m.server}::${m.quality}::${m.language}';
      groups.putIfAbsent(gk, () => []).add(m);
    }

    final nowMs = DateTime.now().millisecondsSinceEpoch;
    for (final group in groups.values) {
      group.sort(
        (a, b) => (a.episode.number ?? 0).compareTo(b.episode.number ?? 0),
      );
      for (final m in group) {
        unawaited(
          mgr.enqueueSource(
            sourceId: widget.sourceId,
            showId: widget.showId,
            showTitle: widget.showTitle,
            cover: widget.coverUrl,
            coverHeaders: widget.coverHeaders,
            showUrl: widget.showUrl,
            category: _category,
            episode: m.episode,
            source: m.source,
            qualityLabel: m.quality,
            fallbacks: m.fallbacks,
            nowMs: nowMs,
            malId: widget.malId,
          ),
        );
      }
    }

    if (!mounted) return;
    setState(() => _queueing = false);

    // Prompt user for fallback quality if any episodes lacked an exact match
    // on the primary criteria, then auto-find a working server for them.
    final withAlternatives =
        missing.where((m) => m.availableSources.isNotEmpty).toList();
    final stillMissing =
        missing.where((m) => m.availableSources.isEmpty).toList();
    var extraQueued = 0;

    if (withAlternatives.isNotEmpty && mounted) {
      final fallbackQuality = await _askMissingFallbackQuality(
        withAlternatives.length,
      );
      if (fallbackQuality != null && mounted) {
        for (final m in withAlternatives) {
          final pick = _pickFallbackSource(m.availableSources, fallbackQuality);
          if (pick != null) {
            extraQueued++;
            unawaited(
              mgr.enqueueSource(
                sourceId: widget.sourceId,
                showId: widget.showId,
                showTitle: widget.showTitle,
                cover: widget.coverUrl,
                coverHeaders: widget.coverHeaders,
                showUrl: widget.showUrl,
                category: _category,
                episode: m.episode,
                source: pick,
                qualityLabel: _normQuality(pick.quality),
                fallbacks: m.availableSources
                    .where((x) => x.url != pick.url)
                    .toList(),
                nowMs: nowMs,
                malId: widget.malId,
              ),
            );
          } else {
            stillMissing.add(m);
          }
        }
      } else {
        stillMissing.addAll(withAlternatives);
      }
    }

    final totalQueued = matched.length + extraQueued;
    if (stillMissing.isEmpty) {
      if (mounted) {
        Navigator.of(context).pop();
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Queued $totalQueued episodes across ${groups.length} server group(s)'
              '${skippedDuplicates > 0 ? ' ($skippedDuplicates already saved)' : ''}.',
            ),
          ),
        );
      }
      return;
    }

    // Show Missing episodes sheet with alternatives while keeping matched queued!
    await _showMissingDialog(
      matchedCount: totalQueued,
      groupCount: groups.length,
      missing: stillMissing,
    );
    if (mounted) Navigator.of(context).pop();
  }

  VideoSource? _pickFallbackSource(
    List<VideoSource> sources,
    String wantQuality,
  ) {
    if (sources.isEmpty) return null;
    final sorted = [...sources]
      ..sort((a, b) {
        final la = _serverLatencyMs[_serverNameOf(a)] ?? 5000;
        final lb = _serverLatencyMs[_serverNameOf(b)] ?? 5000;
        if (wantQuality != 'best') {
          final qa = _normQuality(a.quality).toLowerCase() == wantQuality ? 0 : 1;
          final qb = _normQuality(b.quality).toLowerCase() == wantQuality ? 0 : 1;
          if (qa != qb) return qa.compareTo(qb);
        }
        final ha = _qualityHeight(_normQuality(a.quality));
        final hb = _qualityHeight(_normQuality(b.quality));
        if (hb != ha) return hb.compareTo(ha);
        return la.compareTo(lb);
      });
    return sorted.first;
  }

  Future<String?> _askMissingFallbackQuality(int count) {
    const qualities = ['best', '1080p', '720p', '480p', '360p'];
    return showDialog<String>(
      context: context,
      barrierDismissible: true,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppColors.surface,
        title: Text(
          '$count episode(s) missing exact match',
          style: AppText.headline.copyWith(color: AppColors.textPrimary),
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Choose a quality to automatically download from another working server:',
              style: AppText.caption.copyWith(color: AppColors.textSecondary),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final q in qualities)
                  ActionChip(
                    backgroundColor: AppColors.surface2,
                    label: Text(q == 'best' ? 'Best available' : q),
                    onPressed: () => Navigator.pop(ctx, q),
                  ),
              ],
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Skip missing'),
          ),
        ],
      ),
    );
  }

  Future<void> _showMissingDialog({
    required int matchedCount,
    required int groupCount,
    required List<_MissingEpisodeInfo> missing,
  }) async {
    final mgr = sl<DownloadManager>();
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: AppColors.surface,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 16, 18, 18),
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.of(ctx).size.height * 0.72,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  matchedCount > 0
                      ? 'Queued $matchedCount episodes ($groupCount group${groupCount == 1 ? '' : 's'})'
                      : 'No matching sources found',
                  style: AppText.headline.copyWith(color: AppColors.textPrimary),
                ),
                const SizedBox(height: 4),
                Text(
                  '${missing.length} episode(s) missing exact match — tap an alternative to download:',
                  style: AppText.caption.copyWith(
                    color: AppColors.textSecondary,
                  ),
                ),
                const SizedBox(height: 12),
                Flexible(
                  child: ListView.separated(
                    shrinkWrap: true,
                    itemCount: missing.length,
                    separatorBuilder: (_, _) =>
                        const Divider(color: AppColors.hairline, height: 14),
                    itemBuilder: (_, i) {
                      final m = missing[i];
                      final epLabel = m.episode.number != null
                          ? 'EP ${m.episode.number!.toInt()}'
                          : m.episode.title;
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '$epLabel · ${m.episode.title}',
                            style: AppText.body.copyWith(
                              color: AppColors.textPrimary,
                              fontWeight: FontWeight.w600,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          const SizedBox(height: 4),
                          if (m.availableSources.isEmpty)
                            Text(
                              'No playable servers available',
                              style: AppText.caption.copyWith(
                                color: AppColors.textTertiary,
                              ),
                            )
                          else
                            Wrap(
                              spacing: 8,
                              runSpacing: 6,
                              children: [
                                for (final s in m.availableSources.take(4))
                                  ActionChip(
                                    backgroundColor: AppColors.surface2,
                                    side: BorderSide(color: AppColors.hairline),
                                    label: Text(
                                      '${_serverNameOf(s)} · ${_normQuality(s.quality)}'
                                      '${_languageOf(s) != null ? ' · ${_languageOf(s)}' : ''}',
                                      style: AppText.caption.copyWith(
                                        color: AppColors.textPrimary,
                                      ),
                                    ),
                                    onPressed: () {
                                      unawaited(
                                        mgr.enqueueSource(
                                          sourceId: widget.sourceId,
                                          showId: widget.showId,
                                          showTitle: widget.showTitle,
                                          cover: widget.coverUrl,
                                          coverHeaders: widget.coverHeaders,
                                          showUrl: widget.showUrl,
                                          category: _category,
                                          episode: m.episode,
                                          source: s,
                                          qualityLabel: _normQuality(s.quality),
                                          fallbacks: m.availableSources
                                              .where((x) => x.url != s.url)
                                              .toList(),
                                          nowMs:
                                              DateTime.now().millisecondsSinceEpoch,
                                          malId: widget.malId,
                                        ),
                                      );
                                      ScaffoldMessenger.of(ctx).showSnackBar(
                                        SnackBar(
                                          content: Text(
                                            'Queued $epLabel (${_serverNameOf(s)})',
                                          ),
                                        ),
                                      );
                                    },
                                  ),
                              ],
                            ),
                        ],
                      );
                    },
                  ),
                ),
                const SizedBox(height: 12),
                Align(
                  alignment: Alignment.centerRight,
                  child: FilledButton(
                    style: FilledButton.styleFrom(
                      backgroundColor: AppColors.accent,
                    ),
                    onPressed: () => Navigator.of(ctx).pop(),
                    child: const Text('Done'),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final selected = _selectedEpisodes;
    final eps = _seasonEpisodes;
    final fillerKnown =
        widget.fillerEpisodes.isNotEmpty || eps.any((e) => e.filler);
    final neededBytes = _sizePerEpBytes != null
        ? _sizePerEpBytes! * selected.length
        : null;
    final freeBytes = _freeBytes;
    final storageRatio =
        (neededBytes != null && freeBytes != null && freeBytes > 0)
        ? (neededBytes / (neededBytes + freeBytes)).clamp(0.05, 1.0)
        : 0.35;

    final pathLabel = sl<DownloadPrefs>().keepPrivate
        ? 'Private app storage'
        : (sl<DownloadPrefs>().locationLabel ?? 'Downloads / Akatsuki');

    return Dialog(
      backgroundColor: AppColors.surface,
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: 460,
          maxHeight: MediaQuery.of(context).size.height * 0.88,
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 18, 18, 14),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // Header: Poster + Title + Total episodes
              Row(
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(10),
                    child: widget.coverUrl.isNotEmpty
                        ? CachedNetworkImage(
                            imageUrl: widget.coverUrl,
                            httpHeaders: widget.coverHeaders,
                            cacheManager: AppImageCache.manager,
                            width: 56,
                            height: 78,
                            fit: BoxFit.cover,
                          )
                        : Container(
                            width: 56,
                            height: 78,
                            color: AppColors.surface2,
                            child: const Icon(Icons.movie_outlined),
                          ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          widget.showTitle,
                          style: AppText.headline.copyWith(
                            color: AppColors.textPrimary,
                            fontWeight: FontWeight.w700,
                          ),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                        const SizedBox(height: 4),
                        Text(
                          '${eps.length} episodes',
                          style: AppText.caption.copyWith(
                            color: AppColors.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              if (_probing || _queueing) ...[
                const SizedBox(height: 10),
                LinearProgressIndicator(
                  value: _queueing && _totalToResolve > 0
                      ? _resolvedCount / _totalToResolve
                      : null,
                  color: AppColors.accent,
                  backgroundColor: AppColors.surface2,
                ),
                if (_statusNote != null) ...[
                  const SizedBox(height: 4),
                  Text(
                    _statusNote!,
                    style: AppText.caption.copyWith(color: AppColors.accent),
                  ),
                ],
              ],
              const SizedBox(height: 14),
              Flexible(
                child: SingleChildScrollView(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // AUDIO (Sub / Dub + Language chips)
                      Text(
                        'AUDIO',
                        style: AppText.caption.copyWith(
                          color: AppColors.textTertiary,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0.8,
                        ),
                      ),
                      const SizedBox(height: 6),
                      if (widget.availableCategories.length > 1)
                        Container(
                          padding: const EdgeInsets.all(4),
                          decoration: BoxDecoration(
                            color: AppColors.surface2,
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Row(
                            children: [
                              for (final cat in widget.availableCategories)
                                Expanded(
                                  child: GestureDetector(
                                    onTap: () => _switchCategory(cat),
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(
                                        vertical: 8,
                                      ),
                                      decoration: BoxDecoration(
                                        color: _category == cat
                                            ? Colors.white
                                            : Colors.transparent,
                                        borderRadius: BorderRadius.circular(
                                          999,
                                        ),
                                      ),
                                      alignment: Alignment.center,
                                      child: Text(
                                        cat == 'dub' ? 'Dub' : 'Sub',
                                        style: AppText.body.copyWith(
                                          color: _category == cat
                                              ? Colors.black
                                              : AppColors.textSecondary,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      if (_detectedLanguages.isNotEmpty) ...[
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: [
                            ChoiceChip(
                              label: const Text('All'),
                              selected: _selectedLang == _kAllLangs,
                              onSelected: (_) =>
                                  setState(() => _selectedLang = _kAllLangs),
                            ),
                            for (final lang in _detectedLanguages)
                              ChoiceChip(
                                label: Text(lang),
                                selected: _selectedLang == lang,
                                onSelected: (_) =>
                                    setState(() => _selectedLang = lang),
                              ),
                          ],
                        ),
                      ],
                      const SizedBox(height: 14),

                      // SERVER
                      Text(
                        'SERVER',
                        style: AppText.caption.copyWith(
                          color: AppColors.textTertiary,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0.8,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        decoration: BoxDecoration(
                          color: AppColors.surface2,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: AppColors.hairline),
                        ),
                        child: DropdownButtonHideUnderline(
                          child: DropdownButton<String>(
                            value: _selectedServer,
                            isExpanded: true,
                            dropdownColor: AppColors.surface2,
                            items: [
                              const DropdownMenuItem(
                                value: _kAutoServer,
                                child: Text(
                                  'Automatic (fastest working server)',
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                              for (final s in _detectedServers)
                                DropdownMenuItem(
                                  value: s,
                                  child: Text(
                                    s,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                            ],
                            onChanged: _queueing
                                ? null
                                : (v) {
                                    if (v != null) {
                                      setState(() => _selectedServer = v);
                                    }
                                  },
                          ),
                        ),
                      ),
                      const SizedBox(height: 14),

                      // QUALITY
                      Text(
                        'QUALITY',
                        style: AppText.caption.copyWith(
                          color: AppColors.textTertiary,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0.8,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Container(
                        padding: const EdgeInsets.all(4),
                        decoration: BoxDecoration(
                          color: AppColors.surface2,
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          child: Row(
                            children: [
                              for (final q in _detectedQualities)
                                GestureDetector(
                                  onTap: _queueing
                                      ? null
                                      : () => setState(
                                          () => _selectedQuality = q
                                              .toLowerCase(),
                                        ),
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 14,
                                      vertical: 7,
                                    ),
                                    decoration: BoxDecoration(
                                      color:
                                          _selectedQuality.toLowerCase() ==
                                              q.toLowerCase()
                                          ? Colors.white
                                          : Colors.transparent,
                                      borderRadius: BorderRadius.circular(999),
                                    ),
                                    child: Text(
                                      q,
                                      style: AppText.caption.copyWith(
                                        color:
                                            _selectedQuality.toLowerCase() ==
                                                q.toLowerCase()
                                            ? Colors.black
                                            : AppColors.textSecondary,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 14),

                      // EPISODES (All / Unwatched + Season + From/To + Skip filler)
                      if (widget.preselectedEpisodes == null &&
                          _episodesBySeason.length > 1) ...[
                        Text(
                          'SEASON',
                          style: AppText.caption.copyWith(
                            color: AppColors.textTertiary,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 0.8,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                          decoration: BoxDecoration(
                            color: AppColors.surface2,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: AppColors.hairline),
                          ),
                          child: DropdownButtonHideUnderline(
                            child: DropdownButton<int>(
                              value: _season,
                              isExpanded: true,
                              dropdownColor: AppColors.surface2,
                              items: [
                                for (final s in (_episodesBySeason.keys.toList()
                                  ..sort()))
                                  DropdownMenuItem(
                                    value: s,
                                    child: Text('Season $s'),
                                  ),
                              ],
                              onChanged: _queueing
                                  ? null
                                  : (v) {
                                      if (v != null && v != _season) {
                                        setState(() {
                                          _season = v;
                                          _resetRangeToSeason();
                                        });
                                        _loadStorageAndProbe();
                                      }
                                    },
                            ),
                          ),
                        ),
                        const SizedBox(height: 14),
                      ],
                      Text(
                        'EPISODES',
                        style: AppText.caption.copyWith(
                          color: AppColors.textTertiary,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0.8,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Row(
                        children: [
                          ChoiceChip(
                            label: const Text('All'),
                            selected: !_unwatchedOnly,
                            onSelected: (_) =>
                                setState(() => _unwatchedOnly = false),
                          ),
                          const SizedBox(width: 8),
                          ChoiceChip(
                            label: const Text('Unwatched'),
                            selected: _unwatchedOnly,
                            onSelected: (_) =>
                                setState(() => _unwatchedOnly = true),
                          ),
                        ],
                      ),
                      if (widget.preselectedEpisodes == null) ...[
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text('From episode', style: AppText.caption),
                                  const SizedBox(height: 4),
                                  TextField(
                                    controller: _fromCtrl,
                                    keyboardType: TextInputType.number,
                                    inputFormatters: [
                                      FilteringTextInputFormatter.digitsOnly,
                                    ],
                                    decoration: InputDecoration(
                                      filled: true,
                                      fillColor: AppColors.surface2,
                                      isDense: true,
                                      border: OutlineInputBorder(
                                        borderRadius: BorderRadius.circular(10),
                                        borderSide: BorderSide(
                                          color: AppColors.hairline,
                                        ),
                                      ),
                                    ),
                                    onChanged: (v) {
                                      final parsed = int.tryParse(v);
                                      if (parsed != null) {
                                        setState(() => _fromEp = parsed);
                                      }
                                    },
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text('To episode', style: AppText.caption),
                                  const SizedBox(height: 4),
                                  TextField(
                                    controller: _toCtrl,
                                    keyboardType: TextInputType.number,
                                    inputFormatters: [
                                      FilteringTextInputFormatter.digitsOnly,
                                    ],
                                    decoration: InputDecoration(
                                      filled: true,
                                      fillColor: AppColors.surface2,
                                      isDense: true,
                                      border: OutlineInputBorder(
                                        borderRadius: BorderRadius.circular(10),
                                        borderSide: BorderSide(
                                          color: AppColors.hairline,
                                        ),
                                      ),
                                    ),
                                    onChanged: (v) {
                                      final parsed = int.tryParse(v);
                                      if (parsed != null) {
                                        setState(() => _toEp = parsed);
                                      }
                                    },
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ],
                      const SizedBox(height: 6),
                      SwitchListTile.adaptive(
                        contentPadding: EdgeInsets.zero,
                        activeThumbColor: AppColors.accent,
                        title: Text(
                          'Skip filler',
                          style: AppText.body.copyWith(
                            color: AppColors.textPrimary,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        subtitle: Text(
                          fillerKnown
                              ? 'Skips known filler episodes'
                              : 'No filler is known for this anime.',
                          style: AppText.caption,
                        ),
                        value: _skipFiller,
                        onChanged: (v) => setState(() => _skipFiller = v),
                      ),
                      Text(
                        '${selected.length} episodes selected',
                        style: AppText.caption.copyWith(
                          color: AppColors.textSecondary,
                        ),
                      ),
                      const SizedBox(height: 14),

                      // STORAGE
                      Text(
                        'STORAGE',
                        style: AppText.caption.copyWith(
                          color: AppColors.textTertiary,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0.8,
                        ),
                      ),
                      const SizedBox(height: 6),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(4),
                        child: LinearProgressIndicator(
                          value: storageRatio,
                          minHeight: 6,
                          color: AppColors.accent,
                          backgroundColor: AppColors.surface2,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        '${neededBytes != null ? 'About ${formatApproxBytes(neededBytes)} needed' : 'Calculating size'}'
                        '${freeBytes != null ? ' · ${formatApproxBytes(freeBytes)} free' : ''}',
                        style: AppText.caption.copyWith(
                          color: AppColors.textSecondary,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        pathLabel,
                        style: AppText.caption.copyWith(
                          color: AppColors.textTertiary,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),

              // Bottom Actions
              Row(
                children: [
                  Expanded(
                    child: TextButton(
                      onPressed: () {
                        _canceled = true;
                        Navigator.of(context).pop();
                      },
                      child: const Text('Cancel'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    flex: 2,
                    child: FilledButton(
                      style: FilledButton.styleFrom(
                        backgroundColor: AppColors.accent,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      onPressed: (_probing || _queueing || selected.isEmpty)
                          ? null
                          : _startSmartQueue,
                      child: Text('Queue ${selected.length} episodes'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SelectEpisodesDialog extends StatefulWidget {
  const _SelectEpisodesDialog({
    required this.showTitle,
    required this.episodesBySeason,
    required this.initialSeason,
  });

  final String showTitle;
  final Map<int, List<Episode>> episodesBySeason;
  final int initialSeason;

  @override
  State<_SelectEpisodesDialog> createState() => _SelectEpisodesDialogState();
}

class _SelectEpisodesDialogState extends State<_SelectEpisodesDialog> {
  static const Color _selectedRed = Color(0xFFE53935);

  late int _season;
  final Set<String> _selectedIds = {};
  late final TextEditingController _fromCtrl;
  late final TextEditingController _toCtrl;

  @override
  void initState() {
    super.initState();
    _season = widget.initialSeason;
    final eps = _seasonEps;
    final first = eps.isNotEmpty ? (eps.first.number?.round() ?? 1) : 1;
    final last = eps.isNotEmpty ? (eps.last.number?.round() ?? eps.length) : 1;
    _fromCtrl = TextEditingController(text: '$first');
    _toCtrl = TextEditingController(text: '$last');
  }

  @override
  void dispose() {
    _fromCtrl.dispose();
    _toCtrl.dispose();
    super.dispose();
  }

  List<Episode> get _seasonEps {
    final list = List<Episode>.from(
      widget.episodesBySeason[_season] ?? const [],
    );
    list.sort((a, b) => (a.number ?? 0).compareTo(b.number ?? 0));
    return list;
  }

  void _selectRange() {
    final eps = _seasonEps;
    final from = int.tryParse(_fromCtrl.text) ?? 1;
    final to = int.tryParse(_toCtrl.text) ?? eps.length;
    final lo = from <= to ? from : to;
    final hi = from <= to ? to : from;
    setState(() {
      for (var i = 0; i < eps.length; i++) {
        final n = eps[i].number?.round() ?? (i + 1);
        if (n >= lo && n <= hi) _selectedIds.add(eps[i].id);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final eps = _seasonEps;
    final seasons = widget.episodesBySeason.keys.toList()..sort();
    final selectedList = eps
        .where((e) => _selectedIds.contains(e.id))
        .toList(growable: false);

    return Dialog(
      backgroundColor: AppColors.surface,
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: 460,
          maxHeight: MediaQuery.of(context).size.height * 0.86,
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 14),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Select Episodes',
                style: AppText.headline.copyWith(color: AppColors.textPrimary),
              ),
              Text(
                widget.showTitle,
                style: AppText.caption.copyWith(color: AppColors.textSecondary),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              const SizedBox(height: 10),
              if (seasons.length > 1) ...[
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  decoration: BoxDecoration(
                    color: AppColors.surface2,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: AppColors.hairline),
                  ),
                  child: DropdownButtonHideUnderline(
                    child: DropdownButton<int>(
                      value: _season,
                      isExpanded: true,
                      dropdownColor: AppColors.surface2,
                      items: [
                        for (final s in seasons)
                          DropdownMenuItem(
                            value: s,
                            child: Text('Season $s'),
                          ),
                      ],
                      onChanged: (v) {
                        if (v != null && v != _season) {
                          setState(() {
                            _season = v;
                            _selectedIds.clear();
                            final list = _seasonEps;
                            final first = list.isNotEmpty
                                ? (list.first.number?.round() ?? 1)
                                : 1;
                            final last = list.isNotEmpty
                                ? (list.last.number?.round() ?? list.length)
                                : 1;
                            _fromCtrl.text = '$first';
                            _toCtrl.text = '$last';
                          });
                        }
                      },
                    ),
                  ),
                ),
                const SizedBox(height: 10),
              ],
              Row(
                children: [
                  SizedBox(
                    width: 68,
                    child: TextField(
                      controller: _fromCtrl,
                      keyboardType: TextInputType.number,
                      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                      decoration: InputDecoration(
                        labelText: 'From',
                        filled: true,
                        fillColor: AppColors.surface2,
                        isDense: true,
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  SizedBox(
                    width: 68,
                    child: TextField(
                      controller: _toCtrl,
                      keyboardType: TextInputType.number,
                      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                      decoration: InputDecoration(
                        labelText: 'To',
                        filled: true,
                        fillColor: AppColors.surface2,
                        isDense: true,
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  OutlinedButton(
                    onPressed: _selectRange,
                    child: const Text('Select'),
                  ),
                  const Spacer(),
                  TextButton(
                    onPressed: () => setState(() => _selectedIds.clear()),
                    child: const Text('Clear'),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Flexible(
                child: ListView.separated(
                  shrinkWrap: true,
                  itemCount: eps.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 6),
                  itemBuilder: (_, i) {
                    final ep = eps[i];
                    final n = ep.number?.round() ?? (i + 1);
                    final selected = _selectedIds.contains(ep.id);
                    return Material(
                      color: selected
                          ? _selectedRed.withValues(alpha: 0.16)
                          : AppColors.surface2.withValues(alpha: 0.55),
                      borderRadius: BorderRadius.circular(12),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(12),
                        onTap: () => setState(() {
                          if (selected) {
                            _selectedIds.remove(ep.id);
                          } else {
                            _selectedIds.add(ep.id);
                          }
                        }),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 10,
                          ),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                              color: selected
                                  ? _selectedRed
                                  : AppColors.hairline,
                              width: selected ? 1.5 : 1.0,
                            ),
                          ),
                          child: Row(
                            children: [
                              Checkbox(
                                value: selected,
                                activeColor: _selectedRed,
                                checkColor: Colors.white,
                                side: BorderSide(
                                  color: selected
                                      ? _selectedRed
                                      : AppColors.textTertiary,
                                  width: 1.6,
                                ),
                                onChanged: (_) => setState(() {
                                  if (selected) {
                                    _selectedIds.remove(ep.id);
                                  } else {
                                    _selectedIds.add(ep.id);
                                  }
                                }),
                              ),
                              Expanded(
                                child: Text(
                                  ep.title.trim().isNotEmpty
                                      ? 'EP $n · ${ep.title}'
                                      : 'Episode $n',
                                  style: AppText.body.copyWith(
                                    color: selected
                                        ? Colors.white
                                        : AppColors.textPrimary,
                                    fontWeight: selected
                                        ? FontWeight.w700
                                        : FontWeight.w500,
                                  ),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: TextButton(
                      onPressed: () => Navigator.of(context).pop(),
                      child: const Text('Cancel'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    flex: 2,
                    child: FilledButton(
                      style: FilledButton.styleFrom(
                        backgroundColor: _selectedRed,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      onPressed: selectedList.isEmpty
                          ? null
                          : () => Navigator.of(context).pop((
                                season: _season,
                                episodes: selectedList,
                              )),
                      child: Text('Continue (${selectedList.length})'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
