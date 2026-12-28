/* Offline study tools. Addresses use the edition-specific table shared with iOS. */
(() => {
  const cache = new Map();
  function load(path) {
    if (!cache.has(path)) {
      const request = fetch('data/study/' + path + '.json').then(response => {
        if (!response.ok) throw new Error('Local study data not available.');
        return response.json();
      }).catch(error => { cache.delete(path); throw error; });
      cache.set(path, request);
      if (cache.size > 40) cache.delete(cache.keys().next().value);
    }
    return cache.get(path);
  }
  const addresses = new Map();
  function address(edition) {
    if (!addresses.has(edition)) addresses.set(edition, load('address/' + edition).then(rows => {
      const unit = [], chapters = {};
      for (const [id, b, c, v, run] of rows) {
        unit[id] = [b, c, v, run];
        ((chapters[b] ||= {})[c] ||= {})[v] = id;
      }
      return {unit, chapters};
    }).catch(error => { addresses.delete(edition); throw error; }));
    return addresses.get(edition);
  }
  async function mapping(from, to, b, c) {
    const [a, dest] = await Promise.all([address(from), address(to)]);
    const result = {};
    for (const [v, id] of Object.entries(a.chapters[b]?.[c] || {})) {
      if (dest.unit[id]) result[v] = dest.unit[id].slice(0, 3);
    }
    return result;
  }
  async function perBook(kind, b) {
    const books = await load(kind + '/books');
    return books.includes(b) ? load(kind + '/' + b) : {};
  }
  async function mappedRows(edition, b, c, to, table) {
    if (to === edition) return (await perBook(table, b))[c] || {};
    const index = await mapping(edition, to, b, c);
    const books = {};
    await Promise.all([...new Set(Object.values(index).map(([book]) => book))].map(async book => {
      books[book] = await perBook(table, book);
    }));
    const result = {};
    for (const [verse, [book, chapter, v]] of Object.entries(index)) {
      const value = books[book]?.[chapter]?.[v];
      if (value) result[verse] = value;
    }
    return result;
  }
  const original = (b, c, edition = state.translation) => mappedRows(edition, b, c, 'AKJV', 'tokens');
  async function notes(edition, b, c) {
    const rows = await mappedRows(edition, b, c, 'KJV', 'notes');
    return Object.fromEntries(Object.entries(rows).map(([v, items]) => [v, items.flat().join(' · ')]));
  }

  function el(tag, text, cls) {
    const node = document.createElement(tag);
    if (text != null) node.textContent = text;
    if (cls) node.className = cls;
    return node;
  }
  const p = text => el('p', text);
  const title = text => el('h3', text);
  function btn(text, action, block = false) {
    const node = el('button', text, block ? 'study-item' : '');
    node.type = 'button';
    node.onclick = action;
    return node;
  }
  function disclosure(label, ...children) {
    const node = el('details');
    node.append(el('summary', label), ...children);
    return node;
  }
  const clean = value => String(value ?? '').normalize('NFD').replace(/\p{M}/gu, '').toLocaleLowerCase('en');
  const basics = code => /^([GH])(\d+)[A-Z]*$/i.exec(code);
  function base(code) {
    const parts = basics(code);
    return parts ? parts[1].toUpperCase() + parts[2].padStart(4, '0') : '';
  }
  async function textAt(edition, b, c, v) {
    return (await getBook(edition, b))[c]?.find(row => String(row[0]) === String(v))?.[1] || '';
  }
  const verseLink = (b, c, v, edition, label) =>
    btn(label || ref(b, c, v), () => go(b, +c, String(v), edition), true);
  let backStack = [];
  function show(label, draw, root = false) {
    if (root) backStack = [];
    const open = () => {
      const main = document.querySelector('#main');
      const sheet = el('section', null, 'study-sheet');
      main.replaceChildren(sheet);
      if (backStack.length > 1) sheet.append(btn('‹ Back', () => {
        backStack.pop();
        backStack.at(-1)();
      }));
      sheet.append(el('h2', label));
      Promise.resolve().then(() => draw(sheet)).catch(err => {
        sheet.append(p(err.message || String(err)));
      });
      main.scrollTop = 0;
      window.scrollTo(0, 0);
    };
    backStack.push(open);
    open();
  }
  const style = el('style');
  style.textContent = `
  .study-sheet {max-width:56rem;margin:0 auto;padding:1rem;line-height:1.5}
  .study-sheet h2 {margin:1rem 0}.study-sheet h3 {margin:1.3rem 0 .4rem}
  .study-sheet p {white-space:pre-line;overflow-wrap:anywhere;margin:.6rem 0}
  .study-sheet button,.study-sheet select {margin:.15rem .3rem .15rem 0}
  .study-sheet .study-item {display:block;width:100%;text-align:start;white-space:pre-line;line-height:1.4;padding:.65rem}
  .study-sheet input[type=search]{width:100%;margin:.5rem 0;padding:.65rem}
  .study-sheet details {padding:.6rem 0}.study-sheet summary{cursor:pointer}
  .study-graph {overflow:auto;max-height:65vh;border:1px solid #8886;overscroll-behavior:contain}
  .study-canvas {position:relative;transform-origin:0 0}
  .study-canvas svg {position:absolute;inset:0}
  .study-canvas button {position:absolute;background:Canvas;color:CanvasText;border:1px solid #5280a4;border-radius:7px;white-space:pre-line;line-height:1.08;padding:0;margin:0;font-size:12px;overflow:hidden}
  .study-canvas small{position:absolute;transform:translate(-50%,-100%);font-size:10px}
  .study-track{position:relative;background:#8884;height:3px;margin:.35rem .5rem .8rem}.study-track span{display:block;position:absolute;height:5px;min-width:5px;background:#497192}
  `;
  document.head.append(style);
  function home() {
    show('Study', sheet => {
      for (const [label, action] of [
        ['Greek Dictionary', () => dictionary('G')], ['Hebrew / Aramaic Dictionary', () => dictionary('H')],
        ['Time line of actors', timeline], ['Family trees', trees]
      ]) sheet.append(btn(label, action, true));
      sheet.append(disclosure('Data sources', p('STEPBible.org · Tyndale House, CC BY 4.0. Initially Presbyterian. OpenBible.info cross-references, CC BY 4.0. Robert Rouse · Theographic Bible Metadata, CC BY-SA 4.0. Hitchcock’s historical namespace. Machine translations come from the OPUS-MT model.')));
    }, true);
  }

  function paged(box, rows, render) {
    box.replaceChildren();
    box.append(el('small', rows.length + ' hit'));
    let cursor = 0;
    function more() {
      const limit = Math.min(cursor + 50, rows.length);
      while (cursor < limit) box.append(render(rows[cursor++]));
      if (cursor < rows.length) {
        const next = btn('More results', () => { next.remove(); more(); });
        box.append(next);
      }
    }
    more();
  }
  const searchBox = (label, q = '') => {
    const input = el('input');
    input.type = 'search'; input.placeholder = label; input.setAttribute('aria-label', label); input.value = q;
    return input;
  };
  const addOption = (select, label, value) => select.add(new Option(label, value));
  async function nameMeaning(id) {
    const [index, texts, headwords] = await Promise.all(['names', 'readings', 'headwords'].map(load));
    const section = el('section');
    if (!index[id]) return section;
    section.append(title('Name reporting'));
    const shown = new Set();
    for (const target of index[id]) {
      if (headwords[target] && !id.startsWith('code/') && !id.startsWith('card/')) {
        section.append(p(headwords[target].join(' · ')));
      }
      for (const [source, hu, en] of texts[target] || []) {
        if (shown.has(source + hu + en)) continue;
        shown.add(source + hu + en);
        section.append(p([hu, en].filter(Boolean).join('\n')), el('small', source.startsWith('Hitchcock') ?
          source + ' · historical, uncertain interpretation' : source));
      }
    }
    if (!shown.size) section.append(p('Based on the sources processed, the name report is not known.'));
    return section;
  }
  function dictionary(lang = 'G', query = '') {
    const language = lang === 'H' ? 'H' : 'G';
    show(language === 'G' ? 'Greek Dictionary' : 'Hebrew / Aramaic Dictionary', async sheet => {
      const [catalog, cards] = await Promise.all([load('catalog'), load('cards')]);
      const q = searchBox('Word, Report or Strong Number', query);
      const output = el('div');
      const rows = [...cards.filter(row => row[12] === language).map(row => ({
        row, card:true, text:clean([row[2], row[3], row[4], row[5], row[6]].join(' '))
      })), ...catalog.filter(row => row[0][0] === language).map(row => ({row, text:clean(row.join(' '))}))];
      const historyKey = 'biblia.study.search.' + language;
      const history = el('div');
      function update() {
        const term = clean(q.value.trim()), parts = term.split(/\s+/), key = base(term);
        const matches = !term ? rows : rows.filter(({row, card, text}) => key ?
          (card ? row[5].split(' · ').some(c => base(c) === key) : base(row[0]) === key) : parts.every(t => text.includes(t)));
        paged(output, matches, ({row, card}) => btn(card ? row[2] + ' · ' + row[3] + '\n' + row[6] : row[1] + ' · ' + row[3] + '\n' + row[0] + ' · ' + row[2], () => {
          if (q.value.trim()) {
            const values = JSON.parse(localStorage.getItem(historyKey) || '[]');
            localStorage.setItem(historyKey, JSON.stringify([q.value.trim(), ...values.filter(v => v !== q.value.trim())].slice(0,40)));
          }
          if (card) cardPage(row); else entry(row[0]);
        }, true));
        history.replaceChildren();
        if (!term) for (const value of JSON.parse(localStorage.getItem(historyKey) || '[]')) {
          history.append(btn(value, () => { q.value = value; update(); }), btn('×', () => {
            const list = JSON.parse(localStorage.getItem(historyKey) || '[]').filter(item => item !== value);
            localStorage.setItem(historyKey, JSON.stringify(list)); update();
          }));
        }
      }
      sheet.append(q, history, output); q.oninput = update; update();
    });
  }
  async function appendExamples(sheet, code) {
    const rows = (await load('examples'))[base(code)] || [];
    if (!rows.length) return;
    const part = disclosure('Translation examples');
    for (const [form,b,c,v,note] of rows) {
      part.append(disclosure(form + ' · ' + ref(b,c,v), p(note), p(await textAt('KJV',b,c,v)), verseLink(b,c,v,'KJV')));
    }
    sheet.append(part);
  }
  function cardPage(card) {
    show(card[2], async sheet => {
      sheet.append(title(card[3]), p(card[4]), p([card[1],card[5]].filter(Boolean).join(' · ')),
        p(card[6]), p(card[10]), p(card[11]));
      if (card[7]) sheet.append(title(card[12] === 'G' ? 'Hebrew appropriate' : 'Greek compliant'), p([card[7], card[8], card[9]].join(' · ')));
      sheet.append(await nameMeaning('card/' + card[0]));
      for (const code of card[5].split(' · ')) if (base(code)) sheet.append(btn(code, () => entry(code)));
      await appendExamples(sheet, card[5]);
    });
  }
  function entry(code, token) {
    show(code, async sheet => {
      const [catalog, senses, grammar] = await Promise.all(['catalog', 'wordSenseNotes', 'morphologyHU'].map(load));
      const row = catalog.find(r => r[0] === code) || catalog.find(r => base(r[0]) === base(code));
      if (!row) { sheet.append(p('There is no dictionary entry for this figure.')); return; }
      const [id,lemma,roman,hu,en,forms,note] = row, prefix = id.slice(0,3);
      const data = await load('lex/' + prefix);
      const [root, definition, auto, group] = data[id];
      sheet.append(title(lemma), p(roman), p(senses[id]?.meanings?.join('\n') || forms?.split('; ').join('\n') || hu));
      if (auto) sheet.append(el('small','STEPBible · machine translation'));
      if (note || senses[id]?.note) sheet.append(p(senses[id]?.note || note));

      if (token) sheet.append(p([token[0], token[2], token[3], grammar[token[4]], token[4]].filter(Boolean).join(' · ')));
      sheet.append(await nameMeaning('code/' + id));
      const index = catalog.indexOf(row);
      for (const [label, next] of [['‹ Previous',catalog[index-1]],['Next ›',catalog[index+1]]]) {
        if (next && next[0][0] === id[0]) sheet.append(btn(label, () => entry(next[0])));
      }
      if (navigator.clipboard) sheet.append(btn('Copying article', async e => {
        try { await navigator.clipboard.writeText([id, lemma, roman, hu, forms, note].filter(Boolean).join('\n')); e.target.textContent='Copied'; }
        catch { e.target.textContent='Cannot copy'; }
      }));
      sheet.append(disclosure('Detailed definition · STEPBible (angol)', p(en), p(definition)));
      const related = Object.entries(data).filter(([key, value]) => group && value[3] === group && key !== id);
      if (related.length) sheet.append(disclosure('Other senses', ...related.map(([key]) => btn(key, () => entry(key)))));
      const cards = (await load('cards')).filter(card => card[5].split(' · ').some(c => base(c) === root));
      if (cards.length) sheet.append(disclosure('In the beginning, Igory', ...cards.map(card => btn(card[2], () => cardPage(card), true))));
      await appendExamples(sheet, id);
      const kjv = (await load('kjvForms/' + prefix))[root] || [];
      if (kjv.length) sheet.append(disclosure('KJV Translation Forms', p(kjv.map(([word,n]) => word+' ('+n+')').join(', '))));
      const refs = (await load('occ/' + prefix))[id] || [];
      const box = el('div');
      paged(box, refs, ([b,c,v]) => verseLink(b,c,v,'AKJV'));
      sheet.append(disclosure('Incidence · AKJV (' + refs.length + ')', box));
    });
  }
  async function crossLinks(edition, b, c, v) {
    const index = await address(edition), unit = index.chapters[b]?.[c]?.[v];
    if (!unit) return p('There is no numbering matching this verse in this edition.');
    const edges = (await load('cross/' + Math.floor(unit / 1000)))[unit] || [];
    const box = el('div');
    for (const edge of edges) {
      const [s, end] = Array.isArray(edge) ? edge : [edge, edge];
      const a = index.unit[s], z = index.unit[end];
      if (!a || !z || a[3] !== z[3]) continue;
      const first = ref(a[0], a[1], a[2]);
      let label = first;
      if (s !== end) label += '–' + (a[0] !== z[0] ? ref(z[0], z[1], z[2]) : a[1] !== z[1] ? z[1] + ',' + z[2] : z[2]);
      box.append(verseLink(...a.slice(0, 3), edition, label + '\n' + await textAt(edition, ...a.slice(0, 3))));
    }
    if (!box.childElementCount) box.append(p('There is no cross-reference to this verse in this edition.'));
    return box;
  }
  function tokenPage(b, c, v, token) {
    if (token[1]) return entry(token[1], token);
    show(token[0], async sheet => {
      const [gloss, grammar] = await Promise.all(['sourceGlosses', 'morphologyHU'].map(load));
      sheet.append(p(token[2]), p(gloss[token[3]] || ''), p(token[3]), p(grammar[token[4]] || ''), p(token[4]));
    });
  }
  function studyVerse(b, c, v, selected, offset) {
    const edition = state.translation, word = selected?.toLocaleLowerCase('en');
    show(selected || ref(b, c, v), async sheet => {
      const [tokensByVerse, marksByChapter, verseText, sourceNotes] = await Promise.all([
        original(b,c,edition), edition === 'KJV' ? perBook('marks',b) : {}, textAt(edition,b,c,v), notes(edition,b,c)
      ]);
      const tokens = tokensByVerse[v] || [], marks = marksByChapter[c]?.[v] || [];
      const cards = await load('cards'), byID = new Map(cards.map(row => [row[0], row]));
      if (selected) {
        const matching = marks.find(([term,id,start]) => {
          const value = term.toLocaleLowerCase('en');
          if (offset == null) return value === word;
          let pos = start;
          if (verseText.slice(pos,pos+term.length) !== term) {
            pos = verseText.indexOf(term);
            if (pos < 0 || pos !== verseText.lastIndexOf(term)) return false;
          }
          return offset >= pos && offset < pos + term.length;
        });
        if (matching && byID.has(matching[1])) { if (sheet.isConnected) { backStack.pop(); cardPage(byID.get(matching[1])); } return; }
        let code;
        const candidates = [...new Set(tokens.map(t => t[1]).filter(Boolean))];
        if (edition === 'KJV') {
          const aligns = (await perBook('alignment', b))[c]?.[v] || [];
          const bases = aligns.filter(row => row[0] === word).map(row => row[1]);
          const verified = candidates.filter(key => bases.length === 1 && base(key) === bases[0]);
          if (verified.length === 1) code = verified[0];
        }
        if (edition === 'KJV') {
          code = (await load('links/' + edition))[[b,c,v].join('.')]?.[word];
          if (!code) {
            const [catalog, aliases] = await Promise.all([load('catalog'),load('spellings')]);
            const names = catalog.filter(row => row[7] && candidates.includes(row[0]));
            const matches = names.filter(row => row[5].toLocaleLowerCase('en').split('; ').includes(word));
            const possible = matches.length ? matches : names.filter(row => aliases[word]?.includes(row[0]));
            if (possible.length === 1) code = possible[0][0];
          }
          if (!code) {
            const aliases = (await load('spellings'))[word] || [];
            const rows = (await load('catalog')).filter(row => row[7] && candidates.includes(row[0]));
            const exact = rows.filter(row => row[5].split('; ').some(form => form.toLocaleLowerCase('en') === word));
            const matches = exact.length ? exact : rows.filter(row => aliases.includes(row[0]));
            if (matches.length === 1) code = matches[0][0];
          }
        }
        if (code) { if (sheet.isConnected) { backStack.pop(); entry(code,tokens.find(t => t[1] === code)); } return; }
        sheet.append(p('There is no controlled word connection to this word. Choose from the words of the verse.'));
        if (edition === 'KJV') {
          const hints = (await load('candidates/' + edition))[word] || [];
          const present = hints.filter(key => candidates.includes(key));
          if (present.length) {
            sheet.append(title('Possible Vertical Correspondents'));
            for (const key of present) {
              const t = tokens.find(row => row[1] === key);
              sheet.append(btn(key + ' · ' + t[0], () => entry(key,t)));
            }
          }
        }
      }
      sheet.append(p(verseText), verseLink(b,c,v,edition,'Back to the reader'));
      const related = [...new Set(marks.map(row => row[1]))].map(id => byID.get(id)).filter(Boolean);
      if (related.length) sheet.append(disclosure('In the beginning, Igory', ...related.map(row => btn(row[2], () => cardPage(row), true))));
      sheet.append(title('Original text'));
      if (!tokens.length) sheet.append(p('There is no original word for this verse.'));
      const line = el('div');
      line.dir = tokens.some(t => t[1]?.startsWith('H')) ? 'rtl' : 'ltr';
      tokens.forEach(t => line.append(btn(t[0], () => tokenPage(b,c,v,t))));
      sheet.append(line);
      if (sourceNotes[v]) sheet.append(disclosure('KJV jegyzet', p(sourceNotes[v])));
      sheet.append(title('Cross-references'), await crossLinks(edition,b,c,v));
    }, true);
  }

  const year = value => (value < 0 ? 'Kr. e. ' : 'Kr. u. ') + Math.abs(value);
  const periods = [
    ['Total time line',-4100,100], ['Ancient history',-4100,-2100], ['Fathers',-2100,-1600],
    ['From Moses to the judges',-1600,-1050], ['Kings',-1050,-586],
    ['Detention and return',-586,-5], ['New Testament',-5,100], ['Unknown date']
  ];
  const dates = person => person.born != null && person.end != null ? year(person.born) + ' – ' + year(person.end) :
    person.born != null ? 'Birth · ' + year(person.born) : person.end != null ? 'End of Life · ' + year(person.end) :
    person.mention != null ? 'Igehely kora · ' + year(person.mention) : 'Unknown date';
  function timeline() {
    show('Time line of actors', async sheet => {
      const people = [...await load('peopleTimeline')];
      const start = row => row.born ?? row.end ?? row.mention;
      people.sort((a,b) => (start(a) ?? Infinity) - (start(b) ?? Infinity) || a.name.localeCompare(b.name,'hu'));
      const q = searchBox('Name of actor'), period = el('select'), list = el('div'), check = el('input'), label = el('label');
      check.type = 'checkbox'; label.append(check, ' Whole life paths only');
      periods.forEach(([name], index) => addOption(period, name, index));
      sheet.append(period,label,q,disclosure('Source of time line',p('The chronology of Theographic provides estimated years. The band represents the time between the two known endpoints. The age of the spell is the year assigned to the biblical mention. Robert Rouse · Theographic Bible Metadata, CC BY-SA 4.0.')),list);
      function render() {
        const id = Number(period.value), [,min,max] = periods[id], term = clean(q.value.trim());
        const rows = people.filter(row => {
          const a = start(row), z = row.end ?? a;
          return (!check.checked || row.born != null && row.end != null) &&
            (!term || clean(row.name+' '+row.original).includes(term)) &&
            (!id || (min == null ? a == null : a != null && a <= max && z >= min));
        });
        paged(list, rows, row => {
          const node = el('div');
          node.append(btn(row.name + '\n' + dates(row), () => {
            show(row.name, async detail => {
              detail.append(p(dates(row)),p(row.original),await nameMeaning('person/'+row.id));
              const parts = row.ref?.split('.');
              if (parts?.length === 3) detail.append(verseLink(...parts,'KJV'));
            });
          }, true));
          const a = start(row);
          if (a != null && min != null) {
            const position = value => Math.max(0, Math.min(100,100*(value-min)/(max-min)));
            const track = el('div',null,'study-track'), span = el('span');
            span.style.left=position(a)+'%'; span.style.width=(position(row.end ?? a)-position(a))+'%';
            if (row.born == null && row.end == null) span.style.transform='rotate(45deg)';
            track.append(span);node.append(track);
          }
          return node;
        });
      }
      q.oninput = period.onchange = check.onchange = render;
      render();
    });
  }
  function trees() {
    show('Family trees', async sheet => {
      const data = await load('familyTrees'), q = searchBox('Name or family tree'), list = el('div');
      function render() {
        const term = clean(q.value.trim());
        paged(list, data.filter(tree => !term || clean(tree.title).includes(term) || tree.nodes.some(n => clean(n.name).includes(term))),
          tree => btn(tree.title, () => family(tree, term && tree.nodes.find(n => clean(n.name).includes(term))),true));
      }
      sheet.append(q,list);q.oninput=render;render();
    });
  }
  function family(tree, focus) {
    show(tree.title, sheet => {
      sheet.append(p(tree.subtitle));
      const view = el('div',null,'study-graph'), size = el('div'), canvas = el('div',null,'study-canvas');
      const svg = document.createElementNS('http://www.w3.org/2000/svg','svg');
      canvas.style.width=tree.width+'px';canvas.style.height=tree.height+'px';
      svg.setAttribute('width',tree.width);svg.setAttribute('height',tree.height);
      for (const edge of tree.edges) {
        const line = document.createElementNS(svg.namespaceURI,'line');
        for (const [attr,val] of Object.entries({x1:edge.x,y1:edge.y,x2:edge.endX,y2:edge.endY,stroke:'currentColor'})) line.setAttribute(attr,val);
        if (edge.dashed) line.setAttribute('stroke-dasharray','4 3');
        svg.append(line);
      }
      canvas.append(svg);
      for (const caption of tree.labels) {
        const n = el('small',caption.text);n.style.left=caption.x+'px';n.style.top=caption.y+'px';canvas.append(n);
      }
      for (const person of tree.nodes) {
        const n = btn([person.name,person.detail].filter(Boolean).join('\n'), async () => {
          const card = (await load('cards')).find(row => row[0]===person.id);
          if (card) return cardPage(card);
          show(person.name, async detail => { detail.append(p(person.detail),await nameMeaning('tree/'+person.id)); });
        });
        Object.assign(n.style,{left:person.x+'px',top:person.y+'px',width:person.width+'px',height:person.height+'px'});canvas.append(n);
      }
      let zoom=1;
      const indicator=el('small');
      function scale(delta) {
        zoom=Math.min(4,Math.max(.35,zoom+delta));indicator.textContent=Math.round(zoom*100)+'%';
        canvas.style.transform='scale('+zoom+')';size.style.width=tree.width*zoom+'px';size.style.height=tree.height*zoom+'px';
        size.style.overflow='hidden';
      }
      size.append(canvas);view.append(size);
      sheet.append(btn('−',()=>scale(-.25)),indicator,btn('+',()=>scale(.25)),view);
      scale(0);
      if (focus) { view.scrollLeft=focus.x-view.clientWidth/2;view.scrollTop=focus.y-view.clientHeight/2; }
      sheet.append(disclosure('Sources · KJV',...tree.sources.map(s => disclosure(s.title,p(s.text)))));
    });
  }
  Object.assign(window, {studyHome:home, studyVerse, studyWord:studyVerse, studyToken:tokenPage,
    studyOriginal:original,studyMapping:mapping,studyNotes:notes,studyDictionary:dictionary,
    studyEntry:entry,studyNames:nameMeaning,studyTimeline:timeline,studyTrees:trees});
})();
