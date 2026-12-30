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

var _failures: Array[String] = []

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	root.size = Vector2i(1200, 1200)
	await _test_overlap_basics()
	await _test_overlap_precision()
	await _test_click_blocked()
	await _test_text_clipped()
	await _test_ignore_metadata()
	await _test_signals_and_paths()
	await _test_large_sibling_cap()
	await _test_scene_tree()
	await _test_runtime_logs()
	if _failures.is_empty():
		print("SceneGuard Godot core checks passed")
		quit(0)
		return
	for failure in _failures:
		printerr("FAIL: " + failure)
	quit(1)

# ---------------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------------

func _expect(condition: bool, message: String) -> void:
	if not condition:
		_failures.append(message)

func _new_scene(scene_name: String, scene_size: Vector2) -> Control:
	var scene := Control.new()
	scene.name = scene_name
	scene.size = scene_size
	root.add_child(scene)
	return scene

func _dispose(scene: Control) -> void:
	root.remove_child(scene)
	scene.free()

func _audit(scene: Node, checks: Array[String], max_issues: int = 500) -> Dictionary:
	return Core.audit(scene, "running", checks, 16, max_issues)

func _layout(scene: Node, max_issues: int = 500) -> Dictionary:
	var checks: Array[String] = ["layout"]
	return _audit(scene, checks, max_issues)

func _issues_for(result: Dictionary) -> Array:
	var issues = result.get("issues", [])
	return issues if issues is Array else []

func _count_code(result: Dictionary, code: String, path: String = "") -> int:
	var total := 0
	for issue in _issues_for(result):
		if str(issue.get("code", "")) != code:
			continue
		if path != "" and str(issue.get("path", "")) != path:
			continue
		total += 1
	return total

func _has_code(result: Dictionary, code: String) -> bool:
	return _count_code(result, code) > 0

func _find_issue(result: Dictionary, code: String, path: String = "", field: String = "", field_value: String = "") -> Dictionary:
	for issue in _issues_for(result):
		if str(issue.get("code", "")) != code:
			continue
		if path != "" and str(issue.get("path", "")) != path:
			continue
		if field != "" and str(issue.get(field, "")) != field_value:
			continue
		return issue
	return {}

func _has_issue(result: Dictionary, code: String, field: String, field_value: String) -> bool:
	for issue in _issues_for(result):
		if str(issue.get("code", "")) == code and str(issue.get(field, "")) == field_value:
			return true
	return false

func _make_button(node_name: String, position: Vector2, size: Vector2, text: String = "") -> Button:
	var button := Button.new()
	button.name = node_name
	button.text = text
	button.position = position
	button.size = size
	return button

func _make_rect(node_name: String, position: Vector2, size: Vector2, filter: int) -> ColorRect:
	var rect := ColorRect.new()
	rect.name = node_name
	rect.position = position
	rect.size = size
	rect.mouse_filter = filter
	return rect

# ---------------------------------------------------------------------------
# Overlap
# ---------------------------------------------------------------------------

func _test_overlap_basics() -> void:
	var scene := _new_scene("OverlapBasics", Vector2(200, 120))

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
	await process_frame

	var result := _layout(scene)
	var overlap := _find_issue(result, "OVERLAP", "First", "with", "Overlay")
	_expect(not overlap.is_empty(), "Expected overlapping siblings to be reported")

	overlay.add_to_group("sceneguard_ignore_overlap")
	result = _layout(scene)
	_expect(not _has_code(result, "OVERLAP"), "Expected grouped overlay to be ignored in overlap checks")

	# The group only suppresses overlap checks; other checks still include the node.
	overlay.position = Vector2(190, 10)
	result = _layout(scene)
	_expect(_has_code(result, "OVERFLOW"), "Expected overflow checks to include ignored overlays")

	_dispose(scene)
	await process_frame

func _test_overlap_precision() -> void:
	# Two interactive controls still overlap: real overlap.
	var buttons := _new_scene("OverlapButtons", Vector2(300, 120))
	buttons.add_child(_make_button("LeftButton", Vector2(20, 20), Vector2(100, 40), "Left"))
	buttons.add_child(_make_button("RightButton", Vector2(60, 20), Vector2(100, 40), "Right"))
	await process_frame
	var result := _layout(buttons)
	_expect(_count_code(result, "OVERLAP") == 1, "Expected overlapping buttons to report one OVERLAP")
	_expect(not _find_issue(result, "OVERLAP", "LeftButton", "with", "RightButton").is_empty(), "Expected OVERLAP between LeftButton and RightButton")
	_dispose(buttons)
	await process_frame

	# A non-interactive overlay that ignores the mouse is inert decoration.
	var inert := _new_scene("OverlapInert", Vector2(300, 160))
	inert.add_child(_make_button("ActionButton", Vector2(20, 20), Vector2(100, 40), "Action"))

	var drawing := Control.new()
	drawing.name = "LeverVisual"
	drawing.position = Vector2(10, 10)
	drawing.size = Vector2(160, 80)
	drawing.mouse_filter = Control.MOUSE_FILTER_IGNORE
	inert.add_child(drawing)

	# Label is MOUSE_FILTER_IGNORE by default. A TextureRect background defaults to PASS,
	# but with only the TextureRect left as a candidate there is no pair to report.
	var background := TextureRect.new()
	background.name = "Background"
	background.position = Vector2(10, 90)
	background.size = Vector2(140, 50)
	inert.add_child(background)

	var caption := Label.new()
	caption.name = "Caption"
	caption.text = "Onion"
	caption.position = Vector2(20, 100)
	inert.add_child(caption)
	await process_frame
	result = _layout(inert)
	_expect(not _has_code(result, "OVERLAP"), "Expected inert decoration not to be reported as OVERLAP")
	_expect(not _has_code(result, "CLICK_BLOCKED"), "Expected inert decoration not to block clicks")
	_dispose(inert)
	await process_frame

	# Non-interactive but mouse-blocking leaves are still overlap candidates.
	var blocking := _new_scene("OverlapBlocking", Vector2(300, 160))
	blocking.add_child(_make_rect("Back", Vector2(10, 10), Vector2(120, 60), Control.MOUSE_FILTER_STOP))
	blocking.add_child(_make_rect("Front", Vector2(60, 10), Vector2(120, 60), Control.MOUSE_FILTER_STOP))
	await process_frame
	result = _layout(blocking)
	_expect(_count_code(result, "OVERLAP") == 1, "Expected STOP-filter leaves to report OVERLAP")
	_dispose(blocking)
	await process_frame

	# A Label placed over a button is inert (IGNORE) and should not be an overlap.
	var caption_over_button := _new_scene("OverlapCaptionButton", Vector2(300, 120))
	caption_over_button.add_child(_make_button("Button", Vector2(20, 20), Vector2(120, 40), "Play"))
	var label := Label.new()
	label.name = "Hotkey"
	label.text = "Space"
	label.position = Vector2(100, 28)
	caption_over_button.add_child(label)
	await process_frame
	result = _layout(caption_over_button)
	_expect(not _has_code(result, "OVERLAP"), "Expected a default Label over a Button not to report OVERLAP")
	_dispose(caption_over_button)
	await process_frame

func _test_click_blocked() -> void:
	# A STOP overlay added later covers the button center.
	var scene := _new_scene("ClickCovered", Vector2(320, 220))
	scene.add_child(_make_button("Covered", Vector2(20, 20), Vector2(100, 40), "Hire"))

	var shade := _make_rect("Shade", Vector2(0, 0), Vector2(220, 120), Control.MOUSE_FILTER_STOP)
	scene.add_child(shade)
	await process_frame

	var result := _layout(scene)
	var blocked := _find_issue(result, "CLICK_BLOCKED", "Covered")
	_expect(not blocked.is_empty(), "Expected covered button to report CLICK_BLOCKED")
	_expect(str(blocked.get("blocked_by", "")) == "Shade", "Expected blocked_by to name the overlay")
	var point = blocked.get("point", [])
	_expect(point is Array and point.size() == 2 and int(point[0]) == 70 and int(point[1]) == 40, "Expected CLICK_BLOCKED to report the button center")

	# IGNORE overlay does not block clicks.
	shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	result = _layout(scene)
	_expect(not _has_code(result, "CLICK_BLOCKED"), "Expected an IGNORE overlay not to block clicks")

	# PASS overlay still absorbs the click as the topmost sibling control.
	shade.mouse_filter = Control.MOUSE_FILTER_PASS
	result = _layout(scene)
	_expect(not _find_issue(result, "CLICK_BLOCKED", "Covered").is_empty(), "Expected a PASS overlay above a sibling button to block clicks")

	# Hidden overlay does not block clicks.
	shade.visible = false
	result = _layout(scene)
	_expect(not _has_code(result, "CLICK_BLOCKED"), "Expected a hidden overlay not to block clicks")
	shade.visible = true
	shade.mouse_filter = Control.MOUSE_FILTER_STOP

	# If the blocker is ignored for CLICK_BLOCKED, the finding is suppressed.
	shade.set_meta("sceneguard_ignore", "click_blocked")
	result = _layout(scene)
	_expect(not _has_code(result, "CLICK_BLOCKED"), "Expected blocked_by metadata to suppress CLICK_BLOCKED")
	shade.remove_meta("sceneguard_ignore")

	# The target can ignore CLICK_BLOCKED itself.
	scene.get_node("Covered").set_meta("sceneguard_ignore", ["CLICK_BLOCKED"])
	result = _layout(scene)
	_expect(not _has_code(result, "CLICK_BLOCKED"), "Expected target metadata to suppress CLICK_BLOCKED")
	scene.get_node("Covered").remove_meta("sceneguard_ignore")
	_dispose(scene)
	await process_frame

	# An underlay added first (lower draw order) does not block the button drawn on top.
	var stacked := _new_scene("ClickUnderlay", Vector2(320, 220))
	stacked.add_child(_make_rect("Backdrop", Vector2(0, 0), Vector2(220, 120), Control.MOUSE_FILTER_STOP))
	stacked.add_child(_make_button("OnTop", Vector2(20, 20), Vector2(100, 40), "Play"))
	await process_frame
	result = _layout(stacked)
	_expect(not _has_code(result, "CLICK_BLOCKED"), "Expected a lower sibling under a button not to block clicks")
	_expect(_has_code(result, "OVERLAP"), "Expected the underlay pair to still report OVERLAP")
	_dispose(stacked)
	await process_frame

	# z_index changes draw order even when the overlay is earlier in tree order.
	var zscene := _new_scene("ClickZOrder", Vector2(320, 220))
	var zoverlay := _make_rect("ZOverlay", Vector2(0, 0), Vector2(220, 120), Control.MOUSE_FILTER_STOP)
	zoverlay.z_index = 1
	zscene.add_child(zoverlay)
	zscene.add_child(_make_button("ZTarget", Vector2(20, 20), Vector2(100, 40), "Play"))
	await process_frame
	result = _layout(zscene)
	var zblocked := _find_issue(result, "CLICK_BLOCKED", "ZTarget")
	_expect(not zblocked.is_empty() and str(zblocked.get("blocked_by", "")) == "ZOverlay", "Expected higher z_index overlay to block clicks")
	zoverlay.z_index = -1
	result = _layout(zscene)
	_expect(not _has_code(result, "CLICK_BLOCKED"), "Expected lower z_index overlay not to block clicks")
	_dispose(zscene)
	await process_frame

	# A STOP child inside a button stops the click before it reaches the button.
	var nested := _new_scene("ClickChild", Vector2(320, 220))
	var host := _make_button("HostButton", Vector2(20, 20), Vector2(100, 40), "Host")
	var stop_child := _make_rect("StopChild", Vector2(0, 0), Vector2(70, 40), Control.MOUSE_FILTER_STOP)
	host.add_child(stop_child)
	nested.add_child(host)
	var pass_host := _make_button("PassButton", Vector2(20, 80), Vector2(100, 40), "Pass")
	var pass_child := _make_rect("PassChild", Vector2(0, 0), Vector2(70, 40), Control.MOUSE_FILTER_PASS)
	pass_host.add_child(pass_child)
	nested.add_child(pass_host)
	await process_frame
	result = _layout(nested)
	var host_issue := _find_issue(result, "CLICK_BLOCKED", "HostButton")
	_expect(not host_issue.is_empty() and str(host_issue.get("blocked_by", "")) == "HostButton/StopChild", "Expected STOP child to block its parent button")
	_expect(_find_issue(result, "CLICK_BLOCKED", "PassButton").is_empty(), "Expected PASS child not to block its parent button")
	_dispose(nested)
	await process_frame

	# Disabled buttons are not targets.
	var disabled_scene := _new_scene("ClickDisabled", Vector2(320, 220))
	var disabled := _make_button("DisabledButton", Vector2(20, 20), Vector2(100, 40), "Nope")
	disabled.disabled = true
	disabled_scene.add_child(disabled)
	disabled_scene.add_child(_make_rect("Cover", Vector2(0, 0), Vector2(220, 120), Control.MOUSE_FILTER_STOP))
	await process_frame
	result = _layout(disabled_scene)
	_expect(not _has_code(result, "CLICK_BLOCKED"), "Expected disabled buttons to be skipped")
	_dispose(disabled_scene)
	await process_frame

	# Controls clipped out by a clip_contents ancestor do not block or get blocked.
	var clip_scene := _new_scene("ClickClip", Vector2(320, 220))
	var clipped_target_host := Control.new()
	clipped_target_host.name = "TargetClip"
	clipped_target_host.size = Vector2(50, 50)
	clipped_target_host.clip_contents = true
	clip_scene.add_child(clipped_target_host)
	clipped_target_host.add_child(_make_button("ClippedTarget", Vector2(60, 0), Vector2(100, 40), "Clipped"))
	clipped_target_host.add_child(_make_rect("TargetCover", Vector2(60, 0), Vector2(100, 40), Control.MOUSE_FILTER_STOP))
	clip_scene.add_child(_make_button("UnclippedTarget", Vector2(20, 110), Vector2(100, 40), "Open"))

	var clipped_blocker_host := Control.new()
	clipped_blocker_host.name = "BlockerClip"
	clipped_blocker_host.size = Vector2(50, 50)
	clipped_blocker_host.clip_contents = true
	clipped_blocker_host.position = Vector2(0, 100)
	clip_scene.add_child(clipped_blocker_host)
	clipped_blocker_host.add_child(_make_rect("ClippedCover", Vector2(20, 0), Vector2(100, 40), Control.MOUSE_FILTER_STOP))
	await process_frame
	result = _layout(clip_scene)
	_expect(_find_issue(result, "CLICK_BLOCKED", "TargetClip/ClippedTarget").is_empty(), "Expected a clipped-out target not to report CLICK_BLOCKED")
	_expect(_find_issue(result, "CLICK_BLOCKED", "UnclippedTarget").is_empty(), "Expected a clipped-out cover not to block clicks")

	clipped_blocker_host.clip_contents = false
	result = _layout(clip_scene)
	var unclipped_issue := _find_issue(result, "CLICK_BLOCKED", "UnclippedTarget")
	_expect(not unclipped_issue.is_empty() and str(unclipped_issue.get("blocked_by", "")) == "BlockerClip/ClippedCover", "Expected an unclipped cover to block clicks")
	_dispose(clip_scene)
	await process_frame

	# CanvasLayer draw order wins over tree order.
	var layer_scene := _new_scene("ClickCanvasLayer", Vector2(320, 220))
	var overlay_layer := CanvasLayer.new()
	overlay_layer.name = "OverlayLayer"
	overlay_layer.layer = 1
	layer_scene.add_child(overlay_layer)
	overlay_layer.add_child(_make_rect("LayerCover", Vector2(0, 0), Vector2(220, 120), Control.MOUSE_FILTER_STOP))
	layer_scene.add_child(_make_button("LayerTarget", Vector2(20, 20), Vector2(100, 40), "Play"))
	await process_frame
	result = _layout(layer_scene)
	var layer_issue := _find_issue(result, "CLICK_BLOCKED", "LayerTarget")
	_expect(not layer_issue.is_empty() and str(layer_issue.get("blocked_by", "")) == "OverlayLayer/LayerCover", "Expected a higher CanvasLayer to block clicks")
	overlay_layer.layer = -1
	result = _layout(layer_scene)
	_expect(not _has_code(result, "CLICK_BLOCKED"), "Expected a lower CanvasLayer not to block clicks")
	_dispose(layer_scene)
	await process_frame

# ---------------------------------------------------------------------------
# Text clipping
# ---------------------------------------------------------------------------

func _test_text_clipped() -> void:
	var scene := _new_scene("TextClipped", Vector2(600, 400))

	var clipped_label := Label.new()
	clipped_label.name = "ClippedLabel"
	clipped_label.text = "This label is much too long for its narrow box"
	clipped_label.clip_text = true
	clipped_label.position = Vector2(10, 10)
	scene.add_child(clipped_label)
	clipped_label.size = Vector2(70, 20)

	var plain_label := Label.new()
	plain_label.name = "PlainLabel"
	plain_label.text = "This label is much too long for its narrow box"
	plain_label.position = Vector2(10, 40)
	scene.add_child(plain_label)
	plain_label.size = Vector2(70, 20)

	var ellipsis_label := Label.new()
	ellipsis_label.name = "EllipsisLabel"
	ellipsis_label.text = "This label trims with an ellipsis on purpose"
	ellipsis_label.clip_text = true
	ellipsis_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	ellipsis_label.position = Vector2(10, 70)
	scene.add_child(ellipsis_label)
	ellipsis_label.size = Vector2(70, 20)

	var wrapped_label := Label.new()
	wrapped_label.name = "WrappedClipLabel"
	wrapped_label.text = "A wrapped label with a fixed width and a height that is much too short for all its lines"
	wrapped_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	wrapped_label.clip_text = true
	wrapped_label.position = Vector2(10, 100)
	scene.add_child(wrapped_label)
	wrapped_label.size = Vector2(100, 20)

	var clipped_button := Button.new()
	clipped_button.name = "ClippedButton"
	clipped_button.text = "Hire Onion Executive Now"
	clipped_button.clip_text = true
	clipped_button.position = Vector2(10, 160)
	scene.add_child(clipped_button)
	clipped_button.size = Vector2(80, 30)

	var plain_button := Button.new()
	plain_button.name = "PlainButton"
	plain_button.text = "Hire Onion Executive Now"
	plain_button.position = Vector2(10, 200)
	scene.add_child(plain_button)

	var rich_clipped := RichTextLabel.new()
	rich_clipped.name = "RichClipped"
	rich_clipped.text = "Line one\nLine two\nLine three\nLine four\nLine five\nLine six"
	rich_clipped.position = Vector2(250, 10)
	scene.add_child(rich_clipped)
	rich_clipped.size = Vector2(120, 40)
	rich_clipped.scroll_active = false

	var rich_scroll := RichTextLabel.new()
	rich_scroll.name = "RichScroll"
	rich_scroll.text = "Line one\nLine two\nLine three\nLine four\nLine five\nLine six"
	rich_scroll.position = Vector2(250, 60)
	scene.add_child(rich_scroll)
	rich_scroll.size = Vector2(120, 40)
	rich_scroll.scroll_active = true

	var rich_fit := RichTextLabel.new()
	rich_fit.name = "RichFit"
	rich_fit.text = "Line one\nLine two\nLine three\nLine four\nLine five\nLine six"
	rich_fit.position = Vector2(250, 110)
	scene.add_child(rich_fit)
	rich_fit.scroll_active = false
	rich_fit.fit_content = true

	var rich_wide := RichTextLabel.new()
	rich_wide.name = "RichWide"
	rich_wide.text = "This is one very long line that should be much wider than the control"
	rich_wide.autowrap_mode = TextServer.AUTOWRAP_OFF
	rich_wide.scroll_active = false
	rich_wide.position = Vector2(250, 230)
	scene.add_child(rich_wide)
	rich_wide.size = Vector2(120, 100)

	var rich_both := RichTextLabel.new()
	rich_both.name = "RichBoth"
	rich_both.text = "A very long line that is wider than the box\nA very long line that is wider than the box\nA very long line that is wider than the box\nA very long line that is wider than the box"
	rich_both.autowrap_mode = TextServer.AUTOWRAP_OFF
	rich_both.scroll_active = false
	rich_both.position = Vector2(400, 230)
	scene.add_child(rich_both)
	rich_both.size = Vector2(120, 40)

	# Buttons depend on stylebox margins being counted once, not doubled.
	var fit_button := Button.new()
	fit_button.name = "MarginButton"
	fit_button.text = "Hire Onion"
	fit_button.clip_text = true
	fit_button.position = Vector2(10, 250)
	scene.add_child(fit_button)
	fit_button.size = Vector2(200, 60)
	await process_frame
	var fit_font := fit_button.get_theme_font("font")
	var fit_font_size := fit_button.get_theme_font_size("font_size")
	var fit_text_w := fit_font.get_string_size(fit_button.text, HORIZONTAL_ALIGNMENT_LEFT, -1, fit_font_size).x
	var fit_margin_x := 0.0
	for style_name in ["normal", "pressed", "hover", "focus", "disabled"]:
		var style := fit_button.get_theme_stylebox(style_name)
		if style != null:
			fit_margin_x = maxf(fit_margin_x, style.get_margin(SIDE_LEFT) + style.get_margin(SIDE_RIGHT))
	fit_button.size = Vector2(ceil(fit_text_w + fit_margin_x) + 10.0, 60)

	await process_frame
	var result := _layout(scene, 500)

	var label_issue := _find_issue(result, "TEXT_CLIPPED", "ClippedLabel")
	_expect(not label_issue.is_empty(), "Expected clip_text Label with long text to report TEXT_CLIPPED")
	_expect(str(label_issue.get("axes", "")) == "x", "Expected clipped Label to report axes x")
	var label_content = label_issue.get("content", [])
	_expect(label_content is Array and label_content.size() == 2 and int(label_content[0]) > 70, "Expected clipped Label content width above its rect")
	_expect(_find_issue(result, "TEXT_CLIPPED", "PlainLabel").is_empty(), "Expected Label without clip_text not to report TEXT_CLIPPED")
	_expect(_find_issue(result, "TEXT_CLIPPED", "EllipsisLabel").is_empty(), "Expected intentional ellipsis trimming not to report TEXT_CLIPPED")

	var wrap_issue := _find_issue(result, "TEXT_CLIPPED", "WrappedClipLabel")
	_expect(not wrap_issue.is_empty(), "Expected wrapped clip_text Label with too little height to report TEXT_CLIPPED")
	_expect(str(wrap_issue.get("axes", "")) == "y", "Expected wrapped Label to report axes y")
	var wrap_content = wrap_issue.get("content", [])
	_expect(wrap_content is Array and wrap_content.size() == 2 and int(wrap_content[1]) > 20, "Expected wrapped Label content height above its rect")

	var button_issue := _find_issue(result, "TEXT_CLIPPED", "ClippedButton")
	_expect(not button_issue.is_empty(), "Expected clip_text Button with long text to report TEXT_CLIPPED")
	_expect(str(button_issue.get("axes", "")) == "x", "Expected clipped Button to report axes x")
	_expect(_find_issue(result, "TEXT_CLIPPED", "PlainButton").is_empty(), "Expected Button without clip_text not to report TEXT_CLIPPED")
	_expect(_find_issue(result, "TEXT_CLIPPED", "MarginButton").is_empty(), "Expected Button sized to its text plus stylebox margins not to report TEXT_CLIPPED")
	fit_button.size = Vector2(floor(fit_text_w + fit_margin_x) - 2.0, 60)
	result = _layout(scene, 500)
	_expect(not _find_issue(result, "TEXT_CLIPPED", "MarginButton").is_empty(), "Expected Button narrower than its text plus margins to report TEXT_CLIPPED")

	var rich_issue := _find_issue(result, "TEXT_CLIPPED", "RichClipped")
	_expect(not rich_issue.is_empty(), "Expected non-scrolling RichTextLabel with hidden lines to report TEXT_CLIPPED")
	_expect(str(rich_issue.get("axes", "")) == "y", "Expected RichClipped to report axes y")
	_expect(_find_issue(result, "TEXT_CLIPPED", "RichScroll").is_empty(), "Expected scrolling RichTextLabel not to report TEXT_CLIPPED")
	_expect(_find_issue(result, "TEXT_CLIPPED", "RichFit").is_empty(), "Expected fit_content RichTextLabel not to report TEXT_CLIPPED")
	var wide_issue := _find_issue(result, "TEXT_CLIPPED", "RichWide")
	_expect(not wide_issue.is_empty() and str(wide_issue.get("axes", "")) == "x", "Expected non-wrapping wide RichTextLabel to report axes x")
	var both_issue := _find_issue(result, "TEXT_CLIPPED", "RichBoth")
	_expect(not both_issue.is_empty() and str(both_issue.get("axes", "")) == "xy", "Expected wide and tall RichTextLabel overflow to report axes xy")

	_dispose(scene)
	await process_frame

# ---------------------------------------------------------------------------
# Ignore metadata
# ---------------------------------------------------------------------------

func _test_ignore_metadata() -> void:
	var scene := _new_scene("IgnoreMetadata", Vector2(200, 100))

	# NEG_SIZE + OVERFLOW on the same node; ignore only NEG_SIZE.
	var corner := Control.new()
	corner.name = "Corner"
	corner.position = Vector2(250, 0)
	corner.size = Vector2(0, 0)
	corner.set_meta("sceneguard_ignore", "neg_size")
	scene.add_child(corner)
	await process_frame
	var result := _layout(scene)
	_expect(not _has_code(result, "NEG_SIZE"), "Expected lowercase metadata value to ignore NEG_SIZE")
	_expect(_has_code(result, "OVERFLOW"), "Expected metadata ignore for NEG_SIZE to leave OVERFLOW intact")

	corner.set_meta("sceneguard_ignore", ["NEG_SIZE", "OVERFLOW"])
	result = _layout(scene)
	_expect(not _has_code(result, "NEG_SIZE") and not _has_code(result, "OVERFLOW"), "Expected array metadata to ignore both codes")

	# Ignoring one participant suppresses the OVERLAP pair but not a CLICK_BLOCKED finding.
	var pair_scene := _new_scene("IgnorePair", Vector2(300, 120))
	var left := _make_button("LeftButton", Vector2(20, 20), Vector2(100, 40), "Left")
	var right := _make_button("RightButton", Vector2(60, 20), Vector2(100, 40), "Right")
	right.set_meta("sceneguard_ignore", "overlap")
	pair_scene.add_child(left)
	pair_scene.add_child(right)
	await process_frame
	result = _layout(pair_scene)
	_expect(not _has_code(result, "OVERLAP"), "Expected metadata on either participant to suppress OVERLAP")
	_expect(_count_code(result, "CLICK_BLOCKED", "LeftButton") == 1, "Expected OVERLAP metadata to leave CLICK_BLOCKED intact")

	right.set_meta("sceneguard_ignore", ["overlap", "click_blocked"])
	result = _layout(pair_scene)
	_expect(not _has_code(result, "OVERLAP"), "Expected metadata to keep suppressing OVERLAP")
	_expect(not _has_code(result, "CLICK_BLOCKED"), "Expected metadata on the blocker to suppress CLICK_BLOCKED")
	_dispose(pair_scene)

	# Ignore metadata on path and signal findings.
	var probe_scene := _new_scene("IgnoreChecks", Vector2(200, 100))
	var path_probe := PathProbe.new()
	path_probe.name = "PathProbe"
	path_probe.set_meta("sceneguard_ignore", ["BAD_NODE_PATH"])
	probe_scene.add_child(path_probe)
	await process_frame
	var path_checks: Array[String] = ["paths"]
	result = _audit(probe_scene, path_checks)
	_expect(not _has_code(result, "BAD_NODE_PATH"), "Expected metadata to ignore BAD_NODE_PATH")
	_dispose(probe_scene)

	var signal_scene := _new_scene("IgnoreSignals", Vector2(200, 100))
	var sender := SignalProbe.new()
	sender.name = "Sender"
	sender.set_meta("sceneguard_ignore", "sig_missing_method")
	var receiver := SignalReceiver.new()
	receiver.name = "Receiver"
	signal_scene.add_child(sender)
	signal_scene.add_child(receiver)
	sender.connect("changed", Callable(receiver, "missing_method"))
	await process_frame
	var signal_checks: Array[String] = ["signals"]
	result = _audit(signal_scene, signal_checks)
	_expect(not _has_code(result, "SIG_MISSING_METHOD"), "Expected metadata to ignore SIG_MISSING_METHOD")
	_dispose(signal_scene)
	await process_frame

func _test_signals_and_paths() -> void:
	var scene := _new_scene("SignalsPaths", Vector2(200, 120))

	var probe := PathProbe.new()
	probe.name = "PathProbe"
	var exists := Node.new()
	exists.name = "Exists"
	probe.add_child(exists)
	scene.add_child(probe)

	var sender := SignalProbe.new()
	sender.name = "Sender"
	var receiver := SignalReceiver.new()
	receiver.name = "Receiver"
	scene.add_child(sender)
	scene.add_child(receiver)
	sender.connect("changed", Callable(receiver, "missing_method"))
	sender.connect("changed", Callable(receiver, "handle_changed"))
	await process_frame

	var path_checks: Array[String] = ["paths"]
	var result := _audit(scene, path_checks)
	_expect(_has_issue(result, "BAD_NODE_PATH", "prop", "broken_path"), "Expected missing NodePath to be reported")
	_expect(not _has_issue(result, "BAD_NODE_PATH", "prop", "valid_path"), "Expected valid NodePath to pass")

	var signal_checks: Array[String] = ["signals"]
	result = _audit(scene, signal_checks)
	_expect(_has_issue(result, "SIG_MISSING_METHOD", "method", "missing_method"), "Expected missing signal method to be reported")
	_expect(not _has_issue(result, "SIG_MISSING_METHOD", "method", "handle_changed"), "Expected valid signal method to pass")

	_dispose(scene)
	await process_frame

func _test_large_sibling_cap() -> void:
	var scene := _new_scene("LargeSiblings", Vector2(1100, 1000))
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
	await process_frame
	var result := _layout(many, 500)
	_expect(bool(result.get("stats", {}).get("truncated", false)), "Expected large overlap scans to report truncation")
	_expect(not _has_code(result, "OVERLAP"), "Expected spaced siblings not to overlap")
	_dispose(scene)
	await process_frame

# ---------------------------------------------------------------------------
# Scene tree and runtime logs
# ---------------------------------------------------------------------------

func _test_scene_tree() -> void:
	var scene := _new_scene("TreeProbe", Vector2(300, 200))
	var box := Control.new()
	box.name = "Box"
	box.position = Vector2(10, 20)
	box.size = Vector2(120, 80)
	scene.add_child(box)
	var label := Label.new()
	label.name = "Title"
	label.text = "Hello"
	label.size = Vector2(80, 24)
	box.add_child(label)
	var hidden := Control.new()
	hidden.name = "Hidden"
	hidden.visible = false
	hidden.size = Vector2(10, 10)
	box.add_child(hidden)
	var timer := Timer.new()
	timer.name = "Ticker"
	box.add_child(timer)
	await process_frame

	var tree := Core.build_tree(scene, "running", 8, 100)
	_expect(str(tree.get("root", "")) == "/root/TreeProbe", "Expected tree root to use the absolute path, got %s" % str(tree.get("root", "")))
	_expect(str(tree.get("source", "")) == "running", "Expected tree source to be running")
	var nodes: Array = tree.get("nodes", [])
	_expect(nodes.size() == 5, "Expected 5 tree nodes, got %d" % nodes.size())
	_expect(int(tree.get("stats", {}).get("returned", -1)) == 5, "Expected tree stats.returned to be 5")
	_expect(tree.get("stats", {}).get("truncated", true) == false, "Expected full tree not to be truncated")
	var by_path := {}
	for entry in nodes:
		by_path[str(entry.get("path", ""))] = entry
	_expect(by_path.has("TreeProbe"), "Expected root node path TreeProbe")
	_expect(str(by_path.get("TreeProbe", {}).get("class", "")) == "Control", "Expected root class Control")
	_expect(int(by_path.get("TreeProbe", {}).get("depth", -1)) == 0, "Expected root depth 0")
	_expect(by_path.get("TreeProbe", {}).get("visible", false) == true, "Expected root visible true")
	var box_entry: Dictionary = by_path.get("Box", {})
	_expect(str(box_entry.get("class", "")) == "Control", "Expected Box class Control")
	_expect(int(box_entry.get("depth", -1)) == 1, "Expected Box depth 1")
	var label_entry: Dictionary = by_path.get("Box/Title", {})
	_expect(str(label_entry.get("class", "")) == "Label", "Expected Title class Label")
	_expect(int(label_entry.get("depth", -1)) == 2, "Expected Title depth 2")
	var hidden_entry: Dictionary = by_path.get("Box/Hidden", {})
	_expect(hidden_entry.get("visible", true) == false, "Expected hidden Control visible false")
	var timer_entry: Dictionary = by_path.get("Box/Ticker", {})
	_expect(not timer_entry.has("visible"), "Expected non-CanvasItem node to omit visible")
	_expect(not timer_entry.has("script"), "Expected plain node to omit script")

	var shallow := Core.build_tree(scene, "running", 1, 100)
	var shallow_paths: Array[String] = []
	for entry in shallow.get("nodes", []):
		shallow_paths.append(str(entry.get("path", "")))
	_expect(shallow_paths == ["TreeProbe", "Box"], "Expected depth 1 tree to include the root and direct child only, got %s" % str(shallow_paths))
	_expect(shallow.get("stats", {}).get("truncated", true) == false, "Expected depth limit alone not to set truncated")

	var capped := Core.build_tree(scene, "running", 8, 3)
	_expect(capped.get("nodes", []).size() == 3, "Expected max_nodes to cap the tree at 3 nodes")
	_expect(capped.get("stats", {}).get("truncated", false) == true, "Expected tree cut by max_nodes to report truncated")
	var exact := Core.build_tree(scene, "running", 8, 5)
	_expect(exact.get("stats", {}).get("truncated", true) == false, "Expected exact node count not to report truncated")

	var order_scene := _new_scene("OrderProbe", Vector2(200, 200))
	var branch := Control.new()
	branch.name = "Branch"
	order_scene.add_child(branch)
	var deep := Control.new()
	deep.name = "Deep"
	branch.add_child(deep)
	var leaf := Control.new()
	leaf.name = "Leaf"
	deep.add_child(leaf)
	var sibling := Control.new()
	sibling.name = "Sibling"
	order_scene.add_child(sibling)
	await process_frame
	var bfs := Core.build_tree(order_scene, "running", 8, 100)
	var bfs_paths: Array[String] = []
	for entry in bfs.get("nodes", []):
		bfs_paths.append(str(entry.get("path", "")))
	_expect(bfs_paths == ["OrderProbe", "Branch", "Sibling", "Branch/Deep", "Branch/Deep/Leaf"], "Expected breadth-first node order, got %s" % str(bfs_paths))
	var bfs_capped := Core.build_tree(order_scene, "running", 8, 3)
	var capped_paths: Array[String] = []
	for entry in bfs_capped.get("nodes", []):
		capped_paths.append(str(entry.get("path", "")))
	_expect(capped_paths == ["OrderProbe", "Branch", "Sibling"], "Expected capped breadth-first tree to keep the top levels first, got %s" % str(capped_paths))
	_expect(bfs_capped.get("stats", {}).get("truncated", false) == true, "Expected capped breadth-first tree to report truncated")
	_dispose(order_scene)
	await process_frame

	var parsed := Core.parse_tree_request({"type": "get_scene_tree", "id": "t1"})
	_expect(parsed.get("ok", false) == true, "Expected parse_tree_request to accept get_scene_tree")
	_expect(str(parsed.get("root", "")) == "scene", "Expected tree default root scene")
	_expect(int(parsed.get("depth", -1)) == 8, "Expected tree default depth 8")
	_expect(int(parsed.get("max_nodes", -1)) == 200, "Expected tree default max_nodes 200")
	var clamped := Core.parse_tree_request({"type": "get_scene_tree", "id": "t2", "depth": 999, "max_nodes": -5})
	_expect(int(clamped.get("depth", -1)) == 64, "Expected tree depth clamped to 64")
	_expect(int(clamped.get("max_nodes", -1)) == 1, "Expected tree max_nodes clamped to 1")
	var rejected := Core.parse_tree_request({"type": "audit_scene", "id": "t3"})
	_expect(rejected.get("ok", true) == false, "Expected parse_tree_request to reject audit_scene")
	var msg := Core.tree_success_result("t4", tree)
	_expect(str(msg.get("type", "")) == "scene_tree_result", "Expected tree success result type")
	var err := Core.error_result("t5", "BAD_ROOT", "missing", "scene_tree_result")
	_expect(str(err.get("type", "")) == "scene_tree_result", "Expected tree error result type override")
	_expect(str(err.get("error", {}).get("code", "")) == "BAD_ROOT", "Expected tree error result code")
	_dispose(scene)
	await process_frame

func _test_runtime_logs() -> void:
	var parsed := Core.parse_logs_request({"type": "get_runtime_logs", "id": "l1"})
	_expect(parsed.get("ok", false) == true, "Expected parse_logs_request to accept get_runtime_logs")
	_expect(int(parsed.get("limit", -1)) == 50, "Expected logs default limit 50")
	var clamped := Core.parse_logs_request({"type": "get_runtime_logs", "id": "l2", "limit": 999})
	_expect(int(clamped.get("limit", -1)) == 100, "Expected logs limit clamped to 100")
	var rejected := Core.parse_logs_request({"type": "audit_scene", "id": "l3"})
	_expect(rejected.get("ok", true) == false, "Expected parse_logs_request to reject audit_scene")

	var unsupported := Core.logs_result(false, [], 0, 0, 0, "needs 4.5")
	_expect(unsupported.get("supported", true) == false, "Expected unsupported logs result")
	_expect(str(unsupported.get("reason", "")) == "needs 4.5", "Expected unsupported logs reason")
	_expect(unsupported.get("stats", {}).get("returned", -1) == 0, "Expected unsupported logs returned 0")
	_expect(unsupported.get("stats", {}).get("capacity", -1) == 0, "Expected unsupported logs capacity 0")

	var supported := Core.logs_result(true, [{"level": "error", "message": "boom"}], 4, 2, 200)
	_expect(supported.get("supported", false) == true, "Expected supported logs result")
	_expect(not supported.has("reason"), "Expected supported logs result to omit reason")
	_expect(supported.get("stats", {}).get("returned", -1) == 1, "Expected logs returned to match entries")
	_expect(supported.get("stats", {}).get("dropped", -1) == 2, "Expected logs dropped count")
	_expect(supported.get("stats", {}).get("capacity", -1) == 200, "Expected logs capacity")

	var msg := Core.logs_success_result("l4", supported)
	_expect(str(msg.get("type", "")) == "runtime_logs_result", "Expected logs success result type")
	var err := Core.error_result("l5", "BAD_ROOT", "missing", "runtime_logs_result")
	_expect(str(err.get("type", "")) == "runtime_logs_result", "Expected logs error result type override")

	var has_logger := ClassDB.class_exists("Logger") and OS.has_method("add_logger")
	var bridge = load("res://addons/sceneguard/runtime_bridge.gd").new()
	bridge._setup_logs()
	var bridge_logs: Dictionary = bridge._logs_result(10)
	if has_logger:
		_expect(bridge_logs.get("supported", false) == true, "Expected runtime log capture to start on Godot 4.5+")
		push_warning("sceneguard logger wiring probe")
		var wired: Dictionary = bridge._logs_result(10)
		var wired_found := false
		for candidate in wired.get("entries", []):
			if str(candidate.get("message", "")) == "sceneguard logger wiring probe":
				wired_found = true
				_expect(str(candidate.get("level", "")) == "warning", "Expected wired push_warning level warning")
		_expect(wired_found, "Expected OS.add_logger to receive a real push_warning call")
		bridge._log_collector._log_error("fn", "res://x.gd", 12, "code text", "rationale text", false, 1, [])
		var with_log: Dictionary = bridge._logs_result(10)
		var entries: Array = with_log.get("entries", [])
		_expect(entries.size() >= 1, "Expected runtime logs capture to return the logged warning")
		if entries.size() >= 1:
			var entry: Dictionary = entries[entries.size() - 1]
			_expect(str(entry.get("level", "")) == "warning", "Expected warning level")
			_expect(str(entry.get("message", "")) == "rationale text", "Expected rationale as message")
			_expect(str(entry.get("function", "")) == "fn", "Expected log function")
			_expect(str(entry.get("file", "")) == "res://x.gd", "Expected log file")
			_expect(int(entry.get("line", -1)) == 12, "Expected log line")
	else:
		_expect(bridge_logs.get("supported", true) == false, "Expected runtime log capture to be unsupported before Godot 4.5")
		_expect(str(bridge_logs.get("reason", "")).contains("Godot 4.5"), "Expected unsupported reason to mention Godot 4.5")
		_expect(str(bridge_logs.get("reason", "")).contains(str(int(Engine.get_version_info().get("minor", 0)))), "Expected unsupported reason to include the connected minor version")
	bridge._exit_tree()
	bridge.free()

	if has_logger:
		var collector = load("res://addons/sceneguard/runtime_logs.gd").new()
		_expect(collector.capacity() == 200, "Expected runtime log buffer capacity 200")
		collector._log_error("fn", "res://a.gd", 4, "code only", "", false, 0, [])
		collector._log_error("", "", 0, "", "", false, 2, [])
		collector._log_error("f", "res://b.gd", 3, "x", "warning text", false, 1, [])
		collector._log_error("f", "res://shader.gd", 9, "shader broke", "", false, 3, [])
		collector._log_error("fn\nname", "res://f\tile.gd", 0, "bad\u0001text\nnext", "", false, 0, [])
		var snap: Dictionary = collector.snapshot(10)
		var entries: Array = snap.get("entries", [])
		_expect(int(snap.get("buffered", -1)) == 5, "Expected five buffered entries")
		_expect(entries.size() == 5, "Expected snapshot to return five entries")
		_expect(str(entries[0].get("message", "")) == "code only", "Expected code used when rationale is empty")
		_expect(str(entries[1].get("message", "")) == "Unknown error", "Expected fallback message for an empty error")
		_expect(str(entries[1].get("level", "")) == "script", "Expected script level for type 2")
		_expect(str(entries[2].get("level", "")) == "warning", "Expected warning level for type 1")
		_expect(str(entries[3].get("level", "")) == "shader", "Expected shader level for type 3")
		_expect(str(entries[4].get("message", "")) == "badtext\nnext", "Expected control characters stripped except newline")
		_expect(str(entries[4].get("function", "")) == "fnname", "Expected control characters stripped from log function")
		_expect(str(entries[4].get("file", "")) == "res://file.gd", "Expected control characters stripped from log file")
		var limited: Dictionary = collector.snapshot(2)
		var limited_entries: Array = limited.get("entries", [])
		_expect(limited_entries.size() == 2, "Expected snapshot limit 2")
		_expect(str(limited_entries[0].get("level", "")) == "shader", "Expected snapshot entries oldest first")
		_expect(str(limited_entries[1].get("message", "")) == "badtext\nnext", "Expected latest entry last")
		var long_text := "x".repeat(1500)
		collector._log_error("f", "", 0, long_text, "", false, 0, [])
		var clipped: Dictionary = collector.snapshot(1)
		var clipped_msg := str(clipped.get("entries", [])[0].get("message", ""))
		_expect(clipped_msg.length() == 1000, "Expected long message clipped to 1000 chars, got %d" % clipped_msg.length())
		_expect(clipped_msg.ends_with("..."), "Expected clipped message to end with ellipsis")
		for i in range(205):
			collector._log_error("f", "", 0, "entry %d" % i, "", false, 0, [])
		var after: Dictionary = collector.snapshot(5)
		_expect(int(after.get("buffered", -1)) == 200, "Expected ring buffer to keep 200 entries")
		_expect(int(after.get("dropped", -1)) == 11, "Expected dropped count to track overflow, got %d" % int(after.get("dropped", -1)))
		var last_entries: Array = after.get("entries", [])
		_expect(str(last_entries[last_entries.size() - 1].get("message", "")) == "entry 204", "Expected newest entry last")
		collector = null
	else:
		_expect(not ClassDB.class_exists("Logger"), "Expected Logger class to be absent before Godot 4.5")
