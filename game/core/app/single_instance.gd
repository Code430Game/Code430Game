extends Node
## Quits a second copy of the exported game. Steam's Play button can be pressed again while the
## first copy is still loading, and two copies halve the frame rate and play the music twice.
## The first copy holds a UDP port on the loopback address; the OS frees it when that copy exits,
## even after a crash, so there is no stale lock to clean up. Editor runs and tests skip this, and
## `--allow-second-copy` skips it in an export (co-op tried out on one machine).

const PORT := 43011
const ALLOW_FLAG := "--allow-second-copy"

## True when another copy holds the port: this copy is quitting, and the main scene loads nothing.
var rejected := false

var _lock: PacketPeerUDP


func _ready() -> void:
	if not OS.has_feature("template") or OS.get_cmdline_user_args().has(ALLOW_FLAG):
		return
	_lock = claim(PORT)
	if _lock == null:
		rejected = true
		print("single instance: another copy is already running; quitting")
		get_tree().quit()


## Holds `port` on the loopback address. Returns the held socket, or null when it is taken.
static func claim(port: int) -> PacketPeerUDP:
	var udp := PacketPeerUDP.new()
	if udp.bind(port, "127.0.0.1") != OK:
		return null
	return udp
