extends SceneTree

const Core = preload("res://addons/sceneguard/sceneguard_core.gd")

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	var scene := Control.new()
	scene.name = "TestScene"
	scene.size = Vector2(200, 120)
	root.add_child(scene)

	var first := Control.new()
	first.name = "First"
	first.position = Vector2(10, 10)
	first.size = Vector2(80, 40)
	scene.add_child(first)

	var overlay := Control.new()
	overlay.name = "Overlay"
	overlay.position = Vector2(50, 10)
	overlay.size = Vector2(80, 40)
	scene.add_child(overlay)

	var result: Dictionary = Core.audit(scene, "running", ["layout"], 16, 100)
	assert(_has_code(result, "OVERLAP"), "Expected overlapping siblings to be reported")

	overlay.add_to_group("sceneguard_ignore_overlap")
	result = Core.audit(scene, "running", ["layout"], 16, 100)
	assert(not _has_code(result, "OVERLAP"), "Expected grouped overlay to be ignored")

	# The group only suppresses overlap checks; other checks still include the node.
	overlay.position = Vector2(190, 10)
	result = Core.audit(scene, "running", ["layout"], 16, 100)
	assert(_has_code(result, "OVERFLOW"), "Expected overflow checks to include ignored overlays")

	print("SceneGuard Godot core checks passed")
	quit(0)

func _has_code(result: Dictionary, code: String) -> bool:
	for issue in result.get("issues", []):
		if issue.get("code") == code:
			return true
	return false
