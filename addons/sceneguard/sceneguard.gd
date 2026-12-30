@tool
extends EditorPlugin

const Core = preload("res://addons/sceneguard/sceneguard_core.gd")

var _peer: WebSocketPeer = WebSocketPeer.new()
var _connected := false
var _hello_sent := false
var _reconnect_left := 0.0

func _enter_tree() -> void:
	_reconnect_left = 0.0
	_connect()

func _exit_tree() -> void:
	_close_peer()

func _process(delta: float) -> void:
	if _peer == null:
		return

	var state := _peer.get_ready_state()
	if state == WebSocketPeer.STATE_CLOSED:
		_connected = false
		_hello_sent = false
		_reconnect_left -= delta
		if _reconnect_left <= 0.0:
			_connect()
		return

	_peer.poll()
	state = _peer.get_ready_state()

	if state == WebSocketPeer.STATE_OPEN:
		if not _connected:
			_connected = true
			_hello_sent = false
		if not _hello_sent:
			_send_hello()
		_drain_packets()

func _connect() -> void:
	_close_peer(false)
	_peer = WebSocketPeer.new()
	_reconnect_left = Core.RECONNECT_SEC
	var url := "ws://%s:%d" % [Core.HOST, Core.PORT]
	var err := _peer.connect_to_url(url)
	if err != OK:
		printerr("[sceneguard] editor connect failed: %s" % str(err))
		_peer = WebSocketPeer.new()
		_connected = false
		_hello_sent = false

func _close_peer(reset_timer: bool = true) -> void:
	if _peer != null:
		var state := _peer.get_ready_state()
		if state == WebSocketPeer.STATE_OPEN or state == WebSocketPeer.STATE_CONNECTING:
			_peer.close()
		_peer = WebSocketPeer.new()
	_connected = false
	_hello_sent = false
	if reset_timer:
		_reconnect_left = Core.RECONNECT_SEC

func _send_hello() -> void:
	if _send_json(Core.make_hello("editor")):
		_hello_sent = true

func _drain_packets() -> void:
	while _peer.get_available_packet_count() > 0:
		var pkt := _peer.get_packet()
		var parsed = JSON.parse_string(pkt.get_string_from_utf8())
		if typeof(parsed) != TYPE_DICTIONARY:
			printerr("[sceneguard] editor bad request json")
			continue
		_handle_message(parsed)

func _handle_message(msg: Dictionary) -> void:
	if str(msg.get("type", "")) == "get_scene_tree":
		_handle_tree(msg)
		return
	var req := Core.parse_request(msg)
	if not bool(req.get("ok", false)):
		return
	_handle_audit(req)

func _handle_audit(req: Dictionary) -> void:
	var id: String = req["id"]
	var root_info := _resolve_root(str(req["root"]))
	if not bool(root_info.get("ok", false)):
		_send_json(Core.error_result(id, str(root_info.get("code", "BAD_ROOT")), str(root_info.get("msg", "Unable to resolve root"))))
		return

	var root: Node = root_info["node"]
	var source: String = root_info["source"]
	var checks: Array[String] = req["checks"]
	var result := Core.audit(root, source, checks, int(req["depth"]), int(req["max_issues"]))
	_send_json(Core.success_result(id, result))

func _handle_tree(msg: Dictionary) -> void:
	var req := Core.parse_tree_request(msg)
	if not bool(req.get("ok", false)):
		return
	var id: String = req["id"]
	var root_info := _resolve_root(str(req["root"]))
	if not bool(root_info.get("ok", false)):
		_send_json(Core.error_result(id, str(root_info.get("code", "BAD_ROOT")), str(root_info.get("msg", "Unable to resolve root")), "scene_tree_result"))
		return
	var result := Core.build_tree(root_info["node"], str(root_info["source"]), int(req["depth"]), int(req["max_nodes"]))
	_send_json(Core.tree_success_result(id, result))

func _send_json(obj: Dictionary) -> bool:
	if _peer == null or _peer.get_ready_state() != WebSocketPeer.STATE_OPEN:
		return false
	var err := _peer.send_text(JSON.stringify(obj))
	if err != OK:
		printerr("[sceneguard] editor send failed: %s" % str(err))
		return false
	return true

func _resolve_root(root_spec: String) -> Dictionary:
	if root_spec == "scene":
		var edited := get_editor_interface().get_edited_scene_root()
		if edited == null:
			return {"ok": false, "code": "NO_SCENE", "msg": "No edited scene open"}
		return {"ok": true, "node": edited, "source": "scene"}

	if root_spec == "running":
		return {"ok": false, "code": "BAD_ROOT", "msg": "'running' requires runtime_bridge.gd autoload and is handled by the runtime client"}

	if root_spec.begins_with("/"):
		var node := get_tree().root.get_node_or_null(NodePath(root_spec))
		if node == null:
			return {"ok": false, "code": "BAD_ROOT", "msg": "Node path not found: %s" % root_spec}
		return {"ok": true, "node": node, "source": "path"}

	var edited2 := get_editor_interface().get_edited_scene_root()
	if edited2 != null:
		var rel := edited2.get_node_or_null(NodePath(root_spec))
		if rel != null:
			return {"ok": true, "node": rel, "source": "path"}
	var abs_node := get_tree().root.get_node_or_null(NodePath(root_spec))
	if abs_node != null:
		return {"ok": true, "node": abs_node, "source": "path"}
	return {"ok": false, "code": "BAD_ROOT", "msg": "Node path not found: %s" % root_spec}
