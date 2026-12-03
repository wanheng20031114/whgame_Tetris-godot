class_name MarathonAssistOverlay
extends Node2D

const MINT := Color("#67f4d1")
const LILAC := Color("#ccabff")
const EDGES: Array[Vector2] = [Vector2.UP, Vector2.RIGHT, Vector2.DOWN, Vector2.LEFT]
const CORNERS: Array[Vector2] = [Vector2.ZERO, Vector2.RIGHT, Vector2.ONE, Vector2.DOWN]

@onready var board: Board = %Board
@onready var piece: Piece = %CurrentPiece
@onready var clip: Control = get_parent()
@onready var trail: Line2D = $DragTrail

var target: Vector3i
var automatic := false
var grip := 0.0
var settle := 0.0
var _age := 0.0

func _ready() -> void:
	set_process(false)

func show_target(pose: Vector3i, takeover: bool) -> void:
	target = pose
	automatic = takeover
	if not visible:
		_age = 0.0
	show()
	set_process(true)
	queue_redraw()

func clear() -> void:
	hide()
	set_process(false)
	trail.clear_points()
	grip = 0.0
	settle = 0.0

func _process(delta: float) -> void:
	_age += delta
	if grip > 0.0 and VisualEffects.get_level(VisualEffects.DROP_TRAIL) != VisualEffects.Level.OFF:
		var pivot := PieceData.rotation_center(piece.piece_type) * board.cell_size
		trail.add_point(to_local(piece.to_global(pivot)))
		if trail.get_point_count() > 7:
			trail.remove_point(0)
	queue_redraw()

func _draw() -> void:
	if not visible:
		return
	var cell := board.cell_size
	var origin := to_local(board.to_global(board.cell_position(target.x, target.y)))
	var target_cells: Array = PieceData.SHAPES[piece.piece_type][target.z]
	var color := LILAC if automatic else MINT
	var pulse := 0.5 + 0.5 * sin(_age * 3.4)
	for offset: Vector2 in target_cells:
		var corner := origin + offset * cell
		draw_rect(Rect2(corner, Vector2.ONE * cell), Color(color, 0.16 + 0.08 * pulse + 0.2 * settle))
		for side in 4:
			if offset + EDGES[side] in target_cells:
				continue
			var a := corner + CORNERS[side] * cell
			var b := corner + CORNERS[(side + 1) % 4] * cell
			draw_line(a, b, Color("#192736"), 4.5, true)
			draw_line(a, b, color, 2.3, true)
	if grip <= 0.0:
		return
	# 夹爪以活动块的真实旋转中心随动，抵达时向内合拢并点亮轮廓。
	var piece_to_overlay := global_transform.affine_inverse() * piece.global_transform
	var clip_area := Rect2(Vector2.ZERO, clip.size).grow(-3.0)
	var bounds := Rect2()
	for offset: Vector2 in PieceData.SHAPES[piece.piece_type][piece.current_rotation]:
		var tile := Rect2(offset * cell, Vector2.ONE * cell)
		bounds = bounds.merge(tile) if bounds.has_area() else tile
	bounds = bounds.grow(lerpf(14.0, 3.0, grip) - settle * 2.0)
	var arm := cell * 0.34
	var screen_bounds := piece_to_overlay * bounds
	var grip_alpha := grip * (1.0 - settle)
	var top := Vector2(screen_bounds.get_center().x, screen_bounds.position.y)
	var marker := top - Vector2(0.0, lerpf(25.0, 16.0, grip))
	marker = marker.clamp(clip_area.position + Vector2.ONE * 11.0, clip_area.end - Vector2.ONE * 11.0)
	draw_line(marker, top, Color(LILAC, 0.75 * grip_alpha), 1.6, true)
	draw_circle(marker, 11.0, Color(Color("#21142e"), 0.95 * grip_alpha), true, -1.0, true)
	draw_texture_rect(MarathonAssistMenu.ICONS[SettingsMenu.AssistLevel.TAKEOVER], Rect2(marker - Vector2.ONE * 10, Vector2.ONE * 20), false, Color(Color.WHITE, grip_alpha))
	for corner: Vector2 in CORNERS:
		var point := bounds.position + corner * bounds.size
		var inward := Vector2.ONE - corner * 2.0
		var bracket := PackedVector2Array([point + Vector2(inward.x * arm, 0), point, point + Vector2(0, inward.y * arm)])
		for i in bracket.size():
			bracket[i] = (piece_to_overlay * bracket[i]).clamp(clip_area.position, clip_area.end)
		draw_polyline(bracket, Color(LILAC, 0.34 * grip), 6.0, true)
		draw_polyline(bracket, Color(Color.WHITE, grip), 2.0, true)
