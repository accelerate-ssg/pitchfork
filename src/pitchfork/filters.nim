import tables

import arena_context_store
import lazy_values
import values

# VMValue version of apply_filter
proc apply_filter*(value: VMValue, filter_name: string, args: seq[VMValue]): VMValue =
  ## Apply a filter to a VMValue. Raises on filter errors.
  ## An unknown filter renders as the empty string.
  ##
  ## One probe of the registry, not two: `notin` followed by `[]` hashed
  ## the name and walked the table twice for every filter call.
  values.filters.withValue(filter_name, handler):
    result = handler[](value, args)
    # A filter returning null renders as the empty string
    if result.kind == vmNull:
      result = VMValue(kind: vmString, stringVal: "")
    return
  VMValue(kind: vmString, stringVal: "")

proc may_hold_lazy(value: VMValue, args: seq[VMValue]): bool =
  const containers = {vmNode, vmArray, vmObject}
  if value.kind in containers: return true
  for arg in args:
    if arg.kind in containers: return true

proc apply_filter*(arena: ptr Arena, value: VMValue, filter_name: string,
                   args: sink seq[VMValue]): VMValue =
  ## Apply a filter to values that may be lazy. A lazy filter reads what it
  ## needs of them; every other filter has no arena, and gets whole values.
  ## Between scalars there is nothing to read, and no second registry to
  ## look in.
  if arena == nil or not may_hold_lazy(value, args):
    return apply_filter(value, filter_name, args)
  values.lazy_filters.withValue(filter_name, handler):
    result = handler[](arena, value, args)
    if result.kind == vmNull:
      result = VMValue(kind: vmString, stringVal: "")
    return
  for arg in args.mitems: arg = arena.materialize(arg)
  apply_filter(arena.materialize(value), filter_name, args)
