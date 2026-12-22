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
    document.querySelectorAll('.foot button').forEach(b => { b.disabled = false; });
    $('#live').textContent = 'Time is up. You can close.';
  }
}

function send(action) { window.webkit?.messageHandlers?.readlock?.postMessage({ action }); }
$('#close').addEventListener('click', () => send('close'));
$('#approve')?.addEventListener('click', () => send('approve'));
$('.scroll').focus();
