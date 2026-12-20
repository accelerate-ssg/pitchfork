## List filters against an arena context store
## ===========================================
##
## A generated blog of 1,000 posts: how long its pages take to render, with
## and without list filters, and how many of them an edit marks as pages to
## render again.
##
## Run with:
##   nim c -r -d:release bench/arena_filters_bench.nim
##
## With --tsv it prints "name <tab> value" lines. To compare two builds,
## alternate them and take the median of each line.

import std/[algorithm, json, os, sets, strformat, strutils, tables, times]
import arena_context_store
import ../src/pitchfork/tines/liquid/api
import ../src/pitchfork/json_bridge

const
  post_count = 1_000
  tag_count = 20
  writer = uint32(1_000_000)

proc make_context(): JsonNode =
  result = %*{"site": {"title": "A <generated> site", "url": "https://example.com"}, "posts": []}
  for i in 0 ..< post_count:
    result["posts"].add %*{
      "title": &"Post {i:04} & more", "url": &"/posts/{i}", "tag": &"tag{i mod tag_count}",
      "rank": (i * 7919) mod post_count, "draft": i mod 10 == 0,
      "date": &"2026-{i mod 12 + 1:02}-{i mod 28 + 1:02}",
      "author": {"name": &"Author {i mod 9}", "email": "someone@example.com"},
      "links": ["/a", "/b", "/c"], "body": repeat("Some text in a post. ", 40)}

const
  post_page = """<h1>{{ item.title | escape }}</h1><p>{{ item.author.name }}</p>
    {{ item.body | strip | truncate: 200 }}<a href="{{ site.url | append: item.url }}">{{ site.title | escape }}</a>"""
  plain_list = "{% for p in posts %}<li>{{ p.title | escape }} {{ p.date | upcase }}</li>{% endfor %}"
  templates = {
    "post page, no list filter": post_page,
    "list, text filters only": plain_list,
    "size": "{{ posts | size }}",
    "first, last": "{% assign a = posts | first %}{% assign b = posts | last %}{{ a.title }}{{ b.title }}",
    "where, loop": "{% assign l = posts | where: 'tag', tag %}{% for p in l %}<li>{{ p.title }}</li>{% endfor %}",
    "sort by field, loop": "{% assign l = posts | sort: 'rank' | reverse | slice: 0, 10 %}{% for p in l %}<li>{{ p.title }}</li>{% endfor %}",
    "sort_natural by field": "{% assign l = posts | sort_natural: 'title' %}{{ l.first.title }}",
    "map, join": "{{ posts | map: 'title' | join: ', ' }}",
    "concat, uniq by field": "{% assign l = posts | concat: posts | uniq: 'tag' %}{% for p in l %}{{ p.tag }}{% endfor %}",
    "sum by field": "{{ posts | sum: 'rank' }}",
    "whole list, join": "{{ posts | map: 'links' | first | join: '-' }}",
  }

type Page = object
  templ: CompileResult
  overlays: Table[string, VMValue]

proc render(arena: var Arena, root: NodeId, page: Page, consumer: uint32): string =
  arena.pushConsumer(consumer)
  result = render(page.templ.bytecode, page.templ.strings, page.templ.constants,
                  addr arena, root, page.overlays)
  arena.popConsumer()

proc median(v: var seq[float]): float =
  v.sort()
  v[v.len div 2]

proc timing(budget: float, body: proc()): float =
  ## Median CPU time of a call in microseconds.
  body()
  var samples: seq[float]
  let stop = cpuTime() + budget
  while cpuTime() < stop or samples.len < 5:
    let start = cpuTime()
    body()
    samples.add (cpuTime() - start) * 1e6
  samples.median

proc site(arena: var Arena, root: NodeId, with_count: bool): seq[Page] =
  ## A page per post, one per tag, a front page, an archive and a feed. The
  ## layout can show the number of posts, which puts a list filter on all.
  let
    posts = arena.objGet(root, "posts")
    footer = if with_count: "<footer>{{ posts | size }} posts</footer>" else: ""
    post = compile_source(post_page & footer)
    by_tag = compile_source("{% assign l = posts | where: 'tag', tag | sort: 'date' | reverse %}" &
      "<h1>{{ l | size }}</h1>{% for p in l %}<a href='{{ p.url }}'>{{ p.title | escape }}</a>{% endfor %}" & footer)
  for i in 0 ..< post_count:
    result.add Page(templ: post, overlays: {"item": wrap_arena_node(arena, arena.arrGet(posts, i))}.toTable)
  for i in 0 ..< tag_count:
    result.add Page(templ: by_tag, overlays: {"tag": vm_string("tag" & $i)}.toTable)
  for source in [
      "{% assign l = posts | where: 'draft', false | sort: 'date' | reverse | slice: 0, 10 %}{% for p in l %}{{ p.title }}{% endfor %}",
      "{% assign l = posts | sort_natural: 'title' %}{% for p in l %}<a href='{{ p.url }}'>{{ p.title }}</a>{% endfor %}",
      "{% assign l = posts | sort: 'date' | slice: -20, 20 %}{% for p in l %}{{ p.title }}{{ p.body | truncate: 100 }}{% endfor %}"]:
    result.add Page(templ: compile_source(source & footer))

when isMainModule:
  let tsv = "--tsv" in commandLineParams()
  proc say(name: string, value: float, unit: string) =
    if tsv: echo name, "\t", value
    else: echo &"{name:<52} {value:>10.1f} {unit}"

  let context = make_context()
  block:
    var arena = initArena()
    let
      root = arena.fromJson(context)
      item = arena.arrGet(arena.objGet(root, "posts"), 7)
    var eager = json_to_vm_table(context)
    eager["tag"] = vm_string("tag3")
    eager["item"] = eager["posts"].arrayVal[7]
    for (name, source) in templates:
      let page = Page(templ: compile_source(source),
                      overlays: {"tag": vm_string("tag3"), "item": wrap_arena_node(arena, item)}.toTable)
      say "arena: " & name, timing(0.1, proc() =
        arena.clearTracking()
        discard arena.render(root, page, 1)), "us"
      say "json:  " & name, timing(0.1, proc() =
        discard render(page.templ.bytecode, page.templ.strings, page.templ.constants, eager)), "us"

  for with_count in [false, true]:
    var arena = initArena()
    let
      root = arena.fromJson(context)
      pages = arena.site(root, with_count)
      label = if with_count: "site with a count in the layout" else: "site"
    arena.clearTracking()
    say label & ": all pages", timing(0.0, proc() =
      arena.clearTracking()
      for i, page in pages: discard arena.render(root, page, i.uint32)) / 1000, "ms"
    say label & ": reads logged", arena.tracking.accesses.len.float, ""

    proc marked(name: string, edit: proc()) =
      arena.clearTracking(writer)
      arena.pushConsumer(writer)
      edit()
      arena.popConsumer()
      say label & ": " & name & ", pages marked", arena.invalidatedBy(writer).len.float, &"of {pages.len}"
    let
      posts = arena.objGet(root, "posts")
      post = arena.arrGet(posts, 33)
    marked("edit a body", proc() = arena.objSet(post, "body", arena.newStr("fixed")))
    marked("edit an unused field", proc() = arena.objSet(post, "links", arena.newArr()))
    marked("edit a title", proc() = arena.objSet(post, "title", arena.newStr("fixed")))
    marked("edit a tag", proc() = arena.objSet(post, "tag", arena.newStr("tag1")))
    marked("add a post", proc() = arena.arrPush(posts, arena.fromJson(context["posts"][0])))
