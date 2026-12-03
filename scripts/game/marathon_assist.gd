class_name MarathonAssist
extends Node

const PIECE_DELAY_MSEC := 3000
const INPUT_GRACE_MSEC := 1500
const FAST_STREAK := 3
const FAST_INTERVAL_MSEC := 1000
const FAST_MOTION_MSEC := 400
const GRIP_SECONDS := 0.16
const SETTLE_SECONDS := 0.12
const HELD_ACTIONS: Array[StringName] = [&"move_left", &"move_right", &"soft_drop"]

@onready var game: TetrisCore = get_parent()
@onready var board: Board = %Board
@onready var piece: Piece = %CurrentPiece
@onready var overlay: MarathonAssistOverlay = %AssistOverlay
@onready var panel: PanelContainer = %AssistPanel
@onready var title: Label = %AssistTitle
@onready var detail: Label = %AssistDetail

var level := SettingsMenu.AssistLevel.MANUAL
var _solver: RefCounted
var _due_msec: int
var _pause_start := -1
var _consecutive_takeovers := 0
var _fast_takeover: bool:
	get: return _consecutive_takeovers >= FAST_STREAK
var _guided_pose := Vector3i.MIN
var _motion: Tween
var controlling: bool:
	get: return _motion != null

func _ready() -> void:
	level = SettingsMenu.marathon_assist
	panel.visible = level != SettingsMenu.AssistLevel.MANUAL
	if not panel.visible:
		return
	title.text = MarathonAssistMenu.NAMES[level]
	%AssistIcon.texture = MarathonAssistMenu.ICONS[level]
	if level >= SettingsMenu.AssistLevel.PLACEMENT and ClassDB.can_instantiate(&"MarathonSolver"):
		_solver = ClassDB.instantiate(&"MarathonSolver")
		if level == SettingsMenu.AssistLevel.TAKEOVER:
			game.piece_action_pressed.connect(_on_player_input)
			game.piece_locked.connect(_on_piece_locked)

func begin_piece() -> void:
	match level:
		SettingsMenu.AssistLevel.MANUAL:
			return
		SettingsMenu.AssistLevel.TIPS:
			detail.text = _tip_for_board()
			return
	var delay := FAST_INTERVAL_MSEC if _fast_takeover else PIECE_DELAY_MSEC
	_due_msec = Time.get_ticks_msec() + delay
	_clear_guidance()
	if _solver == null:
		detail.text = "TXT_ASSIST_UNAVAILABLE"
		return
	var rows := PackedInt32Array()
	for row: Array in board.grid:
		var mask := 0
		for x in row.size():
			if row[x] != null:
				mask |= 1 << x
		rows.append(mask)
	var queue := PackedByteArray([game.cur_type])
	queue.append_array(PackedByteArray(game.bag.peek(game.next_displays.size())))
	_solver.submit(rows, queue, game.scoring.b2b >= 0, game.scoring.combo + 1, game.ready_garbage)
	detail.text = MarathonAssistMenu.DESCRIPTIONS[level]

func _on_player_input() -> void:
	_consecutive_takeovers = 0
	_due_msec = maxi(_due_msec, Time.get_ticks_msec() + INPUT_GRACE_MSEC)
	if controlling:
		_clear_guidance()
	detail.text = MarathonAssistMenu.DESCRIPTIONS[level]

func _on_piece_locked(_type: int, _grid: Array) -> void:
	# 落锁时结算连段，此信号早于下一块的出生。
	_consecutive_takeovers = _consecutive_takeovers + 1 if controlling else 0
	_motion = null

## 返回 true 的这一帧由接管动画独占活动块，包括正常落锁和出下一块的那一帧。
func advance(delta: float) -> bool:
	if _solver == null or game.game_over:
		return false
	_set_suspended(game.paused)
	if game.paused:
		return false
	if level == SettingsMenu.AssistLevel.TAKEOVER:
		for action in HELD_ACTIONS:
			if Input.is_action_pressed(action) or Input.is_action_just_released(action):
				_on_player_input()
				return false
	if controlling:
		_motion.custom_step(delta)
		return true
	# 加速时把拖动动画算进一秒周期，让相邻两块的实际落锁也相隔一秒。
	var start_msec := _due_msec - FAST_MOTION_MSEC if _fast_takeover else _due_msec
	if Time.get_ticks_msec() < start_msec:
		return false
	var pose := Vector3i(game.cur_col, game.cur_row, game.cur_rot)
	if pose == _guided_pose:
		return false
	var route: Array[Vector3i] = _solver.route_from(pose)
	if route.is_empty():
		detail.text = "TXT_ASSIST_SEARCHING"
		return false
	_guided_pose = pose
	overlay.show_target(route.back(), level == SettingsMenu.AssistLevel.TAKEOVER)
	if level == SettingsMenu.AssistLevel.PLACEMENT:
		detail.text = "TXT_ASSIST_GUIDE_ACTIVE"
		return false
	_start_takeover(route)
	return true

func _notification(what: int) -> void:
	if what == NOTIFICATION_PAUSED:
		_set_suspended(true)
	elif what == NOTIFICATION_UNPAUSED and is_node_ready():
		_set_suspended(game.paused)

func _set_suspended(suspended: bool) -> void:
	if suspended and _pause_start < 0:
		_pause_start = Time.get_ticks_msec()
	elif not suspended and _pause_start >= 0:
		_due_msec += Time.get_ticks_msec() - _pause_start
		_pause_start = -1

func _tip_for_board() -> String:
	var height := board.get_stack_height()
	if height + game.ready_garbage >= board.visible_rows - 6:
		return "TXT_AYAO_ADVICE_LOWER_STACK"
	for x in board.columns:
		var covered := false
		for y in range(board.total_rows - height, board.total_rows):
			if board.grid[y][x] != null:
				covered = true
			elif covered:
				return "TXT_AYAO_ADVICE_UNCOVER"
	if game.scoring.b2b >= 0:
		return "TXT_AYAO_ADVICE_KEEP_B2B"
	match game.cur_type:
		PieceData.Type.I: return "TXT_ASSIST_TIP_I"
		PieceData.Type.O: return "TXT_ASSIST_TIP_O"
		PieceData.Type.S, PieceData.Type.Z: return "TXT_AYAO_ADVICE_AVOID_COVERING"
	return "TXT_AYAO_ADVICE_LOOK_AHEAD" if height == 0 else "TXT_AYAO_ADVICE_SMOOTH_SURFACE"

func _start_takeover(route: Array[Vector3i]) -> void:
	detail.text = "TXT_ASSIST_TAKING_OVER"
	game.das.stop()
	game.ghost_piece.hide()
	_motion = create_tween()
	# 对局独自推进这个 Tween，暂停、恢复和最后一帧的落锁共用一套时钟。
	_motion.pause()
	_motion.tween_property(overlay, "grip", 1.0, GRIP_SECONDS).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	var motion_seconds := GRIP_SECONDS + SETTLE_SECONDS
	var i := 0
	while i < route.size() - 1:
		var start := route[i]
		var step := route[i + 1] - start
		i += 1
		# 连续的横移或下降合为一个拖动，不在每个格子中心减速。
		while step.z == 0 and i + 1 < route.size() and route[i + 1] - route[i] == step:
			i += 1
		var end := route[i]
		var distance := Vector2(end.x - start.x, end.y - start.y).length()
		var duration := 0.14 if step.z != 0 else clampf(0.09 + distance * 0.021, 0.11, 0.42)
		motion_seconds += duration
		_motion.tween_method(_draw_leg.bind(start, end), 0.0, 1.0, duration).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	_motion.tween_property(overlay, "settle", 1.0, SETTLE_SECONDS).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	_motion.tween_callback(_finish_takeover)
	if _fast_takeover:
		var remaining_msec := maxi(1, _due_msec - Time.get_ticks_msec())
		_motion.set_speed_scale(motion_seconds * 1000.0 / remaining_msec)

func _turn(from: int, to: int) -> int:
	var turns := posmod(to - from, 4)
	return -1 if turns == 3 else turns

func _draw_leg(t: float, start: Vector3i, end: Vector3i) -> void:
	var anchor := Vector2(start.x, start.y).lerp(Vector2(end.x, end.y), t)
	var turn := _turn(start.z, end.z)
	var angle := turn * PI * 0.5 * t
	# 逐格提交已经过的路径，玩家随时接手时能从画面上的位置继续。
	if turn == 0:
		var offset := Vector2i(anchor.round()) - Vector2i(game.cur_col, game.cur_row)
		var direction := offset.sign()
		for cell in absi(offset.x) + absi(offset.y):
			game._try_move(direction.x, direction.y)
	elif t >= 0.5:
		if game.cur_rot != end.z:
			game._try_rotate(turn)
		angle -= turn * PI * 0.5
	board.frame_active_piece(roundi(anchor.y))
	var pos := (anchor - Vector2(0, board.view_top_row)) * board.cell_size
	var pivot := PieceData.rotation_center(game.cur_type) * board.cell_size
	piece.rotation = angle
	piece.global_position = board.to_global(pos + pivot - pivot.rotated(angle))

func _finish_takeover() -> void:
	board.bump(Vector2(0, 2.6))
	game._lock_piece()

func _clear_guidance() -> void:
	if controlling:
		_motion.kill()
		_motion = null
		piece.rotation = 0.0
		game._sync_piece_position()
	_guided_pose = Vector3i.MIN
	overlay.clear()

func stop() -> void:
	_clear_guidance()
	panel.hide()
	_solver = null

func _exit_tree() -> void:
	_solver = null
