extends SceneTree
const MODEL = preload("res://addons/tween_animation/editor/tween_source.gd")
const WRITER = preload("res://addons/tween_animation/editor/tween_source_writer.gd")
var failures := 0
func check(value: bool, message: String) -> void:
 if not value:
  failures += 1
  push_error(message)
func _initialize() -> void:
 _run.call_deferred()
func _run() -> void:
 await process_frame
 var owner := Node2D.new()
 root.add_child(owner)
 var sprite := Sprite2D.new()
 sprite.name = "Actor"
 owner.add_child(sprite)
 var source := """extends Node2D
@onready var actor = $Actor
func animate(distance: float = 100.0) -> void:
 var tween := create_tween()
 tween.tween_property(actor, "position", actor.position + Vector2(distance, 0), 0.5)
 tween.parallel().tween_property(actor, "rotation", 1.0, 0.3)
 tween.chain().tween_interval(0.2)
 tween.tween_property(actor, "position:x", 0.0, 0.4)
func helper() -> void:
 var animator := Tweenimator.new(self)
 var slide := animator.move_left($Actor, 100.0, 0.4)
 await slide.finished
 animator.fade_out($Actor, 0.2)
func dynamic(seconds: float) -> void:
 var tween := create_tween()
 tween.tween_property($Actor, "position", Vector2.ZERO, seconds)
 tween.tween_property($Actor, "rotation", 0.0, 0.3)
"""
 var doc := MODEL.analyze(source, "res://actor.gd", owner, sprite)
 print("METHODS ", doc.methods.size(), " OPS ", doc.operations.size())
 for op in doc.operations:
  print(op.method.name, " ",op.api," ",op.start," ",op.duration," ",op.target_expression," ",op.relevant)
 check(doc.methods.size() == 3, "Methods indexed")
 check(doc.operations.size() == 8, "All native/helper operations discovered")
 check(doc.operations[0].relevant, "Alias resolves selected node")
 check(doc.operations[0].start == 0.0, "First operation starts at zero")
 check(doc.operations[1].start == 0.0, "Parallel shares prior step")
 check(is_equal_approx(doc.operations[2].start, 0.5), "Chain waits for longest parallel step")
 check(is_equal_approx(doc.operations[3].start, 0.7), "Interval shifts next operation")
 check(doc.operations[4].verified, "Helper receiver validated")
 check(is_equal_approx(doc.operations[5].start, 0.4), "Awaited helper advances method clock")
 check(doc.operations[6].duration == null and doc.operations[7].start == null, "Computed duration stays unknown")
 var edit := WRITER.patch_arguments(source, doc.operations[0], {"duration": "0.8"})
 check(edit.ok and "actor.position + Vector2(distance, 0), 0.8" in edit.source, "Only selected argument patched")
 check(WRITER.validate(edit.source,"gd").ok, "Patched source compiles")
 var relative := {"mode":"relative", "value":Vector2(-40,0)}
 var duration := {"mode":"constant", "value":0.3}
 var interval := {"mode":"constant", "value":0.1}
 var insert := WRITER.insert_property(source, doc.methods[0], {"kind":"end"}, sprite, "position", relative, duration, interval)
 check(insert.ok and "get_indexed" in insert.source, "Relative visual insertion preserves runtime values")
 check(WRITER.validate(insert.source,"gd").ok, "Inserted source compiles")
 for kind in ["start", "before", "after"]:
  var anchor := {"kind":kind, "start":doc.methods[0].statements[1].start}
  var placed := WRITER.insert_property(source, doc.methods[0], anchor, sprite,"position",relative,duration,interval,"own")
  check(placed.ok and WRITER.validate(placed.source,"gd").ok,"Placement compiles: " + kind)
 var bound := WRITER.binding({"mode":"relative", "value":Vector2(4,0), "property":"scale"},owner,sprite,"position",doc.methods[0],"gd")
 check('get_indexed(^"position")' in bound.text,"Relative binding uses the animated property, not an unrelated picker value")
 var parameters := WRITER.binding({"mode":"parameter","name":"distance","value":0.0},owner,sprite,"position",doc.methods[0],"gd")
 check(parameters.ok and parameters.text=="distance","Method parameter binding")
 var moved := WRITER.move_statement(source,doc.operations[3],doc.methods[0],{"kind":"before","start":doc.operations[1].statement.start})
 check(moved.ok and WRITER.validate(moved.source,"gd").ok,"Existing statement reposition compiles")
 var bad_move := WRITER.move_statement(source,doc.operations[0],doc.methods[0],{"kind":"start"})
 check(not bad_move.ok,"Use cannot move before its Tween declaration")
 var branch := source + "\nfunc branch() -> void:\n if visible:\n  create_tween().tween_property($Actor, \"rotation\", 0.5, 0.2)\n"
 var branch_doc := MODEL.analyze(branch,"res://actor.gd",owner,sprite)
 check(branch_doc.operations[-1].conditional and branch_doc.operations[-1].start==null,"Branch timing labelled runtime")
 var registered := "extends Node2D\nvar animator := Tweenimator.new()\nfunc motion() -> void:\n var named := animator.create(&\"intro\", self)\n named.tween_property($Actor, \"rotation\", 1.0, 0.2)\n var existing := animator.get_tween(&\"intro\")\n existing.tween_interval(0.3)\n"
 var registry_doc := MODEL.analyze(registered,"res://actor.gd",owner,sprite)
 check(registry_doc.operations[0].verified and registry_doc.operations[0].start==0.0,"Manager-created native Tween recognized")
 check(registry_doc.operations[1].verified and is_equal_approx(registry_doc.operations[1].start,0.2),"Local registry lookup retains known sequence timing")
 var spoof := MODEL.analyze("extends Node2D\nfunc unrelated():\n var something = Object.new()\n something.tween_property($Actor, \"rotation\", 1.0, 0.2)\n", "res://spoof.gd", owner,sprite)
 check(not spoof.operations[0].verified,"Unknown receiver cannot be visually rewritten")
 for side in ["before", "after"]:
  var occupied: Dictionary = doc.methods[0].statements[1]
  var inserted := WRITER.insert_property(source,doc.methods[0],{"kind":side,"start":occupied.start},sprite,"rotation",{"mode":"constant","value":0.5},duration,interval,"own")
  check(inserted.ok and WRITER.validate(inserted.source,"gd").ok,"Occupied-line insertion compiles: " + side)
  check(str(inserted.source).count(str(occupied.text))==1,"Occupied statement is preserved exactly once: " + side)
  var original_offset: int = str(inserted.source).find(str(occupied.text))
  var added_offset: int = str(inserted.source).find('tweenimation_step.tween_property')
  check(added_offset < original_offset if side=="before" else added_offset > original_offset,"Insertion pushes existing code in the chosen direction: " + side)
 var stale := WRITER.patch_arguments(source + "#changed", doc.operations[0], {"duration":"1.0"})
 check(not stale.ok,"Stale source rejected")
 var helper_edit := WRITER.patch_arguments(source,doc.operations[4],{"interval":"0.5"})
 check(helper_edit.ok and WRITER.validate(helper_edit.source,"gd").ok,"Optional helper args filled correctly")
 var csharp := """using Godot;
public partial class Actor : Node2D {
 private Sprite2D actor => GetNode<Sprite2D>("Actor");
 public void Animate(float seconds) {
  var tween = CreateTween();
  tween.TweenProperty(actor, "position", new Vector2(40, 0), 0.5f);
  tween.TweenInterval(0.2f);
  tween.TweenProperty(actor, "rotation", 1.0f, seconds);
 }
}
"""
 var cs := MODEL.analyze(csharp,"res://Actor.cs",owner,sprite)
 check(cs.methods.size()==1 and cs.operations.size()==3,"C# methods/calls indexed")
 check(cs.operations[0].relevant and is_equal_approx(cs.operations[1].start,0.5),"C# aliases and schedule resolved")
 var cs_insert := WRITER.insert_property(csharp,cs.methods[0],{"kind":"end"},sprite,"position",relative,duration,interval)
 check(cs_insert.ok and ".AsVector2() + new Godot.Vector2" in cs_insert.source,"C# typed dynamic position generated")
 for probe in [Node2D.new(), Node3D.new(), Control.new()]:
  root.add_child(probe)
  var base: String = "extends " + probe.get_class() + "\nfunc animate() -> void:\n pass\n"
  var probe_doc := MODEL.analyze(base,"res://probe.gd",probe,probe)
  var offset: Variant = Vector3(1,0,0) if probe is Node3D else Vector2(40,0)
  var generated := WRITER.insert_property(base,probe_doc.methods[0],{"kind":"end"},probe,"position",{"mode":"relative","value":offset},duration,{"mode":"constant","value":0.0})
  var script := GDScript.new()
  script.source_code = generated.source
  check(script.reload()==OK,"Generated " + probe.get_class() + " source compiles")
  probe.set_script(script)
  var zero: Variant = Vector3.ZERO if probe is Node3D else Vector2.ZERO
  probe.set("position",zero)
  probe.call("animate")
  get_processed_tweens()[-1].custom_step(1.0)
  check(probe.get("position")==offset,"Relative " + probe.get_class() + " offset executes")
  probe.call("animate")
  get_processed_tweens()[-1].custom_step(1.0)
  check(probe.get("position")==offset*2,"Relative " + probe.get_class() + " offset reevaluates current position")
  probe.free()
 # Named generation must compile, register the live Tween, and preserve following code.
 var named_base := "extends Node2D\nvar animations := Tweenimator.new()\nfunc animate() -> void:\n pass\n"
 var named_doc := MODEL.analyze(named_base,"res://named.gd",owner,owner)
 for instance in ["", "animations"]:
  var named := WRITER.insert_property(named_base,named_doc.methods[0],{"kind":"before","start":named_doc.methods[0].statements[0].start},owner,"position",relative,duration,interval,"own",{"instance":instance,"name":"intro"})
  check(named.ok and '.store(&"intro", ' in named.source and '.move_by(' in named.source,"Named Tween uses selected registry")
  var named_script := GDScript.new()
  named_script.source_code = named.source
  check(named_script.reload()==OK,"Named Tween source compiles")
  check(named.source.find(".move_by(") < named.source.find("pass"),"Insertion pushes existing statement below")
 var global_named := WRITER.insert_property(named_base,named_doc.methods[0],{"kind":"before","start":named_doc.methods[0].statements[0].start},owner,"position",relative,duration,interval,"own",{"instance":"","scope":"global","name":"shared_intro"})
 check(global_named.ok,"Script registry generated")
 var global_script := GDScript.new()
 global_script.source_code = global_named.source
 check(global_script.reload()==OK,"Script registry source compiles")
 check(global_named.source.find("var tweenimator := Tweenimator.new()") < global_named.source.find("func animate"),"Registry lives outside method")
 check(global_named.global_lines==2 and global_named.global_length>0,"Preview tracks class field insertion")
 for helper_case in [["position",Vector2(20,0),"move_to"],["scale",Vector2.ONE,"scale_to"],["rotation",0.5,"rotate_to"],["rotation_degrees",90.0,"rotate_degrees"],["modulate:a",0.5,"fade_to"],["position:x",20.0,"custom"]]:
  var generated_helper_edit := WRITER.insert_property(named_base,named_doc.methods[0],{"kind":"before","start":named_doc.methods[0].statements[0].start},owner,helper_case[0],{"mode":"constant","value":helper_case[1]},duration,interval,"own",{"instance":"animations","name":"effect"})
  var helper_script := GDScript.new()
  helper_script.source_code = generated_helper_edit.source
  check(helper_script.reload()==OK,"Generated helper compiles: " + str(helper_case[2]))
  check(("." + str(helper_case[2]) + "(") in generated_helper_edit.source and not "tween_property(" in generated_helper_edit.source,"Dedicated helper used: " + str(helper_case[2]))
  var mapped := MODEL.analyze(generated_helper_edit.source,"res://named.gd",owner,owner)
  check(not mapped.operations.is_empty(),"Generated helper remains visible in source timeline")
 var last_native := WRITER.previous_tween(source, doc.methods[0], int(doc.methods[0].end))
 check(last_native.get("statement",-1)==doc.operations[3].statement.start,"Default placement follows last Tween operation, not declaration")
 var inline_base := "extends Node2D\nvar animations := Tweenimator.new()\nfunc animate() -> void:\n animations.store(&\"first\", animations.move_by(self, Vector2(10,0), 0.2))\n pass\n"
 var inline_doc := MODEL.analyze(inline_base,"res://inline.gd",owner,owner)
 var predecessor_info := WRITER.previous_tween(inline_base,inline_doc.methods[0],inline_base.length())
 check(predecessor_info.get("expression", "")=='animations.get_tween(&"first")',"Inline stored Tween detected as predecessor")
 var stored_next := WRITER.insert_property(inline_base,inline_doc.methods[0],{"kind":"end"},owner,"position",relative,duration,interval,"auto",{"instance":"animations","name":"second","store":true})
 check(stored_next.ok and WRITER.validate(stored_next.source,"gd").ok,"Inline stored successor compiles")
 check('animations.store(&"second", animations.on_tween(&"first").move_by(' in stored_next.source,"Named successor uses a single registry call")
 var inline_lines := WRITER.source_highlight_lines(inline_base,inline_doc.operations[0])
 check(1 in inline_lines and 3 in inline_lines,"Source preview highlights global Tweenimator and selected inline call")
 check(WRITER.source_highlight_lines(inline_base+"# unsaved edit",inline_doc.operations[0]).is_empty(),"Stale source ranges are not highlighted")
 var call_lines := WRITER.source_call_highlight_lines(inline_base, inline_doc.operations[0])
 check(3 in call_lines and not 1 in call_lines, "Selected call highlight excludes the global Tweenimator context")
 check(WRITER.source_call_highlight_lines(inline_base+"# changed",inline_doc.operations[0]).is_empty(), "Stale call ranges are not highlighted")
 var draft_map := WRITER.source_draft_lines("head\ncontext\ncall\ntail", "# inserted\nhead\ncontext\ncall edited\ntail")
 check(draft_map.mapping.get(1) == 2 and draft_map.mapping.get(3) == 4, "Draft insertion preserves shifted unchanged context")
 check(0 in draft_map.changed and 3 in draft_map.changed and not 2 in draft_map.changed, "Only inserted and edited lines receive draft coloring")
 var undo_map := WRITER.source_draft_lines(inline_base, inline_base)
 check(undo_map.changed.is_empty() and undo_map.mapping.get(3) == 3, "Undo restores saved call highlighting")
 var deletion_map := WRITER.source_draft_lines("head\nremoved\ncall\ntail", "head\ncall\ntail")
 check(deletion_map.mapping.get(2) == 1 and deletion_map.changed.is_empty(), "Deleting a line preserves following unchanged call")
 var variable_base := "extends Node2D\nvar animations := Tweenimator.new()\nfunc animate() -> void:\n var intro := 1\n pass\n"
 var variable_doc := MODEL.analyze(variable_base,"res://variables.gd",owner,owner)
 var local_next := WRITER.insert_property(variable_base,variable_doc.methods[0],{"kind":"end"},owner,"position",relative,duration,interval,"own",{"instance":"animations","name":"intro","store":false})
 check(local_next.ok and "var intro_2 := animations.move_by(" in local_next.source,"Local variable gets unique name")
 check(not '.store(&"intro"' in local_next.source and WRITER.validate(local_next.source,"gd").ok,"Local mode does not store or duplicate identifiers")
 var unnamed := WRITER.insert_property(named_base,named_doc.methods[0],{"kind":"start"},owner,"position",relative,duration,interval,"own",{"instance":"animations","name":""})
 check(not unnamed.ok,"Empty registry name rejected")
 for ready_source in ["extends Control\nfunc _ready() -> void:\n pass\n", "extends Control\r\nfunc _ready():\r\n\tpass\r\n"]:
  var existing_ready := WRITER.ensure_ready_method(ready_source,"gd")
  check(existing_ready.ok and existing_ready.existing and existing_ready.source==ready_source,"Existing ready method is never duplicated")
 var new_entry := WRITER.ensure_ready_method("extends Control\n","gd")
 check(new_entry.ok and new_entry.source.count("func _ready(")==1,"Empty script gets exactly one ready method")
 var second_entry := WRITER.ensure_ready_method(new_entry.source,"gd")
 check(second_entry.ok and second_entry.source==new_entry.source,"Repeated entry creation is idempotent")
 var runtime_manager := Tweenimator.new(owner)
 owner.position = Vector2.ZERO
 var first_effect := runtime_manager.move_to(owner,Vector2(10,0),0.5)
 var next_effect := runtime_manager.on_tween(first_effect).move_to(owner,Vector2(20,0),0.5,0.2)
 check(first_effect==next_effect and first_effect.is_valid(),"Connected helper uses same live Tween without cancellation")
 first_effect.custom_step(0.5)
 check(owner.position.is_equal_approx(Vector2(10,0)),"First effect finishes before connected helper")
 first_effect.custom_step(0.5)
 check(owner.position.is_equal_approx(Vector2(20,0)),"Connected helper finishes second")
 first_effect.custom_step(0.3)
 for predecessor in ["var earlier := create_tween()\n earlier.tween_interval(0.2)", "var earlier := animations.move_to(self, Vector2(10,0), 0.2)"]:
  var join_base: String = "extends Node2D\nvar animations := Tweenimator.new()\nfunc animate() -> void:\n " + predecessor + "\n pass\n"
  var join_doc := MODEL.analyze(join_base,"res://join.gd",owner,owner)
  var joined := WRITER.insert_property(join_base,join_doc.methods[0],{"kind":"end"},owner,"position",relative,duration,interval,"auto",{"instance":"animations","name":"joined"})
  check(joined.ok and ".on_tween(earlier).move_by(" in joined.source,"Join native and helper predecessors")
  check(WRITER.validate(joined.source,"gd").ok,"Connected generated helper compiles")
 var node_info = preload("res://addons/tween_animation/editor/scene_node_info.gd")
 check(node_info.path_in_scene(owner,owner)=="Scene root","Scene root never exposes editor ancestry")
 check(node_info.path_in_scene(sprite,owner)=="Actor","Child path is relative to edited scene")
 check(node_info.path_in_scene(root,owner)=="","Nodes outside edited scene do not leak paths")
 var visual_fields = preload("res://addons/tween_animation/editor/source_value_field.gd")
 var offset_hint := visual_fields.parameter_visual("offset","position","move_by")
 var duration_hint := visual_fields.parameter_visual("duration","position","move_by")
 var wait_hint := visual_fields.parameter_visual("interval","position","move_by")
 check(offset_hint.icon!=duration_hint.icon and duration_hint.icon!=wait_hint.icon,"Offset, duration and wait have distinct semantic icons")
 check(wait_hint.title=="Wait after" and "hold after" in wait_hint.help,"Interval describes waiting after effect")
 check("degrees" in visual_fields.parameter_visual("degrees","rotation_degrees","rotate_degrees").help,"Rotation parameter explains correct unit")
 check(WRITER.tween_display_name(inline_base,inline_doc.operations[0])=="first","Inline store displays dictionary key")
 check(WRITER.tween_display_name(source,doc.operations[0])=="tween","Native operation displays variable name")
 var legacy_names := "extends Node2D\nvar animator := Tweenimator.new()\nfunc animate() -> void:\n var slide := animator.move_by(self, Vector2(10,0), 0.4)\n animator.store(&\"intro\", slide)\n"
 var legacy_doc := MODEL.analyze(legacy_names,"res://legacy.gd",owner,owner)
 check(WRITER.tween_display_name(legacy_names,legacy_doc.operations[0])=="intro","Two-line store displays registry key")
 var step_probe := SpinBox.new()
 step_probe.allow_greater=true
 step_probe.allow_lesser=true
 step_probe.step=0.001
 step_probe.custom_arrow_step=1.0
 step_probe.custom_arrow_round=false
 step_probe.value=101.0
 step_probe.value+=step_probe.custom_arrow_step
 check(is_equal_approx(step_probe.value,102.0),"Whole-unit arrow increment")
 step_probe.value=101.125
 check(is_equal_approx(step_probe.value,101.125),"Decimal values retain precision")
 step_probe.free()
 check(is_equal_approx(visual_fields.arrow_increment("duration","position",1.4),0.1),"Short durations step in tenths")
 check(is_equal_approx(visual_fields.arrow_increment("offset","position",101.0),1.0),"Large movement steps by whole units")
 check(is_equal_approx(visual_fields.arrow_increment("interval","",0.0),0.1),"Zero wait starts with decimal increments")
 check(is_equal_approx(visual_fields.arrow_increment("alpha","modulate:a",0.5),0.05),"Opacity uses fine increments")
 check(is_equal_approx(visual_fields.arrow_increment("loops","",2.0,true),1.0),"Integer parameters keep integer increments")
 var rename_base := """extends Node2D
var animator := Tweenimator.new()
var other := Tweenimator.new()
func animate() -> void:
 animator.store(&"intro", animator.move_by(self, Vector2(5,0), 0.4))
 # intro stays in this comment
 print("intro")
 other.store(&"intro", other.fade_to(self, 0.5, 0.4))
func control() -> void:
 animator.pause(&"intro")
 animator.get_tween(&"intro").play()
 var found = animator.tweens[&"intro"]
 other.pause(&"intro")
"""
 var rename_doc := MODEL.analyze(rename_base,"res://rename.gd",owner,owner)
 var renamed := WRITER.rename_identity(rename_base,rename_doc.operations[0],"entrance")
 check(renamed.ok and WRITER.validate(renamed.source,"gd").ok,"Registry rename compiles")
 check('animator.store(&"entrance"' in renamed.source and 'animator.pause(&"entrance")' in renamed.source and 'animator.get_tween(&"entrance")' in renamed.source and 'animator.tweens[&"entrance"]' in renamed.source,"Registry rename updates store, playback, lookup and dictionary accesses")
 check('other.pause(&"intro")' in renamed.source and 'print("intro")' in renamed.source and "# intro stays" in renamed.source,"Registry rename preserves other instances and unrelated text")
 var duplicate := WRITER.insert_property(inline_base,inline_doc.methods[0],{"kind":"end"},owner,"position",relative,duration,interval,"own",{"instance":"animations","name":"first","store":true})
 check(not duplicate.ok,"Duplicate registry key rejected before generation")
 var renamed_var := WRITER.rename_identity(source,doc.operations[0],"travel")
 check(renamed_var.ok and "var travel := create_tween()" in renamed_var.source and "travel.parallel()" in renamed_var.source,"Variable rename updates declaration and uses")
 check(WRITER.validate(renamed_var.source,"gd").ok,"Renamed local source compiles")
 check(not WRITER.rename_identity(source,doc.operations[0],"actor").ok,"Variable rename rejects in-scope collision")
 var key_collision_source := rename_base + "\nfunc another() -> void:\n animator.pause(&\"taken\")\n"
 var collision_doc := MODEL.analyze(key_collision_source,"res://rename.gd",owner,owner)
 check(not WRITER.rename_identity(key_collision_source,collision_doc.operations[0],"taken").ok,"Registry rename rejects referenced key collision")
 var documentation_data = preload("res://addons/tween_animation/editor/documentation_data.gd")
 var public_method_pattern := RegEx.new()
 public_method_pattern.compile("(?m)^func ([A-Za-z_][A-Za-z_0-9]*)\\(")
 var runtime_script: Script = preload("res://addons/tween_animation/src/tweenimator.gd")
 var public_count := 0
 for matched in public_method_pattern.search_all(runtime_script.source_code):
  var method_name := matched.get_string(1)
  if method_name.begins_with("_") and method_name!="_init":
   continue
  var key := "new" if method_name=="_init" else method_name
  public_count+=1
  check(documentation_data.ITEMS.has(key),"Public method has documentation: " + key)
  if documentation_data.ITEMS.has(key):
   var entry: Dictionary = documentation_data.ITEMS[key]
   check(not str(entry.summary).is_empty() and not str(entry.code).is_empty() and not str(entry.csharp).is_empty(),"Public method has explanation and both code examples: " + key)
 print("DOCUMENTED_PUBLIC_METHODS=",public_count)
 check(documentation_data.ITEMS.on_tween.params.has("tween"),"on_tween parameter documented")
 var named_sequence := owner.create_tween()
 named_sequence.tween_interval(0.2)
 runtime_manager.store(&"named_sequence",named_sequence)
 var named_adapter := runtime_manager.on_tween(&"named_sequence")
 check(named_adapter!=null,"on_tween accepts a named registry key")
 check(named_adapter.move_to(owner,Vector2(30,0),0.1)==named_sequence,"Named adapter returns same registered Tween")
 named_sequence.custom_step(0.4)
 check(owner.position.is_equal_approx(Vector2(30,0)),"Key-resolved adapter executes appended movement")
 var rename_connected := rename_base.replace('animator.pause(&"intro")','animator.on_tween(&"intro").fade_to(self,0.0,0.2)')
 var rename_connected_doc := MODEL.analyze(rename_connected,"res://rename_connected.gd",owner,owner)
 var renamed_connected := WRITER.rename_identity(rename_connected,rename_connected_doc.operations[0],"arrival")
 check(renamed_connected.ok and 'on_tween(&"arrival")' in renamed_connected.source,"Key renaming includes on_tween key references")
 var syntax_cache = preload("res://addons/tween_animation/editor/source_syntax.gd")
 var cache_text := "extends Node2D\nfunc animate() -> void:\n var tween := create_tween()\n tween.tween_property(self, \"rotation\", 1.0, 0.3)\n"
 var cached_a := MODEL.analyze(cache_text,"res://cache.gd",owner,owner)
 var cached_b := MODEL.analyze(cache_text,"res://cache.gd",sprite,sprite)
 check(cached_a.operations[0].target==owner and cached_b.operations[0].target==sprite,"Syntax caching never leaks owners/targets between instances")
 var changed_cache := MODEL.analyze(cache_text.replace("1.0, 0.3","1.0, 0.8"),"res://cache.gd",owner,owner)
 check(is_equal_approx(changed_cache.operations[0].duration,0.8),"Unsaved source changes invalidate cached syntax by content")
 cached_a.methods[0].name="changed_by_caller"
 check(MODEL.analyze(cache_text,"res://cache.gd",owner,owner).methods[0].name=="animate","Callers cannot mutate cached method templates")
 for index in 12:
  syntax_cache.mask("# cache eviction " + str(index))
 check(syntax_cache._syntax_cache.size()<=syntax_cache.CACHE_LIMIT,"Syntax cache is bounded")
 var dormant_workspace = preload("res://addons/tween_animation/editor/code_timeline.gd").new()
 dormant_workspace.set_node(owner,false)
 check(dormant_workspace.selected_node==owner and dormant_workspace._scan_pending,"Deferred selection updates target without building or scanning UI")
 dormant_workspace.refresh_if_needed()
 check(dormant_workspace._scan_pending,"Invisible workspace leaves scans pending")
 dormant_workspace.free()
 check(MODEL._number([{"text":"Vector2.ZERO"}],0,0.0)==null,"Non-numeric constants are runtime timing, not float conversion errors")
 check(MODEL._number([], -1, 0.5)==0.5,"Missing numeric parameter uses fallback safely")
 var connected_source := "extends Node2D\nvar animate := Tweenimator.new()\nfunc motion() -> void:\n animate.store(&\"first\", animate.move_to(self,Vector2(10,0),0.4))\n animate.store(&\"second\", animate.on_tween(&\"first\").move_to(self,Vector2(20,0),0.6))\n"
 var connections := MODEL.analyze(connected_source,"res://connections.gd",owner,owner)
 check(connections.operations.size()==2,"Connected helper effects both indexed")
 check(connections.operations[1].connected and connections.operations[1].sequence==connections.operations[0].sequence,"Named on_tween shares preceding sequence")
 check(connections.operations[1].predecessor_id==connections.operations[0].id,"Connected helper records drawable predecessor")
 check(is_equal_approx(connections.operations[1].start,0.4) and is_equal_approx(connections.operations[1].end,1.0),"Connected helper timing follows previous effect")
 check(connections.operations[0].creation.kind=="Helper" and connections.operations[0].registry_name=="first" and connections.operations[1].registry_name=="second","Creation and registry labels preserved per call")
 var variable_connected := "extends Node2D\nvar animate := Tweenimator.new()\nfunc motion() -> void:\n var first := animate.move_to(self,Vector2(10,0),0.4)\n var adapter := animate.on_tween(first)\n var second := adapter.move_to(self,Vector2(20,0),0.6)\n"
 var adapter_doc := MODEL.analyze(variable_connected,"res://adapter.gd",owner,owner)
 check(adapter_doc.operations[1].connected and adapter_doc.operations[1].verified,"Adapter variable connection recognized and editable")
 check(is_equal_approx(adapter_doc.operations[1].start,0.4),"Adapter variable retains sequence timing")
 check(doc.operations[1].relationship=="Parallel" and doc.operations[1].predecessor_id==doc.operations[0].id,"Parallel relationship recorded")
 check(doc.operations[0].creation.kind=="Factory" and doc.operations[0].creation.line>0,"Native factory origin recorded")
 var unknown_connection := "extends Node2D\nvar animate := Tweenimator.new()\nfunc motion() -> void:\n animate.on_tween(&\"external\").move_to(self,Vector2(20,0),0.6)\n"
 var unknown_doc := MODEL.analyze(unknown_connection,"res://external.gd",owner,owner)
 check(unknown_doc.operations[0].connected and unknown_doc.operations[0].start==null,"Unknown predecessor stays runtime-dependent")
 var timeline_script = preload("res://addons/tween_animation/editor/code_timeline.gd")
 var bar_rect: Rect2 = timeline_script.effect_rect(51.0,210.0,120.0)
 check(is_equal_approx(bar_rect.position.y-47.0,7.0) and is_equal_approx(109.0-bar_rect.end.y,7.0),"Tween bar has equal seven-pixel lane margins")
 check(is_equal_approx(bar_rect.get_center().y,78.0),"Connection endpoints align with taller bar center")
 check(timeline_script.prefer_horizontal_actions(800,220,42,2,240,140,32,2,90),"Actions share a row when it fits without making details taller")
 check(not timeline_script.prefer_horizontal_actions(350,220,42,2,240,140,32,2,90),"Actions stack at constrained widths")
 var file := FileAccess.open("res://write_test.gd",FileAccess.WRITE)
 file.store_string(source)
 file.close()
 var saved := WRITER.write("res://write_test.gd",source.sha256_text(),edit.source)
 check(saved.ok and FileAccess.get_file_as_string("res://write_test.gd")==edit.source,"Validated atomic write")
 var conflict := WRITER.write("res://write_test.gd",source.sha256_text(),source)
 check(not conflict.ok,"Concurrent write rejected")
 DirAccess.remove_absolute("res://write_test.gd")
 owner.free()
 print("SOURCE_CHECK_FAILURES=",failures)
 quit(failures)

