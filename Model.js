.pragma library

// Notes are stored as JSON, newest first:
//   [{ "id": "m4x1k2-7f3a9c", "text": "...", "time": 1734280000000 }, ...]
// Everything read back is bounded and validated, since the file can be edited
// by hand. Each note carries a stable id, so a delete names the note itself
// rather than a row position that another bar may already have shifted.

var MAX_NOTES = 200
var MAX_LENGTH = 1000
var ID_PATTERN = /^[A-Za-z0-9_-]{1,64}$/

// A small, stable string hash (FNV-1a, 32-bit) for ids of notes written
// without one, e.g. by hand: every bar derives the same id from the same note.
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

function parse(raw) {
  var data
  try { data = JSON.parse(raw || "[]") } catch (e) { return [] }
  if (!Array.isArray(data)) return []
  var notes = []
  var seen = {}
  for (var i = 0; i < data.length && notes.length < MAX_NOTES; i++) {
    var n = data[i]
    if (!n || typeof n.text !== "string") continue
    var text = n.text.trim().slice(0, MAX_LENGTH)
    if (text === "") continue
    var time = Number(n.time)
    if (!isFinite(time) || time < 0) time = 0
    var id = typeof n.id === "string" && ID_PATTERN.test(n.id) ? n.id : "h" + hash(time + "\n" + text)
    // Keep ids unique; a repeat gets a suffix numbered by its occurrence,
    // which is the same in every bar reading the same file.
    var base = id
    for (var k = 2; Object.prototype.hasOwnProperty.call(seen, id); k++) id = base.slice(0, 60) + "-" + k
    seen[id] = true
    notes.push({ id: id, text: text, time: time })
  }
  return notes
}

function serialise(notes) {
  return JSON.stringify(notes, null, 2) + "\n"
}

function add(notes, text, now, id) {
  var clean = String(text || "").trim().slice(0, MAX_LENGTH)
  if (clean === "") return notes
  return [{ id: id || newId(now), text: clean, time: now }].concat(notes).slice(0, MAX_NOTES)
}

function remove(notes, id) {
  for (var i = 0; i < notes.length; i++) {
    if (notes[i].id === id) return notes.slice(0, i).concat(notes.slice(i + 1))
  }
  return notes
}
