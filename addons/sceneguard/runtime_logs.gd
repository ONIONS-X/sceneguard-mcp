extends Logger

# Ring buffer for runtime errors and warnings. Loaded by runtime_bridge.gd only
# on Godot 4.5+, where Logger and OS.add_logger() exist.

const CAPACITY := 200
const MAX_MESSAGE := 1000
const MAX_FILE := 300
const MAX_FUNCTION := 200

var _mutex := Mutex.new()
var _entries: Array[Dictionary] = []
var _dropped := 0

func _log_error(function: String, file: String, line: int, code: String, rationale: String, _editor_notify: bool, error_type: int, _script_backtraces: Array) -> void:
	var message := rationale if rationale != "" else code
	if message == "":
		message = "Unknown error"
	var level := "error"
	if error_type == 1:
		level = "warning"
	elif error_type == 2:
		level = "script"
	elif error_type == 3:
		level = "shader"
	var entry := {
		"level": level,
		"message": _clean(message, MAX_MESSAGE, true),
	}
	var function_text := _clean(function, MAX_FUNCTION, false)
	if function_text != "":
		entry["function"] = function_text
	var file_text := _clean(file, MAX_FILE, false)
	if file_text != "":
		entry["file"] = file_text
	if line > 0:
		entry["line"] = line
	_mutex.lock()
	_entries.append(entry)
	while _entries.size() > CAPACITY:
		_entries.pop_front()
		_dropped += 1
	_mutex.unlock()

func _log_message(_message: String, _error: bool) -> void:
	# Only the error/warning stream is collected; regular print output is noisy.
	pass

func _clean(value: String, max_len: int, allow_whitespace: bool) -> String:
	var trimmed := value
	var clipped := false
	if trimmed.length() > max_len:
		trimmed = trimmed.substr(0, max_len - 3)
		clipped = true
	var out := ""
	for i in range(trimmed.length()):
		var code := trimmed.unicode_at(i)
		if allow_whitespace and (code == 9 or code == 10 or code == 13):
			out += trimmed[i]
		elif code >= 32 and code != 127:
			out += trimmed[i]
	if clipped:
		out += "..."
	return out

func snapshot(limit: int) -> Dictionary:
	_mutex.lock()
	var buffered := _entries.size()
	var start := maxi(0, buffered - limit)
	var entries: Array = []
	for i in range(start, buffered):
		entries.append(_entries[i].duplicate(true))
	var dropped := _dropped
	_mutex.unlock()
	return {"entries": entries, "buffered": buffered, "dropped": dropped}

func capacity() -> int:
	return CAPACITY
