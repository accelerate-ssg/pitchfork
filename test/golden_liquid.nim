import times, os, strutils, sets, tables, sequtils
import helpers

resetOutputFormatters()
addOutputFormatter(formatter)

# The Liquid conformance corpus: golden_liquid.json is a byte-for-byte copy
# of https://github.com/jg-rp/golden-liquid at
#
#   a449d6479e70988121e22506e1beae72f288f806  (2026-11-01)
#
# Upstream is a rolling release with no version numbers, so that commit is
# the version. To update, copy the file from a newer commit and change the
# hash. Never edit the file: a case we deliberately answer differently goes
# in `ourResults` below, and one we do not pass yet in `skippedCases`.
let jsonPath = currentSourcePath().parentDir() / "golden_liquid.json"
let testData = parseJson(readFile(jsonPath))

# Cases where Pitchfork deliberately gives another answer than the corpus,
# as (the corpus's result, ours).
#
# The reference runs the arithmetic filters on Ruby BigDecimals built from
# each operand's text, so it reports the answer a human would write. We use
# doubles and record what doubles produce. These three are all the arithmetic
# there is a difference in.
let ourResults = {
  "filters, minus, float value and float arg": ("7.9", "7.8999999999999995"),
  "filters, minus, string value and string arg": ("7.9", "7.8999999999999995"),
  "filters, modulo, float value and float arg": ("3.1", "3.0999999999999996"),
}.toTable

# Every case in golden_liquid.json runs unless it is named here, with the
# reason. Skipping is opt-out, never opt-in: a case we forget about must
# fail loudly rather than silently vanish from the totals. A skipped case
# still runs, and passing is a failure, so an entry goes when its gap does.
let skippedCases = {
  # Accidents of Ruby or of how Ruby Liquid parses, which no template should
  # count on. Pitchfork gives the answer a reader would expect.
  "filters, find, array of hashes, with a nil":
    "a nil in the list is an item that does not match, not the end of the search",
  "filters, find, mixed array, default value":
    "a nil in the list is an item that does not match, not the end of the search",
  "filters, find index, mixed array, default value":
    "a nil in the list is an item that does not match, not the end of the search",
  "filters, has, array of hashes, with a nil":
    "a nil in the list is an item that does not match, not the end of the search",
  "filters, has, mixed array, default value":
    "a nil in the list is an item that does not match, not the end of the search",
  "filters, reject, array containing null, default value":
    "a nil in the list is an item that does not match, so it is kept",
  "identifiers, allowed symbols":
    "brackets and dots are not part of the name an assign stores to",
  "identifiers, allowed symbols, parens":
    "brackets and parentheses are not part of the name an assign stores to",
  "identifiers, repeated parens":
    "brackets and parentheses are not part of the name an assign stores to",
  "range, float from a variable is an error":
    "a float bound is cut to an integer whether it is written out or in a variable",
  "range, slice uses range string representation":
    "a range slices as the list of its numbers, not as the text \"1..5\"",
  # An extension
  "tags, if, not is not a valid operator":
    "Pitchfork has a `not` operator",
  # Not supported
  "identifiers, only digits, self":
    "there is no strict2 mode, only strict",
  "tags, case, unexpected when token, strict2":
    "there is no strict2 mode, only strict",
}.toOrderedTable

# A misspelt or outdated name in either table would protect nothing.
var unseenNames = toHashSet(toSeq(ourResults.keys) & toSeq(skippedCases.keys))

const knownFields = ["name", "template", "data", "templates", "result",
                     "results", "invalid", "tags"]

proc suiteOf(name: string): string =
  ## The corpus has no groups, but its names are prefixed: "filters, abs, …"
  ## and "tags, if, …" by the filter or tag, and "output, …" or
  ## "identifiers, …" by one area.
  let parts = name.split(", ")
  if parts[0] in ["filters", "tags"] and parts.len > 2: parts[0] & ", " & parts[1]
  else: parts[0]

# A `date` case tagged `utc` takes the host's zone to be UTC. Pitchfork
# never reads the host's zone, so the tag needs nothing here.

var suites = initOrderedTable[string, seq[JsonNode]]()
for test in testData["tests"]:
  suites.mgetOrPut(suiteOf(test["name"].getStr()), @[]).add(test)

let t0 = cpuTime()

for suiteName, tests in suites:
  suite suiteName:
    for test in tests:
      let name = test["name"].getStr()
      unseenNames.excl(name)

      # A field this does not know about could change what the case means.
      for field in test.keys:
        if field notin knownFields:
          echo "Unknown field \"" & field & "\" in test: " & name
          quit(1)

      let source = test["template"].getStr()
      let context = if test.hasKey("data"): test["data"] else: newJObject()
      let invalid = test{"invalid"}.getBool()
      # strict2 is a stricter strict, and we have the one strict mode.
      let strict = test{"tags"}.getElems().anyIt(it.getStr() in ["strict", "strict2"])

      var partials = initTable[string, string]()
      for key, val in test{"templates"}.getFields():
        partials[key] = val.getStr()

      # Any one of `results` will do.
      var wanted: seq[string]
      if test.hasKey("result"): wanted.add(test["result"].getStr())
      for val in test{"results"}.getElems(): wanted.add(val.getStr())
      if invalid == (wanted.len > 0):
        echo "Test is neither valid with a result nor invalid: " & name
        quit(1)

      if name in ourResults:
        let (theirs, ours) = ourResults[name]
        if wanted != @[theirs]:
          echo "The corpus no longer wants " & theirs & " from: " & name
          quit(1)
        wanted = @[ours]

      goldenCase(name, source, context, wanted, partials, invalid, strict,
                 skipped = name in skippedCases)

if unseenNames.len > 0:
  echo "Names that are not in golden_liquid.json:\n  " &
    toSeq(unseenNames.items).join("\n  ")
  quit(1)

let duration = cpuTime() - t0

let failures = getFailures()
let failuresCount = failures.len
let successesCount = getSuccesses()
let totalCount = failuresCount + successesCount

# Print failure summary
if failuresCount > 0:
  echo "\nFailures:"
  var suiteName = ""
  for failure in failures:
    if failure.suiteName != suiteName:
      suiteName = failure.suiteName
      echo "\n  " & suiteName
    echo "    " & failure.testName
  echo ""

echo "Duration: " & $duration & " seconds"
if failuresCount > 0:
  echo "Total tests: " & $totalCount & ", Successes: " & $successesCount & ", Failures: " & $failuresCount
else:
  echo "All " & $totalCount & " tests passed!"
if skippedCases.len > 0:
  echo "Skipped " & $skippedCases.len & " cases:"
  for name, reason in skippedCases:
    echo "  " & name & ": " & reason
quit(if failuresCount > 0: 1 else: 0)
