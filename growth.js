// Mohamed's development program. Mounted inside the main app at #/growth (sales manager + owner only; the database enforces it too).
// Self-contained: no framework, talks to the database only through the rpc function the app hands over.

import QUIZ from './growth-quiz.js?v=g2';

const STYLE = `
.gw{direction:rtl}
.gw h1{font-size:23px;font-weight:700;letter-spacing:-.2px}
.gw h2{font-size:17px;font-weight:700;margin:0 0 4px}
.gw h3{font-size:15px;font-weight:600;margin:0 0 4px}
.gw .gsub{color:var(--text2);font-size:13.5px}
.gw .mut{color:var(--text3);font-size:12.5px}
.gw .gback{display:inline-flex;align-items:center;gap:6px;color:var(--text2);font-size:14px;margin-bottom:10px}
.gw .tabs{display:flex;gap:8px;overflow-x:auto;margin:6px -18px 4px;padding:4px 18px 8px;scrollbar-width:none}
.gw .tabs::-webkit-scrollbar{display:none}
.gw .tab{flex:none;padding:9px 16px;border-radius:999px;background:var(--glass);border:1px solid var(--line);color:var(--text2);font-size:14px;font-weight:500;position:relative}
.gw .tab.on{background:#fff;color:var(--navy);border-color:#fff;font-weight:600}
.gw .tab .gdot{position:absolute;top:5px;left:8px;width:7px;height:7px;border-radius:50%;background:var(--amber)}
.gw .ghero{display:flex;align-items:center;gap:16px}
.gw .gbig{font-size:44px;font-weight:700;line-height:1;font-feature-settings:'tnum' 1}
.gw .ring{flex:none;width:78px;height:78px;border-radius:50%;display:grid;place-items:center;background:conic-gradient(var(--ice) calc(var(--p)*1%),rgba(200,216,255,.12) 0)}
.gw .ring i{width:62px;height:62px;border-radius:50%;background:var(--bg);display:grid;place-items:center;font-style:normal;font-weight:700;font-size:20px}
.gw .grow{display:flex;gap:10px;align-items:flex-start}
.gw .grow{flex:1;min-width:0}
.gw .gpill{display:inline-block;padding:3px 10px;border-radius:999px;font-size:12px;font-weight:600;background:var(--glass2);color:var(--text2)}
.gw .gpill.g{background:rgba(69,196,139,.16);color:var(--green)}
.gw .gpill.a{background:rgba(233,178,92,.16);color:var(--amber)}
.gw .gpill.r{background:rgba(238,93,103,.16);color:var(--red)}
.gw .inp{width:100%;background:rgba(255,255,255,.06);border:1px solid var(--line2);border-radius:14px;padding:13px 14px;font-size:16px;color:var(--text);outline:none}
.gw .inp:focus{border-color:var(--ice)}
.gw textarea.inp{min-height:84px;resize:vertical;line-height:1.6}
.gw .num{font-size:30px;font-weight:700;text-align:center;font-feature-settings:'tnum' 1;letter-spacing:1px}
.gw .glbl{display:block;font-size:13px;color:var(--text2);margin:12px 0 6px}
.gw .btn.sm{height:42px;font-size:14px;border-radius:13px;padding:0 16px}
.gw .btn.ghost{background:var(--glass2);color:var(--text)}
.gw .btn[disabled]{opacity:.5}
.gw .ord{padding:12px 0;border-top:1px solid var(--line)}
.gw .ord:first-child{border-top:0;padding-top:2px}
.gw .ord.high h3::before{content:'';display:inline-block;width:8px;height:8px;border-radius:50%;background:var(--red);margin-left:8px}
.gw .ord.normal h3::before{content:'';display:inline-block;width:8px;height:8px;border-radius:50%;background:var(--amber);margin-left:8px}
.gw .ord.done h3{color:var(--text3);text-decoration:line-through}
.gw .acts{display:flex;gap:8px;margin-top:8px}
.gw .fn{display:flex;align-items:center;gap:10px;padding:9px 0}
.gw .fn .bar{height:8px;border-radius:6px;background:rgba(200,216,255,.14);flex:1;overflow:hidden}
.gw .fn .bar b{display:block;height:100%;background:linear-gradient(90deg,var(--blue),var(--ice));border-radius:6px}
.gw .fn .n{min-width:44px;text-align:left;font-weight:700;font-feature-settings:'tnum' 1}
.gw .fn .t{min-width:78px;font-size:14px}
.gw .fn .r{min-width:46px;text-align:left;font-size:12px;color:var(--text3)}
.gw .gseg{display:flex;background:var(--glass);border:1px solid var(--line);border-radius:13px;padding:3px;gap:3px;margin:8px 0 4px}
.gw .gseg button{flex:1;padding:8px;border-radius:10px;font-size:13.5px;color:var(--text2)}
.gw .gseg button.on{background:var(--glass2);color:var(--text);font-weight:600}
.gw .stat{display:grid;grid-template-columns:repeat(3,1fr);gap:8px;margin-top:10px}
.gw .stat div{background:rgba(255,255,255,.05);border-radius:13px;padding:9px 6px;text-align:center}
.gw .stat b{display:block;font-size:19px;font-feature-settings:'tnum' 1}
.gw .stat span{font-size:11.5px;color:var(--text3)}
.gw .body p{margin:0 0 10px;line-height:1.85;font-size:15px}
.gw .body h4{margin:16px 0 6px;font-size:15.5px;color:var(--ice)}
.gw .body .li{display:flex;gap:8px;margin:0 0 6px;line-height:1.8;font-size:15px}
.gw .body .li::before{content:'•';color:var(--blue)}
.gw .task{border:1px dashed var(--line2);border-radius:16px;padding:13px 14px;margin:14px 0;background:rgba(134,168,255,.06)}
.gw .opt{display:flex;gap:10px;align-items:flex-start;padding:11px 12px;border-radius:13px;border:1px solid var(--line);margin-top:8px;font-size:14.5px;line-height:1.6;width:100%;text-align:right}
.gw .opt.on{border-color:var(--ice);background:rgba(200,216,255,.1)}
.gw .opt.ok{border-color:var(--green);background:rgba(69,196,139,.1)}
.gw .opt.no{border-color:var(--red);background:rgba(238,93,103,.1)}
.gw .opt .ix{flex:none;width:24px;height:24px;border-radius:50%;background:rgba(255,255,255,.08);display:grid;place-items:center;font-size:12.5px;font-weight:700;color:var(--text2)}
.gw .opt.ok .ix{background:var(--green);color:#04210f}
.gw .opt.no .ix{background:var(--red);color:#fff}
.gw .xp{font-size:13.5px;line-height:1.8;margin:8px 2px 4px;padding:10px 12px;border-radius:13px;background:rgba(255,255,255,.05)}
.gw .xp.ok{border:1px solid rgba(69,196,139,.45)}
.gw .xp.no{border:1px solid rgba(238,93,103,.45)}
.gw .xp b{color:var(--text)}
.gw .chips{display:flex;flex-wrap:wrap;gap:8px;margin-top:6px}
.gw .chip{padding:9px 14px;border-radius:999px;border:1px solid var(--line);background:var(--glass);font-size:14px;color:var(--text2)}
.gw .chip.on{background:#fff;color:var(--navy);border-color:#fff;font-weight:600}
.gw .file{display:block;text-align:center;padding:14px;border:1px dashed var(--line2);border-radius:14px;margin-top:6px;font-size:14px}
.gw .file input{display:none}
.gw .rv h4{margin:10px 0 4px;font-size:14px;color:var(--ice)}
.gw .rv .li{display:flex;gap:8px;line-height:1.75;font-size:14px;margin-bottom:4px}
.gw .rv .li::before{content:'•';color:var(--blue)}
.gw .why{font-size:13px;color:var(--text2);margin-top:6px;line-height:1.7}
.gw .lk{display:flex;align-items:center;gap:12px;padding:12px 0;border-top:1px solid var(--line);width:100%;text-align:right}
.gw .lk:first-of-type{border-top:0}
.gw .lk.lock{opacity:.45}
.gw .chk{flex:none;width:26px;height:26px;border-radius:50%;border:2px solid var(--line2);display:grid;place-items:center;font-size:14px}
.gw .chk.on{background:var(--green);border-color:var(--green);color:#04210f}
.gw .note-b{white-space:pre-wrap;line-height:1.9;font-size:14.5px;margin-top:6px}
.gw .err{background:rgba(238,93,103,.12);border:1px solid rgba(238,93,103,.4);border-radius:14px;padding:11px 13px;margin-top:12px;font-size:14px;color:#ffd1d4}
.gw .ok{background:rgba(69,196,139,.12);border:1px solid rgba(69,196,139,.4);border-radius:14px;padding:11px 13px;margin-top:12px;font-size:14px}
.gw .gskel{height:90px;border-radius:20px;background:var(--glass);margin-top:12px;animation:gwp 1.2s infinite alternate}
@keyframes gwp{from{opacity:.45}to{opacity:.9}}
`;

const ERR = {
  msgs_required: 'اكتب عدد الرسايل بالأرقام بس.',
  friday_off: 'الجمعة إجازة، مفيش قفلة.',
  'not_allowed:old_day': 'تقدر تقفل النهارده أو امبارح بس.',
  answer_too_short: 'اكتب إجابة أطول شوية (40 حرف على الأقل).',
  takeaway_required: 'اكتب جملة (15 حرف على الأقل) عن اللي هتطبقه.',
  agreed_required: 'اكتب اللي اتفقتوا عليه (10 حروف على الأقل).',
  topic_required: 'اكتب موضوع الاجتماع.',
  reason_required: 'لازم تكتب السبب.',
  locked: 'الدرس ده لسه مقفول، هيتفتح في أسبوعه.',
  graded: 'الموقف ده اتقيّم وما ينفعش يتعدّل.',
  already_done: 'الدرس ده خلصته قبل كده.',
  bad_rep: 'اختار السيلز.',
  bad_outcome: 'اختار الشات اتقفل ولا لأ.',
  chat_too_short: 'الشات قصير جداً. اتأكد إنك رفعت الملف الصح.',
  chat_too_long: 'الشات كبير أوي. صدّره من غير ميديا.',
  daily_cap: 'وصلت الحد اليومي (4 شاتات للسيلز ده النهارده).',
  bad_score: 'حصلت مشكلة في النتيجة، جرّب تاني.',
  bad_dow: 'اختار يوم الميتنج.',
  bad_time: 'اختار ساعة صح.',
  summary_short: 'الملخص قصير. اكتب اللي اتقال واللي اتفقتوا عليه (40 حرف على الأقل).',
  summary_long: 'الملخص طويل أوي، اختصره.',
  summary_future: 'الميتنج لسه ما حصلش، اكتب الملخص بعده.',
  no_meeting: 'الميتنج مش موجود.',
  meeting_closed: 'الميتنج ده اتقفل وما ينفعش يتعدّل.',
  bad_day: 'اختار يوم من النهارده لحد شهرين.',
  day_taken: 'السيلز ده عنده ميتنج تاني في اليوم ده.',
  note_short: 'اكتب سطر عن اللي عملته (10 حروف على الأقل).',
  not_found: 'العنصر ده مش موجود.',
  already_answered: 'السؤال ده اتجاوب قبل كده.',
  bad_pick: 'اختار إجابة من 1 لـ 4.',
};
const DAYN = ['الأحد', 'الإثنين', 'الثلاثاء', 'الأربعاء', 'الخميس', 'الجمعة', 'السبت'];
const dayLbl = (iso) => DAYN[dow(String(iso).slice(0, 10))] + ' ' + dm(iso);
const tm = (t) => { const [h, m] = String(t || '12:00').split(':').map(Number); return ((h % 12) || 12) + ':' + String(m).padStart(2, '0') + (h >= 12 ? ' م' : ' ص'); };
const errText = (e) => {
  const m = String((e && e.message) || e || '');
  for (const k of Object.keys(ERR)) if (m.includes(k)) return ERR[k];
  if (m.includes('not_allowed') || m.includes('permission denied')) return 'الصفحة دي لمحمد ومانا بس.';
  return 'حصلت مشكلة، جرّب تاني. (' + m.slice(0, 80) + ')';
};

const esc = (s) => String(s == null ? '' : s).replace(/[&<>"']/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]));
const num = (n) => (n == null ? '0' : String(n));
const pct = (a, b) => (Number(b) > 0 ? Math.round((Number(a) / Number(b)) * 100) + '%' : '—');
const cairoToday = () => new Intl.DateTimeFormat('en-CA', { timeZone: 'Africa/Cairo' }).format(new Date());
const addDays = (iso, n) => { const d = new Date(iso + 'T12:00:00Z'); d.setUTCDate(d.getUTCDate() + n); return d.toISOString().slice(0, 10); };
const dow = (iso) => new Date(iso + 'T12:00:00Z').getUTCDay();
const dm = (iso) => { const [, m, d] = String(iso).slice(0, 10).split('-'); return Number(d) + '/' + Number(m); };
const daysAgo = (iso) => { if (!iso) return null; const a = new Date(cairoToday() + 'T12:00:00Z'), b = new Date(String(iso).slice(0, 10) + 'T12:00:00Z'); return Math.round((a - b) / 86400000); };

function fmtBody(text) {
  const out = [];
  for (const raw of String(text || '').split('\n')) {
    const l = raw.trim();
    if (!l) continue;
    if (l.startsWith('## ')) out.push('<h4>' + esc(l.slice(3)) + '</h4>');
    else if (l.startsWith('• ')) out.push('<div class="li"><span>' + esc(l.slice(2)) + '</span></div>');
    else out.push('<p>' + esc(l) + '</p>');
  }
  return out.join('');
}

// Reads a WhatsApp export: a plain .txt, or the .zip WhatsApp makes (only _chat.txt is pulled out, the photos and voice notes are ignored).
async function readChatFile(file) {
  if (!/\.zip$/i.test(file.name)) return await file.text();
  if (typeof DecompressionStream === 'undefined') throw new Error('zip_unsupported');
  const buf = await file.arrayBuffer(), dv = new DataView(buf), u8 = new Uint8Array(buf);
  let e = -1;
  for (let i = buf.byteLength - 22; i >= Math.max(0, buf.byteLength - 70000); i--) if (dv.getUint32(i, true) === 0x06054b50) { e = i; break; }
  if (e < 0) throw new Error('zip_bad');
  const n = dv.getUint16(e + 10, true); let p = dv.getUint32(e + 16, true), pick = null;
  for (let k = 0; k < n; k++) {
    if (dv.getUint32(p, true) !== 0x02014b50) break;
    const method = dv.getUint16(p + 10, true), csize = dv.getUint32(p + 20, true), nl = dv.getUint16(p + 28, true), xl = dv.getUint16(p + 30, true), cl = dv.getUint16(p + 32, true), off = dv.getUint32(p + 42, true);
    const name = new TextDecoder().decode(u8.subarray(p + 46, p + 46 + nl));
    if (/\.txt$/i.test(name) && (!pick || /_chat\.txt$/i.test(name))) pick = { method, csize, off, name };
    p += 46 + nl + xl + cl;
  }
  if (!pick) throw new Error('zip_nochat');
  const ln = dv.getUint16(pick.off + 26, true), lx = dv.getUint16(pick.off + 28, true), start = pick.off + 30 + ln + lx;
  const raw = u8.subarray(start, start + pick.csize);
  if (pick.method === 0) return new TextDecoder('utf-8').decode(raw);
  const ds = new Blob([raw]).stream().pipeThrough(new DecompressionStream('deflate-raw'));
  return await new Response(ds).text();
}

export function mount(root, ctx) {
  const rpc = ctx.rpc;
  const S = { tab: 'today', day: cairoToday(), range: 'week', home: null, team: null, study: null, lesson: null, drills: null, notes: null, chats: null, meet: null, cf: { rep: '', outcome: 'closed', text: '', name: '' },
    msg: {}, busy: false, picks: {}, showMore: false, openForm: null, loadErr: null };

  if (!document.getElementById('gw-style')) {
    const st = document.createElement('style'); st.id = 'gw-style'; st.textContent = STYLE; document.head.appendChild(st);
  }
  root.classList.add('gw');

  const call = async (name, params) => { try { return await rpc(name, params || {}); } catch (e) { throw e; } };
  const setMsg = (k, kind, text) => { S.msg[k] = text ? { kind, text } : null; };
  const msgHtml = (k) => (S.msg[k] ? '<div class="' + (S.msg[k].kind === 'ok' ? 'ok' : 'err') + '">' + esc(S.msg[k].text) + '</div>' : '');

  async function load(what) {
    try {
      S.loadErr = null;
      if (what === 'home') S.home = await call('grow_home');
      if (what === 'team') S.team = await call('grow_team');
      if (what === 'study') S.study = await call('grow_study');
      if (what === 'drills') S.drills = await call('grow_drills');
      if (what === 'notes') S.notes = await call('grow_notes');
      if (what === 'chats') S.chats = await call('grow_chats');
      if (what === 'meet') S.meet = await call('grow_meetings');
    } catch (e) { S.loadErr = errText(e); }
    render();
  }

  // ───────── views ─────────
  function chatsDue() {
    const c = S.chats; if (!c || !c.reps.length) return false;
    if (dow(cairoToday()) === 5) return false;
    return c.reps.some((r) => Number(r.today) < Number(c.target));
  }

  function meetDue() {
    const m = S.meet; if (!m) return false;
    const has = {}; m.slots.forEach((x) => { has[x.rep_id] = 1; });
    return m.reps.some((r) => !has[r.id]) || m.items.some((i) => i.status === 'planned' && i.day < m.today);
  }

  function header() {
    const h = S.home;
    const open = h && h.open_drills > 0;
    return '<a class="gback" href="#/money">‹ رجوع</a>'
      + '<div style="margin:2px 0 8px"><h1>تطويري</h1><div class="gsub" style="margin-top:2px">أرقام فريقك، قراراتك، ومذاكرتك في مكان واحد</div></div>'
      + '<div class="tabs">'
      + [['today', 'اليوم'], ['team', 'الفريق'], ['meet', 'الميتنجات'], ['study', 'مذاكرة'], ['drills', 'مواقف'], ['chats', 'الشاتات'], ['notes', 'المدرب']].map(([k, t]) =>
        '<button class="tab' + (S.tab === k ? ' on' : '') + '" data-act="tab" data-v="' + k + '">' + t + ((k === 'drills' && open) || (k === 'chats' && chatsDue()) || (k === 'meet' && meetDue()) ? '<span class="gdot"></span>' : '') + '</button>').join('')
      + '</div>';
  }

  function viewToday() {
    const h = S.home; if (!h) return '<div class="gskel"></div><div class="gskel"></div>';
    const t = cairoToday(), fri = dow(S.day) === 5;
    const yOpen = dow(addDays(t, -1)) !== 5 && (h.live || []).some((o) => o.key === 'close_y');
    const cur = S.day === t ? h.today : null;
    const p = h.program, f = S.range === 'week' ? h.funnel.week : h.funnel.month, mtd = h.funnel.month;
    const stages = [['رسايل', f.msgs], ['عروض', f.quotes], ['مكالمات', f.called], ['موافقات', f.agreed], ['تركيبات', f.deals]];
    const mx = Math.max(1, ...stages.map((s) => Number(s[1])));
    const ring = h.days_14 ? Math.round((h.closed_14 / h.days_14) * 100) : 0;
    const d = h.decisions;

    let html = '';
    html += '<div class="card"><div class="ghero"><div class="ring" style="--p:' + ring + '"><i>' + ring + '%</i></div><div class="grow">'
      + '<div class="gbig">' + num(h.streak) + '</div><div class="gsub" style="margin-top:2px">يوم قفلة ورا بعض</div>'
      + '<div class="mut" style="margin-top:6px">قفلت ' + num(h.closed_14) + ' من ' + num(h.days_14) + ' يوم شغل في آخر أسبوعين</div></div></div></div>';

    // daily close
    html += '<div class="card"><div class="grow"><div class="grow"><h2>قفلة اليوم</h2><div class="gsub">إجمالي شاتات كل سيلز الليلة، والباقي السيستم يحسبه</div></div>'
      + (cur ? '<span class="gpill g">اتقفل ✓</span>' : fri ? '<span class="gpill">إجازة</span>' : '<span class="gpill a">لسه</span>') + '</div>';
    if (fri) {
      html += '<div class="gsub" style="margin-top:10px">الجمعة إجازة. استريح.</div>';
    } else {
      if (yOpen) html += '<div class="gseg"><button class="' + (S.day === t ? 'on' : '') + '" data-act="day" data-v="' + t + '">النهارده</button><button class="' + (S.day !== t ? 'on' : '') + '" data-act="day" data-v="' + addDays(t, -1) + '">امبارح (ناقص)</button></div>';
      const v = cur ? cur : { msgs: '', win: '', problem: '', tomorrow: '' };
      const reps = h.reps || [];
      html += '<div class="gsub" style="margin-top:10px">اكتب لكل سيلز إجمالي الشاتات اللي معاه الليلة. السيستم بيطرح إجمالي آخر قفلة ويطلّع الجديد.</div>';
      reps.forEach((r) => {
        const val = S.day === t && r.today_total != null ? r.today_total : '';
        const nw = r.today_new != null && S.day === t ? ' · جديد النهارده: <b>' + num(r.today_new) + '</b>' : '';
        html += '<label class="glbl" for="gw-rep-' + esc(r.id) + '">' + esc(r.name) + (r.last_total != null ? ' <span class="mut">(آخر قفلة ' + num(r.last_total) + ')</span>' : ' <span class="mut">(أول مرة: نقطة البداية)</span>') + '</label>'
          + '<input id="gw-rep-' + esc(r.id) + '" data-rep="' + esc(r.id) + '" class="inp num" inputmode="numeric" pattern="[0-9]*" placeholder="إجمالي الشاتات" value="' + esc(val) + '">'
          + '<div class="mut" style="margin-top:4px">كوتيشن النهارده: ' + num(r.quotes) + (Number(r.dups) ? ' (+' + num(r.dups) + ' مكررة لنفس العميل مش متحسبة)' : '') + nw + '</div>';
      });
      html += '<div class="mut" style="margin-top:8px">المجموع الجديد النهارده: <b>' + num(cur ? cur.msgs : 0) + '</b></div>'
        + '<button class="btn ghost sm" style="margin-top:10px" data-act="more">' + (S.showMore ? 'إخفاء الملاحظات' : 'ملاحظات اليوم (اختياري)') + '</button>';
      if (S.showMore || v.win || v.problem || v.tomorrow) {
        html += '<label class="glbl">إيه اللي نجح النهارده؟</label><textarea id="gw-win" class="inp">' + esc(v.win || '') + '</textarea>'
          + '<label class="glbl">إيه اللي ضايقك أو وقف؟</label><textarea id="gw-problem" class="inp">' + esc(v.problem || '') + '</textarea>'
          + '<label class="glbl">أهم حاجة بكرة؟</label><textarea id="gw-tomorrow" class="inp">' + esc(v.tomorrow || '') + '</textarea>';
      }
      html += '<button class="btn primary full" style="margin-top:14px" data-act="close"' + (S.busy ? ' disabled' : '') + '>' + (cur ? 'حدّث القفلة' : 'اقفل اليوم') + '</button>' + msgHtml('close');
    }
    html += '</div>';

    // orders
    const live = h.live || [], ords = h.orders || [];
    html += '<div class="card"><h2>المطلوب منك</h2><div class="gsub" style="margin-bottom:6px">اللي فوق متحسب من أرقام السيستم وبيختفي أول ما يتحل</div>';
    if (!live.length && !ords.length) html += '<div class="gsub" style="padding:10px 0">مفيش حاجة معلّقة. كمّل كده.</div>';
    html += live.map((o) => '<div class="ord ' + esc(o.level) + '"><h3>' + esc(o.title) + '</h3><div class="gsub">' + esc(o.why) + '</div></div>').join('');
    html += ords.map((o) => '<div class="ord ' + (o.status !== 'open' ? 'done' : '') + '"><div class="grow"><div class="grow"><h3>' + esc(o.title) + '</h3>'
      + (o.why ? '<div class="gsub">' + esc(o.why) + '</div>' : '') + (o.note ? '<div class="mut" style="margin-top:4px">' + esc(o.note) + '</div>' : '') + '</div>'
      + '<span class="gpill ' + (o.kind === 'challenge' ? 'a' : '') + '">' + (o.kind === 'challenge' ? 'تحدي' : o.kind === 'weekly' ? 'الأسبوع' : 'اليوم') + '</span></div>'
      + (o.status === 'open' ? '<div class="acts"><button class="btn primary sm" data-act="ord" data-id="' + o.id + '" data-s="done">تمت</button><button class="btn ghost sm" data-act="ord" data-id="' + o.id + '" data-s="skipped">مش هتتعمل</button></div>'
        : '<div class="mut" style="margin-top:4px">' + (o.status === 'done' ? 'اتعملت ✓' : 'اتخطت') + '</div>') + '</div>').join('');
    html += msgHtml('ord') + '</div>';

    // funnel
    html += '<div class="card"><div class="grow"><div class="grow"><h2>القمع</h2><div class="gsub">من الرسالة للتركيب</div></div></div>'
      + '<div class="gseg"><button class="' + (S.range === 'week' ? 'on' : '') + '" data-act="range" data-v="week">آخر 7 أيام</button><button class="' + (S.range === 'month' ? 'on' : '') + '" data-act="range" data-v="month">الشهر ده</button></div>';
    stages.forEach((s, i) => {
      const prev = i ? stages[i - 1][1] : null;
      html += '<div class="fn"><span class="t">' + s[0] + '</span><div class="bar"><b style="width:' + Math.max(2, Math.round((Number(s[1]) / mx) * 100)) + '%"></b></div><span class="n">' + num(s[1]) + '</span><span class="r">' + (i ? pct(s[1], prev) : '') + '</span></div>';
    });
    html += '<div class="mut" style="margin-top:6px">النسبة اللي على الشمال هي نسبة الخطوة من اللي قبلها. أضعف نسبة هي أول مكان تشتغل عليه.</div>';
    if (S.range === 'month') html += '<div class="mut" style="margin-top:6px">التركيبات هذا الشهر ' + num(mtd.deals) + ' من هدف ' + num(mtd.target) + '.</div>';
    if (h.since) html += '<div class="mut" style="margin-top:6px">السيستم بيعدّ من ' + dm(h.since) + '، فأي رقم قبل كده مش موجود هنا.</div>';
    html += '</div>';

    // consistency
    html += '<div class="card"><h2>اتساق القرارات</h2><div class="gsub">القرار اللي بتفضل عليه هو اللي بيبني هيبتك</div>'
      + '<div class="stat"><div><b>' + num(d.deductions) + '</b><span>خصم أخدته الشهر ده</span></div><div><b>' + num(d.deductions_reversed) + '</b><span>اتلغى منهم</span></div><div><b>' + num(d.late_waived) + '</b><span>تأخير اتعفي منه</span></div></div>';
    if ((d.items || []).length) {
      html += '<div style="margin-top:10px">' + d.items.map((x) => '<div class="ord"><h3>' + esc(x.kind) + ' · ' + esc(x.who) + (x.amount ? ' · ' + esc(x.amount) : '') + '</h3><div class="gsub">اتلغى بواسطة ' + esc(x.by || '—') + (x.reason ? ' · ' + esc(x.reason) : '') + '</div></div>').join('') + '</div>';
    } else html += '<div class="gsub" style="margin-top:10px">مفيش قرار اتلغى الشهر ده. ده المطلوب.</div>';
    html += '</div>';

    // study teaser
    html += '<div class="card"><div class="grow"><div class="grow"><h2>المذاكرة</h2><div class="gsub">الأسبوع ' + num(p.week) + ' من 6 · خلصت ' + num(p.done) + ' من ' + num(p.total) + ' درس</div></div></div>'
      + (h.next_lesson ? '<div style="margin-top:10px"><h3>' + esc(h.next_lesson.title) + '</h3><div class="mut">' + num(h.next_lesson.minutes) + ' دقيقة</div><button class="btn primary full" style="margin-top:10px" data-act="openlesson" data-id="' + h.next_lesson.id + '">كمّل الدرس</button></div>'
        : '<div class="gsub" style="margin-top:8px">خلصت دروس الأسبوع ده. ممتاز.</div>') + '</div>';
    return html;
  }

  function viewTeam() {
    if (!S.team) return '<div class="gskel"></div><div class="gskel"></div>';
    const people = S.team.people || [];
    let html = '<div class="gsub" style="margin-top:6px">أرقام كل واحد من السيستم. اضغط على «سجّل 1-to-1» بعد كل مقابلة.</div>';
    html += people.map((p) => {
      const w = p.w7 || {}, ago = daysAgo(p.last_1on1);
      return '<div class="card"><div class="grow"><div class="grow"><h2>' + esc(p.name) + '</h2><div class="mut">آخر 1-to-1: ' + (ago == null ? 'لسه ما اتسجلش' : ago === 0 ? 'النهارده' : 'من ' + ago + ' يوم') + '</div></div>'
        + (p.open_late > 0 ? '<span class="gpill r">' + p.open_late + ' تأخير من غير 1-to-1</span>' : '') + '</div>'
        + '<div class="stat"><div><b>' + num(w.quotes) + '</b><span>عروض (7 أيام)</span></div><div><b>' + num(w.calls) + '</b><span>مكالمات</span></div><div><b>' + num(w.agreed) + '</b><span>موافقات</span></div>'
        + '<div><b>' + num(w.missed_followups) + '</b><span>متابعات فاتت</span></div><div><b>' + num(w.not_called) + '</b><span>عروض من غير مكالمة</span></div><div><b>' + num(p.deals30) + '</b><span>تركيبات (30 يوم)</span></div></div>'
        + '<div class="mut" style="margin-top:8px">أيام تأخير في آخر 30 يوم: ' + num(p.late_days30) + '</div>'
        + (S.openForm === p.id
          ? '<label class="glbl">الموضوع (مشكلة واحدة)</label><input class="inp" id="gw-topic" placeholder="مثلاً: المتابعة بعد العرض">'
            + '<label class="glbl">اللي اتفقتوا عليه (جملة واضحة)</label><textarea class="inp" id="gw-agreed" placeholder="هتكلم العملاء الأربعة قبل 4 العصر"></textarea>'
            + '<label class="glbl">ميعاد المراجعة</label><input class="inp" id="gw-next" type="date" value="' + addDays(cairoToday(), 1) + '">'
            + '<div class="acts"><button class="btn primary sm" data-act="save1" data-id="' + p.id + '"' + (S.busy ? ' disabled' : '') + '>سجّل</button><button class="btn ghost sm" data-act="form" data-id="">إلغاء</button></div>' + msgHtml('o' + p.id)
          : '<button class="btn ghost sm" style="margin-top:10px" data-act="form" data-id="' + p.id + '">سجّل 1-to-1</button>')
        + ((p.meetings || []).length ? '<div style="margin-top:10px">' + p.meetings.map((m) => '<div class="ord"><h3>' + dm(m.day) + ' · ' + esc(m.topic) + '</h3><div class="gsub">' + esc(m.agreed) + (m.next ? ' · مراجعة ' + dm(m.next) : '') + '</div></div>').join('') + '</div>' : '')
        + '</div>';
    }).join('');
    return html;
  }

  function viewStudy() {
    if (S.lesson) return viewLesson();
    if (!S.study) return '<div class="gskel"></div><div class="gskel"></div>';
    const wk = S.study.week, byW = {};
    S.study.lessons.forEach((l) => { (byW[l.week] = byW[l.week] || []).push(l); });
    const titles = { 0: 'من شاتات فريقك: ابدأ بيها', 1: 'الثبات في القرار', 2: 'لما يقول «همشي»', 3: 'الإدارة بالأرقام', 4: 'تدريب الفريق', 5: 'القيادة والتفويض', 6: 'نظام ثابت' };
    let html = '<div class="gsub" style="margin-top:6px">ابدأ بدروس «من شاتات فريقك»، وبعدها درس أو اتنين في اليوم، ربع ساعة. كل أسبوع بيتفتح لوحده.</div>';
    Object.keys(byW).forEach((w) => {
      html += '<div class="card"><div class="grow"><div class="grow"><h2>الأسبوع ' + w + '</h2><div class="mut">' + titles[w] + '</div></div>' + (Number(w) > wk ? '<span class="gpill">مقفول</span>' : '') + '</div>'
        + byW[w].map((l) => '<button class="lk' + (l.unlocked ? '' : ' lock') + '" data-act="' + (l.unlocked ? 'openlesson' : 'locked') + '" data-id="' + l.id + '"><span class="chk' + (l.done ? ' on' : '') + '">' + (l.done ? '✓' : '') + '</span><span class="grow"><b style="font-weight:600">' + esc(l.title) + '</b><br><span class="mut">' + l.minutes + ' دقيقة' + (l.done && l.total ? ' · ' + l.score + '/' + l.total : '') + '</span></span></button>').join('') + '</div>';
    });
    return html;
  }

  function viewLesson() {
    const l = S.lesson;
    if (l === 'loading') return '<div class="gskel"></div>';
    let html = '<button class="gback" data-act="closelesson">‹ كل الدروس</button><div class="card" style="margin-top:0"><div class="mut">' + (Number(l.week) === 0 ? 'تشخيص' : 'الأسبوع ' + l.week) + ' · ' + l.minutes + ' دقيقة</div><h1 style="margin:4px 0 12px">' + esc(l.title) + '</h1><div class="body">' + fmtBody(l.body) + '</div>'
      + '<div class="task"><b>تطبيق على شغلك</b><div class="gsub" style="margin-top:4px;color:var(--text)">' + esc(l.task) + '</div></div>'
      + (l.source ? '<div class="mut">' + esc(l.source) + '</div>' : '') + '</div>';
    const quiz = QUIZ[l.id] || [];
    if (quiz.length) {
      const got = quiz.filter((q, i) => S.picks[l.id + ':' + i] === q.a).length, ans = quiz.filter((q, i) => S.picks[l.id + ':' + i] != null).length;
      html += '<div class="card"><div class="grow"><div class="grow"><h2>اختبر نفسك</h2><div class="gsub">اختار إجابة، وهتشوف الصح والغلط وليه على طول.</div></div>'
        + (l.done ? '' : '<span class="gpill">' + num(ans) + '/' + quiz.length + '</span>') + '</div>';
      quiz.forEach((q, i) => {
        const pk = S.picks[l.id + ':' + i], shown = l.done || pk != null;
        html += '<div style="margin-top:14px"><h3 style="line-height:1.7">' + (i + 1) + '. ' + esc(q.q) + '</h3>';
        q.o.forEach((o, j) => {
          let cls = '';
          if (shown) cls = j === q.a ? ' ok' : (pk === j ? ' no' : '');
          html += '<button class="opt' + cls + '" data-act="pick" data-q="' + i + '" data-o="' + j + '"' + (shown ? ' disabled' : '') + '><span class="ix">' + (j + 1) + '</span><span>' + esc(o) + '</span></button>';
          if (l.done) html += '<div class="why" style="margin:2px 6px 0">' + esc(q.x[j]) + '</div>';
        });
        if (!l.done && pk != null) {
          html += pk === q.a
            ? '<div class="xp ok"><b>✓ إجابة صح.</b> ' + esc(q.x[pk]) + '</div>'
            : '<div class="xp no"><b>✗ إجابتك غلط.</b> ' + esc(q.x[pk]) + '<br><b>الصح هو رقم ' + (q.a + 1) + ':</b> ' + esc(q.o[q.a]) + '<br>' + esc(q.x[q.a]) + '</div>';
        }
        html += '</div>';
      });
      if (!l.done && ans === quiz.length) html += '<div class="xp" style="margin-top:14px"><b>نتيجتك ' + got + ' من ' + quiz.length + '.</b> ' + (got === quiz.length ? 'ممتاز.' : 'اقرا الشرح اللي فوق للأسئلة الغلط قبل ما تكمّل.') + '</div>';
      html += '</div>';
    }
    if (l.done) {
      html += '<div class="card"><h2>خلصت الدرس ✓</h2><div class="gsub">النتيجة ' + num(l.score) + ' من ' + num(l.total) + '</div>' + (l.takeaway ? '<div class="note-b">' + esc(l.takeaway) + '</div>' : '') + '</div>';
    } else {
      html += '<div class="card"><h2>هتطبق إيه؟</h2><div class="gsub">اكتب جملة عن حاجة هتعملها بعد الدرس ده</div><textarea class="inp" id="gw-take" style="margin-top:8px"></textarea>'
        + '<button class="btn primary full" style="margin-top:12px" data-act="finish"' + (S.busy ? ' disabled' : '') + '>خلّصت الدرس</button>' + msgHtml('lesson') + '</div>';
    }
    return html;
  }

  function viewDrills() {
    if (!S.drills) return '<div class="gskel"></div><div class="gskel"></div>';
    if (!S.drills.length) return '<div class="gsub" style="margin-top:12px">لسه مفيش مواقف.</div>';
    let html = '<div class="gsub" style="margin-top:6px">موقف صعب كل شوية. اكتب هتتصرف إزاي بكلامك الفعلي، والمدرب هيقيّم إجابتك.</div>';
    html += S.drills.map((d) => {
      const graded = !!d.feedback_at, answered = !!d.answered_at;
      return '<div class="card"><div class="grow"><div class="grow"><div class="mut">الأسبوع ' + d.week + '</div><h3 style="margin-top:2px;line-height:1.7">' + esc(d.scenario) + '</h3></div>'
        + (graded ? '<span class="gpill g">اتقيّم</span>' : answered ? '<span class="gpill a">مستني التقييم</span>' : '<span class="gpill">مفتوح</span>') + '</div>'
        + (d.hint && !graded ? '<div class="mut" style="margin-top:6px">تلميح: ' + esc(d.hint) + '</div>' : '')
        + (graded ? '<div class="glbl">إجابتك</div><div class="note-b">' + esc(d.answer) + '</div><div class="glbl">تقييم المدرب' + (d.score ? ' · ' + d.score + ' من 5' : '') + '</div><div class="note-b">' + esc(d.feedback) + '</div>'
          : '<textarea class="inp" id="gw-d' + d.id + '" style="margin-top:10px" placeholder="اكتب ردك بالظبط...">' + esc(d.answer || '') + '</textarea>'
            + '<button class="btn primary sm" style="margin-top:10px" data-act="drill" data-id="' + d.id + '"' + (S.busy ? ' disabled' : '') + '>' + (answered ? 'حدّث إجابتي' : 'ابعت إجابتي') + '</button>' + msgHtml('d' + d.id)) + '</div>';
    }).join('');
    return html;
  }

  function reviewHtml(rv) {
    if (!rv) return '';
    const list = (arr) => (arr || []).map((t) => '<div class="li"><span>' + esc(t) + '</span></div>').join('');
    return '<div class="rv">' + (rv.verdict ? '<div class="note-b" style="margin-top:8px">' + esc(rv.verdict) + '</div>' : '')
      + (rv.good && rv.good.length ? '<h4>اللي اتعمل كويس</h4>' + list(rv.good) : '')
      + (rv.fix && rv.fix.length ? '<h4>اللي لازم يتصلّح</h4>' + list(rv.fix) : '')
      + (rv.say ? '<h4>كان المفروض يقول</h4><div class="note-b">' + esc(rv.say) + '</div>' : '') + '</div>';
  }

  function viewChats() {
    const c = S.chats; if (!c) return '<div class="gskel"></div><div class="gskel"></div>';
    const f = S.cf, outs = { closed: 'اتقفل', open: 'لسه مفتوح', lost: 'ضاع' };
    const fri = dow(cairoToday()) === 5;
    let html = '<div class="gsub" style="margin-top:6px">كل يوم ارفع لكل سيلز ' + num(c.target) + ' شات: واحد اتقفل وواحد ما اتقفلش. المدرب بيقراهم ويكتب لك الملاحظات هنا.</div>';
    html += '<div class="card"><h2>النهارده</h2>' + c.reps.map((r) => '<div class="fn"><span class="t">' + esc(r.name) + '</span><div class="bar"><b style="width:' + Math.min(100, Math.round(Number(r.today) / Number(c.target) * 100)) + '%"></b></div><span class="n">' + num(r.today) + '/' + num(c.target) + '</span></div>').join('') + (fri ? '<div class="mut">الجمعة إجازة.</div>' : '') + '</div>';
    html += '<div class="card"><h2>ارفع شات</h2><label class="glbl">السيلز</label><div class="chips">'
      + c.reps.map((r) => '<button class="chip' + (f.rep === r.id ? ' on' : '') + '" data-act="crep" data-id="' + r.id + '">' + esc(r.name) + '</button>').join('') + '</div>'
      + '<label class="glbl">النتيجة</label><div class="chips">' + Object.keys(outs).map((k) => '<button class="chip' + (f.outcome === k ? ' on' : '') + '" data-act="cout" data-id="' + k + '">' + outs[k] + '</button>').join('') + '</div>'
      + '<label class="glbl">ملف الشات من واتساب (zip أو txt، من غير ميديا أحسن)</label><label class="file"><input type="file" id="gw-file" accept=".zip,.txt,text/plain,application/zip">'
      + (f.text ? '✓ اتقرا: ' + esc(f.name) + ' (' + num(f.msgs) + ' رسالة تقريباً)' : 'اختار الملف') + '</label>'
      + '<div class="mut" style="margin-top:6px">أرقام التليفونات واللوكيشن بتتشال تلقائي قبل الحفظ. الصور والصوتيات ما بتترفعش.</div>'
      + '<label class="glbl">ملاحظة (اختياري)</label><input class="inp" id="gw-clabel" placeholder="مثلاً: عميل الأندلس، سأل عن السعر">'
      + '<button class="btn primary full" style="margin-top:12px" data-act="chatadd"' + (S.busy ? ' disabled' : '') + '>ارفع الشات</button>' + msgHtml('chat') + '</div>';
    html += c.items.map((it) => '<div class="card"><div class="grow"><div class="grow"><h3>' + esc(it.rep) + ' · ' + outs[it.outcome] + '</h3><div class="mut">' + dm(it.day) + ' · ' + num(it.msgs) + ' رسالة' + (it.label ? ' · ' + esc(it.label) : '') + '</div></div>'
      + (it.review ? '<span class="gpill g">اتقرا</span>' : '<span class="gpill a">مستني القراءة</span>') + '</div>' + reviewHtml(it.review) + '</div>').join('');
    return html;
  }

  function agendaHtml(a) {
    if (!a) return '<div class="mut" style="margin-top:8px">المدرب بيجهز محور الميتنج قبلها بيوم، هيظهر هنا: هتتكلموا في إيه بالظبط وتشرحه إزاي.</div>';
    const li = (arr, fn) => (arr || []).map((x) => '<div class="li"><span>' + fn(x) + '</span></div>').join('');
    return '<div class="rv"><div class="note-b" style="margin-top:8px"><b>' + esc(a.topic || '') + '</b>' + (a.why ? '<br>' + esc(a.why) : '') + '</div>'
      + (a.goal ? '<h4>الهدف من الميتنج</h4><div class="note-b">' + esc(a.goal) + '</div>' : '')
      + (a.points && a.points.length ? '<h4>هتتكلموا في إيه وتشرحه إزاي</h4>' + li(a.points, (p) => '<b>' + esc(p.title) + '</b><br>' + esc(p.say)) : '')
      + (a.ask && a.ask.length ? '<h4>اسأله</h4>' + li(a.ask, (x) => esc(x)) : '') + '</div>';
  }

  function viewMeet() {
    const m = S.meet; if (!m) return '<div class="gskel"></div><div class="gskel"></div>';
    const t = m.today, slotOf = {}; m.slots.forEach((x) => { slotOf[x.rep_id] = x; });
    const need = m.items.filter((i) => i.status === 'planned' && i.day < t);
    const next = m.items.filter((i) => i.status === 'planned' && i.day >= t).sort((a, b) => (a.day < b.day ? -1 : 1));
    const done = m.items.filter((i) => i.status === 'done');
    let html = '<div class="gsub" style="margin-top:6px">ميتنج أسبوعي مع كل سيلز في يوم ثابت. المدرب يجهز لك قبلها هتتكلموا في إيه، وأنت تكتب ملخصها بعدها، ومنه بيطلع تاسكات وأسئلة للسيلز. الكوتيشنز بتتقفل عليه لحد ما يخلصهم.</div>';
    const noSlot = m.reps.filter((r) => !slotOf[r.id]);
    if (noSlot.length) html += '<div class="card" style="border-color:var(--amber)"><h2>حدد ميعاد الميتنج</h2><div class="gsub">لسه ما حددتش يوم الميتنج لـ: ' + noSlot.map((r) => esc(r.name)).join('، ') + '. حدده من تحت.</div></div>';
    need.forEach((i) => {
      html += '<div class="card" style="border-color:var(--amber)"><div class="grow"><div class="grow"><h2>اكتب ملخص ميتنج ' + esc(i.name) + '</h2><div class="mut">' + dayLbl(i.day) + '</div></div><span class="gpill a">مستني ملخصك</span></div>'
        + '<div class="gsub" style="margin-top:6px">اكتب اتكلمتوا في إيه، واتفقتوا على إيه، وإيه اللي غلط فيه. المدرب هيطلّع منه تاسكات وأسئلة لـ' + esc(i.name) + '.</div>'
        + '<textarea class="inp" id="gw-sum' + i.id + '" style="margin-top:8px;min-height:120px"></textarea>'
        + '<button class="btn primary full" style="margin-top:10px" data-act="sumsave" data-id="' + i.id + '"' + (S.busy ? ' disabled' : '') + '>احفظ الملخص</button>' + msgHtml('sum' + i.id) + '</div>';
    });
    html += '<h2 style="margin:18px 2px 6px">الجاية</h2>';
    html += next.length ? next.map((i) => '<div class="card"><div class="grow"><div class="grow"><h2>' + esc(i.name) + '</h2><div class="mut">' + dayLbl(i.day) + ' · ' + tm(i.at_time) + '</div></div>'
      + (i.day === t ? '<span class="gpill a">النهارده</span>' : '') + '</div>' + agendaHtml(i.agenda) + '</div>').join('') : '<div class="gsub">مفيش ميتنجات جاية. حدد يوم كل سيلز من تحت.</div>';
    html += '<h2 style="margin:18px 2px 6px">تقرير الفريق</h2>';
    html += m.reps.map((r) => '<div class="card"><h3>' + esc(r.name) + '</h3>'
      + '<div class="fn"><span class="t">أسئلة الأسبوع</span><div class="bar"><b style="width:' + (Number(r.answered7) ? Math.round(Number(r.right7) / Number(r.answered7) * 100) : 0) + '%"></b></div><span class="n">' + num(r.right7) + '/' + num(r.answered7) + ' صح</span></div>'
      + '<div style="margin-top:8px;display:flex;gap:6px;flex-wrap:wrap">'
      + '<span class="gpill' + (Number(r.open_q) ? ' a' : ' g') + '">سؤال مستني: ' + num(r.open_q) + '</span>'
      + '<span class="gpill' + (Number(r.late_t) ? ' a' : '') + '">تاسكات مفتوحة: ' + num(r.open_t) + (Number(r.late_t) ? ' (متأخر ' + num(r.late_t) + ')' : '') + '</span>'
      + '<span class="gpill g">خلّص الأسبوع ده: ' + num(r.done_t7) + '</span>'
      + (Number(r.missing_summary) ? '<span class="gpill a">ملخص ناقص: ' + num(r.missing_summary) + '</span>' : '') + '</div></div>').join('');
    html += '<h2 style="margin:18px 2px 6px">ميعاد كل سيلز</h2>';
    html += m.reps.map((r) => {
      const sl = slotOf[r.id], d0 = sl ? sl.dow : 6;
      return '<div class="card"><div class="grow"><h3>' + esc(r.name) + '</h3>' + (sl ? '<span class="gpill g">' + DAYN[sl.dow] + ' · ' + tm(sl.at_time) + '</span>' : '<span class="gpill a">لسه</span>') + '</div>'
        + '<div style="display:flex;gap:8px;margin-top:10px"><select class="inp" id="gw-sd' + r.id + '" style="flex:1">'
        + [6, 0, 1, 2, 3, 4].map((x) => '<option value="' + x + '"' + (x === d0 ? ' selected' : '') + '>' + DAYN[x] + '</option>').join('') + '</select>'
        + '<input class="inp" type="time" id="gw-st' + r.id + '" value="' + (sl ? sl.at_time : '12:00') + '" style="flex:1"></div>'
        + '<button class="btn primary sm" style="margin-top:10px" data-act="slotset" data-id="' + r.id + '"' + (S.busy ? ' disabled' : '') + '>' + (sl ? 'غيّر الميعاد' : 'احفظ الميعاد') + '</button>' + msgHtml('slot' + r.id) + '</div>';
    }).join('');
    if (done.length) {
      html += '<h2 style="margin:18px 2px 6px">ميتنجات فاتت</h2>';
      html += done.slice(0, 8).map((i) => '<div class="card"><div class="grow"><div class="grow"><h3>' + esc(i.name) + '</h3><div class="mut">' + dayLbl(i.day) + '</div></div>'
        + (i.coach_at ? '<span class="gpill g">اتحوّل لتاسكات</span>' : '<span class="gpill a">المدرب لسه ما قراهاش</span>') + '</div>'
        + '<div class="note-b" style="margin-top:8px">' + esc(i.summary) + '</div>'
        + (i.tasks.length ? '<h4 class="glbl">التاسكات</h4>' + i.tasks.map((k) => '<div class="li"><span>' + (k.status === 'done' ? '✓ ' : '… ') + esc(k.title) + ' <span class="mut">(لحد ' + dm(k.due) + ')</span>' + (k.note ? '<br><span class="mut">' + esc(k.note) + '</span>' : '') + '</span></div>').join('') : '') + '</div>').join('');
    }
    return html;
  }

  function viewNotes() {
    if (!S.notes) return '<div class="gskel"></div>';
    const kinds = { weekly: 'أسبوعي', monthly: 'شهري', alert: 'تنبيه', welcome: 'ترحيب' };
    return S.notes.map((n) => '<div class="card"><div class="grow"><div class="grow"><h2>' + esc(n.title) + '</h2><div class="mut">' + dm(n.at) + '</div></div><span class="gpill">' + (kinds[n.kind] || '') + '</span></div><div class="note-b">' + esc(n.body) + '</div></div>').join('')
      || '<div class="gsub" style="margin-top:12px">لسه مفيش ملاحظات.</div>';
  }

  function render() {
    const keep = { y: window.scrollY };
    const focusId = document.activeElement && document.activeElement.id;
    const vals = {}; root.querySelectorAll('input:not([type=file]),textarea,select').forEach((el) => { if (el.id) vals[el.id] = el.value; });
    let body = '';
    if (S.loadErr) body = '<div class="err">' + esc(S.loadErr) + '</div>';
    else if (S.tab === 'today') body = viewToday();
    else if (S.tab === 'team') body = viewTeam();
    else if (S.tab === 'study') body = viewStudy();
    else if (S.tab === 'drills') body = viewDrills();
    else if (S.tab === 'chats') body = viewChats();
    else if (S.tab === 'meet') body = viewMeet();
    else body = viewNotes();
    root.innerHTML = '<div class="screen">' + header() + body + '</div>';
    Object.keys(vals).forEach((id) => { const el = root.querySelector('#' + CSS.escape(id)); if (el && vals[id] !== '') el.value = vals[id]; });
    if (focusId) { const f = root.querySelector('#' + CSS.escape(focusId)); if (f) f.focus(); }
    window.scrollTo(0, keep.y);
  }

  const val = (id) => { const el = root.querySelector('#' + id); return el ? el.value : ''; };

  async function act(el) {
    const a = el.dataset.act, v = el.dataset.v, id = el.dataset.id;
    if (a === 'tab') { S.tab = v; S.lesson = null; render(); if (v === 'today') load('home'); if (v === 'team') load('team'); if (v === 'study') load('study'); if (v === 'drills') load('drills'); if (v === 'notes') load('notes'); if (v === 'meet') load('meet'); if (v === 'chats') load('chats'); return; }
    if (a === 'day') { S.day = v; render(); return; }
    if (a === 'range') { S.range = v; render(); return; }
    if (a === 'more') { S.showMore = !S.showMore; render(); return; }
    if (a === 'form') { S.openForm = id ? id : null; render(); return; }
    if (a === 'locked') return;
    if (a === 'crep') { S.cf.rep = id; render(); return; }
    if (a === 'cout') { S.cf.outcome = id; render(); return; }
    if (a === 'closelesson') { S.lesson = null; load('study'); return; }
    if (a === 'pick') { const l = S.lesson, k = l.id + ':' + el.dataset.q; if (l.done || S.picks[k] != null) return; S.picks[k] = Number(el.dataset.o); setMsg('lesson', '', ''); render(); return; }
    if (a === 'openlesson') {
      S.tab = 'study'; S.lesson = 'loading'; render();
      try { S.lesson = await call('grow_lesson', { p_id: Number(id) }); } catch (e) { S.lesson = null; S.loadErr = errText(e); }
      render(); window.scrollTo(0, 0); return;
    }
    if (S.busy) return;
    S.busy = true;
    try {
      if (a === 'close') {
        const reps = [...root.querySelectorAll('input[data-rep]')].map((i) => ({ id: i.dataset.rep, total: i.value.replace(/[٠-٩]/g, (d) => '٠١٢٣٤٥٦٧٨٩'.indexOf(d)).trim() }));
        setMsg('close', '', '');
        await call('grow_close', { p_day: S.day, p: { reps, win: val('gw-win'), problem: val('gw-problem'), tomorrow: val('gw-tomorrow') } });
        setMsg('close', 'ok', 'اتقفل. أرقامك اتسجلت.');
        await load('home');
      } else if (a === 'ord') {
        let note = '';
        if (el.dataset.s === 'skipped') { note = window.prompt('ليه مش هتتعمل؟ (لازم سبب)') || ''; if (!note.trim()) { S.busy = false; return; } }
        await call('grow_order_set', { p_id: Number(id), p_status: el.dataset.s, p_note: note });
        await load('home');
      } else if (a === 'save1') {
        setMsg('o' + id, '', '');
        await call('grow_1on1_add', { p_user: id, p_topic: val('gw-topic'), p_agreed: val('gw-agreed'), p_next: val('gw-next') || null });
        S.openForm = null; await load('team');
      } else if (a === 'finish') {
        const l = S.lesson, quiz = QUIZ[l.id] || [];
        setMsg('lesson', '', '');
        if (quiz.some((q, i) => S.picks[l.id + ':' + i] == null)) { setMsg('lesson', 'err', 'جاوب على كل الأسئلة الأول.'); S.busy = false; render(); return; }
        const score = quiz.filter((q, i) => S.picks[l.id + ':' + i] === q.a).length;
        await call('grow_lesson_done', { p_id: l.id, p_score: score, p_total: quiz.length, p_takeaway: val('gw-take') });
        S.lesson = await call('grow_lesson', { p_id: l.id }); S.study = null; S.home = null;
      } else if (a === 'chatadd') {
        setMsg('chat', '', '');
        if (!S.cf.rep) throw new Error('bad_rep');
        await call('grow_chat_add', { p_rep: S.cf.rep, p_outcome: S.cf.outcome, p_body: S.cf.text, p_label: val('gw-clabel') });
        S.cf = { rep: S.cf.rep, outcome: S.cf.outcome === 'closed' ? 'open' : 'closed', text: '', name: '', msgs: 0 };
        setMsg('chat', 'ok', 'اترفع. المدرب هيقراه ويكتب ملاحظاته هنا.');
        S.chats = await call('grow_chats');
      } else if (a === 'slotset') {
        setMsg('slot' + id, '', '');
        await call('grow_meet_slot_set', { p_rep: id, p_dow: Number(val('gw-sd' + id)), p_time: val('gw-st' + id) });
        setMsg('slot' + id, 'ok', 'اتحفظ. الميتنجات الجاية اتظبطت.');
        S.meet = await call('grow_meetings');
      } else if (a === 'sumsave') {
        setMsg('sum' + id, '', '');
        await call('grow_meet_summary', { p_id: Number(id), p_text: val('gw-sum' + id) });
        S.meet = await call('grow_meetings');
      } else if (a === 'drill') {
        setMsg('d' + id, '', '');
        await call('grow_drill_answer', { p_id: Number(id), p_answer: val('gw-d' + id) });
        setMsg('d' + id, 'ok', 'اتبعتت. هتتقيّم في المراجعة الأسبوعية.');
        S.drills = await call('grow_drills');
      }
    } catch (e) {
      const key = a === 'close' ? 'close' : a === 'ord' ? 'ord' : a === 'save1' ? 'o' + id : a === 'finish' ? 'lesson' : a === 'chatadd' ? 'chat' : a === 'slotset' ? 'slot' + id : a === 'sumsave' ? 'sum' + id : 'd' + id;
      setMsg(key, 'err', errText(e));
    }
    S.busy = false; render();
  }

  root.addEventListener('click', (ev) => { const el = ev.target.closest('[data-act]'); if (el && root.contains(el)) { ev.preventDefault(); act(el); } });
  root.addEventListener('change', async (ev) => {
    const el = ev.target;
    if (!el || el.id !== 'gw-file' || !el.files || !el.files[0]) return;
    const file = el.files[0];
    try {
      setMsg('chat', '', '');
      const text = await readChatFile(file);
      S.cf.text = text; S.cf.name = file.name.replace(/^WhatsApp Chat - /i, '').replace(/\.(zip|txt)$/i, '');
      S.cf.msgs = (text.match(/^\[?\d{1,2}\/\d{1,2}\/\d{4}/gm) || []).length;
    } catch (e) {
      S.cf.text = ''; setMsg('chat', 'err', 'ما قدرتش أقرا الملف. جرّب تصدّره من واتساب من غير ميديا.');
    }
    render();
  });
  render(); load('home'); load('chats'); load('meet');
}

// ───────── sales rep side: today's question, tasks, next meeting (#/daily) ─────────
export function mountRep(root, ctx) {
  const rpc = ctx.rpc;
  const S = { d: null, err: null, busy: false, msg: {} };
  if (!document.getElementById('gw-style')) {
    const st = document.createElement('style'); st.id = 'gw-style'; st.textContent = STYLE; document.head.appendChild(st);
  }
  root.classList.add('gw');
  const setMsg = (k, kind, text) => { S.msg[k] = text ? { kind, text } : null; };
  const msgHtml = (k) => (S.msg[k] ? '<div class="' + (S.msg[k].kind === 'ok' ? 'ok' : 'err') + '">' + esc(S.msg[k].text) + '</div>' : '');
  async function load() {
    try { S.d = await rpc('rep_daily', {}); try { S.rp = await rpc('rep_report', {}); } catch (e2) { S.rp = null; } S.err = null; } catch (e) { S.err = errText(e).replace('الصفحة دي لمحمد ومانا بس.', 'الصفحة دي للسيلز.'); }
    render();
  }
  function gateHtml(g) {
    if (!g) return '';
    if (!g.blocked) return '<div class="ok">كل حاجة خلصانة. الكوتيشنز مفتوحة.</div><a class="btn primary full" style="margin-top:10px" href="#/quotes">افتح الكوتيشنز</a>';
    const need = [];
    if (Number(g.daily_q)) need.push('جاوب سؤال النهارده');
    if (Number(g.daily_t)) need.push('خلّص ' + g.daily_t + ' تاسك متأخر');
    if (g.reason === 'calls') need.push('كلّم العملاء اللي بعتلهم كوتيشن');
    return '<div class="err"><b>الكوتيشنز مقفولة</b><br>' + need.map((x) => '• ' + esc(x)).join('<br>') + '<br>أول ما تخلّصهم هتتفتح لوحدها.</div>'
      + (g.reason === 'calls' ? '<a class="btn full" style="margin-top:10px" href="#/customers">روح للعملاء</a>' : '');
  }
  function qHtml(q) {
    const done = q.pick != null;
    let h = '<div class="card"><div class="grow"><div class="grow"><div class="mut">' + (q.source === 'retry' ? 'إعادة سؤال غلطت فيه قبل كده' : q.source === 'meeting' ? 'من الميتنج بتاعك' : 'من شغلك الفعلي') + (q.topic ? ' · ' + esc(q.topic) : '') + '</div>'
      + '<h3 style="margin-top:4px;line-height:1.8">' + esc(q.q) + '</h3></div>' + (done ? (q.ok ? '<span class="gpill g">صح</span>' : '<span class="gpill a">غلط</span>') : '<span class="gpill a">مستني إجابتك</span>') + '</div>';
    q.opts.forEach((o, j) => {
      let cls = '';
      if (done) cls = j === q.correct ? ' ok' : (q.pick === j ? ' no' : '');
      h += '<button class="opt' + cls + '" data-act="qpick" data-id="' + q.id + '" data-o="' + j + '"' + (done || S.busy ? ' disabled' : '') + '><span class="ix">' + (j + 1) + '</span><span>' + esc(o) + '</span></button>';
    });
    if (done) {
      h += q.ok
        ? '<div class="xp ok"><b>✓ إجابة صح.</b> ' + esc(q.expl[q.pick]) + '</div>'
        : '<div class="xp no"><b>✗ إجابتك غلط.</b> ' + esc(q.expl[q.pick]) + '<br><b>الصح هو رقم ' + (q.correct + 1) + ':</b> ' + esc(q.opts[q.correct]) + '<br>' + esc(q.expl[q.correct]) + '</div>';
      if (q.why) h += '<div class="xp"><b>ليه اتسألت السؤال ده؟</b> ' + esc(q.why) + '</div>';
      if (!q.ok) h += '<div class="mut" style="margin:6px 2px 0">هيرجع لك السؤال ده تاني بعد يومين.</div>';
    }
    return h + msgHtml('q' + q.id) + '</div>';
  }
  function render() {
    const vals = {}; root.querySelectorAll('textarea').forEach((el) => { if (el.id) vals[el.id] = el.value; });
    const d = S.d; let body;
    if (S.err) body = '<div class="err">' + esc(S.err) + '</div>';
    else if (!d) body = '<div class="gskel"></div><div class="gskel"></div>';
    else {
      const qs = d.qs || [], tasks = d.tasks || [], open = tasks.filter((k) => k.status === 'open'), fin = tasks.filter((k) => k.status !== 'open');
      body = gateHtml(d.gate);
      const rp = S.rp;
      if (rp) body += '<div class="card" style="margin-top:14px"><h2>تقريرك</h2><div class="gsub">امبارح: ' + (rp.y_chats == null ? 'مفيش رقم شاتات' : num(rp.y_chats) + ' شات جديد') + ' · ' + num(rp.y_quotes) + ' كوتيشن · ' + num(rp.y_calls) + ' مكالمة</div>'
        + '<div class="gsub" style="margin-top:6px">من أول الشهر: ' + num(rp.m_chats) + ' شات · ' + num(rp.m_quotes) + ' كوتيشن · ' + num(rp.m_calls) + ' مكالمة · ' + num(rp.m_deals) + ' تركيب</div></div>';
      body += '<h2 style="margin:18px 2px 6px">سؤال النهارده</h2>';
      body += qs.length ? qs.map(qHtml).join('') : '<div class="gsub">مفيش سؤال النهارده. المدرب بيجهز أسئلة جديدة من شغلك كل ليلة.</div>';
      body += '<h2 style="margin:18px 2px 6px">التاسكات المطلوبة منك</h2>';
      body += open.length ? open.map((k) => '<div class="card"><div class="grow"><div class="grow"><h3 style="line-height:1.7">' + esc(k.title) + '</h3><div class="mut">لحد ' + dayLbl(k.due) + '</div></div>' + (k.late ? '<span class="gpill a">متأخر</span>' : '') + '</div>'
        + (k.detail ? '<div class="note-b">' + esc(k.detail) + '</div>' : '')
        + '<textarea class="inp" id="gw-tn' + k.id + '" style="margin-top:10px" placeholder="عملتها إزاي؟ اكتب سطر"></textarea>'
        + '<button class="btn primary sm" style="margin-top:10px" data-act="taskdone" data-id="' + k.id + '"' + (S.busy ? ' disabled' : '') + '>خلّصتها</button>' + msgHtml('t' + k.id) + '</div>').join('')
        : '<div class="gsub">مفيش تاسكات مفتوحة.</div>';
      if (fin.length) body += '<div class="mut" style="margin:10px 2px 0">خلّصتها الأسبوع ده: ' + fin.map((k) => esc(k.title)).join(' · ') + '</div>';
      if (d.meeting) body += '<div class="card" style="margin-top:14px"><h3>ميتنجك الجاي</h3><div class="gsub">' + dayLbl(d.meeting.day) + ' · ' + tm(d.meeting.at_time) + '</div></div>';
      if (d.stats && Number(d.stats.answered)) body += '<div class="mut" style="margin:12px 2px 0">آخر 30 يوم: ' + num(d.stats.right) + ' إجابة صح من ' + num(d.stats.answered) + '</div>';
    }
    root.innerHTML = '<div class="screen"><a class="gback" href="#/">‹ رجوع</a><div style="margin:2px 0 8px"><h1>سؤالك وتاسكاتك</h1><div class="gsub" style="margin-top:2px">سؤال كل يوم من شغلك، وتاسكات من ميتنجك. الكوتيشنز بتتفتح لما تخلّصهم.</div></div>' + body + '</div>';
    Object.keys(vals).forEach((id) => { const el = root.querySelector('#' + CSS.escape(id)); if (el && vals[id] !== '') el.value = vals[id]; });
  }
  root.addEventListener('click', async (ev) => {
    const el = ev.target.closest('[data-act]'); if (!el || !root.contains(el)) return;
    ev.preventDefault(); if (S.busy) return;
    const a = el.dataset.act, id = el.dataset.id; S.busy = true; render();
    try {
      if (a === 'qpick') { setMsg('q' + id, '', ''); await rpc('rep_q_answer', { p_id: Number(id), p_pick: Number(el.dataset.o) }); }
      else if (a === 'taskdone') { setMsg('t' + id, '', ''); const ta = root.querySelector('#gw-tn' + id); await rpc('rep_task_done', { p_id: Number(id), p_note: ta ? ta.value : '' }); }
      S.d = await rpc('rep_daily', {});
    } catch (e) { setMsg((a === 'qpick' ? 'q' : 't') + id, 'err', errText(e)); }
    S.busy = false; render();
  });
  render(); load();
}
