# Lazy values: reading an arena context store a step at a time
# ============================================================
# Container nodes travel through the VM as vmNode — just a NodeId — and
# resolve against the arena on access, so an alias like
# {% assign s = site %} costs nothing and s.title records the same
# precise edge read site.title would. Scalars are always wrapped
# eagerly, so every numeric, string, bool and null code path in the VM
# behaves identically whether a value came from the arena or not.
#
# The VM and the lazy filters share these. Each passes an eager value
# through, so one filter body serves both kinds of context, and with no
# vmNode in sight the arena may be nil. Every read lands in the arena's
# access log: what a proc here looks at, the page depends on.

import std/tables
import arena_context_store
import bytecode

proc wrap_arena_node*(arena: Arena, id: NodeId): VMValue =
  ## Scalars come back eager; containers stay lazy. A missing node is
  ## null, matching Liquid's undefined semantics.
  if id == InvalidNodeId:
    return VMValue(kind: vmNull)
  case arena.kind(id)
  of nkNull: VMValue(kind: vmNull)
  of nkBool: VMValue(kind: vmBool, boolVal: arena.getBool(id))
  of nkInt: VMValue(kind: vmInt, intVal: arena.getInt(id))
  of nkFloat: VMValue(kind: vmFloat, floatVal: arena.getFloat(id))
  of nkString: VMValue(kind: vmString, stringVal: arena.getStr(id))
  of nkArray, nkObject: VMValue(kind: vmNode, nodeVal: uint32(id))

proc materialize_node(arena: ptr Arena, id: NodeId): VMValue =
  ## Deep-convert an arena subtree into an eager value. Records reads of
  ## everything it touches — honest, because the caller consumes the
  ## whole value (filters, comparisons, stringification).
  case arena[].kind(id)
  of nkArray:
    var v = VMValue(kind: vmArray)
    for child in arrItems(arena[], id):
      v.arrayVal.add(arena.materialize_node(child))
    v
  of nkObject:
    var v = VMValue(kind: vmObject)
    for key, child in objPairs(arena[], id):
      v.objectVal[key] = arena.materialize_node(child)
    v
  else: wrap_arena_node(arena[], id)

proc has_lazy(v: VMValue): bool =
  ## Does this value contain a vmNode anywhere? Eager containers built by
  ## consumers (overlay groups) and by lazy filters can mix lazy elements
  ## into eager arrays.
  case v.kind
  of vmNode: true
  of vmArray:
    for e in v.arrayVal:
      if has_lazy(e): return true
    false
  of vmObject:
    for _, e in v.objectVal:
      if has_lazy(e): return true
    false
  else: false

proc materialize*(arena: ptr Arena, v: VMValue): VMValue {.inline.}

proc materialize_container(arena: ptr Arena, v: VMValue): VMValue =
  case v.kind
  of vmNode:
    arena.materialize_node(NodeId(v.nodeVal))
  of vmArray:
    if not has_lazy(v): return v
    var r = VMValue(kind: vmArray)
    for e in v.arrayVal:
      r.arrayVal.add(arena.materialize(e))
    r
  of vmObject:
    if not has_lazy(v): return v
    var r = VMValue(kind: vmObject)
    for k, e in v.objectVal:
      r.objectVal[k] = arena.materialize(e)
    r
  else:
    v

proc materialize*(arena: ptr Arena, v: VMValue): VMValue {.inline.} =
  ## Resolve a lazy value into an eager one at the boundaries that
  ## consume values wholesale; anything already eager passes through.
  ## Also walks eager containers for lazy elements (an overlay group is
  ## an eager array of wrapped nodes), rebuilding only when one is found.
  ##
  ## Every output comes through here, so the common cases are inline. No
  ## arena means no vmNode can exist anywhere in the value.
  if arena == nil or v.kind notin {vmNode, vmArray, vmObject}: v
  else: arena.materialize_container(v)

proc kind_of*(arena: ptr Arena, v: VMValue): VMValueKind {.inline.} =
  ## The kind a value would have eager, so never vmNode.
  if v.kind != vmNode: v.kind
  elif arena[].kind(NodeId(v.nodeVal)) == nkArray: vmArray
  else: vmObject

proc node_elements(arena: ptr Arena, v: VMValue): VMValue =
  if arena.kind_of(v) != vmArray: return v
  result = VMValue(kind: vmArray)
  for child in arrItems(arena[], NodeId(v.nodeVal)):
    result.arrayVal.add(wrap_arena_node(arena[], child))

proc elements*(arena: ptr Arena, v: VMValue): VMValue {.inline.} =
  ## A lazy array as an eager one whose elements are still lazy, arrays
  ## among them included. Anything else comes back as it is, so a vmNode
  ## in the result is always an object.
  if v.kind == vmNode: arena.node_elements(v) else: v

proc node_contents(arena: ptr Arena, v: VMValue): VMValue =
  result = arena.elements(v)
  if result.kind == vmNode:
    let id = NodeId(v.nodeVal)
    if arena[].nodes[uint32(id)].entryCount == 0:
      discard arena[].objLen(id)     # any key at all would change this
      result = VMValue(kind: vmObject)
    else:
      # It cannot become empty without losing its first entry, so that edge
      # is the whole dependency. The length would be one on every field.
      discard arena[].objGetVal(id, 0)

proc expand_node*(arena: ptr Arena, v: VMValue): VMValue {.inline.} =
  ## Resolve a lazy value one level: an array becomes its elements, each
  ## still lazy, and an empty object an eager one. An object with keys
  ## stays a vmNode. Enough to iterate a value or to tell whether it is
  ## empty, without reading what is inside it.
  if v.kind == vmNode: arena.node_contents(v) else: v

proc field*(arena: ptr Arena, v: VMValue, name: string): VMValue =
  ## One field of an object, itself still lazy, or nil when there is no
  ## such field or v is no object. A null field is a vmNull, not nil.
  ## Looking for an absent field depends on every field the object has,
  ## which is as narrow as the arena can record it.
  case v.kind
  of vmObject:
    result = v.objectVal.getOrDefault(name)
  of vmNode:
    let id = NodeId(v.nodeVal)
    if arena[].kind(id) == nkObject:
      let child = arena[].objGet(id, name)
      if child != InvalidNodeId:
        result = wrap_arena_node(arena[], child)
  else: discard
