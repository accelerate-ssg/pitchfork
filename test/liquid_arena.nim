# Liquid's list filters against an arena context store
# ====================================================
# Three things are checked of the filters that read only what they need.
# A template gives the same output, or the same error, from an arena as from
# JSON. An edit to a field the template does not use leaves the page alone.
# And an edit that changes the output always marks the page, which the last
# suite tries on random templates, contexts and edits.

import std/[json, random, sets, strutils, tables, unittest]
import arena_context_store
import ../src/pitchfork/liquid_lib
import ../src/pitchfork/values

const
  reader = 1'u32
  writer = 2'u32
  partials = {
    "shared": "{% for p in shared %}{{ p.title }};{% endfor %}{{ shared | size }}",
    "mapped": "{{ list | map: 'title' | join: ',' }}{% for p in list %}<{{ p.title }}>{% endfor %}",
  }.toTable

template outcome(body: untyped): string =
  ## What a render gives, be it text or an error.
  try: body
  except CatchableError as e: "error: " & e.msg

type Fixture = object
  arena: Arena
  root: NodeId

proc fixture(data: JsonNode): Fixture =
  result.arena = initArena()
  result.root = result.arena.fromJson(data)

proc show(f: var Fixture, templ: string,
          overlays = initTable[string, VMValue]()): string =
  f.arena.clearTracking(reader)
  f.arena.pushConsumer(reader)
  result = outcome render(templ, f.arena, f.root, overlays, partials)
  f.arena.popConsumer()

proc at(f: Fixture, path: varargs[string]): NodeId =
  result = f.root
  for key in path:
    result = if f.arena.kind(result) == nkArray: f.arena.arrGet(result, parseInt(key))
             else: f.arena.objGet(result, key)

template marks(f: var Fixture, edit: untyped): bool =
  ## Does the edit mark the page as one to render again?
  f.arena.clearTracking(writer)
  f.arena.pushConsumer(writer)
  edit
  f.arena.popConsumer()
  reader in f.arena.invalidatedBy(writer)

proc sets(f: var Fixture, path: openArray[string], key: string, value: JsonNode): bool =
  let target = f.at(path)
  f.marks: f.arena.objSet(target, key, f.arena.fromJson(value))

proc pushes(f: var Fixture, path: openArray[string], value: JsonNode): bool =
  let target = f.at(path)
  f.marks: f.arena.arrPush(target, f.arena.fromJson(value))

proc deletes(f: var Fixture, path: openArray[string], key: string): bool =
  let target = f.at(path)
  f.marks: discard f.arena.objDelete(target, key)

# ─── The same output from both ────────────────────────────────────────

let shapes = %*{
  "posts": [
    {"title": "b", "tag": "x", "rank": 2, "draft": false, "body": "one", "meta": {"k": 1}, "tags": ["p", "q"]},
    {"title": "a", "tag": "y", "rank": 1.5, "draft": true, "body": "two", "meta": {"k": 2}, "tags": []},
    {"title": "C", "tag": "x", "rank": "3", "body": "three", "tags": [1, [2, "4"]]},
    {"title": nil, "tag": nil, "rank": nil, "draft": nil, "body": "four", "meta": {}}],
  "more": [{"title": "d", "rank": 9}, 7, nil, ["deep", {"title": "e"}]],
  "nested": [[{"title": "n1"}, [{"title": "n2"}]], {"title": "n3"}, []],
  "mixed": [3, "two", nil, true, 1.5, {"title": "m"}, [1, 2]],
  "nulls": [nil, {"title": "t"}, nil],
  "nums": [3, 1, 2, 2], "words": ["b", "a", "C", "a"],
  "one": [{"title": "only"}], "none": [], "hollow": {},
  "site": {"title": "S", "url": "u", "deep": {"list": [1, 2]}},
  "text": "some text", "number": 5, "nothing": nil, "yes": true}

const
  calls = ["size", "first", "last", "reverse", "slice: 1", "slice: 0, 2",
    "slice: -2, 2", "slice: nothing", "concat: posts", "concat: more", "concat: nested",
    "concat: none", "concat: site", "concat: text", "concat: nothing", "concat",
    "where: 'tag', 'x'", "where: 'draft'", "where: 'draft', false", "where: 'rank', 2",
    "where: 'meta'", "where: 'meta', site", "where: 'tags', none", "where: 'title', nothing",
    "where: nothing", "where: 5", "where", "where: 'a', 'b', 'c'", "map: 'title'", "map: 'tags'", "map: 'meta'",
    "map: 'missing'", "map: nothing", "map", "compact", "compact: 'title'", "compact: 'missing'",
    "compact: 5", "uniq", "uniq: 'tag'", "uniq: 'missing'", "uniq: 'tags'", "uniq: 'meta'",
    "sort", "sort: 'title'", "sort: 'rank'", "sort: 'meta'", "sort: 'tags'", "sort: 'missing'",
    "sort_natural", "sort_natural: 'title'", "sort_natural: 'meta'", "sort_natural: 'tags'",
    "sort_by: 'title'", "sort_by: 'rank'", "sort_by", "sum", "sum: 'rank'", "sum: 'tags'",
    "sum: 'missing'", "default: posts", "default: 'd'", "default: site, allow_false: true",
    "has: 'title'", "has: 'tag', 'x'", "has: 'missing'", "has: 'rank', 2", "has: 'meta', site", "has: nothing", "has",
    "find: 'draft'", "find: 'tag', 'x'", "find: 'missing'", "find: 2", "find: 'a'", "find",
    "find_index: 'draft'", "find_index: 'tag', 'x'", "find_index: 'missing'", "find_index: 2",
    "reject: 'draft'", "reject: 'tag', 'x'", "reject: 'missing'", "reject: 'meta'", "reject: nothing", "reject: 2",
    "inspect", "type_of", "size: 1", "first: 1", "last: 1", "reverse: 1", "join: ','", "json"]
  sinks = ["{% assign r = $1 %}{{ r }}", "{{ $1 | json }}",
    "{% assign r = $1 %}{% for p in r %}[{{ p.title }}{{ p.tags | size }}{{ p[0] }}]{% else %}none{% endfor %}",
    "{% assign r = $1 %}{{ r.size }}/{{ r.first.title }}/{{ r.last | json }}/{{ r[1].title }}{{ r[-1].meta.k }}",
    "{% assign r = $1 %}{% if r == empty %}empty{% endif %}{% if r == blank %}blank{% endif %}{% if r contains 'a' %}has a{% endif %}{% if r == posts %}same{% endif %}",
    "{% assign r = $1 %}{% render 'mapped', list: r %}|{% include 'shared', shared: r %}",
    "{% capture r %}{{ $1 }}{% endcapture %}{{ r | size }}{{ r | first }}",
    "{% assign r = $1 %}{% tablerow p in r cols: 2 %}{{ p.title }}{% endtablerow %}"]

suite "Liquid list filters give the same from an arena as from JSON":
  test "every filter on every kind of value, used every way":
    var f = fixture(shapes)
    var tried = 0
    for name, _ in shapes:
      for call in calls:
        for sink in sinks:
          let templ = sink.replace("$1", name & " | " & call)
          checkpoint templ
          let want = outcome render(templ, shapes, partials)
          if f.show(templ) != want: check f.show(templ) == want
          inc tried
    check tried == shapes.len * calls.len * sinks.len

  test "chains":
    var f = fixture(shapes)
    for chain in [
        "posts | where: 'tag', 'x' | sort: 'title' | map: 'title' | join: ','",
        "posts | concat: more | where: 'title' | sort_by: 'rank' | reverse | first | json",
        "posts | map: 'tags' | concat: nums | compact | size",
        "posts | map: 'meta' | map: 'k' | sum", "nested | reverse | concat: posts | map: 'title' | inspect",
        "site | map: 'deep' | map: 'list' | first | join: '-'",
        "nothing | default: posts | uniq: 'tag' | map: 'body' | join: ' '",
        "posts | first | size", "site | first | last", "site | first | first",
        "posts | slice: 1, 2 | sum: 'rank'", "posts | where: 'draft' | last | type_of"]:
      let templ = "{{ " & chain & " }}"
      checkpoint templ
      check f.show(templ) == outcome render(templ, shapes, partials)

  test "a null field is not a missing one":
    let data = %*{"l": [{"k": nil}, {}, {"j": 1}, {"k": nil}]}
    var f = fixture(data)
    check f.show("{{ l | uniq: 'k' | size }}") == "2"
    check render("{{ l | uniq: 'k' | size }}", data) == "2"

  test "eager lists and objects that hold lazy values":
    # A merged route group is an eager list of wrapped nodes.
    var f = fixture(shapes)
    var group = VMValue(kind: vmArray)
    var holder = VMValue(kind: vmObject)
    for i in ["0", "1", "2", "3"]:
      group.arrayVal.add wrap_arena_node(f.arena, f.at("posts", i))
    group.arrayVal.add wrap_arena_node(f.arena, f.at("nested"))
    holder.objectVal["title"] = wrap_arena_node(f.arena, f.at("site"))
    holder.objectVal["tags"] = wrap_arena_node(f.arena, f.at("nums"))
    group.arrayVal.add holder
    var data = shapes.copy()
    data["group"] = shapes["posts"].copy()
    data["group"].add shapes["nested"]
    data["group"].add %*{"title": shapes["site"], "tags": shapes["nums"]}
    for call in calls:
      for sink in sinks:
        let templ = sink.replace("$1", "group | " & call)
        checkpoint templ
        check f.show(templ, {"group": group}.toTable) == outcome render(templ, data, partials)

# ─── What is read ─────────────────────────────────────────────────────

let data = %*{
  "posts": [
    {"title": "b", "tag": "x", "rank": 2, "body": "one"},
    {"title": "a", "tag": "y", "rank": 1, "body": "two"},
    {"title": "c", "tag": "x", "rank": 3, "body": "three"}],
  "more": [{"title": "d", "tag": "z", "rank": 4, "body": "four"}],
  "site": {"title": "S", "url": "u"}, "hollow": {}, "none": []}

suite "what a list filter reads":
  setup:
    var f = fixture(data)

  test "filters over the elements read nothing in them":
    for call in ["size", "reverse | size", "slice: 0, 2 | size", "concat: more | size",
                 "compact | size", "default: more | size", "type_of", "inspect"]:
      checkpoint call
      discard f.show("{{ posts | " & call & " }}")
      check not f.sets(["posts", "0"], "title", %"changed")
      check not f.sets(["posts", "1"], "brand_new", %1)
      check not f.sets(["more", "0"], "title", %"changed")
    for call in ["size", "reverse | size", "slice: 0, 2 | size", "concat: more | size",
                 "compact | size", "default: more | size", "inspect", "last | type_of"]:
      checkpoint call
      discard f.show("{{ posts | " & call & " }}")
      check f.pushes(["posts"], %*{"title": "new"})
      discard f.show("{{ posts | " & call & " }}")
      check f.sets([], "posts", data["posts"])

  test "a page reads the elements it goes on to show":
    for call in ["reverse", "concat: more", "slice: 0, 9", "compact", "default: none",
                 "where: 'tag'", "uniq: 'title'", "sort: 'rank'", "sort_natural: 'rank'",
                 "sort_by: 'rank'", "compact: 'tag'"]:
      let templ = "{% assign l = posts | " & call & " %}{% for p in l %}{{ p.title }}{% endfor %}"
      checkpoint templ
      discard f.show(templ)
      check not f.sets(["posts", "0"], "body", %"changed")
      check f.sets(["posts", "0"], "title", %"changed")

  test "a filter with a field reads that field of every element":
    for call in ["where: 'tag', 'x' | size", "where: 'tag' | size", "map: 'tag' | join: ','",
                 "compact: 'tag' | size", "uniq: 'tag' | size", "sort: 'tag' | size",
                 "sort_natural: 'tag' | size", "sort_by: 'tag' | size", "sum: 'tag'"]:
      let templ = "{{ posts | " & call & " }}"
      checkpoint templ
      for i in ["0", "1", "2"]:
        discard f.show(templ)
        check not f.sets(["posts", i], "body", %"changed")
        check not f.sets(["posts", i], "title", %"changed")
        check not f.sets(["posts", i], "brand_new" & i, %1)
        check f.sets(["posts", i], "tag", %"w")
      discard f.show(templ)
      check f.pushes(["posts"], %*{"tag": "new"})

  test "a field that is missing and later appears":
    for call in ["where: 'late' | size", "map: 'late' | join: ','", "compact: 'late' | size",
                 "uniq: 'late' | size", "sort: 'late' | size", "sort_natural: 'late' | size",
                 "sort_by: 'late' | size", "sum: 'late'"]:
      f = fixture(data)
      checkpoint call
      discard f.show("{{ posts | " & call & " }}")
      check f.sets(["posts", "1"], "late", %5)

  test "concat reads both lists, and an edit to either field shown":
    const templ = "{% assign l = posts | concat: more %}{% for p in l %}{{ p.title }}{% endfor %}"
    check f.show(templ) == "bacd"
    check not f.sets(["more", "0"], "body", %"changed")
    check f.sets(["more", "0"], "title", %"e")
    discard f.show(templ)
    check f.pushes(["more"], %*{"title": "f"})

  test "first and last read one element":
    check f.show("{% assign p = posts | first %}{{ p.title }}") == "b"
    check not f.sets(["posts", "0"], "body", %"changed")
    check not f.sets(["posts", "1"], "title", %"changed")
    check not f.pushes(["posts"], %*{"title": "new"})
    check f.sets(["posts", "0"], "title", %"changed")
    discard f.show("{{ none | first }}")
    check f.pushes(["none"], %1)
    f = fixture(data)
    check f.show("{% assign p = posts | last %}{{ p.title }}") == "c"
    check not f.sets(["posts", "0"], "title", %"changed")
    check f.pushes(["posts"], %*{"title": "new"})

  test "an object's size is its number of fields, not the first one":
    check f.show("{{ site | size }}") == "2"
    check f.sets(["site"], "third", %1)
    check f.show("{{ hollow | size }}") == "0"
    check f.sets(["hollow"], "first", %1)
    check f.show("{{ site | first | first }}") == "title"
    check f.deletes(["site"], "title")

  test "default reads the fallback only when it is used":
    discard f.show("{% assign l = posts | default: more %}{% for p in l %}{{ p.title }}{% endfor %}")
    check not f.pushes(["more"], %1)
    discard f.show("{% assign l = none | default: more %}{{ l | size }}")
    check f.pushes(["more"], %1)
    check f.pushes(["none"], %1)

  test "a comparison with blank or empty reads whether there is anything":
    for keyword in ["blank", "empty"]:
      f = fixture(data)
      for templ in ["{% if posts == $1 %}none{% endif %}{% if site == $1 %}none{% endif %}",
                    "{% if $1 != posts %}some{% endif %}{% unless $1 == site %}some{% endunless %}",
                    "{% case posts %}{% when $1 %}none{% endcase %}{% case site %}{% when $1 %}none{% endcase %}"]:
        let templ = templ.replace("$1", keyword)
        checkpoint templ
        discard f.show(templ)
        check not f.sets(["posts", "0"], "title", %"changed")
        check not f.sets(["posts", "1"], "brand_new", %1)
        check not f.sets(["site"], "url", %"changed")
        check not f.sets(["site"], "brand_new", %1)
      # Nothing in it now, so anything added changes the answer
      discard f.show("{% if none == " & keyword & " %}none{% endif %}")
      check f.pushes(["none"], %1)
      discard f.show("{% if hollow == " & keyword & " %}none{% endif %}")
      check f.sets(["hollow"], "brand_new", %1)
      # And a list with something in it can lose it
      discard f.show("{% if posts == " & keyword & " %}none{% endif %}")
      check f.sets([], "posts", %*[])

  test "has, find, find_index and reject read the field they ask for":
    f = fixture(data)
    for call in ["has: 'title', 'zz'", "find: 'title', 'zz'", "find_index: 'title', 'zz'", "reject: 'title' | size"]:
      let templ = "{{ posts | " & call & " }}"
      checkpoint templ
      discard f.show(templ)
      check not f.sets(["posts", "0"], "body", %"changed")
      check f.sets(["posts", "1"], "title", %"changed")
      discard f.show(templ)
      check f.pushes(["posts"], %*{"title": "zz"})

  test "find and has read no further than the first match":
    for call in ["has: 'title'", "find_index: 'title'"]:
      f = fixture(data)
      checkpoint call
      discard f.show("{{ posts | " & call & " }}")
      check f.sets(["posts", "0"], "title", %*nil)
      f = fixture(data)
      discard f.show("{{ posts | " & call & " }}")
      check not f.sets(["posts", "1"], "title", %"changed")

  test "contains reads the one key it looks for in an object":
    f = fixture(data)
    discard f.show("{% if site contains 'url' %}y{% endif %}")
    check not f.sets(["site"], "title", %"changed")
    check not f.sets(["site"], "brand_new", %1)
    discard f.show("{% if site contains 'nope' %}y{% endif %}")
    check f.sets(["site"], "nope", %1)

  test "a comparison of whole elements still reads them":
    for call in ["sort | size", "uniq | size", "join: ','", "json", "sort_natural | size"]:
      checkpoint call
      discard f.show("{{ posts | " & call & " }}")
      check f.sets(["posts", "0"], "body", %"changed")

  test "a list or an object in the field compared is read whole":
    f = fixture(%*{"posts": [{"k": {"a": 1}}, {"k": {"a": 2}}]})
    discard f.show("{{ posts | sort_natural: 'k' | size }}")
    check f.sets(["posts", "1", "k"], "a", %0)

# ─── The registry ─────────────────────────────────────────────────────

suite "a host's own filters":
  proc summary(value: VMValue, args: varargs[VMValue]): VMValue =
    ## Fails on a lazy value, anywhere in the value or the arguments.
    proc count(v: VMValue): int =
      check v.kind != vmNode
      case v.kind
      of vmArray: (for e in v.arrayVal: result += count(e))
      of vmObject: (for _, e in v.objectVal: result += count(e))
      else: result = 1
    var n = count(value)
    for a in args: n += 100 * count(a)
    VMValue(kind: vmInt, intVal: n)

  test "get whole values":
    var f = fixture(data)
    register_filter("host_summary", summary)
    check f.show("{{ posts | host_summary: more }}") == "412"
    check f.show("{{ posts | reverse | host_summary: more }}") == "412"

  test "can be shallow or lazy":
    var f = fixture(data)
    register_shallow_filter("host_shallow") do (value: VMValue, args: varargs[VMValue]) -> VMValue:
      json_to_vmvalue(%($value.arrayVal[0].kind & " " & $args[0].arrayVal[0].kind))
    check f.show("{{ posts | host_shallow: more }}") == "vmNode vmObject"
    check render("{{ posts | host_shallow: more }}", data) == "vmObject vmObject"
    register_lazy_filter("host_lazy") do (arena: ptr Arena, value: VMValue,
                                          args: varargs[VMValue]) -> VMValue:
      json_to_vmvalue(%($value.kind & " " & $args[0].kind))
    check f.show("{{ posts | host_lazy: more }}") == "vmNode vmNode"
    check render("{{ posts | host_lazy: more }}", data) == "vmArray vmArray"

  test "cannot take a name that is in use":
    var f = fixture(data)
    proc lazy(arena: ptr Arena, value: VMValue, args: varargs[VMValue]): VMValue = value
    register_filter("host_taken", summary)
    # Built in and lazy, built in and not lazy, and the host's own.
    for name in ["size", "upcase", "host_taken"]:
      checkpoint name
      expect ValueError: register_filter(name, summary)
      expect ValueError: register_shallow_filter(name, summary)
      expect ValueError: register_lazy_filter(name, lazy)
      check (name in values.lazy_filters) == (name == "size")
    check f.show("{{ posts | size }}") == "3"
    check f.show("{{ 'a' | upcase }}") == "A"

# ─── Random templates, contexts and edits ─────────────────────────────

# Few, so that an edit often hits the field a template asks for.
const fields = ["title", "tag", "rank"]

proc random_value(r: var Rand, depth: int): JsonNode =
  proc scalar(r: var Rand): JsonNode =
    case r.rand(7)
    of 0: newJNull()
    of 1: %(r.rand(1) == 0)
    of 2: %(r.rand(4).float / 2)
    of 3: %($r.rand(3))
    of 4, 5: %(["a", "b", "B", ""][r.rand(3)])
    else: %r.rand(3)
  let roll = r.rand(9)
  if depth == 0 or roll < 3: return r.scalar()
  if roll < 5:
    result = newJArray()
    for _ in 0 ..< r.rand(3): result.add r.random_value(depth - 1)
  else:
    result = newJObject()
    for name in fields:
      if r.rand(2) > 0:
        result[name] = if r.rand(4) > 0: r.scalar() else: r.random_value(depth - 1)

proc random_context(r: var Rand): JsonNode =
  result = newJObject()
  for name in ["a", "b"]:
    result[name] = newJArray()
    let plain = r.rand(2) > 0      # mostly lists of objects, as sites have
    for _ in 0 ..< r.rand(5):
      var item = r.random_value(2)
      while plain and item.kind != JObject: item = r.random_value(2)
      result[name].add item
  result["c"] = r.random_value(2)

proc random_template(r: var Rand): string =
  const lazy_calls = ["size", "first", "last", "reverse", "slice: 1, 2", "slice: -1", "concat: b",
    "concat: a", "concat: c", "compact", "default: b", "inspect", "type_of", "where: '$f'",
    "where: '$f', 'a'", "where: '$f', 1", "where: '$f', false", "map: '$f'", "compact: '$f'",
    "uniq: '$f'", "sort: '$f'", "sort_natural: '$f'", "sort_by: '$f'", "sum: '$f'", "sum",
    "sort", "uniq", "join: ','", "where: '$f', c", "has: '$f'", "has: '$f', 'a'", "find: '$f'",
    "find: '$f', 1", "find_index: '$f'", "find_index: '$f', 'b'", "reject: '$f'", "reject: '$f', 'a'"]
  const uses = ["{{ r | size }}", "{{ r }}", "{{ r | json }}", "{{ r.first.$f }}", "{{ r.last.$f }}",
    "{{ r[1].$f }}", "{% for p in r %}{{ p.$f }},{% endfor %}", "{{ r | map: '$f' | join: ',' }}",
    "{% for p in r limit: 2 %}{% if p.$f %}y{% else %}n{% endif %}{% endfor %}",
    "{% if r == empty %}e{% endif %}", "{% if r == blank %}b{% endif %}",
    "{% if r contains 'a' %}a{% endif %}", "{% if r contains '$f' %}k{% endif %}",
    "{% for p in r %}{% if p contains '$f' %}k{% endif %}{% endfor %}",
    "{% render 'mapped', list: r %}", "{% include 'shared', shared: r %}",
    "{% capture t %}{{ r }}{% endcapture %}{{ t | size }}"]
  proc fill(r: var Rand, s: string): string = s.replace("$f", fields[r.rand(fields.high)])
  result = "{% assign r = " & ["a", "a", "a", "b", "c"][r.rand(4)]
  for _ in 0 .. r.rand(2): result.add " | " & r.fill(lazy_calls[r.rand(lazy_calls.high)])
  result.add " %}" & r.fill(uses[r.rand(uses.high)])

proc containers(f: Fixture, id: NodeId, into: var seq[NodeId]) =
  if f.arena.kind(id) == nkArray:
    into.add id
    for child in arrItems(f.arena, id): f.containers(child, into)
  elif f.arena.kind(id) == nkObject:
    into.add id
    for _, child in objPairs(f.arena, id): f.containers(child, into)

proc random_edit(f: var Fixture, r: var Rand): string =
  ## One change of any kind the arena has, as the writer. Says which.
  var all: seq[NodeId]
  f.containers(f.root, all)
  let target = all[r.rand(all.high)]
  var value = r.random_value(1)
  if f.arena.kind(target) == nkObject:
    let
      count = f.arena.objLen(target)
      name = if count > 0 and r.rand(1) > 0: f.arena.objGetKey(target, r.rand(count - 1))
             else: fields[r.rand(fields.high)]
      old = f.arena.objGet(target, name)
    f.arena.pushConsumer(writer)
    if old != InvalidNodeId and f.arena.nodes[uint32(old)].kind == nkString and r.rand(1) == 0:
      f.arena.setStr(old, "edited")
      result = "setStr " & name
    elif old != InvalidNodeId and f.arena.nodes[uint32(old)].kind == nkInt and r.rand(1) == 0:
      f.arena.setInt(old, 7)
      result = "setInt " & name
    elif target != f.root and r.rand(3) == 0:
      discard f.arena.objDelete(target, name)
      result = "objDelete " & name
    else:
      f.arena.objSet(target, name, f.arena.fromJson(value))
      result = "objSet " & name & " " & $value
    f.arena.popConsumer()
  else:
    let count = f.arena.arrLen(target)
    f.arena.pushConsumer(writer)
    if count > 0 and r.rand(1) == 0:
      let i = r.rand(count - 1)
      f.arena.arrSet(target, i, f.arena.fromJson(value))
      result = "arrSet " & $i & " " & $value
    else:
      f.arena.arrPush(target, f.arena.fromJson(value))
      result = "arrPush " & $value
    f.arena.popConsumer()

suite "random templates, contexts and edits":
  test "a changed output is always marked, and matches a JSON render":
    var changed, spared, failures = 0
    for seed in 1 .. 24_000:
      var r = initRand(seed)
      let
        context = r.random_context()
        templ = r.random_template()
      var f = fixture(context)
      let before = f.show(templ)
      let want = outcome render(templ, context, partials)
      f.arena.clearTracking(writer)
      let edit = f.random_edit(r)
      let marked = reader in f.arena.invalidatedBy(writer)
      let now = f.arena.toJson(f.root)
      let after = f.show(templ)
      let want_after = outcome render(templ, now, partials)
      if after != before: inc changed
      elif not marked: inc spared
      if before != want or after != want_after or (after != before and not marked):
        inc failures
        if failures <= 5:
          checkpoint "seed " & $seed & "\n" & templ & "\n" & $context & "\n" & edit
          check before == want
          check after == want_after
          check marked or after == before
    check failures == 0
    # The test says nothing unless both of these happen often.
    check changed > 1_000
    check spared > 1_000
