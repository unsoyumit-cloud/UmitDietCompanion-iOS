import test from 'node:test';
import assert from 'node:assert/strict';
import worker, { verifyToken, readInput, validateResult } from './worker.mjs';
const enc = x => Buffer.from(JSON.stringify(x)).toString('base64url');
test('Firebase signature, project, expiry and provider are verified', async () => {
 const pair = await crypto.subtle.generateKey({ name: 'RSASSA-PKCS1-v1_5', modulusLength: 2048, publicExponent: new Uint8Array([1,0,1]), hash: 'SHA-256' }, true, ['sign','verify']);
 const jwk = { ...await crypto.subtle.exportKey('jwk', pair.publicKey), kid: 'test' };
 const fetcher = async () => Response.json({ keys: [jwk] });
 const claims = { sub: 'user1', aud: 'zindivo-78df1', iss: 'https://securetoken.google.com/zindivo-78df1', exp: Date.now()/1000+3600, iat: Date.now()/1000-10, auth_time: Date.now()/1000-10, firebase: { sign_in_provider: 'apple.com' } };
 async function token(c) { const body = enc({alg:'RS256',kid:'test'})+'.'+enc(c); return body+'.'+Buffer.from(await crypto.subtle.sign('RSASSA-PKCS1-v1_5', pair.privateKey, new TextEncoder().encode(body))).toString('base64url'); }
 assert.equal(await verifyToken(await token(claims), fetcher), 'user1');
 for (const change of [{aud:'other'}, {exp:0}, {firebase:{sign_in_provider:'anonymous'}}]) await assert.rejects(verifyToken(await token({...claims,...change}),fetcher));
 const valid = await token(claims); await assert.rejects(verifyToken(valid.slice(0,-8)+'AAAAAAAA',fetcher));
});
test('invalid or mixed input is rejected before quota or AI calls', async () => {
 const request = body => new Request('https://test/', {method:'POST',body:JSON.stringify(body)});
 assert.equal((await readInput(request({text:'Lentil soup'}))).text,'Lentil soup');
 for (const body of [{}, {text:'soup',image:'photo'}, {image:'https://evil.test'}, {text:'x'.repeat(2001)}]) await assert.rejects(readInput(request(body)));
 await assert.rejects(readInput(new Request('https://test/',{method:'POST',body:'x'.repeat(3000001)})));
});
test('unauthenticated requests cannot invoke AI', async () => {
 const response = await worker.fetch(new Request('https://test/v1/meal-analysis',{method:'POST',body:'{}'}),{});
 assert.equal(response.status,401);
});
test('invalid nutrition and empty results cannot be accepted', () => {
 assert.throws(()=>validateResult({clarification:null,foods:[]}));
 assert.deepEqual(validateResult({clarification:'Which soup?',foods:[]}).foods,[]);
 assert.throws(()=>validateResult({clarification:null,foods:[{name:'food',grams:-1}]}));
});
