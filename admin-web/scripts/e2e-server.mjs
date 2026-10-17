// Explicit local HTTP Core fixture for browser tests. Never imported by production code.
import { createServer } from "node:http";
import { spawn } from "node:child_process";
import { randomBytes } from "node:crypto";
import { catalogFixture, resetCatalog } from './catalog-fixture.mjs';
import { dispatchFixture, resetDispatch } from './dispatch-fixture.mjs';
import { supportFixture, resetSupport } from './support-fixture.mjs';
let supportReader = false;
let catalogReader = false;
let revoked = false,
  finance = false,
  assignedProfile = "auditeur";
const permissions = [
  "dashboard.read",
  "orders.read",
  "production.read",
  "catalog.read",
  "catalog.write",
  "inventory.read",
  "dispatch.read",
  "dispatch.write",
  "drivers.read",
  "drivers.write",
  "finance.read",
  "iam.manage",
  "support.read", "support.write", "customers.read",
];
const kitchen = "10000000-0000-4000-8000-000000000001";
const server = createServer(async (req, res) => {
  let raw = "";
  for await (const chunk of req) raw += chunk;
  const input = raw ? JSON.parse(raw) : {};
  const url = new URL(req.url, "http://127.0.0.1:3100");
  let data;
  let dispatchResult;
  let status = 200;
  if (url.pathname === "/__fixture/reset") {
    revoked = false;
    finance = false;
    assignedProfile = "auditeur";
    resetDispatch();
    resetCatalog();
    catalogReader = false;
    resetSupport(); supportReader = false;
    data = {};
  } else if (url.pathname === '/__fixture/catalog-reader') {
    catalogReader = true; data = {};
  } else if (url.pathname === '/__fixture/support-reader') {
    supportReader = true; data = {};
  } else if (url.pathname === '/__fixture/support') {
    data = supportFixture(url, req.method, input).data;
  } else if (url.pathname === "/__fixture/finance") {
    finance = true;
    data = {};
  } else if (url.pathname === "/__fixture/revoke") {
    revoked = true;
    data = {};
  } else if (url.pathname === '/__fixture/dispatch') {
    data = dispatchFixture(url, req.method, input).data;
  } else if (url.pathname.endsWith("/auth/login")) {
    if (input.totp !== "123456") {
      status = 401;
      data = {};
    } else
      data = {
        accessToken: "fixture-access",
        refreshToken: "fixture-refresh",
        refreshExpiresAt: new Date(Date.now() + 86400000).toISOString(),
      };
  } else if (revoked || req.headers.authorization !== "Bearer fixture-access") {
    status = 401;
    data = {};
  } else if (finance && url.pathname.includes("/staff")) {
    status = 403;
    data = {};
  } else if (url.pathname.endsWith("/me"))
    data = { displayName: "Compte recette" };
  else if (url.pathname.endsWith("/capabilities"))
    data = {
      role: "ADMIN",
      profile: finance ? "finance" : "super_admin",
      permissions: catalogReader ? ['catalog.read'] : supportReader ? ['support.read'] : finance
        ? ["orders.read", "finance.read", "finance.refund"]
        : permissions,
      profiles: ["super_admin", "auditeur", "chef"],
      kitchenId: null,
      globalScope: true,
    };
  else if (url.pathname.includes('/admin/catalog/products')) {
    const result = catalogFixture(url, req.method, input, req.headers['idempotency-key']); data = result.data; status = result.status;
  }
  else if (url.pathname.endsWith("/kitchens"))
    data = {
      items: [{ id: kitchen, name: "Cuisine de recette" }],
      page: 1,
      limit: 100,
      total: 1,
      hasMore: false,
    };
  else if (url.pathname.endsWith("/dashboard"))
    data = {
      orders: 26,
      paidOrderValue: 39000,
      paidOrders: 26,
      averageBasket: 1500,
      pendingProduction: 3,
      lowStock: 2,
      currency: "XOF",
      generatedAt: "2026-10-16T12:00:00.000Z",
      period: {
        from: "2026-10-16T00:00:00.000Z",
        to: "2026-10-16T12:00:00.000Z",
        timeZone: "UTC",
        range: "today",
        label: "Aujourd’hui · recette",
      },
    };
  else if ((dispatchResult = supportFixture(url, req.method, input, req.headers['idempotency-key']))) {
    data = dispatchResult.data; status = dispatchResult.status ?? 200;
  }
  else if ((dispatchResult = dispatchFixture(url, req.method, input))) {
    data = dispatchResult.data; status = dispatchResult.status ?? 200;
  }
  else if (url.pathname.endsWith("/orders")) {
    if (url.searchParams.get("kitchenId") !== kitchen) {
      status = 403;
      data = {};
    } else {
      const page = Number(url.searchParams.get("page") ?? 1),
        search = url.searchParams.get("search");
      const rows = search
        ? [
            {
              id: kitchen,
              customer: { displayName: "Client filtré" },
              status: "CONFIRMED",
              paymentStatus: "SUCCEEDED",
              productionStatus: "QUEUED",
              deliveryStatus: "UNASSIGNED",
              total: 1500,
              createdAt: "2026-10-16T12:00:00.000Z",
            },
          ]
        : Array.from({ length: page === 1 ? 25 : 1 }, (_, i) => ({
            id: `20000000-0000-4000-8000-${String((page - 1) * 25 + i + 1).padStart(12, "0")}`,
            customer: {
              displayName: "Client recette " + ((page - 1) * 25 + i + 1),
            },
            status: "CONFIRMED",
            paymentStatus: "SUCCEEDED",
            productionStatus: "QUEUED",
            deliveryStatus: "UNASSIGNED",
            total: 1500,
            createdAt: "2026-10-16T12:00:00.000Z",
          }));
      data = {
        items: rows,
        total: search ? 1 : 26,
        page,
        limit: 25,
        hasMore: !search && page === 1,
      };
    }
  } else if (url.pathname.endsWith("/staff"))
    data = {
      items: [
        {
          id: kitchen,
          displayName: "Auditeur recette",
          role: "ADMIN",
          adminProfile: assignedProfile,
          kitchenId: null,
          active: true,
        },
      ],
      total: 1,
      page: 1,
      limit: 25,
      hasMore: false,
    };
  else if (url.pathname.includes("/staff/") && req.method === "PATCH") {
    if (
      !input.reason ||
      !["chef", "auditeur", "super_admin"].includes(input.adminProfile)
    ) {
      status = 400;
    } else assignedProfile = input.adminProfile;
    data = {};
  } else if (url.pathname.endsWith("/logout")) {
    await new Promise((resolve) => setTimeout(resolve, 1000));
    data = { success: true };
  } else {
    status = 404;
    data = {};
  }
  res.writeHead(status, { "content-type": "application/json" });
  res.end(JSON.stringify({ data }));
});
await new Promise((resolve) => server.listen(3100, "127.0.0.1", resolve));
const child = spawn(
  process.execPath,
  [
    "node_modules/next/dist/bin/next",
    "dev",
    "--hostname",
    "127.0.0.1",
    "--port",
    "3101",
  ],
  {
    stdio: "inherit",
    windowsHide: true,
    env: {
      ...process.env,
      NODE_ENV: "development",
      APP_ORIGIN: "http://127.0.0.1:3101",
      CORE_API_URL: "http://127.0.0.1:3100/api/v1",
      ADMIN_REDIS_URL:
        process.env.ADMIN_TEST_REDIS_URL ?? "redis://127.0.0.1:6380/0",
      ADMIN_SESSION_KEY: randomBytes(32).toString("base64"),
      ADMIN_SESSION_NAMESPACE:
        "miadounou:admin-bff:e2e:" + randomBytes(8).toString("hex") + ":",
    },
  },
);
for (const signal of ["SIGTERM", "SIGINT"])
  process.once(signal, () => {
    child.kill();
    server.close();
  });
child.on("exit", (code) => {
  server.close();
  process.exit(code ?? 0);
});
