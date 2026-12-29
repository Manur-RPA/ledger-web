/* Accounting engine. Pure logic: no screen, storage or network code.
 * Every user action is one event: {id, type, by, at, seq, p}.
 * run(state, event) checks the event and returns the next state, or throws RuleError.
 * All money is whole pence. All dates are 'YYYY-MM-DD'. */
(function (root) {
'use strict';
class RuleError extends Error {}
const fail = m => { throw new RuleError(m); };
const need = (c, m) => { if (!c) fail(m); };
const MAX = 99999999999; // £999,999,999.99

/* ---------- numbers and dates ---------- */
const isInt = n => Number.isSafeInteger(n);
const isDate = d => { if (typeof d !== 'string' || !/^(19|20)\d\d-\d\d-\d\d$/.test(d)) return false; const t = Date.parse(d + 'T00:00:00Z'); return !isNaN(t) && new Date(t).toISOString().slice(0, 10) === d; };
const addDays = (d, n) => { const x = new Date(d + 'T00:00:00Z'); x.setUTCDate(x.getUTCDate() + n); return x.toISOString().slice(0, 10); };
const daysBetween = (a, b) => Math.round((Date.parse(b + 'T00:00:00Z') - Date.parse(a + 'T00:00:00Z')) / 864e5);
const endOfMonth = (y, m) => new Date(Date.UTC(y, m, 0)).toISOString().slice(0, 10); // m is 1-12
/* Divide two whole numbers, rounding half away from zero. BigInt keeps large values exact. */
function divRound(a, b) { a = BigInt(a); b = BigInt(b); const neg = a < 0n; if (neg) a = -a; const q = Number((2n * a + b) / (2n * b)); return neg ? -q : q; }
/* '12.5' -> 125000 (four decimal places) */
function qtyUnits(q) { const m = /^(\d{1,8})(?:\.(\d{1,4}))?$/.exec(String(q).trim()); need(m, 'Quantity must be a positive number with up to 4 decimal places.'); const n = +m[1] * 10000 + +((m[2] || '') + '0000').slice(0, 4); need(n > 0, 'Quantity must be more than zero.'); return n; }
/* '£1,234.50' -> 123450. Returns null when it is not an amount. */
function parseMoney(s) { s = String(s ?? '').trim().replace(/[£\s]/g, ''); let neg = false; if (/^\(.*\)$/.test(s)) { neg = true; s = s.slice(1, -1); } if (s[0] === '-') { neg = !neg; s = s.slice(1); } if (!/^(\d+|\d{1,3}(,\d{3})+)?(\.\d{1,2})?$/.test(s) || !/\d/.test(s)) return null; const [a, b = ''] = s.replace(/,/g, '').split('.'); const n = +(a || 0) * 100 + +(b + '00').slice(0, 2); return n > MAX ? null : (neg && n ? -n : n); }
function fmt(p) { const n = Math.abs(p), s = Math.floor(n / 100).toString().replace(/\B(?=(\d{3})+$)/g, ',') + '.' + String(n % 100).padStart(2, '0'); return (p < 0 ? '-' : '') + s; }

/* ---------- fixed lists ---------- */
const TYPES = { fixed: 'Fixed assets', asset: 'Current assets', liability: 'Liabilities', equity: 'Equity', income: 'Income', direct: 'Direct costs', expense: 'Overheads' };
const DEBIT_TYPES = new Set(['fixed', 'asset', 'direct', 'expense']);
const PL_TYPES = new Set(['income', 'direct', 'expense']);
const VAT = {
  S20: { name: 'Standard 20%', rate: 2000, kind: 'standard' }, R5: { name: 'Reduced 5%', rate: 500, kind: 'reduced' },
  Z0: { name: 'Zero-rated 0%', rate: 0, kind: 'zero' }, EX: { name: 'Exempt', rate: 0, kind: 'exempt' }, OS: { name: 'Outside scope / no VAT', rate: 0, kind: 'outside' } };
const VAT_FLAGS = { cash: 'Cash accounting', flat: 'Flat rate scheme', special: 'Another special scheme', reverse: 'Reverse charge', imports: 'Imports', ni: 'Northern Ireland goods trade with the EU', exempt: 'Exempt sales' };
const DOCS = {
  inv: { name: 'Invoice', plural: 'Invoices', side: 'S', sign: 1, prefix: 'INV-' }, scn: { name: 'Credit note', plural: 'Credit notes', side: 'S', sign: -1, prefix: 'CN-' },
  bill: { name: 'Bill', plural: 'Bills', side: 'P', sign: 1, prefix: 'BILL-' }, pcn: { name: 'Supplier credit', plural: 'Supplier credits', side: 'P', sign: -1, prefix: 'SC-' },
  exp: { name: 'Expense', plural: 'Expenses', side: 'P', sign: 1, prefix: 'EXP-' } };
const ROLES = { owner: 'Owner', accountant: 'Accountant', bookkeeper: 'Bookkeeper', readonly: 'Read-only' };
const LEVEL = { owner: 3, accountant: 2, bookkeeper: 1, readonly: 0 };
const CHART = [
  ['0030', 'Office equipment', 'fixed'], ['0031', 'Office equipment depreciation', 'fixed'], ['0050', 'Motor vehicles', 'fixed'], ['0051', 'Motor vehicles depreciation', 'fixed'],
  ['1100', 'Trade debtors', 'asset', 'debtors'], ['1103', 'Prepayments', 'asset'], ['1200', 'Current account', 'asset', null, true], ['1230', 'Petty cash', 'asset', null, true],
  ['2100', 'Trade creditors', 'liability', 'creditors'], ['2109', 'Accruals', 'liability'], ['2200', 'VAT control', 'liability', 'vat'], ['2210', 'PAYE and National Insurance', 'liability'], ['2230', 'Loans', 'liability'], ['2250', "Director's loan", 'liability'], ['2320', 'Corporation tax', 'liability'],
  ['3000', 'Share capital', 'equity'], ['3100', 'Retained earnings', 'equity', 'retained'], ['3200', 'Dividends and drawings', 'equity'], ['3900', 'Opening balances', 'equity', 'opening'],
  ['4000', 'Sales', 'income'], ['4010', 'Services', 'income'], ['4900', 'Other income', 'income'],
  ['5000', 'Purchases', 'direct'], ['5100', 'Subcontractors', 'direct'],
  ['7000', 'Wages and salaries', 'expense'], ['7100', 'Rent and rates', 'expense'], ['7200', 'Light, heat and water', 'expense'], ['7300', 'Motor expenses', 'expense'], ['7400', 'Travel', 'expense'], ['7500', 'Office costs', 'expense'], ['7550', 'Phone and internet', 'expense'], ['7600', 'Legal and professional', 'expense'], ['7610', 'Accountancy', 'expense'], ['7700', 'Software', 'expense'], ['7800', 'Repairs', 'expense'], ['7850', 'Insurance', 'expense'], ['7900', 'Bank charges', 'expense'], ['7910', 'Interest', 'expense'], ['8000', 'Depreciation', 'expense'], ['8100', 'Advertising', 'expense'], ['8200', 'Entertaining', 'expense'], ['8999', 'Sundry', 'expense']];

/* ---------- state helpers ---------- */
const empty = () => ({ company: null, members: {}, accounts: {}, contacts: {}, docs: {}, payments: {}, allocs: [], journals: [], imports: {}, lines: {}, periods: {}, seq: {}, seen: {}, last: 0, problems: [] });
const sys = (s, k) => Object.values(s.accounts).find(a => a.sys === k).id;
const acc = (s, id) => s.accounts[id] || fail('Choose an account.');
const text = (v, label, max = 200, required = true) => { v = String(v ?? '').trim(); need(!required || v, label + ' is required.'); need(v.length <= max, `${label} is too long (maximum ${max} characters).`); return v; };
const amount = (n, label) => { need(isInt(n) && n > 0 && n <= MAX, `${label} must be more than zero.`); return n; };
const date = (d, label = 'Date') => { need(isDate(d), `${label} is not a valid date.`); return d; };
const isOpen = (s, d) => !s.company.lockDate || d > s.company.lockDate;
const openDate = (s, d, label = 'Date') => need(isOpen(s, d), `${label} ${ukDate(d)} is in a locked period. The books are locked up to ${ukDate(s.company.lockDate)}.`);
const ukDate = d => d ? d.split('-').reverse().join('/') : '';

/* ---------- the only way to post to the ledger ---------- */
function post(s, ev, j) {
  date(j.date); openDate(s, j.date);
  const lines = j.lines.filter(l => l.dr || l.cr);
  need(lines.length >= 2, 'A journal needs at least two lines.');
  let dr = 0, cr = 0;
  for (const l of lines) {
    acc(s, l.acc); l.dr = l.dr || 0; l.cr = l.cr || 0;
    need(isInt(l.dr) && isInt(l.cr) && l.dr >= 0 && l.cr >= 0 && l.dr <= MAX && l.cr <= MAX && !(l.dr && l.cr), 'Each line needs either a debit or a credit.');
    if (l.vat) openDate(s, l.vat.tax, 'Tax point');
    dr += l.dr; cr += l.cr;
  }
  need(dr === cr, `Debits (£${fmt(dr)}) and credits (£${fmt(cr)}) must be equal. Difference: £${fmt(Math.abs(dr - cr))}.`);
  const rec = { no: s.journals.length + 1, date: j.date, source: j.source, sourceId: j.sourceId || null, desc: j.desc || '', by: ev.by, at: ev.at, reverses: j.reverses || null, reversedBy: null, lines };
  s.journals.push(rec);
  return rec;
}
function reverse(s, ev, no, d, desc) {
  const o = s.journals[no - 1]; need(o, 'Journal not found.'); need(!o.reversedBy, `Journal ${no} has already been reversed.`); need(!o.reverses, 'A reversal cannot be reversed. Post a new journal instead.');
  need(!Object.values(s.lines).some(l => l.match && l.match.journal === no), 'This is matched to a bank line. Undo the bank match first.');
  d = d || o.date; date(d); need(d >= o.date, `The reversal date cannot be before the original date, ${ukDate(o.date)}.`);
  const same = d === o.date;
  const r = post(s, ev, { date: d, source: o.source, sourceId: o.sourceId, reverses: no, desc: desc || `Reversal of journal ${no}`,
    lines: o.lines.map(l => ({ ...l, dr: l.cr, cr: l.dr, vat: l.vat ? { ...l.vat, net: -l.vat.net, vat: -l.vat.vat, tax: same ? l.vat.tax : d } : undefined })) });
  o.reversedBy = r.no; return r;
}
const side = (n, debit) => { const isDr = debit === (n >= 0); return isDr ? { dr: Math.abs(n), cr: 0 } : { dr: 0, cr: Math.abs(n) }; };

/* ---------- document totals ---------- */
function totals(doc) {
  const lines = doc.lines.map(l => {
    const v = VAT[l.vat] || fail('Choose a VAT rate on every line.'); need(isInt(l.price) && Math.abs(l.price) <= MAX, 'Enter a price on every line.');
    const x = divRound(BigInt(qtyUnits(l.qty)) * BigInt(l.price), 10000);
    need(Math.abs(x) <= MAX, 'The line amount is too large.');
    if (doc.incl) { const vat = divRound(BigInt(x) * BigInt(v.rate), 10000 + v.rate); return { ...l, net: x - vat, vatAmt: vat }; }
    return { ...l, net: x, vatAmt: divRound(BigInt(x) * BigInt(v.rate), 10000) };
  });
  const adj = doc.vatAdj || 0;
  if (adj) { const t = lines.find(l => VAT[l.vat].rate > 0); need(t, 'VAT can only be adjusted when a line has VAT.'); t.vatAmt += adj; if (doc.incl) t.net -= adj; }
  const net = lines.reduce((a, l) => a + l.net, 0), vat = lines.reduce((a, l) => a + l.vatAmt, 0);
  return { lines, net, vat, total: net + vat };
}
function cleanDoc(s, p, old) {
  const D = DOCS[p.type] || fail('Unknown document type.');
  if (p.contact || p.type !== 'exp') { const c = s.contacts[p.contact] || fail(`Choose a ${D.side === 'S' ? 'customer' : 'supplier'}.`); need(D.side === 'S' ? c.customer : c.supplier, `${c.name} is not set up as a ${D.side === 'S' ? 'customer' : 'supplier'}.`); }
  date(p.date); const tax = p.tax ? date(p.tax, 'Tax point') : p.date; const due = p.type === 'inv' || p.type === 'bill' ? date(p.due || p.date, 'Due date') : p.date;
  need(due >= p.date, 'The due date cannot be before the document date.');
  if (p.type === 'exp') need(s.accounts[p.bank]?.bank, 'Choose the bank account that paid this expense.');
  need(Array.isArray(p.lines) && p.lines.length > 0, 'Add at least one line.'); need(p.lines.length <= 100, 'A document can have up to 100 lines.');
  const adj = p.vatAdj || 0; need(isInt(adj) && Math.abs(adj) <= 100, 'VAT can be adjusted by up to £1.00.'); need(!adj || D.side === 'P', 'VAT can only be adjusted on purchases.');
  const lines = p.lines.map(l => {
    const a = acc(s, l.acc); need(!a.sys && !a.bank, `${a.name} cannot be used on a document line.`);
    need(D.side === 'S' ? a.type === 'income' : ['expense', 'direct', 'fixed', 'asset'].includes(a.type), `${a.name} is not ${D.side === 'S' ? 'an income' : 'a cost or asset'} account.`);
    need(a.active, `${a.name} is inactive.`); need(s.company.vatRegistered || l.vat === 'OS', 'This company is not VAT registered, so use "Outside scope / no VAT".');
    return { desc: text(l.desc, 'Line description', 300), qty: String(l.qty).trim(), price: l.price, acc: l.acc, vat: l.vat };
  });
  const doc = { type: p.type, contact: p.contact || null, date: p.date, tax, due, ref: text(p.ref, 'Reference', 60, false), notes: text(p.notes, 'Notes', 1000, false), bank: p.type === 'exp' ? p.bank : null, incl: !!p.incl, vatAdj: adj, lines };
  const t = totals(doc); need(t.total > 0, 'The total must be more than zero.'); need(t.total <= MAX, 'The total is too large.');
  return { ...doc, lines: t.lines, net: t.net, vat: t.vat, total: t.total, id: old?.id, status: 'draft', number: null };
}
function postDoc(s, ev, d) {
  const D = DOCS[d.type], S = D.side === 'S', natural = S ? D.sign < 0 : D.sign > 0; // true when the income/cost lines are debits
  const who = d.contact ? s.contacts[d.contact].name : 'Expense';
  const lines = d.lines.map(l => ({ acc: l.acc, ...side(l.net, natural), contact: d.contact, memo: l.desc, vat: s.company.vatRegistered && l.vat ? { code: l.vat, side: D.side, net: l.net * D.sign, vat: l.vatAmt * D.sign, tax: d.tax } : undefined }));
  // A VAT line can round to nothing but still needs reporting, so keep its details on the net line.
  if (d.vat) lines.push({ acc: sys(s, 'vat'), ...side(d.vat, natural), contact: d.contact, memo: 'VAT' });
  lines.push({ acc: d.type === 'exp' ? d.bank : sys(s, S ? 'debtors' : 'creditors'), ...side(d.total, !natural), contact: d.contact, memo: who });
  return post(s, ev, { date: d.date, source: d.type, sourceId: d.id, desc: `${D.name} ${d.number} ${who}`, lines });
}
const nextNo = (s, k, prefix) => { s.seq[k] = (s.seq[k] || 0) + 1; return prefix + String(s.seq[k]).padStart(4, '0'); };

/* ---------- payments and allocations ---------- */
const allocated = (s, doc) => s.allocs.reduce((a, x) => a + (x.doc === doc ? x.amt : 0), 0);
const used = (s, src) => s.allocs.reduce((a, x) => a + (x.src === src ? x.amt : 0), 0);
const isTarget = d => d.type === 'inv' || d.type === 'bill';
const due = (s, d) => d.status !== 'approved' ? 0 : isTarget(d) ? d.total - allocated(s, d.id) : d.type === 'exp' ? 0 : d.total - used(s, d.id);
const spare = (s, p) => p.reversed ? 0 : p.amount - used(s, p.id);
function docState(s, d) { if (d.status !== 'approved') return d.status; if (d.type === 'exp') return 'paid'; const o = due(s, d); return isTarget(d) ? (o === 0 ? 'paid' : o < d.total ? 'part paid' : 'unpaid') : (o === 0 ? 'used' : o < d.total ? 'part used' : 'open'); }
function allocate(s, ev, srcType, srcId, list) {
  const src = srcType === 'pay' ? s.payments[srcId] : s.docs[srcId]; need(src, 'Payment or credit not found.');
  const isIn = srcType === 'pay' ? src.dir === 'in' : src.type === 'scn';
  need(srcType === 'pay' ? !src.reversed : src.status === 'approved' && ['scn', 'pcn'].includes(src.type), 'This cannot be allocated.');
  need(new Set(list.map(a => a.doc)).size === list.length, 'Each document can only be listed once.');
  let left = srcType === 'pay' ? spare(s, src) : due(s, src);
  list.forEach((a, i) => {
    const d = s.docs[a.doc]; need(d && d.status === 'approved' && d.type === (isIn ? 'inv' : 'bill'), `Choose an approved ${isIn ? 'invoice' : 'bill'}.`);
    need(d.contact === src.contact, 'The payment and document must be for the same contact.'); amount(a.amt, 'Allocated amount');
    need(a.amt <= due(s, d), `${d.number} has only £${fmt(due(s, d))} left to pay.`); need(a.amt <= left, `Only £${fmt(left)} is available to allocate.`);
    left -= a.amt; s.allocs.push({ id: `${ev.id}.${i}`, srcType, src: srcId, doc: a.doc, amt: a.amt, date: src.date > d.date ? src.date : d.date });
  });
}
function pay(s, ev, p) {
  const c = s.contacts[p.contact] || fail('Choose a contact.'); need(p.dir === 'in' || p.dir === 'out', 'Choose money in or money out.');
  need(p.dir === 'in' ? c.customer : c.supplier, `${c.name} is not a ${p.dir === 'in' ? 'customer' : 'supplier'}.`);
  date(p.date); amount(p.amount, 'Payment amount'); need(s.accounts[p.bank]?.bank, 'Choose a bank account.');
  const rec = { id: ev.id, number: nextNo(s, 'pay-' + p.dir, p.dir === 'in' ? 'REC-' : 'PAY-'), dir: p.dir, contact: p.contact, date: p.date, amount: p.amount, bank: p.bank, ref: text(p.ref, 'Reference', 100, false), reversed: null };
  s.payments[rec.id] = rec;
  const control = sys(s, p.dir === 'in' ? 'debtors' : 'creditors'), IN = p.dir === 'in';
  const j = post(s, ev, { date: p.date, source: 'pay', sourceId: rec.id, desc: `${IN ? 'Payment from' : 'Payment to'} ${c.name} ${rec.number}`, lines: [
    { acc: p.bank, ...side(p.amount, IN), contact: p.contact, memo: c.name }, { acc: control, ...side(p.amount, !IN), contact: p.contact, memo: c.name }] });
  rec.journal = j.no; if (p.allocs?.length) allocate(s, ev, 'pay', rec.id, p.allocs);
  return rec;
}
function reversePay(s, ev, id, d) { const p = s.payments[id] || fail('Payment not found.'); need(!p.reversed, 'This payment is already reversed.'); const r = reverse(s, ev, p.journal, d, `Reversal of ${p.number}`); p.reversed = r.date; s.allocs = s.allocs.filter(a => a.src !== id); }

/* ---------- VAT return ---------- */
function vatLines(s, start, end) { const out = []; for (const j of s.journals) j.lines.forEach((l, i) => { if (l.vat && l.vat.tax >= start && l.vat.tax <= end) out.push({ j, l, key: `${j.no}.${i}` }); }); return out; }
function vatReturn(s, start, end) {
  const lines = vatLines(s, start, end), b = { 1: 0, 2: 0, 3: 0, 4: 0, 5: 0, 6: 0, 7: 0, 8: 0, 9: 0 };
  for (const { l } of lines) { const v = l.vat, scope = v.code !== 'OS'; if (v.side === 'S') { b[1] += v.vat; if (scope) b[6] += v.net; } else { b[4] += v.vat; if (scope) b[7] += v.net; } }
  b[3] = b[1] + b[2]; b[5] = Math.abs(b[3] - b[4]); b[6] = Math.trunc(b[6] / 100) * 100; b[7] = Math.trunc(b[7] / 100) * 100;
  return { boxes: b, reclaim: b[3] < b[4], lines, count: lines.length };
}
const boxOf = (l, n) => { const v = l.vat; return n === 1 || n === 3 ? v.side === 'S' && v.vat !== 0 : n === 4 ? v.side === 'P' && v.vat !== 0 : n === 5 ? v.vat !== 0 : n === 6 ? v.side === 'S' && v.code !== 'OS' : n === 7 ? v.side === 'P' && v.code !== 'OS' : false; };
function vatBlocks(s, start, end) {
  const out = []; if (!s.company.vatRegistered) out.push('The company is not VAT registered.');
  for (const k in VAT_FLAGS) if (s.company.vatSetup?.[k]) out.push(`${VAT_FLAGS[k]} is not supported yet.`);
  if (vatLines(s, start, end).some(({ l }) => l.vat.side === 'S' && l.vat.code === 'EX' && l.vat.net)) out.push('This period has exempt sales. Partial exemption is not supported yet.');
  return out;
}

/* ---------- company settings ---------- */
function cleanCompany(p, old = {}) {
  const c = { ...old, name: text(p.name, 'Company name', 120), address: text(p.address, 'Address', 500, false), email: text(p.email, 'Email', 120, false), vatRegistered: !!p.vatRegistered, vatNumber: text(p.vatNumber, 'VAT number', 20, false).toUpperCase().replace(/\s/g, ''), yearStart: p.yearStart || '04-01', vatSetup: {} };
  need(isDate('2024-' + c.yearStart) && c.yearStart !== '02-29', 'Financial year start is not valid.');
  if (c.vatRegistered) need(/^(GB)?(\d{9}|\d{12})$/.test(c.vatNumber), 'Enter a UK VAT number: 9 or 12 digits, with or without GB.');
  for (const k in VAT_FLAGS) c.vatSetup[k] = !!p.vatSetup?.[k];
  return c;
}
const nextBankCode = s => { for (let n = 1201; n < 1300; n++) { const c = String(n); if (!Object.values(s.accounts).some(a => a.code === c)) return c; } fail('No bank account codes are left.'); };

/* ---------- commands: [lowest role, function] ---------- */
const COMMANDS = {
  'company.create': [0, (s, ev, p) => {
    need(!s.company, 'This company already exists.'); s.company = { ...cleanCompany(p), lockDate: null }; s.members[ev.by] = 'owner';
    for (const [code, name, type, sysKey, bank] of CHART) s.accounts['a' + code] = { id: 'a' + code, code, name, type, sys: sysKey || null, bank: !!bank, active: true };
  }],
  'company.update': [3, (s, ev, p) => {
    const c = cleanCompany(p, s.company);
    if (s.company.vatRegistered && !c.vatRegistered) need(!s.journals.some(j => j.lines.some(l => l.vat)), 'VAT transactions exist, so VAT registration cannot be switched off.');
    s.company = c;
  }],
  'member.set': [3, (s, ev, p) => {
    need(p.user && (p.role === null || ROLES[p.role]), 'Choose a role.');
    if (s.members[p.user] === 'owner' && p.role !== 'owner') need(Object.values(s.members).filter(r => r === 'owner').length > 1, 'A company must keep at least one owner.');
    if (p.role === null) delete s.members[p.user]; else s.members[p.user] = p.role;
  }],
  'account.add': [2, (s, ev, p) => {
    const code = text(p.code, 'Code', 8); need(/^\d{4,8}$/.test(code), 'Code must be 4 to 8 digits.'); need(!Object.values(s.accounts).some(a => a.code === code), `Code ${code} is already used.`); need(TYPES[p.type], 'Choose a type.');
    s.accounts[ev.id] = { id: ev.id, code, name: text(p.name, 'Name', 80), type: p.type, sys: null, bank: false, active: true };
  }],
  'account.update': [2, (s, ev, p) => { const a = acc(s, p.id); a.name = text(p.name, 'Name', 80); need(p.active || !a.sys, 'This account is needed by the system and must stay active.'); a.active = !!p.active; }],
  'lock.set': [2, (s, ev, p) => {
    if (p.date) date(p.date, 'Lock date');
    const last = Object.values(s.periods).filter(x => x.status === 'approved').map(x => x.end).sort().pop();
    need(!last || (p.date && p.date >= last), `The lock date cannot be earlier than ${ukDate(last)}, the end of the last approved VAT return.`); s.company.lockDate = p.date || null;
  }],
  'journal.post': [2, (s, ev, p) => {
    for (const l of p.lines) { const a = acc(s, l.acc); need(!['debtors', 'creditors'].includes(a.sys), `Use an invoice, bill or payment to change ${a.name}.`); need(a.active, `${a.name} is inactive.`); }
    post(s, ev, { date: p.date, source: p.opening ? 'opening' : 'manual', desc: text(p.desc, 'Description', 200), lines: p.lines.map(l => ({ acc: l.acc, dr: l.dr, cr: l.cr, memo: text(l.memo, 'Line note', 200, false) })) });
  }],
  'opening.post': [2, (s, ev, p) => {
    let diff = 0; const lines = p.lines.filter(l => l.dr || l.cr).map(l => { const a = acc(s, l.acc); need(!['debtors', 'creditors', 'opening'].includes(a.sys), a.sys === 'opening' ? 'The opening balances account is filled in for you.' : `Enter unpaid invoices and bills one by one for ${a.name}.`); diff += (l.dr || 0) - (l.cr || 0); return { acc: l.acc, dr: l.dr, cr: l.cr, memo: 'Opening balance' }; });
    need(lines.length, 'Enter at least one balance.'); if (diff) lines.push({ acc: sys(s, 'opening'), ...side(diff, false), memo: 'Opening balance' });
    post(s, ev, { date: p.date, source: 'opening', desc: 'Opening balances', lines });
  }],
  'journal.reverse': [2, (s, ev, p) => { const j = s.journals[p.no - 1]; need(j && ['manual', 'opening', 'bank'].includes(j.source), 'Void the document or reverse the payment instead.'); reverse(s, ev, p.no, p.date); }],
  'contact.save': [1, (s, ev, p) => {
    const id = p.id || ev.id, old = s.contacts[id]; need(!p.id || old, 'Contact not found.'); need(p.customer || p.supplier, 'Choose customer, supplier or both.');
    const terms = p.terms ?? 30; need(isInt(terms) && terms >= 0 && terms <= 365, 'Payment terms must be 0 to 365 days.');
    if (old) { const ds = Object.values(s.docs).filter(d => d.contact === id), ps = Object.values(s.payments).filter(x => x.contact === id); need(p.customer || !(ds.some(d => DOCS[d.type].side === 'S') || ps.some(x => x.dir === 'in')), 'This contact has sales, so it must stay a customer.'); need(p.supplier || !(ds.some(d => DOCS[d.type].side === 'P') || ps.some(x => x.dir === 'out')), 'This contact has purchases, so it must stay a supplier.'); }
    s.contacts[id] = { id, name: text(p.name, 'Name', 120), email: text(p.email, 'Email', 120, false), address: text(p.address, 'Address', 500, false), vatNumber: text(p.vatNumber, 'VAT number', 20, false), customer: !!p.customer, supplier: !!p.supplier, terms };
  }],
  'doc.save': [1, (s, ev, p) => { const id = p.id || ev.id, old = s.docs[id]; need(!p.id || old, 'Draft not found.'); need(!old || (old.status === 'draft' && old.type === p.type), 'An approved document cannot be edited.'); s.docs[id] = { ...cleanDoc(s, p), id, by: ev.by }; }],
  'doc.delete': [1, (s, ev, p) => { need(s.docs[p.id]?.status === 'draft', 'Only a draft can be deleted.'); delete s.docs[p.id]; }],
  'doc.approve': [1, (s, ev, p) => {
    const old = p.id ? s.docs[p.id] || fail('Draft not found.') : null; need(!old || old.status === 'draft', 'This document is already approved.');
    const d = { ...cleanDoc(s, p.doc || old), id: p.id || ev.id, by: ev.by }; d.number = nextNo(s, d.type, DOCS[d.type].prefix); d.status = 'approved'; s.docs[d.id] = d; d.journal = postDoc(s, ev, d).no;
  }],
  'doc.opening': [2, (s, ev, p) => {
    const D = DOCS[p.type]; need(D && p.type !== 'exp', 'Choose a document type.'); const c = s.contacts[p.contact] || fail('Choose a contact.'); need(D.side === 'S' ? c.customer : c.supplier, `${c.name} is not a ${D.side === 'S' ? 'customer' : 'supplier'}.`); date(p.date); amount(p.amount, 'Amount');
    const S = D.side === 'S', dueD = p.due ? date(p.due, 'Due date') : p.date; need(dueD >= p.date, 'The due date cannot be before the document date.'); const postDate = date(p.postDate || p.date, 'Opening date'); need(p.date <= postDate, 'The document date cannot be after the opening date.');
    const d = { id: ev.id, type: p.type, contact: p.contact, date: p.date, tax: p.date, due: dueD, ref: text(p.ref, 'Original number', 60), notes: '', bank: null, incl: false, vatAdj: 0, opening: true, postDate, status: 'approved', by: ev.by, number: nextNo(s, p.type, D.prefix), net: p.amount, vat: 0, total: p.amount, lines: [{ desc: 'Unpaid balance brought forward', qty: '1', price: p.amount, acc: sys(s, 'opening'), vat: 'OS', net: p.amount, vatAmt: 0 }] };
    s.docs[d.id] = d; const debitControl = S === (D.sign > 0);
    d.journal = post(s, ev, { date: postDate, source: p.type, sourceId: d.id, desc: `Opening ${D.name.toLowerCase()} ${d.ref} ${c.name}`, lines: [{ acc: sys(s, S ? 'debtors' : 'creditors'), ...side(p.amount, debitControl), contact: p.contact, memo: c.name }, { acc: sys(s, 'opening'), ...side(p.amount, !debitControl), contact: p.contact, memo: 'Opening balance' }] }).no;
  }],
  'doc.void': [2, (s, ev, p) => {
    const d = s.docs[p.id] || fail('Document not found.'); need(d.status === 'approved', 'Only an approved document can be voided.');
    need(!s.allocs.some(a => a.doc === d.id || a.src === d.id), 'Remove its payments and credits first, then void it.');
    const r = reverse(s, ev, d.journal, p.date, `Void ${d.number}`); d.status = 'void'; d.voidDate = r.date; d.voidReason = text(p.reason, 'Reason', 200);
  }],
  'pay.record': [1, (s, ev, p) => { pay(s, ev, p); }],
  'pay.reverse': [2, (s, ev, p) => { reversePay(s, ev, p.id, p.date); }],
  'alloc.add': [1, (s, ev, p) => { need(p.allocs?.length, 'Enter an amount to allocate.'); allocate(s, ev, p.srcType, p.src, p.allocs); }],
  'alloc.remove': [1, (s, ev, p) => { need(s.allocs.some(a => a.id === p.id), 'Allocation not found.'); s.allocs = s.allocs.filter(a => a.id !== p.id); }],
  'bank.add': [2, (s, ev, p) => { need(/^\d{0,4}$/.test(p.last4 || ''), 'Enter only the last four digits of the account number.'); const code = nextBankCode(s); s.accounts[ev.id] = { id: ev.id, code, name: text(p.name, 'Name', 80), type: 'asset', sys: null, bank: true, active: true, last4: p.last4 || '' }; }],
  'bank.import': [1, (s, ev, p) => {
    need(s.accounts[p.bank]?.bank, 'Choose a bank account.'); need(p.hash, 'File could not be read.'); need(!Object.values(s.imports).some(i => i.bank === p.bank && i.hash === p.hash), 'This file has already been imported into this account.');
    need(p.rows.length > 0, 'The file has no transactions.'); need(p.rows.length <= 1000, 'Import up to 1,000 rows at a time.');
    const key = r => `${r.date}|${r.amt}|${r.desc.toLowerCase().replace(/\s+/g, ' ')}`, seen = new Set(Object.values(s.lines).filter(l => l.bank === p.bank).map(key));
    p.rows.forEach((r, i) => { const n = `Row ${r.row || i + 1}: `; need(isDate(r.date), n + 'the date is not valid.'); need(isInt(r.amt) && r.amt !== 0 && Math.abs(r.amt) <= MAX, n + 'the amount is not valid.');
      const l = { id: `${ev.id}.${i}`, bank: p.bank, imp: ev.id, date: r.date, desc: text(r.desc, n + 'description', 300), amt: r.amt, status: 'review', match: null }; l.dup = seen.has(key(l)); seen.add(key(l)); s.lines[l.id] = l; });
    s.imports[ev.id] = { id: ev.id, bank: p.bank, file: text(p.file, 'File name', 200), hash: p.hash, count: p.rows.length, by: ev.by, at: ev.at };
  }],
  'bank.match': [1, (s, ev, p) => { const l = reviewLine(s, p.line); need(bankCandidates(s, l).some(c => c.no === p.journal), 'That entry no longer matches this bank line.'); done(l, { journal: p.journal, created: false }); }],
  'bank.pay': [1, (s, ev, p) => {
    const l = reviewLine(s, p.line); need(p.allocs?.length, 'Choose an invoice or bill.'); const d = s.docs[p.allocs[0].doc] || fail('Document not found.');
    const r = pay(s, ev, { dir: l.amt > 0 ? 'in' : 'out', contact: d.contact, date: l.date, amount: Math.abs(l.amt), bank: l.bank, ref: l.desc.slice(0, 100), allocs: p.allocs }); done(l, { journal: r.journal, created: true, pay: r.id });
  }],
  'bank.code': [1, (s, ev, p) => {
    const l = reviewLine(s, p.line), a = acc(s, p.acc), v = VAT[p.vat] || fail('Choose a VAT rate.'); need(!['debtors', 'creditors'].includes(a.sys), 'Match this line to an invoice or bill instead.'); need(a.id !== l.bank, 'Choose a different account.'); need(a.active, `${a.name} is inactive.`);
    const canVat = PL_TYPES.has(a.type) || (['fixed', 'asset'].includes(a.type) && !a.bank && !a.sys); need(v.rate === 0 || canVat, `${a.name} cannot have VAT.`); need(p.vat === 'OS' || (s.company.vatRegistered && canVat), 'Use "Outside scope / no VAT" for this account.');
    const gross = Math.abs(l.amt), vat = divRound(BigInt(gross) * BigInt(v.rate), 10000 + v.rate), net = gross - vat, IN = l.amt > 0, S = a.type === 'income', sign = S === IN ? 1 : -1;
    const lines = [{ acc: l.bank, ...side(gross, IN), memo: l.desc }, { acc: a.id, ...side(net, !IN), memo: l.desc, vat: s.company.vatRegistered && canVat ? { code: p.vat, side: S ? 'S' : 'P', net: net * sign, vat: vat * sign, tax: l.date } : undefined }]; if (vat) lines.push({ acc: sys(s, 'vat'), ...side(vat, !IN), memo: 'VAT' });
    done(l, { journal: post(s, ev, { date: l.date, source: 'bank', sourceId: l.id, desc: text(p.desc || l.desc, 'Description', 300), lines }).no, created: true });
  }],
  'bank.undo': [1, (s, ev, p) => { const l = s.lines[p.line]; need(l && l.status === 'matched', 'This line is not matched.'); const m = l.match; l.match = null; l.status = 'review'; if (m.created) m.pay ? reversePay(s, ev, m.pay) : reverse(s, ev, m.journal); }],
  'bank.exclude': [1, (s, ev, p) => { const l = reviewLine(s, p.line); l.status = 'excluded'; }],
  'bank.restore': [1, (s, ev, p) => { const l = s.lines[p.line]; need(l?.status === 'excluded', 'This line is not excluded.'); l.status = 'review'; }],
  'vat.period': [1, (s, ev, p) => { date(p.start, 'Start'); date(p.end, 'End'); need(p.start <= p.end, 'The period must end after it starts.'); need(daysBetween(p.start, p.end) <= 366, 'A VAT period cannot be longer than a year.'); need(!Object.values(s.periods).some(x => x.start <= p.end && x.end >= p.start), 'This overlaps another VAT period.'); s.periods[ev.id] = { id: ev.id, start: p.start, end: p.end, status: 'open' }; }],
  'vat.remove': [2, (s, ev, p) => { need(s.periods[p.id]?.status === 'open', 'Only an open period can be removed.'); delete s.periods[p.id]; }],
  'vat.prepare': [1, (s, ev, p) => { const x = s.periods[p.id]; need(x && x.status !== 'approved', 'This return is already approved.'); const b = vatBlocks(s, x.start, x.end); need(!b.length, b.join(' ')); const r = vatReturn(s, x.start, x.end); Object.assign(x, { status: 'review', boxes: r.boxes, reclaim: r.reclaim, keys: r.lines.map(l => l.key), preparedBy: ev.by, preparedAt: ev.at }); }],
  'vat.reopen': [1, (s, ev, p) => { const x = s.periods[p.id]; need(x?.status === 'review', 'This return is not in review.'); s.periods[p.id] = { id: x.id, start: x.start, end: x.end, status: 'open' }; }],
  'vat.approve': [2, (s, ev, p) => {
    const x = s.periods[p.id]; need(x?.status === 'review', 'Prepare the return first.'); need(x.preparedBy !== ev.by, 'A different person must approve this return.');
    need(!Object.values(s.periods).some(y => y.end < x.start && y.status !== 'approved'), 'Approve the earlier VAT period first.'); const b = vatBlocks(s, x.start, x.end); need(!b.length, b.join(' '));
    const r = vatReturn(s, x.start, x.end); need(JSON.stringify(r.boxes) === JSON.stringify(x.boxes) && r.lines.map(l => l.key).join() === x.keys.join(), 'Transactions changed after this return was prepared. Prepare it again.');
    Object.assign(x, { status: 'approved', approvedBy: ev.by, approvedAt: ev.at }); if (!s.company.lockDate || s.company.lockDate < x.end) s.company.lockDate = x.end;
  }],
};
const done = (l, m) => { l.status = 'matched'; l.match = m; };
const reviewLine = (s, id) => { const l = s.lines[id]; need(l && l.status === 'review', 'This bank line has already been dealt with.'); return l; };
/* Existing entries that a bank line could be: same account, same amount, not matched or reversed. */
function bankCandidates(s, l) {
  const taken = new Set(Object.values(s.lines).filter(x => x.match && x.bank === l.bank).map(x => x.match.journal));
  return s.journals.filter(j => !j.reversedBy && !j.reverses && !taken.has(j.no) && j.lines.reduce((a, x) => a + (x.acc === l.bank ? x.dr - x.cr : 0), 0) === l.amt)
    .sort((a, b) => Math.abs(daysBetween(a.date, l.date)) - Math.abs(daysBetween(b.date, l.date)));
}
function docCandidates(s, l) { const type = l.amt > 0 ? 'inv' : 'bill', amt = Math.abs(l.amt); return Object.values(s.docs).filter(d => d.type === type && due(s, d) > 0).map(d => ({ d, due: due(s, d), exact: due(s, d) === amt })).sort((a, b) => b.exact - a.exact || Math.abs(daysBetween(a.d.date, l.date)) - Math.abs(daysBetween(b.d.date, l.date))); }

/* ---------- running events ---------- */
function role(s, user) { return s.members[user] || null; }
function can(s, user, type) { const r = role(s, user); return !!r && r !== 'readonly' && LEVEL[r] >= COMMANDS[type][0]; }
function applyTo(s, ev) {
  const c = COMMANDS[ev.type] || fail('Unknown action.'); need(ev.id && ev.by && ev.at, 'The action is incomplete.');
  if (s.seen[ev.id]) return s; // the same action sent twice counts once
  if (ev.type !== 'company.create') { need(s.company, 'Company not found.'); need(can(s, ev.by, ev.type), role(s, ev.by) ? `Your role (${ROLES[role(s, ev.by)]}) cannot do this.` : 'You do not have access to this company.'); }
  c[1](s, ev, structuredClone(ev.p || {})); s.seen[ev.id] = 1; if (ev.seq) s.last = ev.seq; return s;
}
const run = (s, ev) => applyTo(structuredClone(s), ev);
/* Rebuild from saved events. A bad event is reported and skipped, never half applied. */
function replay(events, from) {
  const skip = new Map();
  for (;;) {
    const s = from ? structuredClone(from) : empty(); let bad = null;
    for (const ev of events) {
      if (ev.seq <= s.last) continue;
      if (!skip.has(ev.seq)) { try { applyTo(s, ev); } catch (e) { skip.set(ev.seq, { seq: ev.seq, type: ev.type, message: e.message }); bad = ev; break; } }
      else s.problems.push(skip.get(ev.seq));
      s.last = ev.seq;
    }
    if (!bad) return s;
  }
}

/* ---------- reports ---------- */
function balances(s, from, to) { const b = {}; for (const id in s.accounts) b[id] = 0; for (const j of s.journals) if ((!from || j.date >= from) && (!to || j.date <= to)) for (const l of j.lines) b[l.acc] += l.dr - l.cr; return b; }
const sorted = s => Object.values(s.accounts).sort((a, b) => a.code < b.code ? -1 : 1);
function trialBalance(s, to) { const b = balances(s, null, to), rows = sorted(s).filter(a => b[a.id]).map(a => ({ a, dr: Math.max(b[a.id], 0), cr: Math.max(-b[a.id], 0) })); return { rows, dr: rows.reduce((x, r) => x + r.dr, 0), cr: rows.reduce((x, r) => x + r.cr, 0) }; }
function profitLoss(s, from, to) {
  const b = balances(s, from, to), grp = (t, sg) => { const rows = sorted(s).filter(a => a.type === t && b[a.id]).map(a => ({ a, amt: b[a.id] * sg })); return { rows, total: rows.reduce((x, r) => x + r.amt, 0) }; };
  const income = grp('income', -1), direct = grp('direct', 1), expense = grp('expense', 1); return { income, direct, expense, gross: income.total - direct.total, profit: income.total - direct.total - expense.total };
}
function yearStart(s, d) { const y = +d.slice(0, 4), x = `${y}-${s.company.yearStart}`; return x <= d ? x : `${y - 1}-${s.company.yearStart}`; }
function balanceSheet(s, to) {
  const b = balances(s, null, to), grp = (t, sg) => { const rows = sorted(s).filter(a => a.type === t && b[a.id]).map(a => ({ a, amt: b[a.id] * sg })); return { rows, total: rows.reduce((x, r) => x + r.amt, 0) }; };
  const ys = yearStart(s, to), fixed = grp('fixed', 1), asset = grp('asset', 1), liability = grp('liability', -1), equity = grp('equity', -1), thisYear = profitLoss(s, ys, to).profit, earlier = profitLoss(s, null, addDays(ys, -1)).profit;
  const net = fixed.total + asset.total - liability.total, capital = equity.total + thisYear + earlier; return { fixed, asset, liability, equity, thisYear, earlier, net, capital, yearStart: ys, balanced: net === capital };
}
function history(s, id, from, to) { let bal = 0; const rows = []; const js = s.journals.slice().sort((a, b) => a.date < b.date ? -1 : a.date > b.date ? 1 : a.no - b.no); let open = 0; for (const j of js) for (const l of j.lines) if (l.acc === id) { if (from && j.date < from) { open += l.dr - l.cr; bal = open; } else if (!to || j.date <= to) { bal += l.dr - l.cr; rows.push({ j, l, bal }); } } return { open, rows, close: bal }; }
const BUCKETS = ['Not due', '1-30 days', '31-60 days', '61-90 days', 'Over 90 days'];
function aged(s, sd, to) {
  const by = {}, add = (c, i, n) => { if (!n) return; by[c] = by[c] || [0, 0, 0, 0, 0, 0]; by[c][i] += n; by[c][5] += n; }, at = x => x <= to;
  for (const d of Object.values(s.docs)) { if (DOCS[d.type].side !== sd || d.type === 'exp' || d.status === 'draft' || !at(d.postDate || d.date) || (d.status === 'void' && at(d.voidDate))) continue;
    const al = s.allocs.filter(a => (a.doc === d.id || a.src === d.id) && at(effective(s, a))).reduce((x, a) => x + a.amt, 0), left = d.total - al, late = daysBetween(d.due, to);
    if (isTarget(d)) add(d.contact, late <= 0 ? 0 : late <= 30 ? 1 : late <= 60 ? 2 : late <= 90 ? 3 : 4, left); else add(d.contact, 0, -left); }
  for (const p of Object.values(s.payments)) { if ((p.dir === 'in') !== (sd === 'S') || !at(p.date) || (p.reversed && at(p.reversed))) continue; add(p.contact, 0, -(p.amount - s.allocs.filter(a => a.src === p.id && at(effective(s, a))).reduce((x, a) => x + a.amt, 0))); }
  const rows = Object.entries(by).filter(([, v]) => v.some(x => x)).map(([c, v]) => ({ contact: s.contacts[c], v })).sort((a, b) => a.contact.name.localeCompare(b.contact.name));
  return { rows, total: rows.reduce((t, r) => t.map((x, i) => x + r.v[i]), [0, 0, 0, 0, 0, 0]) };
}
const effective = (s, a) => { const d = s.docs[a.doc], x = d.postDate || d.date; return a.date > x ? a.date : x; };
const contactBalance = (s, id, sd) => { let t = 0; for (const d of Object.values(s.docs)) if (d.contact === id && DOCS[d.type].side === sd) t += isTarget(d) ? due(s, d) : -due(s, d); for (const p of Object.values(s.payments)) if (p.contact === id && (p.dir === 'in') === (sd === 'S')) t -= spare(s, p); return t; };
/* Checks that must always pass. */
function checks(s) {
  const far = '2099-12-31', b = balances(s), tb = trialBalance(s, far), out = [], add = (name, ok, detail) => out.push({ name, ok, detail });
  add('Every journal balances', s.journals.every(j => j.lines.reduce((x, l) => x + l.dr - l.cr, 0) === 0), `${s.journals.length} journals checked`);
  add('Trial balance agrees', tb.dr === tb.cr, `Debits £${fmt(tb.dr)}, credits £${fmt(tb.cr)}`);
  const d = aged(s, 'S', far).total[5], c = aged(s, 'P', far).total[5];
  add('Trade debtors match unpaid sales', b[sys(s, 'debtors')] === d, `Ledger £${fmt(b[sys(s, 'debtors')])}, documents £${fmt(d)}`);
  add('Trade creditors match unpaid purchases', -b[sys(s, 'creditors')] === c, `Ledger £${fmt(-b[sys(s, 'creditors')] || 0)}, documents £${fmt(c)}`);
  const bs = balanceSheet(s, far); add('Balance sheet balances', bs.balanced, `Net assets £${fmt(bs.net)}, capital £${fmt(bs.capital)}`);
  add('No document is over-allocated', Object.values(s.docs).every(x => due(s, x) >= 0) && Object.values(s.payments).every(p => spare(s, p) >= 0), `${s.allocs.length} allocations checked`);
  add('Approved VAT returns are unchanged', Object.values(s.periods).filter(p => p.status === 'approved').every(p => JSON.stringify(vatReturn(s, p.start, p.end).boxes) === JSON.stringify(p.boxes)), `${Object.values(s.periods).filter(p => p.status === 'approved').length} approved returns checked`);
  add('Every saved action was read correctly', !s.problems.length, s.problems.length ? s.problems.map(p => `Action ${p.seq}: ${p.message}`).join(' ') : `${s.last} actions read`);
  return out;
}

/* ---------- bank CSV ---------- */
function parseCSV(t) { t = t.replace(/^\uFEFF/, ''); const first = t.split(/\r?\n/, 1)[0], sep = [',', ';', '\t'].sort((a, b) => first.split(b).length - first.split(a).length)[0], rows = []; let row = [], f = '', q = false, i = 0;
  for (; i < t.length; i++) { const c = t[i]; if (q) { if (c === '"') { if (t[i + 1] === '"') { f += '"'; i++; } else q = false; } else f += c; } else if (c === '"' && !f) q = true; else if (c === sep) { row.push(f.trim()); f = ''; } else if (c === '\n') { row.push(f.trim()); rows.push(row); row = []; f = ''; } else if (c !== '\r') f += c; }
  need(!q, 'The file has an unclosed quotation mark.'); if (f || row.length) { row.push(f.trim()); rows.push(row); } return rows.filter(r => r.some(Boolean)); }
const MONTHS = ['jan', 'feb', 'mar', 'apr', 'may', 'jun', 'jul', 'aug', 'sep', 'oct', 'nov', 'dec'];
function parseUKDate(v) { v = String(v || '').trim(); let m = /^(\d{4})-(\d\d)-(\d\d)/.exec(v), d; if (m) d = m.slice(1).join('-'); else if ((m = /^(\d{1,2})[\/.\- ](\d{1,2}|[A-Za-z]{3,9})[\/.\- ](\d{4}|\d{2})$/.exec(v))) { const mo = isNaN(m[2]) ? MONTHS.indexOf(m[2].slice(0, 3).toLowerCase()) + 1 : +m[2]; d = `${m[3].length === 2 ? '20' + m[3] : m[3]}-${String(mo).padStart(2, '0')}-${m[1].padStart(2, '0')}`; } return d && isDate(d) ? d : null; }
function guessColumns(h) { const f = (...w) => h.findIndex(x => w.some(k => x.toLowerCase().includes(k))); const inn = f('money in', 'paid in', 'credit'), out = f('money out', 'paid out', 'debit'); const amt = f('amount', 'value'); return { date: f('date'), desc: f('description', 'details', 'narrative', 'transaction desc', 'reference', 'payee', 'name'), amount: inn >= 0 && out >= 0 ? -1 : amt, in: inn >= 0 && out >= 0 ? inn : -1, out: inn >= 0 && out >= 0 ? out : -1 }; }
function mapRows(rows, c) { const ok = [], errors = []; rows.forEach((r, i) => { const row = i + 2, d = parseUKDate(r[c.date]), desc = r[c.desc]; let amt = null; if (c.amount >= 0) amt = parseMoney(r[c.amount]); else { const a = r[c.in] ? parseMoney(r[c.in]) : 0, b = r[c.out] ? parseMoney(r[c.out]) : 0; amt = a === null || b === null || (a && b) ? null : Math.abs(a) - Math.abs(b); } if (!d) errors.push(`Row ${row}: "${r[c.date] ?? ''}" is not a UK date.`); else if (!desc) errors.push(`Row ${row}: the description is empty.`); else if (!amt) errors.push(`Row ${row}: the amount is missing or not valid.`); else ok.push({ row, date: d, desc, amt }); }); return { rows: ok, errors }; }

/* ---------- the test company from the build plan ---------- */
function testCompany(by, at, uid, year) {
  const y = year || +at.slice(0, 4), id = () => uid(), c = id(), sp = id(), bill = id(), inv = id(), E = (type, p, i) => ({ id: i || id(), type, by, at, p });
  return [E('company.create', { name: 'Test Company Ltd', address: '1 Example Street\nLondon\nEC1A 1AA', vatRegistered: true, vatNumber: 'GB123456789', yearStart: '01-01' }),
    E('contact.save', { name: 'Example Customer Ltd', customer: true, supplier: false, terms: 30, address: '2 Sample Road\nLeeds\nLS1 1AA' }, c), E('contact.save', { name: 'Example Supplier Ltd', customer: false, supplier: true, terms: 30 }, sp),
    E('doc.approve', { doc: { type: 'inv', contact: c, date: `${y}-01-05`, due: `${y}-02-04`, lines: [{ desc: 'Consulting', qty: '1', price: 10000, acc: 'a4000', vat: 'S20' }] } }, inv), E('pay.record', { dir: 'in', contact: c, date: `${y}-01-12`, amount: 12000, bank: 'a1200', allocs: [{ doc: inv, amt: 12000 }] }),
    E('doc.approve', { doc: { type: 'bill', contact: sp, date: `${y}-01-15`, due: `${y}-02-14`, ref: 'S-1001', lines: [{ desc: 'Office supplies', qty: '1', price: 5000, acc: 'a7500', vat: 'S20' }] } }, bill), E('pay.record', { dir: 'out', contact: sp, date: `${y}-01-20`, amount: 6000, bank: 'a1200', allocs: [{ doc: bill, amt: 6000 }] }),
    E('doc.approve', { doc: { type: 'exp', bank: 'a1200', date: `${y}-01-22`, incl: true, lines: [{ desc: 'Train tickets and parking', qty: '1', price: 2400, acc: 'a7400', vat: 'S20' }] } }), E('vat.period', { start: `${y}-01-01`, end: `${y}-03-31` })];
}
const api = { RuleError, TYPES, DEBIT_TYPES, PL_TYPES, VAT, VAT_FLAGS, DOCS, ROLES, BUCKETS, COMMANDS, empty, run, replay, can, role, totals, due, spare, docState, isTarget, allocated, used, vatReturn, vatBlocks, vatLines, boxOf, bankCandidates, docCandidates, balances, trialBalance, profitLoss, balanceSheet, history, aged, contactBalance, checks, yearStart, sorted, isDate, isOpen, addDays, daysBetween, endOfMonth, ukDate, parseMoney, fmt, parseCSV, parseUKDate, guessColumns, mapRows, testCompany };
if (typeof module !== 'undefined' && module.exports) module.exports = api; else root.Books = api;
})(typeof globalThis !== 'undefined' ? globalThis : this);
