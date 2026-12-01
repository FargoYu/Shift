extends AudioStreamPlayer

var battle_muted := false

func _ready() -> void:
	stream = load("res://assets/audio/sfx/menu_click.ogg")
	volume_db = -12.0
	process_mode = Node.PROCESS_MODE_ALWAYS
	get_tree().node_added.connect(_watch)

func _watch(node: Node) -> void:
	if node is BaseButton and not node.button_down.is_connected(_click):
		node.button_down.connect(_click)
	elif node.has_signal(&"mute_changed") and not node.is_connected(&"mute_changed", _set_battle_muted):
		node.connect(&"mute_changed", _set_battle_muted)
		node.tree_exiting.connect(_set_battle_muted.bind(false), CONNECT_ONE_SHOT)

func _set_battle_muted(value: bool) -> void:
	battle_muted = value
	if value:
		stop()

func _click() -> void:
	if not battle_muted:
		play()
