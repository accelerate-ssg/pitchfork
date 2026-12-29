import times, strutils, sequtils, tables
import ../../../values

const
  with_month_name = [initTimeFormat("MMMM d, yyyy"), initTimeFormat("MMMM dd, yyyy"),
                     initTimeFormat("MMM d, yyyy"), initTimeFormat("MMM dd, yyyy"),
                     initTimeFormat("d MMMM yyyy"), initTimeFormat("dd MMMM yyyy")]

proc offset_text(seconds_east: int, colon: bool): string =
  result = if seconds_east < 0: "-" else: "+"
  result.add intToStr(abs(seconds_east) div 3600, 2)
  if colon:
    result.add ':'
  result.add intToStr(abs(seconds_east) div 60 mod 60, 2)

proc new_fixed_offset(seconds_east: int): Timezone

var zones {.threadvar.}: Table[int, Timezone]

proc fixed_offset(seconds_east: int): Timezone =
  ## One zone per offset, made the first time it is asked for: a site has a
  ## few offsets and many dates.
  if seconds_east == 0:
    return utc()
  zones.withValue(seconds_east, zone):
    return zone[]
  result = new_fixed_offset(seconds_east)
  zones[seconds_east] = result

proc new_fixed_offset(seconds_east: int): Timezone =
  let west = -seconds_east
  proc zoned(time: Time): ZonedTime =
    ZonedTime(time: time, utcOffset: west, isDst: false)
  proc zoned_from_wall_clock(wall_clock: Time): ZonedTime =
    ZonedTime(time: wall_clock + initDuration(seconds = west), utcOffset: west, isDst: false)
  newTimezone(offset_text(seconds_east, colon = true), zoned, zoned_from_wall_clock)

proc digits(input: string, pos: var int, count: int, value: var int): bool =
  ## Exactly count digits at pos.
  if pos + count > input.len: return false
  value = 0
  for _ in 1 .. count:
    if input[pos] notin Digits: return false
    value = value * 10 + ord(input[pos]) - ord('0')
    inc pos
  true

proc parse_offset(input: string, pos: var int, seconds_east: var int): bool =
  ## "Z", "+hh:mm" or "+hhmm".
  if pos >= input.len: return false
  if input[pos] == 'Z':
    inc pos
    seconds_east = 0
    return true
  if input[pos] notin {'+', '-'}: return false
  let west = input[pos] == '-'
  inc pos
  var hours, minutes: int
  if not input.digits(pos, 2, hours): return false
  if pos < input.len and input[pos] == ':': inc pos
  if not input.digits(pos, 2, minutes) or minutes > 59: return false
  seconds_east = (hours * 60 + minutes) * 60
  if west: seconds_east = -seconds_east
  true

proc parse_iso(input: string, dt: var DateTime): bool =
  ## A date, "2024-01-07"; a time with a space before it, "2024-01-07 10:11:12",
  ## which can have an offset, "2024-01-07 10:11:12 +01:00"; or a time with a T
  ## before it, "2024-01-07T10:11:12Z", which must have one. The seconds can
  ## have a fraction.
  ##
  ## A time with an offset keeps it, as Ruby's `Time.parse` does. One without
  ## is taken as written, where Ruby would take the server's zone.
  var
    pos = 0
    year, month, day, hour, minute, second, nanosecond, seconds_east: int
  template expect(c: char) =
    if pos >= input.len or input[pos] != c: return false
    inc pos
  if not input.digits(pos, 4, year): return false
  expect '-'
  if not input.digits(pos, 2, month): return false
  expect '-'
  if not input.digits(pos, 2, day): return false
  if month notin 1 .. 12 or day notin 1 .. getDaysInMonth(Month(month), year):
    return false
  if pos < input.len:
    let separator = input[pos]
    if separator notin {' ', 'T'}: return false
    inc pos
    if not input.digits(pos, 2, hour): return false
    expect ':'
    if not input.digits(pos, 2, minute): return false
    expect ':'
    if not input.digits(pos, 2, second): return false
    if hour > 23 or minute > 59 or second > 60: return false
    if pos + 1 < input.len and input[pos] == '.' and input[pos + 1] in Digits:
      inc pos
      var unit = 100_000_000
      while pos < input.len and input[pos] in Digits:
        nanosecond += (ord(input[pos]) - ord('0')) * unit
        unit = unit div 10
        inc pos
    if pos < input.len or separator == 'T':
      if separator == ' ' and pos < input.len and input[pos] == ' ': inc pos
      if not input.parse_offset(pos, seconds_east): return false
  if pos != input.len: return false
  dt = dateTime(year, Month(month), day, hour, minute, min(second, 59), nanosecond,
                fixed_offset(seconds_east))
  if second == 60: dt += initDuration(seconds = 1)    # a leap second
  true

proc parse_date(input: string, dt: var DateTime): bool =
  if parse_iso(input, dt): return true
  # Nothing but a month's name is left to look for, and every format that does
  # not match raises, which is most of what a failed parse costs.
  if input.len == 0 or not input.anyIt(it in Letters): return false
  for fmt in with_month_name:
    try:
      dt = parse(input, fmt, utc())
      return true
    except CatchableError:
      discard
  false

proc padded(value, width: int, pad: char): string =
  ## A number at least this wide, unless pad is '\0'. The sign goes before
  ## zeros and after spaces.
  var room = if pad == '\0': 0 else: width - ord(value < 0) - 1
  var rest = abs(value) div 10
  while rest > 0:
    dec room
    rest = rest div 10
  if value < 0 and pad != ' ': result.add '-'
  for _ in 1 .. room: result.add pad
  if value < 0 and pad == ' ': result.add '-'
  result.addInt abs(value)

proc liquid_date_format(dt: DateTime, format: string): string

proc directive(dt: DateTime, conversion: char, flags: set[char], colons, width: int,
               text: var string): bool =
  ## What Ruby's strftime writes for one directive. False when it is none.
  ##
  ## A flag before the letter changes how it is written: '-' leaves out the
  ## padding, '0' and '_' pad with zeros and with spaces, '^' is upper case and
  ## '#' swaps the case. A number after the flags is the width to pad to.
  proc number(value, digits: int, pad = '0'): string =
    let pad = if '-' in flags: '\0' elif '_' in flags: ' ' elif '0' in flags: '0' else: pad
    padded(value, (if width > 0: width else: digits), pad)
  let hour12 = if dt.hour mod 12 == 0: 12 else: dt.hour mod 12
  # Ruby counts the weekdays from Sunday, Nim from Monday
  let sunday0 = (ord(dt.weekday) + 1) mod 7
  var numeric = true
  case conversion
  of 'Y': text = number(dt.year, 4)
  of 'C': text = number(dt.year div 100, 2)
  of 'y': text = number(dt.year mod 100, 2)
  of 'm': text = number(ord(dt.month), 2)
  of 'd': text = number(dt.monthday, 2)
  of 'e': text = number(dt.monthday, 2, ' ')
  of 'j': text = number(dt.yearday + 1, 3)
  of 'H': text = number(dt.hour, 2)
  of 'k': text = number(dt.hour, 2, ' ')
  of 'I': text = number(hour12, 2)
  of 'l': text = number(hour12, 2, ' ')
  of 'M': text = number(dt.minute, 2)
  of 'S': text = number(dt.second, 2)
  of 's': text = number(dt.toTime.toUnix.int, 1)
  of 'u': text = number(if sunday0 == 0: 7 else: sunday0, 1)
  of 'w': text = number(sunday0, 1)
  of 'U': text = number((dt.yearday + 7 - sunday0) div 7, 2)
  of 'W': text = number((dt.yearday + 7 - ord(dt.weekday)) div 7, 2)
  of 'V': text = number(dt.getIsoWeekAndYear.isoweek.int, 2)
  of 'G': text = number(dt.getIsoWeekAndYear.isoyear.int, 4)
  of 'g': text = number(dt.getIsoWeekAndYear.isoyear.int mod 100, 2)
  of 'L', 'N':
    # A fraction: the width is how many of its digits to write
    let digits = if width > 0: width elif conversion == 'L': 3 else: 9
    text = alignLeft(align($dt.nanosecond, 9, '0'), digits, '0')[0 ..< digits]
  of 'z': text = offset_text(-dt.utcOffset, colon = colons > 0)
  else: numeric = false
  if numeric: return true

  case conversion
  of 'b', 'h': text = dt.format("MMM")
  of 'B': text = dt.format("MMMM")
  of 'a': text = dt.format("ddd")
  of 'A': text = dt.format("dddd")
  of 'p':
    text = if dt.hour < 12: "AM" else: "PM"
    if '#' in flags: text = text.toLowerAscii    # the one whose case it swaps
  of 'P': text = if dt.hour < 12: "am" else: "pm"
  # Ruby has no name for a numeric offset other than UTC's, and prints
  # nothing.
  of 'Z':
    if dt.utcOffset != 0: return true
    text = if '#' in flags: "utc" else: "UTC"
  of 'D', 'x': text = dt.liquid_date_format("%m/%d/%y")
  of 'F': text = dt.liquid_date_format("%Y-%m-%d")
  of 'T', 'X': text = dt.liquid_date_format("%H:%M:%S")
  of 'R': text = dt.liquid_date_format("%H:%M")
  of 'r': text = dt.liquid_date_format("%I:%M:%S %p")
  of 'c': text = dt.liquid_date_format("%a %b %e %H:%M:%S %Y")
  of 'v': text = dt.liquid_date_format("%e-%^b-%Y")
  of 'n': text = "\n"
  of 't': text = "\t"
  of '%': text = "%"
  else: return false
  if '^' in flags or ('#' in flags and conversion in {'a', 'A', 'b', 'B', 'h', 'P'}):
    text = text.toUpperAscii
  if '-' notin flags: text = align(text, width, if '0' in flags: '0' else: ' ')
  true

proc liquid_date_format(dt: DateTime, format: string): string =
  ## Format a DateTime with Liquid/strftime format directives. What is not one
  ## passes through as it is.
  # No date is wider than this, and a typing error should not fill the memory
  const max_width = 1024
  var i = 0
  while i < format.len:
    if format[i] != '%':
      result.add(format[i])
      inc i
      continue
    let start = i
    inc i
    var
      flags: set[char]
      width, colons: int
    while i < format.len and format[i] in {'-', '0', '_', '^', '#'}:
      flags.incl(format[i])
      inc i
    while i < format.len and format[i] in Digits:
      width = min(width * 10 + ord(format[i]) - ord('0'), max_width)
      inc i
    while i < format.len and format[i] == ':':
      inc colons
      inc i
    var text: string
    if i < format.len and (colons == 0 or (colons == 1 and format[i] == 'z')) and
       dt.directive(format[i], flags, colons, width, text):
      result.add(text)
      inc i
    else:
      # Only the '%': the rest may hold a directive of its own
      result.add('%')
      i = start + 1

# Formats a date according to a specified format
create_filter:
  proc date(value: VMValue, args: varargs[VMValue]): VMValue =
    if args.len < 1:
      raise newException(ValueError, "date filter requires 1 argument (format)")
    if args.len > 1:
      raise newException(ValueError, "date filter takes at most 1 argument")

    # If format argument is undefined/null, return original value
    if args[0].kind != vmString:
      result = value
      return

    let format = args[0].stringVal

    var dt: DateTime

    case value.kind
    of vmInt:
      # Treat as Unix timestamp
      try:
        dt = fromUnix(value.intVal).utc
      except:
        result = value
        return
    of vmString:
      let input = value.stringVal
      # Try parsing as Unix timestamp (non-negative only)
      var parsedAsTimestamp = false
      # Only a string of digits can be one: trying "2024-01-07" raised.
      # Underscores are what parseBiggestInt also takes.
      if input.len > 0 and input[0] in {'0'..'9'} and
         input.allCharsInSet({'0'..'9', '_'}):
        try:
          let timestamp = parseBiggestInt(input)
          dt = fromUnix(timestamp).utc
          parsedAsTimestamp = true
        except:
          discard
      if not parsedAsTimestamp and not parse_date(input, dt):
        result = value
        return
    else:
      result = value
      return

    try:
      result = VMValue(kind: vmString, stringVal: liquid_date_format(dt, format))
    except:
      result = value

# Adds time to a date
create_filter:
  proc date_add(value: VMValue, args: varargs[VMValue]): VMValue =
    if args.len < 2:
      raise newException(ValueError, "date_add filter requires 2 arguments (amount, unit)")
    
    let amount = if args[0].kind == vmInt: args[0].intVal.int else: 0
    let unit = if args[1].kind == vmString: args[1].stringVal else: "days"
    
    var input: string
    case value.kind
    of vmString:
      input = value.stringVal
    else:
      result = value
      return
    
    try:
      var dt: DateTime
      if not parse_date(input, dt):
        return value

      let newDt = case unit.toLower()
      of "seconds", "second", "s":
        dt + initDuration(seconds = amount)
      of "minutes", "minute", "m":
        dt + initDuration(minutes = amount)
      of "hours", "hour", "h":
        dt + initDuration(hours = amount)  
      of "days", "day", "d":
        dt + initDuration(days = amount)
      of "weeks", "week", "w":
        dt + initDuration(weeks = amount)
      of "months", "month":
        dt + initTimeInterval(months = amount)
      of "years", "year", "y":
        dt + initTimeInterval(years = amount)
      else:
        dt
      
      result = VMValue(kind: vmString, stringVal: newDt.format("yyyy-MM-dd'T'HH:mm:sszzz"))
    except:
      result = value