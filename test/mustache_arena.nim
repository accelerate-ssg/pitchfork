# Mustache against an arena context store
# =======================================
# mustache_spec checks that the output matches a JSON render. These check
# what the arena recorded: enough that a page is rendered again when
# something it shows changes, and no more than that.

import std/[json, sets, tables, unittest]
import arena_context_store
import ../src/pitchfork/mustache_lib

const
  reader = 1'u32
  writer = 2'u32

type Fixture = object
  arena: Arena
  root: NodeId

proc fixture(data: JsonNode): Fixture =
  result.arena = initArena()
  result.root = result.arena.fromJson(data)

proc show(f: var Fixture, templ: string,
          overlays = initTable[string, VMValue](),
          partials = initTable[string, string]()): string =
  f.arena.pushConsumer(reader)
  result = render(templ, f.arena, f.root, overlays, partials)
  f.arena.popConsumer()

proc at(f: Fixture, path: varargs[string]): NodeId =
  result = f.root
  for key in path:
    result = if f.arena.kind(result) == nkArray: f.arena.arrGet(result, key[0].ord - '0'.ord)
             else: f.arena.objGet(result, key)

proc stale(f: var Fixture, path: openArray[string], key: string, value: JsonNode): bool =
  ## Does writing `key` of the object at `path` invalidate the reader?
  let target = f.at(path)
  f.arena.clearTracking(writer)
  let node = f.arena.fromJson(value)
  f.arena.pushConsumer(writer)
  f.arena.objSet(target, key, node)
  f.arena.popConsumer()
  reader in f.arena.invalidatedBy(writer)

let data = %*{
  "site": {"name": "A", "url": "u"},
  "posts": [{"title": "one", "body": "b1", "tags": ["x"]},
            {"title": "two", "body": "b2", "tags": []}],
  "empty": {}, "none": []}

suite "what a Mustache render reads":
  setup:
    var f = fixture(data)

  test "a variable reads its own value":
    check f.show("{{site.name}}") == "A"
    check not f.stale(["site"], "url", %"v")
    check f.stale(["site"], "name", %"B")

  test "a section reads the fields it shows":
    check f.show("{{#posts}}{{title}},{{/posts}}") == "one,two,"
    check not f.stale(["posts", "0"], "body", %"changed")
    check not f.stale(["site"], "name", %"B")
    check f.stale(["posts", "1"], "title", %"changed")

  test "an inverted section reads only whether there is anything":
    check f.show("{{^posts}}none{{/posts}}{{^none}}empty{{/none}}") == "empty"
    check not f.stale(["posts", "0"], "title", %"changed")
    check f.stale([], "posts", %*[])

  test "a longer list reaches a section over it":
    check f.show("{{#none}}x{{/none}}") == ""
    f.arena.pushConsumer(writer)
    f.arena.arrPush(f.at("none"), f.arena.newStr("new"))
    f.arena.popConsumer()
    check reader in f.arena.invalidatedBy(writer)

  test "an object section pushes the object, read by field":
    check f.show("{{#site}}{{name}}{{/site}}{{#empty}}x{{/empty}}") == "A"
    check not f.stale(["site"], "url", %"v")
    check f.stale(["site"], "name", %"B")

  test "a missing name is read as missing":
    check f.show("[{{missing}}]") == "[]"
    check f.stale([], "missing", %"here")

  test "a name found further out would be shadowed further in":
    check f.show("{{#posts}}{{site.name}}{{/posts}}") == "AA"
    check f.stale(["posts", "0"], "site", %*{"name": "C"})

  test "a partial reads for the page that includes it":
    check f.show("{{#posts}}{{>row}}{{/posts}}",
                 partials = {"row": "{{title}};"}.toTable) == "one;two;"
    check not f.stale(["posts", "0"], "body", %"changed")
    check f.stale(["posts", "0"], "title", %"changed")

  test "a numeric segment reads one element":
    check f.show("{{posts.1.title}}{{posts.9.title}}") == "two"

  test "overlays shadow the root, lazy or not":
    f = fixture(%*{"item": "root", "posts": data["posts"]})
    let overlays = {
      "item": wrap_arena_node(f.arena, f.at("posts", "0")),
      "page": VMValue(kind: vmNull)}.toTable
    check f.show("{{#posts}}{{item.title}}{{/posts}}", overlays) == "oneone"
    f.arena.clearTracking(reader)
    check f.show("{{item.title}}|{{#item}}{{title}}{{#tags}}{{.}}{{/tags}}{{/item}}|{{#page}}x{{/page}}", overlays) ==
      "one|onex|"
    check not f.stale(["posts", "0"], "body", %"changed")
    check f.stale(["posts", "0"], "title", %"changed")

  test "a group of lazy elements stays lazy through a section":
    var group = VMValue(kind: vmArray)
    for i in ["0", "1"]: group.arrayVal.add wrap_arena_node(f.arena, f.at("posts", i))
    let overlays = {"items": group}.toTable
    check f.show("{{#items}}{{title}}{{/items}}{{^items}}none{{/items}}", overlays) == "onetwo"
    check not f.stale(["posts", "0"], "body", %"changed")
    check f.stale(["posts", "1"], "title", %"changed")

  test "an object that loses everything empties its section":
    check f.show("{{#site}}x{{/site}}") == "x"
    f.arena.clearTracking(writer)
    f.arena.pushConsumer(writer)
    for key in ["name", "url"]: discard f.arena.objDelete(f.at("site"), key)
    f.arena.popConsumer()
    check reader in f.arena.invalidatedBy(writer)
    f.arena.clearTracking(reader)
    check f.show("{{#site}}x{{/site}}") == ""
    check f.stale(["site"], "name", %"back")
