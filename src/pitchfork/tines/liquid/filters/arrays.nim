import sequtils, algorithm, strutils, tables, sets
import arena_context_store
import ../../../values
import ../../../lazy_values

# Most filters here only rearrange a list, or look at one field of each
# element. Registered lazy, they read that much of an arena and hand the
# elements on unread, so a page depends on what it shows of them and not on
# everything they hold. join, and sort and uniq without a field, compare or
# print whole elements and take whole values.
#
# After `elements`, a vmNode is an object. An element of the result can
# still be a lazy array, so ask `kind_of` about those.

proc natural_key*(v: VMValue): string =
  ## Comparison text for sort_natural. Same as rendering except for
  ## objects: rendering collapses every object to "{}", which would make
  ## them all compare equal, so spell out the pairs the way the reference
  ## implementation's Hash#to_s does.
  if v.kind != vmObject:
    return to_string(v)
  var pairs: seq[string] = @[]
  for key, item in v.objectVal:
    let rendered = if item.kind == vmString: "\"" & item.stringVal & "\""
                   else: to_string(item)
    pairs.add("\"" & key & "\"=>" & rendered)
  result = "{" & pairs.join(", ") & "}"


# Returns the first element of an array or first key-value pair of an object
proc first_filter(arena: ptr Arena, value: VMValue, args: varargs[VMValue]): VMValue =
  if args.len != 0:
    raise newException(ValueError, "first filter takes no arguments")
  if value.kind == vmNode and arena.kind_of(value) == vmArray:
    # Only this edge: a longer list still starts with the same element.
    return wrap_arena_node(arena[], arena[].arrGetOrMiss(NodeId(value.nodeVal), 0))
  let value = arena.expand_node(value)
  case value.kind
  of vmArray:
    if value.arrayVal.len > 0: return value.arrayVal[0]
  of vmObject:
    for k, v in value.objectVal:
      return VMValue(kind: vmArray, arrayVal: @[
        VMValue(kind: vmString, stringVal: k), v])
  of vmNode:
    let id = NodeId(value.nodeVal)
    return VMValue(kind: vmArray, arrayVal: @[
      VMValue(kind: vmString, stringVal: arena[].objGetKey(id, 0)),
      wrap_arena_node(arena[], arena[].objGetVal(id, 0))])
  of vmString:
    return value.stringVal.first_character()
  else: discard
  VMValue(kind: vmNull)

register_lazy_filter("first", first_filter)
nil_result_filters.incl("first")

# Returns the last element of an array
proc last_filter(arena: ptr Arena, value: VMValue, args: varargs[VMValue]): VMValue =
  if args.len != 0:
    raise newException(ValueError, "last filter takes no arguments")
  if value.kind == vmNode and arena.kind_of(value) == vmArray:
    let
      id = NodeId(value.nodeVal)
      length = arena[].arrLen(id)
    if length > 0:
      return wrap_arena_node(arena[], arena[].arrGet(id, length - 1))
  elif value.kind == vmArray and value.arrayVal.len > 0:
    return value.arrayVal[^1]
  elif value.kind == vmString:
    return value.stringVal.last_character()
  VMValue(kind: vmNull)

register_lazy_filter("last", last_filter)
nil_result_filters.incl("last")

# Joins the elements of an array into a string separated by a delimiter
create_filter:
  proc join(value: VMValue, args: varargs[VMValue]): VMValue =
    if args.len > 1:
      raise newException(ValueError, "join filter takes at most 1 argument")
    if value.kind != vmArray:
      return value

    let delimiter = if args.len > 0:
      to_string(args[0])  # Convert any type to string; null → ""
    else:
      " "

    # Flatten nested arrays (Ruby's Array#join behavior)
    proc flatten_items(items: seq[VMValue]): seq[VMValue] =
      for item in items:
        if item.kind == vmArray:
          result.add(flatten_items(item.arrayVal))
        else:
          result.add(item)

    let flat = flatten_items(value.arrayVal)
    let joined = flat.mapIt(to_string(it)).join(delimiter)
    result = VMValue(kind: vmString, stringVal: joined)

# Returns the size of an array or string or object
proc size_filter(arena: ptr Arena, value: VMValue, args: varargs[VMValue]): VMValue =
  if args.len != 0:
    raise newException(ValueError, "size filter takes no arguments")
  let size = case value.kind
    of vmArray: value.arrayVal.len
    of vmString: value.stringVal.len
    of vmObject: value.objectVal.len
    of vmNode:
      let id = NodeId(value.nodeVal)
      if arena.kind_of(value) == vmArray: arena[].arrLen(id)
      else: arena[].objLen(id)
    else: 0
  VMValue(kind: vmInt, intVal: size.int64)

register_lazy_filter("size", size_filter)

proc sort_on(items, keys: seq[VMValue],
             compare: proc(a, b: VMValue): int): VMValue =
  ## The items in the order of their keys. The keys are read up front, once
  ## each, and not again for every comparison.
  var pairs = newSeqOfCap[(VMValue, VMValue)](items.len)
  for i, item in items: pairs.add((keys[i], item))
  pairs.sort(proc(a, b: (VMValue, VMValue)): int = compare(a[0], b[0]))
  result = VMValue(kind: vmArray, arrayVal: newSeqOfCap[VMValue](items.len))
  for pair in pairs: result.arrayVal.add(pair[1])

proc field_keys(arena: ptr Arena, items: seq[VMValue], name: string): seq[VMValue] =
  ## The named field of each item, null where there is none. Whole, because
  ## a comparison may look at all of it.
  for item in items:
    let key = arena.field(item, name)
    result.add(if key.isNil: VMValue(kind: vmNull) else: arena.materialize(key))

proc compare_fields(a, b: VMValue): int =
  if a.kind == vmString and b.kind == vmString:
    cmp(a.stringVal, b.stringVal)
  elif a.kind == vmInt and b.kind == vmInt:
    cmp(a.intVal, b.intVal)
  elif a.kind == vmFloat and b.kind == vmFloat:
    cmp(a.floatVal, b.floatVal)
  else:
    cmp(to_string(a), to_string(b))

proc compare_nulls_last(a, b: VMValue): int =
  if a.kind == vmNull and b.kind == vmNull: 0
  elif a.kind == vmNull: 1
  elif b.kind == vmNull: -1
  else: compare_fields(a, b)

# Sorts an array in ascending order
proc sort_filter(arena: ptr Arena, value: VMValue, args: varargs[VMValue]): VMValue =
  if args.len > 1:
    raise newException(ValueError, "sort filter takes at most 1 argument")

  # With a property, order by that field of each element
  if args.len > 0 and args[0].kind == vmString:
    let value = arena.elements(value)
    if value.kind != vmArray:
      return value
    return sort_on(value.arrayVal,
                   arena.field_keys(value.arrayVal, args[0].stringVal),
                   compare_nulls_last)

  let value = arena.materialize(value)
  if value.kind != vmArray:
    return value
  var sorted = value.arrayVal

  # No property argument - direct sort
  # Check for incompatible types before sorting
  if sorted.len > 1:
    var hasString = false
    var hasNumeric = false
    var hasBool = false
    var hasComplex = false

    for item in sorted:
      case item.kind:
      of vmString:
        hasString = true
      of vmInt, vmFloat:
        hasNumeric = true
      of vmBool:
        hasBool = true
      of vmArray, vmObject:
        hasComplex = true
      else:
        discard

    # If we have complex types mixed with primitives, that's incompatible
    if hasComplex and (hasString or hasNumeric or hasBool):
      raise newException(ValueError, "Cannot sort array with incompatible types")

    # Arrays are also incompatible for direct sorting
    if hasComplex:
      var hasArray = false
      for item in sorted:
        if item.kind == vmArray:
          hasArray = true
          break
      if hasArray:
        raise newException(ValueError, "Cannot sort array with incompatible types")

  sorted.sort(proc(a, b: VMValue): int =
    # Compare based on types
    if a.kind == vmString and b.kind == vmString:
      return cmp(a.stringVal, b.stringVal)
    elif a.kind == vmInt and b.kind == vmInt:
      return cmp(a.intVal, b.intVal)
    elif a.kind == vmFloat and b.kind == vmFloat:
      return cmp(a.floatVal, b.floatVal)
    elif a.kind == vmBool and b.kind == vmBool:
      return cmp(a.boolVal, b.boolVal)
    # Mixed numeric types
    elif a.kind in [vmInt, vmFloat] and b.kind in [vmInt, vmFloat]:
      let aFloat = if a.kind == vmInt: a.intVal.float else: a.floatVal
      let bFloat = if b.kind == vmInt: b.intVal.float else: b.floatVal
      return cmp(aFloat, bFloat)
    else:
      # Different types - sort by string representation
      return cmp(to_string(a), to_string(b))
  )

  result = VMValue(kind: vmArray, arrayVal: sorted)

register_lazy_filter("sort", sort_filter)

# Reverses an array
proc reverse_filter(arena: ptr Arena, value: VMValue, args: varargs[VMValue]): VMValue =
  if args.len > 0:
    raise newException(ValueError, "reverse filter takes no arguments")
  let value = arena.elements(value)
  case value.kind
  of vmArray:
    var reversed = value.arrayVal
    reversed.reverse()
    VMValue(kind: vmArray, arrayVal: reversed)
  of vmString:
    var reversed = value.stringVal
    reversed.reverse()
    VMValue(kind: vmString, stringVal: reversed)
  else:
    value

register_lazy_filter("reverse", reverse_filter)

# Maps an attribute from each object in an array
proc add_mapped(arena: ptr Arena, item: VMValue, name: string,
                into: var seq[VMValue]) =
  let item = arena.elements(item)
  if item.kind == vmArray:
    for nested in item.arrayVal: arena.add_mapped(nested, name, into)
  else:
    let found = if name == "": nil else: arena.field(item, name)
    into.add(if found.isNil: VMValue(kind: vmNull) else: found)

proc map_filter(arena: ptr Arena, value: VMValue, args: varargs[VMValue]): VMValue =
  if args.len != 1:
    raise newException(ValueError, "map filter requires exactly 1 argument (property name)")

  # An undefined or non-string property name never matches anything
  let propName = if args[0].kind == vmString: args[0].stringVal else: ""

  let value = arena.elements(value)
  let items = case value.kind
    of vmArray: value.arrayVal
    of vmObject, vmNode: @[value]  # A single object is a list of one
    else:
      raise newException(ValueError, "map filter can only be applied to arrays or objects")

  # Numbers, strings, etc. can't be mapped
  for item in items:
    if item.kind notin {vmObject, vmArray, vmNode}:
      raise newException(ValueError, "map filter requires all items to be objects or arrays")

  result = VMValue(kind: vmArray)
  for item in items: arena.add_mapped(item, propName, result.arrayVal)

register_lazy_filter("map", map_filter)

# Removes nil values from an array, optionally by property
proc compact_filter(arena: ptr Arena, value: VMValue, args: varargs[VMValue]): VMValue =
  # Check argument count first, regardless of value type
  if args.len > 1:
    raise newException(ValueError, "compact filter takes at most 1 argument")

  # If value is not an array, wrap in array (non-null values pass through)
  let value = arena.elements(value)
  if value.kind != vmArray:
    return VMValue(kind: vmArray,
                   arrayVal: if value.kind == vmNull: @[] else: @[value])

  if args.len == 1 and args[0].kind != vmString:
    return value

  result = VMValue(kind: vmArray)
  for item in value.arrayVal:
    let keep =
      if args.len == 0: item.kind != vmNull
      elif arena.kind_of(item) != vmObject: true  # no field to go by
      else:
        let found = arena.field(item, args[0].stringVal)
        not found.isNil and found.kind != vmNull
    if keep: result.arrayVal.add(item)

register_lazy_filter("compact", compact_filter)

# Concatenates arrays
proc add_flat(arena: ptr Arena, item: VMValue, into: var seq[VMValue]) =
  let item = arena.elements(item)
  if item.kind == vmArray:
    for nested in item.arrayVal:
      if nested.kind in {vmArray, vmNode}: arena.add_flat(nested, into)
      else: into.add(nested)
  else:
    into.add(item)

proc concat_filter(arena: ptr Arena, value: VMValue, args: varargs[VMValue]): VMValue =
  if args.len == 0:
    raise newException(ValueError, "concat filter requires at least 1 argument")

  # Convert left value to array, flattening nested arrays
  result = VMValue(kind: vmArray)
  if value.kind != vmNull: arena.add_flat(value, result.arrayVal)
  # The arguments must be arrays, and join as they are
  for arg in args:
    if arg.kind == vmNull:
      raise newException(ValueError, "concat filter argument is undefined or null")
    let list = arena.elements(arg)
    if list.kind != vmArray:
      raise newException(ValueError, "concat filter arguments must be arrays")
    result.arrayVal.add(list.arrayVal)

register_lazy_filter("concat", concat_filter)

# Returns unique elements from an array
proc uniq_filter(arena: ptr Arena, value: VMValue, args: varargs[VMValue]): VMValue =
  if args.len > 1:
    raise newException(ValueError, "uniq filter takes at most 1 argument")

  # Without a property the elements are compared whole
  let by_field = args.len == 1 and args[0].kind == vmString
  let value = if by_field: arena.elements(value) else: arena.materialize(value)
  if value.kind != vmArray:
    return value

  result = VMValue(kind: vmArray)
  var seenKeys: seq[string] = @[]
  for item in value.arrayVal:
    let key =
      if by_field:
        let found = arena.field(item, args[0].stringVal)
        if found.isNil: "\x00__nil__"  # Sentinel for missing property
        else: to_string(arena.materialize(found))
      else:
        # Build a unique key: kind + string representation
        $item.kind & ":" & to_string(item)
    if key notin seenKeys:
      seenKeys.add(key)
      result.arrayVal.add(item)

register_lazy_filter("uniq", uniq_filter)

proc field_matches(found, target: VMValue): bool =
  ## Whether a field, nil when there is none, is the one a filter asks for.
  ## Without a target, or with an undefined one, any truthy value will do.
  if found.isNil or found.kind == vmNull: false
  elif target.kind == vmNull: found.kind != vmBool or found.boolVal
  elif found.kind != target.kind: false
  else:
    # A list or an object never matches, lazy or not
    case found.kind
    of vmBool: found.boolVal == target.boolVal
    of vmInt: found.intVal == target.intVal
    of vmFloat: found.floatVal == target.floatVal
    of vmString: found.stringVal == target.stringVal
    else: false

# Filters array based on a property value
proc where_filter(arena: ptr Arena, value: VMValue, args: varargs[VMValue]): VMValue =
  # Check for empty or undefined value first
  if value.kind == vmNull:
    return VMValue(kind: vmArray, arrayVal: @[])

  let value = arena.elements(value)
  if value.kind != vmArray:
    raise newException(ValueError, "where filter can only be applied to arrays")

  if args.len > 2:
    raise newException(ValueError, "where filter takes at most 2 arguments")

  if args.len < 1:
    raise newException(ValueError, "where filter requires at least 1 argument (property name)")

  # Handle undefined/null first argument
  if args[0].kind == vmNull:
    return VMValue(kind: vmArray, arrayVal: @[])

  if args[0].kind != vmString:
    raise newException(ValueError, "where filter requires at least 1 argument (property name)")

  let propName = args[0].stringVal
  let target = if args.len == 2: args[1] else: VMValue(kind: vmNull)

  result = VMValue(kind: vmArray, arrayVal: @[])
  for item in value.arrayVal:
    if arena.field(item, propName).field_matches(target): result.arrayVal.add(item)

register_lazy_filter("where", where_filter)

# reject, has, find and find_index ask one question of each item: does it have
# the property, or, with a second argument, is the property that value? An item
# that is no object is its own property: a string matches when it contains the
# text asked for, a number when it is the number.
type Question = object
  items: seq[VMValue]
  wanted, target: VMValue

proc question(arena: ptr Arena, name: string, value: VMValue,
              args: openArray[VMValue]): Question =
  if args.len notin 1 .. 2:
    raise newException(ValueError, name & " filter takes 1 or 2 arguments")
  result.wanted = args[0]
  result.target = if args.len == 2: args[1] else: VMValue(kind: vmNull)
  # Nested lists count as one, and anything else as a list of itself
  if value.kind != vmNull: arena.add_flat(value, result.items)

proc matches(arena: ptr Arena, q: Question, item: VMValue): bool =
  case item.kind
  of vmObject, vmNode:
    q.wanted.kind == vmString and
      arena.field(item, q.wanted.stringVal).field_matches(q.target)
  of vmString:
    q.wanted.kind == vmString and q.wanted.stringVal in item.stringVal and
      q.wanted.field_matches(q.target)
  of vmInt, vmFloat:
    if q.wanted.kind == vmString:
      raise newException(ValueError,
        "cannot select the property '" & q.wanted.stringVal & "' of a number")
    q.wanted.kind != vmNull and item.field_matches(q.wanted) and
      item.field_matches(q.target)
  else: false

# The items where does not pick
proc reject_filter(arena: ptr Arena, value: VMValue, args: varargs[VMValue]): VMValue =
  let q = arena.question("reject", value, args)
  result = VMValue(kind: vmArray)
  if q.wanted.kind == vmNull: return    # an undefined property, as for where
  for item in q.items:
    if not arena.matches(q, item): result.arrayVal.add(item)

register_lazy_filter("reject", reject_filter)

proc first_match(arena: ptr Arena, q: Question): int =
  ## Reads no further than the first item that matches.
  for i, item in q.items:
    if arena.matches(q, item): return i
  -1

# Whether any item matches
proc has_filter(arena: ptr Arena, value: VMValue, args: varargs[VMValue]): VMValue =
  VMValue(kind: vmBool, boolVal: arena.first_match(arena.question("has", value, args)) >= 0)

register_lazy_filter("has", has_filter)

# The first item that matches, or nil
proc find_filter(arena: ptr Arena, value: VMValue, args: varargs[VMValue]): VMValue =
  let q = arena.question("find", value, args)
  let i = arena.first_match(q)
  if i < 0: VMValue(kind: vmNull) else: q.items[i]

register_lazy_filter("find", find_filter)
nil_result_filters.incl("find")

# The position of the first item that matches, or nil
proc find_index_filter(arena: ptr Arena, value: VMValue, args: varargs[VMValue]): VMValue =
  let i = arena.first_match(arena.question("find_index", value, args))
  if i < 0: VMValue(kind: vmNull) else: VMValue(kind: vmInt, intVal: i.int64)

register_lazy_filter("find_index", find_index_filter)
nil_result_filters.incl("find_index")

# Sorts an array by a property of each element
proc sort_by_filter(arena: ptr Arena, value: VMValue, args: varargs[VMValue]): VMValue =
  let value = arena.elements(value)
  if value.kind != vmArray:
    return value

  if args.len != 1 or args[0].kind != vmString:
    raise newException(ValueError, "sort_by filter requires exactly 1 string argument (property name)")

  sort_on(value.arrayVal, arena.field_keys(value.arrayVal, args[0].stringVal),
          compare_fields)

register_lazy_filter("sort_by", sort_by_filter)

# Sorts an array using natural sort order
proc sort_natural_filter(arena: ptr Arena, value: VMValue, args: varargs[VMValue]): VMValue =
  if args.len > 1:
    raise newException(ValueError, "sort_natural filter takes at most 1 argument")

  # A property argument sorts by that key; without one — including when
  # the argument is an undefined variable — the elements compare on their
  # own text. Either way the comparison ignores case and puts nils last.
  let propName = if args.len > 0 and args[0].kind == vmString: args[0].stringVal else: ""
  let value = if propName.len > 0: arena.elements(value) else: arena.materialize(value)
  if value.kind != vmArray:
    return value

  var keys = if propName.len > 0: arena.field_keys(value.arrayVal, propName)
             else: value.arrayVal
  for key in keys.mitems:
    if key.kind != vmNull:
      key = VMValue(kind: vmString, stringVal: natural_key(key))
  sort_on(value.arrayVal, keys, proc(a, b: VMValue): int =
    if a.kind == vmNull or b.kind == vmNull: compare_nulls_last(a, b)
    else: cmpIgnoreCase(a.stringVal, b.stringVal))

register_lazy_filter("sort_natural", sort_natural_filter)

# Sums all numeric values in an array
type Total = object
  ints: int64
  floats: float64
  has_float: bool

proc add_to(arena: ptr Arena, total: var Total, val: VMValue) =
  case val.kind
  of vmInt:
    total.ints += val.intVal
    total.floats += val.intVal.float
  of vmFloat:
    total.has_float = true
    total.floats += val.floatVal
  of vmString:
    try:
      if '.' in val.stringVal:
        total.has_float = true
        total.floats += val.stringVal.parseFloat()
      else:
        let parsed = val.stringVal.parseInt()
        total.ints += parsed
        total.floats += parsed.float
    except:
      discard
  of vmArray:
    # Recursively sum nested arrays
    for nested in val.arrayVal: arena.add_to(total, nested)
  of vmNode:
    let list = arena.elements(val)
    if list.kind == vmArray: arena.add_to(total, list)
  else:
    discard

proc sum_filter(arena: ptr Arena, value: VMValue, args: varargs[VMValue]): VMValue =
  if args.len > 1:
    raise newException(ValueError, "sum filter takes at most 1 argument")
  let value = arena.elements(value)
  if value.kind != vmArray:
    return VMValue(kind: vmInt, intVal: 0)

  let propName = if args.len > 0 and args[0].kind == vmString: args[0].stringVal else: ""

  # If property name is specified, validate that all items are objects
  if propName != "":
    for item in value.arrayVal:
      if arena.kind_of(item) != vmObject:
        raise newException(ValueError, "sum filter with property argument requires all items to be objects")

  var total: Total
  if propName == "":
    arena.add_to(total, value)
  else:
    for item in value.arrayVal:
      let val = arena.field(item, propName)
      if not val.isNil: arena.add_to(total, val)

  if total.has_float:
    VMValue(kind: vmFloat, floatVal: total.floats)
  else:
    VMValue(kind: vmInt, intVal: total.ints)

register_lazy_filter("sum", sum_filter)
