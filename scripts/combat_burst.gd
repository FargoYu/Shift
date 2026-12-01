extends Node2D
## A short-lived, pixel-aligned effect in the same coordinate space as the fighters.
enum Kind { STEP, STRIKE, GUARD, HEAL }

const SPARK := preload("res://assets/effects/spark_sprite_strip9.png")
const CREAM := Color("#fff2ce")
const GOLD := Color("#efaa59")
const ICE := Color("#b5edff")
const MINT := Color("#9af3ba")
const EDGE := Color("#494451")

var kind: Kind
var facing := 1
var heavy := false
var elapsed := 0.0
var duration := 0.30

func _init(type: Kind, direction: int, strong := false) -> void:
	kind = type
	facing = direction
	heavy = strong
	duration = 0.52 if kind == Kind.HEAL else (0.22 if kind == Kind.STEP else 0.32)
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST

func _process(delta: float) -> void:
	elapsed += delta
	if elapsed >= duration:
		queue_free()
	else:
		queue_redraw()

func _pixel(at: Vector2, extent: Vector2, color: Color) -> void:
	var rect := Rect2((at * Vector2(facing, 1)).snapped(Vector2(2, 2)) - extent * 0.5, extent)
	draw_rect(Rect2(rect.position + Vector2(0, 2), rect.size), EDGE)
	draw_rect(rect, color)

func _draw() -> void:
	var t := clampf(elapsed / duration, 0.0, 1.0)
	var spread := 1.0 - pow(1.0 - t, 2)
	modulate.a = 1.0 - smoothstep(0.58, 1.0, t)
	match kind:
		Kind.STEP:
			for i in 4:
				var drift := Vector2(-i * 6 - (12 + i * 6) * spread, -sin(t * PI) * (5 + i * 3))
				_pixel(drift, Vector2(8 - i, 4), Color("#cabeb4"))
		Kind.STRIKE:
			var width := 112.0 if heavy else 78.0
			var frame := mini(8, int(t * 9.0))
			draw_texture_rect_region(SPARK, Rect2(-Vector2.ONE * width * 0.5, Vector2.ONE * width),
				Rect2(frame * 32, 0, 32, 32))
			var reach := (76.0 if heavy else 54.0) * spread
			for ray in [Vector2(0.9, -0.5), Vector2(0.76, 0.43), Vector2(0.22, -0.88), Vector2(-0.4, 0.35)]:
				_pixel(ray * reach, Vector2(10 if heavy else 6, 4), GOLD)
		Kind.GUARD:
			# The flat face and the chips flying back toward the weapon read as a block.
			var height := 10.0 + spread * 22.0
			for side in [-1, 1]:
				_pixel(Vector2(0, height * 0.5 * side), Vector2(5, height + 1), ICE)
				_pixel(Vector2(4, (height + 3) * side), Vector2(6, 6), CREAM)
				_pixel(Vector2(-12 - 30 * spread, side * (4 + 19 * spread)), Vector2(10, 4), ICE)
		Kind.HEAL:
			for i in 3:
				var at := Vector2((i - 1) * 25, (i % 2) * -14 - spread * (26 + 8 * i))
				_pixel(at, Vector2(5, 13), MINT)
				_pixel(at, Vector2(13, 5), MINT)
