const $ = s => document.querySelector(s);
let minute = -1, finished = false;

function clockText(s) {
  const h = Math.floor(s / 3600), m = Math.floor(s % 3600 / 60), x = String(s % 60).padStart(2, '0');
  return h ? `${h}:${String(m).padStart(2, '0')}:${x}` : `${m}:${x}`;
}

function spoken(s) {
  const m = Math.ceil(s / 60);
  return m > 1 ? `${m} minutes left` : s > 0 ? 'Less than a minute left' : 'Time is up';
}

// Called by the app every second. The app owns the clock, so it can pause while the screen is locked.
function update(left, total, paused) {
  $('#t').textContent = clockText(left);
  $('#t').setAttribute('aria-label', spoken(left));
  $('#b').style.width = (total ? 100 * (total - left) / total : 100) + '%';
  $('#state').textContent = paused ? 'Paused while the screen is locked.' : '';
  const m = Math.ceil(left / 60);
  if (left > 0 && m !== minute && (m <= 5 || m % 5 === 0)) { minute = m; $('#live').textContent = spoken(left); }
  if (left === 0 && !finished) {
    finished = true;
    $('#cl').textContent = 'You can go';
    $('#note').textContent = 'Whether you read it is between you and the document.';
    document.querySelectorAll('#close, #approve').forEach(b => { b.disabled = false; });
    $('#exit').textContent = '';
    $('#live').textContent = 'Time is up. You can close.';
  }
}

function send(action, more) { window.webkit?.messageHandlers?.readlock?.postMessage({ action, ...more }); }
$('#close').addEventListener('click', () => send('close'));
$('#approve')?.addEventListener('click', () => send('approve'));

// The quiz. The app says which phase it's in and grades the answers; this only draws it and sends picks.
let state = { phase: 'off' }, picks = [], at = 0, open = false;

function el(tag, text, cls) {
  const e = document.createElement(tag);
  if (text != null) e.textContent = text;
  if (cls) e.className = cls;
  return e;
}
function button(text, run, cls) { const b = el('button', text, cls); b.type = 'button'; b.addEventListener('click', run); return b; }
function row(...buttons) { const r = el('div', null, 'row'); r.append(...buttons); return r; }

function show(quiz) {
  open = quiz;
  $('#quiz').hidden = !quiz; $('.scroll').hidden = quiz;
  (quiz ? $('#quiz h1, #quiz legend') : $('.scroll'))?.focus();
  label();
}
function label() {
  const b = $('#quizme'), p = state.phase, begun = !!state.round;
  b.hidden = p === 'off' || p === 'unavailable';
  b.textContent = open ? 'Back to the document' : begun ? 'Back to the quiz' : 'Quiz me';
  $('#quiznote').textContent = p === 'unavailable' ? 'No quiz this time. Read until the time is up.' : begun ? ''
    : p === 'writing' ? 'Claude is writing your questions.' : 'Get every question right and you can go.' + (p === 'idle' ? ' Claude needs about a minute to write them.' : '');
}
function sheet(...parts) {
  const s = el('div', null, 'sheet'); s.append(...parts);
  $('#quiz').replaceChildren(s); $('#quiz').scrollTop = 0;
  s.querySelector('h1, legend')?.setAttribute('tabindex', '-1');
}

function drawQuestion() {
  const q = state.questions[at], last = at === state.questions.length - 1, set = el('fieldset');
  const next = button(last ? 'Finish' : 'Next', () => {
    if (last) return send('submit', { picks });
    at++; drawQuestion(); show(true);
  }, 'main');
  next.disabled = picks[at] == null;
  set.append(el('legend', q.text), ...q.options.map((o, i) => {
    const l = el('label'), r = el('input');
    r.type = 'radio'; r.name = 'option'; r.checked = picks[at] === i;
    r.addEventListener('change', () => { picks[at] = i; next.disabled = false; });
    l.append(r, el('span', o)); return l;
  }));
  const back = button('Previous', () => { at--; drawQuestion(); show(true); });
  sheet(el('p', `Question ${at + 1} of ${state.questions.length}`, 'soft'), set, at ? row(back, next) : row(next));
}

function drawWaiting() {
  sheet(el('h1', 'Writing your questions…'), el('p', 'This usually takes about a minute. They appear here when they\'re ready. You can read the document until then.', 'soft'));
}

function drawReview() {
  const n = state.missed.length;
  sheet(el('h1', `${state.total - n} of ${state.total} right`),
    el('p', `Here's what you missed. ${n > 1 ? 'You then get a new question on each of these.' : 'You then get a new question about it.'}`, 'soft'),
    ...state.missed.map(m => {
      const d = el('div', null, 'miss'), was = el('div', null, 'was'), is = el('div', null, 'is');
      was.append(el('p', 'You chose', 'soft'), el('p', m.picked), el('p', m.mistake));
      is.append(el('p', 'Correct answer', 'soft'), el('p', m.right), el('p', m.why));
      d.append(el('h2', m.text), was, is, el('p', 'From the document', 'soft'), ...m.quotes.map(q => el('blockquote', q)));
      return d;
    }),
    row(button('New questions', () => send('next'), 'main')));
}

function drawPassed() {
  const t = el('textarea'); t.rows = 4; t.id = 'missing'; t.maxLength = state.longestNote; t.setAttribute('aria-labelledby', 'ask');
  const ask = el('p', 'Is anything missing, or not what you wanted? Leave this empty if it\'s fine.'); ask.id = 'ask';
  const go = button('Approve', () => t.value.trim() ? send('changes', { note: t.value }) : send('approve'), 'main');
  t.addEventListener('input', () => { go.textContent = t.value.trim() ? 'Send to Claude' : 'Approve'; });
  sheet(el('h1', 'All right. You know what you\'re approving.'), ask, t, row(go));
  $('#approve')?.remove();
  $('#exit').textContent = '';
  $('#close').disabled = false; $('#cl').textContent = 'You can go';
}

// Called by the app whenever the quiz changes.
function quiz(s) {
  const was = state, same = was.phase === s.phase && was.round === s.round;
  state = s;
  if (same) return label();
  if (s.phase === 'asking') { picks = []; at = 0; drawQuestion(); show(was.phase !== 'off'); }
  else if (s.phase === 'review') { drawReview(); show(true); }
  else if (s.phase === 'passed') { drawPassed(); show(true); }
  else if (s.phase === 'writing') { drawWaiting(); was.phase === 'idle' ? show(true) : label(); }
  else if (s.phase === 'ready' && open) send('quiz');     // you were waiting for them
  else { if (open) show(false); label(); }
  if (s.phase === 'ready' && !open) $('#live').textContent = 'Your questions are ready.';
}
$('#quizme').addEventListener('click', () => {
  if (state.phase === 'idle' || state.phase === 'ready') send('quiz'); else show(!open);
});
$('.scroll').focus();
