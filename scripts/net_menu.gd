extends CanvasLayer
## Экран перед игрой: ник, адрес сервера, «Играть онлайн» / «Играть с ботами»,
## а после подключения — комната ожидания со списком игроков и кнопкой «Начать раунд».

signal play_offline
signal play_online(nick: String, address: String)
signal start_round   # кто-то в комнате нажал «Начать раунд»
signal leave         # выйти из комнаты обратно в меню

const FONT := 46
const WebFields = preload("res://scripts/web_keyboard.gd")

var _box: VBoxContainer
var _nick_title: Label
var _addr_title: Label
var _nick: LineEdit
var _addr: LineEdit
var _online_btn: Button
var _offline_btn: Button
var _status: Label
var _players: Label
var _start_btn: Button
var _leave_btn: Button
var _web_fields: WebFields


func _ready() -> void:
	layer = 20
	var bg := ColorRect.new()
	bg.color = Color(0.03, 0.12, 0.22, 0.93)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(bg)
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.add_child(center)
	_box = VBoxContainer.new()
	_box.custom_minimum_size = Vector2(820, 0)
	_box.add_theme_constant_override("separation", 28)
	center.add_child(_box)

	var title := _label("ATACOOLA", 110, Color(1, 0.85, 0.3))
	_box.add_child(title)
	_nick_title = _label("Ник", 36, Color(0.75, 0.85, 0.95))
	_box.add_child(_nick_title)
	_nick = _edit("Как тебя зовут", Net.nick)
	_nick.max_length = 12
	_box.add_child(_nick)
	_addr_title = _label("Сервер (слова из адреса туннеля или localhost)", 32, Color(0.75, 0.85, 0.95))
	_box.add_child(_addr_title)
	_addr = _edit("например: blue-river-cat-moon", Net.address)
	_box.add_child(_addr)
	_online_btn = _button("Играть онлайн", _on_online)
	_offline_btn = _button("Играть с ботами", func(): play_offline.emit())
	_players = _label("", 44, Color.WHITE)
	_players.autowrap_mode = TextServer.AUTOWRAP_WORD
	_box.add_child(_players)
	_start_btn = _button("Начать раунд", func(): start_round.emit())
	_leave_btn = _button("Выйти", func(): leave.emit())
	_status = _label("", 36, Color(1, 0.8, 0.5))
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD
	_box.add_child(_status)
	if OS.has_feature("web"):
		_setup_web_fields()
	show_connect("")


func _label(text: String, size: int, col: Color) -> Label:
	var l := Label.new()
	l.text = text
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", col)
	return l


func _edit(placeholder: String, value: String) -> LineEdit:
	var e := LineEdit.new()
	e.placeholder_text = placeholder
	e.text = value
	e.custom_minimum_size = Vector2(0, 100)
	e.alignment = HORIZONTAL_ALIGNMENT_CENTER
	if OS.has_feature("web") and DisplayServer.is_touchscreen_available():
		# На сенсорном вебе LineEdit сам открывает клавиатуру при отпускании пальца.
		# Не открываем её раньше, когда поле получает фокус на touchstart.
		e.virtual_keyboard_show_on_focus = false
	e.add_theme_font_size_override("font_size", FONT)
	return e


func _setup_web_fields() -> void:
	var fields := WebFields.new()
	if not fields.setup(_nick, _addr, _on_web_submit, _on_web_paste_feedback):
		return
	_web_fields = fields
	visibility_changed.connect(_sync_web_fields)
	for field in [_nick, _addr]:
		# Сохраняем место поля в контейнере. Рисует и обрабатывает ввод браузер.
		field.modulate.a = 0.0
		field.focus_mode = Control.FOCUS_NONE
		field.mouse_filter = Control.MOUSE_FILTER_IGNORE
		field.item_rect_changed.connect(_update_web_field_rects)
	get_viewport().size_changed.connect(_update_web_field_rects, CONNECT_DEFERRED)


func _update_web_field_rects() -> void:
	_web_fields.update_layout(_nick.get_global_rect(), _addr.get_global_rect(), _nick.get_viewport_rect().size, FONT)


func _sync_web_fields() -> void:
	if _web_fields == null:
		return
	var show_fields := visible and _nick.visible
	if show_fields:
		_update_web_field_rects()
	_web_fields.bridge.show(show_fields)


func _on_web_submit(_args: Array) -> void:
	_on_online()


func _on_web_paste_feedback(args: Array) -> void:
	if not args.is_empty() and not _online_btn.disabled:
		_status.text = str(args[0])


func _exit_tree() -> void:
	if _web_fields != null:
		_web_fields.bridge.detach()


func _button(text: String, cb: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(0, 120)
	b.add_theme_font_size_override("font_size", FONT)
	b.pressed.connect(cb)
	_box.add_child(b)
	return b


func _on_online() -> void:
	if not visible or not _online_btn.visible or _online_btn.disabled:
		return
	if _web_fields != null:
		_nick.text = str(_web_fields.bridge.nickValue())
		_addr.text = str(_web_fields.bridge.serverValue())
	var n := _nick.text.strip_edges()
	var a := _addr.text.strip_edges()
	if n.is_empty():
		_status.text = "Введи ник"
		_focus_field(_nick, 0)
		return
	if a.is_empty():
		_status.text = "Введи адрес сервера"
		_focus_field(_addr, 1)
		return
	_online_btn.disabled = true
	_status.text = "Подключаюсь…"
	play_online.emit(n, a)


func _focus_field(field: LineEdit, index: int) -> void:
	if _web_fields != null:
		_web_fields.bridge.focus(index)
	else:
		field.grab_focus()


## Первый экран: ввод ника и адреса.
func show_connect(status: String) -> void:
	show()
	for c in [_nick_title, _nick, _addr_title, _addr, _online_btn, _offline_btn]:
		c.show()
	_online_btn.disabled = false
	_players.hide()
	_start_btn.hide()
	_leave_btn.hide()
	_status.text = status
	_sync_web_fields()


## Комната ожидания: кто подключён, кнопка «Начать раунд».
## round_running — раунд уже идёт без тебя: ждёшь следующего.
func show_lobby(nicks: Array, round_running: bool) -> void:
	show()
	for c in [_nick_title, _nick, _addr_title, _addr, _online_btn, _offline_btn]:
		c.hide()
	_players.show()
	_leave_btn.show()
	var lines := PackedStringArray(["Игроки на сервере:"])
	for n in nicks:
		lines.append("• " + str(n))
	lines.append("Свободные места займут боты")
	_players.text = "\n".join(lines)
	_start_btn.visible = not round_running
	_status.text = "Раунд уже идёт — ты попадёшь в следующий" if round_running else ""
	_sync_web_fields()
