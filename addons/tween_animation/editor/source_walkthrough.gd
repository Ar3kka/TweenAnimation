@tool
extends VBoxContainer
## Uses the same creator and timeline controls as the Timeline tab.
signal workspace_requested(add_tween: bool)
var selected_node: Node
var editor_plugin: EditorPlugin
var step := 0
var target_mode := 0
var stage: VBoxContainer
var workspace
var creator: VBoxContainer
var _draft_node: Node

func build() -> void:
	add_theme_constant_override("separation", 12)
	stage = VBoxContainer.new()
	stage.add_theme_constant_override("separation", 10)
	add_child(stage)

func set_node(node: Node) -> void:
	if node == selected_node:
		return
	selected_node = node
	if is_instance_valid(creator):
		creator.queue_free()
		creator = null
	_draft_node = null
	if is_instance_valid(workspace):
		workspace.set_node(node, false)
	if is_instance_valid(stage):
		configure(target_mode, step)

func _text(value: String) -> void:
	var label := Label.new()
	label.text = value
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	stage.add_child(label)

func configure(mode: int, phase: int) -> void:
	if not is_visible_in_tree() and is_inside_tree():
		target_mode = mode
		step = phase
		return
	target_mode = mode
	step = phase
	for child in stage.get_children():
		stage.remove_child(child)
		child.queue_free()
	if is_instance_valid(workspace):
		workspace.hide()
	if is_instance_valid(creator):
		creator.hide()
	if not is_instance_valid(selected_node):
		_text("No scene node is selected. The node chosen in Godot's Scene tree becomes the target here and in Timeline.")
		return
	if step == 0:
		var visual := preload("res://addons/tween_animation/editor/tutorial_visual.gd").new()
		visual.mode = 2 if selected_node is Control else (1 if selected_node is Node3D else 0)
		visual.custom_minimum_size.y = 170
		visual.caption = str(selected_node.name) + " · " + selected_node.get_class()
		stage.add_child(visual)
		_text("This represents " + str(selected_node.name) + ", your current editing target. Change targets in Godot's Scene tree. Next shows the actual controls for placing an animation on this node.")
		return
	_text([
		"", "Location: choose the method that runs the animation, then click the statement where the new call belongs. Highlighted lines are the code that Add Tween will insert above that statement.",
		"Configuration: choose Tweenimator or Godot Tween, name the Tween, and choose the property to animate. Edit Value for a fixed destination or Offset to calculate it from the node's current value each time this method runs.",
		"Timing: set the duration, optional wait afterwards, and Independent or Join earlier Tween. Add Tween saves the highlighted source. The next step shows its actual timeline bar.",
		"This is the actual timeline for " + str(selected_node.name) + ". Click a bar to reveal its parameters. Change a value and Apply parameters to source to update that call. Move this call changes its code location.",
		"Each bar maps a call in a method, not one global animation. Run your scene and trigger that method to see it play. Runtime indicates computed timing or control flow; use the fields here to refine supported values."
	][clampi(step, 0, 5)])
	if not is_instance_valid(editor_plugin):
		return
	if not is_instance_valid(workspace):
		workspace = preload("res://addons/tween_animation/editor/code_timeline.gd").new()
		add_child(workspace)
		workspace.build(editor_plugin)
		workspace.set_content_mode(2)
		workspace.set_node(selected_node)
	if step in [1, 2, 3]:
		if not is_instance_valid(creator):
			creator = VBoxContainer.new()
			creator.add_theme_constant_override("separation", 10)
			add_child(creator)
			var begin := Button.new()
			begin.text = "Configure a Tween for " + str(selected_node.name)
			begin.pressed.connect(_begin_creation)
			creator.add_child(begin)
			var script: Script = selected_node.get_script()
			if script != null and not preload("res://addons/tween_animation/editor/source_syntax.gd").methods(script.source_code, "gd").is_empty():
				_begin_creation()
		creator.show()
		if _draft_node == selected_node:
			workspace.focus_tutorial_controls(step != 1)
	else:
		workspace.show()
		workspace.rescan()

func _begin_creation() -> void:
	for child in creator.get_children():
		creator.remove_child(child)
		child.queue_free()
	_draft_node = selected_node
	workspace._open_new_key(creator)
	workspace.focus_tutorial_controls(step != 1)
