extends Node2D

## Čtyři budoucí dráhy pro misi Srovnání.
##
## Všechny začínají v poloze a rychlosti lodi a motor v nich nehoří.
## Každá barva je jedna integrační metoda. Malý posun mezi čarami je jen
## proto, aby šly přečíst, když se dráhy kryjí. Výpočet posunutý není.
##
## Krok náhledu je delší než snímek hry, aby se rozdíl (hlavně u explicitního
## Eulera) vešel do pár oběhů. Samotná loď pořád letí svým krokem snímku.


const METHODS: Array[int] = [
	Integrator.Method.EULER_EXPLICIT,
	Integrator.Method.EULER_SEMI_IMPLICIT,
	Integrator.Method.VELOCITY_VERLET,
	Integrator.Method.RK4,
]

const COLORS: Array[Color] = [
	Color(0.95, 0.32, 0.28),
	Color(0.96, 0.78, 0.22),
	Color(0.30, 0.86, 0.48),
	Color(0.38, 0.72, 0.98),
]

## Posun čáry v pixelech. Euler zůstává na vypočtené dráze.
const SHIFTS: Array[Vector2] = [
	Vector2.ZERO,
	Vector2(-7, 4),
	Vector2(0, -7),
	Vector2(7, 4),
]


## Jak daleko dopředu čáry koukají [s].
@export var forecast_seconds: float = 32.0

## Délka kroku náhledu [s]. Větší krok rozdíly zviditelní.
@export var preview_step: float = 0.12

## Jak často se čáry přepočítají [s].
@export var refresh_seconds: float = 0.15

var _lines: Array[Line2D] = []
var _accum: float = 0.0


func _ready() -> void:
	z_index = 3
	_build_lines()
	_build_legend()
	call_deferred("_start")


func _physics_process(delta: float) -> void:
	var legend := get_node_or_null("Legend") as CanvasLayer
	if legend != null:
		legend.visible = not LevelProgress.briefing
	_accum += delta
	if _accum < refresh_seconds:
		return
	_accum = 0.0
	_rebuild()


func _start() -> void:
	_align_circular_velocity()
	var ship := _find_ship()
	if ship != null:
		ship.fuel_enabled = false
	_rebuild()


## Nastaví rychlost přesně na kruh, aby se tři přesnější metody kryly.
func _align_circular_velocity() -> void:
	var ship := _find_ship()
	var planet := _find_planet()
	if ship == null or planet == null:
		return
	var offset := ship.global_position - planet.global_position
	var radius := offset.length()
	var speed := planet.circular_orbit_speed(radius, ship.gravitational_constant, ship.softening)
	if speed <= 0.0:
		return
	# Stejný smysl jako v misi Dráha: zprava nahoru, po směru hodinových ručiček.
	ship.velocity = Vector2(offset.y, -offset.x).normalized() * speed


func _rebuild() -> void:
	var ship := _find_ship()
	if ship == null or _lines.is_empty():
		return
	var bodies := GravityField.gather_bodies(get_tree())
	var gravitational_constant := ship.gravitational_constant
	var softening := ship.softening
	var acceleration := func(position: Vector2, _velocity: Vector2) -> Vector2:
		return GravityField.acceleration_at(bodies, position, gravitational_constant, softening)

	var step := maxf(preview_step, 0.01)
	var step_count := maxi(int(forecast_seconds / step), 1)
	for index in METHODS.size():
		var state := MotionState.new(ship.global_position, ship.velocity)
		var shift: Vector2 = SHIFTS[index]
		var points := PackedVector2Array()
		points.append(to_local(state.position + shift))
		for _i in step_count:
			Integrator.integrate(METHODS[index], state, acceleration, step)
			points.append(to_local(state.position + shift))
			if state.position.length() > 8000.0:
				break
		_lines[index].points = points


func _build_lines() -> void:
	for index in METHODS.size():
		var line := Line2D.new()
		line.name = Integrator.method_name(METHODS[index])
		line.width = 3.0
		line.default_color = COLORS[index]
		line.joint_mode = Line2D.LINE_JOINT_ROUND
		line.begin_cap_mode = Line2D.LINE_CAP_ROUND
		line.end_cap_mode = Line2D.LINE_CAP_ROUND
		line.antialiased = true
		add_child(line)
		_lines.append(line)


func _build_legend() -> void:
	var layer := CanvasLayer.new()
	layer.name = "Legend"
	layer.layer = 5
	layer.visible = false
	add_child(layer)

	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(root)

	var panel := PanelContainer.new()
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.anchor_left = 0.0
	panel.anchor_right = 0.0
	panel.anchor_top = 0.5
	panel.anchor_bottom = 0.5
	panel.offset_left = 16.0
	panel.offset_top = -96.0
	panel.offset_right = 268.0
	panel.offset_bottom = 96.0
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.078, 0.090, 0.129, 0.85)
	style.border_color = Color(0.36, 0.42, 0.50)
	style.set_border_width_all(2)
	style.set_corner_radius_all(4)
	style.content_margin_left = 12.0
	style.content_margin_top = 8.0
	style.content_margin_right = 12.0
	style.content_margin_bottom = 8.0
	panel.add_theme_stylebox_override("panel", style)
	root.add_child(panel)

	var box := VBoxContainer.new()
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_theme_constant_override("separation", 6)
	panel.add_child(box)

	var title := Label.new()
	title.text = "Dráhy bez motoru"
	title.add_theme_font_size_override("font_size", 16)
	title.add_theme_color_override("font_color", Color(0.87, 0.91, 1.0))
	box.add_child(title)

	for index in METHODS.size():
		var row := HBoxContainer.new()
		row.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.add_theme_constant_override("separation", 8)
		var swatch := ColorRect.new()
		swatch.custom_minimum_size = Vector2(18, 18)
		swatch.color = COLORS[index]
		swatch.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var name := Label.new()
		name.text = Integrator.method_name(METHODS[index])
		name.add_theme_font_size_override("font_size", 15)
		name.add_theme_color_override("font_color", Color(0.87, 0.91, 1.0))
		name.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.add_child(swatch)
		row.add_child(name)
		box.add_child(row)


func _find_ship() -> Ship:
	return get_tree().get_first_node_in_group(Ship.GROUP_NAME) as Ship


func _find_planet() -> GravityBody:
	var node := get_parent().get_node_or_null("Planet") as Node
	return node as GravityBody
