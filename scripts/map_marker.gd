extends TextureButton
## One short accent for either mouse hover or keyboard focus. The artwork reads
## this value in source pixels; the button's input rectangle never moves.

var stage_index := 0
var motion := 0.0
var _highlighted := false
var _accent: Tween

func _draw() -> void:
	var highlighted := not disabled and (is_hovered() or has_focus(true))
	if highlighted == _highlighted:
		return
	_highlighted = highlighted
	if _accent:
		_accent.kill()
	if not highlighted and is_zero_approx(motion):
		return
	_accent = create_tween().set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	if highlighted:
		_accent.tween_method(_set_motion, motion, 1.0, 0.09)
		_accent.tween_method(_set_motion, 1.0, -0.46, 0.12)
		_accent.tween_method(_set_motion, -0.46, 0.0, 0.12)
	else:
		_accent.tween_method(_set_motion, motion, 0.0, 0.09)

func _set_motion(value: float) -> void:
	motion = value
	queue_redraw()
