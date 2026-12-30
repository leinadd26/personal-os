// Prüft supabase/migrations/20261230_personal_os_pc_v1.sql gegen eine echte, lokale Datenbank.
//   PG_URL=postgres://… node --test supabase/tests/pc_control.test.mjs
// Nie gegen das produktive Projekt richten: Der Test legt Konten an und räumt sie wieder weg.
import test, { before, after, beforeEach } from 'node:test'
import assert from 'node:assert/strict'
import { randomUUID as id } from 'node:crypto'
import { readFileSync } from 'node:fs'
import pg from 'pg'

const url = new URL(process.env.PG_URL)
assert.ok(['localhost', '127.0.0.1'].includes(url.hostname), 'Nur lokal')
const pool = new pg.Pool({ connectionString: process.env.PG_URL, max: 12 })
const sql = name => readFileSync(new URL(`../${name}/20261230_personal_os_pc_v1.sql`, import.meta.url), 'utf8')
const admin = (text, values) => pool.query(text, values)

const owner = id(), stranger = id()
const phone = { user: owner, session: id() }, pcLogin = { user: owner, session: id() }, other = { user: stranger, session: id() }

/** Ein Aufruf mit den Rechten einer angemeldeten App. */
async function as(login, text, values = []) {
  const client = await pool.connect()
  try {
    await client.query('begin')
    await client.query(`select set_config('request.jwt.claims', $1, true)`, [login ? JSON.stringify({ sub: login.user, role: 'authenticated', session_id: login.session }) : '{}'])
    await client.query(`set local role ${login ? 'authenticated' : 'anon'}`)
    const result = await client.query(text, values)
    await client.query('commit')
    return result.rows
  } catch (error) {
    await client.query('rollback')
    throw error
  } finally { client.release() }
}
const call = async (login, name, ...values) => (await as(login, `select public.${name}(${values.map((_, i) => `$${i + 1}`)}) as r`, values))[0].r
const denied = promise => assert.rejects(promise, error => error.code === '42501')

const layout = { monitors: [{ name: 'Hauptmonitor', isMain: true, x: 0, y: 0, width: 1, height: 0.625, windows: [{ app: 'Google Chrome', x: 0, y: 0, width: 1, height: 1 }] }] }
let pc, no
const report = (state = 'ready', workspace = null, session = null, login = pcLogin) => call(login, 'pc_report', pc, ++no, state, workspace, session, false, session !== null)
const finish = (request, status, reason, arranged, total, workspace, session) => call(pcLogin, 'pc_finish', pc, request, status, reason, arranged, total, ++no, 'ready', workspace, session, false, session !== null)
const now = () => Date.now() / 1000 + drift
const send = (kind, workspace, { request = id(), revision = 1, session = null, login = phone, at = now() } = {}) => call(login, 'pc_send', request, pc, kind, workspace, workspace ? revision : null, session, at)
const overview = async (login = phone) => (await call(login, 'pc_overview')).pcs.find(p => p.id === pc)
let drift = 0

before(async () => {
  for (const [user, mail] of [[owner, 'owner@example.test'], [stranger, 'stranger@example.test']])
    await admin(`insert into auth.users(id,email,email_confirmed_at,is_anonymous) values($1,$2,now(),false)`, [user, mail])
  for (const login of [phone, pcLogin, other]) await admin(`insert into auth.sessions(id,user_id) values($1,$2)`, [login.session, login.user])
  await admin(`insert into personal_private.owner_email(email) values('owner@example.test') on conflict(singleton) do update set email=excluded.email`)
  drift = Number((await admin('select extract(epoch from clock_timestamp()) as t')).rows[0].t) - Date.now() / 1000
  for (const [key, archived] of [['a', false], ['b', false], ['old', true]])
    await as(phone, `insert into public.workspaces(record_key,payload) values($1,$2)`, [key, { version: 1, position: 0, isArchived: archived, workspace: { id: key, name: key, symbol: 'display' } }])
})
beforeEach(async () => {
  pc = id(); no = 0
  await call(pcLogin, 'pc_connect', pc, 'Schreibtisch')
  for (const workspace of ['a', 'b', 'old']) await call(pcLogin, 'pc_share', pc, workspace, 1, layout)
  await report()
})
after(async () => {
  await admin('delete from auth.users where id = any($1)', [[owner, stranger]])
  await pool.end()
})

test('Zweimal ausführen ändert nichts und verliert nichts', async () => {
  await admin(sql('migrations'))
  assert.equal((await overview()).previews.length, 3)
})

test('Ohne Anmeldung, mit fremdem Konto und mit beendeter Anmeldung ist alles zu', async () => {
  for (const login of [null, other, { user: owner, session: id() }]) {
    await denied(call(login, 'pc_overview'))
    await denied(call(login, 'pc_connect', id(), 'Fremd'))
    await denied(call(login, 'pc_claim', pc))
    await denied(send('start', 'a', { login }))
    await denied(call(login, 'pc_disconnect', pc))
  }
  for (const table of ['pc_devices', 'pc_previews', 'pc_commands']) {
    await denied(as(null, `select * from public.${table}`))
    assert.equal((await as(other, `select * from public.${table}`)).length, 0)
  }
})

test('Tabellen lassen sich nicht an den Funktionen vorbei beschreiben', async () => {
  await denied(as(phone, `insert into public.pc_commands(request_id,owner_id,device_id,kind,issuer_session,expected_session,expires_at) values(gen_random_uuid(),auth.uid(),$1,'end_keep',gen_random_uuid(),gen_random_uuid(),now()+interval '1 day')`, [pc]))
  await denied(as(phone, `update public.pc_devices set state='ready'`))
  await denied(as(phone, `delete from public.pc_previews`))
  await denied(as(phone, `select * from personal_private.pc_links`))
  await denied(as(phone, `select personal_private.pc_settle($1)`, [pc]))
})

test('Die Geräte-ID allein berechtigt nicht: nur die Anmeldung des PCs darf melden und bestätigen', async () => {
  const { request } = await send('start', 'a')
  await denied(call(phone, 'pc_claim', pc))
  await denied(report('ready', null, null, phone))
  await denied(call(phone, 'pc_share', pc, 'a', 2, layout))
  await denied(call(phone, 'pc_finish', pc, request, 'done', null, 1, 1, 99, 'ready', 'a', id(), false, true))
  assert.equal((await call(pcLogin, 'pc_claim', pc)).request, request)
})

test('Start A, Wechsel B, Ende', async () => {
  const session = id()
  assert.equal((await send('start', 'a')).status, 'open')
  const first = await call(pcLogin, 'pc_claim', pc)
  assert.deepEqual([first.kind, first.workspace, first.revision, first.session], ['start', 'a', 1, null])
  assert.equal((await overview()).workspace, null, 'Aktiv erst nach der Bestätigung')
  await finish(first.request, 'partial', null, 1, 2, 'a', session)
  let seen = await overview()
  assert.deepEqual([seen.workspace, seen.session, seen.command.status, seen.command.arranged, seen.command.total], ['a', session, 'partial', 1, 2])

  assert.equal((await send('start', 'b')).reason, 'outdated', 'Start gilt nur ohne laufende Sitzung')
  assert.equal((await send('switch', 'b', { session: id() })).reason, 'outdated')
  await send('switch', 'b', { session })
  await finish((await call(pcLogin, 'pc_claim', pc)).request, 'done', null, 2, 2, 'b', session)
  assert.equal((await overview()).workspace, 'b')

  await send('end_restore', null, { session })
  await finish((await call(pcLogin, 'pc_claim', pc)).request, 'done', null, 2, 2, null, null)
  seen = await overview()
  assert.deepEqual([seen.workspace, seen.session, seen.canRestore], [null, null, false])
})

test('Doppeltes Tippen und wiederholtes Senden legen nur eine Anfrage an', async () => {
  const request = id()
  const answers = await Promise.all([send('start', 'a', { request }), send('start', 'a', { request }), send('start', 'a'), send('start', 'a')])
  assert.equal(new Set(answers.map(a => a.request)).size, 1)
  assert.equal((await send('start', 'b')).reason, 'busy')
  assert.equal((await admin('select count(*)::int as n from public.pc_commands where device_id=$1', [pc])).rows[0].n, 1)
})

test('Genau einer übernimmt, danach nie wieder jemand', async () => {
  await send('start', 'a')
  const claims = await Promise.all(Array.from({ length: 10 }, () => call(pcLogin, 'pc_claim', pc)))
  assert.equal(claims.filter(Boolean).length, 1)
  assert.equal(await call(pcLogin, 'pc_claim', pc), null)
  // Absturz und Neustart: Das Ergebnis bleibt unklar, gestartet wird nichts mehr.
  await call(pcLogin, 'pc_connect', pc, 'Schreibtisch')
  assert.equal(await call(pcLogin, 'pc_claim', pc), null)
  assert.equal((await overview()).command.status, 'unclear')
})

test('Nach zehn Sekunden Serverzeit nimmt niemand mehr an', async () => {
  const { request } = await send('start', 'a')
  const row = (await admin('select extract(epoch from expires_at-created_at)::float as s from public.pc_commands where request_id=$1', [request])).rows[0]
  assert.ok(Math.abs(row.s - 10) < 0.1)
  await admin(`update public.pc_commands set expires_at=clock_timestamp() where request_id=$1`, [request])
  assert.equal(await call(pcLogin, 'pc_claim', pc), null)
  assert.equal((await call(phone, 'pc_command', request)).status, 'expired')
  // Der Platz ist wieder frei.
  assert.equal((await send('start', 'b')).status, 'open')
})

test('Eine Anfrage, die unterwegs hängen blieb, startet nichts mehr', async () => {
  const request = id()
  assert.equal((await send('start', 'a', { request, at: now() - 11 })).status, 'expired')
  assert.equal((await send('start', 'a', { at: null })).status, 'expired')
  assert.equal(await call(phone, 'pc_command', request), null)
})

test('Offline wartet nichts: Eine neue Verbindung verwirft, was offen war', async () => {
  const { request } = await send('start', 'a')
  await call(pcLogin, 'pc_connect', pc, 'Schreibtisch')
  assert.equal(await call(pcLogin, 'pc_claim', pc), null)
  assert.equal((await call(phone, 'pc_command', request)).status, 'cancelled')
})

test('Gesperrt, offline und ohne Lebenszeichen wird abgelehnt', async () => {
  await report('locked')
  assert.equal((await send('start', 'a')).reason, 'locked')
  await report('offline')
  assert.equal((await send('start', 'a')).reason, 'offline')
  await report('ready')
  await admin(`update personal_private.pc_links set seen_at=now()-interval '41 seconds' where device_id=$1`, [pc])
  assert.equal((await send('start', 'a')).reason, 'offline')
  const { age } = await overview()
  assert.ok(age > 40 && age < 60)
})

test('Ein Lebenszeichen ohne Änderung weckt niemanden', async () => {
  const at = async () => (await admin('select changed_at from public.pc_devices where device_id=$1', [pc])).rows[0].changed_at.toISOString()
  const first = await at()
  await report()
  assert.equal(await at(), first)
  await report('locked')
  assert.notEqual(await at(), first)
})

test('Eine überholte Meldung ändert nichts', async () => {
  const session = id()
  await call(pcLogin, 'pc_report', pc, 50, 'ready', 'a', session, false, true)
  await call(pcLogin, 'pc_report', pc, 49, 'ready', null, null, false, false)
  assert.equal((await overview()).workspace, 'a')
})

test('Archiviertes, Ungeteiltes und Veraltetes startet nicht', async () => {
  assert.equal((await send('start', 'old')).reason, 'archived')
  await call(pcLogin, 'pc_unshare', pc, 'b')
  assert.equal((await send('start', 'b')).reason, 'not_shared')
  await call(pcLogin, 'pc_share', pc, 'a', 2, layout)
  assert.equal((await send('start', 'a', { revision: 1 })).reason, 'outdated')
  assert.equal((await send('start', 'a', { revision: 2 })).status, 'open')
  await assert.rejects(send('format', 'a'), error => error.code === '22023')
})

test('Widerruf nimmt Status, Freigabe und Vorschauen zurück, die Bibliothek bleibt', async () => {
  const { request } = await send('start', 'a')
  await call(pcLogin, 'pc_disconnect', pc)
  assert.equal(await overview(), undefined)
  assert.equal((await send('start', 'a')).reason, 'not_connected')
  assert.equal((await call(phone, 'pc_command', request)).status, 'cancelled')
  await denied(call(pcLogin, 'pc_claim', pc))
  await denied(report())
  assert.equal((await admin('select count(*)::int as n from public.pc_previews where device_id=$1', [pc])).rows[0].n, 0)
  assert.equal((await as(phone, 'select record_key from public.workspaces')).length, 3)
  // Erneut anmelden legt keine Kopie an.
  await call(pcLogin, 'pc_connect', pc, 'Schreibtisch neu')
  assert.equal((await as(phone, 'select * from public.pc_devices where device_id=$1', [pc])).length, 1)
  assert.equal((await overview()).name, 'Schreibtisch neu')
})

test('Eine neue Anmeldung am PC löst die alte ab', async () => {
  const again = { user: owner, session: id() }
  await admin('insert into auth.sessions(id,user_id) values($1,$2)', [again.session, owner])
  await call(again, 'pc_connect', pc, 'Schreibtisch')
  await denied(report())
  await report('ready', null, null, again)
  // Abgemeldet, aber das Token gilt noch.
  await admin('delete from auth.sessions where id=$1', [again.session])
  await denied(report('ready', null, null, again))
})

test('Vorschauen tragen nur Monitore, Rechtecke und Programmnamen', async () => {
  const change = edit => { const copy = structuredClone(layout); edit(copy); return copy }
  const window = l => l.monitors[0].windows[0]
  for (const bad of [
    change(l => { window(l).title = 'Privat' }),
    change(l => { window(l).app = 'C:\\Users\\x\\app.exe' }),
    change(l => { window(l).app = 'https://example.com' }),
    change(l => { window(l).app = '/home/x' }),
    change(l => { window(l).app = 'x'.repeat(61) }),
    change(l => { window(l).x = '0' }),
    change(l => { delete window(l).app }),
    change(l => { l.monitors[0].id = 'DISPLAY#1' }),
    change(l => { delete l.monitors[0].isMain }),
    change(l => { l.path = 'x' }),
    change(l => { l.monitors = [] }),
    change(l => { l.monitors[0].windows = Array(41).fill(window(l)) }),
    [], null,
  ]) await assert.rejects(call(pcLogin, 'pc_share', pc, 'a', 2, JSON.stringify(bad)), error => ['23514', '23502'].includes(error.code), JSON.stringify(bad))
})

test('Der Weg zurück entfernt nur, was dazukam', async () => {
  const count = async () => (await admin(`select (select count(*)::int from pg_class where relname like 'pc\\_%' and relnamespace in ('public'::regnamespace,'personal_private'::regnamespace)) as t,
    (select count(*)::int from pg_proc where (proname like 'pc\\_%' or proname in ('is_layout','is_part','is_label')) and pronamespace in ('public'::regnamespace,'personal_private'::regnamespace)) as f`)).rows[0]
  await admin(sql('rollback'))
  assert.deepEqual(await count(), { t: 0, f: 0 })
  assert.equal((await as(phone, 'select record_key from public.workspaces')).length, 3)
  await admin(sql('rollback'))
  await admin(sql('migrations'))
  assert.equal((await call(phone, 'pc_overview')).pcs.length, 0)
})
