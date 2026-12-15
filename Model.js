.pragma library

// Notes are stored as JSON: [{ "text": "...", "time": 1734280000000 }, ...],
// newest first. Everything read back is bounded and validated, since the
// file can be edited by hand.

var MAX_NOTES = 200
var MAX_LENGTH = 1000

function parse(raw) {
  var data
  try { data = JSON.parse(raw || "[]") } catch (e) { return [] }
  if (!Array.isArray(data)) return []
  var notes = []
  for (var i = 0; i < data.length && notes.length < MAX_NOTES; i++) {
    var n = data[i]
    if (!n || typeof n.text !== "string") continue
    var text = n.text.trim().slice(0, MAX_LENGTH)
    if (text === "") continue
    var time = Number(n.time)
    if (!isFinite(time) || time < 0) time = 0
    notes.push({ text: text, time: time })
  }
  return notes
}

function serialise(notes) {
  return JSON.stringify(notes, null, 2) + "\n"
}

function add(notes, text, now) {
  var clean = String(text || "").trim().slice(0, MAX_LENGTH)
  if (clean === "") return notes
  return [{ text: clean, time: now }].concat(notes).slice(0, MAX_NOTES)
}

function remove(notes, index) {
  if (index < 0 || index >= notes.length) return notes
  return notes.slice(0, index).concat(notes.slice(index + 1))
}
