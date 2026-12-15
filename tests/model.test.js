// Tests for Model.js. Run: node tests/model.test.js
"use strict"
const fs = require("fs")
const path = require("path")
const vm = require("vm")
const assert = require("assert")

const source = fs.readFileSync(path.join(__dirname, "..", "Model.js"), "utf8").replace(/^\.pragma library\s*/, "")
const context = {}
vm.createContext(context)
vm.runInContext(source, context)
const { parseFile, view, add, remove, MAX_NOTES, MAX_LENGTH, MAX_FILE_CHARS } = context
// Values made inside the vm context have their own prototypes; compare as JSON.
const plain = (v) => JSON.parse(JSON.stringify(v))
const same = (actual, expected, message) => assert.deepStrictEqual(plain(actual), plain(expected), message)

const tests = {
  "only a JSON list is accepted; anything else is an error, never an empty list"() {
    for (const bad of ["{oops", "[1,", "{\"a\":1}", "\"str\"", "null", "42"]) {
      same(parseFile(bad), { ok: false, error: "invalid" }, bad)
    }
  },
  "blank text is an empty list"() {
    same(parseFile(""), { ok: true, entries: [] })
    same(parseFile("  \n"), { ok: true, entries: [] })
  },
  "an oversized file is refused"() {
    assert.strictEqual(parseFile("[" + " ".repeat(MAX_FILE_CHARS) + "]").error, "tooLarge")
  },
  "notes without ids get the same unique ids on every read"() {
    const legacy = [{ text: "a", time: 1 }, { text: "a", time: 1 }, { text: "b", time: 2 }]
    same(view(legacy), view(plain(legacy)))
    assert.strictEqual(new Set(view(legacy).map((n) => n.id)).size, 3)
  },
  "remove takes exactly the note with that id, even among duplicates"() {
    const legacy = [{ text: "a", time: 1 }, { text: "a", time: 1 }, { text: "b", time: 2 }]
    const ids = view(legacy).map((n) => n.id)
    same(view(remove(legacy, ids[1])).map((n) => n.id), [ids[0], ids[2]])
    assert.strictEqual(remove(legacy, "nope"), legacy)
  },
  "a stale list deletes the right note after another bar added one"() {
    let disk = add([], "first", 100, "id1").entries
    const stale = view(disk)
    disk = add(disk, "from another bar", 200, "id2").entries
    disk = remove(disk, stale[0].id)
    same(view(disk).map((n) => n.text), ["from another bar"])
  },
  "entries that can't be shown are written back exactly, in place"() {
    const mixed = [{ text: "  keep  ", time: "x", extra: 1 }, null, 7, { text: "" }, { text: "y".repeat(1500) }]
    const added = add(mixed, " new ", 5, "fixed")
    assert.ok(added.ok)
    same(added.entries.slice(1), mixed)
    same(added.entries[0], { id: "fixed", text: "new", time: 5 })
    assert.strictEqual(view(mixed).length, 2)
    assert.strictEqual(view(mixed)[1].text.length, MAX_LENGTH)
  },
  "a full list refuses a new note instead of dropping the oldest"() {
    const full = Array.from({ length: MAX_NOTES }, (_, i) => ({ text: "n" + i, time: i }))
    same(add(full, "more", 1), { ok: false, error: "full" })
  },
  "blank text is not added"() {
    same(add([], "   ", 1), { ok: false, error: "empty" })
  },
  "a new id never collides with an existing one"() {
    const r = add([{ id: "dup", text: "a" }], "b", 1, "dup")
    assert.notStrictEqual(r.entries[0].id, "dup")
    assert.strictEqual(new Set(view(r.entries).map((n) => n.id)).size, 2)
  },
  "markup-shaped text stays text, and unsafe ids are replaced"() {
    const n = view([{ id: "<img src=x>", text: "<img src=\"https://example.invalid/t\">", time: -1 }])[0]
    assert.ok(/^[A-Za-z0-9_-]+$/.test(n.id))
    assert.strictEqual(n.text, "<img src=\"https://example.invalid/t\">")
    assert.strictEqual(n.time, 0)
  },
}

let failed = 0
for (const [name, test] of Object.entries(tests)) {
  try { test(); console.log("ok   " + name) } catch (e) { failed++; console.log("FAIL " + name + "\n     " + e.message) }
}
if (failed) { console.log(failed + " failed"); process.exit(1) }
console.log("all " + Object.keys(tests).length + " passed")
