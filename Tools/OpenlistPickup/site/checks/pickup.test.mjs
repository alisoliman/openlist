import { test } from "node:test";
import assert from "node:assert/strict";
import { createHmac, randomBytes, randomUUID } from "node:crypto";
import { DatabaseSync } from "node:sqlite";
import { readdirSync, readFileSync } from "node:fs";
import { handle, database, eventName, toolName } from "../lib/pickup.ts";

const url = "https://connectors.api.openai.com/demo/verification", key = () => "whsec_" + randomBytes(32).toString("base64");
const token = key();
function params(secret = token, address = url) {
  return { name: eventName, arguments: {}, delivery: { mode: "webhook", url: address, secret } };
}
function fixture() {
  const db = new DatabaseSync(":memory:");
  const dir=new URL("../drizzle/",import.meta.url);
  for(const name of readdirSync(dir).filter(name=>name.endsWith(".sql")).sort()) db.exec(readFileSync(new URL(name,dir), "utf8"));
  // Use the actual migrations and query strings against SQLite.
  const store = database({ prepare(sql) {
    const statement = db.prepare(sql);
    return { first: async () => statement.get() ?? null, bind: (...args) => ({ run: async () => ({ meta: statement.run(...args) }) }) };
  } });
  const calls = [];
  let now = Date.parse("2026-12-30T01:02:03Z");
  const device = randomBytes(32).toString("base64");
  const config = {
    store, vault: randomBytes(32).toString("base64"), device, now: () => now,
    post: async (address, request) => {
      calls.push({ address, ...request });
      const challenge = JSON.parse(request.body).challenge;
      return challenge ? Response.json({challenge}) : new Response(null, {status:202});
    },
  };
  const call = async (path, data, headers = {}) => {
    const req = new Request("https://example.test" + path, {method:"POST", headers:{"Content-Type":"application/json", ...headers},body:JSON.stringify(data)});
    const response = await handle(req, config);
    return { code: response.status, ...await response.json() };
  };
  return {
    store, config, calls, call, device,
    tick: ms => now += ms,
    rpc(method, data = {}, user = "owner") { return call("/mcp",{ jsonrpc:"2.0",id:1,method,params:data },
      user ? {"oai-authenticated-user-id":user} : {}); },
    wake(data = {handoff_id:randomUUID()}) { return call("/pickup/wake",data,{"x-openlist-device":device}); },
    status() { return call("/pickup/status",{},{"x-openlist-device":device}); },
  };
}
function signature(request, secret) {
  const headers = request.headers;
  const body = [headers["webhook-id"], headers["webhook-timestamp"], request.body].join(".");
  return "v1," + createHmac("sha256",Buffer.from(secret.slice(6),"base64")).update(body).digest("base64");
}
test("Only one read-only tool and one fixed event. A device cannot subscribe.", async () => {
  const f=fixture();
  assert.deepEqual((await f.rpc("server/discover")).result.capabilities,{tools:{},events:{}});
  assert.deepEqual((await f.rpc("initialize")).result.capabilities,{tools:{},events:{}});
  assert.deepEqual((await f.rpc("tools/list")).result.tools.map(t=>t.name),[toolName]);
  assert.deepEqual((await f.rpc("events/list")).result.events.map(t=>t.name),[eventName]);
  assert.equal((await f.rpc("events/subscribe",params(),null)).code,401);
  assert.equal((await f.rpc("tools/call",{name:"claim_handoff"})).error.code,-32602);
  assert.equal((await f.rpc("tools/call",{name:toolName})).result.structuredContent.subscribed,false);
  assert.equal((await f.status()).subscribed,false);
  assert.equal((await f.wake()).code,410);
  assert.equal(f.calls.length,0);
});
test("Verify before subscribing, seal the destination, send a stable ID only", async () => {
  const f=fixture(), task=randomUUID();
  const subscribed=await f.rpc("events/subscribe",params());
  const {id,refreshBefore}=subscribed.result;
  assert.ok(id.startsWith("sub_") && id.length<64);
  assert.match(refreshBefore,/Z$/);
  const stored=JSON.stringify(await f.store.read());
  for (const hidden of [url,token,task]) assert.equal(stored.includes(hidden),false);
  assert.equal((await f.status()).subscribed,true);
  assert.equal((await f.wake({handoff_id:task})).sent,true);
  assert.equal((await f.wake({handoff_id:task})).sent,true);
  assert.equal(f.calls.length,3);
  for(const call of f.calls){
    assert.equal(call.address,url);
    assert.equal(call.redirect,"manual");
    assert.equal(call.headers["webhook-signature"],signature(call,token));
    assert.equal(call.headers["X-MCP-Subscription-Id"],id);
    assert.equal(JSON.stringify(call).includes(f.device),false);
  }
  const [challenge, first, retry]=f.calls;
  assert.equal(JSON.parse(challenge.body).type,"verification");
  assert.deepEqual(JSON.parse(first.body).data,{handoff_id:task});
  assert.equal(first.headers["webhook-id"],JSON.parse(retry.body).eventId);
  assert.ok(!(JSON.stringify(await f.store.read()).includes(task)));
});
test("Never send text or accept anonymous, browser or broken requests", async () => {
  const f=fixture();
  await f.rpc("events/subscribe",params());
  const request={handoff_id:randomUUID()};
  for (const headers of [{},{"x-openlist-device":"invalid"},{"x-openlist-device":f.device,origin:"https://example.com"},
      {"x-openlist-device":f.device,"oai-authenticated-user-id":"owner"}])
    assert.equal((await f.call("/pickup/wake",request,headers)).code,403);
  for (const data of [{...request,title:"private"}, {handoff_id:"send money"}, {note:"A".repeat(2048)}, [], {}])
    assert.equal((await f.wake(data)).code,400);
  assert.equal(f.calls.length,1);
});
test("Callback allowlist, challenge mismatch, redirect and timeout fail closed", async () => {
  const f=fixture();
  for (const bad of ["http://chatgpt.com/abc", "https://localhost/", "https://chatgpt.com.example.net/a",
    "https://demo.chatgpt.com/a", "https://other.api.openai.com/callback", "https://connectors.api.openai.com.example.net/callback",
    "https://chatgpt.com@localhost/a", "https://demo@chatgpt.com/a", "https://:demo@connectors.api.openai.com/a",
    "https://chatgpt.com:9090/a", "https://127.0.0.1/path"])
    assert.equal((await f.rpc("events/subscribe",params(token,bad))).error.code,-32602);
  assert.equal(f.calls.length,0);
  for (const reply of [async()=>Response.json({challenge:"bad"}),async()=>Response.redirect(url),async()=>{throw Error("timeout");}]) {
    f.config.post=reply;
    assert.equal((await f.rpc("events/subscribe",params())).error.code,-32015);
    assert.equal(await f.store.read(),null);
  }
});
test("One owner and one subscription, renewable with overlapping keys and bounded lifetime", async () => {
  const f=fixture(), next=key();
  const {result} = await f.rpc("events/subscribe",params());
  assert.equal((await f.rpc("events/subscribe",params(),"other")).error.code,-32001);
  assert.equal((await f.rpc("events/subscribe",params(token,url+"2"))).error.code,-32001);
  await f.rpc("events/unsubscribe",params(),"other");
  f.tick(10000);
  const renewed=await f.rpc("events/subscribe",{...params(next),ttlMs:400000});
  assert.equal(renewed.result.id,result.id);
  assert.equal(f.calls.length,1);
  await f.wake();
  const both=f.calls.at(-1);
  assert.equal(both.headers["webhook-signature"],[signature(both,next),signature(both,token)].join(" "));
  f.tick(301000);
  await f.wake();
  const last=f.calls.at(-1);
  assert.equal(last.headers["webhook-signature"],signature(last,next));
  f.tick(100000);
  assert.equal((await f.wake()).code,410);
  assert.equal((await f.status()).subscribed,false);
  assert.equal(f.calls.length,3);
});
test("Unsubscribe and permanent rejection stop delivery, transient failure can retry", async () => {
  const f=fixture();
  await f.rpc("events/subscribe",params());
  const stop=params();delete stop.delivery.secret;
  for (let i=0;i<2;i++) assert.deepEqual((await f.rpc("events/unsubscribe",stop)).result,{});
  assert.equal(await f.store.read(),null);
  await f.rpc("events/subscribe",params());
  f.config.post=async()=>new Response(null,{status:503});
  assert.equal((await f.wake()).code,503);
  assert.ok(await f.store.read());
  f.config.post=async()=>new Response(null,{status:410});
  assert.equal((await f.wake()).code,410);
  assert.equal(await f.store.read(),null);
});
