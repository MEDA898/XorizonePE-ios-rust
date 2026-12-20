import { PGlite } from '@electric-sql/pglite'
import fs from 'node:fs'
const db = new PGlite()
async function run(sql, name) {
  try { await db.exec(sql); console.log("PASS",name) }
  catch(e) { console.error("FAILED",name,e.message,e.where,e.detail,e.position); process.exit(1) }
}
await run(`
create role anon;
create role authenticated;
create role service_role;
create schema auth;
create table auth.users(id uuid primary key,email text,email_confirmed_at timestamptz);
create function auth.uid() returns uuid language sql stable as $$
 select nullif(current_setting('request.jwt.claim.sub',true),'')::uuid
$$;
create function auth.jwt() returns jsonb language sql stable as $$
 select nullif(current_setting('request.jwt.claims',true),'')::jsonb
$$;
create publication supabase_realtime;`,'synthetic auth and publication')
const test=(name)=>run(fs.readFileSync('supabase/tests/global_chat_'+name+'.sql','utf8'),name)
for (const file of fs.readdirSync('supabase/migrations').sort()){
 await run(fs.readFileSync('supabase/migrations/'+file,'utf8'),file)
 if(file.includes('001_')) await test('cutover_pre_fixture')
}
await test('cutover_smoke')
await test('feed_revision_smoke')
await test('controls_smoke')
await test('moderation_smoke')
await test('tester_badge_smoke')
await test('owner_prefix_smoke')
await test('bubble_style_smoke')
await test('feed_pages_smoke')
await test('social_smoke')
await test('owner_decorations_smoke')
await db.close()
