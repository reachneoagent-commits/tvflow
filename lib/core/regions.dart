/// Works out which language or country a provider category belongs to, from the way playlists
/// name them ("US | News", "|FR| Cinéma", "[DE] Sport", "SPANISH MOVIES"). The list a viewer
/// picks from is whatever turns up in their own playlist.
library;

/// Category names that say nothing about language.
const otherRegion = 'Other';

/// Full words: safe to recognise anywhere in a name.
const _words = <String, String>{
  'english': 'English', 'spanish': 'Spanish', 'espanol': 'Spanish', 'español': 'Spanish',
  'french': 'French', 'francais': 'French', 'français': 'French', 'france': 'French',
  'german': 'German', 'germany': 'German', 'deutsch': 'German', 'deutschland': 'German',
  'italian': 'Italian', 'italy': 'Italian', 'italia': 'Italian',
  'portuguese': 'Portuguese', 'portugal': 'Portuguese', 'brazil': 'Brazil', 'brasil': 'Brazil',
  'dutch': 'Dutch', 'netherlands': 'Dutch', 'nederland': 'Dutch',
  'arabic': 'Arabic', 'arab': 'Arabic', 'turkish': 'Turkish', 'turkey': 'Turkish', 'turkiye': 'Turkish',
  'polish': 'Polish', 'poland': 'Polish', 'romanian': 'Romanian', 'romania': 'Romanian',
  'russian': 'Russian', 'russia': 'Russian', 'ukraine': 'Ukraine', 'ukrainian': 'Ukraine',
  'greek': 'Greek', 'greece': 'Greek', 'albanian': 'Albanian', 'albania': 'Albanian',
  'bulgarian': 'Bulgarian', 'bulgaria': 'Bulgarian', 'hungarian': 'Hungarian', 'hungary': 'Hungarian',
  'czech': 'Czech', 'slovakia': 'Slovak', 'croatia': 'Croatian', 'serbia': 'Serbian',
  'swedish': 'Swedish', 'sweden': 'Swedish', 'norwegian': 'Norwegian', 'norway': 'Norwegian',
  'danish': 'Danish', 'denmark': 'Danish', 'finnish': 'Finnish', 'finland': 'Finnish',
  'belgium': 'Belgium', 'switzerland': 'Switzerland', 'austria': 'Austria', 'ireland': 'Ireland',
  'canada': 'Canada', 'australia': 'Australia', 'usa': 'United States',
  'mexico': 'Mexico', 'argentina': 'Argentina', 'colombia': 'Colombia', 'chile': 'Chile', 'peru': 'Peru',
  'latino': 'Latin America', 'latin': 'Latin America', 'latam': 'Latin America',
  'hindi': 'India', 'india': 'India', 'indian': 'India', 'tamil': 'Tamil', 'telugu': 'Telugu',
  'punjabi': 'Punjabi', 'malayalam': 'Malayalam', 'bangla': 'Bangla', 'bengali': 'Bangla',
  'pakistan': 'Pakistan', 'pakistani': 'Pakistan', 'urdu': 'Pakistan', 'afghanistan': 'Afghanistan',
  'persian': 'Persian', 'farsi': 'Persian', 'iran': 'Persian', 'kurdish': 'Kurdish', 'kurd': 'Kurdish',
  'hebrew': 'Hebrew', 'israel': 'Hebrew', 'armenia': 'Armenian', 'armenian': 'Armenian',
  'chinese': 'Chinese', 'china': 'Chinese', 'japanese': 'Japanese', 'japan': 'Japanese',
  'korean': 'Korean', 'korea': 'Korean', 'filipino': 'Filipino', 'philippines': 'Filipino',
  'thai': 'Thai', 'thailand': 'Thai', 'vietnam': 'Vietnamese', 'vietnamese': 'Vietnamese',
  'indonesia': 'Indonesian', 'malaysia': 'Malaysian', 'africa': 'Africa', 'african': 'Africa',
};

/// Short codes: only trusted as a prefix.
const _codes = <String, String>{
  'en': 'English', 'eng': 'English', 'us': 'United States', 'uk': 'United Kingdom', 'gb': 'United Kingdom',
  'ca': 'Canada', 'can': 'Canada', 'au': 'Australia', 'aus': 'Australia', 'nz': 'New Zealand', 'ie': 'Ireland',
  'es': 'Spain', 'esp': 'Spain', 'spa': 'Spanish', 'mx': 'Mexico', 'mex': 'Mexico', 'lat': 'Latin America',
  'fr': 'French', 'fra': 'French', 'de': 'German', 'ger': 'German', 'deu': 'German', 'it': 'Italian', 'ita': 'Italian',
  'pt': 'Portuguese', 'por': 'Portuguese', 'br': 'Brazil', 'bra': 'Brazil', 'nl': 'Dutch', 'ned': 'Dutch',
  'be': 'Belgium', 'ch': 'Switzerland', 'at': 'Austria', 'se': 'Swedish', 'swe': 'Swedish', 'no': 'Norwegian',
  'nor': 'Norwegian', 'dk': 'Danish', 'den': 'Danish', 'fi': 'Finnish', 'fin': 'Finnish',
  'pl': 'Polish', 'pol': 'Polish', 'ro': 'Romanian', 'rou': 'Romanian', 'ru': 'Russian', 'rus': 'Russian',
  'ua': 'Ukraine', 'tr': 'Turkish', 'tur': 'Turkish', 'gr': 'Greek', 'gre': 'Greek', 'al': 'Albanian', 'alb': 'Albanian',
  'bg': 'Bulgarian', 'hu': 'Hungarian', 'cz': 'Czech', 'sk': 'Slovak', 'hr': 'Croatian', 'rs': 'Serbian',
  'srb': 'Serbian', 'si': 'Slovenian', 'mk': 'Macedonian', 'yu': 'Ex-Yugoslavia', 'exyu': 'Ex-Yugoslavia',
  'ex': 'Ex-Yugoslavia', 'ar': 'Arabic', 'ara': 'Arabic', 'arg': 'Argentina', 'in': 'India', 'ind': 'India',
  'pk': 'Pakistan', 'pak': 'Pakistan', 'bd': 'Bangla', 'af': 'Afghanistan', 'ir': 'Persian', 'il': 'Hebrew',
  'cn': 'Chinese', 'jp': 'Japanese', 'kr': 'Korean', 'ph': 'Filipino', 'th': 'Thai', 'vn': 'Vietnamese',
  'za': 'South Africa',
};

/// Two-letter codes that are also everyday words, so need a separator after them.
const _ambiguous = {'in', 'it', 'at', 'be', 'no', 'ex', 'can', 'por', 'den', 'lat', 'spa'};

final _separators = RegExp(r'[|:\[\]\(\)\{\}┃│▎▌¦•»«–—\-_/★☆✦◉●]+');
final _spaces = RegExp(r'\s+');

/// The language or country named by a category, or null when its name does not say.
String? regionOfName(String name) {
  final parts = [for (final p in name.split(_separators)) if (p.trim().isNotEmpty) p.trim()];
  if (parts.isEmpty) return null;
  final prefixed = parts.length > 1 || _separators.hasMatch(name);
  for (var i = 0; i < parts.length && i < 2; i++) {
    final words = parts[i].split(_spaces);
    final first = words.first.toLowerCase();
    final code = _codes[first];
    if (code != null) {
      if (words.length == 1 && prefixed) return code;
      // "US NEWS": a code written in capitals at the very start.
      if (i == 0 && words.length > 1 && !_ambiguous.contains(first) && words.first == words.first.toUpperCase()) {
        return code;
      }
    }
    final word = _words[first];
    if (word != null) return word;
  }
  for (final w in name.toLowerCase().split(RegExp(r'[^\p{L}]+', unicode: true))) {
    final word = _words[w];
    if (word != null) return word;
  }
  return null;
}

/// As [regionOfName], falling back to the prefix most of the category's titles carry
/// ("EN - Title" inside a category simply called "Action").
String regionOf(String name, Map<String, int> titleCodes, int titles) {
  final named = regionOfName(name);
  if (named != null) return named;
  for (final e in titleCodes.entries) {
    final r = _codes[e.key.toLowerCase()];
    if (r != null && e.value * 10 >= titles * 7) return r;
  }
  return otherRegion;
}
