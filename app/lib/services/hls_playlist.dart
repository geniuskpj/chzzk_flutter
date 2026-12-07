import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

import '../config/api_config.dart';

class HlsVariant {
  const HlsVariant({
    required this.url,
    this.width,
    this.height,
    this.bandwidth,
    this.frameRate,
  });

  final String url;
  final int? width;
  final int? height;
  final int? bandwidth;
  final double? frameRate;
}

enum HlsStreamFormat { mpegTs, fragmentedMp4, unknown }

HlsStreamFormat detectHlsStreamFormat(String body) {
  if (body.contains('#EXT-X-MAP') || body.contains('.m4s')) {
    return HlsStreamFormat.fragmentedMp4;
  }
  if (body.contains('.ts')) return HlsStreamFormat.mpegTs;
  return HlsStreamFormat.unknown;
}

class HlsPlaylist {
  const HlsPlaylist({required this.variants});

  final List<HlsVariant> variants;
  bool get isMaster => variants.isNotEmpty;
}

Uri _resolveVariantUrl(String masterUrl, String variantUrl) {
  final base = Uri.parse(masterUrl);
  final relative = Uri.parse(variantUrl);
  final resolved = base.resolveUri(relative);
  final sameOrigin = base.scheme == resolved.scheme &&
      base.host == resolved.host &&
      base.port == resolved.port;
  if (!relative.hasQuery && !resolved.hasQuery && base.hasQuery && sameOrigin) {
    return resolved.replace(query: base.query);
  }
  return resolved;
}

HlsPlaylist parseHlsPlaylist(String masterUrl, String body) {
  final lines = LineSplitter.split(body).map((line) => line.trim()).toList();
  final variants = <HlsVariant>[];
  for (var index = 0; index < lines.length; index += 1) {
    if (!lines[index].startsWith('#EXT-X-STREAM-INF:')) continue;
    final attributes = <String, String>{};
    for (final match in RegExp(r'([A-Z0-9-]+)=("[^"]*"|[^,]*)').allMatches(lines[index])) {
      final value = match.group(2) ?? '';
      attributes[match.group(1)!] = value.startsWith('"') ? value.substring(1, value.length - 1) : value;
    }
    String? relativeUrl;
    for (var next = index + 1; next < lines.length; next += 1) {
      if (lines[next].isEmpty) continue;
      if (!lines[next].startsWith('#')) {
        relativeUrl = lines[next];
        index = next;
        break;
      }
    }
    if (relativeUrl == null) continue;
    final resolution = attributes['RESOLUTION']?.split(RegExp('[xX]'));
    variants.add(HlsVariant(
      url: _resolveVariantUrl(masterUrl, relativeUrl).toString(),
      width: resolution == null ? null : int.tryParse(resolution[0]),
      height: resolution == null || resolution.length < 2 ? null : int.tryParse(resolution[1]),
      bandwidth: int.tryParse(
        attributes['AVERAGE-BANDWIDTH'] ?? attributes['BANDWIDTH'] ?? '',
      ),
      frameRate: double.tryParse(attributes['FRAME-RATE'] ?? ''),
    ));
  }
  variants.sort((a, b) => (b.bandwidth ?? b.height ?? 0).compareTo(a.bandwidth ?? a.height ?? 0));
  return HlsPlaylist(variants: variants);
}

HlsVariant? selectHlsVariant(List<HlsVariant> variants, int maximumHeight) {
  if (variants.isEmpty || maximumHeight <= 0) return null;
  final withHeight = variants.where((variant) => variant.height != null).toList()
    ..sort((a, b) => b.height!.compareTo(a.height!));
  for (final variant in withHeight) {
    if (variant.height! <= maximumHeight) return variant;
  }
  if (withHeight.isNotEmpty) return withHeight.last;
  final withBandwidth = variants.where((variant) => variant.bandwidth != null).toList()
    ..sort((a, b) => a.bandwidth!.compareTo(b.bandwidth!));
  return withBandwidth.isEmpty ? variants.last : withBandwidth.first;
}

class HlsPlaylistService {
  HlsPlaylistService({http.Client? client}) : _client = client ?? http.Client();

  final http.Client _client;
  final Map<String, Future<HlsPlaylist>> _cache = {};

  Future<HlsPlaylist> load(String url, {bool refresh = false}) {
    if (refresh) _cache.remove(url);
    final cached = _cache[url];
    if (cached != null) return cached;
    final future = _fetch(url);
    _cache[url] = future;
    return future.catchError((error) {
      _cache.remove(url);
      throw error;
    });
  }

  void dispose() {
    _client.close();
  }

  Future<HlsStreamFormat> probe(String url, {bool resolveVariants = true}) async {
    final body = await _fetchText(url, timeout: const Duration(seconds: 3));
    final format = detectHlsStreamFormat(body);
    if (format == HlsStreamFormat.unknown && resolveVariants) {
      // A master playlist normally contains only variant metadata, not the
      // segment container. Probe one actual media playlist before choosing an
      // output extension for Auto mode recordings.
      final playlist = parseHlsPlaylist(url, body);
      if (playlist.variants.isNotEmpty) {
        return probe(playlist.variants.first.url, resolveVariants: false);
      }
    }
    return format;
  }

  Future<HlsPlaylist> _fetch(String url) async {
    return parseHlsPlaylist(url, await _fetchText(url));
  }

  Future<String> _fetchText(String url, {Duration timeout = const Duration(seconds: 12)}) async {
    final response = await _client
        .get(Uri.parse(url), headers: const {'User-Agent': ChzzkApiConfig.userAgent})
        .timeout(timeout);
    if (response.statusCode != 200) {
      throw HttpException('Playlist request failed (${response.statusCode})', uri: Uri.parse(url));
    }
    return utf8.decode(response.bodyBytes);
  }
}
