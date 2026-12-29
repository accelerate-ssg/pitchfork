import json, unittest, tables, terminal, strutils

import ../src/pitchfork/[bytecode, context_functions]
import ../src/pitchfork/tines/liquid/[types, api]

type
  TestFailure* = ref object
    suiteName*: string
    testName*: string
  CustomFormatter = ref object of OutputFormatter
    failures: seq[TestFailure]
    successes: int
    suiteName: string

let
  formatter* = CustomFormatter(failures: @[])

export Token, TokenKind, SectionKind, Section, unittest, json

method testEnded*(formatter: CustomFormatter, testResult: TestResult) =
  if testResult.status == TestStatus.FAILED:
    formatter.failures.add(TestFailure( suiteName: formatter.suiteName, testName: testResult.testName ))
  elif testResult.status == TestStatus.OK:
    formatter.successes.inc()

  var color = case testResult.status
    of TestStatus.OK: fgGreen
    of TestStatus.FAILED: fgRed
    of TestStatus.SKIPPED: fgYellow
  styledEcho styleBright, color, "  [", $testResult.status, "] ",
      resetStyle, testResult.testName

method suiteEnded*(formatter: CustomFormatter) =
  formatter.suiteName = ""

method failureOccurred*(formatter: CustomFormatter, checkpoints: seq[string], stackTrace: string) =
  for msg in checkpoints:
    echo "    ", msg

method testStarted*(formatter: CustomFormatter, testName: string) =
  discard

method suiteStarted*(formatter: CustomFormatter, suiteName: string) =
  formatter.suiteName = suiteName
  styledEcho styleBright, fgBlue, "\n[Suite] ", resetStyle, suiteName

proc getFailures*(): seq[TestFailure] =
  formatter.failures

proc getSuccesses*(): int =
  formatter.successes

proc renderCase*(
  source: string,
  context: Table[string, VMValue],
  partials: Table[string, string] = initTable[string, string](),
  strict: bool = false
): string =
  let compiled = compile_source(source, strict)
  result = render(compiled.bytecode, compiled.strings, compiled.constants, context, partials)

proc goldenCase*(
  name: string,
  source: string,
  context: JsonNode,
  wanted: seq[string],
  partials: Table[string, string],
  invalid: bool,
  strict: bool,
  skipped: bool
) =
  ## Render a case of the conformance corpus. It passes when it renders any of
  ## `wanted`, or, for an invalid one, when it raises. A skipped case is one
  ## known not to pass: it shows as skipped, and fails if it does pass.
  test name:
    var rendered = ""
    var error = ""
    try:
      rendered = renderCase(source, context.jsonToContext(), partials, strict)
    except CatchableError as e:
      error = $e.name & ": " & e.msg
    let passed = if invalid: error.len > 0 else: error.len == 0 and rendered in wanted
    if skipped:
      if passed:
        checkpoint("passes, so it no longer belongs in the skip list")
        fail()
      else:
        skip()
    elif not passed:
      checkpoint("template: " & source.escape())
      checkpoint("wanted:   " & (if invalid: "an error" else: $wanted))
      checkpoint("got:      " & (if error.len > 0: error else: rendered.escape()))
      fail()
