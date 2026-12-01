extends ColorRect
## Stepped columns bring the destination artwork into focus while its controls stay live.
const DURATION := 0.22
const WIPE := """
shader_type canvas_item;
render_mode unshaded;
uniform sampler2D scene : hint_screen_texture, repeat_disable, filter_nearest;
uniform vec2 field_size = vec2(960.0, 640.0);
uniform float progress : hint_range(0.0, 1.0) = 0.0;
uniform bool backwards = false;

void fragment() {
	vec2 cells = max(ceil(field_size / 32.0), vec2(1.0));
	vec2 cell = (floor(UV * cells) + 0.5) / cells;
	float across = backwards ? 1.0 - cell.x : cell.x;
	float order = 0.82 * across + 0.18 * cell.y;
	float remaining = 1.0 - smoothstep(order, order + 0.42, progress * 1.42);
	vec2 block = vec2(2.0 + 4.0 * remaining) / max(field_size, vec2(1.0));
	vec2 sample_uv = (floor(SCREEN_UV / block) + 0.5) * block;
	vec3 art = mix(texture(scene, SCREEN_UV).rgb, texture(scene, sample_uv).rgb, 0.55);
	COLOR = vec4(mix(art, vec3(0.10, 0.083, 0.13), 0.38), remaining);
}
"""
static var wipe_shader: Shader
var elapsed := 0.0
var first_frame := true

static func play(parent: CanvasItem, backwards := false) -> void:
	var veil = parent.get_node_or_null(^"PageReveal")
	if veil == null:
		veil = new()
		veil.name = "PageReveal"
		parent.add_child(veil)
	veil._reveal(backwards)

static func cancel(parent: CanvasItem) -> void:
	var veil = parent.get_node_or_null(^"PageReveal")
	if veil != null:
		veil._finish()

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	focus_mode = Control.FOCUS_NONE
	z_index = 2
	if wipe_shader == null:
		wipe_shader = Shader.new()
		wipe_shader.code = WIPE
	var ink := ShaderMaterial.new()
	ink.shader = wipe_shader
	material = ink
	_fit_viewport()
	get_viewport().size_changed.connect(_fit_viewport)

func _fit_viewport() -> void:
	if not is_inside_tree():
		return
	size = get_viewport_rect().size
	(material as ShaderMaterial).set_shader_parameter("field_size", size)

func _reveal(backwards: bool) -> void:
	elapsed = 0.0
	first_frame = true
	var ink := material as ShaderMaterial
	ink.set_shader_parameter("backwards", backwards)
	ink.set_shader_parameter("progress", 0.0)

func _process(delta: float) -> void:
	if first_frame:
		# Initial page construction can occupy most of the preceding frame.
		first_frame = false
		return
	elapsed += delta
	if elapsed >= DURATION:
		_finish()
	else:
		(material as ShaderMaterial).set_shader_parameter("progress", elapsed / DURATION)

func _finish() -> void:
	get_parent().remove_child(self)
	queue_free()
