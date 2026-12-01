extends Range
## Uses the supplied health atlas. Damage flashes purple/red; healing white/gold.
## Logical HP updates immediately; only the visual trail and flashes are delayed.
const ATLAS = preload("res://assets/ui/health/health_atlas.png")
const FLASH_SECONDS := 0.96
const HEAL_RISE_SECONDS := 0.26
@export var mirrored := false:
	set(new_value):
		mirrored = new_value
		queue_redraw()
var animation_time := FLASH_SECONDS
var previous_value := 7.0
var damage_event := 0
var heal_event := 0

func _ready() -> void:
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_process(false)

func set_health(health: int, maximum: int, animate: bool) -> void:
	previous_value = value if animate else float(health)
	max_value = maximum
	set_value_no_signal(health)
	if not animate:
		animation_time = FLASH_SECONDS
		damage_event = 0
		heal_event = 0
		set_process(false)
	queue_redraw()

func play_outcome(damage: int, healing: int) -> void:
	damage_event = damage
	heal_event = healing
	if damage <= 0 and healing <= 0:
		animation_time = FLASH_SECONDS
		set_process(false)
		queue_redraw()
		return
	animation_time = 0.0
	set_process(true)
	queue_redraw()

func _process(delta: float) -> void:
	animation_time = minf(animation_time + delta, FLASH_SECONDS)
	queue_redraw()
	if animation_time >= FLASH_SECONDS:
		set_process(false)

func _draw() -> void:
	# Mirror the whole HUD graphic so the heart, fill and damage trail stay
	# symmetric. The boss's remaining HP is anchored at the right-hand heart.
	if mirrored:
		draw_set_transform(Vector2(size.x, 0), 0.0, Vector2(-1, 1))
	var active := animation_time < FLASH_SECONDS
	# The rules apply healing before damage, even if net HP stays unchanged.
	var healing_phase := heal_event > 0 and (damage_event == 0 or animation_time < HEAL_RISE_SECONDS)
	var event_time := animation_time
	if heal_event > 0 and not healing_phase:
		event_time -= HEAL_RISE_SECONDS
	var flash := active and int(event_time / 0.12) % 2 == 0
	var heart_y := 42
	var fill_y := 96
	if flash:
		heart_y = 51 if healing_phase else 60
		fill_y = 105 if healing_phase else 114
	elif value <= 0 and not active:
		heart_y = 69
	var heart := Rect2(0, 0, 28, 32)
	if active and healing_phase:
		var pulse := roundf(3.0 * sin(PI * minf(event_time / HEAL_RISE_SECONDS, 1.0)))
		heart = heart.grow(pulse)
		heart.position.y -= pulse
	elif active:
		var recoil := (1.0 - smoothstep(0.0, 0.25, event_time)) * cos(20.0 * event_time)
		heart.position.x += roundf(recoil * minf(3.0 + damage_event, 7.0))
		var squash := roundf(3.0 * maxf(recoil, 0.0))
		heart.position.y += squash
		heart.size.y -= squash * 2.0
	draw_texture_rect_region(ATLAS, heart, Rect2(31, heart_y, 7, 8))
	# The updated sheet includes both end caps. Keep its full 58-pixel frame
	# visible at every HP value; only crop the 56 interior pixels below.
	draw_texture_rect_region(ATLAS, Rect2(34, 8, size.x - 34, 15), Rect2(37, 122, 58, 3))
	var shown_hp := value
	var peak_hp := minf(previous_value + heal_event, max_value)
	if active and healing_phase:
		shown_hp = lerpf(previous_value, peak_hp, smoothstep(0.0, HEAL_RISE_SECONDS, event_time))
	elif active and damage_event > 0:
		var trail := lerpf(peak_hp, value, smoothstep(0.16, 0.62, event_time))
		_draw_fill(trail / maxf(max_value, 1.0), 114)
	_draw_fill(shown_hp / maxf(max_value, 1.0), fill_y)
	if mirrored:
		draw_set_transform(Vector2.ZERO)

func _draw_fill(ratio: float, row: int) -> void:
	var pixels := clampi(roundi(ratio * 56.0), 0, 56)
	if pixels > 0:
		var pixel_width := (size.x - 34) / 58.0
		draw_texture_rect_region(ATLAS, Rect2(roundf(34 + pixel_width), 13, roundf(pixels * pixel_width), 5), Rect2(38, row, pixels, 1))
