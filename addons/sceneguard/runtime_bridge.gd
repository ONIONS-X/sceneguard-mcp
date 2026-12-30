extends Node

# Runtime bridge for live in-game UI audits.
# Add as an autoload named SceneGuardRuntime:
#   Project Settings -> Autoload -> Path: res://addons/sceneguard/runtime_bridge.gd

const Core = preload("res://addons/sceneguard/sceneguard_core.gd")
const LOGS_SCRIPT := "res://addons/sceneguard/runtime_logs.gd"

var _peer: WebSocketPeer = WebSocketPeer.new()
var _connected := false
var _hello_sent := false
var _reconnect_left := 0.0
var _enabled := false
var _log_collector = null

func _ready() -> void:
	# Keep answering audits while the game is paused.
	process_mode = Node.PROCESS_MODE_ALWAYS
	set_process(true)
	# Never open a local port from exported release builds unless explicitly opted in:
	# set the environment variable SCENEGUARD_ENABLE_RUNTIME=1 to enable it there.
	var opted_in := OS.get_environment("SCENEGUARD_ENABLE_RUNTIME") == "1"
	_enabled = OS.has_feature("debug") or opted_in
	if not _enabled:
		set_process(false)
		return
	_setup_logs()
	_reconnect_left = 0.0
	_connect()

func _exit_tree() -> void:
	if _log_collector != null:
		OS.call("remove_logger", _log_collector)
		_log_collector = null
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
		printerr("[sceneguard] runtime connect failed: %s" % str(err))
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
	if _send_json(Core.make_hello("runtime")):
		_hello_sent = true

func _drain_packets() -> void:
	while _peer.get_available_packet_count() > 0:
		var pkt := _peer.get_packet()
		var parsed = JSON.parse_string(pkt.get_string_from_utf8())
		if typeof(parsed) != TYPE_DICTIONARY:
			printerr("[sceneguard] runtime bad request json")
			continue
		_handle_message(parsed)

func _handle_message(msg: Dictionary) -> void:
	var msg_type := str(msg.get("type", ""))
	if msg_type == "get_runtime_logs":
		_handle_logs(msg)
		return
	if msg_type == "get_scene_tree":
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

func _handle_logs(msg: Dictionary) -> void:
	var req := Core.parse_logs_request(msg)
	if not bool(req.get("ok", false)):
		return
	_send_json(Core.logs_success_result(str(req["id"]), _logs_result(int(req["limit"]))))

func _logs_supported() -> bool:
	return ClassDB.class_exists("Logger") and OS.has_method("add_logger") and OS.has_method("remove_logger")

func _setup_logs() -> void:
	if not _logs_supported():
		return
	if not ResourceLoader.exists(LOGS_SCRIPT):
		return
	var script = load(LOGS_SCRIPT)
	if script == null:
		return
	_log_collector = script.new()
	if _log_collector == null:
		return
	OS.call("add_logger", _log_collector)

func _logs_result(limit: int) -> Dictionary:
	if _log_collector == null:
		if _logs_supported():
			return Core.logs_result(false, [], 0, 0, 0, "Runtime log capture could not start. Check the Godot console for addon script errors.")
		var info := Engine.get_version_info()
		var version := "%d.%d" % [int(info.get("major", 0)), int(info.get("minor", 0))]
		return Core.logs_result(false, [], 0, 0, 0, "Runtime log capture requires Godot 4.5 or newer (connected: Godot %s)." % version)
	var snap: Dictionary = _log_collector.snapshot(limit)
	return Core.logs_result(true, snap["entries"], int(snap["buffered"]), int(snap["dropped"]), int(_log_collector.capacity()), "")

func _send_json(obj: Dictionary) -> bool:
	if _peer == null or _peer.get_ready_state() != WebSocketPeer.STATE_OPEN:
		return false
	var err := _peer.send_text(JSON.stringify(obj))
	if err != OK:
		printerr("[sceneguard] runtime send failed: %s" % str(err))
		return false
	return true

func _resolve_root(root_spec: String) -> Dictionary:
	var current := get_tree().current_scene

	if root_spec == "running" or root_spec == "scene":
		if current != null:
			return {"ok": true, "node": current, "source": "running"}
		return {"ok": true, "node": get_tree().root, "source": "running"}

	if root_spec.begins_with("/"):
		var node := get_tree().root.get_node_or_null(NodePath(root_spec))
		if node == null:
			return {"ok": false, "code": "BAD_ROOT", "msg": "Node path not found: %s" % root_spec}
		return {"ok": true, "node": node, "source": "path"}

	if current != null:
		var rel := current.get_node_or_null(NodePath(root_spec))
		if rel != null:
			return {"ok": true, "node": rel, "source": "path"}
	var abs_node := get_tree().root.get_node_or_null(NodePath(root_spec))
	if abs_node != null:
		return {"ok": true, "node": abs_node, "source": "path"}
	return {"ok": false, "code": "BAD_ROOT", "msg": "Node path not found: %s" % root_spec}
