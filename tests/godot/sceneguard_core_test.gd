extends SceneTree

const Core = preload("res://addons/sceneguard/sceneguard_core.gd")

class PathProbe extends Node:
	var broken_path: NodePath = NodePath("Missing")
	var valid_path: NodePath = NodePath("Exists")

class SignalProbe extends Node:
	signal changed

class SignalReceiver extends Node:
	func handle_changed() -> void:
		pass

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	root.size = Vector2i(1200, 1200)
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

	var probe := PathProbe.new()
	probe.name = "PathProbe"
	var exists := Node.new()
	exists.name = "Exists"
	probe.add_child(exists)
	scene.add_child(probe)
	result = Core.audit(scene, "running", ["paths"], 16, 100)
	assert(_has_issue(result, "BAD_NODE_PATH", "broken_path"), "Expected missing NodePath to be reported")
	assert(not _has_issue(result, "BAD_NODE_PATH", "valid_path"), "Expected valid NodePath to pass")

	var sender := SignalProbe.new()
	sender.name = "Sender"
	var receiver := SignalReceiver.new()
	receiver.name = "Receiver"
	scene.add_child(sender)
	scene.add_child(receiver)
	sender.connect("changed", Callable(receiver, "missing_method"))
	sender.connect("changed", Callable(receiver, "handle_changed"))
	result = Core.audit(scene, "running", ["signals"], 16, 100)
	assert(_has_issue(result, "SIG_MISSING_METHOD", "missing_method"), "Expected missing signal method to be reported")
	assert(not _has_issue(result, "SIG_MISSING_METHOD", "handle_changed"), "Expected valid signal method to pass")

	var many := Control.new()
	many.name = "ManySiblings"
	many.size = Vector2(1100, 1000)
	scene.add_child(many)
	for i in range(450):
		var child := Control.new()
		child.name = "Item%d" % i
		child.position = Vector2((i % 30) * 20, floori(i / 30.0) * 20)
		child.size = Vector2(10, 10)
		many.add_child(child)
	result = Core.audit(many, "running", ["layout"], 16, 500)
	assert(result.stats.truncated, "Expected large overlap scans to report truncation")
	assert(not _has_code(result, "OVERLAP"), "Expected spaced siblings not to overlap")

	print("SceneGuard Godot core checks passed")
	quit(0)

func _has_code(result: Dictionary, code: String) -> bool:
	for issue in result.get("issues", []):
		if issue.get("code") == code:
			return true
	return false

func _has_issue(result: Dictionary, code: String, field_value: String) -> bool:
	for issue in result.get("issues", []):
		if issue.get("code") == code and (issue.get("prop") == field_value or issue.get("method") == field_value):
			return true
	return false
