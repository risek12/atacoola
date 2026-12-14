extends RefCounted
## Статистика раунда для настройки баланса.
## Пока идёт раунд — копит события (гибели, покупки, смена лидера, опасности) и счёт по ходу раунда,
## в конце пишет итоги в папку итогов (см. C.STATS_DIRS и stats_dir()):
##   rounds.txt — для чтения глазами;
##   rounds.csv — таблица: строка = один серфер в одном раунде;
##   events.csv — таблица: строка = одно событие раунда (кто кого убил, кто когда покупал оружие и т.д.).
## Считает только тот, кто ведёт игру: сервер или одиночная игра. Клиенты по сети ничего не пишут.

const C = preload("res://scripts/cfg.gd")

const TIMELINE_STEP := 15.0  # счёт всех серферов записывается каждые столько секунд
const ZONE_KEYS := ["x1", "x2", "x4", "x8", "x16", "x32", "x64", "x128", "x256"]  # x256 — золотая зона
const SAVE_GAP := 1.0        # одна и та же угроза бьёт по бессмертному каждый кадр — считаем раз в секунду

var game: Node2D = null
var stamp := ""         # когда начался раунд — общий ключ для rounds.csv и events.csv
var cfg_print := ""     # отпечаток cfg.gd: меняется при любой правке чисел баланса
var counts := {}        # сколько раз за раунд появилась каждая опасность / предмет
var lead_changes := 0
var events: Array = []  # строки для events.csv
var _next_mark := TIMELINE_STEP


## Новый раунд (вызывать после создания серферов).
func begin(g: Node2D) -> void:
	game = g
	stamp = Time.get_datetime_string_from_system(false, true)
	cfg_print = FileAccess.get_md5("res://scripts/cfg.gd").left(6)
	counts = {"Акула": 0, "Большая акула": 0, "Торнадо": 0, "Молния": 0, "Золотая зона": 0, "Сундук": 0, "Кубок": 0}
	lead_changes = 0
	events.clear()
	_next_mark = TIMELINE_STEP


func active() -> bool:
	return game != null and not stamp.is_empty()


## Каждый кадр раунда: время в зонах, время мёртвым, счёт по ходу раунда.
func tick(delta: float) -> void:
	if not active():
		return
	for s in game.surfers:
		var st: Dictionary = s.stats
		if s.in_water():
			var key := zone_key(s.position.y)
			if key != "":
				st["zone_time"][key] = st["zone_time"].get(key, 0.0) + delta
		elif not s.is_alive() and s.respawn_timer > 0.0:
			st["dead_time"] += delta  # ждёт возрождения (а выбывшие до конца — не считаем)
	if game.round_time >= _next_mark and _next_mark < C.ROUND_TIME - 0.5:
		for s in game.surfers:
			s.stats["timeline"].append(int(s.score))
		_next_mark += TIMELINE_STEP


## Зона по высоте: "x1"…"x128", "x256" в золотой зоне, "" — не в воде.
func zone_key(y: float) -> String:
	var mult: int = game.points_mult_at(y)
	if mult <= 0:
		return ""
	return "x%d" % mult


func _where(s: Node2D) -> String:
	if s.in_water():
		return zone_key(s.position.y)
	return "пляж" if s.is_alive() else "погиб"


## Место серфера по счёту прямо сейчас (1 — лидер).
func place_of(s: Node2D) -> int:
	var p := 1
	for o in game.surfers:
		if o != s and o.score > s.score:
			p += 1
	return p


## Строка в events.csv.
func event(kind: String, who: Node2D = null, other: Node2D = null, detail := "", where := "", points := 0) -> void:
	if not active():
		return
	events.append([stamp, C.BALANCE_VERSION, cfg_print, String.num(game.round_time, 1).replace(".", ","), kind,
		who.display_name if who else "", str(place_of(who)) if who else "", str(int(who.score)) if who else "",
		other.display_name if other else "", detail, where, str(points) if points != 0 else ""])


## Появилась опасность или предмет. log_event = false — только посчитать (акул слишком много для списка).
func count(kind: String, log_event := true) -> void:
	if not active():
		return
	counts[kind] = counts.get(kind, 0) + 1
	if log_event:
		event("появление", null, null, kind)


func on_leader(new_leader: Node2D, old_leader: Node2D) -> void:
	if not active():
		return
	if old_leader != null:
		lead_changes += 1
	event("смена лидера", new_leader, old_leader)


func on_buy(s: Node2D, item: String, cost: int) -> void:
	event("покупка", s, null, item, _where(s), cost)


func on_pickup(s: Node2D, kind: String, reward: int) -> void:
	event("взял предмет", s, null, kind, _where(s), reward)


## Угроза задела бессмертного серфера: его спас рывок или кубок.
func on_save(s: Node2D) -> void:
	if not active() or game.round_time - s.last_save_t < SAVE_GAP:
		return
	s.last_save_t = game.round_time
	var by_dash: bool = s.dash_t > 0.0 and s.invuln <= 0.0
	s.stats["dash_saves" if by_dash else "trophy_saves"] += 1
	event("спасение", s, null, "рывок" if by_dash else "кубок", _where(s))


## Гибель (вызывать до s.die(), пока серфер ещё на месте гибели).
func on_death(s: Node2D, cause: String, killer: Node2D) -> void:
	var key := zone_key(s.position.y) if s.in_water() else "пляж"
	s.stats["zone_deaths"][key] = s.stats["zone_deaths"].get(key, 0) + 1
	if killer:
		var weapon := "бомба" if cause == "Бум!" else "ракета"
		var v := "%s (%s)" % [s.display_name, weapon]
		killer.stats["victims"][v] = killer.stats["victims"].get(v, 0) + 1
	event("гибель", s, killer, cause, key)


# ---------------- Итоги в файлы ----------------

## Конец раунда: печать в консоль и запись в файлы. ranking — серферы по убыванию счёта.
func finish(ranking: Array) -> void:
	if not active():
		return
	var online := Net.is_server()
	var humans := 0
	for s in ranking:
		if game._is_human(s):
			humans += 1
	var gap := 0
	var gap_pct := 0
	if ranking.size() >= 2:
		gap = int(ranking[0].score - ranking[1].score)
		gap_pct = int(gap / maxf(ranking[1].score, 1.0) * 100.0)
	var lines := PackedStringArray()
	lines.append("=== ИТОГИ РАУНДА %s (%s) | версия баланса %s, cfg %s | людей %d, ботов %d ===" % [
		stamp, "онлайн" if online else "одиночная игра", C.BALANCE_VERSION, cfg_print, humans, ranking.size() - humans])
	lines.append("Раунд: смен лидера %d | отрыв 1-го от 2-го %d (%d%%) | появилось: акул %d, больших акул %d, торнадо %d, молний %d, золотых зон %d, сундуков %d, кубков %d" % [
		lead_changes, gap, gap_pct, counts["Акула"], counts["Большая акула"], counts["Торнадо"], counts["Молния"],
		counts["Золотая зона"], counts["Сундук"], counts["Кубок"]])
	var rows := PackedStringArray()
	for i in ranking.size():
		var s = ranking[i]
		_surfer_lines(s, i + 1, online, lines)
		rows.append(";".join(_csv_row(s, i + 1, online, humans, gap)))
	for l in lines:
		print(l)
	if OS.has_feature("web"):
		return  # в браузере на диск не пишем
	write_file("rounds.txt", "\n".join(lines) + "\n\n", "")
	write_file("rounds.csv", "\n".join(rows) + "\n", ";".join(PackedStringArray(_csv_header())) + "\n")
	var ev := PackedStringArray()
	for e in events:
		ev.append(";".join(PackedStringArray(e)))
	if not ev.is_empty():
		write_file("events.csv", "\n".join(ev) + "\n", ";".join(PackedStringArray(["раунд", "версия", "cfg", "секунда",
			"событие", "кто", "место", "счёт", "кого / кто убил / прошлый лидер", "что", "где", "очки"])) + "\n")


func _ping(s: Node2D, online: bool) -> int:
	return roundi(Net.peer_pings.get(s.peer_id, -1.0)) if online and s.peer_id != 0 else -1


## Сколько очков серфер не набрал, пока ждал возрождения (по его среднему доходу в воде).
func _missed(st: Dictionary) -> int:
	if st["water_time"] <= 0.0:
		return 0
	return int(st["dead_time"] * st["zone"] / st["water_time"])


func _dict_text(d: Dictionary, fmt := "%s %d") -> String:
	var parts := PackedStringArray()
	for k in d:
		parts.append(fmt % [k, d[k]])
	return ", ".join(parts) if not parts.is_empty() else "—"


func _surfer_lines(s: Node2D, place: int, online: bool, lines: PackedStringArray) -> void:
	var st: Dictionary = s.stats
	var ping := _ping(s, online)
	lines.append("%d. %s%s | счёт %d | зоны %d | сундуки %d (%d шт) | бомбы +%d −%d (%d бросков, %d попало, %d убийств) | ракеты +%d −%d (%d выстрелов, %d попало, %d убийств, %d акул) | добыча +%d −%d | гибели %d %s | макс. серия x%s | в воде %d с | кубки %d%s" % [
		place, s.display_name, " [бот " + s.persona + "]" if s.is_bot else "", int(s.score), int(st["zone"]),
		st["chest"], st["chests"], st["bomb_won"], st["bomb_spent"], st["bombs"], st["bomb_hits"], st["kills_bomb"],
		st.get("rocket_won", 0), st["rocket_spent"], st["rockets"], st["rocket_hits"], st["kills_rocket"], st["sharks_shot"],
		st.get("loot_won", 0), st.get("loot_lost", 0),
		st["deaths"], _dict_text(st["causes"]), String.num(st["max_streak"], 2), int(st["water_time"]), st["trophies"],
		" | пинг %d мс" % ping if ping >= 0 else ""])
	var earned: float = st["zone"] + st["chest"] + st["bomb_won"] + st.get("rocket_won", 0) + st.get("loot_won", 0)
	if earned > 0.0:
		lines.append("   доли: зоны %d%% | сундуки %d%% | оружие %d%% (из них добыча %d%%)" % [
			int(st["zone"] / earned * 100.0), int(st["chest"] / earned * 100.0),
			int((st["bomb_won"] + st.get("rocket_won", 0) + st.get("loot_won", 0)) / earned * 100.0),
			int(st.get("loot_won", 0) / earned * 100.0)])
	var tl := PackedStringArray()
	for j in st["timeline"].size():
		tl.append("%dс %d" % [int(TIMELINE_STEP * (j + 1)), st["timeline"][j]])
	tl.append("финиш %d" % int(s.score))
	lines.append("   по ходу: " + " | ".join(tl))
	var zt := {}
	for k in ZONE_KEYS:
		if st["zone_time"].has(k):
			zt[k] = int(st["zone_time"][k])
	lines.append("   в зонах (с): %s | гибели по зонам: %s" % [_dict_text(zt), _dict_text(st["zone_deaths"])])
	lines.append("   рывков %d (спасли %d) | кубок спас %d | ждал возрождения %d с (упущено ≈%d) | потерял при гибелях %d | убил: %s" % [
		st["dashes"], st["dash_saves"], st["trophy_saves"], int(st["dead_time"]), _missed(st), int(st["death_penalty"]),
		_dict_text(st["victims"], "%s ×%d")])


func _csv_header() -> Array:
	var h := ["раунд", "версия", "cfg", "режим", "людей", "ботов", "смен лидера", "отрыв 1-2",
		"место", "имя", "кто", "счёт", "зоны", "сундуки очки", "сундуки шт",
		"бомбы +", "бомбы −", "бомб брошено", "бомб попало", "убийств бомбой",
		"ракеты +", "ракеты −", "ракет выпущено", "ракет попало", "убийств ракетой", "акул сбито",
		"добыча +", "добыча −", "гибели", "причины гибели", "потерял при гибелях", "ждал возрождения с", "упущено ≈",
		"рывков", "спас рывок", "спас кубок", "макс серия", "в воде с", "кубки", "пинг мс"]
	for j in int(C.ROUND_TIME / TIMELINE_STEP) - 1:
		h.append("счёт %dс" % int(TIMELINE_STEP * (j + 1)))
	for k in ZONE_KEYS:
		h.append("в %s с" % k)
	for k in ZONE_KEYS:
		h.append("гибели %s" % k)
	h.append("убил")
	return h


func _csv_row(s: Node2D, place: int, online: bool, humans: int, gap: int) -> PackedStringArray:
	var st: Dictionary = s.stats
	var ping := _ping(s, online)
	var r := [stamp, C.BALANCE_VERSION, cfg_print, "онлайн" if online else "одиночная", humans, game.surfers.size() - humans,
		lead_changes, gap, place, s.display_name, ("бот " + s.persona) if s.is_bot else "игрок",
		int(s.score), int(st["zone"]), st["chest"], st["chests"],
		st["bomb_won"], st["bomb_spent"], st["bombs"], st["bomb_hits"], st["kills_bomb"],
		st.get("rocket_won", 0), st["rocket_spent"], st["rockets"], st["rocket_hits"], st["kills_rocket"], st["sharks_shot"],
		st.get("loot_won", 0), st.get("loot_lost", 0), st["deaths"], _dict_text(st["causes"]).replace("—", ""),
		int(st["death_penalty"]), int(st["dead_time"]), _missed(st),
		st["dashes"], st["dash_saves"], st["trophy_saves"], String.num(st["max_streak"], 2).replace(".", ","),
		int(st["water_time"]), st["trophies"], str(ping) if ping >= 0 else ""]
	for j in int(C.ROUND_TIME / TIMELINE_STEP) - 1:
		r.append(str(st["timeline"][j]) if j < st["timeline"].size() else "")
	for k in ZONE_KEYS:
		r.append(String.num(st["zone_time"].get(k, 0.0), 1).replace(".", ","))
	for k in ZONE_KEYS:
		r.append(st["zone_deaths"].get(k, 0))
	r.append(_dict_text(st["victims"], "%s ×%d").replace("—", ""))
	var out := PackedStringArray()
	for v in r:
		out.append(str(v))
	return out


## Папка итогов: первая из C.STATS_DIRS, над которой есть папка (диск Z на ПК, /var/lib/atacoola на VPS),
## иначе — папка данных игры user://stats.
static func stats_dir() -> String:
	for d in C.STATS_DIRS:
		if DirAccess.dir_exists_absolute(d.get_base_dir()) and \
				(DirAccess.dir_exists_absolute(d) or DirAccess.make_dir_recursive_absolute(d) == OK):
			return d
	DirAccess.make_dir_recursive_absolute("user://stats")
	return "user://stats"


## Дописать текст в файл в папке итогов. header пишется, только если файла ещё нет.
## Если у таблицы поменялись колонки — старый файл переименовывается (…_old_дата.csv), начинается новый.
func write_file(file_name: String, text: String, header: String) -> void:
	var dir := stats_dir()
	var path := dir.path_join(file_name)
	if header != "" and FileAccess.file_exists(path):
		var old := FileAccess.open(path, FileAccess.READ)
		var first := old.get_line().trim_prefix("﻿") if old else ""
		if old:
			old.close()
		if first != header.strip_edges():
			var suffix := stamp.replace(":", "-").replace(" ", "_")
			DirAccess.rename_absolute(path, dir.path_join("%s_old_%s.%s" % [file_name.get_basename(), suffix, file_name.get_extension()]))
	var is_new := not FileAccess.file_exists(path)
	var f := FileAccess.open(path, FileAccess.WRITE if is_new else FileAccess.READ_WRITE)
	if f == null:
		printerr("Не удалось записать итоги в ", path)
		return
	if is_new:
		if file_name.ends_with(".csv"):
			f.store_buffer(PackedByteArray([0xEF, 0xBB, 0xBF]))  # метка UTF-8: Excel покажет русские буквы
		f.store_string(header)
	else:
		f.seek_end()
	f.store_string(text)
	f.close()
