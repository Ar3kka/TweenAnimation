@tool
extends VBoxContainer
## Source-backed Tween workspace. The Visual view exposes data and placement only.

signal tutorial_saved
var _tutorial_host: VBoxContainer
var _tutorial_location: Control
var _tutorial_configuration: Control

const MODEL = preload("res://addons/tween_animation/editor/tween_source.gd")
const SYNTAX = preload("res://addons/tween_animation/editor/source_syntax.gd")
const WRITER = preload("res://addons/tween_animation/editor/tween_source_writer.gd")
const FIELD = preload("res://addons/tween_animation/editor/source_value_field.gd")
const OPTIONS = preload("res://addons/tween_animation/editor/timeline_options.gd")
var plugin: EditorPlugin
var selected_node: Node
var mode := 2
var documents: Array[Dictionary] = []
var operations: Array[Dictionary] = []
var visible_operations: Array[Dictionary] = []
var method_picker: OptionButton
var status: Label
var description: Label
var _node_icon: TextureRect
var _node_type: Label
var _node_hint: Label
var _tween_count: Label
var _node_summary: PanelContainer
var graph: Control
var inspector: HBoxContainer
var source_editor: CodeEdit
var source_panel: VBoxContainer
var _source_frame: PanelContainer
var inspector_scroll: ScrollContainer
var add_button: Button
var jump_button: Button
var _fields: Dictionary = {}
var _operation: Dictionary = {}
var _source_path := ""
var _source_dirty := false
var _source_snapshot := ""
var _source_save: Button
var _source_context: Button
var _source_origin: Button
var _source_discard: Button
var _busy := false
var _scan_pending := true
var _last_write_ok := false
var _span := 1.0
var _new_placement
var _new_dialog: ConfirmationDialog
var _new_feedback: Label
var _new_backend: TabBar
var _new_manager_row: HBoxContainer
var _new_manager: OptionButton
var _new_name: LineEdit
var _new_store: CheckBox
var _manager_explicit := false
var _new_fields: Dictionary = {}
var _new_method_picker: OptionButton
var _new_place_picker: OptionButton
var _new_property_picker: OptionButton
var _new_sequence_picker: OptionButton
var _new_method: Dictionary = {}
var _new_anchors: Array[Dictionary] = []


func build(editor_plugin: EditorPlugin) -> void:
	plugin = editor_plugin
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	add_theme_constant_override("separation", 8)
	var toolbar := HBoxContainer.new()
	toolbar.add_theme_constant_override("separation", 8)
	add_child(toolbar)
	method_picker = OptionButton.new()
	method_picker.fit_to_longest_item = false
	method_picker.custom_minimum_size.x = 220
	method_picker.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	method_picker.item_selected.connect(func(_index: int): _filter())
	toolbar.add_child(method_picker)
	var rescan_button := _button(toolbar, "", "Reload", rescan)
	rescan_button.custom_minimum_size.x = 36
	rescan_button.tooltip_text = "Rescan Tween calls in the open scene"
	add_button = _button(toolbar, "Add Tween", "Add", _open_new_key)
	add_button.custom_minimum_size.x = 112
	add_button.tooltip_text = "Insert a Tween call at a chosen method and line."
	jump_button = _button(toolbar, "Source line", "Script", _jump_source)
	jump_button.custom_minimum_size.x = 102
	jump_button.disabled = true
	_build_node_summary()
	status = _label("", 13)
	status.modulate.a = 0.8
	status.hide()
	add_child(status)
	var split := VBoxContainer.new()
	split.size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_child(split)
	var timeline_body := VBoxContainer.new()
	timeline_body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	split.add_child(timeline_body)
	var lane_header := HBoxContainer.new()
	lane_header.add_theme_constant_override("separation", 14)
	timeline_body.add_child(lane_header)
	var lane_title := _label("METHOD LANES", 12)
	lane_title.custom_minimum_size.x = 120
	lane_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lane_title.modulate.a = 0.72
	lane_header.add_child(lane_title)
	_add_legend(lane_header, "Tween", EditorInterface.get_base_control().get_theme_color("accent_color", "Editor"))
	_add_legend(lane_header, "Wait", Color("d9a84e"))
	_add_legend(lane_header, "Runtime", Color("9b8abd"))
	lane_header.tooltip_text = "◆ Created here · ○ External origin · arrows connect sequential steps; Parallel branches share a group. Hover a lane for details."
	graph = Control.new()
	graph.custom_minimum_size.y = 250
	graph.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	graph.size_flags_vertical = Control.SIZE_EXPAND_FILL
	graph.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	graph.tooltip_text = "Click a Tween bar to inspect its parameters and source line."
	graph.clip_contents = true
	graph.resized.connect(graph.queue_redraw)
	graph.draw.connect(_draw_graph)
	graph.gui_input.connect(_graph_input)
	timeline_body.add_child(graph)
	inspector_scroll = ScrollContainer.new()
	inspector_scroll.custom_minimum_size.y = 100
	inspector_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	inspector_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	split.add_child(inspector_scroll)
	inspector = HBoxContainer.new()
	inspector.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	inspector.add_theme_constant_override("separation", 10)
	inspector_scroll.add_child(inspector)
	inspector.resized.connect(_fit_inspector_height)
	source_panel = VBoxContainer.new()
	source_panel.add_theme_constant_override("separation", 8)
	_source_frame = PanelContainer.new()
	var source_style := StyleBoxFlat.new()
	source_style.bg_color = EditorInterface.get_base_control().get_theme_color("dark_color_1", "Editor")
	source_style.set_corner_radius_all(7)
	source_style.set_content_margin_all(10)
	_source_frame.add_theme_stylebox_override("panel", source_style)
	_source_frame.add_child(source_panel)
	add_child(_source_frame)
	var source_tools := HBoxContainer.new()
	source_panel.add_child(source_tools)
	_source_save = _button(source_tools, "Save draft", "Save", _save_source_draft)
	_source_discard = _button(source_tools, "Discard draft", "Reload", _discard_source_draft)
	_source_origin = _button(source_tools, "Source origin", "Script", _open_in_editor)
	_source_context = _button(source_tools, "Return to context", "Reload", _return_source_context)
	source_editor = CodeEdit.new()
	source_editor.custom_minimum_size.y = 110
	source_editor.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	source_editor.gutters_draw_line_numbers = true
	source_editor.text_changed.connect(_source_text_changed)
	source_editor.resized.connect(_sync_source_scroll_routing)
	source_editor.get_v_scroll_bar().changed.connect(_sync_source_scroll_routing)
	source_panel.add_child(source_editor)
	_style_source()
	_update_source_actions()
	set_content_mode(mode)


func _build_node_summary() -> void:
	var editor := EditorInterface.get_base_control()
	_node_summary = PanelContainer.new()
	var style := StyleBoxFlat.new()
	style.bg_color = editor.get_theme_color("dark_color_1", "Editor")
	style.border_color = editor.get_theme_color("font_color", "Label") * Color(1, 1, 1, 0.15)
	style.set_border_width_all(1)
	style.set_corner_radius_all(6)
	style.set_content_margin_all(10)
	_node_summary.add_theme_stylebox_override("panel", style)
	_node_summary.tooltip_text = "Recognized Tween calls in scripts on the open scene. Possible target matches are included. Conditional, repeated and computed timing depends on runtime."
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	_node_summary.add_child(row)
	_node_icon = TextureRect.new()
	_node_icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_node_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_node_icon.custom_minimum_size = Vector2(24, 24)
	_node_icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(_node_icon)
	description = _label("Select a node", 16)
	description.autowrap_mode = TextServer.AUTOWRAP_OFF
	description.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	description.custom_minimum_size.x = 90
	description.size_flags_horizontal = Control.SIZE_FILL
	row.add_child(description)
	_node_hint = _label("", 13)
	_node_hint.autowrap_mode = TextServer.AUTOWRAP_OFF
	_node_hint.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_node_hint.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_node_hint.modulate.a = 0.7
	row.add_child(_node_hint)
	_node_type = _label("", 13)
	_node_type.autowrap_mode = TextServer.AUTOWRAP_OFF
	_node_type.modulate.a = 0.7
	row.add_child(_node_type)
	row.add_child(VSeparator.new())
	_tween_count = _label("0 Tween calls", 14)
	_tween_count.autowrap_mode = TextServer.AUTOWRAP_OFF
	row.add_child(_tween_count)
	row.resized.connect(_fit_node_name)
	add_child(_node_summary)
	_update_node_summary()


func _update_node_summary() -> void:
	var has_node := is_instance_valid(selected_node)
	_node_icon.texture = _icon(selected_node.get_class() if has_node else "Node")
	description.text = str(selected_node.name) if has_node else "Select a scene node"
	description.tooltip_text = preload("res://addons/tween_animation/editor/scene_node_info.gd").path_in_scene(selected_node, EditorInterface.get_edited_scene_root()) if has_node else "Select a node in the Scene tree to view its Tween calls."
	_node_type.visible = has_node
	if has_node:
		var kind := "UI" if selected_node is Control else ("3D" if selected_node is Node3D else ("2D" if selected_node is Node2D else "Node"))
		_node_type.text = selected_node.get_class() + " · " + kind
	_tween_count.text = "%d Tween call%s" % [operations.size(), "" if operations.size() == 1 else "s"]
	_node_hint.text = "Add Tween to choose a method and edit its animation." if has_node and operations.is_empty() else ("" if has_node else "Select a node in the Scene tree to map its Tween calls.")
	_node_hint.tooltip_text = _node_hint.text
	_node_hint.visible = not _node_hint.text.is_empty()
	_fit_node_name.call_deferred()



func _fit_node_name() -> void:
	if not is_instance_valid(description):
		return
	var row := description.get_parent() as HBoxContainer
	var available := row.size.x
	var visible_count := 0
	for child in row.get_children():
		if not child.visible:
			continue
		visible_count += 1
		if child != description and child != _node_hint:
			available -= child.get_combined_minimum_size().x
	available -= row.get_theme_constant("separation") * maxi(0, visible_count - 1)
	var font := description.get_theme_font("font")
	var text_width := ceilf(font.get_string_size(description.text, HORIZONTAL_ALIGNMENT_LEFT, -1, description.get_theme_font_size("font_size")).x) + 2
	# The node name gets its natural width first; optional hints use the remainder.
	description.custom_minimum_size.x = clampf(text_width, 90, maxf(90, available))


func set_content_mode(value: int) -> void:
	mode = clampi(value, 0, 2)
	if is_instance_valid(source_panel):
		_source_frame.visible = mode != 2 and not _operation.is_empty()
		inspector_scroll.visible = true


func set_node(node: Node, scan: bool = true) -> void:
	if node == selected_node and is_instance_valid(node):
		return
	selected_node = node
	_scan_pending = true
	if scan:
		rescan()


func refresh_if_needed() -> void:
	if _scan_pending and is_visible_in_tree():
		rescan()


func request_refresh() -> void:
	_scan_pending = true
	refresh_if_needed.call_deferred()


func rescan() -> void:
	if _busy:
		return
	_scan_pending = false
	documents.clear()
	operations.clear()
	_operation = {}
	_fields.clear()
	_clear(inspector)
	method_picker.clear()
	method_picker.add_item("All methods · separate invocations")
	jump_button.disabled = true
	add_button.disabled = not is_instance_valid(selected_node)
	status.hide()
	_update_node_summary()
	if not is_instance_valid(selected_node):
		_filter()
		return
	var root := plugin.get_editor_interface().get_edited_scene_root()
	if root == null:
		return
	var owners: Array[Node] = [root]
	for child in root.find_children("*", "Node", true, false):
		owners.append(child)
	var seen := {}
	var sources := {}
	for owner in owners:
		var script: Script = owner.get_script()
		while script != null:
			var path := script.resource_path
			var identity := path + "@" + str(owner.get_instance_id())
			if seen.has(identity):
				break
			seen[identity] = true
			var source_key := path if not path.is_empty() else str(script.get_instance_id())
			if not sources.has(source_key):
				sources[source_key] = FileAccess.get_file_as_string(path) if "::" not in path and FileAccess.file_exists(path) else script.get_source_code()
			var source: String = sources[source_key]
			if not source.is_empty():
				var document := MODEL.analyze(source, path, owner, selected_node)
				document.script = script
				documents.append(document)
				for operation in document.operations:
					if operation.relevant or operation.potential:
						operations.append(operation)
				for method in document.methods:
					if owner == selected_node or document.operations.any(func(op): return op.relevant or op.potential):
						method_picker.add_item(path.get_file() + " · " + str(method.name) + "() · L" + str(method.line))
						method_picker.set_item_metadata(method_picker.item_count - 1, method)
			script = script.get_base_script()
	_update_node_summary()
	_filter()


func _filter() -> void:
	visible_operations.clear()
	var filter: Variant = method_picker.get_item_metadata(method_picker.selected) if method_picker.selected >= 0 else null
	_span = 1.0
	for operation in operations:
		if filter is Dictionary and (operation.path != filter.path or operation.method.id != filter.id or operation.method.owner != filter.owner):
			continue
		visible_operations.append(operation)
		if operation.end != null:
			_span = maxf(_span, float(operation.end))
	graph.custom_minimum_size.y = maxf(250, mini(16, visible_operations.size()) * 70 + 68)
	graph.queue_redraw()
	if visible_operations.is_empty():
		add_button.show()
		_operation = {}
		jump_button.disabled = true
		_clear(inspector)
		inspector_scroll.hide()
		_source_frame.hide()
	else:
		add_button.show()
		inspector_scroll.show()
		_select_operation(0)


static func effect_rect(row_y: float, x: float, width: float) -> Rect2:
	# Lanes run from row_y - 4 to row_y + 58: seven pixels on either side.
	return Rect2(x, row_y + 3, width, 48)


func _draw_graph() -> void:
	var foreground := get_theme_color("font_color", "Label")
	var accent := EditorInterface.get_base_control().get_theme_color("accent_color", "Editor")
	var editor := EditorInterface.get_base_control()
	var background := editor.get_theme_color("dark_color_2", "Editor")
	var frame_style := StyleBoxFlat.new()
	frame_style.bg_color = background
	frame_style.border_color = Color(foreground, 0.14)
	frame_style.set_border_width_all(1)
	frame_style.set_corner_radius_all(10)
	graph.draw_style_box(frame_style, Rect2(Vector2.ONE, graph.size - Vector2(2, 2)))
	var axis_start := 210.0 if not visible_operations.is_empty() else 32.0
	var width := maxf(graph.size.x - axis_start - 36.0, 1.0)
	var font := get_theme_font("font", "Label")
	graph.draw_line(Vector2(axis_start, 34), Vector2(axis_start + width, 34), Color(foreground, 0.14))
	for minor in range(1, 25):
		if minor % 5 == 0:
			continue
		var minor_x := axis_start + width * minor / 25.0
		graph.draw_line(Vector2(minor_x, 30), Vector2(minor_x, 34), Color(foreground, 0.16))
	for tick in range(6):
		var x := axis_start + width * tick / 5.0
		graph.draw_line(Vector2(x, 34), Vector2(x, graph.size.y - 16), Color(foreground, 0.08))
		graph.draw_string(font, Vector2(x - 22, 23), "%.2f" % (_span * tick / 5.0), HORIZONTAL_ALIGNMENT_CENTER, 44, 12, Color(foreground, 0.78))
	if visible_operations.is_empty():
		return
	var positions := {}
	for index in mini(visible_operations.size(), 16):
		var operation := visible_operations[index]
		var y := 51.0 + index * 70
		var selected: bool = not _operation.is_empty() and _operation.id == operation.id
		var lane := Rect2(8, y - 4, graph.size.x - 16, 62)
		var lane_style := StyleBoxFlat.new()
		lane_style.bg_color = Color(foreground, 0.07 if selected else 0.025)
		lane_style.set_corner_radius_all(5)
		if selected:
			lane_style.border_color = Color(foreground, 0.22)
			lane_style.set_border_width_all(1)
		graph.draw_style_box(lane_style, lane)
		var display_name := str(operation.get("registry_name", operation.get("handle_name", operation.api)))
		graph.draw_string(font, Vector2(20, y + 12), display_name.left(24), HORIZONTAL_ALIGNMENT_LEFT, 178, 14, foreground)
		graph.draw_string(font, Vector2(20, y + 29), str(operation.method.name) + "() · L" + str(operation.line), HORIZONTAL_ALIGNMENT_LEFT, 178, 11, Color(foreground, 0.65))
		var creation: Dictionary = operation.get("creation", {})
		var origin := ("Created · " + str(creation.get("kind", "Tween")) + " L" + str(creation.get("line", 0))) if str(operation.get("predecessor_id", "")).is_empty() else str(operation.get("relationship", "Then")) + " · same sequence"
		if creation.get("kind", "External") == "External" and str(operation.get("predecessor_id", "")).is_empty():
			origin = "External · origin unknown"
		graph.draw_string(font, Vector2(20, y + 46), origin, HORIZONTAL_ALIGNMENT_LEFT, 178, 10, Color(foreground, 0.55))
		var start_x := axis_start if operation.start == null else axis_start + width * float(operation.start) / _span
		var end_x := start_x if operation.end == null else axis_start + width * float(operation.end) / _span
		positions[operation.id] = {"x": start_x, "end": end_x, "y": y + 27}
		if str(operation.get("predecessor_id", "")).is_empty():
			var center := Vector2(start_x - 8, y + 27)
			if creation.get("kind", "External") == "External":
				graph.draw_circle(center, 4, Color(foreground,0.6), false, 1.0)
			else:
				graph.draw_colored_polygon(PackedVector2Array([center + Vector2(0,-5),center + Vector2(5,0),center + Vector2(0,5),center + Vector2(-5,0)]), Color(foreground,0.6))
		if operation.start == null or operation.duration == null:
			var unknown := effect_rect(y, axis_start, width)
			var runtime_color := Color("9b8abd")
			graph.draw_rect(unknown, Color(runtime_color, 0.18))
			graph.draw_rect(unknown, Color(runtime_color, 0.7), false, 1.0)
			graph.draw_string(font, Vector2(axis_start + 12, y + 32), operation.api + "  ·  runtime timing", HORIZONTAL_ALIGNMENT_LEFT, width - 22, 13, foreground)
		else:
			var x := axis_start + width * float(operation.start) / _span
			var extent := maxf(12, width * float(operation.duration) / _span)
			var effect_color := Color("d9a84e") if operation.api == "tween_interval" else accent
			var effect := effect_rect(y, x, extent)
			graph.draw_rect(effect, Color(effect_color, 0.9 if selected else 0.62))
			graph.draw_circle(Vector2(x, y + 27), 4.5, effect_color.lightened(0.16))
			graph.draw_circle(Vector2(x + extent, y + 27), 4.5, effect_color.lightened(0.16))
			if operation.interval != null and float(operation.interval) > 0:
				var pause := effect_rect(y, x + extent, width * float(operation.interval) / _span)
				graph.draw_rect(pause, Color("d9a84e", 0.35))
				graph.draw_line(pause.position, pause.position + Vector2(pause.size.x, 0), Color("d9a84e", 0.8), 1.0)
			var label_color := Color.BLACK if effect_color.get_luminance() > 0.55 else Color.WHITE
			graph.draw_string(font, Vector2(x + 9, y + 32), operation.api, HORIZONTAL_ALIGNMENT_LEFT, maxf(extent - 18, 34), 12, label_color)

	for operation in visible_operations.slice(0, mini(16, visible_operations.size())):
		var previous := str(operation.get("predecessor_id", ""))
		if not positions.has(previous) or not positions.has(operation.id):
			continue
		var parent: Dictionary = positions[previous]
		var child: Dictionary = positions[operation.id]
		var parallel: bool = operation.get("relationship", "") == "Parallel"
		var start := Vector2(parent.x if parallel else parent.end, parent.y + 24)
		var finish := Vector2(child.x, child.y - 24)
		var middle_y := (start.y + finish.y) / 2.0
		var color := Color(foreground, 0.95)
		if operation.get("connected", false):
			color = Color("c9b8ff") if foreground.get_luminance() > 0.5 else Color("684394")
		var path := PackedVector2Array([start,Vector2(start.x,middle_y),Vector2(finish.x,middle_y),finish])
		# A contrasting under-stroke keeps connections legible over grids and bars.
		graph.draw_polyline(path, background, 6.0, true)
		graph.draw_polyline(path, color, 3.0, true)
		graph.draw_circle(start, 3.5, color)
		graph.draw_colored_polygon(PackedVector2Array([finish+Vector2(-8,-10),finish+Vector2(8,-10),finish+Vector2(0,2)]),background)
		graph.draw_colored_polygon(PackedVector2Array([finish+Vector2(-6,-8),finish+Vector2(6,-8),finish]),color)


func _graph_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion:
		var row := int(floor((event.position.y - 47) / 70))
		if row >= 0 and row < mini(16, visible_operations.size()):
			var op: Dictionary = visible_operations[row]
			graph.tooltip_text = str(op.api) + "() · " + str(op.get("relationship", "Independent")) + "\nCreation: " + str(op.get("creation", {})) + "\nConnected through: " + str(op.get("connection_reference", ""))
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		var index := int(floor((event.position.y - 47) / 70))
		if index >= 0 and index < mini(16, visible_operations.size()):
			_select_operation(index)


func _select_operation(index: int) -> void:
	if index < 0 or index >= visible_operations.size():
		return
	_operation = visible_operations[index]
	_fields.clear()
	_clear(inspector)
	jump_button.disabled = false
	var header := VBoxContainer.new()
	header.custom_minimum_size.x = 210
	header.add_theme_constant_override("separation", 4)
	var managed: bool = _operation.helper
	var receiver_name := str(_operation.receiver).get_slice(".", 0)
	var receiver_binding := str(_operation.bindings.get(receiver_name, ""))
	for binding in _operation.bindings:
		if ("Tweenimator" in str(_operation.bindings[binding]) or "tweenimator.gd" in str(_operation.bindings[binding])) and receiver_binding.begins_with(str(binding) + "."):
			managed = true
	var identity := HBoxContainer.new()
	identity.add_theme_constant_override("separation", 6)
	var tween_name := WRITER.tween_display_name(_document_source(_operation.path), _operation)
	var name_edit := LineEdit.new()
	name_edit.text = tween_name
	name_edit.editable = WRITER.identity_info(_document_source(_operation.path), _operation).kind != "anonymous"
	name_edit.custom_minimum_size.x = 105
	name_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_edit.tooltip_text = "Rename this Tween key or local variable in this script. Recognized references are updated together. Dynamic keys and references from other scripts cannot be inferred."
	identity.add_child(name_edit)
	var rename := Button.new()
	rename.icon = _icon("Edit")
	rename.tooltip_text = "Apply name and update references"
	rename.disabled = true
	rename.hide()
	identity.add_child(rename)
	name_edit.text_changed.connect(func(text: String):
		rename.disabled = text.strip_edges().is_empty() or text == tween_name or not _operation.verified
		rename.visible = text != tween_name
	)
	var rename_call := func():
		var original := _document_source(_operation.path)
		var result := WRITER.rename_identity(original, _operation, name_edit.text)
		_commit_result(_operation.path, original, result, "Rename Tween and references")
	rename.pressed.connect(rename_call)
	name_edit.text_submitted.connect(func(_text: String): rename_call.call())
	var property_label := _label(str(_operation.property) if not str(_operation.property).is_empty() else "Tween action", 17)
	property_label.name = "AnimatedProperty"
	property_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	property_label.text_overrun_behavior = TextServer.OVERRUN_NO_TRIMMING
	property_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	property_label.tooltip_text = "Animated property: " + str(_operation.property) + (" on " + str(_operation.target.name) if is_instance_valid(_operation.target) else " · runtime target")
	var method_link := LinkButton.new()
	method_link.text = str(_operation.api) + "()  ↗"
	method_link.name = "PropertyMethodLink"
	method_link.add_theme_font_size_override("font_size", 12)
	method_link.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	method_link.tooltip_text = "Open this function's documentation"
	method_link.add_theme_color_override("font_color", Color("92ccef"))
	method_link.add_theme_color_override("font_hover_color", Color("b8e3ff"))
	method_link.pressed.connect(func(): plugin.call("open_tween_documentation", str(_operation.api), bool(_operation.helper)))
	var metadata := HBoxContainer.new()
	metadata.add_theme_constant_override("separation", 8)
	property_label.custom_minimum_size.x = 90
	metadata.add_child(property_label)
	metadata.add_child(method_link)
	header.add_child(metadata)
	header.add_child(identity)
	method_link.tooltip_text += "\n" + _operation.path + " · " + str(_operation.method.name) + "() · L" + str(_operation.line)
	_inspector_card(header, false, managed)
	var notices := PackedStringArray()
	var explanations := PackedStringArray()
	if not _operation.relevant and not _operation.get("related_sequence", false):
		notices.append("Possible match")
		explanations.append("Possible target match: source analysis cannot prove the target binding.")
	if _operation.start == null:
		notices.append("Runtime")
		explanations.append("Runtime timing: computed values or control flow prevent an exact start time.")
	if not _operation.verified:
		notices.append("Read-only · unverified receiver")
		explanations.append("Read-only · unverified receiver: visual edits are disabled until the Tween/helper receiver can be verified.")
	var info := Button.new()
	info.name = "TweenInfo"
	info.icon = _icon("NodeInfo")
	info.flat = true
	info.focus_mode = Control.FOCUS_NONE
	info.mouse_default_cursor_shape = Control.CURSOR_HELP
	info.tooltip_text = "Open Tween details: origin, target, timing and status"
	info.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	var detail_operation := _operation.duplicate()
	info.pressed.connect(func(): _open_tween_details(detail_operation, managed, tween_name, notices, explanations))
	identity.add_child(info)
	var schema: Dictionary = MODEL.schemas().get(_operation.api, {})
	var defaults: Array = schema.get("default_args", [])
	var parameters := GridContainer.new()
	parameters.columns = 1
	parameters.custom_minimum_size.x = 300
	parameters.add_theme_constant_override("h_separation", 6)
	parameters.add_theme_constant_override("v_separation", 6)
	parameters.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	inspector.add_child(parameters)
	var actions := BoxContainer.new()
	actions.vertical = true
	var fit_parameters := func():
		var cell_width := 160.0
		for cell in parameters.get_children():
			cell_width = maxf(cell_width, cell.get_combined_minimum_size().x)
		var available := inspector_scroll.size.x - inspector.get_theme_constant("separation") * maxi(0, inspector.get_child_count() - 1)
		var identity_height := 0.0
		for sibling in inspector.get_children():
			if sibling != parameters and sibling != actions:
				available -= sibling.get_combined_minimum_size().x
				identity_height = maxf(identity_height, sibling.get_combined_minimum_size().y)
		var horizontal_width := 4.0 * maxi(0, actions.get_child_count() - 1)
		var vertical_width := 140.0
		var button_height := 0.0
		for button in actions.get_children():
			horizontal_width += button.get_combined_minimum_size().x
			vertical_width = maxf(vertical_width, button.get_combined_minimum_size().x)
			button_height = maxf(button_height, button.get_combined_minimum_size().y)
		var cell_height := 0.0
		for cell in parameters.get_children():
			cell_height = maxf(cell_height, cell.get_combined_minimum_size().y)
		actions.vertical = not prefer_horizontal_actions(available, cell_width, cell_height, parameters.get_child_count(), horizontal_width, vertical_width, button_height, actions.get_child_count(), identity_height)
		available -= vertical_width if actions.vertical else horizontal_width
		parameters.custom_minimum_size.x = cell_width
		var columns := clampi(int((available + 6.0) / (cell_width + 6.0)), 1, mini(4, maxi(1, parameters.get_child_count())))
		if parameters.columns != columns:
			parameters.columns = columns
		_fit_inspector_height.call_deferred()
	parameters.resized.connect(fit_parameters)
	var names: Array = _operation.names
	for argument_index in names.size():
		var name := str(names[argument_index])
		if name in ["target", "material", "property", "callback", "tween", "signal"]:
			continue
		var expression := str(_operation.args[argument_index].text) if argument_index < _operation.args.size() else ""
		var sample: Variant = null
		if name in ["value", "to", "from", "offset", "radians", "degrees"]:
			sample = _operation.sample
		elif name in ["duration", "interval", "amount", "strength", "distance", "duration_down", "duration_up", "alpha", "decibels"]:
			sample = 0.0
		elif name in ["loops", "transition"]:
			sample = 1
		if argument_index >= _operation.args.size():
			var default_index := argument_index - (names.size() - defaults.size())
			if default_index >= 0 and default_index < defaults.size():
				sample = defaults[default_index]
		var field = FIELD.new()
		field.build(name + (" · seconds" if "duration" in name or name == "interval" else ""), expression, sample, _operation.method.parameters, OPTIONS.properties(selected_node), false, true)
		field.set_parameter_context(name, str(_operation.property), str(_operation.api))
		field.custom_minimum_size.x = 0
		var value_panel := PanelContainer.new()
		var value_style := StyleBoxFlat.new()
		var editor := EditorInterface.get_base_control()
		value_style.bg_color = editor.get_theme_color("dark_color_1", "Editor")
		value_style.border_color = editor.get_theme_color("font_color", "Label") * Color(1, 1, 1, 0.15)
		value_style.set_border_width_all(1)
		value_style.set_corner_radius_all(6)
		value_style.content_margin_left = 8
		value_style.content_margin_right = 8
		value_style.content_margin_top = 6
		value_style.content_margin_bottom = 6
		value_panel.add_theme_stylebox_override("panel", value_style)
		value_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		field.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		field.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		value_panel.add_child(field)
		parameters.add_child(value_panel)
		_fields[argument_index] = field
	fit_parameters.call_deferred()
	actions.custom_minimum_size.x = 140
	actions.size_flags_vertical = Control.SIZE_EXPAND_FILL
	actions.add_theme_constant_override("separation", 4)
	inspector.add_child(actions)
	var apply := _button(actions, "Apply values", "Save", _apply_parameters)
	apply.disabled = true
	for field in _fields.values():
		field.changed.connect(func(): apply.disabled = not _operation.verified or "::" in _operation.path or not _fields.values().any(func(item): return item.dirty))
	var move_button := _button(actions, "Move call…", "MoveUp", _open_move)
	move_button.disabled = not _operation.verified or "::" in _operation.path
	for button in actions.get_children():
		button.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_fit_inspector_height.call_deferred()
	_show_source(_operation.path, _operation.line)
	graph.queue_redraw()


static func prefer_horizontal_actions(available: float, cell_width: float, cell_height: float, count: int, horizontal_width: float, vertical_width: float, button_height: float, button_count: int, identity_height: float) -> bool:
	if count == 0:
		return available >= horizontal_width
	if available - horizontal_width < cell_width:
		return false
	var horizontal_columns := maxi(1, mini(count, int((available - horizontal_width + 6.0) / (cell_width + 6.0))))
	var vertical_columns := maxi(1, mini(count, int((available - vertical_width + 6.0) / (cell_width + 6.0))))
	var horizontal_rows := ceili(float(count) / horizontal_columns)
	var vertical_rows := ceili(float(count) / vertical_columns)
	var horizontal_height := maxf(identity_height, maxf(button_height, horizontal_rows * (cell_height + 6.0) - 6.0))
	var vertical_height := maxf(identity_height, maxf(button_count * (button_height + 4.0) - 4.0, vertical_rows * (cell_height + 6.0) - 6.0))
	return horizontal_height <= vertical_height


func _open_tween_details(operation: Dictionary, managed: bool, tween_name: String, notices: PackedStringArray, explanations: PackedStringArray) -> void:
	var dialog := AcceptDialog.new()
	dialog.name = "TweenDetails"
	dialog.title = "Tween details"
	dialog.get_ok_button().text = "Close"
	dialog.exclusive = false
	add_child(dialog)
	dialog.confirmed.connect(dialog.queue_free)
	dialog.canceled.connect(dialog.queue_free)
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.custom_minimum_size = Vector2(500, 360)
	dialog.add_child(scroll)
	var body := VBoxContainer.new()
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 8)
	scroll.add_child(body)
	var identity := _details_section(body, "Tweenimator" if managed else "Godot Tween", managed)
	_details_row(identity, "NodeInfo", "Name", tween_name)
	_details_row(identity, "Edit", "Property", str(operation.property))
	var method := _button(identity, str(operation.api) + "()  -  Documentation", "Help", func(): plugin.call("open_tween_documentation", str(operation.api), bool(operation.helper)); dialog.queue_free())
	method.alignment = HORIZONTAL_ALIGNMENT_LEFT
	_details_row(identity, "NodeInfo", "Appearance", "Accented: Tweenimator helper or managed receiver." if managed else "Neutral: regular Godot Tween.")
	var origin := _details_section(body, "Source and target")
	_details_row(origin, "Script", "Source", str(operation.path) + ":" + str(operation.line), func(): _details_source(str(operation.path), int(operation.line)); dialog.queue_free())
	_details_row(origin, "MemberMethod", "Function", str(operation.method.name) + "()", func(): _details_source(str(operation.path), int(operation.method.get("line", operation.line))); dialog.queue_free())
	var target_action := Callable()
	if is_instance_valid(operation.target):
		target_action = func():
			if is_instance_valid(operation.target):
				var editor := plugin.get_editor_interface()
				editor.get_selection().clear()
				editor.get_selection().add_node(operation.target)
				editor.edit_node(operation.target)
			dialog.queue_free()
	_details_row(origin, "Node", "Target", str(operation.target.name) if is_instance_valid(operation.target) else str(operation.get("target_expression", "Unresolved at edit time")), target_action)
	_details_row(origin, "Object", "Receiver", str(operation.receiver))
	var creation: Dictionary = operation.get("creation", {})
	for key in creation:
		var creation_action := Callable()
		if str(key) == "line" and int(creation[key]) > 0:
			var creation_line := int(creation[key])
			creation_action = func(): _details_source(str(operation.path), creation_line); dialog.queue_free()
		_details_row(origin, "Add", "Creation / " + str(key).capitalize(), str(creation[key]), creation_action)
	var playback := _details_section(body, "Playback and status")
	_details_row(playback, "Animation", "Relationship", str(operation.get("relationship", "Independent")))
	for spec in [["Timer", "Start", "start"], ["Timer", "Duration", "duration"], ["Pause", "Wait after", "interval"]]:
		var value: Variant = operation.get(spec[2])
		_details_row(playback, spec[0], spec[1], "Runtime-dependent" if value == null else str(value) + " s")
	_details_row(playback, "Edit", "Editing", "Editable parameters" if operation.verified else "Read-only: receiver could not be verified")
	for index in notices.size():
		_details_row(playback, "NodeInfo", notices[index], explanations[index])
	dialog.popup_centered_clamped(Vector2i(540, 600), 0.85)


func _details_section(parent: VBoxContainer, title: String, managed: bool = false) -> VBoxContainer:
	var panel := PanelContainer.new()
	var style := StyleBoxFlat.new()
	var editor := EditorInterface.get_base_control()
	style.bg_color = editor.get_theme_color("dark_color_1", "Editor")
	style.border_color = editor.get_theme_color("accent_color", "Editor") * Color(1, 1, 1, 0.45) if managed else editor.get_theme_color("font_color", "Label") * Color(1, 1, 1, 0.12)
	style.set_border_width_all(1)
	style.set_corner_radius_all(6)
	style.set_content_margin_all(10)
	panel.add_theme_stylebox_override("panel", style)
	parent.add_child(panel)
	var content := VBoxContainer.new()
	content.add_theme_constant_override("separation", 5)
	panel.add_child(content)
	content.add_child(_label(title, 15))
	content.add_child(HSeparator.new())
	return content


func _details_row(parent: VBoxContainer, icon_name: String, title: String, value: String, action: Callable = Callable()) -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	parent.add_child(row)
	var icon := TextureRect.new()
	icon.texture = _icon(icon_name)
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon.custom_minimum_size = Vector2(16, 16)
	icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(icon)
	var label := _label(title, 12)
	label.custom_minimum_size.x = 95
	label.modulate.a = 0.7
	row.add_child(label)
	if action.is_valid():
		var link := RichTextLabel.new()
		link.name = title.replace(" / ", "").replace(" ", "") + "Link"
		link.fit_content = true
		link.scroll_active = false
		link.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		link.add_theme_font_size_override("normal_font_size", 13)
		link.push_color(EditorInterface.get_base_control().get_theme_color("accent_color", "Editor"))
		link.push_meta("navigate")
		link.add_text(value + "  ↗")
		link.pop()
		link.pop()
		link.tooltip_text = "Open " + title.to_lower() + ": " + value
		link.meta_clicked.connect(func(_meta: Variant): action.call())
		row.add_child(link)
		return
	var detail := _label(value if not value.is_empty() else "Unknown", 13)
	detail.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	detail.text_overrun_behavior = TextServer.OVERRUN_NO_TRIMMING
	detail.tooltip_text = value
	row.add_child(detail)


func _details_source(path: String, line: int) -> void:
	var script: Script
	for document in documents:
		if str(document.get("path", "")) == path:
			script = document.get("script") as Script
			break
	if script == null and ResourceLoader.exists(path) and (not path.ends_with(".cs") or ClassDB.class_exists("CSharpScript")):
		script = load(path) as Script
	if script != null:
		# EditorInterface uses one-based lines; CodeEdit uses zero-based lines.
		plugin.get_editor_interface().edit_script(script, maxi(1, line), 0, true)
		plugin.get_editor_interface().set_main_screen_editor("Script")
	else:
		# Standard Godot can still show C# source without the .NET script editor.
		plugin.call("_set_content_mode", 1 if path.ends_with(".cs") else 0)
		_show_source(path, line)


func _detail_notice(title: String, explanation: String) -> Label:
	var notice := _label(title, 12)
	notice.autowrap_mode = TextServer.AUTOWRAP_OFF
	notice.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	notice.tooltip_text = explanation
	return notice


func _fit_inspector_height() -> void:
	if not is_instance_valid(inspector):
		return
	var height := clampf(inspector.get_combined_minimum_size().y, 80, 250)
	if not is_equal_approx(inspector_scroll.custom_minimum_size.y, height):
		inspector_scroll.custom_minimum_size.y = height


func _inspector_card(content: Control, expand: bool = true, managed: bool = false) -> void:
	var panel := PanelContainer.new()
	var editor := EditorInterface.get_base_control()
	var style := StyleBoxFlat.new()
	style.bg_color = editor.get_theme_color("dark_color_1", "Editor")
	style.border_color = editor.get_theme_color("font_color", "Label") * Color(1, 1, 1, 0.12)
	if managed:
		var accent := editor.get_theme_color("accent_color", "Editor")
		style.bg_color = style.bg_color.lerp(accent, 0.10)
		style.border_color = accent * Color(1, 1, 1, 0.55)
	style.set_border_width_all(1)
	style.set_corner_radius_all(7)
	style.set_content_margin_all(8)
	panel.add_theme_stylebox_override("panel", style)
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL if expand else Control.SIZE_SHRINK_BEGIN
	panel.add_child(content)
	inspector.add_child(panel)


func _add_legend(parent: HBoxContainer, title: String, color: Color) -> void:
	var item := HBoxContainer.new()
	item.custom_minimum_size.x = 72
	item.add_theme_constant_override("separation", 5)
	parent.add_child(item)
	var swatch := ColorRect.new()
	swatch.color = color
	swatch.custom_minimum_size = Vector2(9, 9)
	swatch.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	item.add_child(swatch)
	var label := _label(title, 12)
	label.autowrap_mode = TextServer.AUTOWRAP_OFF
	label.custom_minimum_size.x = 44
	label.modulate.a = 0.78
	item.add_child(label)


func _apply_parameters() -> void:
	if _operation.is_empty():
		return
	var changes := {}
	for index in _fields:
		var field = _fields[index]
		if not field.dirty:
			continue
		var data: Dictionary = field.data()
		var name: String = _operation.names[index]
		if data.mode == "constant" and ("duration" in name or name == "interval") and (not (data.value is float or data.value is int) or float(data.value) < 0 or not is_finite(float(data.value))):
			_message("Duration/interval must be finite and non-negative.")
			return
		var edit_target: Node = _operation.target if is_instance_valid(_operation.target) else selected_node
		var result := WRITER.binding(data, _operation.method.owner, edit_target, _operation.property, _operation.method, _operation.language)
		if not result.ok:
			_message(result.error)
			return
		changes[index] = result.text
	if changes.is_empty():
		_message("No parameter changes. Runtime expressions remain untouched.")
		return
	var original := _document_source(_operation.path)
	var result := WRITER.patch_arguments(original, _operation, changes)
	_commit_result(_operation.path, original, result, "Edit Tween parameters")


func _open_move() -> void:
	if _operation.is_empty():
		return
	var operation := _operation.duplicate()
	var original := _document_source(operation.path)
	var dialog := ConfirmationDialog.new()
	dialog.title = "Move Tween · " + str(operation.method.name)
	dialog.dialog_hide_on_ok = false
	dialog.unresizable = false
	dialog.max_size = Vector2i(1440, 760)
	dialog.get_ok_button().text = "Move Tween"
	var body := VBoxContainer.new()
	body.add_theme_constant_override("separation", 10)
	dialog.add_child(body)
	var intro := _label("Click a code line in Original to choose the destination. Result appears after your selection.", 14)
	intro.autowrap_mode = TextServer.AUTOWRAP_OFF
	intro.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	body.custom_minimum_size.x = 900
	body.add_child(intro)
	var picker := OptionButton.new()
	picker.fit_to_longest_item = false
	picker.get_popup().max_size = Vector2i(700, 320)
	var anchors := _anchors(operation.method)
	picker.add_item("Optional positions…")
	picker.set_item_disabled(0, true)
	for anchor in anchors:
		picker.add_item(anchor.label)
	picker.select(0)
	var columns := HBoxContainer.new()
	columns.add_theme_constant_override("separation", 14)
	body.add_child(columns)
	var left := VBoxContainer.new()
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left.custom_minimum_size.x = 430
	columns.add_child(left)
	var original_title := _label("Original · choose destination", 16)
	original_title.autowrap_mode = TextServer.AUTOWRAP_OFF
	left.add_child(original_title)
	var placement = preload("res://addons/tween_animation/editor/placement_picker.gd").new()
	placement.build()
	placement.get_child(0).hide()
	var preview_height := clampi((original.count("\n") + 3) * 22, 160, 360)
	placement.editor.custom_minimum_size.y = preview_height
	left.add_child(placement)
	placement.configure(original, operation.method, anchors, -1)
	placement.marker.text = "Click a statement inside " + str(operation.method.name) + "() to place the call above it."
	placement.marker.reparent(body)
	placement.marker.autowrap_mode = TextServer.AUTOWRAP_OFF
	placement.marker.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	var right := VBoxContainer.new()
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right.custom_minimum_size.x = 430
	columns.add_child(right)
	var result_title := _label("Result · after moving", 16)
	result_title.autowrap_mode = TextServer.AUTOWRAP_OFF
	right.add_child(result_title)
	var result_view := CodeEdit.new()
	result_view.editable = false
	result_view.gutters_draw_line_numbers = true
	result_view.wrap_mode = TextEdit.LINE_WRAPPING_NONE
	result_view.custom_minimum_size.y = preview_height
	result_view.syntax_highlighter = placement.editor.syntax_highlighter.duplicate()
	result_view.add_theme_color_override("font_readonly_color", EditorInterface.get_base_control().get_theme_color("font_color", "Label"))
	right.add_child(result_view)
	result_view.placeholder_text = "Choose a destination in Original to preview the move."
	var optional_row := HBoxContainer.new()
	optional_row.add_theme_constant_override("separation", 10)
	optional_row.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	var optional_label := _label("Optional position", 12)
	optional_label.autowrap_mode = TextServer.AUTOWRAP_OFF
	optional_label.custom_minimum_size.x = 110
	optional_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	optional_row.add_child(optional_label)
	picker.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	picker.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	optional_row.add_child(picker)
	body.add_child(optional_row)
	var feedback := _label("No destination selected. Click a code line to begin.", 13)
	feedback.autowrap_mode = TextServer.AUTOWRAP_OFF
	feedback.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	body.add_child(feedback)
	var refresh := func():
		if picker.selected <= 0:
			dialog.get_ok_button().disabled = true
			return
		var result := WRITER.move_statement(original, operation, operation.method, anchors[picker.selected - 1])
		dialog.get_ok_button().disabled = not result.ok
		feedback.text = "Existing code is preserved. Confirm to save the result." if result.ok else str(result.error)
		result_view.text = str(result.source) if result.ok else original
		if result.ok:
			var moved_text := str(operation.statement.text).strip_edges()
			var moved_offset := result_view.text.find(moved_text)
			if moved_offset >= 0:
				var line := SYNTAX.line_at(result_view.text, moved_offset) - 1
				for index in range(line, mini(line + moved_text.count("\n") + 1, result_view.get_line_count())):
					result_view.set_line_background_color(index, Color(0.5, 0.5, 0.5, 0.18))
				result_view.set_caret_line(line)
				result_view.center_viewport_to_caret()
	placement.placement_selected.connect(func(index: int): picker.select(index + 1); refresh.call())
	picker.item_selected.connect(func(index: int): placement.select_anchor(index - 1); refresh.call())
	dialog.confirmed.connect(func():
		if picker.selected <= 0:
			return
		var result := WRITER.move_statement(original, operation, operation.method, anchors[picker.selected - 1])
		if _commit_result(operation.path, original, result, "Move Tween call"):
			dialog.queue_free()
	)
	dialog.canceled.connect(dialog.queue_free)
	add_child(dialog)
	refresh.call()
	dialog.popup_centered_clamped(Vector2i(1060, mini(preview_height + 210, 640)), 0.9)


func _anchors(method: Dictionary) -> Array[Dictionary]:
	var result: Array[Dictionary] = [{"kind": "start", "label": "Start of method"}]
	for statement in method.statements:
		if statement.block:
			continue
		var text := str(statement.text).replace("\n", " ").left(64)
		result.append({"kind": "before", "start": statement.start, "label": "Before L%d · %s" % [statement.line, text]})
		result.append({"kind": "after", "start": statement.start, "label": "After L%d · %s" % [statement.line, text]})
	result.append({"kind": "end", "label": "End of method (before final return)"})
	return result


func _open_new_key(inline_host: VBoxContainer = null) -> void:
	_tutorial_host = inline_host
	_manager_explicit = false
	if not is_instance_valid(selected_node):
		_message("Select a scene node first. Add Tween uses the current Scene tree selection.")
		return
	# A script may have just been attached or edited since the last selection.
	rescan()
	var script: Script = selected_node.get_script()
	var eligible: Array[Dictionary] = []
	var seen_paths := {}
	for document in documents:
		if document.methods.any(func(method): return not method.static) and not seen_paths.has(document.path) and "::" not in document.path:
			eligible.append(document)
			seen_paths[document.path] = true
	if eligible.is_empty():
		if script == null:
			_create_script()
		elif script.resource_path.is_empty() or "::" in script.resource_path:
			_message("This node's script is built in and cannot be edited here. Attach an external GDScript or add a method in the Script editor, then rescan.")
		else:
			_add_ready_method(script)
		return
	_new_dialog = ConfirmationDialog.new()
	_new_dialog.title = "Add Tween"
	_new_dialog.dialog_hide_on_ok = false
	_new_dialog.unresizable = false
	var body := HBoxContainer.new()
	body.add_theme_constant_override("separation", 10)
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_new_dialog.add_child(body)
	var location := VBoxContainer.new()
	location.custom_minimum_size.x = 540
	location.size_flags_vertical = Control.SIZE_EXPAND_FILL
	location.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	location.add_theme_constant_override("separation", 10)
	var location_scroll := ScrollContainer.new()
	location_scroll.custom_minimum_size = Vector2(580, 660)
	location_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	location_scroll.size_flags_stretch_ratio = 1.7
	location_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	location_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	body.add_child(location_scroll)
	location_scroll.add_child(location)
	_dialog_heading(location, "Script", "Location")
	_new_method_picker = OptionButton.new()
	_new_method_picker.fit_to_longest_item = false
	for document in eligible:
		for method in document.methods:
			if not method.static:
				_new_method_picker.add_item(str(method.owner.name) + " / " + str(method.name) + "() · L" + str(method.line))
				_new_method_picker.set_item_metadata(_new_method_picker.item_count - 1, method)
	_labeled_control(location, "Run inside method", _new_method_picker)
	_new_place_picker = OptionButton.new()
	_new_place_picker.fit_to_longest_item = false
	location.add_child(_new_place_picker)
	_new_place_picker.hide()
	_new_placement = preload("res://addons/tween_animation/editor/placement_picker.gd").new()
	_new_placement.build()
	_new_placement.editor.custom_minimum_size.y = 350
	_new_placement.size_flags_vertical = Control.SIZE_EXPAND_FILL
	location.add_child(_new_placement)
	_new_placement.placement_selected.connect(func(index: int): _new_place_picker.select(index); _refresh_manager_choices(); _refresh_generated_preview())
	_new_place_picker.item_selected.connect(func(index: int): _new_placement.select_anchor(index); _refresh_generated_preview())
	var location_hint := _label("Click a statement to insert above it. Existing code moves down; the highlighted code is a live preview.", 13)
	location.add_child(location_hint)
	var settings := VBoxContainer.new()
	settings.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	settings.add_theme_constant_override("separation", 10)
	var divider := VSeparator.new()
	body.add_child(divider)
	var settings_scroll := ScrollContainer.new()
	settings_scroll.custom_minimum_size = Vector2(450, 540)
	settings_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	settings_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	settings_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	body.add_child(settings_scroll)
	settings_scroll.add_child(settings)
	_dialog_heading(settings, "Edit", "Configuration")
	_new_property_picker = OptionButton.new()
	_new_property_picker.fit_to_longest_item = false
	_new_property_picker.get_popup().max_size = Vector2i(460, 380)
	for property in OPTIONS.properties(selected_node):
		_new_property_picker.add_item(property)
	_labeled_control(settings, "Animated property", _new_property_picker)
	var position_index := 0
	for index in _new_property_picker.item_count:
		if _new_property_picker.get_item_text(index) == ("modulate:a" if selected_node is Control else "position"):
			position_index = index
	_new_property_picker.select(position_index)
	_new_backend = TabBar.new()
	_new_backend.add_tab("Godot Tween")
	_new_backend.add_tab("Tweenimator")
	_new_backend.tab_alignment = TabBar.ALIGNMENT_CENTER
	_new_backend.current_tab = 1
	var editor_theme := EditorInterface.get_base_control()
	var foreground := editor_theme.get_theme_color("font_color", "Label")
	var selected_style := StyleBoxFlat.new()
	selected_style.bg_color = editor_theme.get_theme_color("dark_color_1", "Editor")
	selected_style.border_color = foreground * Color(1, 1, 1, 0.6)
	selected_style.set_border_width_all(1)
	selected_style.set_corner_radius_all(5)
	selected_style.content_margin_left = 18
	selected_style.content_margin_right = 18
	selected_style.content_margin_top = 9
	selected_style.content_margin_bottom = 9
	var idle_style := selected_style.duplicate() as StyleBoxFlat
	idle_style.bg_color = editor_theme.get_theme_color("dark_color_2", "Editor")
	idle_style.border_color = Color.TRANSPARENT
	_new_backend.add_theme_stylebox_override("tab_selected", selected_style)
	_new_backend.add_theme_stylebox_override("tab_unselected", idle_style)
	_new_backend.add_theme_stylebox_override("tab_hovered", idle_style)
	_new_backend.add_theme_color_override("font_selected_color", foreground)
	_new_backend.add_theme_color_override("font_unselected_color", editor_theme.get_theme_color("font_color", "Label"))

	settings.add_child(_new_backend)
	settings.move_child(_new_backend, 1)
	_new_manager_row = HBoxContainer.new()
	_new_manager_row.add_theme_constant_override("separation", 8)
	settings.add_child(_new_manager_row)
	settings.move_child(_new_manager_row, 2)
	_new_manager = OptionButton.new()
	_new_manager.fit_to_longest_item = false
	_new_manager.get_popup().max_size = Vector2i(460, 300)
	_new_manager.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_new_manager.size_flags_stretch_ratio = 1.0
	_new_manager.tooltip_text = "Choose where the Tweenimator instance is declared, or reuse an existing one."
	var manager_control := _labeled_control(_new_manager_row, "Tweenimator instance", _new_manager)
	manager_control.size_flags_stretch_ratio = 1.0
	manager_control.custom_minimum_size.x = 200
	_new_name = LineEdit.new()
	_new_name.placeholder_text = "Tween name  -  e.g. menu_intro"
	_new_name.text = "intro"
	_new_name.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_new_name.custom_minimum_size.x = 160
	_new_name.tooltip_text = "Name of the Tween in the selected Tweenimator registry"
	var name_control := _labeled_control(_new_manager_row, "Tween name", _new_name)
	_new_manager_row.move_child(name_control, 0)
	name_control.custom_minimum_size.x = 200
	var name_row := HBoxContainer.new()
	name_control.add_child(name_row)
	var name_caption: Label = name_control.get_child(0)
	name_caption.autowrap_mode = TextServer.AUTOWRAP_OFF
	name_caption.reparent(name_row)
	name_control.move_child(name_row, 0)
	_new_store = CheckBox.new()
	_new_store.text = "Store by name"
	_new_store.button_pressed = true
	_new_store.tooltip_text = "Checked: one store(name, helper(...)) call. Unchecked: a separate local Tween variable using this name, made unique automatically."
	name_row.add_child(_new_store)
	_new_store.toggled.connect(func(_value: bool): _refresh_generated_preview())

	_new_backend.tab_changed.connect(func(_index: int): _sync_generation_mode(); _refresh_generated_preview())
	_sync_generation_mode()
	_new_manager.item_selected.connect(func(_index: int): _manager_explicit = true; _refresh_generated_preview())
	_new_name.text_changed.connect(func(_text: String): _refresh_generated_preview())
	_new_sequence_picker = OptionButton.new()
	_new_sequence_picker.add_item("Join earlier top-level Tween if available")
	_new_sequence_picker.add_item("Create an independent Tween")
	_new_sequence_picker.select(1)
	_new_sequence_picker.fit_to_longest_item = false
	_new_sequence_picker.get_popup().max_size = Vector2i(460, 220)
	settings.add_child(_new_sequence_picker)
	var fields := VBoxContainer.new()
	fields.add_theme_constant_override("separation", 14)
	settings.add_child(fields)
	_new_feedback = _label("", 12)
	_new_feedback.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_new_feedback.add_theme_color_override("font_color", Color("ff8d8d"))
	settings.add_child(_new_feedback)
	_new_method_picker.item_selected.connect(func(_index: int): _new_key_fields(fields))
	_new_property_picker.item_selected.connect(func(_index: int): _new_key_fields(fields))
	_new_sequence_picker.item_selected.connect(func(_index: int): _refresh_generated_preview())
	_new_key_fields(fields)
	_new_dialog.get_ok_button().text = "Add Tween"
	_new_dialog.confirmed.connect(_create_key)
	_new_dialog.canceled.connect(_new_dialog.queue_free)
	add_child(_new_dialog)
	if is_instance_valid(inline_host):
		body.reparent(inline_host)
		location_scroll.custom_minimum_size = Vector2(400, 360)
		settings_scroll.custom_minimum_size = Vector2(300, 360)
		_new_placement.editor.custom_minimum_size.y = 280
		_tutorial_location = location_scroll
		_tutorial_configuration = settings_scroll
		var commit := _button(inline_host, "Add Tween · save these changes", "Save", _create_key)
		commit.tooltip_text = "Writes the highlighted code to the selected method in your project."
	else:
		_new_dialog.popup_centered_clamped(Vector2i(1180, 820), 0.9)


func focus_tutorial_controls(configuration: bool) -> void:
	if is_instance_valid(_tutorial_location):
		_tutorial_location.visible = not configuration
	if is_instance_valid(_tutorial_configuration):
		_tutorial_configuration.visible = configuration


func _dialog_heading(parent: Node, icon_name: String, title: String) -> void:
	var heading := HBoxContainer.new()
	heading.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	heading.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	heading.custom_minimum_size.y = 34
	heading.add_theme_constant_override("separation", 10)
	var icon := TextureRect.new()
	icon.texture = _icon(icon_name)
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon.custom_minimum_size = Vector2(24, 24)
	icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	heading.add_child(icon)
	var caption := _label(title, 20)
	caption.autowrap_mode = TextServer.AUTOWRAP_OFF
	caption.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	caption.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	heading.add_child(caption)
	parent.add_child(heading)


func _sync_generation_mode() -> void:
	for index in _new_backend.tab_count:
		var title := "Godot Tween" if index == 0 else "Tweenimator"
		_new_backend.set_tab_title(index, ("✓ " if index == _new_backend.current_tab else "") + title)


func _labeled_control(parent: Node, caption: String, control: Control) -> VBoxContainer:
	var field := VBoxContainer.new()
	field.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	field.add_theme_constant_override("separation", 4)
	field.add_child(_label(caption, 12))
	field.add_child(control)
	parent.add_child(field)
	return field


func _new_key_fields(container: BoxContainer) -> void:
	_clear(container)
	_new_fields.clear()
	var chosen: Dictionary = _new_method_picker.get_item_metadata(_new_method_picker.selected)
	var old_selection := _new_place_picker.selected if chosen.get("id") == _new_method.get("id") and chosen.get("path") == _new_method.get("path") else -1
	_new_method = chosen
	_new_anchors = _anchors(_new_method)
	_new_place_picker.clear()
	for anchor in _new_anchors:
		_new_place_picker.add_item(anchor.label)
	var default_anchor := mini(1, _new_place_picker.item_count - 1)
	if old_selection < 0:
		var previous := WRITER.previous_tween(_document_source(_new_method.path), _new_method, int(_new_method.end))
		if not previous.is_empty():
			for index in _new_anchors.size():
				if _new_anchors[index].kind == "after" and _new_anchors[index].get("start", -1) == previous.statement:
					default_anchor = index
			_new_sequence_picker.select(0)
		else:
			_new_sequence_picker.select(1)
	_new_place_picker.select(old_selection if old_selection >= 0 else default_anchor)
	_new_placement.configure(_document_source(_new_method.path), _new_method, _new_anchors, _new_place_picker.selected)
	var property := _new_property_picker.get_item_text(_new_property_picker.selected)
	var sample: Variant = selected_node.get_indexed(NodePath(property))
	for name in ["value", "duration", "interval"]:
		var field = FIELD.new()
		if name == "value" and property == "position":
			sample = Vector3(1, 0, 0) if sample is Vector3 else Vector2(100, 0)
		field.build({"value": "Destination / offset", "duration": "Animation duration · seconds", "interval": "Wait after animation · seconds"}[name], "", sample if name == "value" else (0.4 if name == "duration" else 0.0), _new_method.parameters, OPTIONS.properties(selected_node), name == "value")
		field.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		field.set_parameter_context("offset" if name == "value" and property == "position" else name, property, "")
		container.add_child(field)
		_new_fields[name] = field
		field.changed.connect(_refresh_generated_preview)
		if name == "value" and property == "position":
			field.choose("relative")
	_refresh_manager_choices()
	_refresh_generated_preview()


func _refresh_generated_preview() -> void:
	if not is_instance_valid(_new_backend) or _new_fields.size() != 3 or _new_anchors.is_empty() or not is_instance_valid(selected_node):
		return
	var helper := _new_backend.current_tab == 1
	_new_manager_row.visible = helper
	_new_manager.visible = helper
	_new_name.visible = helper
	_new_sequence_picker.visible = true
	var source := _document_source(_new_method.path)
	var anchor: Dictionary = _new_anchors[_new_place_picker.selected]
	var property := _new_property_picker.get_item_text(_new_property_picker.selected)
	var result := WRITER.insert_property(source, _new_method, anchor, selected_node, property, _new_fields.value.data(), _new_fields.duration.data(), _new_fields.interval.data(), "auto" if _new_sequence_picker.selected == 0 else "own", _new_manager_config())
	if not result.ok:
		_new_feedback.text = "Preview unavailable · " + str(result.get("error", "Check the selected values."))
		return
	var location := WRITER.location(source, _new_method, anchor)
	if not location.ok:
		_new_feedback.text = "Preview unavailable · " + str(location.get("error", "Choose another insertion point."))
		return
	var prefix_length: int = result.offset
	_new_feedback.text = ""
	_new_placement.show_generated(str(result.source), prefix_length, result.inserted_length, int(result.get("global_offset", -1)), int(result.get("global_lines", 0)))


func _new_manager_config() -> Dictionary:
	if _new_backend.current_tab == 0:
		return {}
	var choice := str(_new_manager.get_item_metadata(_new_manager.selected))
	return {"instance": "" if choice in ["", "@global"] else choice, "scope": "global" if choice == "@global" else "local", "name": _new_name.text, "store": _new_store.button_pressed}


func _refresh_manager_choices() -> void:
	var previous := str(_new_manager.get_item_metadata(_new_manager.selected)) if _new_manager.selected >= 0 else "@global"
	_new_manager.clear()
	_new_manager.add_item("New local Tweenimator · inside this function")
	_new_manager.set_item_metadata(0, "")
	_new_manager.add_item("New script Tweenimator · outside all methods")
	_new_manager.set_item_metadata(1, "@global")
	if previous == "@global":
		_new_manager.select(1)
	var source := _document_source(_new_method.path)
	var place := WRITER.location(source, _new_method, _new_anchors[_new_place_picker.selected])
	if not place.ok:
		return
	var candidates := source
	# Only class fields and preceding statements in this method are in scope.
	var methods := SYNTAX.methods(source, MODEL.language(_new_method.path))
	for index in range(methods.size() - 1, -1, -1):
		var entry: Dictionary = methods[index]
		candidates = candidates.left(entry.start) + " ".repeat(entry.end - entry.start) + candidates.substr(entry.end)
	var global_bindings: Dictionary = MODEL._bindings(candidates)
	for statement in _new_method.statements:
		if not statement.conditional and not statement.block and statement.end <= place.offset:
			candidates += "\n" + str(statement.text)
	var bindings: Dictionary = MODEL._bindings(candidates)
	for variable in bindings:
		if "Tweenimator" in str(bindings[variable]) or "tweenimator.gd" in str(bindings[variable]):
			_new_manager.add_item(str(variable))
			_new_manager.set_item_metadata(_new_manager.item_count - 1, str(variable))
			if str(variable) == previous:
				_new_manager.select(_new_manager.item_count - 1)
			elif not _manager_explicit and global_bindings.has(variable):
				_new_manager.select(_new_manager.item_count - 1)



func _create_key() -> void:
	var original := _document_source(_new_method.path)
	var property := _new_property_picker.get_item_text(_new_property_picker.selected)
	for name in ["duration", "interval"]:
		var data: Dictionary = _new_fields[name].data()
		if data.mode == "constant" and (not (data.value is float or data.value is int) or float(data.value) < 0 or not is_finite(float(data.value))):
			_new_feedback.text = "Duration and wait must be finite, non-negative numbers."
			return
	var result := WRITER.insert_property(original, _new_method, _new_anchors[_new_place_picker.selected], selected_node, property, _new_fields.value.data(), _new_fields.duration.data(), _new_fields.interval.data(), "auto" if _new_sequence_picker.selected == 0 else "own", _new_manager_config())
	if _commit_result(_new_method.path, original, result, "Add Tween call"):
		_new_dialog.queue_free()
		if is_instance_valid(_tutorial_host):
			_clear(_tutorial_host)
			_tutorial_host.add_child(_label("Tween saved. Its timeline bar is ready to inspect in the next step.", 14))
			tutorial_saved.emit()
	elif _new_feedback.text.is_empty():
		_new_feedback.text = "Could not add this Tween. No source change was applied. Check the timeline status and Godot Output for details."


func _add_ready_method(script: Script) -> void:
	var path := script.resource_path
	if path.is_empty() or "::" in path:
		_message("This script is embedded in the scene and has no editable file path. Attach an external script or create one through Add Tween.")
		return
	var original := _document_source(path)
	var entry := WRITER.ensure_ready_method(original, MODEL.language(path))
	if not entry.ok:
		_message(entry.error)
		return
	if entry.get("existing", false):
		_message("This script already has instance methods. Rescan the timeline to select one; no extra _ready() was added.")
		return
	if _commit_result(path, original, entry, "Create animation entry point"):
		_open_new_key(_tutorial_host)



func _create_script() -> void:
	if mode == 1:
		_message("Create/attach the C# Node script in Godot .NET first. Visual mode can create a GDScript entry point without code entry.")
		return
	var dialog := FileDialog.new()
	dialog.file_mode = FileDialog.FILE_MODE_SAVE_FILE
	dialog.access = FileDialog.ACCESS_RESOURCES
	dialog.current_file = str(selected_node.name).to_snake_case() + "_tweens.gd"
	dialog.add_filter("*.gd", "GDScript node script")
	dialog.title = "Create animation script · no code entry required"
	dialog.file_selected.connect(func(path: String):
		if FileAccess.file_exists(path):
			_message("Choose a new filename. Existing scripts are never overwritten by script creation.")
			dialog.queue_free()
			return
		var script := GDScript.new()
		script.source_code = "extends " + selected_node.get_class() + "\n\nfunc _ready() -> void:\n\tpass\n"
		if script.reload() != OK or ResourceSaver.save(script, path) != OK:
			_message("Could not create the scene animation script.")
			dialog.queue_free()
			return
		var history := plugin.get_undo_redo()
		history.create_action("Attach animation script", UndoRedo.MERGE_DISABLE, selected_node)
		history.add_do_method(selected_node, "set_script", script)
		history.add_undo_method(selected_node, "set_script", null)
		history.commit_action()
		plugin.get_editor_interface().mark_scene_as_unsaved()
		rescan()
		dialog.queue_free()
		_open_new_key(_tutorial_host)
	)
	dialog.canceled.connect(dialog.queue_free)
	add_child(dialog)
	dialog.popup_centered(Vector2i(700, 450))


func _document_source(path: String) -> String:
	for document in documents:
		if document.path == path:
			return document.source
	return FileAccess.get_file_as_string(path)


func _commit_result(path: String, original: String, result: Dictionary, title: String) -> bool:
	if not result.ok:
		_message(str(result.get("error", "Source edit failed.")))
		return false
	if _source_dirty and _source_path == path:
		_message("Save or discard the source draft before applying visual edits. Your draft has been preserved.")
		return false
	if FileAccess.get_file_as_string(path).sha256_text() != original.sha256_text():
		_message("The script changed outside this view. Rescan before applying.")
		return false
	for document in documents:
		if document.path == path and document.script.get_source_code() != original:
			_message("Godot has a different script buffer. Save it there and rescan before applying visual edits.")
			return false
	if path in plugin.get_editor_interface().get_script_editor().get_unsaved_files():
		_message("This script has an unsaved Godot editor buffer. Save it and rescan before applying visual edits.")
		return false
	var checked := WRITER.validate(result.source, MODEL.language(path))
	if not checked.ok:
		_message(checked.error)
		return false
	# Apply the first write synchronously. UndoRedo's do-method is for redo;
	# depending on the editor context it may run after this dialog checks success.
	_busy = true
	var saved := WRITER.write(path, original.sha256_text(), result.source)
	_busy = false
	if not saved.ok:
		_message(saved.error)
		return false
	var history := plugin.get_undo_redo()
	history.create_action(title, UndoRedo.MERGE_DISABLE, selected_node)
	history.add_do_method(self, "_write_revision", path, original.sha256_text(), result.source)
	history.add_undo_method(self, "_write_revision", path, str(result.source).sha256_text(), original)
	history.commit_action(false)
	_refresh_source(path, result.source, saved.get("note", ""))
	return true


func _write_revision(path: String, expected: String, source: String) -> void:
	_last_write_ok = false
	if _source_dirty and _source_path == path:
		_message("Save or discard your source draft before Undo/Redo can replace this script.")
		return
	if path in plugin.get_editor_interface().get_script_editor().get_unsaved_files():
		_message("An unsaved Godot script buffer was preserved. Save it before applying this history action.")
		return
	_busy = true
	var result := WRITER.write(path, expected, source)
	_busy = false
	_last_write_ok = result.ok
	if not result.ok:
		_message(result.error)
		return
	_refresh_source(path, source, result.get("note", ""))


func _refresh_source(path: String, source: String, note: String) -> void:
	_source_dirty = false
	var script: Script = load(path)
	if script != null:
		script.set_source_code(source)
		script.reload(true)
	plugin.get_editor_interface().get_script_editor().reload_open_files()
	plugin.get_editor_interface().get_resource_filesystem().update_file(path)
	rescan()
	_message("Source updated. Timeline entries were refreshed from the code. " + str(note))


func _show_source(path: String, line: int) -> void:
	if _source_dirty and path != _source_path:
		_message("Save or discard this source draft before opening another source file.")
		return
	if not (_source_dirty and path == _source_path):
		_source_snapshot = _document_source(path)
		source_editor.text = _source_snapshot
		_source_dirty = false
	_source_path = path
	_fit_source_height()
	_update_source_actions()
	_highlight_selected_source()
	_source_frame.visible = mode != 2
	source_editor.set_caret_line(maxi(0, line - 1))
	source_editor.center_viewport_to_caret()
	if mode != 2 and ((mode == 0 and MODEL.language(path) == "cs") or (mode == 1 and MODEL.language(path) == "gd")):
		_message("This source is " + ("C#" if MODEL.language(path) == "cs" else "GDScript") + ". The content preference does not translate project scripts.")


func _fit_source_height() -> void:
	var lines := maxi(1, source_editor.text.strip_edges(false, true).count("\n") + 1)
	var desired := lines * source_editor.get_line_height() + 30
	source_editor.custom_minimum_size.y = clampi(desired, 110, 420)


func _sync_source_scroll_routing() -> void:
	if not is_instance_valid(source_editor):
		return
	var scrollbar := source_editor.get_v_scroll_bar()
	# Keep wheel events inside a scrollable source editor. If all lines fit,
	# let the enclosing workspace scroll naturally instead.
	source_editor.mouse_force_pass_scroll_events = scrollbar.max_value - scrollbar.page <= scrollbar.min_value + 0.5


func _return_source_context() -> void:
	if _source_dirty or _operation.is_empty() or _source_path != _operation.path:
		return
	_highlight_selected_source()
	source_editor.set_caret_line(clampi(int(_operation.line) - 1, 0, source_editor.get_line_count() - 1))
	source_editor.center_viewport_to_caret()
	source_editor.grab_focus()


func _source_text_changed() -> void:
	_fit_source_height()
	_sync_source_scroll_routing.call_deferred()
	_source_dirty = source_editor.text != _source_snapshot
	_update_source_actions()
	_highlight_selected_source()


func _update_source_actions() -> void:
	var has_source := not _source_path.is_empty() and FileAccess.file_exists(_source_path)
	_source_save.disabled = not has_source or not _source_dirty
	_source_discard.disabled = not has_source or not _source_dirty
	_source_origin.disabled = not has_source
	_source_context.disabled = not has_source or _source_dirty or _operation.is_empty() or _source_path != _operation.get("path", "")
	_source_context.tooltip_text = "Return to the selected Tween call and its highlighted source lines" if not _source_dirty else "Save or discard edits to restore exact source context"
	_source_save.tooltip_text = "Save your source edits" if _source_dirty else "No changes to save"
	_source_discard.tooltip_text = "Reload the saved source" if _source_dirty else "No changes to discard"


func _highlight_selected_source() -> void:
	for line in source_editor.get_line_count():
		source_editor.set_line_background_color(line, Color.TRANSPARENT)
	var revision := WRITER.source_draft_lines(_source_snapshot, source_editor.text)
	var mapping: Dictionary = revision.mapping
	var color := EditorInterface.get_base_control().get_theme_color("font_color", "Label")
	for saved_line in WRITER.source_highlight_lines(_source_snapshot, _operation):
		if mapping.has(saved_line):
			source_editor.set_line_background_color(mapping[saved_line], Color(color, 0.07))
	var accent := EditorInterface.get_base_control().get_theme_color("accent_color", "Editor")
	for saved_line in WRITER.source_call_highlight_lines(_source_snapshot, _operation):
		if mapping.has(saved_line):
			source_editor.set_line_background_color(mapping[saved_line], Color(accent, 0.25))
	# Edits take precedence, while unchanged call/context lines keep their identity.
	for line in revision.changed:
		source_editor.set_line_background_color(line, Color(0.94, 0.65, 0.28, 0.20))


func _style_source() -> void:
	var foreground := EditorInterface.get_base_control().get_theme_color("font_color", "Label")
	source_editor.add_theme_color_override("font_color", foreground)
	var syntax := CodeHighlighter.new()
	syntax.symbol_color = foreground
	syntax.member_variable_color = foreground
	syntax.number_color = Color("a6d395")
	syntax.function_color = Color("88c7ee")
	syntax.add_color_region('"', '"', Color("e8c88d"))
	syntax.add_color_region("#", "", Color("9aa8b8"), true)
	syntax.add_color_region("//", "", Color("9aa8b8"), true)
	for keyword in ["var", "func", "extends", "await", "if", "else", "return", "new", "public", "private", "void", "class", "using", "partial"]:
		syntax.add_keyword_color(keyword, Color("c6a6e6"))
	source_editor.syntax_highlighter = syntax
	var normal := source_editor.get_theme_stylebox("normal").duplicate() as StyleBox
	for side in [SIDE_LEFT, SIDE_RIGHT, SIDE_TOP, SIDE_BOTTOM]:
		normal.set_content_margin(side, 10)
	source_editor.add_theme_stylebox_override("normal", normal)
	source_editor.add_theme_stylebox_override("read_only", normal)


func _jump_source() -> void:
	if _operation.is_empty():
		return
	plugin.call("_set_content_mode", 1 if _operation.language == "cs" else 0)
	_show_source(_operation.path, _operation.line)
	source_editor.grab_focus()


func _open_in_editor() -> void:
	if _source_path.is_empty():
		return
	var line := int(_operation.get("line", 1))
	if _source_dirty:
		# The unsaved draft can have shifted lines; the disk origin remains unchanged.
		_message("Opening the saved source at the selected Tween call. Unsaved draft edits remain in Tweenimation.")
	_details_source(_source_path, line)


func _save_source_draft() -> void:
	if _source_path.is_empty() or not _source_dirty:
		return
	var original := _document_source(_source_path)
	var draft := source_editor.text
	_source_dirty = false
	if not _commit_result(_source_path, original, {"ok": true, "source": draft}, "Edit Tween source"):
		_source_dirty = true
	_update_source_actions()


func _discard_source_draft() -> void:
	_source_dirty = false
	if not _source_path.is_empty():
		_source_snapshot = FileAccess.get_file_as_string(_source_path)
		source_editor.text = _source_snapshot
		_source_dirty = false
	rescan()


func _message(message: String) -> void:
	status.text = message
	status.visible = not message.is_empty()
	# Keep creation failures in the dialog; rescan() can replace the status line
	# with its normal informational text before the user sees the failure.
	if is_instance_valid(_new_feedback) and is_instance_valid(_new_dialog):
		_new_feedback.text = message


func _clear(container: Node) -> void:
	for child in container.get_children():
		container.remove_child(child)
		child.queue_free()


func _label(text: String, size: int) -> Label:
	var label := Label.new()
	label.text = text
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.add_theme_font_size_override("font_size", size)
	return label


func _button(parent: Node, text: String, icon: String, action: Callable) -> Button:
	var button := Button.new()
	button.text = text
	button.icon = _icon(icon)
	button.pressed.connect(action)
	parent.add_child(button)
	return button


func _icon(name: String) -> Texture2D:
	var editor := EditorInterface.get_base_control()
	return editor.get_theme_icon(name if editor.has_theme_icon(name, "EditorIcons") else "Node", "EditorIcons")


func _section(parent: Node, icon_name: String, eyebrow: String, title: String) -> void:
	var panel := PanelContainer.new()
	var style := StyleBoxFlat.new()
	style.bg_color = EditorInterface.get_base_control().get_theme_color("dark_color_1", "Editor")
	style.set_corner_radius_all(8)
	style.set_content_margin_all(12)
	panel.add_theme_stylebox_override("panel", style)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	panel.add_child(row)
	var icon := TextureRect.new()
	icon.texture = _icon(icon_name)
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon.custom_minimum_size = Vector2(28, 28)
	row.add_child(icon)
	var text := VBoxContainer.new()
	text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	text.custom_minimum_size.x = 220
	row.add_child(text)
	var badge := _label(eyebrow, 12)
	badge.modulate.a = 0.7
	text.add_child(badge)
	var title_label := _label(title, 16)
	title_label.custom_minimum_size.x = 220
	text.add_child(title_label)
	parent.add_child(panel)
