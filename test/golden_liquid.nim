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
# doubles and record what doubles produce. These three are the whole of the
# difference.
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
  "blank and empty, blank followed by bracketed segments is not a reserved word": "not fixed yet",
  "blank and empty, blank followed by variable segments is not a reserved word": "not fixed yet",
  "blank and empty, blank followed by variable segments is not a reserved word in a condition": "not fixed yet",
  "blank and empty, blank followed by variable segments is not a reserved word on the right of a comparison": "not fixed yet",
  "blank and empty, empty followed by bracketed segments is an error": "not fixed yet",
  "blank and empty, empty followed by bracketed segments is not a reserved word": "not fixed yet",
  "blank and empty, empty on left of a relational operators is false": "not fixed yet",
  "blank and empty, empty on right of a relational operators is false": "not fixed yet",
  "blank and empty, nil is not equal to empty": "not fixed yet",
  "blank and empty, null is not equal to empty": "not fixed yet",
  "blank and empty, undefined is not equal to empty": "not fixed yet",
  "identifiers, allowed symbols": "not fixed yet",
  "identifiers, allowed symbols, parens": "not fixed yet",
  "identifiers, false followed by variable segments is not a reserved word": "not fixed yet",
  "identifiers, nil followed by variable segments is not a reserved word": "not fixed yet",
  "identifiers, only digits, self": "not fixed yet",
  "identifiers, repeated parens": "not fixed yet",
  "output, chained bracketed identifier index no dot": "not fixed yet",
  "output, dot followed by bracket": "not fixed yet",
  "output, double dot": "not fixed yet",
  "output, whitespace between words": "not fixed yet",
  "range, float from a variable is an error": "not fixed yet",
  "range, slice uses range string representation": "not fixed yet",
  "special, first of a string": "not fixed yet",
  "special, last of a string": "not fixed yet",
  "filters, date, blank padded hours": "not fixed yet",
  "filters, date, fractional seconds": "not fixed yet",
  "filters, date, iso week date in the next year": "not fixed yet",
  "filters, date, iso week date in the previous year": "not fixed yet",
  "filters, date, no padding flag on zero": "not fixed yet",
  "filters, find, array of hashes, int value, match": "not fixed yet",
  "filters, find, array of strings, default value": "not fixed yet",
  "filters, find, array of strings, substring match, default value": "not fixed yet",
  "filters, find, hash input, default value, match": "not fixed yet",
  "filters, find, hash input, int value, match": "not fixed yet",
  "filters, find, string input, default value, match": "not fixed yet",
  "filters, find, string input, string value, match": "not fixed yet",
  "filters, find index, array of hashes, int value, match": "not fixed yet",
  "filters, find index, array of strings, default value": "not fixed yet",
  "filters, find index, array of strings, substring match, default value": "not fixed yet",
  "filters, find index, hash input, default value, match": "not fixed yet",
  "filters, find index, hash input, int value, match": "not fixed yet",
  "filters, find index, string input, default value, match": "not fixed yet",
  "filters, find index, string input, string value, match": "not fixed yet",
  "filters, first, first of a string": "not fixed yet",
  "filters, has, array of hashes, false property": "not fixed yet",
  "filters, has, array of hashes, int property": "not fixed yet",
  "filters, has, array of hashes, int value, match": "not fixed yet",
  "filters, has, array of hashes, int value, no match": "not fixed yet",
  "filters, has, array of hashes, nil property": "not fixed yet",
  "filters, has, array of ints, default value": "not fixed yet",
  "filters, has, array of ints, string argument, default value": "not fixed yet",
  "filters, has, array of strings, default value": "not fixed yet",
  "filters, has, array of strings, default value, no match": "not fixed yet",
  "filters, has, array of strings, default value, substring match": "not fixed yet",
  "filters, has, hash input, default value, match": "not fixed yet",
  "filters, has, hash input, default value, no match": "not fixed yet",
  "filters, has, hash input, explicit nil, match": "not fixed yet",
  "filters, has, hash input, explicit nil, no match": "not fixed yet",
  "filters, has, hash input, false value, match": "not fixed yet",
  "filters, has, hash input, int value, match": "not fixed yet",
  "filters, has, hash input, int value, no match": "not fixed yet",
  "filters, has, hash input, string value, no type coercion": "not fixed yet",
  "filters, has, string input, default value, match": "not fixed yet",
  "filters, has, string input, default value, no match": "not fixed yet",
  "filters, last, last of a string": "not fixed yet",
  "filters, reject, array containing an int, default value": "not fixed yet",
  "filters, reject, array of hashes, default value": "not fixed yet",
  "filters, reject, array of hashes, explicit false": "not fixed yet",
  "filters, reject, array of hashes, explicit nil": "not fixed yet",
  "filters, reject, array of hashes, explicit true": "not fixed yet",
  "filters, reject, array of hashes, missing property": "not fixed yet",
  "filters, reject, array of hashes, string value": "not fixed yet",
  "filters, reject, array of strings, default value": "not fixed yet",
  "filters, reject, input is a hash, default value, nil match": "not fixed yet",
  "filters, reject, input is a hash, default value, no match": "not fixed yet",
  "filters, reject, input is a hash, explicit nil match": "not fixed yet",
  "filters, reject, input is a hash, int value, no match": "not fixed yet",
  "filters, reject, missing argument": "not fixed yet",
  "filters, reject, nested array of hashes gets flattened": "not fixed yet",
  "filters, reject, only false and null are falsy": "not fixed yet",
  "filters, reject, second argument is undefined": "not fixed yet",
  "filters, reject, string input becomes a single element array, no match": "not fixed yet",
  "filters, reject, too many arguments": "not fixed yet",
  "filters, split, argument is a single space": "not fixed yet",
  "filters, squish, any whitespace before between and after": "not fixed yet",
  "filters, squish, just space after": "not fixed yet",
  "filters, squish, just space before": "not fixed yet",
  "filters, squish, just space between": "not fixed yet",
  "filters, squish, left is a float": "not fixed yet",
  "filters, squish, left is an integer": "not fixed yet",
  "filters, squish, left is false": "not fixed yet",
  "filters, squish, left is true": "not fixed yet",
  "filters, squish, line terminators collapse to a single space": "not fixed yet",
  "filters, squish, many words": "not fixed yet",
  "filters, squish, space before and after": "not fixed yet",
  "filters, squish, space before between and after": "not fixed yet",
  "filters, truncatewords, untruncated input keeps its whitespace": "not fixed yet",
  "tags, case, truthy when before and after else": "not fixed yet",
  "tags, case, unexpected when token, strict2": "not fixed yet",
  "tags, comment, comment inside liquid tag": "not fixed yet",
  "tags, comment, incomplete nested output markup is a syntax error": "not fixed yet",
  "tags, comment, incomplete nested tags are a syntax error": "not fixed yet",
  "tags, comment, nested comment blocks": "not fixed yet",
  "tags, comment, nested comment blocks, with nested tags": "not fixed yet",
  "tags, comment, nested raw block": "not fixed yet",
  "tags, comment, unbalanced nested comment blocks": "not fixed yet",
  "tags, comment, unbalanced nested raw tag": "not fixed yet",
  "tags, doc, doc arguments is an error": "not fixed yet",
  "tags, doc, doc tag block must be closed": "not fixed yet",
  "tags, doc, doc text is not parsed": "not fixed yet",
  "tags, doc, docs containing unclosed output are ok": "not fixed yet",
  "tags, doc, don't render docs": "not fixed yet",
  "tags, doc, nested docs are not allowed": "not fixed yet",
  "tags, doc, whitespace control": "not fixed yet",
  "tags, if, array contains false": "not fixed yet",
  "tags, if, array contains nil": "not fixed yet",
  "tags, if, array contains undefined": "not fixed yet",
  "tags, if, endswith is not a valid operator": "not fixed yet",
  "tags, if, haskey is not a valid operator": "not fixed yet",
  "tags, if, in is not a valid operator": "not fixed yet",
  "tags, if, not is not a valid operator": "not fixed yet",
  "tags, if, object contains key": "not fixed yet",
  "tags, if, startswith is not a valid operator": "not fixed yet",
  "tags, if, string contains nil": "not fixed yet",
  "tags, if, string contains undefined": "not fixed yet",
}.toTable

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
