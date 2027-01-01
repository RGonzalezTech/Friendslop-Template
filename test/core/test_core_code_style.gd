extends GutTest

## Loads every script in `scripts/`, so the warnings that `project.godot` turns into
## errors there fail the suite, even in a script no other test loads.

const CORE_DIR: String = "res://scripts"


func test_every_core_script_compiles() -> void:
	var paths: Array[String] = _find_scripts(CORE_DIR)
	assert_gt(paths.size(), 0, "No scripts found in %s" % CORE_DIR)

	for path: String in paths:
		var script: GDScript = load(path) as GDScript
		assert_true(
			script != null and script.can_instantiate(),
			"%s does not compile. The errors above name the line." % path
		)

	# Only compile results count here. Loading a script also loads its scenes, and those
	# print errors of their own when their images are not imported (no Git LFS).
	for error: GutTrackedError in get_errors():
		if error.is_engine_error():
			error.handled = true


func _find_scripts(dir: String) -> Array[String]:
	var found: Array[String] = []
	for file: String in DirAccess.get_files_at(dir):
		if file.get_extension() == "gd":
			found.append(dir.path_join(file))
	for sub_dir: String in DirAccess.get_directories_at(dir):
		found.append_array(_find_scripts(dir.path_join(sub_dir)))
	return found
