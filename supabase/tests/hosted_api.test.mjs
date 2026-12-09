import test from 'node:test';
import assert from 'node:assert/strict';
import { createHandler, recipeURL, scanImages, cleanPage, parseVision } from '../functions/smartbite-api/core.mjs';
const recipe = { uri: 'http://www.edamam.com/ontologies/edamam.owl#recipe_0123456789abcdef0123456789abcdef', label: 'Soup', ingredientLines: ['1 tomato'] };
const values = { SUPABASE_URL: 'https://project.supabase.co', SUPABASE_ANON_KEY: 'public-key', EDAMAM_APP_ID: 'private-id', EDAMAM_APP_KEY: 'private-key', OPENAI_API_KEY: 'private-openai-key' };
const req = (body, token = 'header.payload.signature') => new Request('https://project.supabase.co/functions/v1/smartbite-api', {
 method: 'POST', headers: { 'Content-Type': 'application/json', Authorization: `Bearer ${token}` }, body: JSON.stringify(body)
});
function setup({ auth = 200, allowed = true, quotaStatus = 200, upstream = { hits: [{ recipe }] }, upstreamStatus = 200, missing, throwUpstream } = {}) {
 const calls = [];
 const handler = createHandler({ env: key => key === missing ? undefined : values[key], fetcher: async (url, options) => {
  calls.push({ url: String(url), options });
  if (String(url).endsWith('/auth/v1/user')) return Response.json({ id: 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa', role: 'authenticated' }, { status: auth });
  if (String(url).includes('/rpc/')) return Response.json(allowed, { status: quotaStatus });
  if (throwUpstream) throw throwUpstream;
  return Response.json(upstream, { status: upstreamStatus });
 }});
 return { handler, calls };
}
test('rejects API keys and malformed bearer tokens before any network call', async () => {
 const { handler, calls } = setup();
 assert.equal((await handler(req({ operation: 'scan', images: ['/9j/AA=='] }, 'sb_publishable_key'))).status, 401);
 assert.equal(calls.length, 0);
});
test('invalid user session cannot call a paid provider', async () => {
 const { handler, calls } = setup({ auth: 401 });
 assert.equal((await handler(req({ operation: 'recipes', url: 'https://api.edamam.com/api/recipes/v2?q=rice' }))).status, 401);
 assert.equal(calls.length, 1);
});
test('rejects SSRF, embedded credentials, custom ports, and unapproved paths/parameters', () => {
 for (const url of ['http://api.edamam.com/api/recipes/v2', 'https://evil.com/api/recipes/v2', 'https://api.edamam.com:444/api/recipes/v2', 'https://user:pass@api.edamam.com/api/recipes/v2', 'https://api.edamam.com/api/recipes/v2/../../secret', 'https://api.edamam.com/api/recipes/v2?app_key=evil', 'https://api.edamam.com/api/recipes/v2?callback=evil']) assert.throws(() => recipeURL(url));
 assert.equal(recipeURL('https://api.edamam.com/api/recipes/v2?q=rice&health=vegan').searchParams.get('q'), 'rice');
});
test('enforces image count, JPEG base64, and per-image size', () => {
 for (const images of [[], Array(4).fill('/9j/AA=='), ['https://private/image'], ['not-base64'], ['/9j/' + 'A'.repeat(1_400_000)]]) assert.throws(() => scanImages(images));
 assert.equal(scanImages(['/9j/AA==']).length, 1);
});
test('request body size bound is enforced even without content-length', async () => {
 const { handler, calls } = setup();
 assert.equal((await handler(req({ operation: 'scan', images: ['A'.repeat(4_500_001)] }))).status, 413);
 assert.equal(calls.length, 1);
});
test('missing configuration fails without consuming quota', async () => {
 const { handler, calls } = setup({ missing: 'OPENAI_API_KEY' });
 assert.equal((await handler(req({ operation: 'scan', images: ['/9j/AA=='] }))).status, 503);
 assert.equal(calls.length, 1);
});
test('quota denied or quota backend unavailable never reaches paid provider', async () => {
 for (const settings of [{ allowed: false }, { quotaStatus: 503 }]) {
  const { handler, calls } = setup(settings);
  const result = await handler(req({ operation: 'recipes', url: 'https://api.edamam.com/api/recipes/v2?q=rice' }));
  assert.equal(result.status, settings.allowed === false ? 429 : 503);
  assert.equal(calls.length, 2);
 }
});
test('recipe request keeps keys on server, strips credential links from output', async () => {
 const { handler, calls } = setup({ upstream: { hits: [{ recipe, _links: { self: { href: 'secret' } } }], _links: { next: { href: 'https://api.edamam.com/api/recipes/v2?q=rice&_cont=page2&app_id=private-id&app_key=private-key' } } } });
 const result = await handler(req({ operation: 'recipes', url: 'https://api.edamam.com/api/recipes/v2?q=rice&health=vegan' }));
 assert.equal(result.status, 200);
 const output = await result.text();
 assert.ok(!output.includes('private-')); assert.ok(!output.includes('app_key')); assert.ok(output.includes('_cont=page2'));
 assert.equal(new URL(calls[2].url).searchParams.get('app_key'), 'private-key');
 assert.equal(calls[2].options.redirect, 'error');
 assert.equal(result.headers.get('cache-control'), 'no-store');
});
test('recipe detail payload is compatible and drops upstream metadata', () => {
 assert.deepEqual(cleanPage({ recipe, _links: { self: { href: 'secret' } } }), { recipe });
});
test('scan uses structured output, no response storage, deduplicated ingredients', async () => {
 const upstream = { status: 'completed', output: [{ content: [{ type: 'output_text', text: '{"ingredients":[" Tomato ","tomato","Egg"]}' }] }] };
 const { handler, calls } = setup({ upstream });
 const result = await handler(req({ operation: 'scan', images: ['/9j/AA=='] }));
 assert.deepEqual(await result.json(), { ingredients: ['tomato', 'egg'] });
 const payload = JSON.parse(calls[2].options.body);
 assert.equal(payload.store, false); assert.equal(payload.text.format.strict, true);
 assert.equal(payload.input[0].content[0].type, 'input_image');
 assert.equal(payload.model, 'gpt-4.1-mini');
});
test('handles refusal, incomplete, invalid, empty vision results', () => {
 assert.throws(() => parseVision({ status: 'incomplete' }));
 assert.throws(() => parseVision({ status: 'completed', output: [{ content: [{ type: 'refusal' }] }] }));
 assert.throws(() => parseVision({ status: 'completed', output: [{ content: [{ type: 'output_text', text: '{"ingredients":[42]}' }] }] }));
 assert.deepEqual(parseVision({ status: 'completed', output: [{ content: [{ type: 'output_text', text: '{"ingredients":[]}' }] }] }), { ingredients: [] });
});
test('provider failures never expose raw upstream secrets', async () => {
 for (const settings of [{ upstreamStatus: 403, upstream: { error: 'private-openai-key' } }, { throwUpstream: new Error('private-key') }, { throwUpstream: new DOMException('private-key', 'TimeoutError') }]) {
  const { handler } = setup(settings);
  const result = await handler(req({ operation: 'scan', images: ['/9j/AA=='] }));
  assert.ok(result.status >= 500); assert.ok(!(await result.text()).includes('private-'));
 }
});
