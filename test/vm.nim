# Pitchfork VM unit tests (compiled via the Liquid tine)
import std/[unittest, tables, sets, strutils, random]
import ../src/pitchfork/tines/liquid/api


let empty_array:seq[string] = @[]

# Helper to compile and run a template
proc render_template(source: string, data: Table[string, VMValue],
                     partials: Table[string, string] = initTable[string, string]()): string =
  let sections = lex(source)
  let compiled = compile(sections, source)
  result = render(compiled.bytecode, compiled.strings, compiled.constants, data, partials)

# Helper to create VMValue from various types
# proc to_vm_value(x: int): VMValue = vmInt(x.int64)
# proc to_vm_value(x: float): VMValue = vmFloat(x)
# proc to_vm_value(x: string): VMValue = vmString(x)
# proc to_vm_value(x: bool): VMValue = vmBool(x)
proc to_vm_value(x: seq[int]): VMValue =
  var arr: seq[VMValue] = @[]
  for item in x:
    arr.add(vmInt(item.int64))
  vmArray(arr)

proc to_vm_value(x: seq[string]): VMValue =
  var arr: seq[VMValue] = @[]
  for item in x:
    arr.add(vmString(item))
  vmArray(arr)

# proc to_vm_value(x: seq[float]): VMValue =
#   var arr: seq[VMValue] = @[]
#   for item in x:
#     arr.add(vmFloat(item))
#   vmArray(arr)

# proc to_vm_value(x: seq[bool]): VMValue =
#   var arr: seq[VMValue] = @[]
#   for item in x:
#     arr.add(vmBool(item))
#   vmArray(arr)

# # For already converted VMValues
# proc to_vm_value(x: seq[VMValue]): VMValue =
#   vmArray(x)

# Helper to create object VMValue
proc make_object(pairs: varargs[(string, VMValue)]): VMValue =
  var obj = initOrderedTable[string, VMValue]()
  for (k, v) in pairs:
    obj[k] = v
  vmObject(obj)

suite "VM Basic Output":
  test "Empty template":
    let source = ""
    let data = initTable[string, VMValue]()
    let output = render_template(source, data)
    check output == ""

  test "Plain text":
    let source = "Hello, World!"
    let data = initTable[string, VMValue]()
    let output = render_template(source, data)
    check output == "Hello, World!"

  test "Simple variable":
    let source = "Hello, {{ name }}!"
    let data = {"name": vmString("Alice")}.toTable
    let output = render_template(source, data)
    check output == "Hello, Alice!"

  test "Missing variable as empty":
    let source = "Hello, {{ name }}!"
    let data = initTable[string, VMValue]()
    let output = render_template(source, data)
    check output == "Hello, !"

  test "Integer output":
    let source = "Count: {{ count }}"
    let data = {"count": vmInt(42)}.toTable
    let output = render_template(source, data)
    check output == "Count: 42"

  test "Float output":
    let source = "Price: {{ price }}"
    let data = {"price": vmFloat(19.99)}.toTable
    let output = render_template(source, data)
    check output == "Price: 19.99"

  test "Boolean output":
    let source = "Active: {{ active }}"
    let data = {"active": vmBool(true)}.toTable
    let output = render_template(source, data)
    check output == "Active: true"

suite "VM Property Access":
  test "Object property":
    let source = "Name: {{ user.name }}"
    let data = {
      "user": make_object(("name", vmString("Bob")))
    }.toTable
    let output = render_template(source, data)
    check output == "Name: Bob"

  test "Nested property":
    let source = "City: {{ user.address.city }}"
    let data = {
      "user": make_object(
        ("address", make_object(
          ("city", vmString("New York"))
        ))
      )
    }.toTable
    let output = render_template(source, data)
    check output == "City: New York"

  test "Missing property as empty":
    let source = "Age: {{ user.age }}"
    let data = {
      "user": make_object(("name", vmString("Charlie")))
    }.toTable
    let output = render_template(source, data)
    check output == "Age: "

  test "Array property - size":
    let source = "Items: {{ items.size }}"
    let data = {
      "items": to_vm_value(@[1, 2, 3])
    }.toTable
    let output = render_template(source, data)
    check output == "Items: 3"

suite "VM Conditionals":
  test "Simple if - true":
    let source = "{% if show %}Visible{% endif %}"
    let data = {"show": vmBool(true)}.toTable
    let output = render_template(source, data)
    check output == "Visible"

  test "Simple if - false":
    let source = "{% if show %}Visible{% endif %}"
    let data = {"show": vmBool(false)}.toTable
    let output = render_template(source, data)
    check output == ""

  test "If-else":
    let source = "{% if logged_in %}Welcome{% else %}Please login{% endif %}"
    
    let data1 = {"logged_in": vmBool(true)}.toTable
    check render_template(source, data1) == "Welcome"
    
    let data2 = {"logged_in": vmBool(false)}.toTable
    check render_template(source, data2) == "Please login"

  test "Truthy values":
    let source = "{% if value %}Yes{% else %}No{% endif %}"

    # Truthy values (in Liquid, only nil and false are falsy)
    check render_template(source, {"value": vmInt(1)}.toTable) == "Yes"
    check render_template(source, {"value": vmString("text")}.toTable) == "Yes"
    check render_template(source, {"value": to_vm_value(@[1])}.toTable) == "Yes"
    check render_template(source, {"value": vmInt(0)}.toTable) == "Yes"
    check render_template(source, {"value": vmString("")}.toTable) == "Yes"
    check render_template(source, {"value": to_vm_value(empty_array)}.toTable) == "Yes"

    # Falsy values (only nil and false)
    check render_template(source, {"value": vmNull()}.toTable) == "No"
    check render_template(source, {"value": VMValue(kind: vmBool, boolVal: false)}.toTable) == "No"

  test "Blank is nil, false, whitespace, or a list or object with nothing in it":
    let empty_object = vmObject(initOrderedTable[string, VMValue]())
    let cases = {
      "nothing": (vmNull(), true),
      "no": (VMValue(kind: vmBool, boolVal: false), true),
      "empty_text": (vmString(""), true),
      "spaces": (vmString(" \t\r\n\f\v"), true),
      "empty_list": (to_vm_value(empty_array), true),
      "empty_object": (empty_object, true),
      "yes": (VMValue(kind: vmBool, boolVal: true), false),
      "zero": (vmInt(0), false),
      "zero_float": (vmFloat(0.0), false),
      "text": (vmString(" a "), false),
      # Liquid's own rule counts ASCII whitespace only
      "nbsp": (vmString("\u00a0"), false),
      "list": (to_vm_value(@[1]), false),
      "object": (make_object(("title", vmString("t"))), false),
    }
    var data = initTable[string, VMValue]()
    for (name, value) in cases: data[name] = value[0]
    for (name, value) in cases:
      checkpoint name
      let (yes, no) = if value[1]: ("T", "F") else: ("F", "T")
      check render_template("{% if " & name & " == blank %}T{% else %}F{% endif %}", data) == yes
      check render_template("{% if blank == " & name & " %}T{% else %}F{% endif %}", data) == yes
      check render_template("{% if " & name & " != blank %}T{% else %}F{% endif %}", data) == no
      check render_template("{% unless " & name & " == blank %}T{% else %}F{% endunless %}", data) == no
      check render_template("{% case " & name & " %}{% when blank %}T{% else %}F{% endcase %}", data) == yes
    # A variable that is not there is nil
    check render_template("{% if missing == blank %}T{% else %}F{% endif %}", data) == "T"
    check render_template("{% if object.missing == blank %}T{% else %}F{% endif %}", data) == "T"
    check render_template("{% if object.title != blank %}T{% else %}F{% endif %}", data) == "T"

  test "Blank is not itself blank, nor empty":
    let data = initTable[string, VMValue]()
    check render_template("{% if blank == blank %}T{% else %}F{% endif %}", data) == "F"
    check render_template("{% if blank == empty %}T{% else %}F{% endif %}", data) == "F"
    check render_template("{% if empty == blank %}T{% else %}F{% endif %}", data) == "F"

  test "Blank outside a comparison is the empty string":
    let data = {"text": vmString("abc")}.toTable
    check render_template("[{{ blank }}]", data) == "[]"
    check render_template("{% if blank %}T{% else %}F{% endif %}", data) == "T"
    check render_template("[{{ blank | default: 'd' }}]", data) == "[d]"
    check render_template("[{{ blank | size }}]", data) == "[0]"
    check render_template("[{{ blank | upcase }}]", data) == "[]"
    check render_template("[{{ text | append: blank }}]", data) == "[abc]"
    check render_template("{% for i in blank %}x{% else %}none{% endfor %}", data) == "none"
    check render_template("[{{ blank | plus: 1 }}]", data) == "[1]"
    check render_template("{% if text contains blank %}T{% else %}F{% endif %}", data) == "T"
    for op in ["<", "<=", ">", ">="]:
      checkpoint op
      check render_template("{% if blank " & op & " 1 %}T{% else %}F{% endif %}", data) == "F"
      check render_template("{% if 1 " & op & " blank %}T{% else %}F{% endif %}", data) == "F"

  test "Blank assigned to a variable is the empty string":
    let data = {
      "nothing": vmNull(),
      "empty_text": vmString(""),
      "empty_list": to_vm_value(empty_array),
    }.toTable
    let assign = "{% assign b = blank %}"
    check render_template(assign & "[{{ b }}][{{ b | size }}]", data) == "[][0]"
    check render_template(assign & "{% if empty_text == b %}T{% else %}F{% endif %}", data) == "T"
    # nil and an empty list are blank, but they are not the empty string
    check render_template(assign & "{% if nothing == b %}T{% else %}F{% endif %}", data) == "F"
    check render_template(assign & "{% if empty_list == b %}T{% else %}F{% endif %}", data) == "F"
    check render_template(assign & "{% case nothing %}{% when b %}T{% else %}F{% endcase %}", data) == "F"

  test "Blank with a segment after it reads the variable of that name":
    let data = {
      "blank": make_object(("a", vmInt(42)), ("b", vmString(""))),
      "nothing": vmNull(),
    }.toTable
    check render_template("[{{ blank.a }}][{{ blank['a'] }}]", data) == "[42][42]"
    check render_template("{% if blank.a == 42 %}T{% else %}F{% endif %}", data) == "T"
    check render_template("{% if 42 == blank.a %}T{% else %}F{% endif %}", data) == "T"
    check render_template("{% case 42 %}{% when blank.a %}T{% else %}F{% endcase %}", data) == "T"
    # The variable on one side, the keyword on the other
    check render_template("{% if blank.b == blank %}T{% else %}F{% endif %}", data) == "T"
    check render_template("{% if blank == blank.a %}T{% else %}F{% endif %}", data) == "F"
    # Without a segment it is the keyword still
    check render_template("{% if nothing == blank %}T{% else %}F{% endif %}", data) == "T"
    check render_template("[{{ blank }}]", data) == "[]"

  test "Blank is a keyword, but still a property name":
    let data = {
      "blank": vmString("shadowed"),
      "blanket": vmString("wool"),
      "page": make_object(("blank", vmString("prop"))),
    }.toTable
    # On its own the keyword wins over a variable of that name, as in
    # Ruby Liquid
    check render_template("[{{ blank }}]", data) == "[]"
    check render_template("{% assign blank = 'x' %}[{{ blank }}]", data) == "[]"
    check render_template("[{{ blanket }}]", data) == "[wool]"
    check render_template("[{{ page.blank }}][{{ page['blank'] }}]", data) == "[prop][prop]"
    check render_template("{% if page.blank == blank %}T{% else %}F{% endif %}", data) == "F"

  test "Comparison operators":
    let source = "{% if age > 18 %}Adult{% else %}Minor{% endif %}"
    
    check render_template(source, {"age": vmInt(21)}.toTable) == "Adult"
    check render_template(source, {"age": vmInt(18)}.toTable) == "Minor"
    check render_template(source, {"age": vmInt(16)}.toTable) == "Minor"

  test "Ordering comparisons with nil are false":
    let data = {"count": vmInt(3), "page": make_object(("title", vmString("t")))}.toTable
    for op in ["<", "<=", ">", ">="]:
      for (left, right) in [("missing", "1"), ("1", "missing"), ("nil", "count"),
                            ("missing", "nil"), ("page.count", "0")]:
        let source = "{% if " & left & " " & op & " " & right & " %}yes{% else %}no{% endif %}"
        checkpoint source
        check render_template(source, data) == "no"
    check render_template("{% unless page.count > 0 %}none{% endunless %}", data) == "none"

  test "Size of a missing variable renders empty and compares false":
    let data = initTable[string, VMValue]()
    check render_template("[{{ missing.size }}]" &
      "{% if missing.size > 0 %}pos{% else %}notpos{% endif %}", data) == "[]notpos"

  test "Ordering comparisons of a string with a number still raise":
    let data = {"text": vmString("abc"), "count": vmInt(3)}.toTable
    expect ValueError:
      discard render_template("{% if text > 1 %}yes{% endif %}", data)
    expect ValueError:
      discard render_template("{% if count < 'abc' %}yes{% endif %}", data)

  test "If-else nested in a false if renders nothing":
    let data = {"x": vmString("a")}.toTable
    check render_template("{% if false %}<{% if x == 'a' %}A{% else %}B{% endif %}>{% endif %}", data) == ""
    check render_template("{% if false %}<{% if x == 'b' %}A{% elsif x == 'c' %}C{% else %}B{% endif %}>{% endif %}", data) == ""
    check render_template("{% if true %}<{% if x == 'b' %}A{% else %}B{% endif %}>{% endif %}", data) == "<B>"
    check render_template("{% if true %}1{% if false %}2{% if x %}3{% else %}4{% endif %}5{% else %}6{% endif %}7{% endif %}", data) == "167"

  test "Unless-else nested in a false unless renders nothing":
    let data = {"x": vmString("a")}.toTable
    check render_template("{% unless true %}<{% unless x == 'a' %}A{% else %}B{% endunless %}>{% endunless %}", data) == ""
    check render_template("{% unless false %}<{% unless x == 'a' %}A{% else %}B{% endunless %}>{% endunless %}", data) == "<B>"

  test "Case else runs only when no earlier when matched":
    let data = {"x": vmString("a")}.toTable
    check render_template("{% case x %}{% when 'a' %}A{% else %}X{% endcase %}", data) == "A"
    check render_template("{% case x %}{% when 'b' %}B{% when 'a' %}A{% else %}X{% endcase %}", data) == "A"
    check render_template("{% case x %}{% when 'b' or 'a' %}A{% else %}X{% endcase %}", data) == "A"
    check render_template("{% case x %}{% when 'b' %}B{% else %}X{% endcase %}", data) == "X"
    check render_template("{% case x %}{% else %}E{% when 'a' %}A{% endcase %}", data) == "EA"
    check render_template("{% case x %}{% when 'a' %}<{% case x %}{% when 'b' %}B{% else %}I{% endcase %}>{% else %}O{% endcase %}", data) == "<I>"

suite "VM Loops":
  test "Simple for loop":
    let source = "{% for item in items %}{{ item }} {% endfor %}"
    let data = {
      "items": to_vm_value(@[1, 2, 3])
    }.toTable
    let output = render_template(source, data)
    check output == "1 2 3 "

  test "For loop with strings":
    let source = "{% for name in names %}Hello {{ name }}! {% endfor %}"
    let data = {
      "names": to_vm_value(@["Alice", "Bob"])
    }.toTable
    let output = render_template(source, data)
    check output == "Hello Alice! Hello Bob! "

  test "Empty loop":
    let source = "{% for item in items %}{{ item }}{% endfor %}Done"
    let data = {
      "items": to_vm_value(empty_array)
    }.toTable
    let output = render_template(source, data)
    check output == "Done"

  test "Loop with object properties":
    let source = "{% for user in users %}{{ user.name }}: {{ user.age }} {% endfor %}"
    let data = {
      "users": vmArray(@[
        make_object(
          ("name", vmString("Alice")),
          ("age", vmInt(30))
        ),
        make_object(
          ("name", vmString("Bob")),
          ("age", vmInt(25))
        )
      ])
    }.toTable
    let output = render_template(source, data)
    check output == "Alice: 30 Bob: 25 "

  test "Nested loops":
    let source = "{% for row in rows %}{% for col in row %}{{ col }} {% endfor %}| {% endfor %}"
    let data = {
      "rows": vmArray(@[
        to_vm_value(@[1, 2]),
        to_vm_value(@[3, 4])
      ])
    }.toTable
    
    let output = render_template(source, data)
    
    check output == "1 2 | 3 4 | "

  test "Loop variable is scoped to the loop":
    # Liquid scopes the for variable to its loop: an outer assign of the
    # same name is visible again after endfor. The loop variable used to
    # be deleted from locals at loop end, destroying the assign.
    let source = "{% assign item = page %}" &
      "{% for item in items %}{{ item }}{% endfor %}" &
      "after:{{ item.title }}"
    let data = {
      "items": to_vm_value(@[1, 2]),
      "page": make_object(("title", vmString("kept")))
    }.toTable
    check render_template(source, data) == "12after:kept"

  test "Loop variable unbinds after the loop when nothing shadowed":
    let source = "{% for x in items %}{{ x }}{% endfor %}after:[{{ x }}]"
    let data = {
      "items": to_vm_value(@[1, 2])
    }.toTable
    check render_template(source, data) == "12after:[]"

  test "Loop inside a shared-scope include does not destroy the caller's assign":
    # {% include %} shares locals with the caller, so a loop in the
    # partial reaches the same table the caller assigned into.
    let source = "{% assign item = page %}" &
      "{% include 'looper' %}" &
      "after:{{ item.title }}"
    let partials = {
      "looper": "{% for item in items %}{{ item }}{% endfor %}"
    }.toTable
    let data = {
      "items": to_vm_value(@[7, 8]),
      "page": make_object(("title", vmString("survives")))
    }.toTable
    check render_template(source, data, partials) == "78after:survives"

  test "Nested same-named loops restore level by level":
    let source = "{% assign item = 'outer' %}" &
      "{% for item in a %}{% for item in b %}{{ item }}{% endfor %}-{% endfor %}" &
      "end:{{ item }}"
    let data = {
      "a": to_vm_value(@[1, 2]),
      "b": to_vm_value(@[3])
    }.toTable
    check render_template(source, data) == "3-3-end:outer"

suite "VM Variables":
  test "Assign literal":
    let source = "{% assign x = 5 %}x = {{ x }}"
    let data = initTable[string, VMValue]()
    let output = render_template(source, data)
    check output == "x = 5"

  test "Assign from variable":
    let source = "{% assign copy = original %}{{ copy }}"
    let data = {"original": vmString("test")}.toTable
    let output = render_template(source, data)
    check output == "test"

  test "Assign overwrites":
    let source = "{% assign x = 1 %}First: {{ x }} {% assign x = 2 %}Second: {{ x }}"
    let data = initTable[string, VMValue]()
    let output = render_template(source, data)
    check output == "First: 1 Second: 2"

  test "Local shadows global":
    let source = "Global: {{ x }} {% assign x = 'local' %}Local: {{ x }}"
    let data = {"x": vmString("global")}.toTable
    let output = render_template(source, data)
    check output == "Global: global Local: local"

suite "VM Capture":
  test "Simple capture":
    let source = "{% capture greeting %}Hello, {{ name }}!{% endcapture %}{{ greeting }}"
    let data = {"name": vmString("World")}.toTable
    let output = render_template(source, data)
    check output == "Hello, World!"

  test "Capture with multiple outputs":
    let source = """{% capture card %}<h1>{{ title }}</h1><p>{{ desc }}</p>{% endcapture %}{{ card }}"""
    let data = {
      "title": vmString("Test"),
      "desc": vmString("Description")
    }.toTable
    let output = render_template(source, data)
    check output == "<h1>Test</h1><p>Description</p>"

  test "Nested capture":
    let source = """{% capture outer %}[{% capture inner %}{{ x }}{% endcapture %}{{ inner }}]{% endcapture %}{{ outer }}"""
    let data = {"x": vmString("nested")}.toTable
    let output = render_template(source, data)
    check output == "[nested]"
  
  test "Capture without HTML escaping":
    let source = """{% capture card %}<h1>{{ title }}</h1><p>{{ desc }}</p>{% endcapture %}{{ card }}"""
    let data = {
      "title": vmString("Test"),
      "desc": vmString("Description")
    }.toTable
    
    # Render with HTML escaping disabled
    let sections = lex(source)
    let compiled = compile(sections, source)
    var vm = new_liquid_vm(compiled.bytecode, compiled.strings, compiled.constants, unsafeAddr data)
    vm.escape_html = false  # Disable HTML escaping
    let output = vm.execute()
    
    check output == "<h1>Test</h1><p>Description</p>"

suite "VM Literals":
  test "String literal":
    let source = "{{ 'hello world' }}"
    let data = initTable[string, VMValue]()
    let output = render_template(source, data)
    check output == "hello world"

  test "Number literals":
    let source = "Int: {{ 42 }} Float: {{ 3.14 }}"
    let data = initTable[string, VMValue]()
    let output = render_template(source, data)
    check output == "Int: 42 Float: 3.14"

  test "Boolean literals":
    let source = "True: {{ true }} False: {{ false }}"
    let data = initTable[string, VMValue]()
    let output = render_template(source, data)
    check output == "True: true False: false"

  test "Nil literal - actual":
    let source = "Nil: '{{ nil }}'"
    let data = initTable[string, VMValue]()
    let output = render_template(source, data)
    
    # The single quotes might be getting escaped
    # Let's check what we actually get
    echo "Nil output: '", output, "'"
    check "Nil: " in output

suite "Empty, contains and keywords":
  let data = {"none": vmString(""), "list": to_vm_value(empty_array),
              "page": make_object(("empty", vmString("E")), ("contains", vmString("C")), ("if", vmString("I"))),
              "empty": make_object(("a", vmString("own")))}.toTable
  proc holds(condition: string): bool =
    render_template("{% if " & condition & " %}T{% else %}F{% endif %}", data) == "T"

  test "Only a string, a list or an object can be empty":
    check holds("none == empty")
    check holds("list == empty")
    check not holds("nil == empty")
    check not holds("missing == empty")
    check holds("missing != empty")

  test "Ordering against empty is false":
    for condition in ["empty > 1", "empty < 1", "1 >= empty", "none <= empty"]:
      checkpoint condition
      check not holds(condition)

  test "Empty is the empty string where nothing is compared with it":
    check render_template("[{{ empty }}]{{ empty | default: 'd' }}", data) == "[]d"
    check render_template("{% assign e = empty %}{% if list == e %}T{% else %}F{% endif %}", data) == "F"

  test "A keyword names a property, or a variable that is looked into":
    check render_template("{{ page.empty }}{{ page.contains }}{{ page.if }}", data) == "ECI"
    check render_template("{{ empty.a }}{{ empty['a'] }}", data) == "ownown"

  test "Contains finds keys, and never nil or false":
    check holds("page contains 'if'")
    check not holds("page contains 'E'")
    check not holds("'false nil' contains false")
    check not holds("'abc' contains missing")
    check holds("'a1' contains 1")

  test "Every when gets its turn, an else only if none before it matched":
    proc on(value: string): string =
      render_template("{% case " & value & " %}{% when 1 %}a{% else %}b{% when 2 %}c{% else %}d{% endcase %}", data)
    check on("1") == "a"
    check on("2") == "bc"
    check on("3") == "bd"

suite "Tablerow":
  let data = {"l": vmArray(@[vmInt(1), vmInt(2), vmInt(3)]), "none": to_vm_value(empty_array)}.toTable
  proc table(body: string, params = ""): string =
    render_template("{% tablerow i in l " & params & " %}" & body & "{% endtablerow %}", data)
      .multiReplace(("\n", ""), (" class=\"row1\"", ""), (" class=\"col1\"", ""),
                    (" class=\"col2\"", ""), (" class=\"col3\"", ""))

  test "Break ends the table and closes what is open":
    check table("{% if i == 2 %}{% break %}{% endif %}{{ i }}") == "<tr><td>1</td><td></td></tr>"

  test "Break stays inside the table":
    check render_template("{% for a in l %}{{ a }}{% tablerow i in l %}{% break %}{% endtablerow %}{% endfor %}", data)
      .count("</tr>") == 3

  test "Continue goes to the next cell":
    check table("{% if i == 2 %}{% continue %}{% endif %}{{ i }}") == "<tr><td>1</td><td></td><td>3</td></tr>"

  test "A negative limit gives no cells":
    check "<td" notin table("{{ i }}", "limit: -1")

  test "An empty list gives one empty row":
    check render_template("{% tablerow i in none %}x{% endtablerow %}", data) == "<tr class=\"row1\">\n</tr>\n"

suite "Break and continue":
  let data = {"l": to_vm_value(@[1, 2, 3])}.toTable
  let partials = {
    "break": "{% break %}lost", "continue": "{% continue %}lost",
    "break_at_2": "x{% if i == 2 %}{% break %}{% endif %}y",
    "nested": "n{% include 'break' %}lost",
    "in_capture": "{% capture x %}in{% break %}{% endcapture %}lost",
    "own_loop": "({% for j in l %}{{ j }}{% break %}{% endfor %})"}.toTable
  proc show(source: string): string = render_template(source, data, partials)

  test "Break ends the innermost loop and no other":
    check show("{% for a in l %}{{ a }}{% for b in l %}{{ b }}{% break %}{% endfor %}{{ a }} {% endfor %}Z") == "111 212 313 Z"
    check show("{% for i in l %}{% for i in l %}{% if i == 2 %}{% break %}{% endif %}{{ i }}{% endfor %}{{ i }} {% endfor %}Z") == "11 12 13 Z"
    check show("{% for a in l %}{% for b in l %}{% break %}{% endfor %}{{ forloop.index }}{{ forloop.last }} {% endfor %}") ==
      "1false 2false 3true "
    check show("{% for a in l %}{{ a }}{% break %}{% else %}none{% endfor %}[{{ a }}]") == "1[]"

  test "One in an included partial acts on the loop around the include":
    check show("{% for i in l %}{{ i }}{% include 'break' %}-{% endfor %}Z") == "1Z"
    check show("{% for i in l %}{{ i }}{% include 'continue' %}-{% endfor %}Z") == "123Z"
    check show("{% for i in l %}{{ i }}{% include 'break_at_2' %} {% endfor %}Z") == "1xy 2xZ"
    check show("{% for i in l %}{{ i }}{% include 'nested' %}-{% endfor %}Z") == "1nZ"
    check show("{% for i in l %}{{ i }}{% include 'own_loop' %} {% endfor %}Z") == "1(1) 2(1) 3(1) Z"

  test "What comes after the loop renders, another loop too":
    check show("{% for i in l %}{% include 'break' %}{% endfor %}|{% for i in l %}{{ i }}{% endfor %}Z") == "|123Z"
    check show("{% for a in l %}{% for i in l %}{{ i }}{% include 'break' %}{% endfor %}.{% endfor %}Z") == "1.1.1.Z"

  test "With no loop around it the page ends there":
    for name in ["break", "continue", "nested"]:
      checkpoint name
      check show("A{% include '" & name & "' %}Z").strip(chars = {'n'}) == "A"
    check show("A{% capture x %}b{% include 'break' %}{% endcapture %}Z") == "A"

  test "A rendered partial cannot reach the loop around it":
    check show("{% for i in l %}{% render 'break' %}{{ i }}{% endfor %}Z") == "123Z"

  test "A capture that is left keeps what it had":
    for leave in ["{% break %}", "{% include 'break' %}"]:
      checkpoint leave
      check show("{% for i in l %}{% capture x %}{{ i }}" & leave & "{% endcapture %}-{% endfor %}Z[{{ x }}]") == "Z[1]"
      check show("{% for i in l %}{% capture x %}{% capture y %}{{ i }}" & leave &
        "{% endcapture %}{% endcapture %}{% endfor %}Z[{{ x }}][{{ y }}]") == "Z[][1]"
    check show("{% for i in l %}{% capture x %}{{ i }}{% continue %}{% endcapture %}-{% endfor %}Z[{{ x }}]") == "Z[3]"
    check show("{% for i in l %}{% include 'in_capture' %}{% endfor %}Z[{{ x }}]") == "Z[in]"

  test "The other blocks that are left are ended too":
    check show("{% for i in l %}{% ifchanged %}{{ i }}{% break %}{% endifchanged %}{% endfor %}Z") == "1Z"
    # The inner case must not leave its value for the outer one to compare
    check show("{% case 1 %}{% when 1 %}{% for i in l %}{% case i %}{% when 2 %}{% break %}{% endcase %}{{ i }}{% endfor %}" &
      "{% when 2 %}two{% when 1 %}one{% endcase %}Z") == "1oneZ"
    check show("{% for i in l %}{% case i %}{% when 2 %}{% include 'continue' %}{% endcase %}{{ i }}{% endfor %}Z") == "13Z"

  test "Nothing is left open, however blocks and breaks are nested":
    var r = initRand(1)
    proc block_of(depth: int): string
    proc node(depth: int): string =
      const atoms = ["a", " ", "{{ i }}", "{% break %}", "{% continue %}", "{% include 'break' %}",
                     "{% include 'continue' %}", "{% include 'break_at_2' %}", "{% include 'in_capture' %}",
                     "{% render 'nested' %}"]
      const blocks = [("{% for i in l %}", "{% endfor %}"), ("{% for j in l %}", "{% else %}e{% endfor %}"),
                      ("{% tablerow i in l %}", "{% endtablerow %}"), ("{% capture x %}", "{% endcapture %}"),
                      ("{% ifchanged %}", "{% endifchanged %}"), ("{% if i == 2 %}", "{% endif %}"),
                      ("{% if i %}{% else %}", "{% endif %}"), ("{% unless i == 2 %}", "{% endunless %}"),
                      ("{% case i %}{% when 1, 2 %}", "{% else %}{% break %}{% endcase %}")]
      if depth == 0 or r.rand(2) == 0: return r.sample(atoms)
      let (first, last) = r.sample(blocks)
      first & block_of(depth - 1) & last
    proc block_of(depth: int): string =
      for _ in 0 .. r.rand(2): result.add node(depth)
    var broken = 0
    for _ in 1 .. 3000:
      let source = block_of(4)
      let compiled = compile(lex(source), source)
      var vm = new_liquid_vm(compiled.bytecode, compiled.strings, compiled.constants,
                             unsafeAddr data, unsafeAddr partials)
      discard vm.execute()
      if vm.pending_break or vm.pending_continue: inc broken
      let open = (vm.stack.len, vm.iterators.len, vm.tablerow_iters.len, vm.capture_stack.len,
                  vm.capture_escape_stack.len, vm.blank_check_stack.len)
      if open != (0, 0, 0, 0, 0, 0):
        checkpoint source
        check open == (0, 0, 0, 0, 0, 0)
        break
    check broken > 100    # some end the page early, and those count too

  test "Leaving a tablerow closes its cell and row":
    for leave in ["{% break %}", "{% include 'break' %}", "{% capture x %}{% break %}{% endcapture %}"]:
      checkpoint leave
      check show("{% tablerow i in l %}{{ i }}" & leave & "{% endtablerow %}Z") ==
        "<tr class=\"row1\">\n<td class=\"col1\">1</td></tr>\nZ"
    check show("{% tablerow i in l %}{{ i }}{% include 'continue' %}-{% endtablerow %}Z").endsWith(">3</td></tr>\nZ")

suite "VM Filters":
  test "Upcase filter":
    let source = "{{ name | upcase }}"
    let data = {"name": vmString("hello")}.toTable
    let output = render_template(source, data)
    check output == "HELLO"

  test "Downcase filter":
    let source = "{{ name | downcase }}"
    let data = {"name": vmString("HELLO")}.toTable
    let output = render_template(source, data)
    check output == "hello"

  test "Size filter":
    let source = "{{ items | size }}"
    let data = {"items": to_vm_value(@[1, 2, 3, 4, 5])}.toTable
    let output = render_template(source, data)
    check output == "5"

  test "First filter":
    let source = "{{ items | first }}"
    let data = {"items": to_vm_value(@["a", "b", "c"])}.toTable
    let output = render_template(source, data)
    check output == "a"

  test "Last filter":
    let source = "{{ items | last }}"
    let data = {"items": to_vm_value(@["a", "b", "c"])}.toTable
    let output = render_template(source, data)
    check output == "c"

  test "First and last of an empty list are nil":
    let data = {"items": to_vm_value(empty_array)}.toTable
    for filter in ["first", "last"]:
      checkpoint filter
      let source = "{% assign x = items | " & filter & " %}" &
        "{% if x %}truthy{% else %}falsy{% endif %}{% if x == nil %} nil{% endif %}[{{ x }}]"
      check render_template(source, data) == "falsy nil[]"

  test "First and last of a where with no match are nil":
    let data = {"items": vmArray(@[make_object(("name", vmString("a"))),
                                   make_object(("name", vmString("b")))])}.toTable
    for filter in ["first", "last"]:
      checkpoint filter
      check render_template("{% assign x = items | where: 'name', 'zz' | " & filter &
        " %}{% if x %}truthy{% else %}falsy{% endif %}", data) == "falsy"
      check render_template("{% assign x = items | where: 'name', 'b' | " & filter &
        " %}{{ x.name }}", data) == "b"

  test "First and last of a value with no elements are nil":
    let data = {"number": vmInt(5)}.toTable
    for source in ["{% assign x = number | first %}", "{% assign x = number | last %}",
                   "{% assign x = missing | first %}"]:
      checkpoint source
      check render_template(source & "{% if x %}truthy{% else %}falsy{% endif %}", data) == "falsy"

  test "First and last of a string are its characters":
    let data = {"text": vmString("åbcö"), "none": vmString("")}.toTable
    check render_template("{{ text | first }}{{ text | last }}{{ text.first }}{{ text.last }}", data) == "åöåö"
    for value in ["none.first", "none.last"]:
      checkpoint value
      check render_template("{% if " & value & " == '' %}empty{% endif %}", data) == "empty"

  test "has, find, find_index and reject":
    let data = {"items": vmArray(@[
        make_object(("name", vmString("a")), ("n", vmInt(1))), VMValue(kind: vmNull),
        make_object(("name", vmString("b")), ("ok", VMValue(kind: vmBool, boolVal: true)))]),
      "words": to_vm_value(@["zoo", "ape"]),
      "numbers": vmArray(@[vmInt(1), vmInt(4)])}.toTable
    for (expression, want) in [
        ("items | has: 'ok'", "true"), ("items | has: 'name', 'b'", "true"),
        ("items | has: 'name', 'c'", "false"), ("nothing | has: 'a'", "false"),
        ("items | find_index: 'ok'", "2"), ("items | find_index: 'n', 1", "0"),
        ("items | find_index: 'n', 2", ""), ("items | reject: 'n' | size", "2"),
        ("items | reject: 'name' | size", "1"), ("words | find: 'pe'", "ape"),
        ("words | reject: 'oo' | join: ','", "ape"), ("numbers | has: 4", "true"),
        ("numbers | has: 2", "false"), ("numbers | find_index: 4", "1")]:
      checkpoint expression
      check render_template("{{ " & expression & " }}", data) == want
    check render_template("{% assign x = items | find: 'name', 'b' %}{{ x.ok }}", data) == "true"
    check render_template("{% assign x = items | find: 'name', 'c' %}{% if x == nil %}nil{% endif %}", data) == "nil"
    expect ValueError:
      discard render_template("{{ numbers | has: 'name' }}", data)

  test "String filters on whitespace":
    let data = {"t": vmString(" a  b\n\tc ")}.toTable
    check render_template("{{ t | squish }}", data) == "a b c"
    check render_template("{{ t | split: ' ' | join: '|' }}", data) == "a|b|c"
    check render_template("{{ t | truncatewords: 5 }}", data) == " a  b\n\tc "
    check render_template("{{ '<' | h }}", data) == "&lt;"

  test "A filter applied to nil first still gives a string":
    let data = {"items": to_vm_value(empty_array)}.toTable
    check render_template("{% assign x = items | first | upcase %}" &
      "{% if x %}truthy{% else %}falsy{% endif %}", data) == "truthy"
    check render_template("{{ items | first | default: 'none' }}", data) == "none"

  test "Chained filters":
    let source = "{{ name | downcase | size }}"
    let data = {"name": vmString("HELLO")}.toTable
    let output = render_template(source, data)
    check output == "5"

suite "Date filter":
  proc date(value: VMValue, format: string): string =
    render_template("{{ d | date: '" & format & "' }}", {"d": value}.toTable)

  test "A time with an offset stays in that offset":
    check date(vmString("2024-01-07T23:30:00+01:00"), "%Y-%m-%d %H:%M") == "2024-01-07 23:30"
    check date(vmString("2024-01-07T23:30:00-05:00"), "%Y-%m-%d %H:%M") == "2024-01-07 23:30"
    check date(vmString("2024-01-07T23:30:00Z"), "%Y-%m-%d %H:%M") == "2024-01-07 23:30"

  test "Every date form reads the same, whatever its shape says":
    # The format is picked from the string's shape; one that misleads
    # falls back to trying every form.
    check date(vmString("2024-01-07"), "%Y-%m-%d %H:%M") == "2024-01-07 00:00"
    check date(vmString("2024-01-07 10:11:12"), "%H:%M:%S") == "10:11:12"
    check date(vmString("2024-01-07T10:11:12"), "%H") == "2024-01-07T10:11:12"
    check date(vmString("2024-01-07x"), "%Y") == "2024-01-07x"
    check date(vmString("March 14, 2016"), "%Y-%m-%d") == "2016-03-14"
    check date(vmString("14 March 2016"), "%Y-%m-%d") == "2016-03-14"
    check date(vmString("1704670200"), "%Y-%m-%d") == "2024-01-07"
    check date(vmString("1_704_670_200"), "%Y-%m-%d") == "2024-01-07"
    check date(vmString("20240107"), "%Y") == "1970"
    # The same offset twice, from the zone made the first time.
    for i in 0..1:
      check date(vmString("2024-01-07T23:30:00+05:30"), "%H:%M %:z") == "23:30 +05:30"

  test "The day does not move when UTC is on another day":
    check date(vmString("2024-01-07T00:30:00+01:00"), "%Y/%m/%d %a %j") == "2024/01/07 Sun 007"
    check date(vmString("2024-01-07T23:30:00-05:00"), "%Y/%m/%d %a %j") == "2024/01/07 Sun 007"
    check date(vmString("2024-12-31T19:00:00-05:00"), "%Y") == "2024"

  test "The offset is shown as written":
    check date(vmString("2024-01-07T23:30:00+01:00"), "%z %:z [%Z]") == "+0100 +01:00 []"
    check date(vmString("2024-01-07T23:30:00-05:00"), "%z %:z [%Z]") == "-0500 -05:00 []"
    check date(vmString("2024-01-07T23:30:00+05:30"), "%z %:z [%Z]") == "+0530 +05:30 []"
    check date(vmString("2024-01-07T23:30:00Z"), "%z %:z [%Z]") == "+0000 +00:00 [UTC]"
    check date(vmString("2024-01-07T23:30:00+00:00"), "%z %:z [%Z]") == "+0000 +00:00 [UTC]"

  test "The offset does not change the instant":
    check date(vmString("2024-01-07T23:30:00+01:00"), "%s") == "1704666600"
    check date(vmString("2024-01-07T23:30:00-05:00"), "%s") == "1704688200"
    check date(vmString("2024-01-07T23:30:00Z"), "%s") == "1704670200"

  test "A time without an offset is taken as written":
    check date(vmString("2024-01-07"), "%Y-%m-%d %H:%M %z %Z") == "2024-01-07 00:00 +0000 UTC"
    check date(vmString("2024-01-07 23:30:00"), "%Y-%m-%d %H:%M %z") == "2024-01-07 23:30 +0000"
    check date(vmString("March 14, 2016"), "%b %d, %y %H:%M") == "Mar 14, 16 00:00"

  test "A timestamp is in UTC":
    check date(vmInt(1704670200), "%Y-%m-%d %H:%M %z %Z") == "2024-01-07 23:30 +0000 UTC"
    check date(vmString("1704670200"), "%Y-%m-%d %H:%M %z %Z") == "2024-01-07 23:30 +0000 UTC"

  test "A time can have a fraction, and an offset after a space":
    let time = vmString("2024-01-07 09:05:03.0125 +05:30")
    check date(time, "%H:%M:%S %L %N %3N %:z") == "09:05:03 012 012500000 012 +05:30"
    check date(vmString("2024-01-07T09:05:03.5Z"), "%L") == "500"
    for bad in ["2024-01-07 09:05:03.", "2024-02-30", "2024-01-07 24:00:00", "2024-01-07 09:05:03 +5"]:
      checkpoint bad
      check date(vmString(bad), "%Y") == bad

  test "A leap second is the start of the next minute":
    check date(vmString("2016-12-31T23:59:60+01:00"), "%F %T %:z") == "2017-01-01 00:00:00 +01:00"

  test "A time that cannot be passes through":
    for bad in ["2024-01-07 22:60:03", "2024-01-07 22:10:61", "2024-01-07T06:04:14+01",
                "2024-01-07T06:04:14+01:60"]:
      checkpoint bad
      check date(vmString(bad), "%Y") == bad

  test "Directives give what Ruby's strftime gives":
    let time = vmString("2024-01-07 09:05:03")
    for (format, want) in [("%k|%l|%-d|%e", " 9| 9|7| 7"), ("%V %G %g %u %w %U %W", "01 2024 24 7 0 01 01"),
                           ("%D %F %T %R", "01/07/24 2024-01-07 09:05:03 09:05"), ("%r", "09:05:03 AM"),
                           ("%c", "Sun Jan  7 09:05:03 2024"), ("%^a %#p %P", "SUN am am"),
                           ("%_m %05d %-H", " 1 00007 9"), ("%5a|%-5a|%05a", "  Sun|Sun|00Sun"), ("%Q %", "%Q %")]:
      checkpoint format
      check date(time, format) == want
    check date(vmString("2021-01-01"), "%V %G") == "53 2020"
    check date(vmString("2024-12-30"), "%V %G") == "01 2025"

  test "A colon not followed by z passes through":
    check date(vmString("2024-01-07"), "%:|%:x") == "%:|%:x"

  test "date_add keeps the offset it was given":
    proc add(value, args: string): string =
      render_template("{{ '" & value & "' | date_add: " & args & " }}", initTable[string, VMValue]())
    check add("2024-01-07T23:30:00+01:00", "1, 'hours'") == "2024-01-08T00:30:00+01:00"
    check add("2024-01-07T23:30:00-05:00", "1, 'days'") == "2024-01-08T23:30:00-05:00"
    check add("2024-01-07T23:30:00Z", "1, 'hours'") == "2024-01-08T00:30:00Z"
    check add("2024-01-07", "1, 'days'") == "2024-01-08T00:00:00Z"

suite "VM Complex Templates":
  test "Blog post template":
    let source = """<article>
  <h1>{{ post.title }}</h1>
  <p>By {{ post.author }} on {{ post.date }}</p>
  
  {% if post.tags %}
    <ul>
    {% for tag in post.tags %}
      <li>{{ tag }}</li>
    {% endfor %}
    </ul>
  {% endif %}
  
  <div>{{ post.content }}</div>
</article>"""
    
    let data = {
      "post": make_object(
        ("title", vmString("Hello World")),
        ("author", vmString("Alice")),
        ("date", vmString("2024-01-01")),
        ("tags", to_vm_value(@["nim", "templates", "liquid"])),
        ("content", vmString("This is the post content."))
      )
    }.toTable
    
    let output = render_template(source, data)
    check "Hello World" in output
    check "Alice" in output
    check "<li>nim</li>" in output
    check "<li>templates</li>" in output
    check "<li>liquid</li>" in output

  test "Shopping cart":
    let source = """{% assign total = 0 %}
{% for item in cart %}
  {{ item.name }}: ${{ item.price }} x {{ item.quantity }}
{% endfor %}
Total items: {{ cart | size }}"""
    
    let data = {
      "cart": vmArray(@[
        make_object(
          ("name", vmString("Book")),
          ("price", vmFloat(19.99)),
          ("quantity", vmInt(2))
        ),
        make_object(
          ("name", vmString("Pen")),
          ("price", vmFloat(1.99)),
          ("quantity", vmInt(5))
        )
      ])
    }.toTable
    
    let output = render_template(source, data)
    check "Book: $19.99 x 2" in output
    check "Pen: $1.99 x 5" in output
    check "Total items: 2" in output

suite "VM Edge Cases":
  test "Deeply nested properties":
    let source = "{{ a.b.c.d.e }}"
    let data = {
      "a": make_object(
        ("b", make_object(
          ("c", make_object(
            ("d", make_object(
              ("e", vmString("deep"))
            ))
          ))
        ))
      )
    }.toTable
    let output = render_template(source, data)
    check output == "deep"

  test "HTML escaping":
    let source = "{{ content }}"
    let data = {"content": vmString("<script>alert('xss')</script>")}.toTable
    
    # Create VM with HTML escaping enabled (not default in Liquid, but available)
    let sections = lex(source)
    let compiled = compile(sections, source)
    var vm = new_liquid_vm(compiled.bytecode, compiled.strings, compiled.constants, unsafeAddr data)
    vm.escape_html = true
    let output = vm.execute()
    
    check "<script>" notin output
    check "&lt;script&gt;" in output

  test "Division by zero":
    let source = "{{ 10 / 0 }}"
    let data = initTable[string, VMValue]()
    let output = render_template(source, data)
    
    check output == ""

  test "Division by zero - float":
    let source = "{{ 10.5 / 0.0 }}"
    let data = initTable[string, VMValue]()
    let output = render_template(source, data)
    
    check output == "inf"

  test "Modulo by zero":
    let source = "{{ 10 % 0 }}"
    let data = initTable[string, VMValue]()
    let output = render_template(source, data)
    
    check output == ""

  test "Array index out of bounds - positive":
    let source = "{{ items[10] }}"
    let data = {
      "items": to_vm_value(@["a", "b", "c"])
    }.toTable
    let output = render_template(source, data)
    
    check output == ""

  test "Array index out of bounds - negative":
    let source = "{{ items[-1] }}"
    let data = {
      "items": to_vm_value(@["a", "b", "c"])
    }.toTable
    let output = render_template(source, data)
    
    check output == "c"

  test "Array index with non-integer":
    let source = "{{ items['hello'] }}"
    let data = {
      "items": to_vm_value(@["a", "b", "c"])
    }.toTable
    let output = render_template(source, data)
    
    check output == ""

  test "Null property access":
    let source = "{{ nothing.property }}"
    let data = initTable[string, VMValue]()
    let output = render_template(source, data)
    
    check output == ""

  test "Deep property chain with null":
    let source = "{{ a.b.c.d.e.f.g }}"
    let data = {
      "a": make_object(
        ("b", vmNull())
      )
    }.toTable
    let output = render_template(source, data)
    
    check output == ""

  test "Type coercion edge cases":
    let source1 = "{{ true + 1 }}"
    let output1 = render_template(source1, initTable[string, VMValue]())
    
    check output1 == ""

  test "String coercion 1":
    let source = "{{ '5' + 5 }}"
    let output = render_template(source, initTable[string, VMValue]())

    check output == "55"

  test "String coercion 1":
    let source = "{{ 5 + '5' }}"
    let output = render_template(source, initTable[string, VMValue]())

    check output == "55"

  test "Empty array/object operations":
    let source = """
{{ empty_array | first }}
{{ empty_array | last }}
{{ empty_object.anything }}
"""
    let data = {
      "empty_array": vmArray(@[]),
      "empty_object": vmObject(initOrderedTable[string, VMValue]())
    }.toTable
    let output = render_template(source, data)
    
    check output.strip() == ""

  test "Infinite loop protection":
    # This is a stress test - the VM should handle very long loops
    # In production, you might want a max iteration limit
    let source = "{% for i in items %}{{ i }}{% endfor %}"
    
    # Create a very large array
    var big_array: seq[VMValue] = @[]
    for i in 0..1000:
      big_array.add(vmInt(i))
    
    let data = {
      "items": vmArray(big_array)
    }.toTable
    
    let output = render_template(source, data)
    
    # Should complete without hanging
    check output.len > 0
    check "500" in output  # Middle element should be there

suite "Logical Operators":
  test "Simple and - both true":
    let source = "{% if true and true %}yes{% endif %}"
    let output = render_template(source, initTable[string, VMValue]())
    check output == "yes"

  test "Simple and - one false":
    let source = "{% if true and false %}yes{% endif %}"
    let output = render_template(source, initTable[string, VMValue]())
    check output == ""

  test "Simple or - one true":
    let source = "{% if false or true %}yes{% endif %}"
    let output = render_template(source, initTable[string, VMValue]())
    check output == "yes"

  test "Simple or - both false":
    let source = "{% if false or false %}yes{% endif %}"
    let output = render_template(source, initTable[string, VMValue]())
    check output == ""

  test "Not operator":
    let source = "{% if not false %}yes{% endif %}"
    let output = render_template(source, initTable[string, VMValue]())
    check output == "yes"

  test "Right-associative and/or":
    # true and false and false or true
    # Right-associative: true and (false and (false or true))
    # = true and (false and true) = true and false = false
    let source = "{% if true and false and false or true %}yes{% endif %}"
    let output = render_template(source, initTable[string, VMValue]())
    check output == ""

  test "And with variables":
    let source = "{% if a and b %}yes{% else %}no{% endif %}"
    let data = {"a": VMValue(kind: vmBool, boolVal: true), "b": VMValue(kind: vmBool, boolVal: false)}.toTable
    let output = render_template(source, data)
    check output == "no"

  test "Comparisons bind tighter than and/or":
    let none = initTable[string, VMValue]()
    check render_template("{% if 1 == 1 and 2 == 2 %}yes{% else %}no{% endif %}", none) == "yes"
    check render_template("{% if 1 == 2 or 2 == 2 %}yes{% else %}no{% endif %}", none) == "yes"
    check render_template("{% if 1 == 1 and 2 == 3 %}yes{% else %}no{% endif %}", none) == "no"
    check render_template("{% if 2 > 1 and 3 > 2 %}yes{% else %}no{% endif %}", none) == "yes"
    check render_template("{% if 'abc' contains 'b' and 1 < 2 %}yes{% else %}no{% endif %}", none) == "yes"
    let data = {"one": vmInt(1), "two": vmInt(2)}.toTable
    check render_template("{% if one == 1 and two == 2 %}yes{% else %}no{% endif %}", data) == "yes"
    check render_template("{% if one != 1 or two != 2 %}yes{% else %}no{% endif %}", data) == "no"

  test "Comparisons joined by and/or in elsif and unless":
    let none = initTable[string, VMValue]()
    check render_template("{% if 1 == 2 %}a{% elsif 1 == 1 and 2 == 2 %}b{% endif %}", none) == "b"
    check render_template("{% unless 1 == 1 and 2 == 2 %}a{% else %}b{% endunless %}", none) == "b"

  test "And/or group right to left with no precedence between them":
    for (a, b, c) in [(true, true, true), (true, true, false), (true, false, true),
                      (true, false, false), (false, true, true), (false, true, false),
                      (false, false, true), (false, false, false)]:
      let data = {"a": vmBool(a), "b": vmBool(b), "c": vmBool(c)}.toTable
      checkpoint $a & " " & $b & " " & $c
      check render_template("{% if a or b and c %}T{% else %}F{% endif %}", data) ==
        (if a or (b and c): "T" else: "F")
      check render_template("{% if a and b or c %}T{% else %}F{% endif %}", data) ==
        (if a and (b or c): "T" else: "F")

  test "Parentheses group a condition":
    let none = initTable[string, VMValue]()
    check render_template("{% if (false or true) and false %}yes{% else %}no{% endif %}", none) == "no"
    check render_template("{% if (1 == 2 or 2 == 2) and 3 == 3 %}yes{% else %}no{% endif %}", none) == "yes"

  test "Not applies to the comparison it precedes":
    let none = initTable[string, VMValue]()
    check render_template("{% if not false and false %}yes{% else %}no{% endif %}", none) == "no"
    check render_template("{% if not 1 == 2 and 2 == 2 %}yes{% else %}no{% endif %}", none) == "yes"

suite "For Loop Limit/Offset":
  test "For with limit":
    let source = "{% for i in items limit: 2 %}{{ i }} {% endfor %}"
    let data = {"items": vmArray(@[vmInt(1), vmInt(2), vmInt(3), vmInt(4)])}.toTable
    let output = render_template(source, data)
    check output == "1 2 "

  test "For with offset":
    let source = "{% for i in items offset: 2 %}{{ i }} {% endfor %}"
    let data = {"items": vmArray(@[vmInt(1), vmInt(2), vmInt(3), vmInt(4)])}.toTable
    let output = render_template(source, data)
    check output == "3 4 "

  test "For with limit and offset":
    let source = "{% for i in items limit: 2 offset: 1 %}{{ i }} {% endfor %}"
    let data = {"items": vmArray(@[vmInt(1), vmInt(2), vmInt(3), vmInt(4)])}.toTable
    let output = render_template(source, data)
    check output == "2 3 "

  test "Limit with non-numeric type raises":
    let source = "{% for i in (1..4) limit: foo %}{{ i }} {% endfor %}"
    let data = {"foo": vmArray(@[vmInt(1), vmInt(2)])}.toTable
    expect CatchableError:
      discard render_template(source, data)

  test "Offset with non-numeric type raises":
    let source = "{% for i in (1..4) offset: foo %}{{ i }} {% endfor %}"
    let data = {"foo": vmArray(@[vmInt(1), vmInt(2)])}.toTable
    expect CatchableError:
      discard render_template(source, data)

suite "Arithmetic Operators":
  test "Subtract integers":
    let source = "{% assign a = 5 %}{% assign b = 3 %}{% assign c = a | minus: b %}{{ c }}"
    let data = initTable[string, VMValue]()
    check render_template(source, data) == "2"

  test "Subtract null treated as zero":
    let source = "{% decrement x %}{% decrement x %}"
    let data = initTable[string, VMValue]()
    check render_template(source, data) == "-1-2"

  test "Increment from null":
    let source = "{% increment x %}{% increment x %}"
    let data = initTable[string, VMValue]()
    check render_template(source, data) == "01"

  test "Unless tag - condition false":
    let source = "{% unless false %}yes{% endunless %}"
    let data = initTable[string, VMValue]()
    check render_template(source, data) == "yes"

  test "Unless tag - condition true":
    let source = "{% unless true %}yes{% endunless %}"
    let data = initTable[string, VMValue]()
    check render_template(source, data) == ""

  test "Unless tag with else":
    let source = "{% unless true %}yes{% else %}no{% endunless %}"
    let data = initTable[string, VMValue]()
    check render_template(source, data) == "no"

suite "Forloop Helper":
  test "Forloop index and index0":
    let source = "{% for i in items %}{{ forloop.index }}-{{ forloop.index0 }} {% endfor %}"
    let data = {"items": vmArray(@[vmInt(1), vmInt(2), vmInt(3)])}.toTable
    check render_template(source, data) == "1-0 2-1 3-2 "

  test "Forloop first and last":
    let source = "{% for i in items %}{{ forloop.first }}-{{ forloop.last }} {% endfor %}"
    let data = {"items": vmArray(@[vmInt(1), vmInt(2), vmInt(3)])}.toTable
    check render_template(source, data) == "true-false false-false false-true "

  test "Forloop length":
    let source = "{% for i in items %}{{ forloop.length }} {% endfor %}"
    let data = {"items": vmArray(@[vmInt(1), vmInt(2), vmInt(3)])}.toTable
    check render_template(source, data) == "3 3 3 "

  test "Forloop rindex and rindex0":
    let source = "{% for i in items %}{{ forloop.rindex }}-{{ forloop.rindex0 }} {% endfor %}"
    let data = {"items": vmArray(@[vmInt(1), vmInt(2), vmInt(3)])}.toTable
    check render_template(source, data) == "3-2 2-1 1-0 "

  test "Forloop goes out of scope after loop":
    let source = "{% for i in items %}{{ forloop.length }} {% endfor %}{{ forloop.length }}"
    let data = {"items": vmArray(@[vmInt(1), vmInt(2)])}.toTable
    check render_template(source, data) == "2 2 "

  test "Nested forloop parentloop":
    let source = "{% for i in (1..2) %}{% for j in (1..2) %}{{ forloop.parentloop.index }}-{{ forloop.index }} {% endfor %}{% endfor %}"
    let data = initTable[string, VMValue]()
    check render_template(source, data) == "1-1 1-2 2-1 2-2 "

  test "Parentloop undefined for top-level loop":
    let source = "{% for i in (1..2) %}{{ forloop.parentloop.index }}{% endfor %}"
    let data = initTable[string, VMValue]()
    check render_template(source, data) == ""

  test "Forloop visible inside an include partial":
    # The lazy scheme keeps forloop out of locals, so the include handler
    # binds a snapshot into the sub-VM's variables.
    let source = "{% for i in items %}{% include 'p' %}{% endfor %}"
    let data = {"items": vmArray(@[vmInt(1), vmInt(2)])}.toTable
    let partials = {"p": "{{ forloop.index }}"}.toTable
    check render_template(source, data, partials) == "12"

  test "Forloop stays invisible inside a render partial":
    let source = "{% for i in items %}{% render 'p' %}{% endfor %}"
    let data = {"items": vmArray(@[vmInt(1), vmInt(2)])}.toTable
    let partials = {"p": "[{{ forloop.index }}]"}.toTable
    check render_template(source, data, partials) == "[][]"

  test "Tablerowloop visible inside an include partial":
    let source = "{% tablerow i in items %}{% include 'p' %}{% endtablerow %}"
    let data = {"items": vmArray(@[vmInt(1), vmInt(2)])}.toTable
    let partials = {"p": "{{ tablerowloop.col }}"}.toTable
    check render_template(source, data, partials) ==
      "<tr class=\"row1\">\n<td class=\"col1\">1</td><td class=\"col2\">2</td></tr>\n"

suite "Include Scope":
  # Ruby Liquid pushes an include's parameters as a scope of their own:
  # everything the include renders sees them, the page after it does not.
  let posts = to_vm_value(@["a", "b"])

  test "A nested include sees its parent include's parameters, two levels deep":
    let partials = {
      "outer": "outer {{ p.size }}; {% include 'middle' %}",
      "middle": "middle {{ p.size }}; {% include 'inner' %}",
      "inner": "inner {{ p.size }}",
    }.toTable
    let data = {"posts": posts}.toTable
    check render_template("{% include 'outer', p: posts %}", data, partials) ==
      "outer 2; middle 2; inner 2"
    check render_template("{% include 'outer' p: posts %}", data, partials) ==
      "outer 2; middle 2; inner 2"

  test "A loop in a partial between two includes hides the outer parameter":
    # The parameters are looked up through the includes around a partial,
    # and at each level a loop binding the name is a scope inside it.
    let partials = {
      "middle": "{% for p in nums %}{% include 'inner' %}{% endfor %}",
      "inner": "<{{ p }}>",
      "three": "{% include 'two', p: 'two' %}{{ p }}",
      "two": "{% include 'one' %}{{ p }}",
      "one": "{{ p }}",
    }.toTable
    let data = {"nums": to_vm_value(@[7, 8]), "p": vmString("page")}.toTable
    check render_template("{% include 'middle', p: 'kw' %}", data, partials) ==
      "<7><8>"
    check render_template("{% include 'three', p: 'three' %}{{ p }}", data,
                          partials) == "twotwothreepage"

  test "An include's parameters are gone after it":
    let partials = {
      "outer": "{{ p }}{% include 'inner' %}",
      "inner": "({{ p }})",
    }.toTable
    check render_template("{% include 'outer', p: 'x' %}[{{ p }}]",
                          initTable[string, VMValue](), partials) == "x(x)[]"

  test "An inner include's own parameter shadows the outer one for that include only":
    let partials = {
      "outer": "{{ v }}{% include 'leaf', v: 'inner' %}{{ v }}{% include 'leaf' %}",
      "leaf": "({{ v }})",
    }.toTable
    check render_template("{% include 'outer', v: 'outer' %}",
                          initTable[string, VMValue](), partials) ==
      "outer(inner)outer(outer)"

  test "A with, as or for value reaches nested includes and is gone after":
    let partials = {
      "card": "[{{ card }}{% include 'leaf' %}]",
      "alias": "[{{ a }}{% include 'leaf' %}]",
      "leaf": "({{ card }}{{ a }})",
    }.toTable
    let data = {"posts": posts, "one": vmString("1")}.toTable
    check render_template("{% include 'card' with one %}<{{ card }}>",
                          data, partials) == "[1(1)]<>"
    check render_template("{% include 'alias' with one as a %}<{{ a }}>",
                          data, partials) == "[1(1)]<>"
    check render_template("{% include 'card' for posts %}<{{ card }}>",
                          data, partials) == "[a(a)][b(b)]<>"

  test "A loop variable in the include shadows a parameter of the same name":
    let partials = {
      "looper": "{% for item in nums %}{{ item }}{% include 'show' %}{% endfor %}-{{ item }}",
      "show": "({{ item }})",
    }.toTable
    let data = {"nums": to_vm_value(@[7, 8])}.toTable
    check render_template("{% include 'looper', item: 'kw' %}", data, partials) ==
      "7(7)8(8)-kw"

  test "Render stays isolated from include parameters":
    let partials = {
      "outer": "{{ v }}{% render 'leaf' %}{% render 'leaf', v: 'passed' %}",
      "leaf": "({{ v }})",
    }.toTable
    check render_template("{% include 'outer', v: 'outer' %}",
                          initTable[string, VMValue](), partials) ==
      "outer()(passed)"

  test "A nested render sees only what it is passed":
    let partials = {
      "outer": "{{ v }}{% render 'leaf' %}{% render 'leaf', v: 'inner' %}{% include 'leaf' %}",
      "leaf": "({{ v }})",
    }.toTable
    check render_template("{% render 'outer', v: 'outer' %}",
                          initTable[string, VMValue](), partials) ==
      "outer()(inner)(outer)"

# Helper for tracked rendering
proc render_tracked_template(source: string, data: Table[string, VMValue],
                              partials: Table[string, string] = initTable[string, string]()):
                              tuple[output: string, accessed: HashSet[string]] =
  let sections = lex(source)
  let compiled = compile(sections, source)
  result = render_tracked(compiled.bytecode, compiled.strings, compiled.constants, data, partials)

suite "Access Tracking":
  test "Simple variable access":
    let (output, accessed) = render_tracked_template("{{ name }}", {"name": vmString("Alice")}.toTable)
    check output == "Alice"
    check "name" in accessed

  test "Property path tracking":
    var user = initOrderedTable[string, VMValue]()
    user["name"] = vmString("Bob")
    let (output, accessed) = render_tracked_template("{{ user.name }}", {"user": vmObject(user)}.toTable)
    check output == "Bob"
    check "user.name" in accessed

  test "Deep property path":
    var city = initOrderedTable[string, VMValue]()
    city["name"] = vmString("Stockholm")
    var address = initOrderedTable[string, VMValue]()
    address["city"] = vmObject(city)
    var user = initOrderedTable[string, VMValue]()
    user["address"] = vmObject(address)
    let (output, accessed) = render_tracked_template("{{ user.address.city.name }}",
      {"user": vmObject(user)}.toTable)
    check output == "Stockholm"
    check "user.address.city.name" in accessed

  test "Array index tracking":
    let items = vmArray(@[vmString("a"), vmString("b"), vmString("c")])
    let (output, accessed) = render_tracked_template("{{ items[0] }}", {"items": items}.toTable)
    check output == "a"
    check "items[0]" in accessed

  test "Multiple variables":
    let data = {"a": vmString("1"), "b": vmString("2"), "c": vmString("3")}.toTable
    let (output, accessed) = render_tracked_template("{{ a }}{{ b }}", data)
    check output == "12"
    check "a" in accessed
    check "b" in accessed
    check "c" notin accessed  # Unused context var not tracked

  test "Local variable not tracked":
    let data = initTable[string, VMValue]()
    let (output, accessed) = render_tracked_template("{% assign x = 1 %}{{ x }}", data)
    check output == "1"
    check accessed.len == 0  # Locals are not context dependencies

  test "Filter with context arg":
    let data = {"name": vmString("hello"), "suffix": vmString("!")}.toTable
    let (output, accessed) = render_tracked_template("{{ name | append: suffix }}", data)
    check output == "hello!"
    check "name" in accessed
    check "suffix" in accessed

  test "Conditional branch - false path not reached":
    let data = {"show": vmBool(false), "name": vmString("Alice")}.toTable
    let (output, accessed) = render_tracked_template("{% if show %}{{ name }}{% endif %}", data)
    check output == ""
    check "show" in accessed    # Condition was evaluated
    check "name" notin accessed  # Body not reached

  test "Conditional branch - true path reached":
    let data = {"show": vmBool(true), "name": vmString("Alice")}.toTable
    let (output, accessed) = render_tracked_template("{% if show %}{{ name }}{% endif %}", data)
    check output == "Alice"
    check "show" in accessed
    check "name" in accessed

  test "For loop tracks collection":
    let items = vmArray(@[vmInt(1), vmInt(2), vmInt(3)])
    let (output, accessed) = render_tracked_template(
      "{% for item in items %}{{ item }}{% endfor %}",
      {"items": items}.toTable)
    check output == "123"
    check "items" in accessed  # Collection dependency tracked

  test "Include transitive tracking":
    let data = {"title": vmString("Hello")}.toTable
    let partials = {"header": "{{ title }}"}.toTable
    let (output, accessed) = render_tracked_template(
      "{% include 'header' %}", data, partials)
    check output == "Hello"
    check "title" in accessed  # Transitive through partial

  test "Render transitive tracking":
    let data = {"greeting": vmString("Hi")}.toTable
    let partials = {"widget": "{{ greeting }}"}.toTable
    let (output, accessed) = render_tracked_template(
      "{% render 'widget' %}", data, partials)
    # render has isolated scope, so greeting should NOT be accessed from parent context
    check output == ""
    check "greeting" notin accessed

  test "Comparison tracks both operands":
    let data = {"a": vmInt(1), "b": vmInt(2)}.toTable
    let (output, accessed) = render_tracked_template("{% if a == b %}yes{% endif %}", data)
    check output == ""
    check "a" in accessed
    check "b" in accessed

  test "Comparisons joined by and track every operand":
    let data = {"a": vmInt(1), "b": vmInt(2), "c": vmInt(3)}.toTable
    let (output, accessed) = render_tracked_template(
      "{% if a == 1 and b == 2 %}yes{% endif %}", data)
    check output == "yes"
    check "a" in accessed
    check "b" in accessed
    check "c" notin accessed

  test "An ordering comparison with nil tracks the path it read":
    let data = {"page": make_object(("title", vmString("t")))}.toTable
    let (output, accessed) = render_tracked_template(
      "{% if page.count > 0 %}yes{% else %}no{% endif %}", data)
    check output == "no"
    check "page.count" in accessed
    check "page.title" notin accessed

  test "Assign from context then use":
    let data = {"original": vmString("value")}.toTable
    let (output, accessed) = render_tracked_template(
      "{% assign copy = original %}{{ copy }}", data)
    check output == "value"
    # original was read from context to create the local
    check "original" in accessed

  test "Size property tracking":
    let items = vmArray(@[vmInt(1), vmInt(2)])
    let (output, accessed) = render_tracked_template("{{ items.size }}", {"items": items}.toTable)
    check output == "2"
    check "items.size" in accessed

  test "A nested include's read of a parameter records the argument":
    # collection is also a context variable: the parameter shadows it, so
    # reading collection inside must not record a dependency on it.
    let data = {
      "posts": to_vm_value(@["a", "b"]),
      "collection": to_vm_value(@["x", "y", "z"]),
    }.toTable
    let partials = {
      "outer": "{{ collection.size }}{% include 'inner' %}",
      "inner": "{{ collection.size }}",
    }.toTable
    let (output, accessed) = render_tracked_template(
      "{% include 'outer', collection: posts %}", data, partials)
    check output == "22"
    check "posts" in accessed
    for path in accessed:
      check not path.startsWith("collection")

  test "Date filter tracks the date it formats":
    var post = initOrderedTable[string, VMValue]()
    post["date"] = vmString("2024-01-07T00:30:00+01:00")
    post["title"] = vmString("unused")
    let (output, accessed) = render_tracked_template("{{ post.date | date: '%Y-%m-%d' }}",
      {"post": vmObject(post)}.toTable)
    check output == "2024-01-07"
    check "post.date" in accessed
    check "post.title" notin accessed
