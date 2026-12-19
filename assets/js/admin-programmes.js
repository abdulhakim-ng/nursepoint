/* NursePoint Academy - Phase 6: admin Programme Management (programmes, levels, semesters, verification, attachments).
   Convenience UI only. RLS, grants and triggers from migration 0013 decide what is allowed. */
(function () {
  'use strict';
  var H = window.NP_AUTH_HANDLERS = window.NP_AUTH_HANDLERS || {};
  var NP = window.NP, $ = NP.$, el = NP.el, sb = null, cat = [], depts = {}, cur = null;
  function msg(text, kind) { var s = $('#pr-msg'); s.textContent = text; s.className = 'form-status show' + (kind === 'ok' ? ' ok' : ' err'); }
  function err(e) {
    var m = (e && e.message) || '', c = e && e.code;
    if (/programme_verified_locked/.test(m)) return 'This programme is verified, so its structure is locked. Set it to Pending first.';
    if (/verified_needs_levels/.test(m)) return 'A programme needs at least one level before it can be verified.';
    if (/verified_needs_semesters/.test(m)) return 'Every level needs at least one semester before the programme can be verified.';
    if (/programme_has_students/.test(m)) return 'Students are assigned to this programme, so it cannot be moved to another department.';
    if (c === '23505') return 'That name, code or number already exists.';
    if (c === '23503') return 'It is still in use (students, courses or levels refer to it), so it cannot be removed.';
    if (c === '23514') return 'One of the values is not valid. Verified programmes also need a duration and a source name.';
    if (c === '42501') return 'You are not authorised to do this.';
    return 'The change could not be saved. Please try again.';
  }
  async function reload() {
    var r = await sb.rpc('admin_programme_catalog'); cat = r.error ? [] : (r.data || []);
    if (r.error) msg('Programme information could not be loaded. Has migration 0013 been applied?', 'err');
    renderList(); if (cur) { cur = cat.filter(function (p) { return p.id === cur.id; })[0] || null; if (cur) renderStructure(); }
    loadAudit();
  }
  function renderList() {
    var body = $('#pr-body'); body.textContent = '';
    cat.forEach(function (p) {
      var tr = el('tr');
      [['Programme', p.name], ['Department', p.department]].forEach(function (x) { var td = el('td', x[1]); td.setAttribute('data-label', x[0]); tr.appendChild(td); });
      var v = el('td'); v.setAttribute('data-label', 'Verification'); v.appendChild(NP.pill(p.verification_status === 'verified' ? 'Verified' : 'Pending verification', p.verification_status === 'verified' ? 'active' : 'pending')); tr.appendChild(v);
      var st = el('td'); st.setAttribute('data-label', 'Published'); st.appendChild(NP.pill(p.status === 'published' ? 'Published' : 'Draft', p.status === 'published' ? 'active' : 'deactivated')); tr.appendChild(st);
      var lv = el('td', p.levels.length ? p.levels.length + ' levels' : 'Not set'); lv.setAttribute('data-label', 'Levels'); tr.appendChild(lv);
      var sc = el('td', p.student_count); sc.setAttribute('data-label', 'Students'); tr.appendChild(sc);
      var ta = el('td'); ta.setAttribute('data-label', ''); var b = el('button', 'Manage', 'btn btn-outline btn-sm'); b.type = 'button'; b.setAttribute('aria-label', 'Manage ' + p.name);
      b.addEventListener('click', function () { openEdit(p); }); ta.appendChild(b); tr.appendChild(ta); body.appendChild(tr);
    });
  }
  async function loadAudit() {
    var ul = $('#pr-audit'); ul.textContent = '';
    var r = await sb.from('academic_audit_log').select('table_name,action,created_at').order('created_at', { ascending: false }).limit(10);
    if (r.error) return;
    (r.data || []).forEach(function (a) { ul.appendChild(el('li', new Date(a.created_at).toLocaleString() + ' - ' + a.action + ' on ' + a.table_name.replace(/_/g, ' '))); });
    if (!ul.children.length) ul.appendChild(el('li', 'No changes recorded yet.'));
  }
  function setErr(id) { var e = $('#' + id + '-err'); if (e) e.textContent = ''; }
  function openEdit(p) {
    cur = p || null; $('#pr-list-view').hidden = true; $('#pr-edit-view').hidden = false;
    $('#pe-title').textContent = p ? p.name : 'New programme';
    $('#pe-dept').value = p ? Object.keys(depts).filter(function (k) { return depts[k].id === p.department_id; })[0] || '' : '';
    $('#pe-dept').disabled = !!p; $('#pe-slug').value = p ? p.slug : ''; $('#pe-slug').disabled = !!p;
    $('#pe-name').value = p ? p.name : ''; $('#pe-desc').value = p && p.description ? p.description : '';
    $('#pe-vstatus').value = p ? p.verification_status : 'pending'; $('#pe-duration').value = p && p.duration_years ? p.duration_years : '';
    $('#pe-source').value = p && p.source_name ? p.source_name : ''; $('#pe-url').value = p && p.source_url ? p.source_url : '';
    $('#pe-notes').value = p && p.verification_notes ? p.verification_notes : ''; $('#pe-status').value = p ? p.status : 'draft'; $('#pe-sort').value = p ? p.sort_order : 0;
    ['pe-dept', 'pe-slug', 'pe-name', 'pe-vstatus', 'pe-status'].forEach(setErr);
    NP.setStatus($('#pe-form'), '', 'ok'); $('#pe-structure').hidden = !p; if (p) renderStructure(); window.scrollTo(0, 0);
  }
  function renderStructure() {
    var p = cur, ul = $('#pe-levels'); ul.textContent = '';
    var verified = p.verification_status === 'verified'; $('#pe-lock').hidden = !verified; $('#pe-add').hidden = verified;
    if (!p.levels.length) ul.appendChild(el('li', 'No levels yet. The official structure has not been set up.', 'hint'));
    var sm = $('#sm-level'); sm.textContent = ''; var o0 = el('option', 'Select…'); o0.value = ''; sm.appendChild(o0);
    p.levels.forEach(function (l) {
      var li = el('li'); li.style.margin = '6px 0'; li.appendChild(el('strong', l.name + ' (' + l.code + ')'));
      if (!verified) { var d = el('button', 'Delete level', 'btn btn-outline btn-sm'); d.type = 'button'; d.style.marginLeft = '8px'; d.addEventListener('click', function () { del('academic_levels', l.id, 'Delete level ' + l.name + '?'); }); li.appendChild(d); }
      var sub = el('ul'); l.semesters.forEach(function (s) {
        var si = el('li', s.name + ' (semester ' + s.number + ')');
        if (!verified) { var sd = el('button', 'Delete', 'btn btn-outline btn-sm'); sd.type = 'button'; sd.style.marginLeft = '8px'; sd.addEventListener('click', function () { del('semesters', s.id, 'Delete ' + s.name + ' of ' + l.name + '?'); }); si.appendChild(sd); }
        sub.appendChild(si);
      }); li.appendChild(sub); ul.appendChild(li);
      var o = el('option', l.name); o.value = l.id; sm.appendChild(o);
    });
    var au = $('#pe-att'); au.textContent = '';
    if (!p.attachments.length) au.appendChild(el('li', 'None recorded.', 'hint'));
    p.attachments.forEach(function (a) {
      var li = el('li', a.name + (a.duration_text ? ' - ' + a.duration_text : '') + (a.source_note ? ' (' + a.source_note + ')' : ''));
      var d = el('button', 'Delete', 'btn btn-outline btn-sm'); d.type = 'button'; d.style.marginLeft = '8px'; d.addEventListener('click', function () { del('programme_attachments', a.id, 'Delete this record?'); }); li.appendChild(d); au.appendChild(li);
    });
  }
  async function del(table, id, q) {
    if (!window.confirm(q)) return;
    var r = await sb.from(table).delete().eq('id', id).select('id');
    if (r.error) { msg('Could not delete: ' + err(r.error), 'err'); return; }
    if (!r.data || !r.data.length) { msg('Could not delete.', 'err'); return; }
    msg('Deleted.', 'ok'); await reload();
  }
  H.programme = async function (form) {
    var dur = $('#pe-duration').value.trim(), sort = $('#pe-sort').value.trim(), fe = function (id, t) { $('#' + id + '-err').textContent = t; };
    if (dur && (!/^\d+$/.test(dur) || Number(dur) < 1 || Number(dur) > 8)) { fe('pe-duration', 'Enter a whole number of years from 1 to 8.'); return; }
    if (sort && !/^-?\d+$/.test(sort)) { fe('pe-sort', 'Enter a whole number.'); return; }
    var common = { name: $('#pe-name').value.trim(), description: $('#pe-desc').value.trim() || null, duration_years: dur ? Number(dur) : null,
      verification_status: $('#pe-vstatus').value, source_name: $('#pe-source').value.trim() || null, source_url: $('#pe-url').value.trim() || null,
      verification_notes: $('#pe-notes').value.trim() || null, status: $('#pe-status').value, sort_order: sort ? Number(sort) : 0 };
    if (common.verification_status === 'verified' && (!common.duration_years || !common.source_name)) { NP.setStatus(form, 'To mark a programme as verified, enter the duration and the official source name.', 'error'); return; }
    var b = $('button[type=submit]', form); b.disabled = true;
    var r;
    if (cur) r = await sb.from('programmes').update(common).eq('id', cur.id).select('id');
    else { var d = depts[$('#pe-dept').value]; if (!d) { b.disabled = false; fe('pe-dept', 'Choose a department.'); return; }
      r = await sb.from('programmes').insert(Object.assign({ department_id: d.id, slug: $('#pe-slug').value.trim() }, common)).select('id'); }
    b.disabled = false;
    if (r.error || !r.data || !r.data.length) { NP.setStatus(form, 'Not saved. ' + err(r.error), 'error'); return; }
    var id = r.data[0].id; await reload(); cur = cat.filter(function (p) { return p.id === id; })[0] || null; openEdit(cur); NP.setStatus(form, 'Programme saved.', 'ok');
  };
  H.level = async function (form) {
    if (!cur) return; var b = $('button[type=submit]', form); b.disabled = true;
    var r = await sb.from('academic_levels').insert({ programme_id: cur.id, code: $('#lv-code').value.trim(), name: $('#lv-name').value.trim(), sort_order: cur.levels.length + 1 }).select('id');
    b.disabled = false;
    if (r.error) { NP.setStatus(form, 'Not saved. ' + err(r.error), 'error'); return; }
    form.reset(); await reload(); NP.setStatus(form, 'Level added.', 'ok');
  };
  H.semester = async function (form) {
    if (!cur) return; var b = $('button[type=submit]', form); b.disabled = true;
    var r = await sb.from('semesters').insert({ level_id: $('#sm-level').value, number: Number($('#sm-number').value), name: $('#sm-name').value.trim() }).select('id');
    b.disabled = false;
    if (r.error) { NP.setStatus(form, 'Not saved. ' + err(r.error), 'error'); return; }
    var lv = $('#sm-level').value; form.reset(); await reload(); $('#sm-level').value = lv; NP.setStatus(form, 'Semester added.', 'ok');
  };
  H.attachment = async function (form) {
    if (!cur) return; var b = $('button[type=submit]', form); b.disabled = true;
    var r = await sb.from('programme_attachments').insert({ programme_id: cur.id, name: $('#at-name').value.trim(), duration_text: $('#at-duration').value.trim() || null, source_note: $('#at-note').value.trim() || null }).select('id');
    b.disabled = false;
    if (r.error) { NP.setStatus(form, 'Not saved. ' + err(r.error), 'error'); return; }
    form.reset(); await reload(); NP.setStatus(form, 'Record added.', 'ok');
  };
  document.addEventListener('DOMContentLoaded', async function () {
    var m = $('#guard-msg');
    try {
      var g = await NP.adminGuard(m); if (!g) return; sb = g.sb;
      var dr = await sb.from('departments').select('id,name,slug'); (dr.data || []).forEach(function (d) { depts[d.slug] = d; });
      m.hidden = true; $('#admin-prog').hidden = false; await reload();
      $('#pr-new').addEventListener('click', function () { openEdit(null); });
      $('#pe-back').addEventListener('click', function () { $('#pr-edit-view').hidden = true; $('#pr-list-view').hidden = false; cur = null; });
    } catch (e) { m.textContent = 'Something went wrong while loading the page. Please refresh.'; }
  });
})();
