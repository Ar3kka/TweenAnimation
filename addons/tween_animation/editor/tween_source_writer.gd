@tool
extends RefCounted
## Optimistic source edits: preserve untouched text and reject stale snapshots.
## The UI supplies data/bindings/locations, never requires code in Visual mode.

const SYNTAX = preload("res://addons/tween_animation/editor/source_syntax.gd")
const MODEL = preload("res://addons/tween_animation/editor/tween_source.gd")

static func encode(value: Variant, language: String) -> String:
	if language == "gd":
		return var_to_str(value)
	if value is String:
		return JSON.stringify(value)
	if value is StringName:
		return "new Godot.StringName(" + JSON.stringify(str(value)) + ")"
	if value is bool:
		return "true" if value else "false"
	if value is int:
		return str(value)
	if value is float:
		return str(value) + "f" if is_finite(value) else ""
	var type := typeof(value)
	var constructors := preload("res://addons/tween_animation/editor/key_values.gd").CONSTRUCTORS
	if constructors.has(type):
		var gd := var_to_str(value)
		var name: String = constructors[type][0]
		var args := gd.substr(name.length() + 1).trim_suffix(")").split(",")
		for index in args.size():
			args[index] = args[index].strip_edges() + ("" if type in [TYPE_VECTOR2I, TYPE_VECTOR3I, TYPE_VECTOR4I, TYPE_RECT2I] else "f")
		return "new Godot." + name + "(" + ", ".join(args) + ")"
	return ""


static func node_expression(owner: Node, target: Node, language: String) -> String:
	if owner == target:
		return "self" if language == "gd" else "this"
	var path := str(owner.get_path_to(target))
	return "get_node(" + JSON.stringify(path) + ")" if language == "gd" else "GetNode(" + JSON.stringify(path) + ")"


static func binding(data: Dictionary, owner: Node, target: Node, property: String, method: Dictionary, language: String) -> Dictionary:
	var mode := str(data.get("mode", "constant"))
	if mode == "keep":
		return {"ok": true, "text": str(data.text)}
	if mode == "parameter":
		var name := str(data.get("name", ""))
		for parameter in method.parameters:
			if parameter.name != name:
				continue
			var declared := str(parameter.type).to_lower().trim_prefix("godot.")
			var expected := type_string(typeof(data.get("value"))).to_lower()
			var numbers := ["float", "double", "single", "int", "int32", "int64", "long"]
			if declared not in ["variant", "var", "object"] and declared != expected and not (declared in numbers and expected in numbers):
				return {"ok": false, "error": "Choose a method parameter matching " + expected + "; " + name + " is " + declared + "."}
			return {"ok": true, "text": name}
		return {"ok": false, "error": "Choose a parameter declared by this method."}
	var value: Variant = data.get("value")
	var encoded := encode(value, language)
	if encoded.is_empty():
		return {"ok": false, "error": "This value cannot be generated as a safe literal."}
	if mode == "constant":
		return {"ok": true, "text": encoded}
	var expression := node_expression(owner, target, language)
	var field := str(data.get("property", property)) if mode == "property" else property
	if language == "gd":
		expression += ".get_indexed(^" + JSON.stringify(field) + ")"
	else:
		expression += ".GetIndexed(new Godot.NodePath(" + JSON.stringify(field) + "))"
	if mode == "property":
		var actual: Variant = target.get_indexed(NodePath(field))
		if typeof(actual) != typeof(value) and not ((actual is float or actual is int) and (value is float or value is int)):
			return {"ok": false, "error": "Choose a node property with the same value type as the animated property."}
		return {"ok": true, "text": expression}
	if mode == "relative":
		if language == "cs":
			var conversions := {TYPE_VECTOR2: "AsVector2", TYPE_VECTOR3: "AsVector3", TYPE_VECTOR4: "AsVector4", TYPE_COLOR: "AsColor", TYPE_INT: "AsInt64", TYPE_FLOAT: "AsDouble"}
			if not conversions.has(typeof(value)):
				return {"ok": false, "error": "Relative binding needs a numeric, vector or color offset."}
			expression += "." + str(conversions[typeof(value)]) + "()"
		return {"ok": true, "text": expression + " + " + encoded}
	return {"ok": false, "error": "Unknown binding choice."}


static func patch_arguments(source: String, operation: Dictionary, changes: Dictionary) -> Dictionary:
	if source.sha256_text() != operation.hash:
		return {"ok": false, "error": "The script changed. Rescan before applying this edit."}
	if not operation.verified:
		return {"ok": false, "error": "The receiver is not verified as Tween/Tweenimator. This call is source-only."}
	var edits: Array[Dictionary] = []
	var args: Array = operation.args
	var appended := {}
	for key in changes:
		var index: int = key if key is int else operation.names.find(str(key))
		if index < 0 or index >= operation.names.size():
			return {"ok": false, "error": "Unknown parameter."}
		if index < args.size():
			edits.append({"start": args[index].start, "end": args[index].end, "text": str(changes[key])})
		else:
			appended[index] = changes[key]
	if not appended.is_empty():
		var schema: Dictionary = MODEL.schemas().get(operation.api, {})
		var defaults: Array = schema.get("default_args", [])
		var names: Array = operation.names
		var tail := ""
		var last: int = appended.keys().max()
		for index in range(args.size(), last + 1):
			var expression := str(appended.get(index, ""))
			if expression.is_empty():
				var default_index := index - (names.size() - defaults.size())
				if default_index < 0 or default_index >= defaults.size():
					return {"ok": false, "error": "A required earlier argument is missing."}
				expression = encode(defaults[default_index], operation.language)
			tail += (", " if not args.is_empty() or index > args.size() else "") + expression
		var closing: int = operation.call.end - 1
		edits.append({"start": closing, "end": closing, "text": tail})
	return _edits(source, edits)


static func _edits(source: String, edits: Array[Dictionary]) -> Dictionary:
	edits.sort_custom(func(a, b): return a.start > b.start)
	var right := source.length() + 1
	for edit in edits:
		if edit.end > right or edit.start < 0 or edit.end < edit.start:
			return {"ok": false, "error": "Source ranges overlap; rescan before editing."}
		source = source.left(edit.start) + str(edit.text) + source.substr(edit.end)
		right = edit.start
	return {"ok": true, "source": source}


static func location(source: String, method: Dictionary, anchor: Dictionary) -> Dictionary:
	var kind := str(anchor.get("kind", "end"))
	var indent := str(method.indent) + ("\t" if method.language == "gd" else "    ")
	if not method.statements.is_empty():
		indent = str(method.statements[0].indent)
	if kind in ["before", "after"]:
		for statement in method.statements:
			if statement.start == int(anchor.get("start", -1)):
				if statement.block:
					return {"ok": false, "error": "Choose a complete statement, not a block header."}
				return {"ok": true, "offset": statement.start if kind == "before" else statement.end, "indent": statement.indent}
		return {"ok": false, "error": "That placement no longer exists. Rescan the script."}
	if kind == "start":
		return {"ok": true, "offset": method.body, "indent": indent}
	# End of a method must stay outside nested branches; insert before a final return.
	for index in range(method.statements.size() - 1, -1, -1):
		var statement: Dictionary = method.statements[index]
		if not statement.conditional and not statement.block and str(statement.text).strip_edges().begins_with("return"):
			return {"ok": true, "offset": statement.start, "indent": statement.indent}
	var offset := int(method.end)
	if method.language == "gd":
		while offset > int(method.body) and source[offset - 1] in [" ", "\t", "\n", "\r"]:
			offset -= 1
	return {"ok": true, "offset": offset, "indent": indent}


## Find a preceding live-looking Tween in this method, including inline stores.
static func previous_tween(source: String, method: Dictionary, offset: int) -> Dictionary:
	var bindings: Dictionary = MODEL._bindings(source.left(int(method.start)))
	var result := {}
	for statement in method.statements:
		if statement.end > offset or statement.conditional or statement.block:
			continue
		var text := str(statement.text)
		if "await " in text or ".kill(" in text or ".Kill(" in text:
			result = {}
			continue
		var local: Dictionary = MODEL._bindings(text)
		bindings.merge(local, true)
		for variable in local:
			if MODEL._handle_kind(str(local[variable]), bindings) == "created":
				result = {"expression": str(variable), "statement": statement.start}
		for call in SYNTAX.calls(source, statement):
			var handle := str(call.receiver).get_slice(".", 0)
			if MODEL.NATIVE.has(call.api) and MODEL._handle_kind(str(bindings.get(handle, "")), bindings) == "created":
				result = {"expression": handle, "statement": statement.start}
			if call.api != "store" or call.args.size() < 2:
				continue
			var manager_name := str(call.receiver)
			var definition := str(bindings.get(manager_name, ""))
			if "Tweenimator" not in definition and "tweenimator.gd" not in definition:
				continue
			var name: Variant = MODEL.text_literal(str(call.args[0].text))
			if name is String:
				var expression := manager_name + ".get_tween(&" + JSON.stringify(name) + ")" if method.language == "gd" else "((Tween)" + manager_name + '.Call("get_tween", new StringName(' + JSON.stringify(name) + ')).AsGodotObject())'
				result = {"expression": expression, "statement": statement.start, "manager": manager_name, "key": name}
	return result


static func insert_property(source: String, method: Dictionary, anchor: Dictionary, target: Node, property: String, destination: Dictionary, duration: Dictionary, interval: Dictionary, sequence: String = "auto", manager: Dictionary = {}) -> Dictionary:
	if source.sha256_text() != method.hash:
		return {"ok": false, "error": "The script changed. Rescan before adding a key."}
	if method.static:
		return {"ok": false, "error": "Choose an instance method so the animation has a node owner."}
	var place := location(source, method, anchor)
	if not place.ok:
		return place
	var resolved_value := binding(destination, method.owner, target, property, method, method.language)
	var resolved_duration := binding(duration, method.owner, target, property, method, method.language)
	var resolved_interval := binding(interval, method.owner, target, property, method, method.language)
	for result in [resolved_value, resolved_duration, resolved_interval]:
		if not result.ok:
			return result
	var receiver := ""
	if sequence == "auto":
		var pattern := RegEx.new()
		pattern.compile("(?:var|Tween)[ \\t]+([A-Za-z_]\\w*)[^=]*=[^;\\n]*(?:create_tween|CreateTween)\\(")
		for statement in method.statements:
			if statement.end <= place.offset and not statement.conditional:
				var assigned := pattern.search(statement.text)
				if assigned:
					receiver = assigned.get_string(1)
	var previous_receiver := receiver
	var previous_info := {}
	if sequence == "auto" and not manager.is_empty():
		previous_info = previous_tween(source, method, int(place.offset))
		previous_receiver = str(previous_info.get("expression", ""))
		receiver = ""
	var declarations := ""
	if receiver.is_empty():
		receiver = "tweenimation_step"
		var suffix := 1
		while receiver in source:
			receiver = "tweenimation_step_" + str(suffix)
			suffix += 1
		declarations = ("var " + receiver + " := create_tween()" if method.language == "gd" else "var " + receiver + " = CreateTween();") + "\n" + str(place.indent)
	var global_declaration := ""
	var global_offset := -1
	var helper_instance := ""
	var helper_name := ""
	if not manager.is_empty():
		var instance := str(manager.get("instance", ""))
		var tween_name := str(manager.get("name", "")).strip_edges()
		if tween_name.is_empty():
			return {"ok": false, "error": "Give this Tween a name for its Tweenimator registry."}
		if not instance.is_empty() and manager.get("store", true):
			if _key_sites(source, instance, method).any(func(site): return site.key == tween_name):
				return {"ok": false, "error": "Tween name '" + tween_name + "' is already used in " + instance + ". Choose a unique name."}
		var manager_declaration := ""
		if instance.is_empty():
			instance = "tweenimator"
			while instance in source:
				instance += "_new"
			manager_declaration = ("var " + instance + " := Tweenimator.new(self)" if method.language == "gd" else "var " + instance + ' = GD.Load<Script>("res://addons/tween_animation/src/tweenimator.gd").New(this);') + "\n" + str(place.indent)
			if manager.get("scope", "local") == "global":
				# Node-target helper methods infer their owner when the effect starts.
				global_declaration = (str(method.indent) + "var " + instance + " := Tweenimator.new()" if method.language == "gd" else str(method.indent) + "private Godot.GodotObject " + instance + ' = GD.Load<Script>("res://addons/tween_animation/src/tweenimator.gd").New();') + "\n\n"
				global_offset = source.rfind("\n", maxi(0, int(method.start) - 1)) + 1
				manager_declaration = ""
		if not manager.get("store", true):
			var requested := tween_name.to_snake_case().validate_node_name().replace(" ", "_")
			if not requested.is_valid_identifier():
				return {"ok": false, "error": "Use a valid identifier for a local Tween variable (letters, digits and underscores)."}
			receiver = requested
			var used := SYNTAX.mask(source)
			var identifiers := RegEx.new()
			identifiers.compile("\\b" + requested + "(?:_[0-9]+)?\\b")
			var suffix := 2
			while identifiers.search_all(used).any(func(found): return found.get_string() == receiver):
				receiver = requested + "_" + str(suffix)
				suffix += 1
		helper_instance = instance
		helper_name = tween_name
		declarations = manager_declaration
	var node := node_expression(method.owner, target, method.language)
	var call: String = receiver + (".tween_property(" if method.language == "gd" else ".TweenProperty(") + node + ", " + JSON.stringify(property) + ", " + resolved_value.text + ", " + resolved_duration.text + ")" + ("" if method.language == "gd" else ";")
	var wait: String = resolved_interval.text
	if not (interval.get("mode", "constant") == "constant" and float(interval.get("value", 0.0)) == 0.0):
		call += "\n" + str(place.indent) + receiver + (".tween_interval(" if method.language == "gd" else ".TweenInterval(") + wait + ")" + ("" if method.language == "gd" else ";")
	if not manager.is_empty():
		var api := "custom"
		var value_text: String = resolved_value.text
		if property == "position" and (target is Node2D or target is Node3D or target is Control):
			api = "move_to"
			if destination.get("mode", "constant") == "relative":
				api = "move_by"
				value_text = encode(destination.value, method.language)
		elif property == "scale" and (target is Node2D or target is Node3D or target is Control):
			api = "scale_to"
		elif property == "rotation" and (target is Node2D or target is Node3D or target is Control):
			api = "rotate_to"
		elif property == "rotation_degrees" and (target is Node2D or target is Node3D):
			api = "rotate_degrees"
		elif property == "size" and target is Control:
			api = "resize_to"
		elif property == "modulate:a" and target is CanvasItem:
			api = "fade_to"
		var args := node + ", "
		if api == "custom":
			args += ("^" + JSON.stringify(property) if method.language == "gd" else "new Godot.NodePath(" + JSON.stringify(property) + ")") + ", "
		args += value_text + ", " + resolved_duration.text
		if not (interval.get("mode", "constant") == "constant" and float(interval.get("value", 0.0)) == 0.0):
			args += (", -1" if api == "custom" else "") + ", " + resolved_interval.text
		var effect_instance := helper_instance
		if sequence == "auto" and not previous_receiver.is_empty():
			if previous_info.get("manager", "") == helper_instance and previous_info.has("key"):
				previous_receiver = encode(StringName(previous_info.key), method.language)
			effect_instance = helper_instance + ".on_tween(" + previous_receiver + ")" if method.language == "gd" else "((Godot.GodotObject)" + helper_instance + '.Call("on_tween", ' + previous_receiver + ').AsGodotObject())'
		if method.language == "gd":
			var effect_call := effect_instance + "." + api + "(" + args + ")"
			call = helper_instance + ".store(&" + JSON.stringify(helper_name) + ", " + effect_call + ")" if manager.get("store", true) else "var " + receiver + " := " + effect_call
		else:
			var effect_call := "(Tween)" + effect_instance + '.Call("' + api + '", ' + args + ').AsGodotObject()'
			call = helper_instance + '.Call("store", new StringName(' + JSON.stringify(helper_name) + '), ' + effect_call + ');' if manager.get("store", true) else "var " + receiver + " = " + effect_call + ";"
	var insertion: String = "\n" + str(place.indent) + declarations + call + "\n\n" + str(place.indent)
	var offset := int(place.offset)
	if str(anchor.get("kind", "")) == "before":
		var line_start := source.rfind("\n", maxi(0, offset - 1)) + 1
		if source.substr(line_start, offset - line_start).strip_edges().is_empty():
			offset = line_start
			insertion = str(place.indent) + declarations + call + "\n\n"
	var updated := source.left(offset) + insertion + source.substr(offset)
	var preview_offset := offset
	if global_offset >= 0:
		updated = updated.left(global_offset) + global_declaration + updated.substr(global_offset)
		preview_offset += global_declaration.length()
	return {"ok": true, "source": updated, "line": SYNTAX.line_at(updated, preview_offset), "offset": preview_offset, "inserted_length": insertion.length(), "global_offset": global_offset, "global_lines": global_declaration.count("\n"), "global_length": global_declaration.length(), "sequence": receiver}



static func move_statement(source: String, operation: Dictionary, method: Dictionary, anchor: Dictionary) -> Dictionary:
	if source.sha256_text() != operation.hash or source.sha256_text() != method.hash:
		return {"ok": false, "error": "The script changed. Rescan before moving a key."}
	if operation.method.id != method.id or operation.path != method.path:
		return {"ok": false, "error": "Moving an existing statement across methods can change local variable scope. Create a new key in the destination method instead; the original stays intact."}
	var place := location(source, method, anchor)
	if not place.ok:
		return place
	var statement: Dictionary = operation.statement
	if place.offset >= statement.start and place.offset <= statement.end:
		return {"ok": false, "error": "Choose a different statement or method boundary."}
	if str(statement.text).count("tween_property(") + str(statement.text).count("TweenProperty(") > 1:
		return {"ok": false, "error": "Multiple calls share this statement; move it in the source editor to preserve its structure."}
	# Never move a use above its local receiver's declaration.
	var receiver := str(operation.receiver).get_slice(".", 0)
	for item in method.statements:
		if item.start < statement.start and item.end > place.offset and receiver in str(item.text) and "=" in str(item.text):
			return {"ok": false, "error": "That placement precedes the Tween/manager declaration. Choose a later location."}
	var text := str(statement.text)
	var edits: Array[Dictionary] = [{"start": statement.start, "end": statement.end, "text": ""}, {"start": place.offset, "end": place.offset, "text": "\n" + str(place.indent) + text + "\n" + str(place.indent)}]
	return _edits(source, edits)


## Selected statement plus the receiver/manager declarations that support it.
static func _registry_methods(source: String, manager: String, selected_method: Dictionary) -> Array[Dictionary]:
	var local := MODEL._bindings(source.substr(selected_method.body, selected_method.end - selected_method.body)).has(manager)
	var result: Array[Dictionary] = []
	for method in SYNTAX.methods(source, str(selected_method.language)):
		if local and method.id != selected_method.id:
			continue
		if not local and method.id != selected_method.id and MODEL._bindings(source.substr(method.body, method.end - method.body)).has(manager):
			continue
		method.statements = SYNTAX.statements(source, method)
		result.append(method)
	return result


static func _registry_key(text: String) -> Variant:
	var value := text.strip_edges()
	if value.begins_with("new StringName(") or value.begins_with("new Godot.StringName("):
		value = value.substr(value.find("(") + 1).trim_suffix(")")
	return MODEL.text_literal(value)


static func _key_sites(source: String, manager: String, method: Dictionary) -> Array[Dictionary]:
	var sites: Array[Dictionary] = []
	var masked := SYNTAX.mask(source)
	for scope in _registry_methods(source, manager, method):
		for statement in scope.statements:
			for call in SYNTAX.calls(source, statement):
				if str(call.receiver) not in [manager, "self." + manager, "this." + manager]:
					continue
				var api := str(call.api)
				var index := 0
				if api == "call" and not call.args.is_empty():
					api = str(MODEL.text_literal(str(call.args[0].text)))
					index = 1
				if api not in ["store", "create", "get_tween", "has_tween", "pause", "resume", "stop_named", "release", "on_tween"] or call.args.size() <= index:
					continue
				var arg: Dictionary = call.args[index]
				var key: Variant = _registry_key(str(arg.text))
				if key is String:
					sites.append({"key": key, "start": arg.start, "end": arg.end, "api": api, "statement": statement.start})
		var pattern := RegEx.new()
		pattern.compile("\\b" + manager + "[ \t]*\\.[ \t]*tweens[ \t]*\\[")
		for found in pattern.search_all(masked.substr(scope.body, scope.end - scope.body)):
			var opening: int = scope.body + found.get_end() - 1
			var closing := SYNTAX.matching(masked, opening)
			if closing < 0:
				continue
			var key: Variant = _registry_key(source.substr(opening + 1, closing - opening - 1))
			if key is String:
				sites.append({"key": key, "start": opening + 1, "end": closing, "api": "dictionary", "statement": -1})
	return sites


static func identity_info(source: String, operation: Dictionary) -> Dictionary:
	var created: Dictionary = MODEL._bindings(str(operation.statement.text))
	var receiver := str(operation.receiver).get_slice(".", 0)
	for statement in operation.method.statements:
		for call in SYNTAX.calls(source, statement):
			var key_index := 1 if call.api == "call" and not call.args.is_empty() and MODEL.text_literal(str(call.args[0].text)) == "store" else 0
			if (call.api != "store" and key_index == 0) or call.args.size() < key_index + 2:
				continue
			var handle := str(call.args[key_index + 1].text).strip_edges()
			if statement.start == operation.statement.start or created.has(handle) or handle == receiver:
				var key: Variant = _registry_key(str(call.args[key_index].text))
				if key is String and str(call.receiver).is_valid_identifier():
					return {"kind": "key", "name": key, "manager": str(call.receiver)}
	if operation.helper and created.is_empty():
		return {"kind": "anonymous", "name": "Unnamed Tween", "manager": receiver}
	var name := str(created.keys()[0]) if not created.is_empty() else receiver
	return {"kind": "variable", "name": name, "manager": ""}


static func rename_identity(source: String, operation: Dictionary, requested: String) -> Dictionary:
	if source.sha256_text() != operation.hash:
		return {"ok": false, "error": "The script changed. Rescan before renaming."}
	var info := identity_info(source, operation)
	var name := requested.strip_edges()
	if name.is_empty() or name == info.name:
		return {"ok": false, "error": "Enter a different, non-empty name."}
	var edits: Array[Dictionary] = []
	if info.kind == "key":
		var sites := _key_sites(source, str(info.manager), operation.method)
		if sites.any(func(site): return site.key == name):
			return {"ok": false, "error": "That key is already referenced in this Tweenimator. Choose a unique name."}
		for site in sites:
			if site.key == info.name:
				edits.append({"start": site.start, "end": site.end, "text": encode(StringName(name), operation.language)})
	else:
		if not name.is_valid_identifier() or not str(info.name).is_valid_identifier():
			return {"ok": false, "error": "A variable needs a valid identifier."}
		var scope_start := int(operation.method.start)
		var scope_end := int(operation.method.end)
		var scope := SYNTAX.mask(source).substr(scope_start, scope_end - scope_start)
		var collision := RegEx.new()
		collision.compile("\\b" + name + "\\b")
		if collision.search(scope) or operation.bindings.has(name):
			return {"ok": false, "error": "That identifier is already used in this context."}
		# Only rename a declared local; member fields and computed receivers need wider analysis.
		if not MODEL._bindings(source.substr(operation.method.body, operation.method.end - operation.method.body)).has(info.name):
			return {"ok": false, "error": "Only local Tween variables can be renamed here. Use Godot's script refactor tools for members."}
		var pattern := RegEx.new()
		pattern.compile("(?<![\\w.$%])" + str(info.name) + "\\b")
		for found in pattern.search_all(scope):
			edits.append({"start": scope_start + found.get_start(), "end": scope_start + found.get_end(), "text": name})
	if edits.is_empty():
		return {"ok": false, "error": "No statically identifiable references found. The source was preserved."}
	return _edits(source, edits)


static func tween_display_name(source: String, operation: Dictionary) -> String:
	if not operation.is_empty() and identity_info(source, operation).kind == "anonymous":
		return "Unnamed Tween"
	if operation.is_empty():
		return "Unnamed Tween"
	var created: Dictionary = MODEL._bindings(str(operation.statement.text))
	var receiver := str(operation.receiver).get_slice(".", 0)
	for statement in operation.method.statements:
		for call in SYNTAX.calls(source, statement):
			if call.api != "store" or call.args.size() < 2:
				continue
			var handle := str(call.args[1].text).strip_edges()
			if statement.start == operation.statement.start or created.has(handle) or handle == receiver:
				var key: Variant = MODEL.text_literal(str(call.args[0].text))
				if key is String:
					return str(key)
	if not created.is_empty():
		return str(created.keys()[0])
	return receiver if receiver.is_valid_identifier() else "Unnamed Tween"


## Match saved lines to their draft positions without a quadratic diff table.
## Unique line anchors plus unchanged gap edges preserve context after insertions.
static func source_draft_lines(saved: String, draft: String) -> Dictionary:
	var before := saved.split("\n")
	var after := draft.split("\n")
	var before_index := {}
	var after_index := {}
	for index in before.size():
		before_index[before[index]] = index if not before_index.has(before[index]) else -1
	for index in after.size():
		after_index[after[index]] = index if not after_index.has(after[index]) else -1
	var candidates: Array[Vector2i] = []
	for index in before.size():
		var new_index := int(after_index.get(before[index], -1))
		if before_index[before[index]] == index and new_index >= 0:
			candidates.append(Vector2i(index, new_index))
	# Longest ordered chain excludes moved blocks from unchanged line matches.
	var tails: Array[int] = []
	var previous: Array[int] = []
	for index in candidates.size():
		var low := 0
		var high := tails.size()
		while low < high:
			var middle := (low + high) / 2
			if candidates[tails[middle]].y < candidates[index].y:
				low = middle + 1
			else:
				high = middle
		previous.append(tails[low - 1] if low > 0 else -1)
		if low == tails.size():
			tails.append(index)
		else:
			tails[low] = index
	var anchors: Array[Vector2i] = []
	var cursor := tails.back() if not tails.is_empty() else -1
	while cursor >= 0:
		anchors.append(candidates[cursor])
		cursor = previous[cursor]
	anchors.reverse()
	anchors.append(Vector2i(before.size(), after.size()))
	var mapping := {}
	var old_start := 0
	var new_start := 0
	for anchor in anchors:
		var old_end := anchor.x
		var new_end := anchor.y
		while old_start < old_end and new_start < new_end and before[old_start] == after[new_start]:
			mapping[old_start] = new_start
			old_start += 1
			new_start += 1
		while old_start < old_end and new_start < new_end and before[old_end - 1] == after[new_end - 1]:
			old_end -= 1
			new_end -= 1
			mapping[old_end] = new_end
		if anchor.x < before.size():
			mapping[anchor.x] = anchor.y
		old_start = anchor.x + 1
		new_start = anchor.y + 1
	var unchanged := {}
	for old_line in mapping:
		unchanged[mapping[old_line]] = true
	var changed := PackedInt32Array()
	for index in after.size():
		if not unchanged.has(index):
			changed.append(index)
	return {"mapping": mapping, "changed": changed}


## Exact call range, distinct from declarations and enclosing callback statements.
static func source_call_highlight_lines(source: String, operation: Dictionary) -> PackedInt32Array:
	var lines := PackedInt32Array()
	if operation.is_empty() or source.sha256_text() != operation.get("hash", ""):
		return lines
	var call: Dictionary = operation.get("call", {})
	if not call.has("start") or not call.has("end"):
		return lines
	var first := int(call.start)
	var last := mini(int(call.end), source.length())
	if first < 0 or first >= last:
		return lines
	for line in range(SYNTAX.line_at(source, first) - 1, SYNTAX.line_at(source, last - 1)):
		lines.append(line)
	return lines


static func source_highlight_lines(source: String, operation: Dictionary) -> PackedInt32Array:
	var lines := PackedInt32Array()
	if operation.is_empty() or source.sha256_text() != operation.get("hash", ""):
		return lines
	var statement: Dictionary = operation.statement
	var last := int(statement.end)
	while last > int(statement.start) and source[last - 1] in ["\n", "\r", " ", "\t"]:
		last -= 1
	for line in range(SYNTAX.line_at(source, statement.start) - 1, SYNTAX.line_at(source, last) ):
		if not line in lines:
			lines.append(line)
	var created: Dictionary = MODEL._bindings(str(statement.text))
	for sibling in operation.method.statements:
		for call in SYNTAX.calls(source, sibling):
			if call.api == "store" and call.args.size() >= 2 and created.has(str(call.args[1].text).strip_edges()):
				for line in range(SYNTAX.line_at(source, sibling.start) - 1, SYNTAX.line_at(source, sibling.end)):
					if not line in lines:
						lines.append(line)
	var names: Array[String] = [str(operation.receiver).get_slice(".", 0)]
	var definition := str(operation.bindings.get(names[0], ""))
	for variable in operation.bindings:
		var value := str(operation.bindings[variable])
		if ("Tweenimator" in value or "tweenimator.gd" in value) and (str(variable) in str(statement.text) or definition.begins_with(str(variable) + ".")):
			names.append(str(variable))
	var methods := SYNTAX.methods(source, str(operation.language))
	for name in names:
		if not name.is_valid_identifier():
			continue
		var pattern := RegEx.new()
		pattern.compile("(?m)^[ \t]*(?:(?:@onready|private|public|readonly)[ \t]+)*(?:var|[A-Za-z_][\\w.<>]*)[ \t]+" + name + "\\b[^\n]*")
		for found in pattern.search_all(source):
			var outside_scope := false
			for method in methods:
				if found.get_start() >= method.start and found.get_start() < method.end and method.id != operation.method.id:
					outside_scope = true
			if not outside_scope:
				var line := SYNTAX.line_at(source, found.get_start()) - 1
				if not line in lines:
					lines.append(line)
	return lines


static func ensure_ready_method(source: String, language: String) -> Dictionary:
	if language != "gd":
		return {"ok": false, "error": "No editable instance method found. Add a method in Godot .NET and rescan."}
	for method in SYNTAX.methods(source, language):
		if not method.static:
			return {"ok": true, "existing": true, "source": source}
	# Also guard declarations the source index cannot fully parse yet.
	var declaration := RegEx.new()
	declaration.compile("(?m)^[ \t]*(?:static[ \t]+)?func[ \t]+_ready[ \t]*\\(")
	if declaration.search(SYNTAX.mask(source)):
		return {"ok": false, "error": "_ready() already exists but could not be indexed. Check its syntax in Godot; no duplicate was added."}
	return {"ok": true, "source": source + "\n\nfunc _ready() -> void:\n\tpass\n"}


static func validate(source: String, language: String) -> Dictionary:
	if language == "cs":
		# Do not pretend the standard Godot build can compile C#.
		return {"ok": true, "note": "C# syntax is preserved by argument/statement edits; compile with Godot .NET to validate project types."}
	var script := GDScript.new()
	var class_name_line := RegEx.new()
	class_name_line.compile("(?m)^class_name[^\\n]*")
	script.source_code = class_name_line.sub(source, "", true)
	if script.reload() != OK:
		return {"ok": false, "error": "Godot rejected the generated GDScript. The original file was not changed; see Output for the parser error."}
	return {"ok": true}


static func write(path: String, expected_hash: String, source: String) -> Dictionary:
	if not path.begins_with("res://") or "::" in path or path.get_extension() not in ["gd", "cs"]:
		return {"ok": false, "error": "Only external project .gd/.cs source files can be edited here."}
	var original := FileAccess.get_file_as_string(path)
	if original.sha256_text() != expected_hash:
		return {"ok": false, "error": "Source conflict: the file changed. Rescan before applying or undoing."}
	var checked := validate(source, MODEL.language(path))
	if not checked.ok:
		return checked
	var temporary := path + ".tweenimation.tmp"
	var backup := path + ".tweenimation.backup"
	if FileAccess.file_exists(temporary) or FileAccess.file_exists(backup):
		return {"ok": false, "error": "A prior source edit has pending temporary files. Resolve those before another write."}
	var file := FileAccess.open(temporary, FileAccess.WRITE)
	if file == null:
		return {"ok": false, "error": "Could not create the source-edit temporary file."}
	file.store_string(source)
	file.flush()
	file.close()
	# FileAccess accepts res:// paths, while DirAccess.rename_absolute requires
	# absolute filesystem paths. Convert all three before the atomic replacement.
	var absolute_path := ProjectSettings.globalize_path(path)
	var absolute_temporary := ProjectSettings.globalize_path(temporary)
	var absolute_backup := ProjectSettings.globalize_path(backup)
	var moved := DirAccess.rename_absolute(absolute_path, absolute_backup)
	if moved != OK:
		DirAccess.remove_absolute(absolute_temporary)
		return {"ok": false, "error": "Could not preserve the original source file."}
	var replaced := DirAccess.rename_absolute(absolute_temporary, absolute_path)
	if replaced != OK:
		DirAccess.rename_absolute(absolute_backup, absolute_path)
		DirAccess.remove_absolute(absolute_temporary)
		return {"ok": false, "error": "Write failed; the original source was restored."}
	DirAccess.remove_absolute(absolute_backup)
	return {"ok": true, "note": checked.get("note", "")}
