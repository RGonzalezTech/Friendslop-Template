extends Node

func _ready() -> void:
	var args: PackedStringArray = OS.get_cmdline_user_args()
	if args.size() < 2:
		printerr("Usage: godot --path . res://tools/screenshot_tool.tscn -- <scene_path> <output.png>")
		get_tree().quit(1)
		return

	var scene_path: String = args[0]
	var output_path: String = args[1]

	var packed: PackedScene = load(scene_path)
	if not packed:
		printerr("ERROR: Failed to load scene: ", scene_path)
		get_tree().quit(1)
		return

	var instance := packed.instantiate()
	get_tree().root.add_child.call_deferred(instance)

	# Wait for the deferred add to complete, then for frames to render
	await get_tree().process_frame
	await get_tree().process_frame

	# Popup/Window nodes need explicit show/popup to render
	if instance is Popup:
		instance.popup_centered()
	elif instance is Window:
		instance.show()
	await get_tree().process_frame

	# Remove the LoadingOverlay so it doesn't cover the scene.
	# It lives inside a CanvasLayer at layer 100, created by SceneManager autoload.
	_remove_loading_overlay(get_tree().root)

	for _i in range(4):
		await get_tree().process_frame

	var img: Image = get_viewport().get_texture().get_image()
	if img.is_empty():
		printerr("ERROR: Viewport image is empty.")
		get_tree().quit(1)
		return

	var full_path: String = ProjectSettings.globalize_path(output_path) if output_path.is_relative_path() else output_path
	var err: Error = img.save_png(full_path)
	if err != OK:
		printerr("ERROR: save_png failed: ", err)
		get_tree().quit(1)
		return

	print("Saved %d x %d screenshot to %s" % [img.get_width(), img.get_height(), full_path])
	get_tree().quit(0)


## Find and REMOVE LoadingOverlay nodes from the tree synchronously.
func _remove_loading_overlay(node: Node) -> void:
	for child in node.get_children():
		if child is LoadingOverlay:
			node.remove_child(child)
			child.queue_free()
		else:
			_remove_loading_overlay(child)
