extends RefCounted

const VERSION := "0.5.0"
const PORT := 6550
const HOST := "127.0.0.1"
const RECONNECT_SEC := 1.0
const MAX_OVERLAP_PAIRS := 100000

const VALID_CHECKS := ["layout", "signals", "paths"]
const IGNORE_OVERLAP_GROUP := "sceneguard_ignore_overlap"

static func make_hello(role: String) -> Dictionary:
	return {
		"type": "hello",
		"plugin": "sceneguard",
		"version": VERSION,
		"godot": Engine.get_version_info().get("string", str(Engine.get_version_info())),
		"project": project_name(),
		"role": role,
	}

static func project_name() -> String:
	var name_value = ProjectSettings.get_setting("application/config/name", "")
	if typeof(name_value) == TYPE_STRING and str(name_value).strip_edges() != "":
		return str(name_value)
	var path := ProjectSettings.globalize_path("res://")
	var file := path.get_file()
	return file if file != "" else "godot-project"

static func parse_request(msg: Dictionary) -> Dictionary:
	if str(msg.get("type", "")) != "audit_scene":
		return {"ok": false}
	var id := str(msg.get("id", ""))
	if id == "":
		return {"ok": false}
	return {
		"ok": true,
		"id": id,
		"root": str(msg.get("root", "scene")),
		"checks": normalize_checks(msg.get("checks", VALID_CHECKS)),
		"depth": clampi(int(msg.get("depth", 16)), 0, 64),
		"max_issues": clampi(int(msg.get("max_issues", 100)), 1, 500),
	}

static func parse_tree_request(msg: Dictionary) -> Dictionary:
	if str(msg.get("type", "")) != "get_scene_tree":
		return {"ok": false}
	var id := str(msg.get("id", ""))
	if id == "":
		return {"ok": false}
	return {
		"ok": true,
		"id": id,
		"root": str(msg.get("root", "scene")),
		"depth": clampi(int(msg.get("depth", 8)), 0, 64),
		"max_nodes": clampi(int(msg.get("max_nodes", 200)), 1, 1000),
	}

static func parse_logs_request(msg: Dictionary) -> Dictionary:
	if str(msg.get("type", "")) != "get_runtime_logs":
		return {"ok": false}
	var id := str(msg.get("id", ""))
	if id == "":
		return {"ok": false}
	return {
		"ok": true,
		"id": id,
		"limit": clampi(int(msg.get("limit", 50)), 1, 100),
	}

static func error_result(id: String, code: String, msg: String, result_type: String = "audit_result") -> Dictionary:
	return {
		"type": result_type,
		"id": id,
		"ok": false,
		"error": {"code": code, "msg": msg},
	}

static func success_result(id: String, result: Dictionary) -> Dictionary:
	return {
		"type": "audit_result",
		"id": id,
		"ok": true,
		"result": result,
	}

static func tree_success_result(id: String, result: Dictionary) -> Dictionary:
	return {
		"type": "scene_tree_result",
		"id": id,
		"ok": true,
		"result": result,
	}

static func logs_success_result(id: String, result: Dictionary) -> Dictionary:
	return {
		"type": "runtime_logs_result",
		"id": id,
		"ok": true,
		"result": result,
	}

static func normalize_checks(raw) -> Array[String]:
	var out: Array[String] = []
	if typeof(raw) != TYPE_ARRAY:
		return ["layout", "signals", "paths"]
	for c in raw:
		var s := str(c)
		if VALID_CHECKS.has(s) and not out.has(s):
			out.append(s)
	if out.is_empty():
		out = ["layout", "signals", "paths"]
	return out

static func audit(root: Node, source: String, checks: Array[String], depth: int, max_issues: int) -> Dictionary:
	var nodes: Array[Dictionary] = []
	_collect_nodes(root, root, 0, depth, nodes)

	var issues: Array[Dictionary] = []
	var truncated := false
	var scanned := nodes.size()

	for entry in nodes:
		if issues.size() >= max_issues:
			truncated = true
			break
		var node: Node = entry["node"]
		var rel_path: String = entry["path"]

		if checks.has("paths"):
			_check_bad_node_paths(node, rel_path, issues, max_issues)
			if issues.size() >= max_issues:
				truncated = true
				break

		if checks.has("signals"):
			_check_signals(root, source, node, rel_path, issues, max_issues)
			if issues.size() >= max_issues:
				truncated = true
				break

	if not truncated and checks.has("layout"):
		truncated = _check_layout(nodes, issues, max_issues) or truncated

	# Deterministic output: deduplicate, then stable-sort by machine-readable key.
	issues = _dedupe(issues)
	issues.sort_custom(_issue_compare)
	if issues.size() > max_issues:
		issues.resize(max_issues)
		truncated = true

	return {
		"root": _root_label(root, source),
		"source": source,
		"issues": issues,
		"stats": {
			"scanned": scanned,
			"issues": issues.size(),
			"truncated": truncated,
			"checks": checks,
		},
	}

static func _collect_nodes(root: Node, node: Node, d: int, max_depth: int, out: Array[Dictionary]) -> void:
	out.append({"node": node, "path": _rel_path(root, node), "depth": d})
	if d >= max_depth:
		return
	var children := node.get_children()
	for i in range(children.size()):
		var child = children[i]
		if child is Node:
			_collect_nodes(root, child, d + 1, max_depth, out)

static func build_tree(root: Node, source: String, depth: int, max_nodes: int) -> Dictionary:
	var tree_nodes: Array[Dictionary] = []
	var state := {"nodes": tree_nodes, "truncated": false}
	_collect_tree_nodes(root, root, 0, depth, max_nodes, state)
	var collected: Array[Dictionary] = state["nodes"]
	return {
		"root": _root_label(root, source),
		"source": source,
		"nodes": collected,
		"stats": {
			"returned": collected.size(),
			"truncated": bool(state["truncated"]),
		},
	}

static func _collect_tree_nodes(root: Node, node: Node, d: int, max_depth: int, max_nodes: int, state: Dictionary) -> void:
	var tree_nodes: Array[Dictionary] = state["nodes"]
	if tree_nodes.size() >= max_nodes:
		state["truncated"] = true
		return
	var entry := {
		"path": _rel_path(root, node),
		"class": node.get_class(),
		"depth": d,
	}
	if node is CanvasItem:
		entry["visible"] = (node as CanvasItem).is_visible_in_tree()
	var script_value = node.get_script()
	if script_value is Script:
		var script_path := (script_value as Script).resource_path
		if script_path != "":
			entry["script"] = script_path
	tree_nodes.append(entry)
	if d >= max_depth:
		return
	var children := node.get_children()
	for i in range(children.size()):
		if tree_nodes.size() >= max_nodes:
			state["truncated"] = true
			return
		var child = children[i]
		if child is Node:
			_collect_tree_nodes(root, child, d + 1, max_depth, max_nodes, state)

static func logs_result(supported: bool, entries: Array, buffered: int, dropped: int, capacity: int, reason: String = "") -> Dictionary:
	var out := {
		"supported": supported,
		"entries": entries,
		"stats": {
			"buffered": buffered,
			"returned": entries.size(),
			"dropped": dropped,
			"capacity": capacity,
		},
	}
	if not supported:
		out["reason"] = reason
	return out

static func _rel_path(root: Node, node: Node) -> String:
	if node == root:
		return str(root.name)
	if not root.is_inside_tree() or not node.is_inside_tree():
		return str(node.name)
	var root_path := str(root.get_path())
	var node_path := str(node.get_path())
	var prefix := root_path + "/"
	if node_path.begins_with(prefix):
		return node_path.substr(prefix.length())
	return str(node.name)

static func _root_label(root: Node, source: String) -> String:
	if source == "scene":
		var scene_path := str(root.scene_file_path)
		if scene_path != "":
			return scene_path
		return str(root.name)
	if root.is_inside_tree():
		return str(root.get_path())
	return str(root.name)

static func _rect_arr(r: Rect2) -> Array:
	return [
		int(round(r.position.x)),
		int(round(r.position.y)),
		int(round(r.size.x)),
		int(round(r.size.y)),
	]

static func _issue_key(issue: Dictionary) -> String:
	var parts: Array[String] = []
	for key in ["code", "path", "with", "blocked_by", "parent", "prop", "signal", "method"]:
		parts.append(str(issue.get(key, "")))
	return "|".join(parts)

static func _issue_compare(a: Dictionary, b: Dictionary) -> bool:
	return _issue_key(a) < _issue_key(b)

static func _dedupe(issues: Array[Dictionary]) -> Array[Dictionary]:
	var seen: Dictionary = {}
	var out: Array[Dictionary] = []
	for issue in issues:
		var key := _issue_key(issue)
		if seen.has(key):
			continue
		seen[key] = true
		out.append(issue)
	return out

static func _is_visible_control(node: Node) -> bool:
	return node is Control and node.is_inside_tree() and (node as Control).is_visible_in_tree()

static func _is_interactive(ctrl: Control) -> bool:
	if ctrl is BaseButton:
		return true
	return ctrl.focus_mode != Control.FOCUS_NONE

static func _is_inert_decoration(ctrl: Control) -> bool:
	# Non-interactive leaves that opt out of mouse handling (for example a Label
	# on a panel or a decorative drawing Control over a button) cannot take
	# clicks, so their overlaps with siblings are intentional layering.
	if _is_interactive(ctrl):
		return false
	return ctrl.mouse_filter == Control.MOUSE_FILTER_IGNORE

static func _is_ignored(node: Node, code: String) -> bool:
	if not node.has_meta("sceneguard_ignore"):
		return false
	var raw = node.get_meta("sceneguard_ignore")
	if raw is String:
		return str(raw).strip_edges().to_upper() == code
	if raw is Array or raw is PackedStringArray:
		for item in raw:
			if str(item).strip_edges().to_upper() == code:
				return true
	return false

static func _is_overlap_candidate(node: Node) -> bool:
	# Avoid false positives from containers/backgrounds that intentionally contain or
	# underlay other visible controls; compare only leaf-like visible controls.
	if not _is_visible_control(node):
		return false
	# Add intentional overlays to this group in the scene's Node dock to suppress
	# overlap reports involving that control without hiding other layout issues.
	if node.is_in_group(IGNORE_OVERLAP_GROUP):
		return false
	if node is Container:
		return false
	for child in node.get_children():
		if _is_visible_control(child):
			return false
	# Inert decoration (for example a Label sitting on a Panel or a custom drawn
	# overlay with mouse_filter IGNORE) is intentional layering, not a layout bug.
	if _is_inert_decoration(node as Control):
		return false
	return true

static func _check_layout(nodes: Array[Dictionary], issues: Array[Dictionary], max_issues: int) -> bool:
	for entry in nodes:
		if issues.size() >= max_issues:
			return true
		var node: Node = entry["node"]
		if not _is_visible_control(node):
			continue
		var ctrl := node as Control
		var rel: String = entry["path"]
		var rect := ctrl.get_global_rect()
		var vp := ctrl.get_viewport_rect().size

		# NEG_SIZE first; zero-area rects have awkward intersection semantics.
		if rect.size.x <= 0 or rect.size.y <= 0:
			if not _is_ignored(node, "NEG_SIZE"):
				issues.append({
					"code": "NEG_SIZE",
					"path": rel,
					"rect": _rect_arr(rect),
				})
				if issues.size() >= max_issues:
					return true

		var outside := rect.position.x + rect.size.x <= 0 or rect.position.y + rect.size.y <= 0 or rect.position.x >= vp.x or rect.position.y >= vp.y
		if outside:
			if not _is_ignored(node, "OFFSCREEN"):
				issues.append({
					"code": "OFFSCREEN",
					"path": rel,
					"rect": _rect_arr(rect),
					"vp": [int(round(vp.x)), int(round(vp.y))],
				})
				if issues.size() >= max_issues:
					return true

		var parent := ctrl.get_parent()
		if parent is Control and (parent as Control).is_visible_in_tree():
			var pctrl := parent as Control
			var prect := pctrl.get_global_rect()
			var left := int(round(prect.position.x - rect.position.x))
			var top := int(round(prect.position.y - rect.position.y))
			var right := int(round((rect.position.x + rect.size.x) - (prect.position.x + prect.size.x)))
			var bottom := int(round((rect.position.y + rect.size.y) - (prect.position.y + prect.size.y)))
			if left > 1 or top > 1 or right > 1 or bottom > 1:
				if not _is_ignored(node, "OVERFLOW"):
					issues.append({
						"code": "OVERFLOW",
						"path": rel,
						"parent": _rel_path_for_parent(entry, nodes),
						"overflow": [maxi(left, 0), maxi(top, 0), maxi(right, 0), maxi(bottom, 0)],
						"clipped": bool(pctrl.clip_contents),
						"rect": _rect_arr(rect),
						"parent_rect": _rect_arr(prect),
					})
					if issues.size() >= max_issues:
						return true

		if _check_text_clipped(ctrl, rel, issues, max_issues):
			return true

	# Pairwise sibling overlap, grouped by parent in tree order, candidates only.
	var groups: Dictionary = {}
	var group_order: Array[int] = []
	var overlap_pairs_checked := 0
	for entry in nodes:
		var node: Node = entry["node"]
		if not _is_overlap_candidate(node):
			continue
		var parent := node.get_parent()
		if parent == null:
			continue
		var key := int(parent.get_instance_id())
		if not groups.has(key):
			var arr: Array[Dictionary] = []
			groups[key] = arr
			group_order.append(key)
		var group: Array[Dictionary] = groups[key]
		group.append(entry)
		groups[key] = group

	for key in group_order:
		var group: Array[Dictionary] = groups[key]
		for i in range(group.size()):
			var a_entry: Dictionary = group[i]
			var a_node: Node = a_entry["node"]
			if not (a_node is Control):
				continue
			var a_rect := (a_node as Control).get_global_rect()
			for j in range(i + 1, group.size()):
				if issues.size() >= max_issues:
					return true
				if overlap_pairs_checked >= MAX_OVERLAP_PAIRS:
					return true
				overlap_pairs_checked += 1
				var b_entry: Dictionary = group[j]
				var b_node: Node = b_entry["node"]
				if not (b_node is Control):
					continue
				if _is_ignored(a_node, "OVERLAP") or _is_ignored(b_node, "OVERLAP"):
					continue
				var b_rect := (b_node as Control).get_global_rect()
				var inter := a_rect.intersection(b_rect)
				if inter.size.x > 1 and inter.size.y > 1:
					issues.append({
						"code": "OVERLAP",
						"path": str(a_entry["path"]),
						"with": str(b_entry["path"]),
						"a": _rect_arr(a_rect),
						"b": _rect_arr(b_rect),
						"inter": _rect_arr(inter),
					})
					if issues.size() >= max_issues:
						return true

	if _check_click_blocked(nodes, issues, max_issues):
		return true
	return false

# ---------------------------------------------------------------------------
# Text clipping
# ---------------------------------------------------------------------------

static func _label_font(label: Label) -> Font:
	if label.label_settings != null and label.label_settings.font != null:
		return label.label_settings.font
	return label.get_theme_font("font")

static func _label_font_size(label: Label) -> int:
	if label.label_settings != null:
		return label.label_settings.font_size
	return label.get_theme_font_size("font_size")

static func _style_margins(ctrl: Control, style_name: String) -> Vector2:
	var style := ctrl.get_theme_stylebox(style_name)
	if style == null:
		return Vector2.ZERO
	return Vector2(
		style.get_margin(SIDE_LEFT) + style.get_margin(SIDE_RIGHT),
		style.get_margin(SIDE_TOP) + style.get_margin(SIDE_BOTTOM),
	)

static func _max_line_width(font: Font, font_size: int, text: String) -> float:
	var max_w := 0.0
	for raw_line in text.split("\n"):
		var line := str(raw_line)
		if line == "":
			continue
		var w := font.get_string_size(line, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
		max_w = maxf(max_w, w)
	return max_w

static func _check_text_clipped(ctrl: Control, rel: String, issues: Array[Dictionary], max_issues: int) -> bool:
	if _is_ignored(ctrl, "TEXT_CLIPPED"):
		return false
	var rect := ctrl.get_global_rect()
	if rect.size.x <= 0.0 or rect.size.y <= 0.0:
		return false

	if ctrl is RichTextLabel:
		var rich := ctrl as RichTextLabel
		if rich.text == "" or rich.fit_content:
			return false
		var margins := _style_margins(rich, "normal")
		var avail_w := rect.size.x - margins.x
		var avail_h := rect.size.y - margins.y
		var content_w := float(rich.get_content_width())
		var content_h := float(rich.get_content_height())
		var clipped_x := rich.autowrap_mode == TextServer.AUTOWRAP_OFF and content_w > avail_w + 1.0
		var clipped_y := not rich.scroll_active and content_h > avail_h + 1.0
		if clipped_x or clipped_y:
			var axes := "xy" if clipped_x and clipped_y else ("x" if clipped_x else "y")
			issues.append({
				"code": "TEXT_CLIPPED",
				"path": rel,
				"rect": _rect_arr(rect),
				"content": [int(ceil(content_w + margins.x)), int(ceil(content_h + margins.y))],
				"axes": axes,
			})
			return issues.size() >= max_issues
		return false

	if ctrl is Label:
		var label := ctrl as Label
		if label.text == "" or not label.clip_text:
			return false
		if label.text_overrun_behavior != TextServer.OVERRUN_NO_TRIMMING:
			return false
		if label.max_lines_visible > 0:
			return false
		var font := _label_font(label)
		if font == null:
			return false
		var font_size := _label_font_size(label)
		var margins := _style_margins(label, "normal")
		if label.autowrap_mode != TextServer.AUTOWRAP_OFF:
			# Wrapped labels only clip vertically: text wraps to the control's
			# width, and lines past the bottom edge are cut off.
			var total_lines := label.get_line_count()
			var visible_lines := label.get_visible_line_count()
			if total_lines > visible_lines:
				var line_h := font.get_height(font_size) + float(label.get_theme_constant("line_spacing"))
				issues.append({
					"code": "TEXT_CLIPPED",
					"path": rel,
					"rect": _rect_arr(rect),
					"content": [int(ceil(maxf(rect.size.x - margins.x, 0.0))), int(ceil(total_lines * line_h + margins.y))],
					"axes": "y",
				})
				return issues.size() >= max_issues
			return false
		var text_w := _max_line_width(font, font_size, label.text)
		var avail_w := rect.size.x - margins.x
		if text_w > avail_w + 1.0:
			var content_h := maxf(float(label.get_minimum_size().y), font.get_height(font_size))
			issues.append({
				"code": "TEXT_CLIPPED",
				"path": rel,
				"rect": _rect_arr(rect),
				"content": [int(ceil(text_w + margins.x)), int(ceil(content_h + margins.y))],
				"axes": "x",
			})
			return issues.size() >= max_issues
		return false

	if ctrl is BaseButton:
		var btn := ctrl as BaseButton
		var text_value = btn.get("text")
		var text := str(text_value) if text_value != null else ""
		var clip_value = btn.get("clip_text")
		if text == "" or clip_value == null or not bool(clip_value):
			return false
		var overrun_value = btn.get("text_overrun_behavior")
		var overrun := int(overrun_value) if overrun_value != null else TextServer.OVERRUN_NO_TRIMMING
		if overrun != TextServer.OVERRUN_NO_TRIMMING:
			return false
		var font := btn.get_theme_font("font")
		if font == null:
			return false
		var font_size := btn.get_theme_font_size("font_size")
		var text_w := _max_line_width(font, font_size, text)
		var h_sep := float(btn.get_theme_constant("h_separation"))
		var icon_value = btn.get("icon")
		if icon_value is Texture2D and not (icon_value as Texture2D).get_size().is_equal_approx(Vector2.ZERO):
			text_w += (icon_value as Texture2D).get_size().x + h_sep
		# CheckBox/CheckButton and OptionButton/MenuButton reserve theme icons next
		# to the text even when the icon property is empty.
		if btn is CheckBox or btn is CheckButton:
			var check_icon := btn.get_theme_icon("checked")
			if check_icon != null:
				text_w += check_icon.get_width() + h_sep
		elif btn is OptionButton or btn is MenuButton:
			var arrow_icon := btn.get_theme_icon("arrow")
			if arrow_icon != null:
				text_w += arrow_icon.get_width() + h_sep
		var margins := Vector2.ZERO
		for style_name in ["normal", "pressed", "hover", "focus", "disabled"]:
			var m := _style_margins(btn, style_name)
			margins.x = maxf(margins.x, m.x)
			margins.y = maxf(margins.y, m.y)
		var avail_w := rect.size.x - margins.x
		if text_w > avail_w + 1.0:
			issues.append({
				"code": "TEXT_CLIPPED",
				"path": rel,
				"rect": _rect_arr(rect),
				"content": [int(ceil(text_w + margins.x)), int(ceil(float(btn.get_minimum_size().y)))],
				"axes": "x",
			})
			return issues.size() >= max_issues
		return false

	return false

# ---------------------------------------------------------------------------
# Click blocking
# ---------------------------------------------------------------------------

static func _effective_z(ctrl: Control) -> int:
	var z := 0
	var cur: Node = ctrl
	while cur is CanvasItem:
		var item := cur as CanvasItem
		z += item.z_index
		if not item.z_as_relative:
			break
		cur = cur.get_parent()
	return z

static func _canvas_layer(ctrl: Control) -> int:
	var cur := ctrl.get_parent()
	while cur != null:
		if cur is CanvasLayer:
			return (cur as CanvasLayer).layer
		cur = cur.get_parent()
	return 0

static func _draw_key(ctrl: Control, order: int) -> Array:
	return [_canvas_layer(ctrl), _effective_z(ctrl), order]

static func _draw_key_greater(a: Array, b: Array) -> bool:
	if a[0] != b[0]:
		return int(a[0]) > int(b[0])
	if a[1] != b[1]:
		return int(a[1]) > int(b[1])
	return int(a[2]) > int(b[2])

static func _point_clipped(ctrl: Control, point: Vector2, root: Node) -> bool:
	var cur: Node = ctrl
	while cur != null:
		if cur is Control and (cur as Control).clip_contents:
			if not (cur as Control).get_global_rect().has_point(point):
				return true
		if cur == root:
			break
		cur = cur.get_parent()
	return false

static func _check_click_blocked(nodes: Array[Dictionary], issues: Array[Dictionary], max_issues: int) -> bool:
	if not nodes.is_empty() and (nodes[0]["node"] as Node).is_inside_tree():
		var root_node: Node = nodes[0]["node"]
		var root_vp = root_node.get_viewport()
		if root_vp != null:
			# Collect visible controls in draw order, within the same viewport.
			var candidates: Array[Dictionary] = []
			var order := 0
			for entry in nodes:
				var node: Node = entry["node"]
				if not _is_visible_control(node):
					order += 1
					continue
				var ctrl := node as Control
				if ctrl.get_viewport() != root_vp:
					order += 1
					continue
				var rect := ctrl.get_global_rect()
				if rect.size.x <= 0.0 or rect.size.y <= 0.0:
					order += 1
					continue
				candidates.append({
					"node": ctrl,
					"path": str(entry["path"]),
					"rect": rect,
					"key": _draw_key(ctrl, order),
					"entry": entry,
				})
				order += 1
			# Topmost first: hit testing must stop at the front-most control.
			candidates.sort_custom(func(a, b): return _draw_key_greater(a["key"], b["key"]))

			# Walk targets from top to bottom; the final sort makes output order stable.
			for target_entry in candidates:
				if issues.size() >= max_issues:
					return true
				var target: Control = target_entry["node"]
				if not _is_interactive(target):
					continue
				if target.mouse_filter == Control.MOUSE_FILTER_IGNORE:
					continue
				if target is BaseButton and (target as BaseButton).disabled:
					continue
				if _is_ignored(target, "CLICK_BLOCKED"):
					continue
				var target_rect: Rect2 = target_entry["rect"]
				var point := target_rect.get_center()
				if _point_clipped(target, point, root_node):
					continue

				var top: Dictionary = {}
				for cand in candidates:
					var cand_ctrl: Control = cand["node"]
					if cand_ctrl.mouse_filter == Control.MOUSE_FILTER_IGNORE:
						continue
					if not (cand["rect"] as Rect2).has_point(point):
						continue
					if _point_clipped(cand_ctrl, point, root_node):
						continue
					top = cand
					break
				if top.is_empty():
					continue
				var top_node: Control = top["node"]
				if top_node == target:
					continue
				var blocker: Control = top_node
				if target.is_ancestor_of(top_node):
					# A descendant on top only blocks if a STOP node stops the click
					# before it bubbles back up to the target.
					var cur: Node = top_node
					var stopped := false
					while cur != null and cur != target:
						if cur is Control and (cur as Control).mouse_filter == Control.MOUSE_FILTER_STOP:
							stopped = true
							break
						cur = cur.get_parent()
					if not stopped:
						continue
					blocker = cur as Control
				elif top_node.is_ancestor_of(target):
					continue
				if _is_ignored(blocker, "CLICK_BLOCKED"):
					continue
				issues.append({
					"code": "CLICK_BLOCKED",
					"path": str(target_entry["path"]),
					"blocked_by": str(_path_for_node(nodes, blocker)),
					"point": [int(round(point.x)), int(round(point.y))],
				})
	return false

static func _path_for_node(nodes: Array[Dictionary], target: Node) -> String:
	for e in nodes:
		if e["node"] == target:
			return str(e["path"])
	return str(target.name)

static func _rel_path_for_parent(entry: Dictionary, nodes: Array[Dictionary]) -> String:
	var parent := (entry["node"] as Node).get_parent()
	if parent == null:
		return ""
	for e in nodes:
		if e["node"] == parent:
			return str(e["path"])
	return str(parent.name)

static func _check_signals(root: Node, source: String, node: Node, rel_path: String, issues: Array[Dictionary], max_issues: int) -> void:
	for sig in node.get_signal_list():
		if issues.size() >= max_issues:
			return
		var sig_name := str(sig.get("name", ""))
		if sig_name == "":
			continue
		for c in node.get_signal_connection_list(sig_name):
			if issues.size() >= max_issues:
				return
			var callable: Callable = c.get("callable", Callable())
			var method_name := str(callable.get_method())
			if method_name.contains("::"):
				continue
			if callable.is_custom():
				continue
			var target_obj = callable.get_object()

			# Freed targets may be non-null invalid Object references in Godot 4.
			if target_obj == null or not is_instance_valid(target_obj):
				# Valid object-less callables (static functions etc.) are not broken targets.
				if target_obj == null and callable.is_valid():
					continue
				if not _is_ignored(node, "SIG_MISSING_TARGET"):
					issues.append({
						"code": "SIG_MISSING_TARGET",
						"path": rel_path,
						"signal": sig_name,
						"target": "<freed>",
						"method": method_name,
					})
				continue

			var target_label := ""
			var target_node: Node = null
			if target_obj is Node:
				target_node = target_obj as Node
			else:
				target_label = str(target_obj)

			# Ignore editor-only/internal connections attached outside the audited scene
			# (they otherwise flood real editor scenes with false positives).
			if target_node != null and not _signal_target_in_scope(root, source, target_node):
				continue

			if target_node != null:
				target_label = _safe_node_rel_label(node, target_node)

			var valid := false
			if target_node != null:
				valid = target_node.has_method(method_name)
			elif target_obj is Object:
				valid = (target_obj as Object).has_method(method_name)

			if (not valid or not callable.is_valid()) and not _is_ignored(node, "SIG_MISSING_METHOD"):
				issues.append({
					"code": "SIG_MISSING_METHOD",
					"path": rel_path,
					"signal": sig_name,
					"target": target_label,
					"method": method_name,
				})

static func _signal_target_in_scope(root: Node, source: String, target: Node) -> bool:
	if target == root:
		return true
	if root.is_ancestor_of(target):
		return true
	if source != "scene":
		var tree := root.get_tree()
		return tree != null and target.get_tree() == tree
	return false

static func _safe_node_rel_label(from_node: Node, target: Node) -> String:
	if not is_instance_valid(target):
		return "<invalid>"
	if from_node != null and is_instance_valid(from_node) and from_node.get_tree() == target.get_tree():
		var rel := str(from_node.get_path_to(target))
		if rel != "":
			return rel
	return str(target.name)

static func _check_bad_node_paths(node: Node, rel_path: String, issues: Array[Dictionary], max_issues: int) -> void:
	var script_usage := int(PROPERTY_USAGE_SCRIPT_VARIABLE)
	for prop in node.get_property_list():
		if issues.size() >= max_issues:
			return
		if int(prop.get("type", -1)) != TYPE_NODE_PATH:
			continue
		var pname := str(prop.get("name", ""))
		if pname == "":
			continue
		# Script-variable NodePaths are the real scene wiring checks. Built-in/internal
		# NodePath properties generate noise and are intentionally excluded.
		var usage := int(prop.get("usage", 0))
		if usage != 0 and (usage & script_usage) == 0:
			continue
		var value = node.get(pname)
		if typeof(value) != TYPE_NODE_PATH:
			continue
		var np: NodePath = value
		if np.is_empty():
			continue
		if node.get_node_or_null(np) == null and not _is_ignored(node, "BAD_NODE_PATH"):
			issues.append({
				"code": "BAD_NODE_PATH",
				"path": rel_path,
				"prop": pname,
				"value": str(np),
			})
