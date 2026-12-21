import tables, sets

import arena_context_store
import lazy_values
import values

proc null_as_empty(value: VMValue, filter_name: string): VMValue {.inline.} =
  if value.kind == vmNull and filter_name notin values.nil_result_filters:
    VMValue(kind: vmString, stringVal: "")
  else:
    value

# VMValue version of apply_filter
proc apply_filter*(value: VMValue, filter_name: string, args: seq[VMValue]): VMValue =
  ## Apply a filter to a VMValue. Raises on filter errors.
  ## An unknown filter renders as the empty string.
  ##
  ## One probe of the registry, not two: `notin` followed by `[]` hashed
  ## the name and walked the table twice for every filter call.
  values.filters.withValue(filter_name, handler):
    return handler[](value, args).null_as_empty(filter_name)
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
    return handler[](arena, value, args).null_as_empty(filter_name)
  for arg in args.mitems: arg = arena.materialize(arg)
  apply_filter(arena.materialize(value), filter_name, args)
