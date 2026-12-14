"""Делает из страницы ГДД (docs/src/atacoola_gdd.html) простой HTML для импорта в Google Docs:
заголовки, абзацы, списки, таблицы. Без скриптов, вкладок и SVG.

Запуск: python tools/gdd_to_gdocs.py
"""
import os
import re

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..')
SRC = os.path.join(ROOT, 'docs', 'src', 'atacoola_gdd.html')
DST = os.path.join(ROOT, 'docs', 'Atacoola_GDD_google_docs.html')

TABLE = '<table border="1" cellpadding="6" style="border-collapse:collapse;width:100%">'
TH = '<th style="background:#E6EEF2;text-align:left">'

s = open(SRC, encoding='utf-8').read()

# служебное
for tag in ('script', 'style', 'svg'):
    s = re.sub(r'<%s\b.*?</%s>' % (tag, tag), '', s, flags=re.S)
s = re.sub(r'<nav\b.*?</nav>', '', s, flags=re.S)
s = re.sub(r'<(link|meta)\b[^>]*>', '', s)
s = re.sub(r'<title>.*?</title>', '', s, flags=re.S)
s = s.replace(' hidden>', '>')

# шкала зон -> таблица
zones = [('ВАЛ ВОЛН', 'опускается', '#DEF2FA', '#1F4A60'),
         ('x128', '380 px', '#6B0F33', '#FFFFFF'), ('x64', '357 px', '#4D1A61', '#FFFFFF'),
         ('x32', '333 px', '#332B73', '#FFFFFF'), ('x16', '310 px', '#144780', '#FFFFFF'),
         ('x8', '286 px', '#1F6BA6', '#FFFFFF'), ('x4', '262 px', '#2E8FC4', '#FFFFFF'),
         ('x2', '238 px', '#4FB3D9', '#0D3046'), ('x1', '119 px', '#80D4E6', '#0D3046'),
         ('ПЛЯЖ', '5 лежаков', '#F2DBA6', '#5A4520')]
rows = ''.join('<tr><td style="background:%s;color:%s"><b>%s</b></td><td style="background:%s;color:%s">%s</td></tr>'
               % (bg, fg, a, bg, fg, b) for a, b, bg, fg in zones)
s = re.sub(r'<div class="strip".*?<div class="beach">.*?</div>\s*</div>',
           '<table><tr><th>Зона (сверху вниз)</th><th>Высота в начале раунда</th></tr>%s</table>' % rows, s, flags=re.S)

# график сложности -> таблица
s = re.sub(r'<div class="chart">.*?</div>\s*</div>',
           '<table><tr><th>Таймер</th><th>Секунда раунда</th><th>Сложность</th><th>Ставка очков</th></tr>'
           '<tr><td>90 → 40</td><td>0 → 50</td><td>растёт 0 → 100%</td><td>×1 → ×3,2</td></tr>'
           '<tr><td>40 → 22</td><td>50 → 68</td><td>пик, 100%</td><td>×3,2 → ×4,0</td></tr>'
           '<tr><td>22 → 0</td><td>68 → 90</td><td>плавно спадает до 50%</td><td>×4,0 → ×5</td></tr></table>', s, flags=re.S)

# заголовки вкладок
titles = {'gdd': 'Часть 1. Геймдизайн', 'assets': 'Часть 2. Элементы и ресурсы', 'ideas': 'Часть 3. Идеи геймплея',
          'meta': 'Часть 4. Удержание и мета', 'roadmap': 'Часть 5. Дорожная карта'}
for sid, t in titles.items():
    s = re.sub(r'(<section class="panel" id="%s"[^>]*>)' % sid, r'\1<h1 style="page-break-before:always">%s</h1>' % t, s)
s = s.replace('<h1 style="page-break-before:always">Часть 1.', '<h1>Часть 1.', 1)

# чипы, идеи, группы
s = re.sub(r'<span class="chip[^"]*">(.*?)</span>', r'[\1]', s)
s = s.replace('<dl>', '<table>').replace('</dl>', '</table>')
s = re.sub(r'<dt>(.*?)</dt>\s*<dd>', r'<tr><td style="width:22%%"><b>\1</b></td><td>', s, flags=re.S)
s = s.replace('</dd>', '</td></tr>')
s = re.sub(r'<div class="group-title">(.*?)</div>', r'<h2>\1</h2>', s)
s = re.sub(r'(<div class="idea"[^>]*>\s*<header>)<h2>', r'\1<h3>', s)
s = re.sub(r'(<h3>[^<]*)</h2>', r'\1</h3>', s)

s = s.replace('<table>', TABLE).replace('<th>', TH)

head = ('<!doctype html><html lang="ru"><head><meta charset="utf-8"><title>Atacoola — геймдизайн-документ</title></head>'
        '<body style="font-family:Arial,sans-serif">')
open(DST, 'w', encoding='utf-8').write(head + s + '</body></html>')
print('ok', DST)
