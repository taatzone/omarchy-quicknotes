.pragma library

// Notes are stored as JSON, newest first:
//   [{ "id": "m4x1k2-7f3a9c", "text": "...", "time": 1734280000000 }, ...]
//
// The file can be edited by hand, so it is read strictly and changed
// conservatively:
// - Anything that is not a JSON list (a typo, a truncated file, the wrong
//   file) is an error, never an empty list: the caller leaves the file alone.
// - Changes are made to the entries as read, and every entry a change doesn't
//   touch is written back exactly as it was, including ones that can't be
//   shown (no text, unknown fields, overlong text). Displaying is bounded;
//   saving never drops anything.
// - Each note has a stable id, so a delete names the note itself rather than
//   a row position that another bar may already have shifted.

var MAX_NOTES = 200
var MAX_LENGTH = 1000
var MAX_FILE_CHARS = 1000000
var ID_PATTERN = /^[A-Za-z0-9_-]{1,64}$/

// A small, stable string hash (FNV-1a, 32-bit) for ids of notes written
// without one: every bar derives the same id from the same note.
function hash(s) {
  var h = 0x811c9dc5
  for (var i = 0; i < s.length; i++) {
    h ^= s.charCodeAt(i)
    h = Math.imul(h, 0x01000193) >>> 0
  }
  return h.toString(36)
}

function newId(now, random) {
  var r = Math.floor((random === undefined ? Math.random() : random) * 0x7fffffff)
  return Math.max(0, Math.floor(now)).toString(36) + "-" + r.toString(36)
}

// Reads the file's text. Returns { ok: true, entries } or { ok: false, error }
// with error "invalid" (not a JSON list) or "tooLarge". Blank text is an empty
// list: an empty file holds no notes, so nothing can be lost by adding one.
function parseFile(raw) {
  var text = raw === undefined || raw === null ? "" : String(raw)
  if (text.length > MAX_FILE_CHARS) return { ok: false, error: "tooLarge" }
  if (text.trim() === "") return { ok: true, entries: [] }
  var data
  try { data = JSON.parse(text) } catch (e) { return { ok: false, error: "invalid" } }
  if (!Array.isArray(data)) return { ok: false, error: "invalid" }
  return { ok: true, entries: data }
}

// The note an entry shows as, or null for one that can't be shown.
function noteOf(entry) {
  if (!entry || typeof entry !== "object" || typeof entry.text !== "string") return null
  var text = entry.text.trim().slice(0, MAX_LENGTH)
  if (text === "") return null
  var time = Number(entry.time)
  if (!isFinite(time) || time < 0) time = 0
  return { text: text, time: time }
}

// The id of every entry, in order (null for one that can't be shown). Ids are
// unique: a repeat gets a suffix numbered by its occurrence, the same in
// every bar reading the same file.
function idsOf(entries) {
  var ids = []
  var seen = {}
  for (var i = 0; i < entries.length; i++) {
    var note = noteOf(entries[i])
    if (!note) { ids.push(null); continue }
    var raw = entries[i].id
    var id = typeof raw === "string" && ID_PATTERN.test(raw) ? raw : "h" + hash(note.time + "\n" + note.text)
    var base = id
    for (var k = 2; Object.prototype.hasOwnProperty.call(seen, id); k++) id = base.slice(0, 60) + "-" + k
    seen[id] = true
    ids.push(id)
  }
  return ids
}

// The notes to show: [{ id, text, time }], at most MAX_NOTES.
function view(entries) {
  var ids = idsOf(entries)
  var notes = []
  for (var i = 0; i < entries.length && notes.length < MAX_NOTES; i++) {
    if (ids[i] === null) continue
    var note = noteOf(entries[i])
    notes.push({ id: ids[i], text: note.text, time: note.time })
  }
  return notes
}

function countNotes(entries) {
  var n = 0
  for (var i = 0; i < entries.length; i++) if (noteOf(entries[i])) n++
  return n
}

// Adds a note at the top. Returns { ok: true, entries } or { ok: false,
// error } with error "empty" (nothing to add) or "full" (MAX_NOTES already
// kept; adding never drops an older note to make room).
function add(entries, text, now, id) {
  var clean = String(text === undefined || text === null ? "" : text).trim().slice(0, MAX_LENGTH)
  if (clean === "") return { ok: false, error: "empty" }
  if (countNotes(entries) >= MAX_NOTES) return { ok: false, error: "full" }
  var taken = {}
  var ids = idsOf(entries)
  for (var i = 0; i < ids.length; i++) if (ids[i] !== null) taken[ids[i]] = true
  var fresh = id || newId(now)
  while (Object.prototype.hasOwnProperty.call(taken, fresh)) fresh = newId(now)
  return { ok: true, entries: [{ id: fresh, text: clean, time: now }].concat(entries) }
}

// Removes the note with this id. Returns the entries unchanged (the same
// array) when no note has it, e.g. one already deleted from another bar.
function remove(entries, id) {
  var ids = idsOf(entries)
  for (var i = 0; i < ids.length; i++) {
    if (ids[i] !== null && ids[i] === id) return entries.slice(0, i).concat(entries.slice(i + 1))
  }
  return entries
}

function serialise(entries) {
  return JSON.stringify(entries, null, 2) + "\n"
}
