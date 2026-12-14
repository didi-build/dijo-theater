/// Helpers shared by the sources ported from a providers engine's own scrapers (the one behind
/// the downloads on the user's Oscar server); the sources themselves are in sites/. Each keeps
/// its site's requests, headers and decoding; what VyseTV does differently is said where it's
/// done. Every one found a stream for a real title in a live check before it was added.
library;

import 'dart:async';
import 'dart:convert';

import 'package:source_kit/source_kit.dart';

/// More film and TV sources, ported from a providers engine's own scrapers (the one behind the
/// downloads on the user's Oscar server). Each keeps its site's requests, headers and decoding;
/// what VyseTV does differently is said where it's done. Every one here found a stream for a
/// real title in a live check before it was added.

const chrome137UserAgent = 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/137.0.0.0 Safari/537.36';

/// The first of [jobs] to give something, or null when none did within [wait] (the engine's
/// "first success" race).
Future<T?> firstOf<T>(Iterable<Future<T?> Function()> jobs, Duration wait) {
  final done = Completer<T?>();
  var left = 0;
  for (final job in jobs) {
    left++;
    job().then((v) {
      if (v != null && !done.isCompleted) done.complete(v);
    }, onError: (_) {}).whenComplete(() {
      if (--left == 0 && !done.isCompleted) done.complete(null);
    });
  }
  if (left == 0) return Future.value(null);
  final giveUp = Timer(wait, () {
    if (!done.isCompleted) done.complete(null);
  });
  // (an answer in time: the clock stops with it)
  return done.future.whenComplete(giveUp.cancel);
}

/// Dean Edwards' packer (`eval(function(p,a,c,k,e,d)…)`), unpacked. Null when there's none.
String? unpackJs(String html) {
  final m = RegExp(r"\}\('((?:\\'|[^'])*)',\s*(\d+),\s*(\d+),\s*'((?:\\'|[^'])*)'\.split\('\|'\)").firstMatch(html);
  if (m == null) return null;
  final payload = m[1]!;
  final radix = int.parse(m[2]!);
  var count = int.parse(m[3]!);
  final words = m[4]!.split('|');
  String enc(int n) {
    final r = n % radix;
    return (n < radix ? '' : enc(n ~/ radix)) + (r > 35 ? String.fromCharCode(r + 29) : r.toRadixString(36));
  }

  final dict = <String, String>{};
  while (count-- > 0) {
    final k = enc(count);
    dict[k] = count < words.length && words[count].isNotEmpty ? words[count] : k;
  }
  return payload.replaceAll(r"\'", "'").replaceAllMapped(RegExp(r'\b\w+\b'), (w) => dict[w[0]] ?? w[0]!);
}

/// A VOE page's stream: its JSON in a script tag, rot13'd, with junk markers, base64, shifted
/// by three, reversed and base64 again. Or a bare .m3u8 in the page.
String? voeStream(String html) {
  final m = RegExp(r'<script type="application/json">\["(.*?)"\]</script>').firstMatch(html);
  if (m == null) return RegExp(r'''https?://[^\s"'`]+\.m3u8[^\s"'`]*''').firstMatch(html)?[0];
  var s = m[1]!.replaceAllMapped(RegExp('[a-zA-Z]'), (c) {
    final ch = c[0]!.codeUnitAt(0);
    final top = ch <= 90 ? 90 : 122;
    final z = ch + 13;
    return String.fromCharCode(top >= z ? z : z - 26);
  });
  for (final junk in const ['@\$', '^^', '~@', '%?', '*~', '!!', '#&']) {
    s = s.split(junk).join();
  }
  try {
    final once = utf8.decode(base64.decode(base64.normalize(s)), allowMalformed: true);
    final shifted = String.fromCharCodes(once.codeUnits.map((c) => c - 3));
    final reversed = shifted.split('').reversed.join();
    final data = json.decode(utf8.decode(base64.decode(base64.normalize(reversed)), allowMalformed: true));
    final file = dig(data, ['file']) ?? dig(data, ['source']);
    return file is String ? file : null;
  } catch (_) {
    return null;
  }
}

/// A VOE link's stream: the page, or the page it sends you to.
Future<String?> voeLink(String url, Map<String, String> headers) async {
  final page = await fetchText(url, headers: headers, timeout: const Duration(seconds: 8));
  var html = page;
  final next = RegExp(r'''window\.location\.href\s*=\s*['"](https?://[^'"]+)['"]''').firstMatch(page)?[1];
  if (next != null) {
    try {
      html = await fetchText(next, headers: headers, timeout: const Duration(seconds: 8));
    } catch (_) {}
  }
  return voeStream(html);
}

/// A language as a source writes it ('eng', 'German', 'рус'), in English words for the Audio
/// menu and the Sources tag. Null when it says nothing useful.
String? sourceLanguageName(String? raw) {
  final s = (raw ?? '').trim().toLowerCase();
  if (s.isEmpty || RegExp(r'multi|dual|und|unknown|original|default').hasMatch(s)) return null;
  const names = {
    'en': 'English', 'eng': 'English', 'english': 'English', 'hi': 'Hindi', 'hin': 'Hindi', 'hindi': 'Hindi', //
    'de': 'German', 'ger': 'German', 'deu': 'German', 'german': 'German', 'deutsch': 'German',
    'ru': 'Russian', 'rus': 'Russian', 'рус': 'Russian', 'russian': 'Russian', 'uk': 'Ukrainian', 'ukr': 'Ukrainian', 'укр': 'Ukrainian',
    'it': 'Italian', 'ita': 'Italian', 'italian': 'Italian', 'italiano': 'Italian', 'hu': 'Hungarian', 'hungarian': 'Hungarian',
    'fr': 'French', 'fre': 'French', 'french': 'French', 'es': 'Spanish', 'spa': 'Spanish', 'spanish': 'Spanish',
    'ja': 'Japanese', 'jpn': 'Japanese', 'japanese': 'Japanese', 'ta': 'Tamil', 'tamil': 'Tamil', 'te': 'Telugu', 'telugu': 'Telugu',
    'ko': 'Korean', 'korean': 'Korean', 'pt': 'Portuguese', 'portuguese': 'Portuguese', 'ar': 'Arabic', 'arabic': 'Arabic',
    'tr': 'Turkish', 'turkish': 'Turkish', 'pl': 'Polish', 'polish': 'Polish', 'zh': 'Chinese', 'chinese': 'Chinese',
  };
  for (final e in names.entries) {
    if (s == e.key || s.startsWith('${e.key} ') || s.startsWith('${e.key}-') || s.startsWith('${e.key}(')) return e.value;
  }
  return raw!.trim();
}

/// What a quality label says in VyseTV's words ('4K' → '2160p'). Null for a cam copy.
String? _fileQuality(String raw) {
  final s = raw.trim().toLowerCase().replaceAll(RegExp(r'p$'), '');
  if (s == '4k' || s == 'uhd' || s.contains('2160')) return '2160p';
  if (s == '1440' || s.contains('1080')) return '1080p';
  for (final q in const ['720', '480', '360']) {
    if (s.contains(q)) return '${q}p';
  }
  if (s == 'cam') return null;
  return 'Auto';
}

int? _bytes(String? size) {
  final m = RegExp(r'([\d.]+)\s*([kmgt])i?b', caseSensitive: false).firstMatch(size ?? '');
  if (m == null) return null;
  const unit = {'k': 1e3, 'm': 1e6, 'g': 1e9, 't': 1e12};
  return ((double.tryParse(m[1]!) ?? 0) * unit[m[2]!.toLowerCase()]!).round();
}

/// A file a source lists, before it's grouped into links.
class DlFile {
  const DlFile({required this.url, required this.quality, this.size, this.group = '', this.languages = const [], this.name = ''});
  final String url, quality, group, name;
  final String? size;
  final List<String> languages;
}

const fileOrder = ['2160p', '1080p', '720p', '480p', '360p', 'Auto'];

/// Files grouped into links the way the engine's file sources do: one link per [DlFile.group]
/// and language, and per size the smaller file (an HEVC one only when there's no other), leaving
/// out what streams at over 40 Mbit/s for [minutes] of film. The link starts on 1080p when it has
/// it (a 4K remux is tens of gigabytes); the Quality menu has the rest.
List<FoundStream> fileLinks(List<DlFile> files, {required String source, required int minutes, Map<String, String> headers = const {}}) {
  final seconds = minutes * 60;
  final groups = <String, Map<String, DlFile>>{};
  final langsOf = <String, List<String>>{};
  bool hevc(DlFile f) => RegExp(r'\b(?:hevc|[hx]\.?265)\b', caseSensitive: false).hasMatch(f.name);
  for (final f in files) {
    if (!f.url.startsWith('http')) continue;
    final q = _fileQuality(f.quality);
    if (q == null) continue;
    final b = _bytes(f.size);
    if (b != null && seconds > 0 && b * 8 / seconds > 40e6) continue;
    final key = '${f.group}|${f.languages.join('+')}';
    langsOf[key] = f.languages;
    final g = groups.putIfAbsent(key, () => {});
    final had = g[q];
    if (had == null) {
      g[q] = f;
    } else {
      final better = (hevc(f) ? 1 : 0) - (hevc(had) ? 1 : 0);
      if (better < 0 || (better == 0 && (_bytes(f.size) ?? 1 << 62) < (_bytes(had.size) ?? 1 << 62))) g[q] = f;
    }
  }
  final out = <FoundStream>[];
  for (final e in groups.entries) {
    final sizes = [for (final q in fileOrder) if (e.value[q] != null) (label: q, file: e.value[q]!)];
    if (sizes.isEmpty) continue;
    final start = sizes.where((s) => s.label == '1080p').firstOrNull ?? sizes.first;
    final group = e.key.split('|').first;
    final langs = langsOf[e.key]!;
    final name = group.isEmpty ? source : '$source $group';
    out.add(FoundStream(
      url: start.file.url,
      server: name,
      label: [name, if (start.file.size != null) start.file.size!].join(' · '),
      quality: start.label,
      type: 'mp4',
      headers: headers,
      audio: langs.length == 1 ? sourceLanguageName(langs.first) : null,
      qualities: sizes.length > 1 ? [for (final s in sizes) (label: s.label, url: s.file.url)] : const [],
    ));
  }
  return out;
}

Future<int> runtimeMinutes(FilmQuery q) async => (await getTmdbMetadata(q.id, q.isTv)).runtime;
