// Playback-only speech. The visible answer and the stored spoken text stay
// literal; this module only prepares what speechSynthesis will say.
//
// A technical token is spelled when it already looks like a sigla or a code:
// two to five capitals, a leading zero, or letters mixed with digits in any
// number of runs (S03, 77U, V3F16L).
// A hyphen, slash, or underscore does not make a token technical. Inside a
// token that already matched, those marks only separate the characters and
// are not spoken as their own word. Hearing a label spelled again and again
// tires the technician: it is spelled the first time it is heard, and after
// that it is said short, its digits as the number they write and its letters
// by name, without pauses. The device does not report voice gender,
// so the default voice is ranked by the names platforms give their voices.

export const QUESTION_PAUSE_MS = 450
export const VOICE_STORAGE_KEY = "danebo.spokenVoice"
export const SPOKEN_PREVIEW = "Danebo lee un código como LRD con esta voz. ¿Se entiende la pregunta?"

// Pilot feedback: the voice picked by default sounded robotic. Technicians
// get a woman's voice, a natural one when the device has it.
const NATURAL_VOICE = /natural|neural|online|premium|enhanced|mejorad|^google/i
const WOMAN_VOICE = /(?<!\p{L})(?:google español|paulina|m[oó]nica|marisol|ang[eé]lica|francisca|catalina|helena|laura|sabina|elvira|dalia|paloma|camila|lupe|isabela|salom[eé]|elena|ximena|andrea|samantha|google us english|aria|jenny)(?!\p{L})/iu
// Apple's Eloquence and novelty voices: synthetic by design.
const ROBOTIC_VOICE = /^(?:eddy|flo|grandma|grandpa|reed|rocko|sandy|shelley|albert|zarvox|trinoids|fred|organ)(?!\p{L})/iu

const TOKEN = /(?<![\p{L}\p{N}])(?:(?:[A-Za-z]+\d+|\d+[A-Za-z]+)[A-Za-z\d]*(?:\.\d+)?|0\d+|[A-Z]{2,5})(?![\p{L}\p{N}])/gu
const CONTINUATION = /^[-_/][A-Za-z]{2,5}(?![\p{L}\p{N}])/u
// Ordinary words that manuals print in capitals. They are not codes, and
// spelling them reads the letter W in DOWN as "uve doble".
const ORDINARY_CAPITALS = new Set([ "DOWN", "UP", "ON", "OFF", "OK" ])

const ES_LETTERS = {
  A: "a", B: "be", C: "ce", D: "de", E: "e", F: "efe", G: "ge", H: "hache",
  I: "i", J: "jota", K: "ka", L: "ele", M: "eme", N: "ene", Ñ: "eñe", O: "o",
  P: "pe", Q: "cu", R: "erre", S: "ese", T: "te", U: "u", V: "uve",
  W: "uve doble", X: "equis", Y: "i griega", Z: "zeta"
}
const EN_LETTERS = {
  A: "ay", B: "bee", C: "see", D: "dee", E: "ee", F: "ef", G: "jee", H: "aitch",
  I: "eye", J: "jay", K: "kay", L: "el", M: "em", N: "en", O: "oh", P: "pee",
  Q: "cue", R: "ar", S: "ess", T: "tee", U: "you", V: "vee", W: "double you",
  X: "ex", Y: "why", Z: "zee"
}
const ES_DIGITS = [ "cero", "uno", "dos", "tres", "cuatro", "cinco", "seis", "siete", "ocho", "nueve" ]
const EN_DIGITS = [ "zero", "one", "two", "three", "four", "five", "six", "seven", "eight", "nine" ]
// A measure is heard as a quantity. «24 VDC» read as a code is three
// spelled letters; a technician says «24 voltios de corriente continua».
// Symbols of the units a manual gives readings in, as they are written. A
// lone «A» or «W» after a number also names a floor, a terminal or a motor
// phase, so those two are left as written.
const UNITS = {
  V: [ "voltio", "voltios", "volt", "volts" ],
  VDC: [ "voltio de corriente continua", "voltios de corriente continua", "volt direct current", "volts direct current" ],
  VCC: [ "voltio de corriente continua", "voltios de corriente continua", "volt direct current", "volts direct current" ],
  VAC: [ "voltio de corriente alterna", "voltios de corriente alterna", "volt alternating current", "volts alternating current" ],
  VCA: [ "voltio de corriente alterna", "voltios de corriente alterna", "volt alternating current", "volts alternating current" ],
  mV: [ "milivoltio", "milivoltios", "millivolt", "millivolts" ],
  kV: [ "kilovoltio", "kilovoltios", "kilovolt", "kilovolts" ],
  mA: [ "miliamperio", "miliamperios", "milliamp", "milliamps" ],
  Hz: [ "hercio", "hercios", "hertz", "hertz" ],
  kHz: [ "kilohercio", "kilohercios", "kilohertz", "kilohertz" ],
  kW: [ "kilovatio", "kilovatios", "kilowatt", "kilowatts" ],
  "Ω": [ "ohmio", "ohmios", "ohm", "ohms" ],
  "kΩ": [ "kiloohmio", "kiloohmios", "kilohm", "kilohms" ],
  "MΩ": [ "megaohmio", "megaohmios", "megohm", "megohms" ],
  mm: [ "milímetro", "milímetros", "millimeter", "millimeters" ],
  cm: [ "centímetro", "centímetros", "centimeter", "centimeters" ],
  m: [ "metro", "metros", "meter", "meters" ],
  ms: [ "milisegundo", "milisegundos", "millisecond", "milliseconds" ],
  s: [ "segundo", "segundos", "second", "seconds" ],
  min: [ "minuto", "minutos", "minute", "minutes" ],
  rpm: [ "revolución por minuto", "revoluciones por minuto", "revolution per minute", "revolutions per minute" ],
  "m/s": [ "metro por segundo", "metros por segundo", "meter per second", "meters per second" ],
  kg: [ "kilo", "kilos", "kilogram", "kilograms" ],
  "°C": [ "grado Celsius", "grados Celsius", "degree Celsius", "degrees Celsius" ]
}
// Written both ways in manuals: «24 Vdc», «24 VDC».
const UNIT_SPELLINGS = { Vdc: "VDC", Vcc: "VCC", Vac: "VAC", Vca: "VCA", RPM: "rpm", HZ: "Hz" }
const UNIT_SYMBOLS = [ ...Object.keys(UNITS), ...Object.keys(UNIT_SPELLINGS) ].sort((a, b) => b.length - a.length)
const MEASURE = new RegExp(
  `(?<![\\p{L}\\p{N}.,])(\\d+(?:[.,]\\d+)?)[ \\t]?(${UNIT_SYMBOLS.map((unit) => unit.replace("/", "\\/")).join("|")})(?![\\p{L}\\p{N}/])`, "gu"
)

const SPANISH_REGIONS = {
  AR: "español de Argentina",
  BO: "español de Bolivia",
  CL: "español de Chile",
  CO: "español de Colombia",
  CR: "español de Costa Rica",
  CU: "español de Cuba",
  DO: "español de República Dominicana",
  EC: "español de Ecuador",
  ES: "español de España",
  GT: "español de Guatemala",
  HN: "español de Honduras",
  MX: "español de México",
  NI: "español de Nicaragua",
  PA: "español de Panamá",
  PE: "español de Perú",
  PR: "español de Puerto Rico",
  PY: "español de Paraguay",
  SV: "español de El Salvador",
  US: "español de Estados Unidos",
  UY: "español de Uruguay",
  VE: "español de Venezuela"
}

// heard: the labels already spelled to this listener (a Set the caller keeps
// for the case). Without it, only this text's own repeats are said short.
// The labels a text names, as playback keys them. The technician knows the
// ones they dictated and the case already showed the ones in its earlier
// answers: the caller adds them to the Set so the voice says them short.
export function spokenLabels(text, language) {
  const plain = measuresForSpeech(String(text || ""), primary(language) === "en")
  return labelSpans(plain).map(([ start, end ]) => plain.slice(start, end).toUpperCase())
}

export function playbackSegments(text, language, heard = null) {
  const spoken = tidy(spellForSpeech(String(text || ""), language, heard || new Set()))
  if (!spoken) return []

  const english = primary(language) === "en"
  const end = Math.max(spoken.lastIndexOf("?"), spoken.lastIndexOf("？"))
  if (end < 0 || spoken.slice(end + 1).trim()) return [ { role: "body", text: spoken } ]

  const mark = spoken.lastIndexOf("¿")
  let body = ""
  let ask = ""
  if (!english && mark >= 0 && mark <= end) {
    body = spoken.slice(0, mark).trim()
    ask = spoken.slice(mark, end + 1).trim()
  } else {
    const prior = Math.max(spoken.lastIndexOf(". "), spoken.lastIndexOf("! "), spoken.lastIndexOf("… "))
    if (prior >= 0 && prior < end) {
      body = spoken.slice(0, prior + 1).trim()
      ask = spoken.slice(prior + 1, end + 1).trim()
    } else {
      ask = spoken.slice(0, end + 1).trim()
    }
  }
  if (!ask) return [ { role: "body", text: spoken } ]
  if (!english && !ask.startsWith("¿")) ask = `¿${ask}`
  if (!/[?？]$/.test(ask)) ask = `${ask}?`

  const segments = []
  if (body) segments.push({ role: "body", text: body })
  segments.push({ role: "question", text: ask })
  return segments
}

export function voiceKey(voice) {
  if (!voice) return ""
  return voice.voiceURI || `${voice.name || ""}::${voice.lang || ""}`
}

// A Spanish answer is spoken only by a voice whose language is Spanish.
// Leaving the voice unset makes the phone use its default, often English.
export function matchesLanguage(voice, language) {
  return primary(voice?.lang) === primary(language)
}

export function voiceLanguageLabel(lang) {
  const code = primary(lang)
  const place = region(lang)
  if (code === "es") return SPANISH_REGIONS[place] || (place ? `español (${place})` : "español")
  if (code === "en") return place ? `inglés (${place})` : "inglés"
  return String(lang || "")
}

export function voicesForLanguage(voices, language) {
  const wanted = primary(language)
  return (voices || [])
    .filter((voice) => primary(voice.lang) === wanted)
    .sort((a, b) => rank(b, wanted) - rank(a, wanted) || String(a.name || "").localeCompare(String(b.name || ""), wanted))
}

// The saved voice wins when it is still installed. Otherwise the best ranked
// voice in the answer's language is the backup.
export function resolveVoice(voices, language, choice) {
  const wanted = primary(language)
  const pool = (voices || []).filter((voice) => primary(voice.lang) === wanted)
  const saved = choice && primary(choice.lang) === wanted
    ? pool.find((voice) => voiceKey(voice) === choice.voiceURI || (choice.name && voice.name === choice.name && voice.lang === choice.lang))
    : null
  if (saved) return { voice: saved, fallback: false }
  return { voice: preferVoice(pool, wanted), fallback: Boolean(choice) && primary(choice.lang) === wanted }
}

export function readVoiceChoice(storage) {
  if (!storage) return null
  try {
    const parsed = JSON.parse(storage.getItem(VOICE_STORAGE_KEY) || "null")
    if (!parsed || typeof parsed.voiceURI !== "string" || !parsed.voiceURI || typeof parsed.lang !== "string") return null
    return { voiceURI: parsed.voiceURI, name: typeof parsed.name === "string" ? parsed.name : "", lang: parsed.lang }
  } catch {
    return null
  }
}

export function writeVoiceChoice(storage, voice) {
  if (!storage || !voice) return false
  try {
    storage.setItem(VOICE_STORAGE_KEY, JSON.stringify({
      voiceURI: voiceKey(voice), name: voice.name || "", lang: voice.lang || ""
    }))
    return true
  } catch {
    return false
  }
}

function measuresForSpeech(text, english) {
  return text.replace(MEASURE, (_, amount, symbol) => {
    const names = UNITS[UNIT_SPELLINGS[symbol] || symbol]
    const one = amount === "1"
    return `${amount} ${names[(english ? 2 : 0) + (one ? 0 : 1)]}`
  })
}

function spellForSpeech(source, language, heard) {
  const english = primary(language) === "en"
  const text = measuresForSpeech(String(source || ""), english)
  let out = ""
  let cursor = 0
  for (const [ start, end ] of labelSpans(text)) {
    const token = text.slice(start, end)
    const label = token.toUpperCase()
    out += text.slice(cursor, start)
    out += ` ${heard.has(label) ? sayToken(token, english) : spellToken(token, english)} `
    heard.add(label)
    cursor = end
  }
  return out + text.slice(cursor)
}

// Where the text writes a label: a sigla or a code, with the short suffix a
// hyphen, slash or underscore joins to it.
function labelSpans(text) {
  const spans = []
  let cursor = 0
  for (const match of text.matchAll(TOKEN)) {
    if (match.index < cursor) continue
    let end = match.index + match[0].length
    let continuation = CONTINUATION.exec(text.slice(end))
    while (continuation) {
      end += continuation[0].length
      continuation = CONTINUATION.exec(text.slice(end))
    }
    cursor = end
    if (!ORDINARY_CAPITALS.has(text.slice(match.index, end))) spans.push([ match.index, end ])
  }
  return spans
}

function spellToken(token, english) {
  const letters = english ? EN_LETTERS : ES_LETTERS
  const digits = english ? EN_DIGITS : ES_DIGITS
  const names = []
  for (const ch of token) {
    if (ch >= "0" && ch <= "9") names.push(digits[Number(ch)])
    else if (ch === ".") names.push(english ? "point" : "punto")
    else {
      const name = letters[ch.toUpperCase()]
      if (name) names.push(name)
    }
  }
  return names.join(", ")
}

// A sigla with the shape of a word: it has a vowel, and no cluster of
// consonants a voice cannot say (KONE and LED, not LRD or SDI).
const WORD_SHAPE = /^(?=.*[AEIOU])(?![^AEIOU]{2})(?!.*[^AEIOU]{3})(?!.*[^AEIOU]{2}$)[A-Z]+$/i

// A label already heard. A run of digits is left for the voice to read as a
// number; one that starts with zero keeps each digit, or the zero is lost.
// A sigla with the shape of a word is said as that word.
function sayToken(token, english) {
  if (WORD_SHAPE.test(token)) return token[0] + token.slice(1).toLowerCase()

  const letters = english ? EN_LETTERS : ES_LETTERS
  const digits = english ? EN_DIGITS : ES_DIGITS
  const names = []
  let run = ""
  const number = () => {
    if (!run) return
    names.push(run.length > 1 && run.startsWith("0") ? [ ...run ].map((digit) => digits[Number(digit)]).join(" ") : run)
    run = ""
  }
  for (const ch of token) {
    if (ch >= "0" && ch <= "9") {
      run += ch
      continue
    }
    number()
    if (ch === ".") names.push(english ? "point" : "punto")
    else {
      const name = letters[ch.toUpperCase()]
      if (name) names.push(name)
    }
  }
  number()
  return names.join(" ")
}

function tidy(text) {
  return text.replace(/[ \t]{2,}/g, " ").replace(/[ \t]+([,.;:!?？])/g, "$1").replace(/([¿¡])[ \t]+/g, "$1").replace(/\s+/g, " ").trim()
}

function preferVoice(pool, language) {
  return [ ...pool ].sort((a, b) => rank(b, language) - rank(a, language))[0] || null
}

// Sounding like a person matters more than the accent, and the accent more
// than playing without network.
function rank(voice, language) {
  const name = String(voice.name || "")
  const robotic = ROBOTIC_VOICE.test(name) ? -32 : 0
  const woman = WOMAN_VOICE.test(name) ? 16 : 0
  const natural = NATURAL_VOICE.test(name) ? 8 : 0
  const chile = language === "es" && region(voice.lang) === "CL" ? 4 : 0
  return robotic + woman + natural + chile + (voice.localService ? 1 : 0)
}

function primary(lang) {
  return String(lang || "es").toLowerCase().split(/[-_]/)[0]
}

function region(lang) {
  return (String(lang || "").split(/[-_]/)[1] || "").toUpperCase()
}
