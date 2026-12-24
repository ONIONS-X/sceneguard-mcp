extends RefCounted

const VERSION := "0.3.0"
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

static func error_result(id: String, code: String, msg: String) -> Dictionary:
	return {
		"type": "audit_result",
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
	for key in ["code", "path", "with", "parent", "prop", "signal", "method"]:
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
			issues.append({
				"code": "NEG_SIZE",
				"path": rel,
				"rect": _rect_arr(rect),
			})
			if issues.size() >= max_issues:
				return true

		var outside := rect.position.x + rect.size.x <= 0 or rect.position.y + rect.size.y <= 0 or rect.position.x >= vp.x or rect.position.y >= vp.y
		if outside:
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
	return false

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

			if not valid or not callable.is_valid():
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
		if node.get_node_or_null(np) == null:
			issues.append({
				"code": "BAD_NODE_PATH",
				"path": rel_path,
				"prop": pname,
				"value": str(np),
			})
