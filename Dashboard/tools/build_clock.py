from pathlib import Path
root = Path(__file__).resolve().parent.parent
p = root / 'dashboard.html'
s = p.read_text()
a = s.index('/* CLOCK_STYLES_START */')
# Later features share the style and script blocks; preserve their contents.
b = s.index('/* WEATHER_STYLES_START */', a) if '/* WEATHER_STYLES_START */' in s[a:] else s.index('</style>', a)
s = s[:a] + '/* CLOCK_STYLES_START */\n' + (root / 'clock/clock.css').read_text() + '\n' + s[b:]
a = s.index('<dialog id="clockview"')
b = s.index('</aside>', s.index('<aside id="clockalert"', a)) + len('</aside>')
s = s[:a] + (root / 'clock/clock.html').read_text().rstrip() + s[b:]
a = s.index('/* CLOCK_FEATURE_START */')
b = s.index('/* CLOCK_FEATURE_END */', a) + len('/* CLOCK_FEATURE_END */')
s = s[:a] + '/* CLOCK_FEATURE_START */\n' + (root / 'clock/clock.js').read_text() + '\n/* CLOCK_FEATURE_END */' + s[b:]
p.write_text(s)
