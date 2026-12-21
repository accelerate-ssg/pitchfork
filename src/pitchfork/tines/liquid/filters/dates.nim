import times, strutils
import ../../../values

const
  with_offset = initTimeFormat("yyyy-MM-dd'T'HH:mm:sszzz")
  without_offset = [initTimeFormat("yyyy-MM-dd HH:mm:ss"),
                    initTimeFormat("yyyy-MM-dd"),
                    initTimeFormat("MMMM d, yyyy"), initTimeFormat("MMMM dd, yyyy"),
                    initTimeFormat("MMM d, yyyy"), initTimeFormat("MMM dd, yyyy"),
                    initTimeFormat("d MMMM yyyy"), initTimeFormat("dd MMMM yyyy")]

proc offset_text(seconds_east: int, colon: bool): string =
  result = if seconds_east < 0: "-" else: "+"
  result.add intToStr(abs(seconds_east) div 3600, 2)
  if colon:
    result.add ':'
  result.add intToStr(abs(seconds_east) div 60 mod 60, 2)

proc fixed_offset(seconds_east: int): Timezone =
  if seconds_east == 0:
    return utc()
  let west = -seconds_east
  proc zoned(time: Time): ZonedTime =
    ZonedTime(time: time, utcOffset: west, isDst: false)
  proc zoned_from_wall_clock(wall_clock: Time): ZonedTime =
    ZonedTime(time: wall_clock + initDuration(seconds = west), utcOffset: west, isDst: false)
  newTimezone(offset_text(seconds_east, colon = true), zoned, zoned_from_wall_clock)

proc parse_date(input: string, dt: var DateTime): bool =
  ## A time with an offset keeps it, as Ruby's `Time.parse` does. One without
  ## is taken as written, where Ruby would take the server's zone.
  try:
    dt = parse(input, with_offset, utc())
    # `parse` converts a parsed offset into the zone it is given, so the
    # offset is read back from the text: "Z" or a trailing "+hh:mm".
    if not input.endsWith("Z"):
      let offset = input[^6..^1]
      let seconds = parseInt(offset[1..2]) * 3600 + parseInt(offset[4..5]) * 60
      dt = dt.toTime.inZone(fixed_offset(if offset[0] == '-': -seconds else: seconds))
    return true
  except CatchableError:
    discard
  for fmt in without_offset:
    try:
      dt = parse(input, fmt, utc())
      return true
    except CatchableError:
      discard

proc liquid_date_format(dt: DateTime, format: string): string =
  ## Format a DateTime with Liquid/strftime format directives.
  ## Processes directives one at a time, building the output string directly.
  result = ""
  var i = 0

  while i < format.len:
    if format[i] == '%' and i + 1 < format.len:
      case format[i + 1]
      of '%':
        result.add('%')
        i += 2
      of 's':
        result.add($dt.toTime.toUnix)
        i += 2
      of 'Y':
        result.add(dt.format("yyyy"))
        i += 2
      of 'm':
        result.add(dt.format("MM"))
        i += 2
      of 'd':
        result.add(dt.format("dd"))
        i += 2
      of 'H':
        result.add(dt.format("HH"))
        i += 2
      of 'M':
        result.add(dt.format("mm"))
        i += 2
      of 'S':
        result.add(dt.format("ss"))
        i += 2
      of 'b':
        result.add(dt.format("MMM"))
        i += 2
      of 'B':
        result.add(dt.format("MMMM"))
        i += 2
      of 'y':
        result.add(dt.format("yy"))
        i += 2
      of 'I':
        result.add(dt.format("hh"))
        i += 2
      of 'p':
        result.add(dt.format("tt"))
        i += 2
      of 'P':
        result.add(if dt.hour < 12: "am" else: "pm")
        i += 2
      of 'A':
        result.add(dt.format("dddd"))
        i += 2
      of 'a':
        result.add(dt.format("ddd"))
        i += 2
      of 'e':
        result.add(align($dt.monthday, 2))
        i += 2
      of 'j':
        result.add(align($(dt.yearday + 1), 3, '0'))
        i += 2
      of 'Z':
        # Ruby has no name for a numeric offset other than UTC's, and prints
        # nothing.
        if dt.utcOffset == 0:
          result.add("UTC")
        i += 2
      of 'z':
        result.add(offset_text(-dt.utcOffset, colon = false))
        i += 2
      of ':':
        if i + 2 < format.len and format[i + 2] == 'z':
          result.add(offset_text(-dt.utcOffset, colon = true))
          i += 3
        else:
          result.add(format[i..i+1])
          i += 2
      else:
        # Unknown directive — pass through as-is
        result.add(format[i..i+1])
        i += 2
    else:
      result.add(format[i])
      i += 1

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
      if input.len > 0 and input[0] in {'0'..'9'}:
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