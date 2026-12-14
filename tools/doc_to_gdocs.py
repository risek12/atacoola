"""Делает из страницы-документа (docs/src/*.html) простой HTML для импорта в Google Docs:
заголовки, абзацы, списки, таблицы. Без стилей, скриптов и меню.

Запуск: python tools/doc_to_gdocs.py docs/src/online_playtest.html docs/Online_Playtest_google_docs.html
"""
import re
import sys

src, dst = sys.argv[1], sys.argv[2]
s = open(src, encoding='utf-8').read()

title = re.search(r'<title>(.*?)</title>', s, flags=re.S)
title = title.group(1).strip() if title else 'Документ'

for tag in ('script', 'style', 'svg', 'nav'):
    s = re.sub(r'<%s\b.*?</%s>' % (tag, tag), '', s, flags=re.S)
s = re.sub(r'<(link|meta)\b[^>]*>', '', s)
s = re.sub(r'<title>.*?</title>', '', s, flags=re.S)

# схема-цепочка -> таблица в одну строку
def flow(m):
    boxes = re.findall(r'<div class="box[^"]*">(.*?)</div>', m.group(0), flags=re.S)
    cells = ''.join('<td>%s</td>' % re.sub(r'<span class="tag">(.*?)</span>', r'<i>\1</i><br>', b)
                    .replace('<span>', '<br>').replace('</span>', '') for b in boxes)
    return '<table><tr>%s</tr></table>' % cells
s = re.sub(r'<div class="flow">.*?</div>\s*</div>\s*(?=<p>)', flow, s, flags=re.S)

# примечания -> абзац с пометкой
s = re.sub(r'<div class="note[^"]*">(.*?)</div>', r'<p style="background:#EEF4F6;padding:6px"><b>Важно:</b> \1</p>', s, flags=re.S)
s = re.sub(r'<div class="mock">(.*?)</div>', r'<pre style="font-family:Consolas,monospace;font-size:9pt">\1</pre>', s, flags=re.S)
s = re.sub(r'<div class="table">(.*?)</div>', r'\1', s, flags=re.S)

s = s.replace('<table>', '<table border="1" cellpadding="6" style="border-collapse:collapse;width:100%">')
s = s.replace('<th>', '<th style="background:#E6EEF2;text-align:left">')
s = re.sub(r'<(header|main|article|div|span)\b[^>]*>', '', s)
s = re.sub(r'</(header|main|article|div|span)>', '', s)
s = re.sub(r' class="[^"]*"', '', s)
s = re.sub(r'\n\s*\n+', '\n', s)

out = ('<!doctype html><html lang="ru"><head><meta charset="utf-8"><title>%s</title></head>'
       '<body style="font-family:Arial,sans-serif">\n%s\n</body></html>\n' % (title, s.strip()))
open(dst, 'w', encoding='utf-8').write(out)
print('ok', dst)
