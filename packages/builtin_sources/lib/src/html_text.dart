/// Small HTML helpers shared by the HTML-scraping sources of upstream's Vyla SDK batch 2
/// (FusionMovies, 4KHDHub, Tattooin).
library;

// ignore_for_file: unnecessary_string_interpolations (kept as upstream wrote it)

String stripTags(String html) => html.replaceAll(RegExp(r'<[^>]*>'), '').trim();

String decodeHtml(String text) => text
    .replaceAll('&amp;', '&')
    .replaceAll('&lt;', '<')
    .replaceAll('&gt;', '>')
    .replaceAll('&quot;', '"')
    .replaceAll('&#039;', "'")
    .replaceAll('&#39;', "'")
    .replaceAll('&nbsp;', ' ');

List<({String href, String text})> extractAnchors(String html, [String? baseUrl]) {
  final out = <({String href, String text})>[];
  for (final m in RegExp(r'<a\b([^>]*)>([\s\S]*?)</a>', caseSensitive: false).allMatches(html)) {
    final attrs = m[1]!;
    final inner = m[2]!;
    final hrefM = RegExp(r'''href\s*=\s*(?:"([^"]*)"|'([^']*)')''', caseSensitive: false).firstMatch(attrs);
    var href = hrefM != null ? decodeHtml(hrefM[1] ?? hrefM[2] ?? '') : '';
    if (href.isEmpty) continue;
    if (!href.startsWith('http') && baseUrl != null) {
      if (href.startsWith('/')) {
        final origin = RegExp(r'^(https?://[^/]+)').firstMatch(baseUrl);
        href = '${origin?[1] ?? ''}$href';
      } else {
        final base = baseUrl.endsWith('/') ? baseUrl : '${baseUrl.substring(0, baseUrl.lastIndexOf('/') + 1)}';
        href = '$base$href';
      }
    }
    out.add((href: href, text: stripTags(inner).trim()));
  }
  return out;
}
