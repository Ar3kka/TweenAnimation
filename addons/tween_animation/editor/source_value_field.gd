@tool
extends VBoxContainer
## Data-only parameter/binding editor. Visual mode never needs an expression textbox.

signal changed

const MODEL = preload("res://addons/tween_animation/editor/tween_source.gd")
const WRITER = preload("res://addons/tween_animation/editor/tween_source_writer.gd")
var _parameter_icon: TextureRect
var _parameter_label: Label
var picker: OptionButton
var fields: GridContainer
var runtime_label: Label
var parameter_picker: OptionButton
var property_picker: OptionButton
var type_picker: OptionButton
var dirty := false
var _expression := ""
var _preserve_expression := false
var _parameter := ""
var _property := ""
var _components := PackedFloat64Array()
var _value: Variant
var _modes: Array[String] = []
var _types := [TYPE_FLOAT, TYPE_VECTOR2, TYPE_VECTOR3, TYPE_COLOR, TYPE_BOOL, TYPE_STRING, TYPE_INT]


func build(title: String, expression: String, sample: Variant, parameters: Array, properties: PackedStringArray, allow_relative: bool = false, compact: bool = false) -> void:
	_expression = expression
	_value = sample if sample != null else 0.0
	var parsed := MODEL.literal(expression, sample)
	if parsed.ok:
		_value = parsed.value
	add_theme_constant_override("separation", 5)
	var heading := HBoxContainer.new()
	_parameter_icon = TextureRect.new()
	_parameter_icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_parameter_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_parameter_icon.custom_minimum_size = Vector2(16, 16)
	_parameter_icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	heading.add_child(_parameter_icon)
	var label := Label.new()
	_parameter_label = label
	label.text = title
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	heading.add_child(label)
	type_picker = OptionButton.new()
	for type in _types:
		type_picker.add_item(type_string(type))
	type_picker.select(maxi(_types.find(typeof(_value)), 0))
	type_picker.visible = sample == null and not parsed.ok
	type_picker.item_selected.connect(func(index: int):
		_value = {TYPE_FLOAT: 0.0, TYPE_INT: 0, TYPE_VECTOR2: Vector2.ZERO, TYPE_VECTOR3: Vector3.ZERO, TYPE_COLOR: Color.WHITE, TYPE_BOOL: false, TYPE_STRING: ""}[_types[index]]
		_rebuild_fields()
		_mark_dirty()
	)
	heading.add_child(type_picker)
	add_child(heading)
	picker = OptionButton.new()
	picker.fit_to_longest_item = false
	picker.custom_minimum_size.x = 140 if compact else 220
	_preserve_expression = not expression.is_empty() and not parsed.ok
	_add_mode("Value", "constant")
	if allow_relative and typeof(_value) in [TYPE_FLOAT, TYPE_INT, TYPE_VECTOR2, TYPE_VECTOR3, TYPE_COLOR]:
		_add_mode("Offset from current · evaluated when called", "relative")
	if not parameters.is_empty() and not compact:
		_add_mode("Method parameter", "parameter")
	if allow_relative and not properties.is_empty():
		_add_mode("Selected node property · evaluated when called", "property")
	picker.item_selected.connect(func(_index: int): _sync_mode(); _mark_dirty())
	picker.visible = _modes.size() > 1
	add_child(picker)
	runtime_label = Label.new()
	runtime_label.text = "Expression: " + expression + " (editing replaces it)"
	runtime_label.clip_text = true
	runtime_label.tooltip_text = "Original runtime expression: " + expression + "\nKept unchanged until you edit this parameter. The fields show a sample value, not its computed runtime result."
	runtime_label.custom_minimum_size.x = 140 if compact else 220
	runtime_label.add_theme_font_override("font", EditorInterface.get_base_control().get_theme_font("source", "EditorFonts"))
	add_child(runtime_label)
	parameter_picker = OptionButton.new()
	for parameter in parameters:
		parameter_picker.add_item(str(parameter.name) + " : " + str(parameter.type))
		parameter_picker.set_item_metadata(parameter_picker.item_count - 1, parameter.name)
	parameter_picker.item_selected.connect(func(_index: int): _mark_dirty())
	add_child(parameter_picker)
	property_picker = OptionButton.new()
	property_picker.fit_to_longest_item = false
	for property in properties:
		property_picker.add_item(property)
	property_picker.item_selected.connect(func(_index: int): _mark_dirty())
	add_child(property_picker)
	fields = GridContainer.new()
	fields.columns = 3
	fields.add_theme_constant_override("h_separation", 4)
	fields.add_theme_constant_override("v_separation", 4)
	add_child(fields)
	if compact:
		label.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
		fields.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		fields.custom_minimum_size.x = 80
		fields.reparent(heading)
	_rebuild_fields()
	_sync_mode()
	set_parameter_context(title.get_slice(" ·", 0).to_lower(), "", "")


func set_parameter_context(parameter: String, property: String, api: String) -> void:
	_parameter = parameter
	_property = property
	_update_numeric_steps()
	var spec := parameter_visual(parameter, property, api)
	var editor := EditorInterface.get_base_control()
	_parameter_icon.texture = editor.get_theme_icon(spec.icon if editor.has_theme_icon(spec.icon, "EditorIcons") else "Edit", "EditorIcons")
	_parameter_icon.modulate = spec.color
	_parameter_icon.tooltip_text = spec.help
	_parameter_label.text = spec.title
	_parameter_label.tooltip_text = spec.help
	tooltip_text = spec.help
	if parameter in ["radians", "degrees", "alpha", "decibels", "distance", "duration", "interval"]:
		for input in fields.get_children():
			if input is SpinBox:
				input.suffix = "s" if parameter in ["duration", "interval"] else ("°" if parameter == "degrees" else ("rad" if parameter == "radians" else ("dB" if parameter == "decibels" else "")))


## Arrow steps follow the value's meaning and magnitude; typed precision is separate.
static func arrow_increment(parameter: String, property: String, value: float, integer: bool = false) -> float:
	if integer or parameter in ["loops", "transition"]:
		return 1.0
	var magnitude := absf(value)
	if "duration" in parameter or "interval" in parameter or "wait" in parameter:
		return 1.0 if magnitude >= 10.0 else (0.01 if magnitude > 0.0 and magnitude < 0.1 else 0.1)
	if parameter == "alpha" or property.ends_with(":a") or "opacity" in parameter:
		return 0.05
	if parameter in ["amount", "strength", "radians"] or "scale" in property or ("rotation" in property and not "degrees" in property):
		return 0.05 if magnitude < 1.0 else 0.1
	if parameter == "degrees" or "degrees" in property or parameter == "decibels":
		return 1.0
	return 1.0 if magnitude >= 10.0 or is_zero_approx(magnitude) else (0.01 if magnitude < 0.1 else 0.1)


func _update_numeric_steps() -> void:
	if not is_instance_valid(fields):
		return
	var integer := typeof(_value) in [TYPE_INT, TYPE_VECTOR2I, TYPE_VECTOR3I, TYPE_VECTOR4I, TYPE_RECT2I]
	for input in fields.get_children():
		if input is SpinBox:
			input.custom_arrow_step = arrow_increment(_parameter, _property, input.value, integer)


static func parameter_visual(parameter: String, property: String, api: String) -> Dictionary:
	var title := parameter.capitalize()
	var icon := "Edit"
	var color := Color("92ccef")
	var help := "Argument " + parameter + (" of " + api + "()" if not api.is_empty() else "")
	if "duration" in parameter:
		icon = "Timer"
		color = Color("91c7ed")
		title = "Duration"
		help = "Animation duration in seconds. Controls how long this effect takes."
	elif parameter == "interval":
		icon = "Pause"
		color = Color("e4bf79")
		title = "Wait after"
		help = "Seconds to hold after the effect before the next sequential step. Zero means no wait."
	elif parameter in ["offset", "distance"] or property.begins_with("position"):
		icon = "MoveRight" if parameter == "offset" else "ToolMove"
		color = Color("87c9ef")
		title = "Move offset" if parameter == "offset" else ("Distance" if parameter == "distance" else "Position")
		help = "Relative movement added to the current position; X/Y for 2D and UI, X/Y/Z for 3D." if parameter == "offset" else "Movement in parent coordinates: pixels for 2D/UI, scene units for 3D."
	elif parameter in ["radians", "degrees"] or "rotation" in property:
		icon = "ToolRotate"
		color = Color("c3a4e8")
		title = "Rotation"
		help = "Destination angle in degrees." if parameter == "degrees" or "degrees" in property else "Destination angle in radians; PI is half a turn."
	elif "scale" in property:
		icon = "ToolScale"
		color = Color("9ed6ac")
		title = "Scale"
		help = "Scale multiplier: 1 is the original size, 2 is twice as large."
	elif parameter == "alpha" or property.ends_with(":a"):
		icon = "GuiVisibilityVisible"
		color = Color("9ed6ac")
		title = "Opacity"
		help = "Opacity from 0 (transparent) to 1 (opaque)."
	elif parameter == "decibels":
		icon = "AudioStreamPlayer"
		color = Color("e4bf79")
		title = "Volume"
		help = "Volume in decibels; 0 dB is normal level, negative values are quieter."
	elif parameter == "loops":
		icon = "Loop"
		color = Color("c3a4e8")
		title = "Repeats"
		help = "Number of repetitions; refer to this method's documentation for zero semantics."
	return {"title": title, "icon": icon, "color": color, "help": help}


func _add_mode(label: String, mode: String) -> void:
	picker.add_item(label)
	_modes.append(mode)


func _sync_mode() -> void:
	var mode := _modes[picker.selected]
	runtime_label.visible = _preserve_expression and not dirty
	fields.visible = mode in ["constant", "relative"]
	parameter_picker.visible = mode == "parameter"
	property_picker.visible = mode == "property"
	type_picker.disabled = mode == "keep"


func _mark_dirty() -> void:
	dirty = true
	if is_instance_valid(runtime_label):
		runtime_label.hide()
	changed.emit()


func _rebuild_fields() -> void:
	for child in fields.get_children():
		fields.remove_child(child)
		child.queue_free()
	var constructors: Dictionary = preload("res://addons/tween_animation/editor/key_values.gd").CONSTRUCTORS
	if _value is float or _value is int or constructors.has(typeof(_value)):
		var count: int = constructors[typeof(_value)][1] if constructors.has(typeof(_value)) else 1
		fields.columns = mini(4, count)
		_components.clear()
		if count > 1:
			var serialized := var_to_str(_value)
			for number in serialized.substr(serialized.find("(") + 1).trim_suffix(")").split(","):
				_components.append(float(number))
		else:
			_components.append(float(_value))
		for index in count:
			var input := SpinBox.new()
			input.step = 1.0 if typeof(_value) in [TYPE_INT, TYPE_VECTOR2I, TYPE_VECTOR3I, TYPE_VECTOR4I, TYPE_RECT2I] else 0.001
			input.custom_arrow_step = 1.0
			input.custom_arrow_round = false
			input.allow_greater = true
			input.allow_lesser = true
			input.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			input.custom_minimum_size.x = 55
			input.prefix = ("RGBA"[index] if _value is Color else "XYZW"[index]) if count in [2, 3, 4] else ""
			input.set_value_no_signal(_components[index])
			input.value_changed.connect(func(value: float):
				_components[index] = value
				if count > 1:
					var parts := PackedStringArray()
					for component in _components:
						parts.append(str(component))
					var parsed := MODEL.literal(str(constructors[typeof(_value)][0]) + "(" + ", ".join(parts) + ")", _value)
					if parsed.ok:
						_value = parsed.value
				else:
					_value = int(value) if _value is int else value
				_update_numeric_steps()
				_mark_dirty()
			)
			fields.add_child(input)
	elif _value is bool:
		var input := CheckButton.new()
		input.text = "Enabled"
		input.set_pressed_no_signal(_value)
		input.toggled.connect(func(value: bool): _value = value; _mark_dirty())
		fields.add_child(input)
	elif _value is String or _value is StringName:
		var input := LineEdit.new()
		input.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		input.text = str(_value)
		input.text_changed.connect(func(value: String): _value = value; _mark_dirty())
		fields.add_child(input)
	else:
		var note := Label.new()
		note.text = "Complex value preserved. Use a matching method parameter or node property."
		note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		fields.add_child(note)

	_update_numeric_steps()


func data() -> Dictionary:
	var mode := "keep" if _preserve_expression and not dirty else _modes[picker.selected]
	return {"mode": mode, "text": _expression, "value": _value, "name": parameter_picker.get_item_metadata(parameter_picker.selected) if parameter_picker.selected >= 0 else "", "property": property_picker.get_item_text(property_picker.selected) if property_picker.selected >= 0 else ""}


func choose(mode: String) -> void:
	var index := _modes.find(mode)
	if index >= 0:
		picker.select(index)
		_sync_mode()
		_mark_dirty()
