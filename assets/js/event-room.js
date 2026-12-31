/* NursePoint Academy - Event Center (Stages E2, E3, E6, E7): the student's live room. Registration, joining and leaving, online count, host announcements,
   published awards, live text chat (Realtime with a polling fallback), and, after the event, feedback and the approved record.
   Display only: the database decides who may do what (migrations 0024-0029). All text from the database is inserted with textContent. */
(function () {
  'use strict';
  var NP = window.NP, el = NP.el, ec = NP.ec;
  var HB = 45000, AW = 8000, POLL_FAST = 7000, POLL_SLOW = 30000;

  function btn(label, cls, fn) { var b = el('button', label, cls); b.type = 'button'; if (fn) b.addEventListener('click', fn); return b; }
  function card(title, icon) { var c = el('section', null, 'ec-card ec-room-card'); var h = el('h3'); if (icon) h.appendChild(ec.icon(icon)); h.appendChild(document.createTextNode(' ' + title)); c.appendChild(h); return c; }
  function note(c, text, cls) { var n = el('p', text, 'ec-room-note ' + (cls || '')); n.setAttribute('role', cls === 'err' ? 'alert' : 'status'); c.appendChild(n); return n; }
  var AW_LABEL = { book: 'Book', lecture_note: 'Lecture note', study_guide: 'Study guide', cbt_recognition: 'CBT recognition', recognition: 'Recognition', certificate: 'Certificate' };
  var AW_ICON = { book: 'book', lecture_note: 'book', study_guide: 'book', cbt_recognition: 'trophy', recognition: 'trophy', certificate: 'award' };

  /* ---------- awards ---------- */
  function awardCard(a, isNew) {
    var c = el('article', null, 'ec-award' + (a.is_mine ? ' mine' : '') + (isNew ? ' ec-new' : ''));
    var m = el('div', null, 'medal'); m.appendChild(ec.icon(AW_ICON[a.kind] || 'trophy')); c.appendChild(m);
    c.appendChild(el('span', AW_LABEL[a.kind] || 'Award', 'ec-pill scheduled'));
    c.appendChild(el('h3', a.title));
    c.appendChild(el('p', a.awardee + (a.is_mine ? ' (you)' : ''), 'ec-award-name'));
    if (a.position) c.appendChild(el('p', 'Position ' + a.position, 'ec-award-pos'));
    if (a.reason) c.appendChild(el('p', a.reason, 'hint'));
    if (a.percentage != null) c.appendChild(el('p', 'Score: ' + a.percentage + '%', 'hint'));
    if (a.is_mine && a.book_title) c.appendChild(el('p', 'Added to your library: ' + a.book_title, 'ec-award-lib'));
    return c;
  }
  function renderAwards(box, list, seen) {
    box.textContent = ''; list = list.filter(function (a) { return a.kind !== 'certificate'; });   /* certificates are shown in full in the Certificates card */
    if (!list.length) { box.appendChild(el('p', 'No awards have been presented yet. They will appear here as the host announces them.', 'hint')); return; }
    var g = el('div', null, 'ec-grid'); list.forEach(function (a) { g.appendChild(awardCard(a, seen && !seen[a.id])); }); box.appendChild(g);
  }

  /* ---------- chat ---------- */
  function Chat(sb, ev, root, part) {
    var self = this, msgs = new Map(), last = 0, timer = null, rt = null, sentAt = 0, c = card('Live chat', 'chat'), log = el('div', null, 'ec-chat'), status = el('p', '', 'ec-room-note'), form = el('form', null, 'ec-chat-form'), inp = el('input'), send = el('button', 'Send', 'btn btn-navy btn-sm'), cnt = el('span', '500', 'ec-chat-count'), online = el('span', '', 'ec-room-online');
    var enabled = !!ev.chat_enabled, muted = false, closed = false, polling = false;
    log.setAttribute('role', 'log'); log.setAttribute('aria-live', 'polite'); log.setAttribute('aria-label', 'Event chat');
    inp.type = 'text'; inp.maxLength = 500; inp.placeholder = 'Write a message…'; inp.setAttribute('aria-label', 'Message'); inp.autocomplete = 'off'; send.type = 'submit';
    form.appendChild(inp); form.appendChild(send); c.appendChild(online); c.appendChild(log); c.appendChild(status); c.appendChild(form); c.appendChild(cnt);
    root.appendChild(c);

    function ui() {
      var off = !enabled || muted; inp.disabled = off; send.disabled = off;
      status.textContent = !enabled ? 'Chat is switched off for now. Announcements are still shown above.' : muted ? 'You cannot send messages right now.' : (rt && rt.isConnected() ? 'Live' : 'Updating every few seconds');
      status.className = 'ec-room-note' + (off ? ' warn' : '');
      c.classList.toggle('is-fallback', !(rt && rt.isConnected()));
    }
    function draw(m, instant) {
      if (msgs.has(m.id)) return; msgs.set(m.id, m); if (m.id > last) last = m.id;
      var b = el('div', null, 'ec-bubble' + (m.mine ? ' me' : '') + (m.kind === 'announcement' ? ' announce' : '') + (m.author_role !== 'student' ? ' staff' : '')); b.dataset.id = m.id;
      var w = el('b', m.author_name + (m.author_role === 'host' ? ' • Host' : m.author_role === 'admin' ? ' • Admin' : '')); b.appendChild(w); b.appendChild(document.createTextNode(m.body));
      log.appendChild(b); while (log.children.length > 300) { var f = log.firstChild; msgs.delete(Number(f.dataset.id)); log.removeChild(f); }
      if (instant !== false) log.scrollTop = log.scrollHeight;
    }
    function remove(id) { msgs.delete(id); var n = log.querySelector('[data-id="' + id + '"]'); if (n) n.remove(); }
    async function pull() {
      if (closed) return;
      var r = await sb.rpc('event_chat_history', { p_event: ev.id, p_after: last, p_limit: 100 });
      if (r.error) { if (/event_not_live/.test(r.error.message || '')) part.ended(); return; }
      var d = r.data || {}; (d.messages || []).forEach(function (m) { draw(m); }); (d.deleted_ids || []).forEach(remove);
      enabled = !!d.chat_enabled; muted = !!d.muted; ui();
    }
    function schedule() { clearInterval(timer); timer = setInterval(function () { if (!document.hidden) pull(); }, rt && rt.isConnected() ? POLL_SLOW : POLL_FAST); }
    this.onEvent = function (name, p) {
      if (name === 'message' || name === 'announcement') draw(p);
      else if (name === 'message_deleted') remove(p.id);
      else if (name === 'chat_state') { enabled = !!p.chat_enabled; ui(); }
      if (name === 'announcement') part.refreshAnnouncements();
    };
    this.setRealtime = function (r) { rt = r; ui(); schedule(); };
    this.onStatus = function () { ui(); schedule(); if (rt && rt.isConnected()) pull(); };
    this.setOnline = function (n) { online.textContent = n + ' in the room'; };
    this.stop = function () { closed = true; clearInterval(timer); };
    this.node = c;
    inp.addEventListener('input', function () { cnt.textContent = String(500 - inp.value.length); });
    form.addEventListener('submit', async function (e) {
      e.preventDefault(); var t = inp.value.trim(); if (!t) return;
      if (Date.now() - sentAt < 1500) { status.textContent = 'Please wait a moment before sending another message.'; return; }
      send.disabled = true; var r = await sb.rpc('event_send_message', { p_event: ev.id, p_body: t }); sentAt = Date.now();
      if (r.error) { status.textContent = NP.eventError(r.error); status.className = 'ec-room-note err'; if (/muted/.test(r.error.message || '')) { muted = true; } if (/chat_disabled/.test(r.error.message || '')) { enabled = false; } setTimeout(ui, 2500); send.disabled = false; return; }
      inp.value = ''; cnt.textContent = '500'; draw(r.data); ui(); inp.focus();
    });
    ui(); pull().then(function () { log.scrollTop = log.scrollHeight; }); schedule();
  }

  /* ---------- feedback ---------- */
  function feedbackCard(sb, ev, fb, onDone) {
    var c = card('Your feedback', 'star'), f = el('form', null, 'ec-form'), msg = el('p', '', 'ec-room-note');
    f.noValidate = true;
    function rate(name, label, req) {
      var fs = el('fieldset', null, 'ec-rate'), lg = el('legend', label + (req ? ' (required)' : ' (optional)')); fs.appendChild(lg);
      var row = el('div', null, 'ec-rate-row');
      for (var i = 1; i <= 5; i++) { var l = el('label'), r = el('input'); r.type = 'radio'; r.name = name; r.value = String(i); if (fb && fb[name] === i) r.checked = true; l.appendChild(r); l.appendChild(el('span', String(i))); row.appendChild(l); }
      fs.appendChild(row); return fs;
    }
    f.appendChild(rate('organization_rating', 'How well was the event organised?', true)); f.appendChild(rate('chat_rating', 'How was the chat experience?', false)); f.appendChild(rate('awards_rating', 'How were the awards presented?', false));
    var fl = el('div', null, 'ec-field'), lb = el('label', 'Suggestions (optional)'), ta = el('textarea'); lb.setAttribute('for', 'fb-sug'); ta.id = 'fb-sug'; ta.maxLength = 1000; ta.value = (fb && fb.suggestions) || ''; fl.appendChild(lb); fl.appendChild(ta); f.appendChild(fl);
    var ok = el('button', fb ? 'Update feedback' : 'Send feedback', 'btn btn-green'); ok.type = 'submit'; f.appendChild(ok); f.appendChild(msg);
    c.appendChild(el('p', 'Your answers help us improve. Administrators see comments without your name.', 'hint')); c.appendChild(f);
    f.addEventListener('submit', async function (e) {
      e.preventDefault(); var p = {}; ['organization_rating', 'chat_rating', 'awards_rating'].forEach(function (n) { var x = f.querySelector('input[name="' + n + '"]:checked'); if (x) p[n] = Number(x.value); }); p.suggestions = ta.value;
      if (!p.organization_rating) { msg.textContent = 'Please rate how well the event was organised.'; msg.className = 'ec-room-note err'; return; }
      ok.disabled = true; var r = await sb.rpc('event_submit_feedback', { p_event: ev.id, p: p }); ok.disabled = false;
      if (r.error) { msg.textContent = NP.eventError(r.error); msg.className = 'ec-room-note err'; return; }
      msg.textContent = 'Thank you! Your feedback was saved.'; msg.className = 'ec-room-note ok'; if (onDone) onDone();
    });
    return c;
  }

  /* ---------- the room ---------- */
  NP.eventRoom = {
    mount: function (root, ev, sb, ctx) {
      var stg = null, uid = null, part = null, hb = null, awT = null, rt = null, chat = null, seen = {}, awBox = null, annBox = null, certs = null, partCard = null, roomBox = null, stopped = false, awJson = '';
      root.textContent = '';
      partCard = card('Taking part', 'users'); root.appendChild(partCard); roomBox = el('div', null, 'ec-room'); root.appendChild(roomBox);

      var api = {
        ended: function () { stop(); if (ctx && ctx.reload) ctx.reload(); },
        refreshAnnouncements: loadAnn
      };
      async function loadPart() { var r = await sb.rpc('my_event_participation', { p_event: ev.id }); if (r.error) { drawPart(null, NP.eventError(r.error)); return null; } part = r.data; return part; }
      async function act(fn, args) { var r = await sb.rpc(fn, args); if (r.error) { drawPart(part, NP.eventError(r.error)); if (/event_full/.test(r.error.message || '')) await loadPart().then(function () { drawPart(part, NP.eventError(r.error)); }); return false; } part = r.data; return true; }
      function drawPart(p, err) {
        partCard.querySelectorAll('.ec-part').forEach(function (n) { n.remove(); }); var b = el('div', null, 'ec-part');
        if (p) {
          var line = el('p', null, 'ec-part-line');
          line.textContent = p.blocked ? 'You have been removed from this event by an administrator.' : p.checked_in ? 'You are in the live room.' : p.registered ? 'You are registered.' : 'You are not registered yet.';
          b.appendChild(line);
          if (ev.status === 'live') b.appendChild(el('p', p.online_count + ' of ' + p.participant_cap + ' places in use' + (p.full && !p.checked_in ? ' - the room is full right now.' : '.'), 'hint ec-online-line'));
          var a = el('div', null, 'ec-actions');
          if (!p.blocked) {
            if (ev.status === 'live' && !p.checked_in) a.appendChild(btn('Join live room', 'btn btn-green btn-sm', join));
            if (p.checked_in) a.appendChild(btn('Leave room', 'btn btn-outline btn-sm', leave));
            if (p.can_register) a.appendChild(btn('Register for this event', 'btn btn-gold btn-sm', register));
            if (p.registered && !p.checked_in) a.appendChild(btn('Cancel registration', 'btn btn-outline btn-sm', unregister));
          }
          b.appendChild(a);
        }
        if (err) { var n = el('p', err, 'ec-room-note err'); n.setAttribute('role', 'alert'); b.appendChild(n); }
        partCard.appendChild(b);
      }
      async function register() { if (await act('event_register', { p_event: ev.id })) drawPart(part); }
      async function unregister() { if (await act('event_unregister', { p_event: ev.id })) drawPart(part); }
      async function join() { if (await act('event_check_in', { p_event: ev.id })) { drawPart(part); openRoom(); } }
      async function leave() { stopRoom(); if (await act('event_check_out', { p_event: ev.id })) drawPart(part); }

      async function loadAnn() {
        var box = annBox; if (!box) return; var r = await sb.rpc('event_announcements', { p_event: ev.id }); if (r.error || box !== annBox) return;
        box.textContent = ''; (r.data || []).forEach(function (m, i) { var n = el('div', null, 'ec-announce'); n.appendChild(el('b', 'Announcement • ' + ec.fmtTime(m.created_at))); n.appendChild(el('p', m.body)); box.appendChild(n); });
      }
      async function loadAwards() {
        var abox = awBox; if (!abox) return; var r = await sb.rpc('event_awards_view', { p_event: ev.id }); if (r.error || abox !== awBox) return;
        var list = (r.data && r.data.awards) || [], j = JSON.stringify(list.map(function (a) { return a.id; })); if (j === awJson) return;
        renderAwards(awBox, list, awJson ? seen : null); awJson = j; list.forEach(function (a) { seen[a.id] = 1; });
      }
      async function beat() {
        var r = await sb.rpc('event_heartbeat', { p_event: ev.id });
        if (r.error) { if (/not_checked_in/.test(r.error.message || '')) { stopRoom(); await loadPart(); drawPart(part, 'You were disconnected from the room. Join again to continue.'); } return; }
        if (!r.data.live) { api.ended(); return; }
        if (part) { part.online_count = r.data.online_count; var l = partCard.querySelector('.ec-online-line'); if (l) l.textContent = r.data.online_count + ' of ' + r.data.participant_cap + ' places in use.'; }
        ev.chat_enabled = r.data.chat_enabled;
      }
      function openRoom() {
        stopRoom(); roomBox.textContent = '';
        var stBox = el('div', null, 'eu-stage-card'); roomBox.appendChild(stBox); stg = NP.eventStageView(stBox, { sb: sb, eventId: ev.id }); stg.start();
        var ac = card('Announcements', 'flag'); annBox = el('div', null, 'ec-announces'); ac.appendChild(annBox); roomBox.appendChild(ac);
        var wc = card('Awards', 'trophy'); awBox = el('div'); wc.appendChild(awBox); roomBox.appendChild(wc);
        var cc = card('Certificates', 'award'), cbox = el('div'); cc.appendChild(cbox); roomBox.appendChild(cc); certs = NP.eventRoomCertificates(sb, ev, cbox);
        chat = new Chat(sb, ev, roomBox, api);
        rt = NP.eventRealtime(sb, ev.id, {
          onStatus: function () { chat && chat.onStatus(); }, onEvent: function (n, p) { if ((n === 'stage' || n === 'speaker' || n === 'reaction') && stg) stg.refresh(); chat && chat.onEvent(n, p); }, onPresence: function (n) { chat && chat.setOnline(n); }, onSubscribed: function () { chat && chat.onStatus(); }
        });
        chat.setRealtime(rt);
        awJson = ''; seen = {}; loadAnn(); loadAwards(); certs.refresh(); awT = setInterval(function () { if (!document.hidden) { loadAwards(); loadAnn(); certs && certs.refresh(); } }, AW);
        hb = setInterval(beat, HB);
      }
      function stopRoom() { if (stg) { stg.stop(); stg = null; } clearInterval(hb); clearInterval(awT); if (chat) chat.stop(); if (rt) rt.close(); chat = null; rt = null; roomBox.textContent = ''; awBox = annBox = null; certs = null; }
      function stop() { stopped = true; stopRoom(); }
      window.addEventListener('pagehide', function () { if (rt || hb) { try { sb.rpc('event_check_out', { p_event: ev.id }); } catch (e) {} } });
      this.stop = stop;

      /* ---- which view? ---- */
      (async function () {
        if (ev.status === 'ended') { drawEnded(); return; }
        if (ev.status !== 'live' && ev.status !== 'scheduled') { partCard.remove(); return; }
        await loadPart(); drawPart(part);
        if (ev.status === 'live' && part && part.checked_in) openRoom();
      })();
      async function drawEnded() {
        partCard.remove(); var r = await sb.rpc('event_record', { p_event: ev.id });
        if (r.error) { var c0 = card('Event record', 'history'); note(c0, /event_not_found/.test(r.error.message || '') ? 'The record of this event has not been published yet.' : NP.eventError(r.error)); roomBox.appendChild(c0); return; }
        var d = r.data, a = d.attendance, c = card('Event record', 'history'), st = el('div', null, 'ec-stats');
        [[a.attended, 'Attended'], [a.registered, 'Registered'], [a.i_attended ? a.my_minutes + ' min' : '–', 'Your time']].forEach(function (x) { var s = el('div', null, 'ec-stat'); s.appendChild(el('b', String(x[0]))); s.appendChild(el('span', x[1])); st.appendChild(s); });
        c.appendChild(st); if (d.event.history_note) c.appendChild(el('p', d.event.history_note, 'ec-desc')); roomBox.appendChild(c);
        if (d.announcements.length) { var ac = card('Announcements', 'flag'); d.announcements.forEach(function (m) { var n = el('div', null, 'ec-announce'); n.appendChild(el('p', m.body)); ac.appendChild(n); }); roomBox.appendChild(ac); }
        var wc = card('Awards', 'trophy'); renderAwards(wc.appendChild(el('div')), d.awards, null); roomBox.appendChild(wc);
        var cc = card('Certificates', 'award'), cbox = el('div'); cc.appendChild(cbox); roomBox.appendChild(cc); NP.eventRoomCertificates(sb, ev, cbox).refresh();
        if (d.transcript_available) {
          var tc = card('Chat transcript', 'chat'), tb = el('div'); tc.appendChild(el('p', 'The approved text record of the chat. Removed messages are not included.', 'hint'));
          tc.appendChild(btn('Show transcript', 'btn btn-outline btn-sm', async function (e) {
            e.target.disabled = true; var t = await sb.rpc('event_transcript', { p_event: ev.id }); tb.textContent = '';
            if (t.error) { tb.appendChild(el('p', NP.eventError(t.error), 'ec-room-note err')); return; }
            var log = el('div', null, 'ec-chat'); (t.data.messages || []).forEach(function (m) { var b = el('div', null, 'ec-bubble' + (m.kind === 'announcement' ? ' announce' : '')); b.appendChild(el('b', m.author_name)); b.appendChild(document.createTextNode(m.body)); log.appendChild(b); }); tb.appendChild(log);
          })); tc.appendChild(tb); roomBox.appendChild(tc);
        }
        if (d.feedback_allowed) {
          var holder = el('div'); roomBox.appendChild(holder);
          var m = await sb.rpc('my_event_feedback', { p_event: ev.id }); var fb = m.data && m.data.feedback; holder.appendChild(feedbackCard(sb, ev, fb, null));
        } else if (!a.i_attended) { var nc = card('Feedback', 'star'); note(nc, 'Feedback is open to students who attended the event.'); roomBox.appendChild(nc); }
      }
    }
  };
})();
