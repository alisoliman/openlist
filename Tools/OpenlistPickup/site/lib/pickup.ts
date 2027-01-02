// Private, one-owner Site. A trigger is a reference, never an instruction.
import { Buffer } from "node:buffer";
import { createHmac, createHash, timingSafeEqual } from "node:crypto";

export const eventName = "handoff.requested";
export const toolName = "openlist_pickup_status";
const empty = { type: "object", properties: {}, additionalProperties: false };
const event = {
  name: eventName, delivery: ["webhook"], inputSchema: empty,
  description: "A person sent one task to My dot in Openlist. Use only this ID with the connected Mac's handoff tools. Return a draft for review.",
  payloadSchema: { type: "object", properties: { handoff_id: { type: "string", format: "uuid" } },
    required: ["handoff_id"], additionalProperties: false },
};
const tool = {
  name: toolName, inputSchema: empty,
  description: "Check whether this private Site has a verified pickup subscription. This does not read tasks, start work or send a notification.",
  annotations: { readOnlyHint: true, destructiveHint: false, idempotentHint: true, openWorldHint: false },
};
type ObjectData = Record<string, unknown>;
function object(v: unknown): v is ObjectData { return !!v && typeof v === "object" && !Array.isArray(v); }
function only(o: ObjectData, keys: string[]) { return Object.keys(o).every(k => keys.includes(k)); }
function hash(s: string) { return createHash("sha256").update(s).digest("base64url"); }
function equal(a: string, b: string) {
  const x = Buffer.from(a), y = Buffer.from(b);
  return x.length === y.length && timingSafeEqual(x, y);
}

export interface Destination { owner: string; id: string; sealed: string; deadline: number; checked: number }
interface Delivery { url: string; key: string; previous?: string; rotateUntil?: number }
export interface Store {
  read(): Promise<Destination | null>;
  outcome(step: string): Promise<void>;
  replace(next: Destination, expected: Destination | null): Promise<boolean>;
  remove(expected: Destination): Promise<void>;
}
export function database(db: D1Database): Store {
  return {
    async outcome(step) {
      await db.prepare("INSERT OR REPLACE INTO connection(slot,step,updated) VALUES(1,?,?)").bind(step, Date.now()).run();
    },
    read: () => db.prepare("SELECT owner,id,sealed,deadline,checked FROM destination WHERE slot=1").first<Destination>(),
    async replace(n, old) {
      // Compare and swap so a concurrent cancellation wins over a refresh.
      const statement = old
        ? db.prepare("UPDATE destination SET owner=?,id=?,sealed=?,deadline=?,checked=? WHERE slot=1 AND sealed=?")
          .bind(n.owner, n.id, n.sealed, n.deadline, n.checked, old.sealed)
        : db.prepare("INSERT OR IGNORE INTO destination(slot,owner,id,sealed,deadline,checked) VALUES(1,?,?,?,?,?)")
          .bind(n.owner, n.id, n.sealed, n.deadline, n.checked);
      return (await statement.run()).meta.changes === 1;
    },
    async remove(old) {
      await db.prepare("DELETE FROM destination WHERE slot=1 AND sealed=?").bind(old.sealed).run();
    },
  };
}
export interface Config {
  vault: string; device: string; store: Store;
  post?: typeof fetch; now?: () => number;
}

async function vaultKey(secret: string) {
  if (!secret || Buffer.from(secret, "base64").length !== 32) throw Error("Missing key");
  return crypto.subtle.importKey("raw", new Uint8Array(Buffer.from(secret, "base64")), "AES-GCM", false, ["encrypt", "decrypt"]);
}
async function seal(value: Delivery, id: string, secret: string) {
  const iv = crypto.getRandomValues(new Uint8Array(12));
  const additionalData = new TextEncoder().encode(id);
  const bytes = await crypto.subtle.encrypt({ name: "AES-GCM", iv, additionalData }, await vaultKey(secret),
    new TextEncoder().encode(JSON.stringify(value)));
  return Buffer.concat([iv, new Uint8Array(bytes)]).toString("base64");
}
async function unseal(item: Destination, secret: string): Promise<Delivery> {
  const blob = Uint8Array.from(Buffer.from(item.sealed, "base64"));
  const additionalData = new TextEncoder().encode(item.id);
  const bytes = await crypto.subtle.decrypt({ name: "AES-GCM", iv: blob.slice(0, 12), additionalData },
    await vaultKey(secret), blob.slice(12));
  return JSON.parse(new TextDecoder().decode(bytes));
}

// Restrict egress to ChatGPT's own receivers on the public Worker fetch path.
// No forwarded browser headers, caller-supplied domains, proxying or redirects.
function callback(raw: unknown): string | null {
  if (typeof raw !== "string" || raw.length > 4096 || !/^https:\/\/[a-z0-9.-]+(?::443)?\//.test(raw)
      || /[\s\\#]/.test(raw)) return null;
  const url = new URL(raw);
  if (url.username !== "" || url.password !== "") return null;
  if (url.protocol !== "https:" || url.port !== "") return null;
  if (!["connectors.api.openai.com", "chatgpt.com"].includes(url.hostname)) return null;
  return url.href;
}
class Problem extends Error {
  constructor(readonly code = -32602, readonly reason = "Invalid request") { super(reason); }
}
async function send(config: Config, target: Delivery, id: string, message: string, body: unknown, now: number) {
  const url = callback(target.url);
  if (!url) throw new Problem();
  const payload = JSON.stringify(body);
  const timestamp = String(Math.floor(now / 1000));
  const sign = (key: string) => "v1," + createHmac("sha256", Buffer.from(key.slice(6), "base64"))
    .update([message, timestamp, payload].join(".")).digest("base64");
  const tags = [sign(target.key)];
  if (target.previous && (target.rotateUntil ?? 0) > now) tags.push(sign(target.previous));
  return (config.post ?? fetch)(url, {
    method: "POST", redirect: "manual", signal: AbortSignal.timeout(8000),
    headers: { "content-type": "application/json", "webhook-id": message, "webhook-timestamp": timestamp,
      "webhook-signature": tags.join(" "), "X-MCP-Subscription-Id": id }, body: payload,
  });
}
async function bounded(request: Request | Response, max: number) {
  if (Number(request.headers.get("content-length")) > max || !request.body) throw new Problem();
  const reader = request.body.getReader(), bytes = new Uint8Array(max);
  let length = 0;
  for (;;) {
    const { done, value } = await reader.read();
    if (done) break;
    if (value.length + length > max) { await reader.cancel(); throw new Problem(); }
    bytes.set(value, length);
    length += value.length;
  }
  try { return JSON.parse(new TextDecoder().decode(bytes.subarray(0, length))) as unknown; }
  catch { throw new Problem(-32700, "Invalid JSON"); }
}

async function subscribe(config: Config, owner: string, p: ObjectData, removing: boolean, now: number,
                         stage: { step: string }) {
  stage.step = "request";
  const d = p.delivery;
  if (p.name !== eventName || (p.arguments !== undefined && (!object(p.arguments) || !only(p.arguments, [])))
      || p.cursor != null || !object(d) || d.mode !== "webhook"
      || !only(d, ["mode", "url", "secret"]) || !only(p, ["name", "arguments", "cursor", "delivery", "ttlMs", "_meta"]))
    throw new Problem();
  stage.step = "destination";
  const url = callback(d.url);
  if (!url) throw new Problem();
  stage.step = "existing";
  const id = "sub_" + hash([owner, url, eventName, "{}"].join("\n"));
  const saved = await config.store.read();
  if (removing) {
    if (saved && saved.owner === owner && saved.id === id) await config.store.remove(saved);
    return {};
  }
  if (saved && (saved.owner !== owner || (saved.id !== id && saved.deadline > now)))
    throw new Problem(-32001, "Already connected. Stop the previous subscription first.");
  stage.step = "lifetime";
  const ttl = p.ttlMs ?? 86400000;
  if (typeof ttl !== "number" || !Number.isSafeInteger(ttl) || ttl <= 0
      || typeof d.secret !== "string" || !/^whsec_[A-Za-z0-9+/]{32,86}={0,2}$/.test(d.secret)
      || Buffer.from(d.secret.slice(6), "base64").toString("base64") !== d.secret.slice(6)) throw new Problem();
  stage.step = "decrypt";
  const active = saved?.id === id && saved.deadline > now ? saved : null;
  const old = active && await unseal(active, config.vault);
  const target: Delivery = { url, key: d.secret };
  if (old && old.key !== target.key) {
    target.previous = old.key;
    target.rotateUntil = now + 300000;
  } else if (old?.previous && (old.rotateUntil ?? 0) > now) {
    target.previous = old.previous;
    target.rotateUntil = old.rotateUntil;
  }
  let checked = active?.checked ?? 0;
  if (!active || now - checked >= 300000 || checked > now) {
    try {
      stage.step = "verify";
      const challenge = crypto.randomUUID();
      const answer = await send(config, target, id, "msg_" + crypto.randomUUID(), { type: "verification", challenge }, now);
      stage.step = "callback " + answer.status;
      if (!answer.ok) throw new Problem();
      const data = await bounded(answer, 2048);
      if (!object(data) || typeof data.challenge !== "string" || !equal(challenge, data.challenge)) throw new Problem();
      checked = now;
    } catch { throw new Problem(-32015, "Callback verification failed"); }
  }
  const deadline = now + Math.min(86400000, ttl);
  stage.step = "encrypt";
  const next = { owner, id, deadline, checked, sealed: await seal(target, id, config.vault) };
  stage.step = "save";
  if (!await config.store.replace(next, saved)) throw new Problem(-32002, "Connection changed. Retry.");
  return { id, refreshBefore: new Date(deadline).toISOString(), cursor: null, truncated: false };
}

function status(item: Destination | null, now: number) {
  const subscribed = !!item && item.deadline > now;
  return { version: 1, subscribed, refreshBefore: subscribed ? new Date(item.deadline).toISOString() : null };
}
const noCache = { "Cache-Control": "no-store", "X-Content-Type-Options": "nosniff" };
function json(data: unknown, code = 200) { return Response.json(data, { status: code, headers: noCache }); }

async function rpc(config: Config, user: string | null, request: Request, now: number) {
  let id: unknown = null;
  try {
    const msg = await bounded(request, 16384);
    if (!object(msg) || msg.jsonrpc !== "2.0" || typeof msg.method !== "string") throw new Problem(-32600);
    if (typeof msg.id === "number" || typeof msg.id === "string") id = msg.id;
    else if (msg.method.startsWith("notifications/")) return new Response(null, { status: 202 });
    else throw new Problem(-32600);
    const p = msg.params ?? {};
    if (!object(p)) throw new Problem();
    const reply = (result: object) => json({ jsonrpc: "2.0", id, result });
    const capabilities = { tools: {}, events: {} };
    switch (msg.method) {
      case "server/discover": return reply({ resultType: "complete", supportedVersions: ["2026-07-28"], capabilities });
      case "initialize": return reply({ protocolVersion: ["2025-03-26", "2025-06-18", "2025-11-25"].includes(String(p.protocolVersion)) ? p.protocolVersion : "2025-11-25",
        capabilities, serverInfo: { name: "openlist-pickup", version: "1.0" } });
      case "tools/list": return reply({ tools: [tool] });
      case "events/list": return reply({ events: [event] });
      case "ping": return reply({});
    }
    if (!user) {
      if (msg.method === "events/subscribe") await config.store.outcome("sign-in");
      return json({ error: "Sign in to use this connection." }, 401);
    }
    const owner = hash(user);
    if (msg.method === "tools/call") {
      if (p.name !== toolName || !object(p.arguments ?? {}) || Object.keys(p.arguments ?? {}).length)
        throw new Problem();
      const item = await config.store.read();
      const info = status(item?.owner === owner ? item : null, now);
      return reply({ isError: false, content: [{ type: "text", text: JSON.stringify(info) }], structuredContent: info });
    }
    if (msg.method === "events/subscribe" || msg.method === "events/unsubscribe") {
      const stage = { step: "start" };
      const removing = msg.method === "events/unsubscribe";
      try {
        const grant = await subscribe(config, owner, p, removing, now, stage);
        stage.step = removing ? "disconnected" : "subscribed";
        return reply(grant);
      } finally {
        await config.store.outcome(stage.step).catch(() => {});
      }
    }
    throw new Problem(-32601, "Method not found");
  } catch (error) {
    const issue = error instanceof Problem ? error : new Problem(-32603, "Connection unavailable");
    return json({ jsonrpc: "2.0", id, error: { code: issue.code, message: issue.reason,
      ...(issue.code === -32015 ? { data: { reason: "challenge_failed" } } : {}) } });
  }
}

export async function handle(request: Request, config: Config) {
  const url = new URL(request.url), now = (config.now ?? Date.now)();
  const user = request.headers.get("oai-authenticated-user-id");
  if (request.method !== "POST" || url.search || !/^application\/json(;|$)/i.test(request.headers.get("content-type") ?? ""))
    return json({ error: "Invalid request" }, 400);
  if (url.pathname === "/mcp") return rpc(config, user, request, now);
  // The Sites service credential grants passage through the private Site's gate.
  // A separate per-install secret and a fixed request shape restrict this device.
  if (user || request.headers.has("origin") || !config.device || !equal(request.headers.get("X-Openlist-Device") ?? "", config.device))
    return json({ error: "Unpaired" }, 403);
  if (!["/pickup/status", "/pickup/wake"].includes(url.pathname)) return json({}, 404);
  try {
    const payload = await bounded(request, 256);
    if (!object(payload)) throw new Problem();
    const item = await config.store.read();
    if (url.pathname === "/pickup/status" && only(payload, [])) return json(status(item, now));
    if (url.pathname !== "/pickup/wake" || !only(payload, ["handoff_id"]) || typeof payload.handoff_id !== "string"
        || !/^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i.test(payload.handoff_id)) throw new Problem();
    if (!item || item.deadline <= now) return json({ subscribed: false }, 410);
    const dest = await unseal(item, config.vault);
    const handoff_id = payload.handoff_id.toLowerCase(), eventId = "evt_" + handoff_id;
    const response = await send(config, dest, item.id, eventId, {
      eventId, name: eventName, timestamp: new Date(now).toISOString(), data: { handoff_id }, cursor: null,
    }, now);
    if (response.status === 410) {
      await config.store.remove(item);
      return json({ subscribed: false }, 410);
    }
    if (!response.ok) return json({ sent: false }, response.status === 429 || response.status >= 500 ? 503 : 422);
    return json({ sent: true, ...status(item, now) });
  } catch (e) { return json({ sent: false }, e instanceof Problem ? 400 : 503); }
}

export async function connected(db: D1Database, user: string) {
  const row = await database(db).read();
  return !!row && row.owner === hash(user) && row.deadline > Date.now();
}
