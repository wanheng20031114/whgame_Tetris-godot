extends CanvasLayer

signal fatal_shutdown_requested
var _logger: PrototypeLogger
var _elapsed := 0.0
var _retry_elapsed := 0.0
var _last_problem := ""
var _quitting := false
@onready var _warning: PanelContainer = $Warning
@onready var _message: Label = $Warning/Margin/Rows/Message
@onready var _dismiss: Button = $Warning/Margin/Rows/Dismiss

func _ready() -> void:
	_logger = PrototypeLogger.new()
	OS.add_logger(_logger)
	_dismiss.pressed.connect(_warning.hide)
	_dismiss.text = tr("TXT_OK")

func _notification(what: int) -> void:
	if what == NOTIFICATION_TRANSLATION_CHANGED and is_node_ready():
		_dismiss.text = tr("TXT_OK")
		if _warning.visible:
			_last_problem = StorageBudget.last_error()
			_render_warning(_last_problem)

func _process(delta: float) -> void:
	if _logger.has_fatal_error() and not _quitting:
		_quitting = true
		fatal_shutdown_requested.emit()
		_logger.flush_pending()
		get_tree().quit(70)
		return
	_elapsed += delta
	_retry_elapsed += delta
	if _elapsed < 1.0:
		return
	_elapsed = 0.0
	if _retry_elapsed >= 10.0:
		_retry_elapsed = 0.0
		PlayerDataStore.retry_pending_saves()
	_logger.flush_pending()
	var problem := StorageBudget.last_error()
	if not problem.is_empty() and problem != _last_problem:
		notify_storage_problem(problem)

func notify_storage_problem(message: String) -> void:
	_last_problem = message
	_render_warning(message)
	_warning.show()

func _render_warning(message: String) -> void:
	var heading_key := "TXT_AI_ANALYSIS_FAILED" if StorageBudget.last_error_key().begins_with("TXT_ERR_ANALYZER_") else "TXT_STORAGE_PAUSED"
	_message.text = tr(heading_key) + "\n" + message.left(360)

func _exit_tree() -> void:
	if _logger != null:
		OS.remove_logger(_logger)
		_logger.flush_pending()
