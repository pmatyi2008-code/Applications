from pathlib import Path
p=Path('dashboard.html');s=p.read_text()
s=s.replace('<div id="wx">Loading weather…</div>', '<button id="wx" type="button" aria-haspopup="dialog" title="Open detailed weather">Loading weather…</button>')
a=s.index('/* WEATHER_STYLES_START */') if '/* WEATHER_STYLES_START */' in s else s.index('</style>')
b=s.index('</style>',a)
s=s[:a]+'/* WEATHER_STYLES_START */\n'+Path('weather/weather.css').read_text()+'\n'+s[b:]
if '<dialog id="weatherdialog"' not in s:s=s.replace('<script>',Path('weather/weather.html').read_text()+'\n<script>',1)
a=s.index('/* WEATHER_FEATURE_START */') if '/* WEATHER_FEATURE_START */' in s else s.index('async function weather() {')
b=s.index('const esc = ',a)
s=s[:a]+'/* WEATHER_FEATURE_START */\n'+Path('weather/weather.js').read_text()+'\n/* WEATHER_FEATURE_END */\n\n'+s[b:]
if '/* WEATHER_EVENTS_START */' in s:
 a=s.index('/* WEATHER_EVENTS_START */');b=s.index('/* WEATHER_EVENTS_END */',a)+len('/* WEATHER_EVENTS_END */');s=s[:a]+s[b:]
s=s.replace('tick(); refreshAll();','/* WEATHER_EVENTS_START */\n'+Path('weather/events.js').read_text()+'\n/* WEATHER_EVENTS_END */\n\ntick(); refreshAll();')
p.write_text(s)
