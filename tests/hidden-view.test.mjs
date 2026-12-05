import assert from "node:assert/strict"
import fs from "node:fs"
import test from "node:test"
import { fileURLToPath } from "node:url"

const modelPath = fileURLToPath(new URL("../Model.js", import.meta.url))
const source = fs.readFileSync(modelPath, "utf8").replace(/^\.pragma library\r?\n/, "")
const model = new Function(
  `${source}\nreturn { hiddenToggleMode, hiddenButtonLabel, escapeMode, installCommand };`
)()

const digest = "0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef"

test("the hidden button toggles between the two lists", () => {
  assert.equal(model.hiddenToggleMode("list"), "hidden")
  assert.equal(model.hiddenToggleMode("hidden"), "list")
  assert.equal(model.hiddenToggleMode("confirm"), "hidden")
  assert.equal(model.hiddenButtonLabel("list"), "Hidden")
  assert.equal(model.hiddenButtonLabel("hidden"), "Back")
  assert.equal(model.hiddenButtonLabel("confirm"), "Hidden")
})

test("escape closes the main list, leaves hidden, and returns a confirm to its list", () => {
  assert.equal(model.escapeMode("list", "list"), "close")
  assert.equal(model.escapeMode("hidden", "hidden"), "list")
  assert.equal(model.escapeMode("confirm", "hidden"), "hidden")
  assert.equal(model.escapeMode("confirm", "list"), "list")
  assert.equal(model.escapeMode("remove", "hidden"), "hidden")
  assert.equal(model.escapeMode("unlist", "list"), "list")
})

test("install pins a displayed digest after replace and before the path", () => {
  assert.deepEqual(
    model.installCommand("/bin/install", "/tmp/Foo.AppImage", true, digest),
    ["/bin/install", "--replace", "--sha256=" + digest, "/tmp/Foo.AppImage"]
  )
  assert.deepEqual(
    model.installCommand("/bin/install", "/tmp/Foo.AppImage", false, digest),
    ["/bin/install", "--sha256=" + digest, "/tmp/Foo.AppImage"]
  )
})

test("install does not pin a missing, short, or uppercase digest", () => {
  assert.deepEqual(
    model.installCommand("/bin/install", "/tmp/Foo.AppImage", false, ""),
    ["/bin/install", "/tmp/Foo.AppImage"]
  )
  assert.deepEqual(
    model.installCommand("/bin/install", "/tmp/Foo.AppImage", true, "abc"),
    ["/bin/install", "--replace", "/tmp/Foo.AppImage"]
  )
  assert.deepEqual(
    model.installCommand("/bin/install", "/tmp/Foo.AppImage", false, digest.toUpperCase()),
    ["/bin/install", "/tmp/Foo.AppImage"]
  )
  assert.deepEqual(
    model.installCommand("/bin/install", "/tmp/Foo.AppImage", false, digest + "\n"),
    ["/bin/install", "/tmp/Foo.AppImage"]
  )
})
