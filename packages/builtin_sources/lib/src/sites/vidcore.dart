/// The VidCore (vidcore.js) and VidUp (vidup.js) scrapers, ported from the Vyla SDK.
library;

import 'dart:async';

import 'package:source_kit/source_kit.dart';

import '../sdk.dart';

/// vidcore.js / vidfast.js / vidup.js
Future<List<FoundStream>> vidcore(FilmQuery q) => scrapeVidcoreFamily(q, baseUrl: 'https://vidcore.io', apiName: 'vidcore', serverLabel: 'VidCore');

Future<List<FoundStream>> vidup(FilmQuery q) => scrapeVidcoreFamily(q, baseUrl: 'https://vidup.to', apiName: 'vidup', serverLabel: 'VidUp');
