extends SceneTree
var failures := 0
func _initialize() -> void:
	_run.call_deferred()
func _run() -> void:
	var animator := Tweenimator.new()
	for invalid in [null, 42, "intro", &"missing"]:
		if animator.on_tween(invalid) != null:
			failures += 1
	var owner := Node.new()
	root.add_child(owner)
	var killed := owner.create_tween()
	killed.tween_interval(1.0)
	animator.store(&"killed", killed)
	killed.kill()
	if animator.on_tween(&"killed") != null:
		failures += 1
	if animator.has_tween(&"killed"):
		failures += 1
	owner.free()
	print("ON_TWEEN_INVALID_FAILURES=", failures)
	quit(failures)
