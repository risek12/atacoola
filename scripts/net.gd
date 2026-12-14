extends Node
## Сеть для тестовых матчей с живыми игроками (автозагрузка «Net»).
##
## Схема: один экземпляр игры работает СЕРВЕРОМ (без окна, считает весь раунд: акулы, очки, гибели),
## остальные — КЛИЕНТЫ: шлют серверу нажатия и свою высоту, а получают от него картинку раунда.
## Связь — WebSocket: работает и в .exe, и в браузере (itch.io), и через туннель Cloudflare.
##
## Запуск сервера: Atacoola.exe --headless -- --server        (порт по умолчанию PORT)
##                 Atacoola.exe --headless -- --server 9090   (свой порт)

signal connected        # клиент подключился к серверу
signal connect_failed   # не удалось подключиться
signal disconnected     # связь с сервером пропала

enum Mode { OFFLINE, SERVER, CLIENT }

const PORT := 9080
const SETTINGS_PATH := "user://net.cfg"
const PING_INTERVAL := 1.0  # как часто клиент меряет пинг, сек

var mode: int = Mode.OFFLINE
var nick := ""
var address := ""        # что игрок ввёл в поле «Сервер» (запоминается)
var ping_ms := -1.0      # пинг до сервера (туда и обратно), мс; −1 — ещё не измерен
var peer_pings := {}     # на сервере: peer_id → пинг игрока, мс (для лога)
var _ping_timer := 0.0


func _ready() -> void:
	_load_settings()
	multiplayer.connected_to_server.connect(_on_connected)
	multiplayer.connection_failed.connect(_on_failed)
	multiplayer.server_disconnected.connect(_on_server_gone)
	var args := OS.get_cmdline_user_args()
	var i := args.find("--server")
	if i >= 0:
		var port := PORT
		if i + 1 < args.size() and args[i + 1].is_valid_int():
			port = args[i + 1].to_int()
		start_server(port)


func is_server() -> bool:
	return mode == Mode.SERVER


func is_client() -> bool:
	return mode == Mode.CLIENT


func my_id() -> int:
	return multiplayer.get_unique_id()


# ---------------- Сервер ----------------

func start_server(port: int) -> void:
	var peer := WebSocketMultiplayerPeer.new()
	var err := peer.create_server(port)
	if err != OK:
		printerr("Сервер: не удалось открыть порт %d (ошибка %d)" % [port, err])
		get_tree().quit(1)
		return
	multiplayer.multiplayer_peer = peer
	mode = Mode.SERVER
	Engine.max_fps = 60  # без окна игра иначе крутилась бы на 100% процессора
	print("=== СЕРВЕР ATACOOLA запущен: порт %d. Туннель: cloudflared tunnel --url http://localhost:%d ===" % [port, port])


# ---------------- Клиент ----------------

## Подключиться к серверу по тому, что игрок ввёл в поле «Сервер».
func connect_to(addr: String) -> void:
	address = addr.strip_edges()
	_save_settings()
	var url := to_url(address)
	print("Подключаюсь к ", url)
	var peer := WebSocketMultiplayerPeer.new()
	var err := peer.create_client(url)
	if err != OK:
		connect_failed.emit()
		return
	multiplayer.multiplayer_peer = peer
	mode = Mode.CLIENT
	ping_ms = -1.0


func leave() -> void:
	if multiplayer.multiplayer_peer:
		multiplayer.multiplayer_peer.close()
	multiplayer.multiplayer_peer = null
	mode = Mode.OFFLINE
	ping_ms = -1.0


## Адрес из поля ввода → адрес WebSocket. Понимает:
##   «слово-слово-слово-слово»       → wss://слово-слово-слово-слово.trycloudflare.com (туннель Cloudflare)
##   «https://xxx.trycloudflare.com» → wss://xxx.trycloudflare.com
##   «localhost» / «192.168.1.5»     → ws://…:9080 (свой компьютер или домашняя сеть)
##   «ws://…», «wss://…»             → как есть
static func to_url(addr: String) -> String:
	var a := addr.strip_edges().trim_suffix("/")
	if a.begins_with("ws://") or a.begins_with("wss://"):
		return a
	if a.begins_with("https://"):
		return "wss://" + a.substr(8)
	if a.begins_with("http://"):
		return "ws://" + a.substr(7)
	var host := a.split(":")[0]
	if host == "localhost" or host.is_valid_ip_address():
		return "ws://%s" % (a if ":" in a else "%s:%d" % [a, PORT])
	if not "." in a:
		return "wss://%s.trycloudflare.com" % a
	return "wss://" + a


func _on_connected() -> void:
	connected.emit()


func _on_failed() -> void:
	leave()
	connect_failed.emit()


func _on_server_gone() -> void:
	leave()
	disconnected.emit()


func _process(delta: float) -> void:
	if mode != Mode.CLIENT or multiplayer.multiplayer_peer == null:
		return
	if multiplayer.multiplayer_peer.get_connection_status() != MultiplayerPeer.CONNECTION_CONNECTED:
		return
	_ping_timer -= delta
	if _ping_timer <= 0.0:
		_ping_timer = PING_INTERVAL
		_ping.rpc_id(1, Time.get_ticks_msec(), ping_ms)


# ---------------- Пинг ----------------

@rpc("any_peer", "call_remote", "reliable")
func _ping(t: int, last_ping: float) -> void:
	peer_pings[multiplayer.get_remote_sender_id()] = last_ping
	_pong.rpc_id(multiplayer.get_remote_sender_id(), t)


@rpc("authority", "call_remote", "reliable")
func _pong(t: int) -> void:
	var p := float(Time.get_ticks_msec() - t)
	ping_ms = p if ping_ms < 0.0 else lerpf(ping_ms, p, 0.3)


# ---------------- Настройки (ник и адрес) ----------------

func _load_settings() -> void:
	var cf := ConfigFile.new()
	if cf.load(SETTINGS_PATH) == OK:
		nick = cf.get_value("net", "nick", "")
		address = cf.get_value("net", "address", "")


func _save_settings() -> void:
	var cf := ConfigFile.new()
	cf.set_value("net", "nick", nick)
	cf.set_value("net", "address", address)
	cf.save(SETTINGS_PATH)
