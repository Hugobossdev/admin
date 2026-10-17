import { cookiePolicy, nameForSession } from "../lib/cookie-policy";
import test from "node:test";
import assert from "node:assert/strict";
import { randomBytes } from "node:crypto";
import Redis from "ioredis";
import { CoreClient, verifyOrigin, verifyCsrf } from "../lib/bff";
import {
  RedisSessionStore,
  seal,
  unseal,
  type Store,
  type Session,
} from "../lib/session-store";
import { xof } from "../lib/format";
class MemoryStore implements Store {
  rows = new Map<string, Session>();
  locks = new Set<string>();
  async get(id: string) {
    return this.rows.get(id) ?? null;
  }
  async create(id: string, s: Session) {
    this.rows.set(id, s);
  }
  async replace(id: string, old: string, s: Session) {
    if (this.rows.get(id)?.accessToken !== old) return false;
    this.rows.set(id, s);
    return true;
  }
  async remove(id: string) {
    this.rows.delete(id);
  }
  async lock(id: string) {
    if (this.locks.has(id)) return false;
    this.locks.add(id);
    return true;
  }
  async unlock(id: string) {
    this.locks.delete(id);
  }
}
const session = (): Session => ({
  createdAt: Date.now(),
  accessToken: "stale",
  refreshToken: "refresh-secret-fixture",
  csrf: "csrf-fixture",
  expiresAt: Date.now() + 60000,
});
const ok = (data: unknown) => Response.json({ data });

test('dispatch idempotency key and immutable payload survive a BFF access-token refresh', async () => {
  const store = new MemoryStore(); await store.create('opaque', session());
  const sent: Array<{key: string | null; body: string}> = [];
  const transport: typeof fetch = async (url, init) => {
    if (String(url).endsWith('/auth/refresh')) return ok({accessToken:'fresh',refreshToken:'rotated'});
    sent.push({key:new Headers(init?.headers).get('Idempotency-Key'),body:String(init?.body)});
    return sent.length === 1 ? new Response('{}',{status:401}) : ok({confirmed:true});
  };
  const client = new CoreClient(store,'http://127.0.0.1/api/v1',transport);
  await client.request('opaque','/admin/drivers/driver/approve','POST',{reason:'Synthetic review'},'00000000-0000-4000-8000-000000000001');
  assert.equal(sent.length,2); assert.deepEqual(sent[0],sent[1]); assert.ok(sent[0].key);
});
test("opaque sessions are encrypted/authenticated and Origin/CSRF fail closed", () => {
  const key = randomBytes(32),
    s = session(),
    encrypted = seal(s, key);
  assert.ok(!encrypted.includes(s.refreshToken));
  assert.deepEqual(unseal(encrypted, key), s);
  assert.throws(() => unseal(encrypted, randomBytes(32)));
  assert.throws(() =>
    verifyOrigin("https://attacker.test", "https://admin.test"),
  );
  assert.throws(() => verifyOrigin(null, "https://admin.test"));
  assert.throws(() => verifyCsrf(null, s.csrf));
  verifyCsrf(s.csrf, s.csrf);
  assert.match(xof(1500), /1.*500/);
  assert.equal(xof(1.5), "Montant indisponible");
});
async function concurrent(store: Store, other: Store = store) {
  const id = randomBytes(32).toString("base64url");
  await store.create(id, session());
  let refreshes = 0,
    requests = 0;
  const transport = (async (url, options) => {
    if (String(url).endsWith("/auth/refresh")) {
      refreshes++;
      await new Promise((r) => setTimeout(r, 30));
      return ok({ accessToken: "fresh", refreshToken: "rotated" });
    }
    requests++;
    return (options?.headers as Record<string, string>).Authorization ===
      "Bearer fresh"
      ? ok({ verified: true })
      : new Response("", { status: 401 });
  }) as typeof fetch;
  const a = new CoreClient(store, "https://core.test", transport),
    b = new CoreClient(other, "https://core.test", transport);
  assert.deepEqual(
    await Promise.all([a.request(id, "/me"), b.request(id, "/me")]),
    [{ verified: true }, { verified: true }],
  );
  assert.equal(refreshes, 1);
  assert.equal(requests, 4);
  await store.remove(id);
}
test("two BFF clients share one refresh and preserve payload", async () => {
  await concurrent(new MemoryStore());
});
test("logout prevents a delayed refresh from resurrecting the session", async () => {
  const store = new MemoryStore();
  await store.create("id", session());
  let release!: () => void;
  const gate = new Promise<void>((r) => (release = r));
  const client = new CoreClient(store, "https://core.test", (async (url) => {
    if (String(url).endsWith("/auth/refresh")) {
      await gate;
      return ok({ accessToken: "fresh", refreshToken: "new" });
    }
    return new Response("", { status: 401 });
  }) as typeof fetch);
  const pending = client.request("id", "/me");
  await new Promise((r) => setTimeout(r, 5));
  await client.logout("id");
  release();
  await assert.rejects(pending);
  assert.equal(await store.get("id"), null);
});
test("uncertain refresh invalidates server session; ordinary 403 retains it", async () => {
  const store = new MemoryStore();
  await store.create("id", session());
  const client = new CoreClient(store, "https://core.test", (async (url) => {
    if (String(url).endsWith("/auth/refresh")) throw Error("response lost");
    return new Response("", { status: 401 });
  }) as typeof fetch);
  await assert.rejects(client.request("id", "/me"));
  assert.equal(await store.get("id"), null);
  await store.create("other", session());
  const forbidden = new CoreClient(
    store,
    "https://core.test",
    (async () => new Response("", { status: 403 })) as typeof fetch,
  );
  await assert.rejects(forbidden.request("other", "/admin/orders"));
  assert.ok(await store.get("other"));
});
test(
  "Redis coordinates replicas and atomically prevents resurrection",
  { skip: !process.env.ADMIN_TEST_REDIS_URL },
  async () => {
    const a = new Redis(process.env.ADMIN_TEST_REDIS_URL!, {
        maxRetriesPerRequest: 0,
      }),
      b = new Redis(process.env.ADMIN_TEST_REDIS_URL!, {
        maxRetriesPerRequest: 0,
      });
    const key = randomBytes(32);
    try {
      const prefix =
        "miadounou:admin-bff:test:" + randomBytes(8).toString("hex") + ":";
      const one = new RedisSessionStore(a, key, prefix),
        two = new RedisSessionStore(b, key, prefix);
      await concurrent(one, two);
      const id = randomBytes(32).toString("base64url");
      await one.create(id, session());
      await two.remove(id);
      assert.equal(
        await one.replace(id, "stale", { ...session(), accessToken: "new" }),
        false,
      );
      assert.equal(await two.get(id), null);
    } finally {
      await Promise.all([a.quit(), b.quit()]);
    }
  },
);

test("an authorized replay keeps the same mutation body and ordinary errors never auto-retry", async () => {
  const store = new MemoryStore();
  await store.create("id", session());
  const bodies: string[] = [];
  const client = new CoreClient(store, "https://core.test", (async (
    url,
    options,
  ) => {
    if (String(url).endsWith("/auth/refresh"))
      return ok({ accessToken: "fresh", refreshToken: "new" });
    bodies.push(String(options?.body));
    return (options?.headers as Record<string, string>).Authorization ===
      "Bearer fresh"
      ? ok({ success: true })
      : new Response("", { status: 401 });
  }) as typeof fetch);
  await client.request("id", "/admin/staff/member", "PATCH", {
    adminProfile: "auditeur",
    reason: "Accès lecture",
  });
  assert.equal(bodies.length, 2);
  assert.equal(bodies[0], bodies[1]);
  let calls = 0;
  const unavailable = new CoreClient(store, "https://core.test", (async () => {
    calls++;
    return new Response("", { status: 503 });
  }) as typeof fetch);
  await assert.rejects(
    unavailable.request("id", "/admin/staff/member", "PATCH", {}),
  );
  assert.equal(calls, 1);
});

test("production cookies are host-only Secure HttpOnly Strict and names isolate late responses", () => {
  const p = cookiePolicy(true);
  assert.ok(p.prefix.startsWith("__Host-"));
  assert.equal(p.options.secure, true);
  assert.equal(p.options.httpOnly, true);
  assert.equal(p.options.sameSite, "strict");
  assert.equal(p.options.path, "/");
  assert.ok(!("domain" in p.options));
  assert.notEqual(
    nameForSession(p.prefix, "old-session-value"),
    nameForSession(p.prefix, "new-session-value"),
  );
  assert.equal(cookiePolicy(false).options.secure, false);
});

test("rotation is recognized even when the access JWT string stays identical", async () => {
  const store = new MemoryStore();
  await store.create("id", session());
  let refreshed = false,
    calls = 0;
  const transport = (async (url) => {
    if (String(url).endsWith("/auth/refresh")) {
      calls++;
      await new Promise((resolve) => setTimeout(resolve, 20));
      refreshed = true;
      return ok({ accessToken: "stale", refreshToken: "rotated" });
    }
    return refreshed
      ? ok({ verified: true })
      : new Response("", { status: 401 });
  }) as typeof fetch;
  const one = new CoreClient(store, "https://core.test", transport),
    two = new CoreClient(store, "https://core.test", transport);
  assert.deepEqual(
    await Promise.all([one.request("id", "/me"), two.request("id", "/me")]),
    [{ verified: true }, { verified: true }],
  );
  assert.equal(calls, 1);
});
