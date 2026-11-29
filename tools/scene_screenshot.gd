extends SceneTree

func _init() -> void:
	var args: PackedStringArray = OS.get_cmdline_user_args()
	if args.size() != 2:
		printerr("Usage: godot --path . --rendering-driver opengl3 -s tools/scene_screenshot.gd -- <scene_path> <output.png>")
		quit(1)
		return

	var scene_path: String = args[0]
	var output_path: String = args[1]

	var scene: PackedScene = load(scene_path)
	var instance := scene.instantiate()
	var root := get_root()
	root.add_child(instance)

	# Find LoadingOverlay, call fade_out, and WAIT for the tween to finish
	await _kill_overlay(root)

	for _i in range(4):
		await RenderingServer.frame_post_draw

	var img: Image = root.get_texture().get_image()
	if img.is_empty():
		printerr("ERROR: Viewport image is empty.")
		quit(1)
		return

	var full_path: String = ProjectSettings.globalize_path(output_path) if output_path.is_relative_path() else output_path
	var err: Error = img.save_png(full_path)
	if err != OK:
		printerr("ERROR: save_png failed: ", err)
		quit(1)
		return

	print("Saved %d x %d screenshot to %s" % [img.get_width(), img.get_height(), full_path])
	quit(0)


func _kill_overlay(node: Node) -> void:
	if node is CanvasLayer and node.layer == 100:
		node.hide()
	if node is LoadingOverlay:
		await node.fade_out()
		node.hide()
		return
	for child in node.get_children():
		await _kill_overlay(child)
