import { test, expect } from "@playwright/test";
import { warmBff, submitLogin, restoreSession } from "./warm";
test.beforeEach(async ({ request }) => {
  await request.post("http://127.0.0.1:3100/__fixture/reset");
  await warmBff(request);
});
async function login(page: import("@playwright/test").Page) {
  await page.goto("/");
  await page.getByLabel("Adresse e-mail").fill("admin@example.test");
  await page.getByLabel("Mot de passe").fill("fixture-password-only");
  await page.getByLabel("Code MFA").fill("123456");
  await submitLogin(page);
  await expect(
    page.getByRole("heading", { name: "Tableau de bord", exact: true }),
  ).toBeVisible();
}
test("authenticated shell uses actual HTTP contracts, scoped pagination and server search", async ({
  page,
}) => {
  await login(page);
  await expect(
    page.getByText("Valeur des commandes payées", { exact: true }),
  ).toBeVisible();
  await page.getByRole("button", { name: "Commandes", exact: true }).click();
  await expect(
    page.getByText("Client recette 1", { exact: true }),
  ).toBeVisible();
  await page.getByRole("button", { name: "Suivant", exact: true }).click();
  await expect(
    page.getByText("Client recette 26", { exact: true }),
  ).toBeVisible();
  await page.getByPlaceholder("Référence UUID, client ou zone").fill("filtré");
  await page.getByRole("button", { name: "Rechercher", exact: true }).click();
  await expect(page.getByText("Client filtré", { exact: true })).toBeVisible();
  expect(
    await page.evaluate(
      () => document.documentElement.scrollWidth <= window.innerWidth,
    ),
  ).toBe(true);
});
test("tokens stay server-side, CSRF is required and logout destroys session", async ({
  page,
}) => {
  await login(page);
  const session = await page.request.get("/api/session");
  const body = await session.json();
  expect(JSON.stringify(body)).not.toContain("fixture-access");
  expect(JSON.stringify(body)).not.toContain("fixture-refresh");
  const cookies = await page.context().cookies();
  expect(
    cookies.find((c) => c.name.startsWith("miadounou-admin-"))?.httpOnly,
  ).toBe(true);
  expect(
    await page.evaluate(() => localStorage.length + sessionStorage.length),
  ).toBe(0);
  const denied = await page.request.post("/api/logout", {
    headers: { Origin: "http://127.0.0.1:3101" },
  });
  expect(denied.status()).toBe(403);
  expect((await page.request.get("/api/session")).status()).toBe(200);
  await page.getByRole("button", { name: "Se déconnecter" }).click();
  await expect(
    page.getByRole("button", { name: "Se connecter", exact: true }),
  ).toBeVisible();
  await expect
    .poll(async () => (await page.request.get("/api/session")).status())
    .toBe(401);
});
test("withdrawn backend privileges end the session and disconnected modules cannot mutate", async ({
  page,
  request,
}) => {
  await login(page);
  await page.getByRole("button", { name: "Catalogue", exact: true }).click();
  await expect(
    page.getByText("Module non raccordé dans cette interface"),
  ).toBeVisible();
  await expect(
    page.getByRole("button", { name: "Action indisponible" }),
  ).toBeDisabled();
  await page
    .getByRole("button", { name: "Tableau de bord", exact: true })
    .click();
  await expect(
    page.getByText("Valeur des commandes payées", { exact: true }),
  ).toBeVisible();
  await expect(
    page.getByRole("button", { name: "Actualiser", exact: true }),
  ).toBeEnabled();
  await request.post("http://127.0.0.1:3100/__fixture/revoke");
  await page.getByRole("button", { name: "Actualiser", exact: true }).click();
  await expect(
    page.getByRole("button", { name: "Se connecter", exact: true }),
  ).toBeVisible();
});

test("restricted capabilities hide IAM and direct BFF access still requires Core authorization", async ({
  page,
  request,
}) => {
  await request.post("http://127.0.0.1:3100/__fixture/finance");
  await page.goto("/");
  await page.getByLabel("Adresse e-mail").fill("finance@example.test");
  await page.getByLabel("Mot de passe").fill("fixture-password-only");
  await page.getByLabel("Code MFA").fill("123456");
  await submitLogin(page);
  await expect(
    page.getByRole("heading", { name: "Commandes", exact: true }),
  ).toBeVisible();
  await expect(
    page.getByRole("button", { name: "Personnel et droits", exact: true }),
  ).toHaveCount(0);
  expect((await page.request.get("/api/core/admin/staff")).status()).toBe(403);
});

test("late logout response cannot erase a new login cookie", async ({
  page,
}) => {
  await login(page);
  const session = await (await page.request.get("/api/session")).json();
  const pending = page.request.post("/api/logout", {
    headers: {
      Origin: "http://127.0.0.1:3101",
      "x-csrf-token": session.data.csrf,
    },
  });
  await expect
    .poll(async () => (await page.request.get("/api/session")).status())
    .toBe(401);
  const fresh = await page.request.post("/api/login", {
    headers: { Origin: "http://127.0.0.1:3101" },
    data: {
      email: "admin@example.test",
      password: "fixture-password-only",
      totp: "123456",
    },
  });
  expect(fresh.status()).toBe(200);
  await pending;
  expect((await page.request.get("/api/session")).status()).toBe(200);
});

test("IAM profile update crosses the CSRF-protected BFF and survives a fresh server read", async ({
  page,
}) => {
  await login(page);
  await page
    .getByRole("button", { name: "Personnel et droits", exact: true })
    .click();
  await expect(
    page.getByRole("heading", { name: "Auditeur recette" }),
  ).toBeVisible();
  await page.getByLabel("Profil métier").selectOption("chef");
  await page
    .getByLabel("Motif de la modification")
    .fill("Nouvelle responsabilité de recette");
  const completed = page.waitForResponse(
    (r) =>
      r.request().method() === "PATCH" &&
      r.url().includes("/api/core/admin/staff/"),
  );
  await page.getByRole("button", { name: "Appliquer les droits" }).click();
  const response = await completed;
  expect(response.status()).toBe(200);
  expect(response.request().postDataJSON()).toEqual({
    adminProfile: "chef",
    reason: "Nouvelle responsabilité de recette",
  });
  await restoreSession(page);
  await expect(
    page.getByRole("heading", { name: "Tableau de bord", exact: true }),
  ).toBeVisible();
  await page
    .getByRole("button", { name: "Personnel et droits", exact: true })
    .click();
  await expect(page.getByLabel("Profil métier")).toHaveValue("chef");
});
