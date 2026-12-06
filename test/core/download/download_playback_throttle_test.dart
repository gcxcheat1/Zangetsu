import 'dart:io';
import 'dart:typed_data';

import 'package:background_downloader/background_downloader.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:pointycastle/export.dart';
import 'package:watch_app/core/download/download_manager.dart';
import 'package:watch_app/core/download/download_prefs.dart';
import 'package:watch_app/core/download/hls_downloader.dart';
import 'package:watch_app/core/hive/safe_box.dart';
import 'package:watch_app/core/models/video_source.dart';
import 'package:watch_app/core/repository/catalogue_repository.dart';
import 'package:watch_app/core/torrent/torrent_download_service.dart';

class _EmptyCatalogue implements CatalogueRepository {
  @override
  noSuchMethod(Invocation invocation) {
    if (invocation.memberName == #sources) {
      return Future.value(const <VideoSource>[]);
    }
    return super.noSuchMethod(invocation);
  }
}

class _TestDownloaderStorage implements PersistentStorage {
  @override
  Future<List<Task>> retrieveAllPausedTasks() async => const [];

  @override
  (String, int) get currentDatabaseVersion => ('test', 1);

  @override
  Future<(String, int)> get storedDatabaseVersion async =>
      currentDatabaseVersion;

  @override
  Future<void> initialize() async {}

  @override
  noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeTorrentDownloadService extends TorrentDownloadService {
  final List<bool> playbackStates = [];

  @override
  Future<void> setPlaybackActive(bool active) async {
    playbackStates.add(active);
  }
}

Uint8List _aesEncrypt(Uint8List plain, Uint8List key, Uint8List iv) {
  final padLen = 16 - (plain.length % 16);
  final padded = Uint8List(plain.length + padLen)
    ..setRange(0, plain.length, plain);
  for (var i = plain.length; i < padded.length; i++) {
    padded[i] = padLen;
  }
  final cipher = CBCBlockCipher(AESEngine())
    ..init(true, ParametersWithIV<KeyParameter>(KeyParameter(key), iv));
  final out = Uint8List(padded.length);
  for (var off = 0; off < padded.length; off += 16) {
    cipher.processBlock(padded, off, out, off);
  }
  return out;
}

class _EncryptedHlsAdapter implements HttpClientAdapter {
  _EncryptedHlsAdapter(this.key, this.segments);

  final Uint8List key;
  final List<Uint8List> segments;

  @override
  Future<ResponseBody> fetch(RequestOptions o, _, _) async {
    final url = o.uri.toString();
    if (url.endsWith('.m3u8')) {
      final playlist = [
        '#EXTM3U',
        '#EXT-X-TARGETDURATION:4',
        '#EXT-X-MEDIA-SEQUENCE:0',
        '#EXT-X-KEY:METHOD=AES-128,URI="https://cdn.test/key.bin"',
        for (var i = 0; i < segments.length; i++) ...[
          '#EXTINF:4.0,',
          'https://cdn.test/seg$i.ts',
        ],
        '#EXT-X-ENDLIST',
      ].join('\n');
      return ResponseBody.fromString(playlist, 200);
    }
    if (url.endsWith('key.bin')) {
      return ResponseBody.fromBytes(key, 200);
    }
    final match = RegExp(r'seg(\d+)\.ts$').firstMatch(url);
    if (match != null) {
      final idx = int.parse(match.group(1)!);
      final enc = _aesEncrypt(segments[idx], key, hlsSeqIv(idx));
      return ResponseBody.fromBytes(enc, 200);
    }
    return ResponseBody.fromString('', 404);
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;
  DownloadManager? manager;
  late _FakeTorrentDownloadService torrentSvc;

  setUpAll(() {
    debugDefaultTargetPlatformOverride = TargetPlatform.linux;
    FileDownloader(persistentStorage: _TestDownloaderStorage());
  });

  tearDownAll(() {
    debugDefaultTargetPlatformOverride = null;
  });

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('dl_playback_throttle');
    hiveBoxDir = tempDir.path;
    Hive.init(tempDir.path);
    await DownloadPrefs.init();
    await DownloadManager.init();
    torrentSvc = _FakeTorrentDownloadService();
    manager = DownloadManager(_EmptyCatalogue(), DownloadPrefs(), torrentSvc);
  });

  tearDown(() async {
    manager?.dispose();
    manager = null;
    await Hive.close();
    hiveBoxDir = null;
    if (await tempDir.exists()) await tempDir.delete(recursive: true);
  });

  test('setPlaybackActive ref-counts overlapping player tokens', () {
    final m = manager!;
    expect(m.isPlaybackActive, isFalse);

    m.setPlaybackActive(true, source: 'phone_1');
    expect(m.isPlaybackActive, isTrue);

    m.setPlaybackActive(true, source: 'mpv_2');
    expect(m.isPlaybackActive, isTrue);

    m.setPlaybackActive(false, source: 'phone_1');
    expect(m.isPlaybackActive, isTrue);

    m.setPlaybackActive(false, source: 'mpv_2');
    expect(m.isPlaybackActive, isFalse);
  });

  test('HlsDownloader decrypts multiple segments in throttled mode', () async {
    final key = Uint8List.fromList(List.generate(16, (i) => i + 1));
    final segments = [
      Uint8List.fromList(List.generate(400, (i) => i & 0xff)),
      Uint8List.fromList(List.generate(400, (i) => (i * 3) & 0xff)),
      Uint8List.fromList(List.generate(400, (i) => (i * 5) & 0xff)),
    ];
    final dio = Dio(BaseOptions(connectTimeout: const Duration(seconds: 2)))
      ..httpClientAdapter = _EncryptedHlsAdapter(key, segments);
    final outPath = '${tempDir.path}/decrypted.ts';

    final err = await HlsDownloader(dio).download(
      url: 'https://cdn.test/index.m3u8',
      headers: const {},
      outputPath: outPath,
      preferredQuality: 'best',
      onProgress: (_) {},
      canceled: () => false,
      isThrottled: () => true,
    );

    expect(err, isNull);
    final output = await File(outPath).readAsBytes();
    final expected = [for (final s in segments) ...s];
    expect(output, equals(expected));
  });
}
