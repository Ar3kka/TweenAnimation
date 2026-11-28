extends SceneTree
const MODEL = preload("res://addons/tween_animation/editor/tween_source.gd")
func _initialize() -> void:
	_run.call_deferred()
func _run() -> void:
	var owner := Node2D.new()
	root.add_child(owner)
	var source := "extends Node2D\n"
	for index in 30:
		source += "func motion_%d() -> void:\n var tween := create_tween()\n tween.tween_property(self, \"position:x\", 100.0, 0.4)\n tween.tween_property(self, \"rotation\", 1.0, 0.2)\n tween.tween_interval(0.1)\n" % index
	var args := OS.get_cmdline_user_args()
	var sources: Array[String] = [source]
	var iterations := 3
	if not args.is_empty():
		sources.clear()
		_collect_sources(args[0], sources)
		iterations = 1
	var start := Time.get_ticks_usec()
	var count := 0
	for iteration in iterations:
		for text in sources:
			var document := MODEL.analyze(text,"res://benchmark.gd",owner,owner)
			count += document.operations.size()
	print("ANALYSIS_BENCHMARK_MS=", (Time.get_ticks_usec()-start)/1000.0, " OPERATIONS=",count," SCRIPTS=",sources.size())
	owner.free()
	quit(0 if not args.is_empty() or count == 270 else 1)

func _collect_sources(directory: String, sources: Array[String]) -> void:
	for file in DirAccess.get_files_at(directory):
		if file.get_extension() == "gd":
			sources.append(FileAccess.get_file_as_string(directory.path_join(file)))
	for child in DirAccess.get_directories_at(directory):
		if not child.begins_with("."):
			_collect_sources(directory.path_join(child), sources)
