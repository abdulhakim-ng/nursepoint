/* NursePoint Academy - Event Center: Supabase Realtime wrapper (private channel "event:<id>"). Authorisation is done by the database (migration 0024); this file only
   connects. Clients can send Presence only; chat messages arrive as Broadcast sent by the database. If Realtime is not available the callers poll instead. */
(function () {
  'use strict';
  var NP = window.NP;
  NP.eventRealtime = function (sb, id, h) {
    var ch = null, connected = false, closed = false, key = Math.random().toString(36).slice(2) + Date.now().toString(36);
    function set(v) { if (connected !== v) { connected = v; if (h.onStatus) h.onStatus(v); } }
    (async function () {
      try {
        if (!sb || typeof sb.channel !== 'function') { set(false); return; }
        if (sb.realtime && typeof sb.realtime.setAuth === 'function') await sb.realtime.setAuth();
        if (closed) return;
        ch = sb.channel('event:' + id, { config: { private: true, broadcast: { self: false }, presence: { key: key } } });
        ['message', 'announcement', 'message_deleted', 'chat_state', 'stage', 'speaker', 'reaction'].forEach(function (n) {
          ch.on('broadcast', { event: n }, function (m) { if (h.onEvent) h.onEvent(n, (m && m.payload) || {}); });
        });
        ch.on('presence', { event: 'sync' }, function () { try { if (h.onPresence) h.onPresence(Object.keys(ch.presenceState()).length); } catch (e) {} });
        ch.subscribe(function (status) {
          if (status === 'SUBSCRIBED') { set(true); try { ch.track({ t: Date.now() }); } catch (e) {} if (h.onSubscribed) h.onSubscribed(); }
          else if (status === 'CHANNEL_ERROR' || status === 'TIMED_OUT' || status === 'CLOSED') set(false);
        });
      } catch (e) { set(false); }
    })();
    return {
      isConnected: function () { return connected; },
      close: function () { closed = true; try { if (ch && sb.removeChannel) sb.removeChannel(ch); } catch (e) {} ch = null; set(false); }
    };
  };
})();
