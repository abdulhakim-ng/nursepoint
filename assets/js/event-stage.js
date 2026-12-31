/* NursePoint Academy - Event Center redesign: the SHARED LIVE STAGE. The administrator and every participant render the same database state
   (event_stage_state / admin_stage_state). Nothing here decides anything: the database decides who is on stage, who may speak and for how long.
   Realtime broadcast is only a "refresh now" hint; a poll every 3 s is the reliable fallback, and a page refresh restores the stage from the database. */
(function () {
  'use strict';
  var NP = window.NP, el = NP.el;
  var REACT = [['like', '\uD83D\uDC4D', 'Like'], ['love', '\u2764\uFE0F', 'Love'], ['applause', '\uD83D\uDC4F', 'Applause']];
  function mmss(s) { s = Math.max(0, Math.round(s)); return String(Math.floor(s / 60)).padStart(2, '0') + ':' + String(s % 60).padStart(2, '0'); }
  var ERR = { speaking_time_expired: 'Your speaking time has ended.', not_your_turn: 'It is not your turn to write.', rate_limited: 'Please slow down.', speaker_busy: 'Another speaker is speaking right now. Please wait.',
    slot_bad_state: 'That is no longer possible. Please refresh.', nothing_on_stage: 'Nothing is on stage right now.', event_not_live: 'The event is not live.' };
  function err(e) { var m = String((e && e.message) || ''); for (var k in ERR) if (m.indexOf(k) > -1) return ERR[k]; return NP.eventError ? NP.eventError(e) : 'Something went wrong.'; }

  NP.eventStageView = function (box, o) {
    var sb = o.sb, id = o.eventId, st = null, off = 0, verKey = '', spKey = '', timer = null, tick = null, busy = false, certImg = {}, sigP = null, floatLayer;
    box.classList.add('eu-stage-wrap');
    var screen = el('div', null, 'eu-screen'), reacts = el('div', null, 'eu-reacts'), speak = el('div', null, 'eu-speak'); floatLayer = el('div', null, 'eu-floats');
    var scr = el('div', null, 'eu-screen-box'); scr.appendChild(screen); scr.appendChild(floatLayer); box.appendChild(scr); box.appendChild(reacts); box.appendChild(speak);

    async function certPic(c) {
      if (certImg[c.certificate_no]) return certImg[c.certificate_no];
      sigP = sigP || NP.getEventSignature(sb);
      var url = NP.eventCertPreview(await NP.eventCertCanvas(c, await sigP)); certImg[c.certificate_no] = url; return url;
    }
    async function drawScreen(s) {
      var it = s.item, state = s.stage.state; screen.textContent = ''; screen.className = 'eu-screen ' + state + (it ? ' k-' + it.kind : '');
      var top = el('div', null, 'eu-screen-top');
      var live = el('span', state === 'paused' ? 'PAUSED' : (s.event_status === 'live' ? 'LIVE' : s.event_status === 'ended' ? 'ENDED' : 'NOT STARTED'), 'eu-live ' + (state === 'paused' ? 'paused' : s.event_status));
      top.appendChild(live); screen.appendChild(top);
      if (!it) {
        var w = el('div', null, 'eu-idle'); w.appendChild(el('div', 'NURSEPOINT ACADEMY', 'eu-brand-big'));
        w.appendChild(el('p', state === 'ended' ? 'The presentation has ended. Thank you for joining us.' : 'The ceremony will begin shortly. Please stay on this page.', 'eu-idle-text')); w.appendChild(el('em', 'Knowledge \u2022 Skills \u2022 Excellence')); screen.appendChild(w); return;
      }
      var b = el('div', null, 'eu-item');
      if (it.kind === 'certificate' && it.certificate) {
        var img = new Image(); img.alt = 'Certificate: ' + it.certificate.student_name + ', ' + it.certificate.achievement; img.className = 'eu-cert'; img.src = await certPic(it.certificate); b.appendChild(img);
        b.appendChild(el('p', it.certificate.student_name + ' \u2013 ' + it.certificate.achievement, 'eu-cap'));
        if (it.certificate.is_mine) b.appendChild(el('p', 'Congratulations! This is your certificate. You can download it from My Certificates.', 'eu-mine'));
      } else if (it.kind === 'award' && it.award) {
        b.appendChild(el('div', '\uD83C\uDFC6', 'eu-trophy')); b.appendChild(el('h2', it.award.title || it.title, 'eu-h')); if (it.award.awardee_name || it.award.student_name) b.appendChild(el('p', it.award.awardee_name || it.award.student_name, 'eu-awardee'));
        if (it.award.reason) b.appendChild(el('p', it.award.reason, 'eu-body'));
      } else { b.appendChild(el('h2', it.title, 'eu-h')); if (it.body) b.appendChild(el('p', it.body, 'eu-body')); }
      screen.appendChild(b);
    }
    function drawReacts(s) {
      reacts.textContent = ''; var on = s.stage.state === 'live' && s.item;
      REACT.forEach(function (r) {
        var bt = el(o.admin ? 'div' : 'button', null, 'eu-react ' + r[0]); if (!o.admin) { bt.type = 'button'; bt.disabled = !on; bt.setAttribute('aria-label', r[2]); }
        bt.appendChild(el('span', r[1], 'e')); bt.appendChild(el('b', String(s.reactions[r[0]] || 0))); bt.appendChild(el('small', r[2]));
        if (!o.admin) bt.addEventListener('click', function () { react(r[0], bt); }); reacts.appendChild(bt);
      });
    }
    function floatUp(kind) {
      var r = REACT.filter(function (x) { return x[0] === kind; })[0]; if (!r || !floatLayer) return; var f = el('span', r[1], 'eu-float'); f.style.left = (10 + Math.random() * 80) + '%'; floatLayer.appendChild(f);
      setTimeout(function () { if (f.parentNode) f.parentNode.removeChild(f); }, 2200);
    }
    async function react(kind, bt) {
      bt.disabled = true; var r = await sb.rpc('event_react', { p_event: id, p_kind: kind }); setTimeout(function () { bt.disabled = !(st && st.stage.state === 'live' && st.item); }, 350);
      if (r.error) { var n = box.querySelector('.eu-react-note'); if (!n) { n = el('p', '', 'eu-react-note hint'); reacts.parentNode.insertBefore(n, reacts.nextSibling); } n.textContent = err(r.error); return; }
      var n2 = box.querySelector('.eu-react-note'); if (n2) n2.textContent = ''; floatUp(kind); if (st) { st.reactions = r.data; drawReacts(st); }
    }
    function remaining(slot) { return slot.status === 'speaking' ? slot.remaining_seconds - (Date.now() + off - slot._at) / 1000 : slot.remaining_seconds; }
    function drawSpeak(s) {
      speak.textContent = ''; var sp = s.speaking, cur = sp.current, my = s.my_slot;
      if (!cur && !my && !sp.next && !sp.messages.length) { speak.hidden = true; return; } speak.hidden = false;
      var h = el('div', null, 'eu-speak-head'); h.appendChild(el('h3', 'Speaking session')); speak.appendChild(h);
      if (cur) {
        cur._at = Date.now() + off; var c = el('div', null, 'eu-speaker'); c.appendChild(el('div', NP.ec.initials(cur.student_name), 'eu-avatar'));
        var d = el('div'); d.appendChild(el('strong', cur.student_name + (cur.is_me ? ' (you)' : ''))); d.appendChild(el('small', 'Speaker ' + cur.position + ' \u2022 ' + Math.round(cur.duration_seconds / 60 * 10) / 10 + ' min' + (cur.status === 'paused' ? ' \u2022 paused' : '')));
        c.appendChild(d); var t = el('div', mmss(remaining(cur)), 'eu-timer'); t.dataset.slot = cur.id; c.appendChild(t); speak.appendChild(c);
      } else if (sp.next) { speak.appendChild(el('p', 'Next speaker: ' + sp.next.student_name + ' (' + Math.round(sp.next.duration_seconds / 60 * 10) / 10 + ' min)', 'eu-next')); }
      var log = el('div', null, 'eu-speak-log'); log.setAttribute('role', 'log'); log.setAttribute('aria-live', 'polite');
      sp.messages.forEach(function (m) { var r = el('p'); r.appendChild(el('b', m.author_name + ': ')); r.appendChild(document.createTextNode(m.body)); log.appendChild(r); }); if (sp.messages.length) speak.appendChild(log);
      if (!o.admin && my) {
        var box2 = el('div', null, 'eu-my');
        if (my.status === 'invited') {
          box2.appendChild(el('p', 'You are invited to speak (' + Math.round(my.duration_seconds / 60 * 10) / 10 + ' min). Your timer starts only when you press the button.')); var b = el('button', 'START SPEAKING', 'btn btn-green'); b.type = 'button'; b.addEventListener('click', async function () { b.disabled = true; var r = await sb.rpc('speaking_start', { p_slot: my.id }); if (r.error) { box2.appendChild(el('p', err(r.error), 'hint')); b.disabled = false; return; } refresh(); }); box2.appendChild(b);
        } else if (cur && cur.is_me) {
          var f = el('form', null, 'eu-speak-form'), ta = el('input'); ta.type = 'text'; ta.maxLength = 500; ta.placeholder = 'Write your message\u2026'; ta.setAttribute('aria-label', 'Your message'); ta.disabled = cur.status === 'paused';
          var send = el('button', 'Send', 'btn btn-gold btn-sm'); send.type = 'submit'; send.disabled = cur.status === 'paused'; var fin = el('button', 'FINISH SPEAKING', 'btn btn-navy btn-sm'); fin.type = 'button'; var note = el('p', '', 'hint');
          f.appendChild(ta); f.appendChild(send); f.addEventListener('submit', async function (e) { e.preventDefault(); var v = ta.value.trim(); if (!v) return; send.disabled = true; var r = await sb.rpc('speaking_submit', { p_slot: cur.id, p_body: v }); send.disabled = false;
            if (r.error) { note.textContent = err(r.error); return; } if (r.data && r.data.ok === false) { note.textContent = err({ message: r.data.error }); refresh(); return; } ta.value = ''; note.textContent = ''; refresh(); });
          fin.addEventListener('click', async function () { fin.disabled = true; var r = await sb.rpc('speaking_finish', { p_slot: cur.id }); if (r.error) { note.textContent = err(r.error); fin.disabled = false; return; } refresh(); });
          box2.appendChild(f); box2.appendChild(fin); box2.appendChild(note);
        }
        speak.appendChild(box2);
      }
    }
    function tickTimer() { var t = speak.querySelector('.eu-timer'); if (!t || !st || !st.speaking.current) return; var s = remaining(st.speaking.current); t.textContent = mmss(s); t.classList.toggle('low', s <= 30); if (s <= 0 && st.speaking.current.status === 'speaking') refresh(); }
    async function refresh() {
      if (busy) return; busy = true;
      try {
        var r = await sb.rpc(o.admin ? 'admin_stage_state' : 'event_stage_state', o.admin ? { p_event: id } : { p_event: id }); if (r.error || !r.data) { if (o.onError) o.onError(r.error); return; }
        var s = r.data; off = new Date(s.server_time).getTime() - Date.now(); var k = s.stage.version + ':' + s.event_status + ':' + (s.item ? s.item.id : ''), rk = JSON.stringify(s.reactions) + s.stage.state;
        var sk = JSON.stringify(s.speaking.messages.length) + JSON.stringify(s.speaking.current && [s.speaking.current.id, s.speaking.current.status, s.speaking.current.duration_seconds]) + JSON.stringify(s.speaking.next && s.speaking.next.id) + JSON.stringify(s.my_slot && [s.my_slot.id, s.my_slot.status]);
        var prev = st; st = s;
        if (k !== verKey) { verKey = k; await drawScreen(s); }
        if (!prev || rk !== (prev.__rk)) { s.__rk = rk; var pr = prev && prev.reactions; drawReacts(s); if (pr && !o.admin) { REACT.forEach(function (x) { if ((s.reactions[x[0]] || 0) > (pr[x[0]] || 0)) floatUp(x[0]); }); } } else s.__rk = rk;
        if (sk !== spKey) { spKey = sk; drawSpeak(s); } else if (s.speaking.current) { s.speaking.current._at = Date.now() + off; }
        if (o.onState) o.onState(s);
      } finally { busy = false; }
    }
    return {
      refresh: refresh, state: function () { return st; },
      start: function () { refresh(); timer = setInterval(function () { if (!document.hidden) refresh(); }, o.interval || 3000); tick = setInterval(tickTimer, 500); },
      stop: function () { clearInterval(timer); clearInterval(tick); }
    };
  };
})();
