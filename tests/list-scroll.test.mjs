import assert from "node:assert/strict"
import fs from "node:fs"
import test from "node:test"
import { fileURLToPath } from "node:url"

const modelPath = fileURLToPath(new URL("../Model.js", import.meta.url))
const source = fs.readFileSync(modelPath, "utf8").replace(/^\.pragma library\r?\n/, "")
const model = new Function(`${source}\nreturn { listRoom, listContentHeight, listViewport };`)()

const row = 48
const rowGap = 4
const columnGap = 10
const inner = 492
const chrome = [28, 22, 22]

test("a short app list keeps its own height", () => {
  const content = model.listContentHeight(2, row, rowGap)
  const room = model.listRoom(inner, chrome, columnGap, true)
  assert.equal(content, 100)
  assert.equal(room, 390)
  assert.equal(model.listViewport(content, room), content)
})

test("a long app list stops at the room left above the switches", () => {
  const content = model.listContentHeight(12, row, rowGap)
  const room = model.listRoom(inner, chrome, columnGap, true)
  const view = model.listViewport(content, room)
  assert.equal(content, 620)
  assert.ok(content > room)
  assert.equal(view, room)
  assert.equal(view + chrome[0] + chrome[1] + chrome[2] + (3 * columnGap), inner)
})

test("no room and no rows produce an empty viewport", () => {
  assert.equal(model.listContentHeight(0, row, rowGap), 0)
  assert.equal(model.listContentHeight(4, 0, rowGap), 0)
  assert.equal(model.listViewport(200, 0), 0)
  assert.equal(model.listViewport(0, 200), 0)
  assert.equal(model.listViewport(-1, 40), 0)
  assert.equal(model.listRoom(100, [90, 40], columnGap, true), 0)
})

test("a hidden chrome row does not take a gap", () => {
  assert.equal(model.listRoom(200, [0, 28], columnGap, false), 172)
  assert.equal(model.listContentHeight(1, row, rowGap), row)
})

// The card height is the column's implicitHeight. A chrome row counts only
// when it sets implicitHeight; chromeHeights already reads that (or height)
// and listRoom spends it, plus one gap, so a long list stays inside the card.
test("the hidden row contributes through implicitHeight and a long list makes room for it", () => {
  const panelPath = fileURLToPath(new URL("../Panel.qml", import.meta.url))
  const panel = fs.readFileSync(panelPath, "utf8")
  const hidden = itemBlock(panel, "hiddenRow")
  assert.match(hidden, /implicitHeight:\s*Style\.space\(28\)/)
  assert.match(hidden, /height:\s*implicitHeight/)
  assert.match(panel, /readonly property real cardH:[\s\S]*?body\.implicitHeight/)

  const hiddenRow = 28
  const withHidden = chrome.concat(hiddenRow)
  const before = model.listRoom(inner, chrome, columnGap, true)
  const room = model.listRoom(inner, withHidden, columnGap, true)
  assert.equal(before - room, hiddenRow + columnGap)

  const content = model.listContentHeight(12, row, rowGap)
  const view = model.listViewport(content, room)
  assert.equal(view, room)
  const chromeSum = withHidden.reduce((sum, height) => sum + height, 0)
  assert.equal(view + chromeSum + (withHidden.length * columnGap), inner)
})

test("notes, dialogs, and the list frame already contribute their implicit height", () => {
  const panelPath = fileURLToPath(new URL("../Panel.qml", import.meta.url))
  const panel = fs.readFileSync(panelPath, "utf8")
  const header = itemBlock(panel, "headerRow")
  assert.match(header, /implicitHeight:\s*height/)
  const list = itemBlock(panel, "listFrame")
  assert.match(list, /implicitHeight:\s*height/)
  for (const id of ["fuseNote", "pythonNote", "squashfsNote", "emptyNote", "hiddenEmpty", "confirmCol", "removeCol", "unlistCol", "statusText"]) {
    const block = itemBlock(panel, id)
    assert.doesNotMatch(block, /\n[ \t]*height:/, id)
  }
})

function itemBlock(source, id) {
  const marker = `id: ${id}`
  const start = source.indexOf(marker)
  assert.notEqual(start, -1, id)
  const open = source.lastIndexOf("{", start)
  let depth = 0
  for (let i = open; i < source.length; i++) {
    const ch = source[i]
    if (ch === "{") depth += 1
    else if (ch === "}") {
      depth -= 1
      if (depth === 0) return source.slice(open, i + 1)
    }
  }
  throw new Error(`unclosed ${id}`)
}
