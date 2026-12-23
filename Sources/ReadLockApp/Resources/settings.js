// The page shows the settings and asks for changes. The app checks them, decides which deserve shame, and saves.
const $ = s => document.querySelector(s), $$ = s => [...document.querySelectorAll(s)];
let state = null, waiting = null;

function send(action, more) { window.webkit?.messageHandlers?.readlock?.postMessage({ action, ...more }); }
function el(tag, text, cls) { const e = document.createElement(tag); if (text != null) e.textContent = text; if (cls) e.className = cls; return e; }
const number = n => n.toLocaleString('en-US', { maximumFractionDigits: 1 });
const count = (n, unit) => `${number(n)} ${unit}${n === 1 ? '' : 's'}`;
const ask = (key, value) => send('change', { key, value });

// Called by the app when the window opens and after every change.
function show(next) {
  state = next;
  $('#broken').hidden = !state.broken;
  for (const r of $$('input[type=range]')) {
    [r.min, r.max] = state.limits[r.id];
    if ('never' in r.dataset) r.max = +r.max + 1;       // the last stop
    r.value = state.settings[r.id] === 'never' ? r.max : state.settings[r.id];
    drawLine(r, state.settings[r.id]);
  }
  $('#quiz').checked = state.settings.quiz;
  $('#models').disabled = !state.settings.quiz;
  models();
  const plain = f => f.length > 1 ? f.replace(/\/$/, '') : f;
  list($('#folders'), [...state.settings.folders.map(f => ['folders', f]), ...state.settings.extraFolders.map(f => ['extraFolders', f])], plain);
  for (const key of ['nameEndings', 'excludedFolders']) list($('#' + key), state.settings[key].map(v => [key, v]), v => v);
  preview();
}

const valueOf = r => 'never' in r.dataset && r.value === r.max ? 'never' : Number(r.value);

function drawLine(range, value) {
  const never = value === 'never', text = never ? 'never' : ('never' in range.dataset ? 'after ' : '') + count(value, range.dataset.unit);
  if ('never' in range.dataset) $('#givingup').textContent = never ? 'I keep at it until I pass, or until the time is up and I close it without approving.' : 'Once the time is up too, I can approve without understanding. I have to admit it first.';
  $(`mark[data-for=${range.id}]`).textContent = text;
  range.setAttribute('aria-valuetext', text);
  range.style.setProperty('--p', 100 * (range.value - range.min) / (range.max - range.min) + '%');
}

function models() {
  const now = state.settings.quizModel, known = ['haiku', 'sonnet', 'opus'], box = $('.models');
  const names = known.includes(now) ? known : [...known, now];
  if (box.dataset.names !== names.join()) {
    box.dataset.names = names.join();
    box.replaceChildren(...names.map(name => {
      const label = el('label'), input = el('input');
      input.type = 'radio'; input.name = 'model'; input.value = name;
      input.addEventListener('change', () => ask('quizModel', name));
      label.append(input, known.includes(name) ? name[0].toUpperCase() + name.slice(1) : name);
      return label;
    }));
  }
  $$('.models input').forEach(i => { i.checked = i.value === now; });
}

function list(box, items, name) {
  const at = [...box.querySelectorAll('.x')].indexOf(document.activeElement);
  box.replaceChildren(...items.map(([key, value]) => {
    const li = el('li', name(value)), x = el('button', '×', 'x');
    x.type = 'button'; x.setAttribute('aria-label', `Remove ${name(value)}`);
    x.addEventListener('click', () => ask(key, state.settings[key].filter(v => v !== value)));
    li.append(x);
    return li;
  }));
  // The button you pressed is gone, so move on to the next one instead of losing your place.
  if (at >= 0) ([...box.querySelectorAll('.x')][Math.min(at, items.length - 1)] ?? box.parentElement.querySelector('.add input')).focus();
}

// What these settings would do to a document you know. Follows the sliders while you drag; the app does the real sum when it locks.
function preview() {
  const at = id => Number($('#' + id).value), clock = s => `${Math.floor(s / 60)}:${String(Math.round(s % 60)).padStart(2, '0')}`;
  const words = state.words || 2300, needed = Math.round(words / at('wordsPerMinute') * 60);
  const seconds = Math.min(needed, at('maxLockMinutes') * 60, at('dailyMinutes') * 60);
  $('#what').textContent = state.document ? `${state.document} would lock you for` : 'A plan of 2,300 words would lock you for';
  $('#time').textContent = clock(seconds);
  $('#why').textContent = seconds < needed ? `It takes ${clock(needed)} to read. You'd be let out early.` : `Enough for all ${number(words)} words.`;
  $('#used').style.width = Math.min(100, 100 * state.today / at('dailyMinutes')) + '%';
  $('#today').textContent = `${number(state.today)} of ${count(at('dailyMinutes'), 'minute')} used today`;
}

// Called by the app: how the last change went.
function said(text) { $('#said').textContent = text; }

// A slider asks once you let go. With the keyboard there's no letting go, so it waits until you stop or move on.
for (const r of $$('input[type=range]')) {
  let dragging = false, changed = false;
  const settle = () => { clearTimeout(waiting); if (changed) { changed = false; ask(r.id, valueOf(r)); } };
  r.addEventListener('pointerdown', () => { dragging = true; });
  addEventListener('pointerup', () => { if (dragging) { dragging = false; setTimeout(settle); } });
  r.addEventListener('input', () => { changed = true; drawLine(r, valueOf(r)); preview(); said(''); clearTimeout(waiting); if (!dragging) waiting = setTimeout(settle, 900); });
  r.addEventListener('blur', settle);
}
$('#quiz').addEventListener('change', e => ask('quiz', e.target.checked));
for (const form of $$('.add')) form.addEventListener('submit', e => {
  e.preventDefault();
  const input = form.querySelector('input'), key = form.dataset.list, value = input.value.trim();
  if (value) ask(key, [...state.settings[key], value]);
});
// Called by the app once what you typed is in the list, so that a refused one stays there to fix.
function added(key) { const input = $(`form[data-list=${key}] input`); if (input) input.value = ''; }
$$('[data-do]').forEach(b => b.addEventListener('click', () => send(b.dataset.do)));

// The popup. Escape is the same as staying.
let from = null;
function shame(joke) {
  from = document.activeElement;
  for (const part of ['stamp', 'title', 'body', 'change', 'record']) $('#s-' + part).textContent = joke[part];
  $('#loosen').textContent = joke.loosen;
  if (!$('#shame').open) $('#shame').showModal();
  $('#stay').focus();
  if (document.body.className === 'alone') send('size', { height: $('#shame').offsetHeight });      // the window fits the joke
}
function answer(action) { $('#shame').close(); if (from?.isConnected) from.focus(); send(action); }
$('#stay').addEventListener('click', () => answer('stay'));
$('#loosen').addEventListener('click', () => answer('loosen'));
$('#shame').addEventListener('cancel', e => { e.preventDefault(); answer('stay'); });
