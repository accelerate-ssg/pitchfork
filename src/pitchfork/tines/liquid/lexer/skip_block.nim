# Blocks whose body is not rendered: comment and doc. The lexer drops them,
# so all it needs is where they end, but that is not the first end tag it
# meets. Comments nest, and an end tag inside a raw block, or inside a tag
# or an output that is still open, is not one.

import std/strutils
import matches_at

type TagSpan = object
  name*: Slice[int]
  stop*: int          # past the "%}", or -1 when there is none

proc tag_at(input: string, start: int): TagSpan =
  ## The tag whose "{%" is at start.
  var pos = start + 2
  if pos < input.len and input[pos] == '-': inc pos
  while pos < input.len and input[pos] in Whitespace: inc pos
  let name_start = pos
  while pos < input.len and input[pos] in IdentChars: inc pos
  result.name = name_start ..< pos
  let close = input.find("%}", pos)
  result.stop = if close < 0: -1 else: close + 2

proc strips_right(input: string, tag: TagSpan): bool =
  input[tag.stop - 3] == '-'

proc never_closed(name: string) {.noreturn.} =
  raise newException(ValueError, "'" & name & "' tag was never closed")

proc at_word*(input: string, pos: int, word: static string): bool =
  ## Whether this very word is at pos, and not just the start of a longer one.
  input.matches_at(pos, word) and
    (pos + word.len >= input.len or input[pos + word.len] notin IdentChars)

proc skip_raw(input: string, pos: var int) =
  while true:
    pos = input.find("{%", pos)
    if pos < 0: never_closed("raw")
    let tag = input.tag_at(pos)
    if tag.stop >= 0 and input[tag.name] == "endraw":
      pos = tag.stop
      return
    pos += 2

proc skip_output(input: string, pos: var int) =
  ## Past the output whose "{{" is at pos. One that is not closed before the
  ## next tag swallows that tag.
  let start = pos
  pos += 2
  while true:
    pos = input.find({'{', '}'}, pos)
    if pos < 0:
      pos = start + 2
      return
    if input[pos] == '}':
      pos += (if pos + 1 < input.len and input[pos + 1] == '}': 2 else: 1)
      return
    if input.matches_at(pos, "{%"):
      let close = input.find("%}", pos)
      pos = if close < 0: input.len else: close + 2
      return
    inc pos

proc skip_comment*(input: string, pos: var int): bool =
  ## Move pos from the body of a comment to past its endcomment. Returns
  ## whether that tag strips the whitespace after it.
  var depth = 1
  while true:
    pos = input.find('{', pos)
    if pos < 0: never_closed("comment")
    if input.matches_at(pos, "{{"):
      input.skip_output(pos)
    elif input.matches_at(pos, "{%"):
      let tag = input.tag_at(pos)
      if tag.stop < 0: never_closed("comment")
      pos = tag.stop
      case input[tag.name]
      of "raw": input.skip_raw(pos)
      of "comment": inc depth
      of "endcomment":
        dec depth
        if depth == 0: return input.strips_right(tag)
      else: discard
    else:
      inc pos

proc skip_doc*(input: string, pos: var int): bool =
  ## Move pos from just after the word `doc` to past the enddoc. The body is
  ## free text, so anything may be left open in it. Returns whether the end
  ## tag strips the whitespace after it.
  let close = input.find("%}", pos)
  if close < 0: never_closed("doc")
  if input[pos ..< close].strip(chars = Whitespace + {'-'}).len > 0:
    raise newException(ValueError, "'doc' tag takes no arguments")
  pos = close + 2
  while true:
    pos = input.find("{%", pos)
    if pos < 0: never_closed("doc")
    let tag = input.tag_at(pos)
    if tag.stop >= 0:
      case input[tag.name]
      of "enddoc":
        pos = tag.stop
        return input.strips_right(tag)
      of "doc":
        raise newException(ValueError, "'doc' tags cannot be nested")
      else: discard
    pos += 2

proc skip_statements*(input: string, pos: var int, name: static string) =
  ## The same for a comment or doc statement inside a liquid tag, where each
  ## line is a tag: move pos from the word that opens it to past the line that
  ## ends it.
  var depth = 0
  while true:
    while pos < input.len and input[pos] in Whitespace: inc pos
    if pos >= input.len or input.matches_at(pos, "%}") or input.matches_at(pos, "-%}"):
      never_closed(name)
    if input.at_word(pos, name): inc depth
    elif input.at_word(pos, "end" & name): dec depth
    while pos < input.len and input[pos] != '\n' and
          not input.matches_at(pos, "%}") and not input.matches_at(pos, "-%}"):
      inc pos
    if depth == 0: return
