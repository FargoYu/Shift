extends Node
## Move the rendered button and its artwork together. Control keeps its layout
## and the same hit rectangle throughout the press.

enum Pose { REST, LIFTED, PRESSED }
const META := &"_shift_button_motion"
var button: BaseButton
var pose := Pose.REST
var depth := 0.0
var held := false
var pointer_press := false
var hovered := false
var motion: Tween

static func attach(target: BaseButton) -> void:
	if target.has_meta(META):
		return
	target.keep_pressed_outside = true
	var helper := new()
	helper.button = target
	target.set_meta(META, true)
	target.add_child(helper, false, Node.INTERNAL_MODE_BACK)

func _ready() -> void:
	hovered = button.is_hovered()
	button.mouse_entered.connect(_hover.bind(true))
	button.mouse_exited.connect(_hover.bind(false))
	button.focus_entered.connect(_update_pose)
	button.focus_exited.connect(_lose_focus)
	button.gui_input.connect(_remember_source)
	button.button_down.connect(_press)
	button.button_up.connect(_release)
	button.visibility_changed.connect(_visibility_changed)
	button.draw.connect(_refresh)
	# Control uploads its layout transform after emitting item_rect_changed.
	button.item_rect_changed.connect(_apply_transform, CONNECT_DEFERRED)
	_update_pose()

func _remember_source(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed:
		if button.button_mask & (1 << (event.button_index - 1)):
			pointer_press = true
	elif event is InputEventScreenTouch and event.pressed:
		pointer_press = true
	elif event.is_action_pressed(&"ui_accept"):
		pointer_press = false

func _hover(inside: bool) -> void:
	hovered = inside
	_update_pose()

func _lose_focus() -> void:
	if not pointer_press:
		held = false
	_update_pose()

func _press() -> void:
	held = true
	_update_pose()

func _release() -> void:
	var rebound := held and (not pointer_press or hovered)
	held = false
	_update_pose(rebound)

func _update_pose(rebound := false) -> void:
	if not is_inside_tree() or not button.is_visible_in_tree() or button.disabled:
		_reset()
		return
	var next := Pose.REST
	if held:
		next = Pose.PRESSED
	elif hovered or button.has_focus(true):
		next = Pose.LIFTED
	if next == pose:
		return
	pose = next
	if motion:
		motion.kill()
	var target := 0.0
	var duration := 0.12
	if pose == Pose.PRESSED:
		# A quick tap must still render a press when down and up share a frame.
		_set_depth(maxf(0.6, depth))
		target = 1.0
		duration = 0.075
	elif pose == Pose.LIFTED:
		target = -1.0
	if rebound:
		duration = 0.21
	motion = create_tween().set_ease(Tween.EASE_OUT)
	motion.set_trans(Tween.TRANS_BACK if rebound else Tween.TRANS_QUAD)
	motion.tween_method(_set_depth, depth, target, duration)

func _set_depth(value: float) -> void:
	depth = value
	_apply_transform()

func _apply_transform() -> void:
	var transform := button.get_transform()
	var extent := button.size
	if depth != 0.0 and extent.x > 0 and extent.y > 0:
		var inset := (Vector2(minf(5, extent.x * 0.04), minf(3, extent.y * 0.06)) * maxf(depth, 0)).round()
		var visual_scale := (extent - 2.0 * inset) / extent
		var offset := inset + Vector2(0, roundf(4.0 * depth))
		transform *= Transform2D(0.0, visual_scale, 0.0, offset)
	RenderingServer.canvas_item_set_transform(button.get_canvas_item(), transform)

func _refresh() -> void:
	# BaseButton redraws when disabled changes, including for a stationary mouse.
	_update_pose()
	_apply_transform()

func _visibility_changed() -> void:
	hovered = button.is_visible_in_tree() and button.is_hovered()
	_update_pose()

func _reset() -> void:
	held = false
	pose = Pose.REST
	if motion:
		motion.kill()
		motion = null
	_set_depth(0.0)

func _exit_tree() -> void:
	_reset()
