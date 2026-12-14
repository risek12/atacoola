extends RefCounted
## Браузер рисует и редактирует поля. Godot задаёт их положение и получает текст при подключении.

const SETUP := """
window.atacoolaConnectionFields = (() => {
	const canvas = document.querySelector('canvas');
	if (!canvas) return null;

	const events = new AbortController();
	const options = {signal: events.signal};
	const oldBodyTouchAction = document.body.style.touchAction;
	const oldCanvasTouchAction = canvas.style.touchAction;
	document.body.style.touchAction = 'auto';
	canvas.style.touchAction = 'none';

	const root = document.createElement('div');
	Object.assign(root.style, {
		position: 'fixed', inset: '0', zIndex: '2', pointerEvents: 'none',
	});
	root.hidden = true;
	document.body.append(root);

	function makeField(label) {
		const input = document.createElement('input');
		input.type = 'text';
		input.setAttribute('aria-label', label);
		input.autocomplete = 'off';
		input.autocapitalize = 'none';
		input.spellcheck = false;
		Object.assign(input.style, {
			width: '100%', height: '100%', minWidth: '0', boxSizing: 'border-box',
			background: '#172230', color: '#fff', border: '1px solid #718298',
			borderRadius: '4px', textAlign: 'center', padding: '0 8px',
			fontFamily: 'system-ui, sans-serif', colorScheme: 'dark',
			pointerEvents: 'auto', touchAction: 'auto', userSelect: 'text',
			webkitUserSelect: 'text', webkitTouchCallout: 'default',
		});
		return input;
	}

	const nick = makeField('Ник');
	nick.maxLength = 12;
	nick.enterKeyHint = 'next';
	const server = makeField('Адрес сервера');
	server.inputMode = 'url';
	server.enterKeyHint = 'go';
	const addressRow = document.createElement('div');
	Object.assign(addressRow.style, {display: 'flex', gap: '6px'});
	addressRow.append(server);

	const policy = document.permissionsPolicy ?? document.featurePolicy;
	const canReadClipboard = !!navigator.clipboard?.readText
		&& (!policy || policy.allowsFeature('clipboard-read'));
	let submit;
	let pasteFeedback;
	let pasteRequest = 0;
	if (canReadClipboard) {
		const paste = document.createElement('button');
		paste.type = 'button';
		paste.textContent = 'Вставить';
		Object.assign(paste.style, {
			flexShrink: '0', pointerEvents: 'auto', touchAction: 'auto',
			font: '16px system-ui, sans-serif', padding: '0 8px',
			color: '#fff', background: '#31445c', border: '1px solid #718298', borderRadius: '4px',
		});
		paste.addEventListener('click', async () => {
			server.focus();
			const request = ++pasteRequest;
			try {
				const text = (await navigator.clipboard.readText()).trim();
				if (request !== pasteRequest || root.hidden) return;
				if (!text) {
					pasteFeedback('В буфере нет текста');
					return;
				}
				server.value = text;
				server.setSelectionRange(text.length, text.length);
				pasteFeedback('');
			} catch {
				if (request === pasteRequest && !root.hidden) {
					pasteFeedback('Удержи поле «Сервер» и выбери «Вставить»');
				}
			}
		}, options);
		addressRow.append(paste);
	}
	server.addEventListener('input', () => { pasteRequest++; }, options);
	nick.addEventListener('keydown', (event) => {
		if (event.key === 'Enter' && !event.isComposing) {
			event.preventDefault();
			server.focus();
		}
	}, options);
	server.addEventListener('keydown', (event) => {
		if (event.key === 'Enter' && !event.isComposing) {
			event.preventDefault();
			submit();
		}
	}, options);

	const rows = [nick, addressRow];
	rows.forEach((row) => { row.style.position = 'absolute'; });
	root.append(...rows);
	let layout;
	let visible = false;
	function reposition() {
		root.hidden = !visible || !layout;
		if (root.hidden) return;
		const rect = canvas.getBoundingClientRect();
		for (let i = 0; i < rows.length; i++) {
			const [x, y, width, height] = layout[i];
			Object.assign(rows[i].style, {
				left: (rect.left + x * rect.width) + 'px',
				top: (rect.top + y * rect.height) + 'px',
				width: (width * rect.width) + 'px',
				height: (height * rect.height) + 'px',
			});
		}
		const font = Math.max(18, layout[2] * rect.height) + 'px';
		nick.style.fontSize = font;
		server.style.fontSize = font;
	}
	const observer = new ResizeObserver(reposition);
	observer.observe(canvas);
	window.addEventListener('resize', reposition, options);
	window.visualViewport?.addEventListener('resize', reposition, options);
	window.visualViewport?.addEventListener('scroll', reposition, options);

	return {
		init(nickValue, serverValue, nickPlaceholder, serverPlaceholder, onSubmit, onPasteFeedback) {
			nick.value = nickValue;
			server.value = serverValue;
			nick.placeholder = nickPlaceholder;
			server.placeholder = serverPlaceholder;
			submit = onSubmit;
			pasteFeedback = onPasteFeedback;
		},
		updateLayout(nx, ny, nw, nh, sx, sy, sw, sh, font) {
			layout = [[nx, ny, nw, nh], [sx, sy, sw, sh], font];
			reposition();
		},
		show(showFields) {
			visible = showFields;
			if (!visible) {
				pasteRequest++;
				if (root.contains(document.activeElement)) document.activeElement.blur();
			}
			reposition();
		},
		nickValue() { return nick.value; },
		serverValue() { return server.value; },
		focus(index) { (index === 0 ? nick : server).focus(); },
		detach() {
			events.abort();
			observer.disconnect();
			root.remove();
			document.body.style.touchAction = oldBodyTouchAction;
			canvas.style.touchAction = oldCanvasTouchAction;
			window.atacoolaConnectionFields = null;
		},
	};
})();
"""

var bridge: JavaScriptObject
var _submit_callback: JavaScriptObject
var _paste_callback: JavaScriptObject


func setup(nick: LineEdit, server: LineEdit, on_submit: Callable, on_paste_feedback: Callable) -> bool:
	JavaScriptBridge.eval(SETUP, true)
	bridge = JavaScriptBridge.get_interface("atacoolaConnectionFields")
	if bridge == null:
		return false
	_submit_callback = JavaScriptBridge.create_callback(on_submit)
	_paste_callback = JavaScriptBridge.create_callback(on_paste_feedback)
	bridge.init(nick.text, server.text, nick.placeholder_text, server.placeholder_text, _submit_callback, _paste_callback)
	return true


func update_layout(nick: Rect2, server: Rect2, viewport_size: Vector2, font_size: float) -> void:
	if viewport_size.x <= 0.0 or viewport_size.y <= 0.0:
		return
	var n := Rect2(nick.position / viewport_size, nick.size / viewport_size)
	var s := Rect2(server.position / viewport_size, server.size / viewport_size)
	bridge.updateLayout(n.position.x, n.position.y, n.size.x, n.size.y,
		s.position.x, s.position.y, s.size.x, s.size.y, font_size / viewport_size.y)

