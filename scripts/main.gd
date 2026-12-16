extends Node2D
## Главный скрипт прототипа: раунд, вал волн, зоны очков, акулы, сундук и итоги.

const C = preload("res://scripts/cfg.gd")
const SurferScript = preload("res://scripts/surfer.gd")
const SfxScript = preload("res://scripts/sfx.gd")
const SharkScript = preload("res://scripts/shark.gd")
const ChestScript = preload("res://scripts/chest.gd")
const BigSharkScript = preload("res://scripts/big_shark.gd")
const NetMenuScript = preload("res://scripts/net_menu.gd")
const RoundStatsScript = preload("res://scripts/round_stats.gd")

## LOBBY — меню или комната ожидания (раунда нет).
enum State { COUNTDOWN, PLAYING, RESULTS, LOBBY }

var state: int = State.COUNTDOWN
var countdown := 3.0
var sfx: Node            # звуки (scripts/sfx.gd)
var last_tick := -1      # последняя «тикнувшая» секунда отсчёта
var big_phase := ""      # фаза большой акулы, чтобы звучать при её смене
var message_timer := 0.0
var round_time := 0.0
var difficulty := 0.0  # 0 — начало раунда, 1 — пик (см. DIFFICULTY_PEAK_TIME)
var points_rate := 1.0  # базовая ставка очков/с, растёт за матч (см. POINTS_RATE)
var aiming := false         # игрок нажал «Бомба» и выбирает, куда её сбросить
var aim_pos := Vector2.ZERO # куда сейчас наведён прицел (координаты поля)
var aim_screen := Vector2.ZERO  # где прицел на экране (палец/мышь)
var aim_shown := false      # прицел уже наводили (мышью или пальцем) — можно рисовать круг
var aim_held := false       # палец на экране: бомба упадёт, когда его отпустят
var sling_drag := false     # игрок тянет резинку рогатки
var sling_pull := Vector2.ZERO  # насколько и куда натянута резинка (на экране, от точки покоя)
var touch_down := false     # палец на экране (управление серфером)
var touch_start := Vector2.ZERO  # где палец коснулся экрана (для свайпа)
var touch_time := 0.0       # когда коснулся
var swiped := false         # в этом касании уже был свайп
var touch_on_beach := false # касание пришлось на пляж (нижнюю полосу), пока серфер в воде
var bombs: Array = []       # летящие бомбы: {target: Vector2, t: float}
var tornadoes: Array = []   # торнадо на полосе: {x, dir, warn} — warn > 0: ещё мигает стрелка у края
var tornado_timer := 0.0    # сколько осталось до следующего торнадо
var big_shark: Node2D = null  # большая акула (не больше одной за раз)
var big_shark_timer := 0.0
var strikes: Array = []     # молнии: {target, t} — t растёт до LIGHTNING_WARN, потом удар
var flashes: Array = []     # следы ударов для отрисовки: {target, life}
var lightning_timer := 0.0
var gold_times: Array = []  # когда (секунда раунда) появятся золотые зоны
var gold_timer := 0.0       # > 0 — золотая зона активна, столько секунд ей осталось
var gold_off := 0.0         # верх золотой зоны: на сколько пикселей ниже вала
var wall_y := C.WALL_START_Y
var zone_y: Array = []  # границы зон по Y (см. _update_zones)
var cam_scroll := 0.0   # на сколько px камера поднята над пляжем (см. _fit_to_screen)
var view_top := 0.0     # верх экрана в координатах поля
var time_passed := 0.0
var surfers: Array = []
var sharks: Array = []
var pickups: Array = []      # предметы на воде: сундуки и кубки
var chest_timer := 12.0
var trophy_timer := 12.0
var rocket_shots: Array = [] # летящие ракеты: {pos, dir, owner}
var shark_timer := 1.5
var death_marks: Array = []  # метки гибели: {lane, x, off} — off = на сколько ниже вала (едут вместе с ним)
var floaters: Array = []  # всплывающие надписи "+30", "Ам!"
var sparks: Array = []    # искры салюта
var firework_timer := 0.0
var winner_lane := -1
var coins := 0
var player: Node2D
var overlay: Node2D
var beach_layer: Node2D
var font: Font
var menu: CanvasLayer     # экран подключения и комната ожидания (scripts/net_menu.gd)
var ping_label: Label

# Онлайн, сервер
var humans := {}          # peer_id → ник подключённого игрока
var round_peers: Array = []  # peer_id по мировым дорожкам текущего раунда (0 — бот)
var _events: Array = []   # звуки, надписи и эффекты за этот кадр — уйдут клиентам со снимком
var _send_timer := 0.0
var _lobby_timer := 0.0
var _next_id := 1         # номера акул и сундуков, чтобы клиенты их различали
# Онлайн, клиент
var my_world_lane := -1   # моя дорожка в мире сервера (−1 — я не в раунде)
var lane_shift := 0       # на сколько дорожек сдвинуть мир, чтобы я оказался в центре
var wall_target := C.WALL_START_Y  # вал по последнему снимку (на экране подтягивается плавно)
var _y_send_timer := 0.0
var _shark_nodes := {}    # номер акулы → узел
var _pickup_nodes := {}   # номер сундука/кубка → узел
var rs = RoundStatsScript.new()  # статистика раунда для баланса (scripts/round_stats.gd)

@onready var countdown_label: Label = $HUD/CountdownLabel
@onready var timer_label: Label = $HUD/TimerLabel
@onready var coins_label: Label = $HUD/CoinsLabel
@onready var rate_label: Label = $HUD/RateLabel
@onready var bomb_button: Button = $UI/BombButton
@onready var rocket_button: Button = $UI/RocketButton
@onready var rockets_label: Label = $HUD/RocketsLabel
@onready var result_panel: Control = $HUD/ResultPanel
@onready var result_label: Label = $HUD/ResultPanel/ResultLabel
@onready var restart_button: Button = $HUD/ResultPanel/RestartButton


func _ready() -> void:
	font = ThemeDB.fallback_font
	sfx = SfxScript.new()
	add_child(sfx)
	overlay = Node2D.new()
	overlay.z_index = 10
	add_child(overlay)
	overlay.draw.connect(_draw_overlay)
	beach_layer = Node2D.new()
	beach_layer.z_index = 5  # над морем, акулами и плывущими серферами; серферы на пляже — ещё выше
	add_child(beach_layer)
	beach_layer.draw.connect(_draw_beach)
	restart_button.pressed.connect(_on_restart)
	restart_button.pressed.connect(sfx.play.bind("click"))
	bomb_button.pressed.connect(_on_bomb_button)
	rocket_button.pressed.connect(_on_buy_rocket)
	_load_coins()
	_update_zones()
	_make_dead_tint()
	_make_aim_layer()
	_style_bomb_button()
	ping_label = Label.new()
	ping_label.position = Vector2(24, 96)
	ping_label.add_theme_font_size_override("font_size", 30)
	ping_label.add_theme_color_override("font_outline_color", Color.BLACK)
	ping_label.add_theme_constant_override("outline_size", 8)
	$HUD.add_child(ping_label)
	if Net.is_server():
		multiplayer.peer_disconnected.connect(_on_peer_left)
		state = State.LOBBY
		countdown_label.hide()
		return
	menu = NetMenuScript.new()
	add_child(menu)
	menu.play_offline.connect(_on_play_offline)
	menu.play_online.connect(_on_play_online)
	menu.start_round.connect(func(): _net_start.rpc_id(1))
	menu.leave.connect(_on_leave)
	Net.connected.connect(_on_net_connected)
	Net.connect_failed.connect(func(): _back_to_menu("Не удалось подключиться. Проверь адрес и что сервер запущен."))
	Net.disconnected.connect(func(): _back_to_menu("Связь с сервером пропала"))
	state = State.LOBBY
	countdown_label.hide()
	var args := OS.get_cmdline_user_args()
	if args.has("autoround"):
		_on_play_offline()
	# для проверки на одном компьютере: Atacoola.exe -- --connect localhost --nick Вася
	var ci := args.find("--connect")
	if ci >= 0 and ci + 1 < args.size():
		var ni := args.find("--nick")
		_on_play_online(args[ni + 1] if ni >= 0 and ni + 1 < args.size() else "Тест", args[ci + 1])
		if args.has("--autostart"):
			Net.connected.connect(func(): _net_start.rpc_id(1), CONNECT_ONE_SHOT)


var leader: Node2D = null  # у кого больше всех очков — носит корону
var death_screen: ColorRect = null    # красный экран «Убит» (создаётся при первой гибели)
var death_label: RichTextLabel = null
var death_timer := 0.0
var rocket_trail: Array = []          # облачка дыма за ракетами: {pos, life}
var booms: Array = []                 # большие взрывы (серфера сбила ракета): {pos, life}
var dead_tint: ColorRect = null       # «серое поле», пока игрок мёртв (шейдер обесцвечивает всё под ним)
var dead_amount := 0.0                # насколько поле сейчас обесцвечено (плавно 0 → DEAD_DESATURATION)
var aim_canvas: Node2D = null         # прицел бомбы — поверх серого поля, в настоящих цветах


## Убрать всё от прошлого раунда.
func _clear_round() -> void:
	for s in surfers:
		s.queue_free()
	for sh in sharks:
		sh.queue_free()
	for pk in pickups:
		pk.queue_free()
	if big_shark:
		big_shark.queue_free()
		big_shark = null
	pickups.clear()
	rocket_shots.clear()
	rocket_trail.clear()
	booms.clear()
	surfers.clear()
	sharks.clear()
	_shark_nodes.clear()
	_pickup_nodes.clear()
	death_marks.clear()
	floaters.clear()
	sparks.clear()
	bombs.clear()
	tornadoes.clear()
	strikes.clear()
	flashes.clear()
	player = null
	leader = null


func start_round() -> void:
	_clear_round()
	if Net.is_server():
		_assign_lanes()

	for i in C.LANES:
		var s := SurferScript.new()
		var pid: int = round_peers[i] if Net.is_server() else 0
		var human: bool = pid != 0 if Net.is_server() else i == C.PLAYER_LANE
		s.setup(self, i, not human)
		add_child(s)
		surfers.append(s)
		if Net.is_server():
			s.peer_id = pid
			s.net_driven = human
			if human:
				s.display_name = humans[pid]
			elif i == C.PLAYER_LANE:
				s.display_name = "Бот Дима"  # в одиночной игре здесь «ТЫ»
		elif human:
			player = s
	# характеры ботов — по одному каждого, в случайном порядке
	var personas := C.BOT_PERSONAS.duplicate()
	personas.shuffle()
	for s in surfers:
		if s.is_bot:
			s.set_persona(personas.pop_back())
	leader = null
	last_tick = -1
	big_phase = ""

	round_time = 0.0
	difficulty = 0.0
	points_rate = C.POINTS_RATE[0]
	gold_timer = 0.0
	_schedule_gold()
	aiming = false
	bombs.clear()
	tornadoes.clear()
	tornado_timer = C.TORNADO_FIRST_DELAY
	if big_shark:
		big_shark.queue_free()
		big_shark = null
	big_shark_timer = C.BIG_SHARK_FIRST_DELAY
	strikes.clear()
	flashes.clear()
	lightning_timer = C.LIGHTNING_FIRST_DELAY
	wall_y = C.WALL_START_Y
	cam_scroll = 0.0
	_update_zones()
	shark_timer = 0.3
	chest_timer = randf_range(C.CHEST_FIRST_DELAY[0], C.CHEST_FIRST_DELAY[1])
	trophy_timer = randf_range(C.TROPHY_FIRST_DELAY[0], C.TROPHY_FIRST_DELAY[1])
	winner_lane = -1
	state = State.COUNTDOWN
	countdown = 3.0
	rs.begin(self)
	result_panel.hide()
	countdown_label.add_theme_font_size_override("font_size", 165)
	countdown_label.show()
	_update_coins_label()
	if Net.is_server():
		var names := []
		for s in surfers:
			names.append(s.display_name)
		_net_setup.rpc(names, round_peers)
		print("=== РАУНД: ", names, " ===")


func _process(delta: float) -> void:
	time_passed += delta
	if Net.is_server():
		_server_process(delta)
		return
	if Net.is_client():
		_client_process(delta)
		return
	match state:
		State.COUNTDOWN:
			countdown -= delta
			if countdown > 0.0:
				countdown_label.text = str(ceili(countdown))
				if ceili(countdown) != last_tick:
					last_tick = ceili(countdown)
					sfx.play("tick", 0.0, 0.0)
			else:
				state = State.PLAYING
				_show_message("GO!", 0.8, 165)
				sfx.play("go", 0.0, 0.0)
		State.PLAYING:
			_update_round(delta)
			# последние 10 секунд — тиканье
			var left := ceili(C.ROUND_TIME - round_time)
			if state == State.PLAYING and left <= 10 and left > 0 and left != last_tick:
				last_tick = left
				sfx.play("tick_final", -4.0, 0.0)
		State.RESULTS:
			_update_fireworks(delta)
	_update_view(delta)


## Камера, эффекты, надписи и кнопки — общее для одиночной игры и клиента.
func _update_view(delta: float) -> void:
	if message_timer > 0.0:
		message_timer -= delta
		if message_timer <= 0.0 and state == State.PLAYING:
			countdown_label.hide()

	_fit_to_screen(delta)
	_update_effects(delta)
	timer_label.text = "%d" % ceili(C.ROUND_TIME - round_time)
	rate_label.text = "Очки ×%.1f" % points_rate
	_update_bomb_button()
	queue_redraw()
	beach_layer.queue_redraw()
	overlay.queue_redraw()
	aim_canvas.queue_redraw()
	_update_dead_tint(delta)
	bomb_button.position = Vector2(C.lane_x(C.PLAYER_LANE) - C.ICON_BUTTON_SIZE - 8.0, 1641.0 + beach_dy())  # кнопки едут вместе с пляжем
	rocket_button.position = Vector2(C.lane_x(C.PLAYER_LANE) + 8.0, 1641.0 + beach_dy())
	_update_rocket_ui()
	ping_label.visible = Net.is_client() and Net.ping_ms >= 0.0
	if ping_label.visible:
		ping_label.text = "Пинг %d мс" % roundi(Net.ping_ms)
		var good := Color(0.6, 1, 0.6) if Net.ping_ms < 100.0 else Color(1, 0.85, 0.3)
		ping_label.add_theme_color_override("font_color", good if Net.ping_ms < 180.0 else Color(1, 0.4, 0.3))


func _unhandled_input(event: InputEvent) -> void:
	if state != State.PLAYING:
		return
	if player == null:
		return
	if C.BOMB_SLINGSHOT and _sling_input(event):
		return  # рогатка забрала касание
	if aiming:
		_aim_input(event)  # прицеливание работает и после гибели
		return
	if not player.is_alive():
		return
	# На телефоне касание пальцем приходит как нажатие левой кнопки мыши, а ведение пальцем — как движение мыши.
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed:
			var p: Vector2 = (make_input_local(event) as InputEventMouseButton).position
			for pk in pickups:
				if pk.visible and p.distance_to(pk.position) < 90.0:
					_act("pickup", pk)
					return
			touch_down = true
			touch_start = event.position
			touch_time = time_passed
			swiped = false
			touch_on_beach = player.in_water() and p.y > C.SHORE_Y + beach_dy()
			if touch_on_beach:
				_act("press_back")  # палец на пляже — к берегу
			else:
				_act("press")       # палец на море — к валу (на пляже — бег к воде)
		else:
			touch_down = false
			_act("release")
	elif event is InputEventMouseMotion and touch_down and not swiped:
		# свайп: быстро провёл пальцем вверх/вниз — рывок, влево/вправо — ракета
		var d: Vector2 = event.position - touch_start
		if time_passed - touch_time <= C.SWIPE_MAX_TIME:
			if absf(d.y) >= C.SWIPE_MIN_DIST and absf(d.y) > absf(d.x):
				swiped = true
				if d.y < 0.0:
					_act("dash", -1.0)  # вверх — рывок вперёд
				else:
					_act("dash", 1.0)   # вниз — рывок назад
					_act("release")     # и больше не гребём вперёд
			elif absf(d.x) >= C.SWIPE_MIN_DIST and absf(d.x) > absf(d.y):
				swiped = true
				_act("rocket", signf(d.x))
	elif event is InputEventKey and not event.echo:
		# клавиатура — для проверки на компьютере: пробел — плыть, ↑/W и ↓/S — рывки, ←/A и →/D — ракеты
		if event.keycode == KEY_SPACE:
			if event.pressed:
				_act("press")
			else:
				_act("release")
		elif event.pressed and (event.keycode == KEY_UP or event.keycode == KEY_W):
			_act("dash", -1.0)
		elif event.pressed and (event.keycode == KEY_DOWN or event.keycode == KEY_S):
			_act("dash", 1.0)
		elif event.pressed and (event.keycode == KEY_LEFT or event.keycode == KEY_A):
			_act("rocket", -1.0)
		elif event.pressed and (event.keycode == KEY_RIGHT or event.keycode == KEY_D):
			_act("rocket", 1.0)


# ---------------- Раунд ----------------

func _update_round(delta: float) -> void:
	round_time += delta
	var progress := clampf(round_time / C.ROUND_TIME, 0.0, 1.0)
	difficulty = pow(clampf(round_time / C.DIFFICULTY_PEAK_TIME, 0.0, 1.0), C.DIFFICULTY_CURVE)
	var fall_start := C.DIFFICULTY_PEAK_TIME + C.DIFFICULTY_HOLD_TIME
	if round_time > fall_start:  # после пика — плавный спад к концу раунда
		var k := clampf((round_time - fall_start) / (C.ROUND_TIME - fall_start), 0.0, 1.0)
		difficulty = lerpf(1.0, C.DIFFICULTY_END, smoothstep(0.0, 1.0, k))
	points_rate = lerpf(C.POINTS_RATE[0], C.POINTS_RATE[1], progress)
	# Вал разгоняется: скорость плавно растёт до максимума к WALL_RAMP_TIME
	var wall_speed := lerpf(C.WALL_SPEED_START, C.WALL_SPEED_MAX, clampf(round_time / C.WALL_RAMP_TIME, 0.0, 1.0))
	wall_y = minf(wall_y + wall_speed * delta, C.WALL_END_Y)
	_update_zones()

	for s in surfers:
		s.tick(delta)
	_update_leader()
	rs.tick(delta)
	_bot_buy_rockets()
	for sh in sharks.duplicate():
		sh.tick(delta)
		# проплыла круг и ушла на глубину или её зону вытеснили — убираем
		if sh.is_gone() or zone_height(sh.zone) < C.ZONE_MIN_HEIGHT:
			sharks.erase(sh)
			sh.queue_free()

	_update_gold(delta)
	_update_tornadoes(delta, progress)
	_update_big_shark(delta)
	_update_lightning(delta)
	_update_bombs(delta)
	_spawn_sharks(delta)
	_check_bites()
	_update_pickups(delta)
	_bot_rockets(delta)
	_update_rockets(delta)

	if progress >= 1.0 or surfers.all(func(s): return s.is_out()):
		_end_round()


## Пересчёт границ зон. Зоны укладываются от вала вниз, каждая со своей исходной высотой,
## поэтому доходные зоны едут к берегу вместе с валом, а нижние сжимаются и исчезают.
## zone_y[i] — нижняя граница зоны i, zone_y[i + 1] — верхняя.
func _update_zones() -> void:
	zone_y.resize(C.ZONES + 1)
	zone_y[C.ZONES] = wall_y
	var y := wall_y
	for i in range(C.ZONES - 1, -1, -1):
		y = minf(y + C.ZONE_HEIGHTS[i], C.SHORE_Y)
		zone_y[i] = y
	zone_y[0] = C.SHORE_Y


## Лидер — у кого больше всех очков. Корона переходит, только когда его обогнали.
func _update_leader() -> void:
	var best: Node2D = null
	for s in surfers:
		if s.score >= 1.0 and (best == null or s.score > best.score):
			best = s
	if best == null or best == leader:
		return
	if leader == null or best.score > leader.score:
		rs.on_leader(best, leader)
		leader = best
		if _is_human(leader) and state == State.PLAYING:
			_add_floater(leader.position + Vector2(0, -120), "Ты лидер!", Color(1, 0.85, 0.2), leader)
			snd_me(leader, "leader", 0.0, 0.05)


## Серфер воскрес — убираем метку его прошлой гибели.
func on_respawn(s: Node2D) -> void:
	death_marks = death_marks.filter(func(d): return d["lane"] != s.lane)


## Серия выросла — подсказываем игроку.
func on_streak_up(s: Node2D) -> void:
	if _is_human(s):
		snd_me(s, "streak")
		_add_floater(s.position + Vector2(0, -90), "Серия ×%s!" % String.num(s.streak_mult(), 2), Color(1, 0.75, 0.2), s)


## Рывок: брызги в стороны.
func on_dash(s: Node2D) -> void:
	# клиент живого игрока уже показал свой рывок сам — ему не повторяем
	var mine: Node2D = s if s.net_driven else null
	s.stats["dashes"] += 1
	snd("dash", s, 0.0, 0.05, mine)
	fx("dash", s.position, s.dash_v, mine)


# ---------------- Золотая зона (всегда x256) ----------------

## Заранее выбираем 1–2 момента появления, разнося их по матчу.
func _schedule_gold() -> void:
	gold_times.clear()
	var count := randi_range(C.GOLD_COUNT[0], C.GOLD_COUNT[1])
	var span := (C.ROUND_TIME - 10.0 - C.GOLD_DURATION - 8.0) / count  # от 8 с до конца, минус запас
	for i in count:
		gold_times.append(8.0 + span * i + randf_range(0.0, span - C.GOLD_DURATION))


func gold_height() -> float:
	return C.GOLD_HEIGHT


func gold_active() -> bool:
	return gold_timer > 0.0


## Верх и низ золотой зоны по Y.
func gold_span() -> Vector2:
	var top := wall_y + gold_off
	return Vector2(top, minf(top + gold_height(), C.SHORE_Y))


func _update_gold(delta: float) -> void:
	if gold_active():
		gold_timer -= delta
		return
	if not gold_times.is_empty() and round_time >= gold_times[0]:
		gold_times.pop_front()
		gold_timer = C.GOLD_DURATION
		rs.count("Золотая зона")
		snd("gold", null, 0.0, 0.0)
		var room := C.SHORE_Y - wall_y - gold_height()
		gold_off = randf_range(0.0, maxf(room, 0.0))
		_add_floater(Vector2(C.W * 0.5, wall_y + gold_off + gold_height() * 0.5), "ЗОЛОТАЯ ЗОНА x%d!" % C.GOLD_POINTS, C.GOLD_COLOR)


# ---------------- Торнадо ----------------

## Центр красной полосы: граница зон x32 и x64 (нижний край x64).
func tornado_y() -> float:
	return minf(zone_y[6], C.SHORE_Y)


## Полоса ещё в море (а не прижата валом к берегу).
func tornado_band_alive() -> bool:
	return tornado_y() < C.SHORE_Y - 30.0


func tornado_speed() -> float:
	return lerpf(C.TORNADO_SPEED[0], C.TORNADO_SPEED[1], clampf(round_time / C.ROUND_TIME, 0.0, 1.0))


## Подходит ли торнадо к точке x в ближайшие ~0,9 с (для ботов: стоит ли сейчас лезть на полосу).
func tornado_threat(x: float) -> bool:
	var reach := C.TORNADO_RADIUS + 60.0
	for t in tornadoes:
		var ahead: float = C.wrap_dx(x, t["x"]) * t["dir"]  # >0 — точка впереди по ходу торнадо
		if ahead > -reach and ahead < reach + tornado_speed() * (0.9 + t["warn"]):
			return true
	return false


func _update_tornadoes(delta: float, progress: float) -> void:
	var speed := tornado_speed()
	# новое торнадо
	tornado_timer -= delta
	if tornado_timer <= 0.0 and tornado_band_alive():
		tornado_timer = lerpf(C.TORNADO_INTERVAL[0], C.TORNADO_INTERVAL[1], progress) * randf_range(0.8, 1.2)
		# поле кольцевое: торнадо появляется в случайном месте полосы и проходит один круг
		var dir := 1.0 if randf() < 0.5 else -1.0
		tornadoes.append({"x": randf_range(0.0, C.W), "dir": dir, "warn": C.TORNADO_WARN, "path": 0.0})
		rs.count("Торнадо")
		snd("tornado_warn", null, -10.0)
	# полёт и гибель тех, кого задело
	var ty := tornado_y()
	for t in tornadoes.duplicate():
		if t["warn"] > 0.0:
			t["warn"] -= delta
			continue
		t["x"] = C.wrap_x(t["x"] + t["dir"] * speed * delta)
		t["path"] += speed * delta
		for s in surfers:
			if s.in_water() and absf(s.position.y - ty) < C.TORNADO_BAND * 0.5 + 21.0 \
					and absf(C.wrap_dx(s.position.x, t["x"])) < C.TORNADO_RADIUS:
				_eliminate(s, "Вжух!", "Тебя унесло торнадо!")
		if t["path"] >= C.W:
			tornadoes.erase(t)


# ---------------- Большая акула ----------------

func _update_big_shark(delta: float) -> void:
	if big_shark:
		big_shark.tick(delta)
		var phase := "jump" if big_shark.is_jumping() else ("warn" if big_shark.is_warning() else "calm")
		if phase != big_phase:
			big_phase = phase
			if phase == "warn":
				snd("big_warn", null, -4.0, 0.0)
			elif phase == "jump":
				snd("big_jump", null, 0.0, 0.0)
		if big_shark.is_jumping():
			for s in surfers:
				if s.in_water() and big_shark.in_hit_zone(s.position):
					_eliminate(s, "Ам!!!", "Тебя проглотила\nбольшая акула!")
		if big_shark.is_gone() or zone_height(big_shark.zone) < C.ZONE_MIN_HEIGHT * 2.0:
			big_shark.queue_free()
			big_shark = null
		return
	big_shark_timer -= delta
	if big_shark_timer > 0.0:
		return
	big_shark_timer = by_difficulty(C.BIG_SHARK_INTERVAL) * randf_range(0.8, 1.2)
	# зона: над полосой торнадо — втрое чаще; сжатые валом зоны не берём
	var weights := []
	for i in C.ZONES:
		weights.append(C.BIG_SHARK_ZONE_WEIGHTS[i] if zone_height(i) >= 200.0 else 0.0)
	if weights.all(func(w): return w == 0.0):
		return
	big_shark = BigSharkScript.new()
	add_child(big_shark)
	big_shark.setup(self, _pick_weighted(weights), randf() < 0.5)
	rs.count("Большая акула")

## Для ботов: большая акула рядом (видна тень, скоро прыжок или прыгает).
func big_shark_near(pos: Vector2, dist: float) -> bool:
	return big_shark != null and C.ring_dist(big_shark.position, pos) < dist


# ---------------- Молния ----------------

## Где может ударить молния: вода между валом и полосой торнадо (зоны x64, x128). Vector2(верх, низ).
func lightning_area() -> Vector2:
	return Vector2(wall_y + 40.0, tornado_y() - C.TORNADO_BAND * 0.5 - 20.0)


func _update_lightning(delta: float) -> void:
	# новый удар
	lightning_timer -= delta
	var area := lightning_area()
	if lightning_timer <= 0.0 and tornado_band_alive() and area.y - area.x > 100.0:
		lightning_timer = by_difficulty(C.LIGHTNING_INTERVAL) * randf_range(0.8, 1.2)
		var target := Vector2(randf_range(0.0, C.W), randf_range(area.x, area.y))
		var victims := surfers.filter(func(s): return s.in_water() and s.position.y > area.x and s.position.y < area.y)
		if not victims.is_empty() and randf() < C.LIGHTNING_AIM_CHANCE:
			# целимся в серфера — туда, где он будет к удару, и с небольшой ошибкой
			var v = victims.pick_random()
			target = v.position + Vector2(0.0, v.velocity_y() * C.LIGHTNING_WARN)
			target += Vector2(randf_range(-1.0, 1.0), randf_range(-1.0, 1.0)) * 50.0
			target.y = clampf(target.y, area.x, area.y)
			target.x = C.wrap_x(target.x)
		strikes.append({"target": target, "t": 0.0})
		rs.count("Молния")
		snd("zap", null, -8.0)
	# удары
	for st in strikes.duplicate():
		st["t"] += delta
		if st["t"] < C.LIGHTNING_WARN:
			continue
		strikes.erase(st)
		var pos: Vector2 = st["target"]
		for s in surfers:
			if s.in_water() and C.ring_dist(s.position, pos) < C.LIGHTNING_RADIUS:
				_eliminate(s, "Бах!", "Тебя ударило\nмолнией!")
		snd("thunder", null, -3.0)
		fx("lightning", pos)
	for f in flashes.duplicate():
		f["life"] -= delta
		if f["life"] <= 0.0:
			flashes.erase(f)


## Для ботов: скоро ли рядом ударит молния. Возвращает Y места удара или NAN, если опасности нет.
func lightning_threat_y(pos: Vector2) -> float:
	for st in strikes:
		var target: Vector2 = st["target"]
		if C.ring_dist(target, pos) < C.LIGHTNING_RADIUS + 60.0:
			return target.y
	return NAN


# ---------------- Бомба ----------------

## Кнопка видна, пока игрок сидит на лежаке или погиб (тогда бросок дороже).
func _update_bomb_button() -> void:
	var show_it: bool = state == State.PLAYING and player != null and (player.on_lounger() or not player.is_alive())
	bomb_button.visible = show_it and not C.BOMB_SLINGSHOT
	if not show_it or C.BOMB_SLINGSHOT:
		aiming = false
		return
	bomb_button.text = ""  # кнопка — значок бомбы, подпись рисуется в _draw_bomb_btn
	if aiming:
		bomb_button.disabled = false
	elif player.bomb_cd > 0.0:
		bomb_button.disabled = true
	else:
		bomb_button.disabled = player.score < bomb_cost(player)
	# доступная кнопка мягко пульсирует, чтобы её было видно сразу
	var pulse := 1.0 + (0.06 * sin(time_passed * 6.0) if not bomb_button.disabled and not aiming else 0.0)
	bomb_button.pivot_offset = bomb_button.size * 0.5
	bomb_button.queue_redraw()  # для мигающего значка бесплатной бомбы
	bomb_button.scale = Vector2.ONE * pulse


## Нажатие на кнопку: включает выбор места (повторное нажатие — отмена).
func _on_bomb_button() -> void:
	sfx.play("click", 0.0, 0.0)
	aiming = not aiming
	aim_shown = false
	aim_held = false


## Значение «база × ставка раунда», округлённое до 10 (цены и награды оружия).
func by_rate(base: float) -> int:
	return int(roundf(base * points_rate / 10.0)) * 10


## Цена ракеты сейчас.
func rocket_cost() -> int:
	return by_rate(C.ROCKET_COST)


## Обычная цена броска (база × ставка; после гибели — × BOMB_DEAD_COST_MULT). От неё считается награда.
func bomb_price(s: Node2D) -> int:
	return by_rate(C.BOMB_COST) * (C.BOMB_DEAD_COST_MULT if not s.is_alive() else 1)


## Сколько бросок стоит сейчас: первая бомба раунда бесплатная.
func bomb_cost(s: Node2D) -> int:
	return 0 if s.free_bomb else bomb_price(s)


## Прицеливание: круг взрыва следует за мышью или пальцем.
## Мышь: бросок по клику. Палец: прижал — видишь круг, водишь — двигаешь, отпустил — бросок.
func _aim_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion:
		aim_screen = event.position
		aim_pos = (make_input_local(event) as InputEventMouseMotion).position
		aim_shown = true
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		aim_screen = event.position
		aim_pos = (make_input_local(event) as InputEventMouseButton).position
		aim_shown = true
		if event.pressed:
			aim_held = true
		elif aim_held:
			aim_held = false
			if _aim_ok(aim_pos):
				aiming = false
				_act("bomb", aim_pos)
			else:
				_add_floater(aim_pos, "Только в море!", Color(0.9, 0.9, 0.9))


## Бомбу можно бросить только в море — между валом и линией прибоя
## (и не туда, где море сейчас закрыто «прилипшим» к низу экрана пляжем).
func _aim_ok(p: Vector2) -> bool:
	return p.y > wall_y and p.y < C.SHORE_Y + beach_dy()


# ---------------- Рогатка ----------------

## Можно ли сейчас стрелять из рогатки: игрок на лежаке или погиб (но не выбыл).
func _sling_ready() -> bool:
	return state == State.PLAYING and player != null and (player.on_lounger() or (not player.is_alive() and not player.is_out()))


## Точка покоя резинки в координатах поля (рогатка «прилипает» к низу экрана вместе с пляжем).
func _sling_rest() -> Vector2:
	return Vector2(C.SLING_X, C.SLING_Y + beach_dy())


## Та же точка на экране (куда касается палец).
func _sling_screen() -> Vector2:
	return get_viewport().canvas_transform * _sling_rest()


## Куда упадёт бомба при текущем натяжении: направление — против натяжения,
## дальность — от натяжения (полное натяжение прямо вниз — до самого вала).
func _sling_target() -> Vector2:
	var n := clampf((sling_pull.length() - C.SLING_MIN_PULL) / (C.SLING_MAX_PULL - C.SLING_MIN_PULL), 0.0, 1.0)
	var reach := C.SHORE_Y - (wall_y + C.WALL_GAP)
	var dist := lerpf(150.0, reach, n)
	var t := Vector2(C.SLING_X, C.SHORE_Y) - sling_pull.normalized() * dist
	t.y = maxf(t.y, wall_y + 20.0)
	return t


## Высота дуги: дальний бросок — выше.
func _sling_arc_height(from: Vector2, to: Vector2) -> float:
	return C.SLING_ARC_HEIGHT * clampf(from.distance_to(to) / 1200.0, 0.3, 1.0)


func _sling_input(event: InputEvent) -> bool:
	if not _sling_ready():
		sling_drag = false
		return false
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed:
			if event.position.distance_to(_sling_screen()) > C.SLING_GRAB_RADIUS:
				return false
			if player.score < bomb_cost(player):
				_add_floater(_sling_rest() + Vector2(0, -120), "Не хватает очков", Color(0.9, 0.9, 0.9))
				return true
			sling_drag = true
			sling_pull = Vector2.ZERO
			sfx.play("click", 0.0, 0.0)
			return true
		if sling_drag:
			sling_drag = false
			if sling_pull.length() >= C.SLING_MIN_PULL:
				var t := _sling_target()
				if _aim_ok(t):
					_act("bomb", t)
				else:
					_add_floater(t, "Только в море!", Color(0.9, 0.9, 0.9))
			sling_pull = Vector2.ZERO
			return true
	elif event is InputEventMouseMotion and sling_drag:
		sling_pull = (event.position - _sling_screen()).limit_length(C.SLING_MAX_PULL)
		return true
	return false


## Большая деревянная рогатка у лежака, резинка, бомба в кожанке; пока тянешь — дуга полёта и прицел.
func _draw_slingshot(ci: CanvasItem) -> void:
	if not _sling_ready():
		return
	var rest := _sling_rest()
	var wood := Color(0.55, 0.33, 0.15)
	var dark := Color(0.35, 0.2, 0.08)
	var left := rest + Vector2(-46, -6)
	var right := rest + Vector2(46, -6)
	var fork := rest + Vector2(0, 60)
	var foot := rest + Vector2(0, 150)
	# ствол и рожки
	ci.draw_line(foot, fork, dark, 26.0)
	ci.draw_line(foot, fork, wood, 18.0)
	for tip in [left, right]:
		ci.draw_line(fork, tip, dark, 22.0)
		ci.draw_line(fork, tip, wood, 15.0)
		ci.draw_circle(tip, 11.0, dark)
	var affordable: bool = player.score >= bomb_cost(player)
	var pouch := rest
	if sling_drag:
		pouch = rest + sling_pull  # резинка тянется за пальцем (на экране и в поле сдвиг одинаковый)
	# резинка: задняя половина, бомба, передняя половина
	var band := Color(0.25, 0.12, 0.06)
	ci.draw_line(right, pouch, band, 7.0)
	var a := 1.0
	if bomb_cost(player) == 0 and not sling_drag:
		a = 0.55 + 0.45 * sin(time_passed * 9.0)  # первая бомба бесплатная — мигает
	if not affordable:
		a = 0.35
	_draw_bomb_icon_on(ci, pouch, 1.0, a)
	ci.draw_line(left, pouch, band, 7.0)
	# подпись: цена или «даром»
	var cost := bomb_cost(player)
	var cap := "даром" if cost == 0 else str(cost)
	var cy := foot.y + 28.0
	ci.draw_string_outline(font, Vector2(rest.x - 80, cy), cap, HORIZONTAL_ALIGNMENT_CENTER, 160, 30, 7, Color(0, 0, 0, 0.85))
	ci.draw_string(font, Vector2(rest.x - 80, cy), cap, HORIZONTAL_ALIGNMENT_CENTER, 160, 30, Color.WHITE if affordable else Color(0.7, 0.7, 0.7))
	if not sling_drag or sling_pull.length() < C.SLING_MIN_PULL:
		return
	# дуга полёта пунктиром и зона падения с прицелом
	var t := _sling_target()
	var ok := _aim_ok(t)
	var h := _sling_arc_height(rest, t)
	for i in range(1, 16):
		var k := i / 16.0
		var p := rest.lerp(t, k) - Vector2(0, sin(PI * k) * h)
		ci.draw_circle(p, lerpf(7.0, 4.0, k), Color(1, 1, 1, 0.9) if ok else Color(0.7, 0.7, 0.7, 0.7))
	var r := C.BOMB_RADIUS
	if ok:
		ci.draw_circle(t, r, Color(1, 0.15, 0.1, 0.18))
		ci.draw_arc(t, r, 0, TAU, 48, Color(1, 0.2, 0.15, 0.9), 4.0)
		var col := Color(1, 1, 1, 0.95)
		ci.draw_arc(t, r * 0.45, 0, TAU, 32, col, 3.0)
		for d in [Vector2.RIGHT, Vector2.LEFT, Vector2.UP, Vector2.DOWN]:
			ci.draw_line(t + d * r * 0.2, t + d * r * 0.85, col, 3.0)
		ci.draw_circle(t, 4.0, Color(1, 0.2, 0.15))
	else:
		ci.draw_arc(t, r, 0, TAU, 40, Color(0.7, 0.7, 0.7, 0.8), 3.0)
		ci.draw_line(t + Vector2(-21, -21), t + Vector2(21, 21), Color(0.9, 0.2, 0.2), 6.0)
		ci.draw_line(t + Vector2(-21, 21), t + Vector2(21, -21), Color(0.9, 0.2, 0.2), 6.0)


## Значок бомбы на любом слое (рогатка рисуется не на общем слое эффектов).
func _draw_bomb_icon_on(ci: CanvasItem, c: Vector2, size: float, a: float) -> void:
	var k := size * C.OBJECT_SCALE * 1.2
	ci.draw_circle(c, 17.0 * k, Color(0.08, 0.08, 0.1, a))
	ci.draw_circle(c + Vector2(-6, -6) * k, 5.0 * k, Color(1, 1, 1, 0.35 * a))
	ci.draw_rect(Rect2(c + Vector2(-4, -22) * k, Vector2(8, 6) * k), Color(0.25, 0.25, 0.28, a))
	ci.draw_line(c + Vector2(0, -22) * k, c + Vector2(7, -31) * k, Color(0.75, 0.6, 0.35, a), 3.0 * k)
	ci.draw_circle(c + Vector2(8, -33) * k, (4.0 + 2.0 * sin(time_passed * 30.0)) * k, Color(1, 0.75, 0.15, a))


## Бросок бомбы любым серфером (игроком или ботом).
func _throw_bomb(thrower: Node2D, target: Vector2) -> void:
	var cost := bomb_cost(thrower)
	var price := bomb_price(thrower)
	thrower.free_bomb = false
	var mult: float = C.BOMB_DEAD_REWARD_MULT if not thrower.is_alive() else C.BOMB_REWARD_MULT
	thrower.score -= cost
	thrower.stats["bomb_spent"] += cost
	thrower.stats["bombs"] += 1
	thrower.bomb_cd = C.BOMB_COOLDOWN
	rs.on_buy(thrower, "бомба", cost)
	target.x = C.wrap_x(target.x)  # поле кольцевое
	var bomb := {"target": target, "t": 0.0, "reward": price * mult, "thrower": thrower}
	if C.BOMB_SLINGSHOT and thrower == player and not Net.is_server():
		bomb["from"] = _sling_rest()  # бомба игрока летит по дуге от рогатки
	bombs.append(bomb)
	snd("bomb_throw", thrower, 2.0)
	_add_floater(Vector2(C.lane_x(thrower.lane), C.LOUNGER_Y - 60.0 + beach_dy()), "Бесплатно!" if cost == 0 else "−%d" % cost, Color(1, 0.6, 0.3))


## Боты тоже бросают бомбы: с лежака или после гибели, в серферов в воде (и в игрока).
## Целятся с упреждением — туда, где цель окажется к моменту взрыва, — но с ошибкой.
func _bot_bombs(delta: float) -> void:
	for bot in surfers:
		if not bot.is_bot or bot.is_out():
			continue
		var can_throw: bool = (bot.on_lounger() or not bot.is_alive()) and bot.bomb_cd <= 0.0 \
				and bot.score >= bomb_cost(bot)
		if not can_throw or randf() >= C.BOT_BOMB_CHANCE * delta:
			continue
		var targets := surfers.filter(func(s): return s != bot and s.in_water())
		if targets.is_empty():
			continue
		# чаще целятся в лидера, во «врага» и в тех, у кого разогнана серия
		var total := 0.0
		for t in targets:
			total += _prey_weight(bot, t)
		var roll := randf() * total
		var victim = targets[0]
		for t in targets:
			roll -= _prey_weight(bot, t)
			if roll <= 0.0:
				victim = t
				break
		var lead := Vector2(0.0, victim.velocity_y() * C.BOMB_FALL_TIME)
		var miss := Vector2(randf_range(-1.0, 1.0), randf_range(-1.0, 1.0)) * C.BOT_BOMB_AIM_ERROR
		var target: Vector2 = victim.position + lead + miss
		target.y = clampf(target.y, wall_y + 15.0, C.SHORE_Y - 15.0)
		_throw_bomb(bot, target)


func _update_bombs(delta: float) -> void:
	for s in surfers:
		s.bomb_cd = maxf(s.bomb_cd - delta, 0.0)
	_bot_bombs(delta)
	for b in bombs.duplicate():
		b["t"] += delta
		if b["t"] < C.BOMB_FALL_TIME:
			continue
		bombs.erase(b)
		var pos: Vector2 = b["target"]
		var thrower: Node2D = b["thrower"]
		var reward := 0.0
		var hit := false
		for s in surfers:
			if s != thrower and s.in_water() and C.ring_dist(s.position, pos) < C.BOMB_RADIUS:
				var mult := _weapon_kill_mult(thrower, s)
				if _eliminate(s, "Бум!", "Тебя подорвал\n%s!" % thrower.display_name, thrower):
					reward += b["reward"] * mult
					hit = true
		if hit:
			thrower.stats["bomb_hits"] += 1
		if reward > 0.0:
			thrower.score += int(reward)
			thrower.stats["bomb_won"] += int(reward)
			_add_floater(Vector2(C.lane_x(thrower.lane), C.LOUNGER_Y - 60.0 + beach_dy()), "Попал! +%d" % int(reward), Color(0.4, 1.0, 0.4))
		# на месте взрыва — ник того, кто бросил
		_add_floater(pos + Vector2(0, -C.BOMB_RADIUS * 0.6), "Бомба: %s" % thrower.display_name, Color(1, 0.6, 0.2))
		fx("bomb", pos)
		snd("explosion", null, -2.0)


## Множитель очков в точке: зона x1…x128, а внутри золотой зоны — всегда x256.
func points_mult_at(y: float) -> int:
	var zone := zone_at(y)
	if zone < 0:
		return 0
	if gold_active():
		var span := gold_span()
		if y >= span.x and y <= span.y:
			return C.GOLD_POINTS
	return C.ZONE_POINTS[zone]


func zone_height(zone: int) -> float:
	return zone_y[zone] - zone_y[zone + 1]


func zone_at(y: float) -> int:
	if y >= C.SHORE_Y:
		return -1
	for i in range(C.ZONES - 1, -1, -1):
		if y <= zone_y[i]:
			return i
	return 0


func danger_near(pos: Vector2, dist: float) -> bool:
	for sh in sharks:
		if sh.is_visible_threat() and C.ring_dist(sh.position, pos) < dist:
			return true
	return false


## Значение настройки при текущей сложности: pair = [в начале, на пике].
func by_difficulty(pair: Array) -> float:
	return lerpf(pair[0], pair[1], difficulty)


## Сколько акул сейчас должно быть в зоне.
func shark_quota(zone: int) -> int:
	if zone_height(zone) < C.ZONE_MIN_HEIGHT:
		return 0
	return roundi(lerpf(C.SHARK_QUOTA_START[zone], C.SHARK_QUOTA_PEAK[zone], difficulty))


func _spawn_sharks(delta: float) -> void:
	shark_timer -= delta
	if shark_timer > 0.0:
		return
	# Ищем зону, где сильнее всего не хватает акул до квоты (при равенстве — случайную)
	var counts := []
	counts.resize(C.ZONES)
	counts.fill(0)
	for sh in sharks:
		counts[sh.zone] += 1
	var best_zone := -1
	var best_lack := 0
	for i in C.ZONES:
		var lack: int = shark_quota(i) - counts[i]
		if lack > best_lack or (lack == best_lack and lack > 0 and randf() < 0.5):
			best_zone = i
			best_lack = lack
	if best_zone < 0:
		return  # все квоты заполнены
	shark_timer = by_difficulty(C.SHARK_SPAWN_INTERVAL) * randf_range(0.7, 1.3)
	var sh := SharkScript.new()
	sh.net_id = _next_id
	_next_id += 1
	add_child(sh)
	sh.setup(self, best_zone, randf_range(0.15, 0.85), randf() < 0.5)
	sharks.append(sh)
	rs.count("Акула", false)


func _check_bites() -> void:
	for sh in sharks:
		if not sh.can_bite():
			continue
		for s in surfers:
			if s.in_water() and C.ring_dist(s.position, sh.position) < C.BITE_RADIUS:
				_kill(s)


func _kill(s: Node2D) -> void:
	_eliminate(s, "Ам!", "Тебя съели!")


## Серфер слишком долго касался вала волн.
func wash_away(s: Node2D) -> void:
	_eliminate(s, "Смыло!", "Тебя смыло волной!")


## Множитель награды за убийство оружием: лидер ×2, месть ×1,5 (перемножаются).
## Заодно показывает надписи «Лидер сбит!» и «Месть!».
func _weapon_kill_mult(killer: Node2D, victim: Node2D) -> float:
	if victim.is_invulnerable():
		return 0.0
	var mult := 1.0
	if victim == leader:
		mult *= C.LEADER_REWARD_MULT
		_add_floater(victim.position + Vector2(0, -150), "Лидер сбит!", Color(1, 0.85, 0.2))
		snd("leader", killer)
	if killer.nemesis == victim:
		mult *= C.REVENGE_REWARD_MULT
		killer.nemesis = null
		_add_floater(victim.position + Vector2(0, -100), "Месть!", Color(1, 0.35, 0.3))
		snd("revenge", killer)
	return mult


## Звук гибели: по причине (у взрывов и молнии свой звук уже прозвучал) и отдельный — если погиб игрок.
func _death_sound(s: Node2D, cause: String) -> void:
	match cause:
		"Ам!", "Ам!!!":
			snd("bite", s)
		"Вжух!":
			snd("tornado_hit", s)
		"Смыло!":
			snd("splash", s)
	snd_me(s, "player_die")


## Гибель серфера. killer — кто убил оружием (для мести). Возвращает false, если серфер бессмертен.
func _eliminate(s: Node2D, floater_text: String, _player_message: String, killer: Node2D = null) -> bool:
	if s.is_invulnerable():
		rs.on_save(s)
		return false  # бессмертие от кубка или рывка — никакие угрозы не страшны
	var steal := 0  # сколько ступеней серии заберёт убийца
	if killer:
		s.nemesis = killer
		if killer.in_water():
			steal = C.STREAK_STEAL_STEPS_RICH if s.streak_mult() >= C.STREAK_STEAL_RICH else C.STREAK_STEAL_STEPS
	death_marks.append({"lane": s.lane, "x": s.position.x, "off": s.position.y - wall_y})
	rs.on_death(s, floater_text, killer)
	s.stats["deaths"] += 1
	s.stats["causes"][floater_text] = s.stats["causes"].get(floater_text, 0) + 1
	var loot := 0
	if killer:
		killer.stats["kills_bomb" if floater_text == "Бум!" else "kills_rocket"] += 1
		loot = int(s.score * C.LOOT_SHARE)  # добыча: часть счёта жертвы уходит убийце
		if loot > 0:
			s.score -= loot
			killer.score += loot
			s.stats["loot_lost"] = s.stats.get("loot_lost", 0) + loot
			killer.stats["loot_won"] = killer.stats.get("loot_won", 0) + loot
			var at: Vector2 = killer.position if killer.in_water() else Vector2(C.lane_x(killer.lane), C.LOUNGER_Y - 110.0 + beach_dy())
			_add_floater(at + Vector2(0, -40), "Добыча +%d" % loot, Color(1, 0.85, 0.2))
	var lost: float = s.die()
	s.stats["death_penalty"] += lost
	if steal > 0:
		killer.add_streak_steps(steal)
	_death_sound(s, floater_text)
	var text := floater_text if lost + loot < 1.0 else "%s −%d" % [floater_text, int(lost) + loot]
	_add_floater(s.position, text, Color(1, 0.3, 0.3))
	death_screen_to(s, floater_text, killer.display_name if killer else "")
	return true


# ---------------- Ракеты ----------------

## Кнопка «Ракета» видна, пока игрок на пляже или на лежаке.
func _update_rocket_ui() -> void:
	rockets_label.visible = player != null
	if player == null:
		rocket_button.visible = false
		return
	rockets_label.text = "Ракеты: %d/%d" % [player.rockets, C.ROCKET_MAX]
	var on_land: bool = state == State.PLAYING and player.is_alive() and not player.in_water()
	rocket_button.visible = on_land
	if not on_land:
		return
	rocket_button.text = ""  # кнопка — значок ракеты, подпись рисуется в _draw_rocket_btn
	rocket_button.disabled = player.rockets >= C.ROCKET_MAX or player.score < rocket_cost()
	rocket_button.queue_redraw()


func _on_buy_rocket() -> void:
	_act("buy")


## Покупка ракеты на пляже (кнопкой игрока; на сервере — по просьбе клиента).
func _buy_rocket(s: Node2D) -> void:
	if not s.is_alive() or s.in_water() or s.rockets >= C.ROCKET_MAX or s.score < rocket_cost():
		return
	s.score -= rocket_cost()
	s.stats["rocket_spent"] += rocket_cost()
	s.rockets += 1
	rs.on_buy(s, "ракета", rocket_cost())
	snd_me(s, "buy")
	_add_floater(Vector2(C.lane_x(s.lane), C.LOUNGER_Y - 60.0 + beach_dy()), "Ракета! −%d" % rocket_cost(), Color(1, 0.6, 0.3), s)


## Выстрел ракетой вбок (dir = −1 влево, +1 вправо) — только из воды.
func _fire_rocket(s: Node2D, dir: float) -> void:
	if not s.in_water():
		return
	if s.rockets <= 0:
		_add_floater(s.position + Vector2(0, -60), "Нет ракет", Color(0.85, 0.85, 0.85), s)
		snd_me(s, "no_ammo")
		return
	s.rockets -= 1
	s.stats["rockets"] += 1
	var start := s.position + Vector2(dir * 45.0, 0.0)
	start.x = C.wrap_x(start.x)
	rocket_shots.append({"pos": start, "dir": dir, "owner": s, "path": 45.0})
	snd("rocket_launch", s)


## Насколько боту хочется сбить этого соперника: лидер и «враг» — втрое, разогнанная серия — тоже.
func _prey_weight(bot: Node2D, s: Node2D) -> float:
	var w: float = 1.0 + (s.streak_mult() - 1.0) * 2.0
	if s == leader:
		w *= 3.0
	if bot.nemesis == s:
		w *= 3.0
	return w


## Для охотника: самый «ценный» соперник в воде.
func bot_prey(bot: Node2D) -> Node2D:
	var best: Node2D = null
	var best_w := 0.0
	for s in surfers:
		if s == bot or not s.in_water() or s.is_invulnerable():
			continue
		var w := _prey_weight(bot, s)
		if w > best_w:
			best = s
			best_w = w
	return best


## Награда стрелку: очки сразу в счёт, всплывающая надпись над ним.
func _weapon_reward(s: Node2D, amount: int, text: String) -> void:
	if amount <= 0:
		return
	s.score += amount
	s.stats["rocket_won"] = s.stats.get("rocket_won", 0) + amount
	_add_floater(s.position + Vector2(0, -70), text % amount, Color(0.4, 1.0, 0.4))


## Столько секунд текущего дохода серфера (зона × ставка × серия).
func _income_reward(s: Node2D, seconds: float) -> int:
	return int(points_mult_at(s.position.y) * points_rate * s.streak_mult() * seconds)


## Боты стреляют ракетами: в соперника — с упреждением (куда он доплывёт, пока летит ракета),
## выбирая самого ценного; в кусающую акулу на своей линии — для защиты.
func _bot_rockets(delta: float) -> void:
	for bot in surfers:
		if not bot.is_bot or not bot.in_water() or bot.rockets <= 0:
			continue
		var chance: float = C.BOT_ROCKET_CHANCE_HUNTER if bot.persona == "hunter" else C.BOT_ROCKET_CHANCE
		if randf() >= chance * delta:
			continue
		var best_dir := 0.0
		var best_w := 0.0
		for s in surfers:
			if s == bot or not s.in_water() or s.is_invulnerable():
				continue
			var dx := C.wrap_dx(s.position.x, bot.position.x)
			if absf(dx) > C.ROCKET_RANGE:
				continue
			var fly_time := absf(dx) / C.ROCKET_SPEED
			var future_y: float = s.position.y + s.velocity_y() * fly_time
			if absf(future_y - bot.position.y) > C.BOT_ROCKET_AIM:
				continue
			var w := _prey_weight(bot, s)
			if w > best_w:
				best_w = w
				best_dir = signf(dx)
		if best_dir == 0.0:
			# защита: кусающая акула плывёт на бота по его линии
			for sh in sharks:
				var sdx := C.wrap_dx(sh.position.x, bot.position.x)
				if sh.bites_soon(0.5) and absf(sh.position.y - bot.position.y) < 30.0 \
						and absf(sdx) < 260.0 and signf(sdx) != sh.dir:
					best_dir = signf(sdx)
					break
		if best_dir != 0.0:
			_fire_rocket(bot, best_dir)


## Боты на берегу докупают ракеты: охотник — всегда, остальные — если очков с запасом.
func _bot_buy_rockets() -> void:
	for bot in surfers:
		if not bot.is_bot or not bot.is_alive() or bot.in_water() or bot.rockets >= C.ROCKET_MAX:
			continue
		var reserve := 1.0 if bot.persona == "hunter" else 3.0
		if bot.score >= rocket_cost() * reserve:
			bot.score -= rocket_cost()
			bot.stats["rocket_spent"] += rocket_cost()
			bot.rockets += 1
			rs.on_buy(bot, "ракета", rocket_cost())


## Для ботов: куда рвануть, если прямо сейчас что-то ударит. −1 — вверх, +1 — вниз, 0 — угрозы нет.
func bot_dodge_dir(s: Node2D) -> float:
	var p: Vector2 = s.position
	var threat := Vector2.INF
	for sh in sharks:
		if sh.bites_soon(0.3) and C.ring_dist(sh.position, p) < C.BITE_RADIUS + 35.0:
			threat = sh.position
			break
	if threat == Vector2.INF:
		for b in bombs:
			if b["t"] > C.BOMB_FALL_TIME - 0.35 and b["thrower"] != s and C.ring_dist(b["target"], p) < C.BOMB_RADIUS + 10.0:
				threat = b["target"]
				break
	if threat == Vector2.INF:
		for st in strikes:
			if st["t"] > C.LIGHTNING_WARN - 0.35 and C.ring_dist(st["target"], p) < C.LIGHTNING_RADIUS + 10.0:
				threat = st["target"]
				break
	if threat == Vector2.INF and big_shark and (big_shark.is_jumping() or (big_shark.is_warning() and big_shark.vis_timer < 0.3)):
		if big_shark.in_hit_zone(p):
			threat = big_shark.position
	if threat == Vector2.INF:
		for r in rocket_shots:
			var rdx := C.wrap_dx(p.x, r["pos"].x)
			if r["owner"] != s and absf(r["pos"].y - p.y) < C.ROCKET_HIT + 10.0 and rdx * r["dir"] > 0.0 and absf(rdx) < 220.0:
				threat = r["pos"]
				break
	if threat == Vector2.INF and tornado_band_alive():
		var ty := tornado_y()
		if absf(p.y - ty) < C.TORNADO_BAND * 0.5 + 21.0:
			for t in tornadoes:
				var ahead: float = C.wrap_dx(p.x, t["x"]) * t["dir"]
				if t["warn"] <= 0.0 and ahead > -C.TORNADO_RADIUS and ahead < C.TORNADO_RADIUS + tornado_speed() * 0.3:
					threat = Vector2(t["x"], ty)
					break
	if threat == Vector2.INF:
		return 0.0
	# у вала — только вниз; иначе — прочь от угрозы по вертикали
	if p.y < wall_y + C.WALL_GAP + 190.0:
		return 1.0
	return -1.0 if threat.y >= p.y else 1.0


## Полёт ракет: первая активная акула или соперник на пути — уничтожены, ракета тоже.
func _update_rockets(delta: float) -> void:
	for r in rocket_shots.duplicate():
		var step: float = C.ROCKET_SPEED * delta
		r["pos"] = Vector2(C.wrap_x(r["pos"].x + r["dir"] * step), r["pos"].y)
		r["path"] += step
		var pos: Vector2 = r["pos"]
		var shooter: Node2D = r["owner"]
		var hit := false
		for sh in sharks.duplicate():
			if sh.can_bite() and C.ring_dist(sh.position, pos) < C.ROCKET_HIT + 20.0:
				sharks.erase(sh)
				sh.queue_free()
				_add_floater(pos + Vector2(0, -50), "Акула сбита!", Color(1, 0.6, 0.3))
				shooter.stats["sharks_shot"] += 1
				_weapon_reward(shooter, _income_reward(shooter, C.SHARK_KILL_SECONDS), "Акула! +%d")
				hit = true
				break
		if not hit and big_shark and big_shark.is_jumping() and big_shark.in_hit_zone(pos):
			big_shark.queue_free()
			big_shark = null
			_add_floater(pos + Vector2(0, -80), "Большая акула сбита!", Color(1, 0.6, 0.3))
			shooter.stats["sharks_shot"] += 1
			_weapon_reward(shooter, _income_reward(shooter, C.BIG_SHARK_KILL_SECONDS), "Большая акула! +%d")
			hit = true
		if not hit:
			for s in surfers:
				if s != shooter and s.in_water() and C.ring_dist(s.position, pos) < C.ROCKET_HIT:
					var kill_mult := _weapon_kill_mult(shooter, s)  # заодно надписи «Лидер сбит!» / «Месть!»
					if _eliminate(s, "Ракета!", "Тебя сбил ракетой\n%s!" % shooter.display_name, shooter):
						_weapon_reward(shooter, int(by_rate(C.ROCKET_KILL_REWARD) * kill_mult), "Сбит! +%d")
						fx("boom", s.position)  # серфера сбило — большой взрыв на его месте
					hit = true
					break
		if hit:
			shooter.stats["rocket_hits"] += 1
			snd("rocket_hit", shooter, 3.0)
			fx("rocket", pos)
		if hit or r["path"] >= C.ROCKET_RANGE:  # долетела до 2-й соседней дорожки
			rocket_shots.erase(r)


# ---------------- Сундуки и кубки ----------------

func _spawn_pickup(kind: String) -> void:
	var pk := ChestScript.new()
	pk.kind = kind
	pk.position = Vector2(randf_range(90.0, C.W - 90.0), randf_range(wall_y + 120.0, C.SHORE_Y - 60.0))
	pk.net_id = _next_id
	_next_id += 1
	add_child(pk)
	pickups.append(pk)
	rs.count("Кубок" if kind == "trophy" else "Сундук", false)


func _update_pickups(delta: float) -> void:
	# сундуки — по таймеру, не дожидаясь, пока исчезнет прошлый
	chest_timer -= delta
	if chest_timer <= 0.0:
		chest_timer = randf_range(C.CHEST_INTERVAL[0], C.CHEST_INTERVAL[1])
		_spawn_pickup("chest")
	# кубок — только когда прошлого уже нет
	if not pickups.any(func(pk): return pk.kind == "trophy"):
		trophy_timer -= delta
		if trophy_timer <= 0.0:
			_spawn_pickup("trophy")
	for pk in pickups.duplicate():
		pk.tick(delta)
		if pk.age >= pk.life:
			_remove_pickup(pk)
		elif pk.age >= pk.bot_time:
			var bots := surfers.filter(func(s): return s.is_bot and s.is_alive())
			if bots.is_empty():
				pass  # ботов нет (все места — живые игроки): предмет ждёт тапа до конца жизни
			else:
				var collectors := bots.filter(func(s): return s.persona == "collector")
				if not collectors.is_empty() and randf() < C.BOT_COLLECTOR_SHARE:
					_collect(pk, collectors[0])
				else:
					_collect(pk, bots.pick_random())


## Серфер забрал предмет: сундук — очки, кубок — бессмертие.
func _collect(pk: Node2D, s: Node2D) -> void:
	if pk.kind == "trophy":
		s.invuln = C.TROPHY_INVULN
		s.stats["trophies"] += 1
		rs.on_pickup(s, "кубок", 0)
		_add_floater(pk.position, "%s: бессмертие %d с!" % [s.display_name, int(C.TROPHY_INVULN)], Color(1, 0.9, 0.3))
		snd("trophy", s, 0.0, 0.0)
	else:
		var reward := chest_reward()
		s.score += reward
		s.stats["chest"] += reward
		s.stats["chests"] += 1
		rs.on_pickup(s, "сундук", reward)
		_add_floater(pk.position, "%s +%d" % [s.display_name, reward], Color(1, 0.85, 0.2))
		snd("coins", s)
	_remove_pickup(pk)


## Награда за сундук: очки/с в зоне x128 прямо сейчас × CHEST_REWARD_MULT.
func chest_reward() -> int:
	return int(C.ZONE_POINTS[C.ZONES - 1] * points_rate * C.CHEST_REWARD_MULT)


func _remove_pickup(pk: Node2D) -> void:
	if pk.kind == "trophy":
		trophy_timer = randf_range(C.TROPHY_INTERVAL[0], C.TROPHY_INTERVAL[1])
	pickups.erase(pk)
	pk.queue_free()


func _end_round() -> void:
	state = State.RESULTS
	for s in surfers:
		s.finish()
		s.queue_redraw()
	var ranking := surfers.duplicate()
	ranking.sort_custom(func(a, b): return a.score > b.score)
	rs.finish(ranking)
	if Net.is_server():
		return
	_show_results(ranking)


## Окно итогов, монеты за место, салют победителю (одиночная игра и клиент).
func _show_results(ranking: Array) -> void:
	var lines := PackedStringArray(["ИТОГИ РАУНДА", ""])
	for i in ranking.size():
		var s = ranking[i]
		var prize := 0
		if i < C.PRIZES.size() and int(s.score) > 0:
			prize = C.PRIZES[i]
		var line := "%d. %s — %d" % [i + 1, s.display_name, int(s.score)]
		if prize > 0:
			line += "  (+%d монет)" % prize
		lines.append(line)
		if s == player and prize > 0:
			coins += prize
			_save_coins()

	sfx.play("win" if ranking[0] == player else "lose", 0.0, 0.0)
	sfx.play("end_gong", -6.0, 0.0)
	if int(ranking[0].score) > 0:
		winner_lane = ranking[0].lane
	result_label.text = "\n".join(lines)
	if OS.get_cmdline_user_args().has("autoround"):
		start_round.call_deferred()  # для замеров: следующий раунд сразу, без кнопки
	result_panel.show()
	countdown_label.hide()
	_update_coins_label()


# ---------------- Эффекты и сообщения ----------------

## Крупная надпись по центру. Короткие («GO!») — огромным шрифтом, длинные — поменьше.
func _show_message(text: String, duration: float, font_size: int = 84) -> void:
	countdown_label.add_theme_font_size_override("font_size", font_size)
	countdown_label.text = text
	countdown_label.show()
	message_timer = duration


## Всплывающая надпись. only — увидит только этот серфер (свои подсказки).
func _add_floater(pos: Vector2, text: String, col: Color, only: Node2D = null) -> void:
	if Net.is_server():
		_events.append(["f", pos, text, col, _lane_of(only)])
	elif only == null or only == player:
		floaters.append({"pos": pos, "text": text, "life": 1.2, "color": col})


func _update_fireworks(delta: float) -> void:
	if winner_lane < 0:
		return
	firework_timer -= delta
	if firework_timer > 0.0:
		return
	firework_timer = 0.35
	var center := Vector2(C.lane_x(winner_lane) + randf_range(-75.0, 75.0), C.LOUNGER_Y - randf_range(150.0, 345.0))
	var col := Color.from_hsv(randf(), 0.8, 1.0)
	for k in 24:
		var vel := Vector2.from_angle(TAU * k / 24.0) * randf_range(180.0, 330.0)
		sparks.append({"pos": center, "vel": vel, "life": 1.0, "color": col})


func _update_effects(delta: float) -> void:
	_update_death_screen(delta)
	for r in rocket_shots:
		rocket_trail.append({"pos": r["pos"] - Vector2(r["dir"] * 34.0, 0.0), "life": C.ROCKET_TRAIL_LIFE})
	for t in rocket_trail:
		t["life"] -= delta
	rocket_trail = rocket_trail.filter(func(t): return t["life"] > 0.0)
	for b in booms:
		b["life"] -= delta
	booms = booms.filter(func(b): return b["life"] > 0.0)
	for sp in sparks:
		sp["pos"] += sp["vel"] * delta
		sp["vel"] += Vector2(0, 300) * delta
		sp["life"] -= delta
	sparks = sparks.filter(func(sp): return sp["life"] > 0.0)
	for f in floaters:
		f["pos"] += Vector2(0, -60) * delta
		f["life"] -= delta
	floaters = floaters.filter(func(f): return f["life"] > 0.0)


func _update_coins_label() -> void:
	coins_label.text = "Монеты: %d" % coins


func _load_coins() -> void:
	var cf := ConfigFile.new()
	if cf.load("user://save.cfg") == OK:
		coins = cf.get_value("player", "coins", 0)


func _save_coins() -> void:
	var cf := ConfigFile.new()
	cf.set_value("player", "coins", coins)
	cf.save("user://save.cfg")


func _pick_weighted(weights: Array) -> int:
	var total := 0.0
	for w in weights:
		total += w
	var r := randf() * total
	for i in weights.size():
		r -= weights[i]
		if r <= 0.0:
			return i
	return weights.size() - 1


# ---------------- Рисование (заглушки вместо спрайтов) ----------------

## Режим «expand»: на длинном телефоне или широком экране видимая область больше 1080×1920.
## Поле ставим по центру по горизонтали и прижимаем к низу (пляж внизу),
## а лишнее место сверху и по бокам занимают вал, вода и песок (рисуются с запасом EXTRA).
const EXTRA := 3000.0


## Камера: поле выше экрана, поэтому вид сдвигается вверх за игроком (cam_scroll — на сколько px).
## Пока игрок на пляже, на лежаке или погиб — камера внизу, у пляжа.
func _fit_to_screen(delta: float) -> void:
	var vp := get_viewport().get_visible_rect().size
	var base_y := vp.y - C.H  # смещение, при котором низ поля совпадает с низом экрана
	var max_scroll := maxf(-(wall_y - C.CAM_WALL_MARGIN) - base_y, 0.0)  # выше вала с запасом не поднимаемся
	if aiming and aim_shown:
		# прицел у края экрана — камера едет туда сама
		var push := 0.0
		if aim_screen.y < C.AIM_EDGE_TOP:
			push = 1.0 - aim_screen.y / C.AIM_EDGE_TOP
		elif aim_screen.y > vp.y - C.AIM_EDGE_BOTTOM:
			push = -(aim_screen.y - (vp.y - C.AIM_EDGE_BOTTOM)) / C.AIM_EDGE_BOTTOM
		cam_scroll = clampf(cam_scroll + clampf(push, -1.0, 1.0) * C.AIM_SCROLL_SPEED * delta, 0.0, max_scroll)
	elif sling_drag and sling_pull.length() >= C.SLING_MIN_PULL:
		# тянешь рогатку — камера едет так, чтобы точка падения была видна
		var want := clampf(vp.y * 0.35 - _sling_target().y - base_y, 0.0, max_scroll)
		cam_scroll = lerpf(cam_scroll, want, 1.0 - exp(-6.0 * delta))
	elif bombs.any(func(b): return b["thrower"] == player):
		# бомба игрока ещё летит — камера ждёт на месте броска, чтобы был виден взрыв
		cam_scroll = clampf(cam_scroll, 0.0, max_scroll)
	else:
		var target := 0.0
		if state == State.PLAYING and player and player.in_water():
			target = vp.y * C.CAM_PLAYER_AT - player.position.y - base_y
		target = clampf(target, 0.0, max_scroll)
		cam_scroll = lerpf(cam_scroll, target, 1.0 - exp(-C.CAM_SMOOTH * delta))
	var offset := Vector2((vp.x - C.W) * 0.5, base_y + cam_scroll)
	get_viewport().canvas_transform = Transform2D(0.0, offset)
	view_top = -offset.y  # верх экрана в координатах поля
	if aiming:
		aim_pos = aim_screen - offset  # прицел остаётся под пальцем, а поле едет под ним


## Пляж «прилипает» к низу экрана: когда камера поднята, полоса пляжа с лежаками
## рисуется выше на cam_scroll и накрывает нижний край моря. Берег в игре при этом не двигается.
func beach_dy() -> float:
	return -cam_scroll


func _draw() -> void:
	# зоны доходности
	for i in C.ZONES:
		var y_bottom: float = zone_y[i]
		var y_top: float = zone_y[i + 1]
		if y_bottom - y_top < 1.0:
			continue  # зону полностью вытеснили
		draw_rect(Rect2(-EXTRA, y_top, C.W + EXTRA * 2.0, y_bottom - y_top), C.ZONE_COLORS[i])
		var mid := (y_top + y_bottom) * 0.5
		if y_bottom - y_top < 45.0:
			continue  # зона сжалась валом — подпись не влезает
		draw_circle(Vector2(45, mid), 33, Color(1, 1, 1, 0.25))
		var label_size := 33 if C.ZONE_POINTS[i] < 100 else 26  # «x128» шире — шрифт поменьше
		draw_string(font, Vector2(12, mid + 10), "x%d" % C.ZONE_POINTS[i], HORIZONTAL_ALIGNMENT_CENTER, 66, label_size, Color.WHITE)

	# золотая зона x256 (мигает в последние 2 секунды)
	if gold_active() and (gold_timer > 2.0 or int(gold_timer * 6.0) % 2 == 0):
		var span := gold_span()
		var shimmer := 0.5 + 0.1 * sin(time_passed * 6.0)
		draw_rect(Rect2(0, span.x, C.W, span.y - span.x), Color(C.GOLD_COLOR, shimmer))
		draw_rect(Rect2(0, span.x, C.W, span.y - span.x), Color(1, 0.95, 0.6), false, 4.5)
		var gmid := (span.x + span.y) * 0.5
		draw_circle(Vector2(45, gmid), 33, Color(0.55, 0.35, 0.0, 0.8))
		draw_string(font, Vector2(12, gmid + 10), "x%d" % C.GOLD_POINTS, HORIZONTAL_ALIGNMENT_CENTER, 66, 26, Color.WHITE)
		draw_string(font, Vector2(C.W - 105, gmid + 15), "%d" % ceili(gold_timer), HORIZONTAL_ALIGNMENT_CENTER, 75, 42, Color.WHITE)

	# красная полоса торнадо на границе x32 и x64
	if tornado_band_alive():
		var ty := tornado_y()
		var band := Rect2(-EXTRA, ty - C.TORNADO_BAND * 0.5, C.W + EXTRA * 2.0, C.TORNADO_BAND)
		draw_rect(band, Color(0.95, 0.1, 0.1, 0.35 + 0.1 * sin(time_passed * 4.0)))
		draw_line(Vector2(-EXTRA, band.position.y), Vector2(C.W + EXTRA, band.position.y), Color(1, 0.35, 0.35, 0.9), 3.0)
		draw_line(Vector2(-EXTRA, band.end.y), Vector2(C.W + EXTRA, band.end.y), Color(1, 0.35, 0.35, 0.9), 3.0)

	# полоса игрока
	draw_rect(Rect2(C.LANE_W * C.PLAYER_LANE, wall_y, C.LANE_W, C.SHORE_Y - wall_y), Color(1, 1, 1, 0.08))

	# рябь на воде
	var y := wall_y + 90.0
	while y < C.SHORE_Y - 30.0:
		_draw_wave_line(self, y, 6.0, Color(1, 1, 1, 0.18), 3.0, y * 0.067)
		y += 105.0

	# вал волн
	draw_rect(Rect2(-EXTRA, -EXTRA, C.W + EXTRA * 2.0, wall_y + EXTRA), Color(0.87, 0.95, 0.98))
	for k in 5:
		_draw_wave_line(self, wall_y - k * 33.0, 15.0 + k * 3.0, Color(0.5, 0.71, 0.8), 4.5, k * 1.3)

	# места гибели
	for d in death_marks:
		var m := Vector2(d["x"], wall_y + d["off"])
		if m.y > C.SHORE_Y - 15.0:
			continue  # вал вытолкнул метку на берег — не рисуем
		draw_circle(m, 24, Color(1, 0.3, 0.2, 0.8))
		draw_line(m + Vector2(-13.5, -13.5), m + Vector2(13.5, 13.5), Color.WHITE, 6.0)
		draw_line(m + Vector2(-13.5, 13.5), m + Vector2(13.5, -13.5), Color.WHITE, 6.0)


## Пляж с лежаками — отдельный слой поверх моря, акул и плывущих серферов.
## Сдвинут на beach_dy(), чтобы всегда оставаться внизу экрана.
func _draw_beach() -> void:
	var b := beach_layer
	var dy := beach_dy()
	var shore := C.SHORE_Y + dy
	var ly := C.LOUNGER_Y + dy
	# песок и линия прибоя
	b.draw_rect(Rect2(-EXTRA, shore, C.W + EXTRA * 2.0, C.H - C.SHORE_Y + EXTRA), Color(0.95, 0.86, 0.65))
	_draw_wave_line(b, shore, 9.0, Color(1, 1, 1, 0.85), 6.0, 0.0)

	# лежаки со счётом
	for s in surfers:
		var cx := C.lane_x(s.lane)
		# лежак крупнее на OBJECT_SCALE — масштабируем вокруг его центра
		var pivot := Vector2(cx, ly + 67)
		b.draw_set_transform(pivot * (1.0 - C.OBJECT_SCALE), 0.0, Vector2.ONE * C.OBJECT_SCALE)
		var r := Rect2(cx - 78, ly + 15, 156, 105)
		b.draw_rect(r, Color(0.9, 0.62, 0.23) if s == player else Color(0.79, 0.42, 0.23))
		b.draw_rect(r, Color(0, 0, 0, 0.5), false, 4.5)
		b.draw_string(font, Vector2(cx - 78, ly + 78), str(int(s.score)), HORIZONTAL_ALIGNMENT_CENTER, 156, 45, Color.WHITE)
		b.draw_string(font, Vector2(cx - 78, ly + 111), s.display_name, HORIZONTAL_ALIGNMENT_CENTER, 156, 24, Color(0.15, 0.1, 0.05))
		# жизни: красные точки — оставшиеся, серые — потерянные
		for i in C.LIVES:
			var dot_col := Color(0.9, 0.15, 0.15) if i < s.lives else Color(0.3, 0.3, 0.3, 0.6)
			b.draw_circle(Vector2(cx - 63 + i * 21, ly + 30), 7.5, dot_col)
		if s.respawn_timer > 0.0:
			# отсчёт до возвращения на лежак
			b.draw_circle(Vector2(cx, ly - 12), 43, Color(0, 0, 0, 0.6))
			b.draw_string(font, Vector2(cx - 43, ly + 8), str(ceili(s.respawn_timer)), HORIZONTAL_ALIGNMENT_CENTER, 86, 55, Color.WHITE)
		elif s.is_out():
			b.draw_rect(r, Color(0, 0, 0, 0.45))  # выбыл — лежак затемнён
		if player and s == player.nemesis:
			b.draw_rect(r.grow(4.0), Color(1, 0.15, 0.15, 0.9), false, 5.0)  # лежак «врага»
		if s == leader and not s.visible:
			SurferScript.draw_crown(b, Vector2(cx, ly - 40), 2.0)  # лидер погиб — корона над лежаком
	b.draw_set_transform(Vector2.ZERO)


func _draw_wave_line(ci: CanvasItem, y: float, amp: float, col: Color, width: float, phase: float) -> void:
	var pts := PackedVector2Array()
	var x := -EXTRA
	while x <= C.W + EXTRA:
		pts.append(Vector2(x, y + sin(x * 0.02 + time_passed * 2.0 + phase) * amp))
		x += 18.0
	ci.draw_polyline(pts, col, width, true)


## Летящие бомбы: тонкий круг — зона взрыва, а толстое кольцо сжимается к центру —
## когда оно сойдётся в точку, бомба взорвётся. Сверху падает сама бомба.
func _draw_bombs() -> void:
	for b in bombs:
		for ox in C.ring_copies(b["target"].x, C.BOMB_RADIUS * 1.8):
			overlay.draw_set_transform(Vector2(ox, 0.0))
			_draw_bomb(b)
	overlay.draw_set_transform(Vector2.ZERO)


func _draw_bomb(b: Dictionary) -> void:
	var target: Vector2 = b["target"]
	var k: float = b["t"] / C.BOMB_FALL_TIME
	overlay.draw_circle(target, C.BOMB_RADIUS, Color(1, 0.15, 0.1, 0.12))
	overlay.draw_arc(target, C.BOMB_RADIUS, 0, TAU, 40, Color(1, 0.2, 0.15, 0.7), 3.0)
	var ring := lerpf(C.BOMB_RADIUS * 1.8, 0.0, k)
	if ring > 3.0:
		overlay.draw_arc(target, ring, 0, TAU, 40, Color(1, 0.1, 0.05, 0.6 + 0.4 * k), 6.0)
	_draw_bomb_icon(target, 1.0, 0.85)
	var k2 := C.OBJECT_SCALE
	if b.has("from"):
		# из рогатки: летит по дуге, тень скользит по воде
		var from: Vector2 = b["from"]
		var ground := from.lerp(target, k)
		var lift := sin(PI * k) * _sling_arc_height(from, target)
		overlay.draw_circle(ground, 14 * k2, Color(0, 0, 0, 0.25))
		var grow := 1.0 + 0.6 * sin(PI * k)
		overlay.draw_circle(ground - Vector2(0, lift), 18 * k2 * grow, Color(0.1, 0.1, 0.1))
		overlay.draw_circle(ground - Vector2(0, lift) + Vector2(9, -18) * k2 * grow, 4.5 * k2 * grow, Color(1, 0.7, 0.1))
		return
	var pos := Vector2(target.x, lerpf(-60.0, target.y, k * k))
	overlay.draw_circle(pos, 18 * k2, Color(0.1, 0.1, 0.1))
	overlay.draw_circle(pos + Vector2(9, -18) * k2, 4.5 * k2, Color(1, 0.7, 0.1))


## Значок бомбы: чёрный шар с фитилём и огоньком. size — масштаб, a — прозрачность.
func _draw_bomb_icon(c: Vector2, size: float, a: float) -> void:
	var k := size * C.OBJECT_SCALE
	overlay.draw_circle(c, 17.0 * k, Color(0.08, 0.08, 0.1, a))
	overlay.draw_circle(c + Vector2(-6, -6) * k, 5.0 * k, Color(1, 1, 1, 0.35 * a))  # блик
	overlay.draw_rect(Rect2(c + Vector2(-4, -22) * k, Vector2(8, 6) * k), Color(0.25, 0.25, 0.28, a))  # горлышко
	overlay.draw_line(c + Vector2(0, -22) * k, c + Vector2(7, -31) * k, Color(0.75, 0.6, 0.35, a), 3.0 * k)  # фитиль
	var spark := 4.0 + 2.0 * sin(time_passed * 30.0)
	overlay.draw_circle(c + Vector2(8, -33) * k, spark * k, Color(1, 0.75, 0.15, a))


## Значок молнии: жёлтый зигзаг с тёмной обводкой.
func _draw_bolt_icon(c: Vector2, size: float, a: float) -> void:
	var k := size * C.OBJECT_SCALE
	var pts := PackedVector2Array()
	for p in [Vector2(4, -26), Vector2(-12, 3), Vector2(-1, 3), Vector2(-6, 26), Vector2(12, -5), Vector2(1, -5), Vector2(8, -26)]:
		pts.append(c + p * k)
	overlay.draw_colored_polygon(pts, Color(1, 0.92, 0.3, a))
	pts.append(pts[0])
	overlay.draw_polyline(pts, Color(0.35, 0.25, 0.0, a), 2.5 * k)


## Подсказка в режиме прицеливания: пляж затемнён, сверху надпись.
func _draw_aiming(ci: CanvasItem) -> void:
	ci.draw_rect(Rect2(0, C.SHORE_Y + beach_dy(), C.W, C.LOUNGER_Y - C.SHORE_Y - 45.0), Color(0, 0, 0, 0.25))
	var y := maxf(wall_y, view_top + 160.0) + 45.0  # под верхней панелью, даже если вал выше экрана
	ci.draw_rect(Rect2(165, y - 42, 750, 60), Color(0, 0, 0, 0.55))
	ci.draw_string(font, Vector2(165, y), "Наведи и отпусти — туда упадёт бомба", HORIZONTAL_ALIGNMENT_CENTER, 750, 36, Color(1, 0.85, 0.4))
	if not aim_shown:
		return
	var r := C.BOMB_RADIUS
	if _aim_ok(aim_pos):
		# зона взрыва — как у настоящей падающей бомбы, внутри прицел
		ci.draw_circle(aim_pos, r, Color(1, 0.15, 0.1, 0.18))
		ci.draw_arc(aim_pos, r, 0, TAU, 48, Color(1, 0.2, 0.15, 0.9), 4.0)
		var col := Color(1, 1, 1, 0.95)
		ci.draw_arc(aim_pos, r * 0.45, 0, TAU, 32, col, 3.0)
		for d in [Vector2.RIGHT, Vector2.LEFT, Vector2.UP, Vector2.DOWN]:
			ci.draw_line(aim_pos + d * r * 0.2, aim_pos + d * r * 0.85, col, 3.0)
		ci.draw_circle(aim_pos, 4.0, Color(1, 0.2, 0.15))
	else:
		ci.draw_arc(aim_pos, r, 0, TAU, 40, Color(0.7, 0.7, 0.7, 0.8), 3.0)
		ci.draw_line(aim_pos + Vector2(-21, -21), aim_pos + Vector2(21, 21), Color(0.9, 0.2, 0.2), 6.0)
		ci.draw_line(aim_pos + Vector2(-21, 21), aim_pos + Vector2(21, -21), Color(0.9, 0.2, 0.2), 6.0)


## Торнадо: перед вылетом на месте появления мигает красная стрелка, потом летит воронка
## (стопка вращающихся колец, сужающихся книзу).
func _draw_tornadoes() -> void:
	var ty := tornado_y()
	for t in tornadoes:
		var dir: float = t["dir"]
		if t["warn"] > 0.0:
			if int(t["warn"] * 10.0) % 2 == 0:
				var edge: float = t["x"]  # стрелка мигает там, где появится торнадо
				var tip := Vector2(edge + dir * 40.0, ty)
				overlay.draw_colored_polygon(PackedVector2Array([
					tip, Vector2(edge - dir * 10.0, ty - 30.0), Vector2(edge - dir * 10.0, ty + 30.0)]), Color(1, 0.15, 0.1, 0.95))
			continue
		for ox in C.ring_copies(t["x"], C.TORNADO_RADIUS + 20.0):
			_draw_tornado(Vector2(t["x"] + ox, ty + C.TORNADO_BAND * 0.5))


func _draw_tornado(base: Vector2) -> void:
	for i in 7:
		var k := i / 6.0
		var r := lerpf(12.0, C.TORNADO_RADIUS + 9.0, k)
		var c := base + Vector2(sin(time_passed * 9.0 + i) * 9.0 * k, -i * 18.0)
		overlay.draw_arc(c, r, time_passed * 8.0 + i, time_passed * 8.0 + i + PI * 1.5, 16, Color(0.85, 0.85, 0.9, 0.9 - k * 0.3), 6.0)
		overlay.draw_arc(c, r * 0.6, -time_passed * 6.0, -time_passed * 6.0 + PI, 12, Color(0.6, 0.6, 0.7, 0.85), 4.5)


## Молния: светящийся круг с кольцом, сжимающимся к центру, а в момент удара —
## ломаная молния с неба и вспышка. Рисуем и по ту сторону шва (поле кольцевое).
func _draw_lightning() -> void:
	for ox in [0.0, C.W, -C.W]:
		overlay.draw_set_transform(Vector2(ox, 0.0))
		_draw_lightning_once()
	overlay.draw_set_transform(Vector2.ZERO)


func _draw_lightning_once() -> void:
	var col := C.LIGHTNING_COLOR
	for st in strikes:
		var target: Vector2 = st["target"]
		var k: float = st["t"] / C.LIGHTNING_WARN
		overlay.draw_circle(target, C.LIGHTNING_RADIUS, Color(col, 0.12 + 0.08 * sin(time_passed * 20.0)))
		overlay.draw_arc(target, C.LIGHTNING_RADIUS, 0, TAU, 40, Color(col, 0.8), 3.0)
		var ring := lerpf(C.LIGHTNING_RADIUS * 1.8, 0.0, k)
		if ring > 3.0:
			overlay.draw_arc(target, ring, 0, TAU, 40, Color(1, 1, 0.7, 0.6 + 0.4 * k), 6.0)
		_draw_bolt_icon(target, 1.0, 0.9)
	for f in flashes:
		var target: Vector2 = f["target"]
		var a: float = f["life"] / 0.3
		# ломаная от верха экрана до места удара
		var pts := PackedVector2Array()
		var top := view_top - 50.0
		var steps := 9
		for i in steps + 1:
			var y := lerpf(top, target.y, float(i) / steps)
			var jitter := 0.0 if i == 0 or i == steps else randf_range(-45.0, 45.0)
			pts.append(Vector2(target.x + jitter, y))
		overlay.draw_polyline(pts, Color(1, 1, 0.85, a), 12.0)
		overlay.draw_polyline(pts, Color(1, 1, 1, a), 4.0)
		overlay.draw_circle(target, C.LIGHTNING_RADIUS * (1.2 - a * 0.4), Color(1, 1, 0.8, a * 0.6))


## Ракеты: дымный след (видно, откуда выпущена), корпус с носом и огнём из сопла.
func _draw_rockets() -> void:
	for t in rocket_trail:
		var k: float = t["life"] / C.ROCKET_TRAIL_LIFE  # 1 — свежее облачко, 0 — растаяло
		var r := lerpf(16.0, 5.0, k)
		overlay.draw_circle(t["pos"], r, Color(0.92, 0.92, 0.95, 0.45 * k))
	for r in rocket_shots:
		for ox in C.ring_copies(r["pos"].x, 80.0):
			_draw_rocket(r["pos"] + Vector2(ox, 0.0), r["dir"])


func _draw_rocket(p: Vector2, d: float) -> void:
	overlay.draw_set_transform(p * (1.0 - C.OBJECT_SCALE), 0.0, Vector2.ONE * C.OBJECT_SCALE)
	overlay.draw_rect(Rect2(p.x - 22.0, p.y - 8.0, 44.0, 16.0), Color(0.85, 0.85, 0.9))
	overlay.draw_colored_polygon(PackedVector2Array([Vector2(p.x + d * 22.0, p.y - 8.0), Vector2(p.x + d * 40.0, p.y), Vector2(p.x + d * 22.0, p.y + 8.0)]), Color(0.9, 0.2, 0.15))
	var flame := 18.0 + randf() * 14.0
	overlay.draw_colored_polygon(PackedVector2Array([Vector2(p.x - d * 22.0, p.y - 7.0), Vector2(p.x - d * (22.0 + flame), p.y), Vector2(p.x - d * 22.0, p.y + 7.0)]), Color(1, 0.6, 0.1, 0.9))
	overlay.draw_set_transform(Vector2.ZERO)


## Большой взрыв: огненный шар растёт и гаснет, вокруг — белое ударное кольцо.
func _draw_booms() -> void:
	for b in booms:
		var t: float = 1.0 - b["life"] / C.BOOM_TIME  # 0 → 1
		var p: Vector2 = b["pos"]
		var r := lerpf(20.0, b.get("r", C.BOOM_RADIUS), sqrt(t))
		var a := 1.0 - t
		overlay.draw_circle(p, r, Color(1.0, 0.45, 0.1, 0.75 * a))
		overlay.draw_circle(p, r * 0.65, Color(1.0, 0.8, 0.25, 0.85 * a))
		overlay.draw_circle(p, r * 0.3, Color(1, 1, 0.9, a))
		overlay.draw_arc(p, r * 1.35, 0, TAU, 40, Color(1, 1, 1, 0.7 * a), 5.0)


func _draw_overlay() -> void:
	_draw_tornadoes()
	_draw_booms()
	_draw_rockets()
	_draw_lightning()
	_draw_bombs()
	for sp in sparks:
		var c: Color = sp["color"]
		c.a = clampf(sp["life"], 0.0, 1.0)
		overlay.draw_circle(sp["pos"], 6.0, c)
	for f in floaters:
		var c: Color = f["color"]
		c.a = clampf(f["life"], 0.0, 1.0)
		overlay.draw_string(font, f["pos"] - Vector2(300, 0), f["text"], HORIZONTAL_ALIGNMENT_CENTER, 600, 42, c)


# ================= Онлайн =================
# Сервер считает раунд как в одиночной игре, только вместо игрока — живые люди с клиентов.
# 30 раз в секунду он рассылает «снимок» раунда (где кто, счёт, акулы…) и накопленные события
# (звуки, надписи, искры). Клиент только рисует снимок, а своего серфера двигает сам — сразу по нажатию —
# и сообщает серверу свою высоту. Все X с сервера клиент сдвигает по кольцу, чтобы его серфер был в центре
# (см. docs/NETWORK_RING_FIELD.md).

const SNAP_RATE := 30.0        # снимков в секунду во время раунда
const SURFER_FIELDS := 17      # чисел на серфера в снимке (см. _build_snapshot)
const SMOOTH := 15.0           # как быстро чужие объекты догоняют снимок (больше — резче)


## Живой игрок: в одиночной игре — это ты, на сервере — любой подключённый человек.
func _is_human(s: Node2D) -> bool:
	if s == null:
		return false
	if Net.is_server():
		return s.net_driven
	return s == player


func _lane_of(s: Node2D) -> int:
	return s.world_lane if s else -1


## Звук события. who — чей (своё громче, чужое тише). except — этому игроку не слать (он уже услышал сам).
func snd(sound: String, who: Node2D = null, db := 0.0, jitter := 0.05, except: Node2D = null) -> void:
	if Net.is_server():
		_events.append(["s", sound, db, jitter, _lane_of(who), -1, _lane_of(except)])
		return
	sfx.play(sound, db + (sfx.vol_for(who == player) if who else 0.0), jitter)


## Звук, который слышит только сам серфер s (если это живой игрок).
func snd_me(s: Node2D, sound: String, db := 0.0, jitter := 0.0) -> void:
	if not _is_human(s):
		return
	if Net.is_server():
		_events.append(["s", sound, db, jitter, -1, s.world_lane, -1])
	else:
		sfx.play(sound, db, jitter)


## Чем убит (для экрана смерти) — по короткой надписи гибели.
const DEATH_HOW := {"Ам!": "акулой", "Ам!!!": "большой акулой", "Бах!": "молнией", "Вжух!": "торнадо",
	"Смыло!": "волной", "Бум!": "бомбой", "Ракета!": "ракетой"}


## Экран смерти — только погибшему серферу s. cause — короткая надпись гибели, killer — ник убийцы или "".
func death_screen_to(s: Node2D, cause: String, killer: String) -> void:
	if not _is_human(s):
		return
	var how: String = DEATH_HOW.get(cause, "")
	var after := "Возврат через %d с" % int(C.RESPAWN_DELAY) if s.lives > 0 else "Жизни кончились"
	if Net.is_server():
		_events.append(["d", how, killer, after, s.world_lane])
	else:
		_show_death_screen(how, killer, after)


## Красная полупрозрачная вспышка на DEATH_SCREEN_TIME секунд: «УБИТ», чем и кем.
func _show_death_screen(how: String, killer: String, after: String) -> void:
	if death_screen == null:
		_make_death_screen()
	var lines := "[font_size=120]УБИТ[/font_size]"
	if how != "":
		lines += "\n[font_size=64]%s[/font_size]" % how
	if killer != "":
		lines += "\n[font_size=72][color=#ffe08a]%s[/color][/font_size]" % killer
	lines += "\n[font_size=36]%s[/font_size]" % after
	death_label.text = "[center]%s[/center]" % lines
	death_timer = C.DEATH_SCREEN_TIME
	death_screen.modulate.a = 0.0
	death_screen.show()


func _make_death_screen() -> void:
	death_screen = ColorRect.new()
	death_screen.color = Color(0.85, 0.05, 0.05, C.DEATH_SCREEN_ALPHA)
	death_screen.set_anchors_preset(Control.PRESET_FULL_RECT)
	death_screen.mouse_filter = Control.MOUSE_FILTER_IGNORE
	death_label = RichTextLabel.new()
	death_label.bbcode_enabled = true
	death_label.fit_content = true
	death_label.scroll_active = false
	death_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	death_label.set_anchors_preset(Control.PRESET_CENTER)
	death_label.anchor_left = 0.0
	death_label.anchor_right = 1.0
	death_label.offset_left = 0.0
	death_label.offset_right = 0.0
	death_label.offset_top = -260.0
	death_label.offset_bottom = 260.0
	death_label.add_theme_color_override("default_color", Color.WHITE)
	death_label.add_theme_color_override("font_outline_color", Color(0.3, 0, 0))
	death_label.add_theme_constant_override("outline_size", 14)
	death_screen.add_child(death_label)
	$HUD.add_child(death_screen)
	death_screen.hide()


## Слой обесцвечивания: всё игровое поле под ним, кнопки, прицел и надписи — над ним.
func _make_dead_tint() -> void:
	var layer := CanvasLayer.new()
	layer.layer = 1
	add_child(layer)
	move_child(layer, 0)  # раньше HUD и UI в дереве — значит, рисуется под ними
	dead_tint = ColorRect.new()
	dead_tint.set_anchors_preset(Control.PRESET_FULL_RECT)
	dead_tint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var mat := ShaderMaterial.new()
	var sh := Shader.new()
	sh.code = """shader_type canvas_item;
uniform sampler2D screen_tex : hint_screen_texture, filter_linear;
uniform float amount = 0.0;
void fragment() {
	vec4 c = texture(screen_tex, SCREEN_UV);
	float g = dot(c.rgb, vec3(0.299, 0.587, 0.114));
	COLOR = vec4(mix(c.rgb, vec3(g), amount), 1.0);
}"""
	mat.shader = sh
	dead_tint.material = mat
	dead_tint.hide()
	layer.add_child(dead_tint)


## Пока игрок мёртв — поле плавно сереет, после возвращения так же плавно оживает.
func _update_dead_tint(delta: float) -> void:
	var dead: bool = state == State.PLAYING and player != null and not player.is_alive()
	dead_amount = move_toward(dead_amount, C.DEAD_DESATURATION if dead else 0.0, delta * 2.5)
	(dead_tint.material as ShaderMaterial).set_shader_parameter("amount", dead_amount)
	dead_tint.visible = dead_amount > 0.001


## Прицел бомбы рисуется на своём слое поверх серого поля, в тех же координатах, что и море.
func _make_aim_layer() -> void:
	var layer := CanvasLayer.new()
	layer.layer = 1
	layer.follow_viewport_enabled = true
	add_child(layer)
	aim_canvas = Node2D.new()
	layer.add_child(aim_canvas)
	aim_canvas.draw.connect(func():
		if aiming:
			_draw_aiming(aim_canvas)
		if C.BOMB_SLINGSHOT:
			_draw_slingshot(aim_canvas))


## Кнопки «Бомба» и «Ракета» — квадратные значки над лежаком: бомба красная, ракета оранжевая.
func _style_bomb_button() -> void:
	_style_icon_button(bomb_button, Color(0.85, 0.15, 0.1), Color(1, 0.9, 0.6))
	_style_icon_button(rocket_button, Color(0.95, 0.5, 0.1), Color(1, 0.95, 0.75))
	bomb_button.draw.connect(_draw_bomb_btn)
	rocket_button.draw.connect(_draw_rocket_btn)


func _style_icon_button(btn: Button, bg: Color, border: Color) -> void:
	btn.size = Vector2(C.ICON_BUTTON_SIZE, C.ICON_BUTTON_SIZE)
	var normal := StyleBoxFlat.new()
	normal.bg_color = bg
	normal.set_corner_radius_all(26)
	normal.set_border_width_all(5)
	normal.border_color = border
	var hover := normal.duplicate()
	hover.bg_color = bg.lightened(0.12)
	var pressed := normal.duplicate()
	pressed.bg_color = bg.darkened(0.25)
	var off := normal.duplicate()
	off.bg_color = Color(0.35, 0.3, 0.3)
	off.border_color = Color(0.6, 0.6, 0.6)
	btn.add_theme_stylebox_override("normal", normal)
	btn.add_theme_stylebox_override("hover", hover)
	btn.add_theme_stylebox_override("pressed", pressed)
	btn.add_theme_stylebox_override("disabled", off)


## Подпись под значком (цена, «даром», «4/4»).
func _btn_caption(btn: Button, text: String) -> void:
	var y := btn.size.y - 12.0
	btn.draw_string_outline(font, Vector2(0, y), text, HORIZONTAL_ALIGNMENT_CENTER, btn.size.x, 24, 6, Color(0, 0, 0, 0.8))
	btn.draw_string(font, Vector2(0, y), text, HORIZONTAL_ALIGNMENT_CENTER, btn.size.x, 24, Color.WHITE)


## Значок бомбы на кнопке. Первая бомба раунда бесплатная — значок мигает. В прицеле — крестик «отмена».
func _draw_bomb_btn() -> void:
	var btn := bomb_button
	var c := btn.size * 0.5 + Vector2(-3, -6)
	if aiming:
		var w := Color(1, 1, 1)
		btn.draw_line(c + Vector2(-24, -24), c + Vector2(24, 24), w, 9.0)
		btn.draw_line(c + Vector2(-24, 24), c + Vector2(24, -24), w, 9.0)
		_btn_caption(btn, "отмена")
		return
	if player == null:
		return
	var cost := bomb_cost(player)
	var a := 1.0
	if cost == 0 and not btn.disabled:
		a = 0.55 + 0.45 * sin(time_passed * 9.0)  # бесплатная — мигает
	var k := 1.15
	btn.draw_circle(c, 22.0 * k, Color(0.08, 0.08, 0.1, a))
	btn.draw_circle(c + Vector2(-8, -8) * k, 6.0 * k, Color(1, 1, 1, 0.4 * a))
	btn.draw_rect(Rect2(c + Vector2(-5, -29) * k, Vector2(10, 8) * k), Color(0.25, 0.25, 0.28, a))
	btn.draw_line(c + Vector2(0, -29) * k, c + Vector2(9, -40) * k, Color(0.85, 0.7, 0.4, a), 4.0)
	btn.draw_circle(c + Vector2(10, -42) * k, (5.0 + 2.0 * sin(time_passed * 30.0)) * k, Color(1, 0.8, 0.2, a))
	_btn_caption(btn, "даром" if cost == 0 else str(cost))


## Значок ракеты на кнопке: корпус, красный нос, огонь из сопла. Подпись — цена или «4/4».
func _draw_rocket_btn() -> void:
	var btn := rocket_button
	if player == null:
		return
	var c := btn.size * 0.5 + Vector2(0, -8)
	var k := 1.2
	btn.draw_rect(Rect2(c + Vector2(-24, -8) * k, Vector2(42, 16) * k), Color(0.92, 0.92, 0.96))
	btn.draw_colored_polygon(PackedVector2Array([c + Vector2(18, -8) * k, c + Vector2(34, 0) * k, c + Vector2(18, 8) * k]), Color(0.85, 0.15, 0.1))
	btn.draw_colored_polygon(PackedVector2Array([c + Vector2(-24, -8) * k, c + Vector2(-32, -16) * k, c + Vector2(-16, -8) * k]), Color(0.6, 0.6, 0.65))
	btn.draw_colored_polygon(PackedVector2Array([c + Vector2(-24, 8) * k, c + Vector2(-32, 16) * k, c + Vector2(-16, 8) * k]), Color(0.6, 0.6, 0.65))
	var flame := 10.0 + 5.0 * sin(time_passed * 25.0)
	btn.draw_colored_polygon(PackedVector2Array([c + Vector2(-24, -5) * k, c + Vector2(-24 - flame, 0) * k, c + Vector2(-24, 5) * k]), Color(1, 0.75, 0.1))
	var full: bool = player.rockets >= C.ROCKET_MAX
	_btn_caption(btn, "%d/%d" % [player.rockets, C.ROCKET_MAX] if full else str(rocket_cost()))


## Экран смерти: плавно появляется (DEATH_SCREEN_FADE_IN) и гаснет (DEATH_SCREEN_FADE_OUT), всего DEATH_SCREEN_TIME секунд.
func _update_death_screen(delta: float) -> void:
	if death_screen == null or not death_screen.visible:
		return
	death_timer -= delta
	var shown := C.DEATH_SCREEN_TIME - death_timer  # сколько уже показан
	death_screen.modulate.a = clampf(minf(shown / C.DEATH_SCREEN_FADE_IN, death_timer / C.DEATH_SCREEN_FADE_OUT), 0.0, 1.0)
	if death_timer <= 0.0:
		death_screen.hide()


## Крупная надпись по центру — только серферу s.
func msg_to(s: Node2D, text: String, duration: float) -> void:
	if not _is_human(s):
		return
	if Net.is_server():
		_events.append(["m", text, duration, s.world_lane])
	else:
		_show_message(text, duration)


## Эффект (искры, вспышка): kind — "dash", "lightning", "bomb", "rocket".
func fx(kind: String, pos: Vector2, extra := 0.0, except: Node2D = null) -> void:
	if Net.is_server():
		_events.append(["x", kind, pos, extra, _lane_of(except)])
	else:
		_spawn_fx(kind, pos, extra)


func _spawn_fx(kind: String, pos: Vector2, extra: float) -> void:
	match kind:
		"dash":
			for k in 12:
				var vel := Vector2(randf_range(-1.0, 1.0) * 260.0, randf_range(-80.0, 80.0) + extra * 0.15)
				sparks.append({"pos": pos, "vel": vel, "life": 0.35, "color": Color(0.85, 0.97, 1.0)})
		"lightning":
			flashes.append({"target": pos, "life": 0.3})
			for k in 20:
				var vel := Vector2.from_angle(TAU * k / 20.0) * randf_range(150.0, 350.0)
				sparks.append({"pos": pos, "vel": vel, "life": 0.5, "color": C.LIGHTNING_COLOR})
		"bomb":
			booms.append({"pos": pos, "life": C.BOOM_TIME, "r": C.BOMB_RADIUS * 1.15})
			for k in 28:
				var vel := Vector2.from_angle(TAU * k / 28.0) * randf_range(120.0, 300.0)
				sparks.append({"pos": pos, "vel": vel, "life": 0.6, "color": Color(1.0, randf_range(0.3, 0.7), 0.1)})
		"boom":
			booms.append({"pos": pos, "life": C.BOOM_TIME})
			for k in 26:
				var vel := Vector2.from_angle(randf() * TAU) * randf_range(160.0, 420.0)
				sparks.append({"pos": pos, "vel": vel, "life": randf_range(0.4, 0.8), "color": Color(1.0, randf_range(0.35, 0.85), 0.1)})
			for k in 8:  # обломки доски
				var vel := Vector2.from_angle(randf() * TAU) * randf_range(120.0, 260.0) + Vector2(0, -120)
				sparks.append({"pos": pos, "vel": vel, "life": 0.9, "color": Color(0.95, 0.9, 0.7)})
		"rocket":
			for k in 16:
				var vel := Vector2.from_angle(TAU * k / 16.0) * randf_range(120.0, 260.0)
				sparks.append({"pos": pos, "vel": vel, "life": 0.5, "color": Color(1.0, randf_range(0.4, 0.8), 0.2)})


## Действие игрока. В одиночной игре выполняется сразу; в онлайне движение — сразу у себя
## (чтобы не ждать сервер), а всё остальное решает сервер.
func _act(action: String, arg: Variant = null) -> void:
	if Net.is_client():
		match action:
			"press": player.press()
			"press_back": player.press_back()
			"release": player.release()
			"dash": player.dash(arg)
		var net_arg: Variant = arg
		if action == "pickup":
			net_arg = arg.net_id
		elif action == "bomb":
			net_arg = Vector2(_world_x(arg.x), arg.y)
		_net_act.rpc_id(1, action, net_arg)
		return
	_do_act(player, action, arg)


## Выполнить действие серфера s (одиночная игра или сервер).
func _do_act(s: Node2D, action: String, arg: Variant) -> void:
	match action:
		"press": s.press()
		"press_back": s.press_back()
		"release": s.release()
		"dash": s.dash(arg)
		"rocket": _fire_rocket(s, arg)
		"buy": _buy_rocket(s)
		"bomb":
			var p: Vector2 = arg
			var can: bool = (s.on_lounger() or (not s.is_alive() and not s.is_out())) and s.bomb_cd <= 0.0 \
					and s.score >= bomb_cost(s) and p.y > wall_y and p.y < C.SHORE_Y
			if can:
				_throw_bomb(s, p)
		"pickup":
			if not s.is_alive():
				return
			for pk in pickups:
				if (arg is int and pk.net_id == arg) or (arg is Object and pk == arg):
					_collect(pk, s)
					return


func _on_restart() -> void:
	if Net.is_client():
		_net_start.rpc_id(1)
	else:
		start_round()


# ---------------- Меню ----------------

func _on_play_offline() -> void:
	menu.hide()
	start_round()


func _on_play_online(nick: String, address: String) -> void:
	Net.nick = nick
	Net.connect_to(address)


func _on_net_connected() -> void:
	_net_hello.rpc_id(1, Net.nick)
	menu.show_lobby([Net.nick], false)


func _on_leave() -> void:
	Net.leave()
	_back_to_menu("")


func _back_to_menu(status: String) -> void:
	_clear_round()
	my_world_lane = -1
	state = State.LOBBY
	aiming = false
	result_panel.hide()
	countdown_label.hide()
	menu.show_connect(status)


# ---------------- Сервер ----------------

func _server_process(delta: float) -> void:
	match state:
		State.COUNTDOWN:
			countdown -= delta
			if countdown <= 0.0:
				state = State.PLAYING
		State.PLAYING:
			_update_round(delta)
	_send_timer -= delta
	if _send_timer <= 0.0 and not surfers.is_empty():
		_send_timer = 1.0 / SNAP_RATE if state != State.RESULTS else 0.25
		var snap := _build_snapshot()
		for pid in round_peers:
			if pid != 0:
				_net_snap.rpc_id(pid, snap)
		_events.clear()
	# всем, кто не в раунде, — список игроков (комната ожидания)
	_lobby_timer -= delta
	if _lobby_timer <= 0.0:
		_lobby_timer = 1.0
		var running := state == State.COUNTDOWN or state == State.PLAYING
		for pid in humans:
			if not round_peers.has(pid) or state == State.LOBBY:
				_net_lobby.rpc_id(pid, humans.values(), running)


## Живые игроки — на случайные дорожки (не больше пяти), остальные места — боты.
func _assign_lanes() -> void:
	round_peers = [0, 0, 0, 0, 0]
	var lanes := range(C.LANES)
	lanes.shuffle()
	var ids := humans.keys()
	ids.shuffle()
	for i in mini(ids.size(), C.LANES):
		round_peers[lanes[i]] = ids[i]


func _surfer_of_peer(pid: int) -> Node2D:
	for s in surfers:
		if s.peer_id == pid:
			return s
	return null


## Игрок отключился: его серфер до конца раунда становится ботом.
func _on_peer_left(pid: int) -> void:
	print("Отключился: %s" % humans.get(pid, pid))
	humans.erase(pid)
	Net.peer_pings.erase(pid)
	var s := _surfer_of_peer(pid)
	if s:
		s.peer_id = 0
		s.net_driven = false
		s.is_bot = true
		s.holding = false
		s.back_holding = false
		s.display_name += " (бот)"
		s.set_persona(C.BOT_PERSONAS.pick_random())
	var i := round_peers.find(pid)
	if i >= 0:
		round_peers[i] = 0
	if humans.is_empty() and state != State.LOBBY:
		print("Все игроки ушли — раунд остановлен")
		_clear_round()
		state = State.LOBBY


@rpc("any_peer", "call_remote", "reliable")
func _net_hello(nick: String) -> void:
	if not Net.is_server():
		return
	var pid := multiplayer.get_remote_sender_id()
	var nm := nick.strip_edges().left(12)
	if nm.is_empty():
		nm = "Игрок"
	while humans.values().has(nm):
		nm += "+"
	humans[pid] = nm
	print("Подключился: %s (игроков: %d)" % [nm, humans.size()])
	_lobby_timer = 0.0


@rpc("any_peer", "call_remote", "reliable")
func _net_start() -> void:
	if Net.is_server() and (state == State.LOBBY or state == State.RESULTS) and not humans.is_empty():
		start_round()


@rpc("any_peer", "call_remote", "reliable")
func _net_act(action: String, arg: Variant) -> void:
	if not Net.is_server() or state != State.PLAYING:
		return
	var s := _surfer_of_peer(multiplayer.get_remote_sender_id())
	if s == null:
		return
	if action == "dash":
		# клиент уже рванул у себя; сервер мог ещё не увидеть, что серфер в воде, — не отказываем из-за этого
		if s.is_alive() and s.dash_cd <= 0.3:
			s.dash_cd = 0.0
			var st: int = s.state
			s.state = SurferScript.S.WATER
			s.dash(arg)
			s.state = st
		return
	_do_act(s, action, arg)


@rpc("any_peer", "call_remote", "unreliable_ordered")
func _net_y(y: float) -> void:
	if not Net.is_server():
		return
	var s := _surfer_of_peer(multiplayer.get_remote_sender_id())
	if s:
		s.net_y = y


static func _pack(arr: PackedFloat32Array, vals: Array) -> void:
	for v in vals:
		arr.append(float(v))


func _build_snapshot() -> Array:
	var g := PackedFloat32Array()
	_pack(g, [state, countdown, round_time, wall_y, points_rate, gold_timer, gold_off, _lane_of(leader), difficulty])
	var sf := PackedFloat32Array()
	for s in surfers:
		_pack(sf, [s.state, s.position.y, s.score, s.lives, s.respawn_timer, s.invuln, s.dash_t, s.dash_v, s.dash_cd,
			s.holding, s.rockets, s.streak_t, s.wall_touch_time, s.touching_wall, s.bomb_cd,
			_lane_of(s.nemesis), s.is_bot])
	var sh := PackedFloat32Array()
	for k in sharks:
		_pack(sh, [k.net_id, k.position.x, k.position.y, k.vis, k.face, k.tilt, k.fade, k.age])
	var big := PackedFloat32Array()
	if big_shark:
		_pack(big, [big_shark.position.x, big_shark.position.y, big_shark.vis, big_shark.vis_timer, big_shark.dir,
			big_shark.age, big_shark.fade, big_shark.leaving])
	var tor := PackedFloat32Array()
	for t in tornadoes:
		_pack(tor, [t["x"], t["dir"], t["warn"]])
	var stk := PackedFloat32Array()
	for st in strikes:
		_pack(stk, [st["target"].x, st["target"].y, st["t"]])
	var bmb := PackedFloat32Array()
	for b in bombs:
		_pack(bmb, [b["target"].x, b["target"].y, b["t"], _lane_of(b["thrower"])])
	var rkt := PackedFloat32Array()
	for r in rocket_shots:
		_pack(rkt, [r["pos"].x, r["pos"].y, r["dir"]])
	var pk := PackedFloat32Array()
	for p in pickups:
		_pack(pk, [p.net_id, 1 if p.kind == "trophy" else 0, p.position.x, p.position.y, p.age, p.life])
	var dm := PackedFloat32Array()
	for d in death_marks:
		_pack(dm, [d["lane"], d["x"], d["off"]])
	return [g, sf, sh, big, tor, stk, bmb, rkt, pk, dm, _events.duplicate()]


# ---------------- Клиент ----------------

## Мировая дорожка → видимая (я — в центре).
func _local_lane(world_lane: int) -> int:
	return posmod(world_lane + lane_shift, C.LANES)


## Мировой X → видимый.
func _lx(world_x: float) -> float:
	return C.wrap_x(world_x + lane_shift * C.LANE_W)


## Видимый X → мировой.
func _world_x(local_x: float) -> float:
	return C.wrap_x(local_x - lane_shift * C.LANE_W)


func _surfer_by_world(w: int) -> Node2D:
	return surfers[w] if w >= 0 and w < surfers.size() else null


## Сервер начал раунд: names и peers — по мировым дорожкам.
@rpc("authority", "call_remote", "reliable")
func _net_setup(names: Array, peers: Array) -> void:
	my_world_lane = peers.find(Net.my_id())
	if my_world_lane < 0:
		return  # я не в этом раунде — жду в комнате
	menu.hide()
	lane_shift = C.PLAYER_LANE - my_world_lane
	_clear_round()
	for w in C.LANES:
		var s := SurferScript.new()
		s.setup(self, _local_lane(w), peers[w] == 0)
		s.world_lane = w
		s.color = C.SURFER_COLORS[w]
		s.display_name = names[w]
		add_child(s)
		surfers.append(s)
		if peers[w] == Net.my_id():
			player = s
	round_time = 0.0
	wall_y = C.WALL_START_Y
	wall_target = wall_y
	gold_timer = 0.0
	cam_scroll = 0.0
	aiming = false
	touch_down = false
	winner_lane = -1
	_update_zones()
	var old := state
	state = State.COUNTDOWN
	countdown = 3.0
	_client_state_changed(old, state)


@rpc("authority", "call_remote", "reliable")
func _net_lobby(nicks: Array, running: bool) -> void:
	if my_world_lane >= 0 and state != State.LOBBY:
		return  # я в раунде или смотрю итоги
	menu.show_lobby(nicks, running)


@rpc("authority", "call_remote", "reliable")
func _net_snap(data: Array) -> void:
	if my_world_lane < 0 or surfers.is_empty():
		return
	var g: PackedFloat32Array = data[0]
	var new_state := int(g[0])
	countdown = g[1]
	round_time = g[2]
	wall_target = g[3]
	points_rate = g[4]
	gold_timer = g[5]
	gold_off = g[6]
	leader = _surfer_by_world(int(g[7]))
	difficulty = g[8]
	_apply_surfers(data[1])
	_apply_sharks(data[2])
	_apply_big_shark(data[3])
	var arr: PackedFloat32Array = data[4]
	tornadoes.clear()
	for i in range(0, arr.size(), 3):
		tornadoes.append({"x": _lx(arr[i]), "dir": arr[i + 1], "warn": arr[i + 2], "path": 0.0})
	arr = data[5]
	strikes.clear()
	for i in range(0, arr.size(), 3):
		strikes.append({"target": Vector2(_lx(arr[i]), arr[i + 1]), "t": arr[i + 2]})
	arr = data[6]
	bombs.clear()
	for i in range(0, arr.size(), 4):
		bombs.append({"target": Vector2(_lx(arr[i]), arr[i + 1]), "t": arr[i + 2], "reward": 0.0,
			"thrower": _surfer_by_world(int(arr[i + 3]))})
	arr = data[7]
	rocket_shots.clear()
	for i in range(0, arr.size(), 3):
		rocket_shots.append({"pos": Vector2(_lx(arr[i]), arr[i + 1]), "dir": arr[i + 2], "owner": null, "path": 0.0})
	_apply_pickups(data[8])
	arr = data[9]
	death_marks.clear()
	for i in range(0, arr.size(), 3):
		death_marks.append({"lane": _local_lane(int(arr[i])), "x": _lx(arr[i + 1]), "off": arr[i + 2]})
	_apply_events(data[10])
	if new_state != state:
		var old := state
		state = new_state
		_client_state_changed(old, new_state)


func _apply_surfers(sf: PackedFloat32Array) -> void:
	for w in surfers.size():
		var s: Node2D = surfers[w]
		var i := w * SURFER_FIELDS
		if i + SURFER_FIELDS > sf.size():
			return
		var st := int(sf[i])
		var dead: int = SurferScript.S.DEAD
		if s == player:
			# свой серфер: движение — своё; сервер решает только гибель и возвращение на лежак
			if st == dead and s.state != dead:
				s.state = dead
				s.holding = false
				s.back_holding = false
				s._reset_swim()
				s.hide()
				touch_down = false
			elif st != dead and s.state == dead:
				s.state = st
				s.position.y = sf[i + 1]
				s.returning = false
				s.show()
		else:
			var was: int = s.state
			s.state = st
			s.target_y = sf[i + 1]
			if (was == dead and st != dead) or absf(s.position.y - s.target_y) > 400.0:
				s.position.y = s.target_y
			s.visible = st != dead
			s.dash_t = sf[i + 6]
			s.dash_v = sf[i + 7]
			s.dash_cd = sf[i + 8]
			s.holding = sf[i + 9] > 0.5
			s.is_bot = sf[i + 16] > 0.5
		s.score = sf[i + 2]
		s.lives = int(sf[i + 3])
		s.respawn_timer = sf[i + 4]
		s.invuln = sf[i + 5]
		s.rockets = int(sf[i + 10])
		s.streak_t = sf[i + 11]
		s.wall_touch_time = sf[i + 12]
		s.touching_wall = sf[i + 13] > 0.5
		s.bomb_cd = sf[i + 14]
		s.nemesis = _surfer_by_world(int(sf[i + 15]))
		if s.touching_wall:
			s.modulate = Color(1, 0.25, 0.25) if int(s.wall_touch_time * 10.0) % 2 == 0 else Color.WHITE
		else:
			s.modulate = Color.WHITE
		s.queue_redraw()


func _apply_sharks(arr: PackedFloat32Array) -> void:
	var seen := {}
	for i in range(0, arr.size(), 8):
		var id := int(arr[i])
		seen[id] = true
		var sh: Node2D = _shark_nodes.get(id)
		var pos := Vector2(_lx(arr[i + 1]), arr[i + 2])
		if sh == null:
			sh = SharkScript.new()
			sh.game = self
			sh.net_id = id
			sh.z_index = 1
			sh.scale = Vector2(C.ART_SCALE, C.ART_SCALE)
			sh.position = pos
			add_child(sh)
			_shark_nodes[id] = sh
			sharks.append(sh)
		sh.net_target = pos
		sh.vis = int(arr[i + 3])
		sh.face = arr[i + 4]
		sh.tilt = arr[i + 5]
		sh.fade = arr[i + 6]
		sh.age = arr[i + 7]
		sh.queue_redraw()
	for id in _shark_nodes.keys():
		if not seen.has(id):
			var sh: Node2D = _shark_nodes[id]
			_shark_nodes.erase(id)
			sharks.erase(sh)
			sh.queue_free()


func _apply_big_shark(arr: PackedFloat32Array) -> void:
	if arr.is_empty():
		if big_shark:
			big_shark.queue_free()
			big_shark = null
		return
	var pos := Vector2(_lx(arr[0]), arr[1])
	if big_shark == null:
		big_shark = BigSharkScript.new()
		big_shark.game = self
		big_shark.scale = Vector2.ONE * C.ART_SCALE * C.BIG_SHARK_SCALE
		big_shark.position = pos
		add_child(big_shark)
	big_shark.net_target = pos
	big_shark.vis = int(arr[2])
	big_shark.vis_timer = arr[3]
	big_shark.dir = arr[4]
	big_shark.age = arr[5]
	big_shark.fade = arr[6]
	big_shark.leaving = arr[7] > 0.5
	big_shark.z_index = 4 if big_shark.is_jumping() else 1
	big_shark.queue_redraw()


func _apply_pickups(arr: PackedFloat32Array) -> void:
	var seen := {}
	for i in range(0, arr.size(), 6):
		var id := int(arr[i])
		seen[id] = true
		var pk: Node2D = _pickup_nodes.get(id)
		if pk == null:
			pk = ChestScript.new()
			pk.kind = "trophy" if arr[i + 1] > 0.5 else "chest"
			pk.net_id = id
			pk.position = Vector2(_lx(arr[i + 2]), arr[i + 3])
			add_child(pk)
			_pickup_nodes[id] = pk
			pickups.append(pk)
		pk.age = arr[i + 4]
		pk.life = arr[i + 5]
	for id in _pickup_nodes.keys():
		if not seen.has(id):
			var pk: Node2D = _pickup_nodes[id]
			_pickup_nodes.erase(id)
			pickups.erase(pk)
			pk.queue_free()


## События с сервера: звуки, надписи, искры. X сдвигаем по кольцу, надписи у лежаков — вместе с пляжем.
func _apply_events(events: Array) -> void:
	for e in events:
		match e[0]:
			"f":
				if e[4] >= 0 and e[4] != my_world_lane:
					continue
				var pos: Vector2 = e[1]
				pos.x = _lx(pos.x)
				if pos.y > C.SHORE_Y:
					pos.y += beach_dy()
				floaters.append({"pos": pos, "text": e[2], "life": 1.2, "color": e[3]})
			"s":
				if (e[5] >= 0 and e[5] != my_world_lane) or e[6] == my_world_lane:
					continue
				var db: float = e[2]
				if e[4] >= 0:
					db += sfx.vol_for(e[4] == my_world_lane)
				sfx.play(e[1], db, e[3])
			"m":
				if e[3] == my_world_lane:
					_show_message(e[1], e[2])
			"d":
				if e[4] == my_world_lane:
					_show_death_screen(e[1], e[2], e[3])
			"x":
				if e[4] == my_world_lane:
					continue
				var pos: Vector2 = e[2]
				pos.x = _lx(pos.x)
				_spawn_fx(e[1], pos, e[3])


func _client_state_changed(old_state: int, new_state: int) -> void:
	match new_state:
		State.COUNTDOWN:
			result_panel.hide()
			last_tick = -1
			countdown_label.add_theme_font_size_override("font_size", 165)
			countdown_label.show()
		State.PLAYING:
			last_tick = -1
			if old_state == State.COUNTDOWN:
				_show_message("GO!", 0.8, 165)
				sfx.play("go", 0.0, 0.0)
		State.RESULTS:
			aiming = false
			for s in surfers:
				s.finish()
			var ranking := surfers.duplicate()
			ranking.sort_custom(func(a, b): return a.score > b.score)
			_show_results(ranking)


func _client_process(delta: float) -> void:
	if surfers.is_empty():
		return
	match state:
		State.COUNTDOWN:
			countdown -= delta
			if countdown > 0.0:
				countdown_label.text = str(ceili(countdown))
				if ceili(countdown) != last_tick:
					last_tick = ceili(countdown)
					sfx.play("tick", 0.0, 0.0)
		State.PLAYING:
			round_time += delta
			gold_timer = maxf(gold_timer - delta, 0.0)
			var left := ceili(C.ROUND_TIME - round_time)
			if left <= 10 and left > 0 and left != last_tick:
				last_tick = left
				sfx.play("tick_final", -4.0, 0.0)
		State.RESULTS:
			_update_fireworks(delta)
	# между снимками всё плавно догоняет последний снимок или летит дальше само
	var k := 1.0 - exp(-SMOOTH * delta)
	wall_y = lerpf(wall_y, wall_target, 1.0 - exp(-10.0 * delta))
	_update_zones()
	if state == State.PLAYING and player:
		player.predict(delta)
	for s in surfers:
		if s != player and s.visible and not is_nan(s.target_y):
			s.position.y = lerpf(s.position.y, s.target_y, k)
	for sh in sharks:
		if sh.net_target.x != INF:
			sh.position = Vector2(C.wrap_x(sh.position.x + C.wrap_dx(sh.net_target.x, sh.position.x) * k),
				lerpf(sh.position.y, sh.net_target.y, k))
	if big_shark:
		big_shark.position = Vector2(C.wrap_x(big_shark.position.x + C.wrap_dx(big_shark.net_target.x, big_shark.position.x) * k),
			lerpf(big_shark.position.y, big_shark.net_target.y, k))
	var tspeed := tornado_speed()
	for t in tornadoes:
		if t["warn"] > 0.0:
			t["warn"] -= delta
		else:
			t["x"] = C.wrap_x(t["x"] + t["dir"] * tspeed * delta)
	for r in rocket_shots:
		r["pos"] = Vector2(C.wrap_x(r["pos"].x + r["dir"] * C.ROCKET_SPEED * delta), r["pos"].y)
	for b in bombs:
		b["t"] = minf(b["t"] + delta, C.BOMB_FALL_TIME)
	for st in strikes:
		st["t"] = minf(st["t"] + delta, C.LIGHTNING_WARN)
	for f in flashes.duplicate():
		f["life"] -= delta
		if f["life"] <= 0.0:
			flashes.erase(f)
	for pk in pickups:
		pk.tick(delta)
	# своя высота — серверу
	_y_send_timer -= delta
	if _y_send_timer <= 0.0 and player and player.is_alive():
		_y_send_timer = 1.0 / SNAP_RATE
		_net_y.rpc_id(1, player.position.y)
	_update_view(delta)
