/// The Tattooin (tattooin.js) scraper, ported from the Vyla SDK by upstream VyseTV (1.1.0, batch 2).
library;

import 'dart:async';

import 'package:source_kit/source_kit.dart';

import '../html_text.dart';

Future<List<FoundStream>> tattooin(FilmQuery q) async {
  const base = 'https://tattooin.ru';
  const root = '$base/ftp/upload/';
  final videoExtRe = RegExp(r'\.(mkv|mp4|avi|m4v|ts|iso|m2ts)$', caseSensitive: false);
  final sampleRe = RegExp(r'(^|[._-])sample([._-]|$)', caseSensitive: false);
  try {
    final meta = await getTmdbMetadata(q.id, q.isTv);
    final title = meta.title;
    if (title.isEmpty) return const [];
    List<String> tok(String s) => Uri.decodeComponent(s).toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), ' ').trim().split(RegExp(r'\s+')).where((t) => t.isNotEmpty).toList();
    final titleTokens = tok(title);
    final rootHtml = await fetchText(root, timeout: const Duration(seconds: 8));
    final rootEntries = extractAnchors(rootHtml, root).where((a) => a.text != '..' && a.text != 'Parent Directory' && !a.href.contains('?') && a.href.length > root.length).toList();
    bool titleHit(String name) {
      final have = tok(name);
      if (have.length < titleTokens.length) return false;
      for (var i = 0; i <= have.length - titleTokens.length; i++) {
        if (titleTokens.indexed.every((e) => have[i + e.$1] == e.$2)) return true;
      }
      return false;
    }
    final hits = rootEntries.where((it) {
      if (!titleHit(it.text)) return false;
      final isDir = it.href.endsWith('/');
      if (!q.isTv) return true;
      return isDir || RegExp('s0*${q.season}', caseSensitive: false).hasMatch(it.text);
    }).toList();
    final out = <FoundStream>[];
    for (final h in hits) {
      List<({String url, String name})> files;
      if (h.href.endsWith('/')) {
        final dirHtml = await fetchText(h.href, timeout: const Duration(seconds: 8));
        files = extractAnchors(dirHtml, h.href).where((a) => !a.href.endsWith('/') && videoExtRe.hasMatch(a.text) && !sampleRe.hasMatch(a.text)).map((a) => (url: a.href, name: a.text)).toList();
      } else {
        files = videoExtRe.hasMatch(h.text) && !sampleRe.hasMatch(h.text) ? [(url: h.href, name: h.text)] : [];
      }
      for (final f in files) {
        if (q.hasEpisode && !RegExp('(?:s0*${q.season}[\\s._-]*e0*${q.episode}|0*${q.season}x0*${q.episode})', caseSensitive: false).hasMatch(f.name)) continue;
        final qm = RegExp(r'\b(\d{3,4})p\b', caseSensitive: false).firstMatch(f.name);
        out.add(FoundStream(url: f.url, server: 'Tattooin', quality: qm != null ? '${qm[1]}p' : 'Auto', type: 'mp4', headers: const {}));
      }
    }
    return out;
  } catch (_) {
    return const [];
  }
}
