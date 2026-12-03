class_name MarathonAssistMenu
extends MenuButton

const NAMES := ["TXT_ASSIST_MANUAL", "TXT_ASSIST_TIPS", "TXT_ASSIST_PLACEMENT", "TXT_ASSIST_TAKEOVER"]
const DESCRIPTIONS := ["TXT_ASSIST_MANUAL_DESC", "TXT_ASSIST_TIPS_DESC", "TXT_ASSIST_PLACEMENT_DESC", "TXT_ASSIST_TAKEOVER_DESC"]
const ICONS: Array[Texture2D] = [
	preload("res://assets/ui/marathon_assist/manual.png"),
	preload("res://assets/ui/marathon_assist/tips.png"),
	preload("res://assets/ui/marathon_assist/placement.png"),
	preload("res://assets/ui/marathon_assist/takeover.png"),
]

func _ready() -> void:
	var menu := get_popup()
	# 弹窗保持整倍逻辑缩放，避免按钮的悬停动画让嵌套提示出现黑色底角。
	menu.content_scale_stretch = Window.CONTENT_SCALE_STRETCH_INTEGER
	menu.theme_type_variation = &"MarathonAssistPopup"
	menu.canvas_item_default_texture_filter = Viewport.DEFAULT_CANVAS_ITEM_TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	menu.add_separator(tr("TXT_MARATHON_ASSIST"), NAMES.size())
	for level in NAMES.size():
		menu.add_icon_radio_check_item(ICONS[level], tr(NAMES[level]), level)
		var index := menu.get_item_index(level)
		menu.set_item_icon_max_width(index, 30)
		menu.set_item_disabled(index, level >= SettingsMenu.AssistLevel.PLACEMENT and not ClassDB.can_instantiate(&"MarathonSolver"))
	menu.id_pressed.connect(_select)
	menu.about_to_popup.connect(_focus_selected, CONNECT_DEFERRED)
	UITheme.theme_changed.connect(_style_button)
	_style_button(UITheme.mode)
	_refresh()

func _focus_selected() -> void:
	var menu := get_popup()
	menu.set_focused_item(menu.get_item_index(SettingsMenu.marathon_assist))

func _style_button(_mode: String) -> void:
	# 项目默认按钮为文字留了很宽的内边距，这个纯图标方钮需要完整的画布。
	var theme_source := ThemeDB.get_project_theme()
	for state in [&"normal", &"hover", &"pressed", &"hover_pressed", &"focus"]:
		var box := theme_source.get_stylebox(state, &"MenuButton").duplicate() as StyleBoxFlat
		box.set_corner_radius_all(11)
		for side in [SIDE_LEFT, SIDE_TOP, SIDE_RIGHT, SIDE_BOTTOM]:
			box.set_content_margin(side, 5.0)
		add_theme_stylebox_override(state, box)
		add_theme_color_override("icon_%s_color" % state, Color.WHITE)

func _notification(what: int) -> void:
	if what == NOTIFICATION_TRANSLATION_CHANGED and is_node_ready():
		_refresh()

func _select(level: int) -> void:
	SettingsMenu.set_marathon_assist(level as SettingsMenu.AssistLevel)
	ButtonSfx.play_click()
	_refresh()

func _refresh() -> void:
	var selected := SettingsMenu.marathon_assist
	var menu := get_popup()
	menu.set_item_text(0, tr("TXT_MARATHON_ASSIST"))
	for level in NAMES.size():
		var index := menu.get_item_index(level)
		menu.set_item_text(index, tr(NAMES[level]))
		menu.set_item_checked(index, selected == level)
		menu.set_item_tooltip(index, tr("TXT_ASSIST_UNAVAILABLE") if menu.is_item_disabled(index) else tr(DESCRIPTIONS[level]))
	icon = ICONS[selected]
	accessibility_name = "%s · %s" % [tr("TXT_MARATHON_ASSIST"), tr(NAMES[selected])]
	tooltip_text = "%s\n%s" % [accessibility_name, tr(DESCRIPTIONS[selected])]
