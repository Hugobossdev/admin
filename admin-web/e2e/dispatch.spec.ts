import { test, expect, type Page } from "@playwright/test";
import { warmBff, submitLogin, restoreSession } from "./warm";
const job = "30000000-0000-4000-8000-000000000001",
  driver = "40000000-0000-4000-8000-000000000001";
test.beforeEach(async ({ request }) => {
  await request.post("http://127.0.0.1:3100/__fixture/reset");
  await warmBff(request);
});
async function open(page: Page) {
  await page.goto("/");
  await page.getByLabel("Adresse e-mail").fill("admin@example.test");
  await page.getByLabel("Mot de passe").fill("fixture-password-only");
  await page.getByLabel("Code MFA").fill("123456");
  await submitLogin(page);
  await page.getByRole("button", { name: "Dispatch", exact: true }).click();
  await page.getByRole("button", { name: "Ouvrir la mission " + job }).click();
  await expect(page.getByText("Incident synthétique de recette")).toBeVisible();
}
async function prepare(page: Page, operation: string) {
  await page
    .getByRole("combobox", { name: "Opération", exact: true })
    .selectOption(operation);
  await page.getByLabel("Identifiant du livreur", { exact: true }).fill(driver);
  if (operation !== "dispatch.offer")
    await page
      .getByLabel("Motif d’attribution ou de transfert")
      .fill("Attribution de recette");
  await page
    .getByRole("button", { name: "Préparer l’action", exact: true })
    .click();
  await expect(
    page.getByText(operation + " · PREPARED", { exact: true }),
  ).toBeVisible();
}
test("dispatch prepares offers, keeps proposal distinct from assignment and blocks global writes", async ({
  page,
}) => {
  await open(page);
  await prepare(page, "dispatch.offer");
  await page
    .getByRole("button", { name: "Exécuter / reprendre la même action" })
    .click();
  await expect(
    page.getByText("dispatch.offer · CONFIRMED", { exact: true }),
  ).toBeVisible();
  await expect(
    page.getByText("Livraison :").filter({ hasText: "OFFERED" }),
  ).toBeVisible();
  await page
    .getByRole("button", { name: "Vérifier la position", exact: true })
    .click();
  await expect(
    page.getByText("Localisation non autorisée", { exact: true }),
  ).toBeVisible();
  await expect(
    page.getByAltText(
      "Carte Mapbox de la dernière position autorisée du livreur",
    ),
  ).toHaveCount(0);
  await page.getByLabel("Cuisine", { exact: true }).selectOption("global");
  await page.getByRole("button", { name: "Ouvrir la mission " + job }).click();
  await expect(
    page.getByRole("button", { name: "Préparer l’action", exact: true }),
  ).toHaveCount(0);
  expect(
    await page.evaluate(
      () => document.documentElement.scrollWidth <= innerWidth,
    ),
  ).toBe(true);
});
test("lost execution reply is recovered from the same server intent after reload, with one effect", async ({
  page,
  request,
}) => {
  await open(page);
  await prepare(page, "dispatch.assign");
  await page.route(
    "**/api/core/admin/mutation-intents/*/execute",
    async (route) => {
      await route.fetch();
      await route.abort("failed");
    },
  );
  await page
    .getByRole("button", { name: "Exécuter / reprendre la même action" })
    .click();
  await expect(page.locator(".dispatch").getByRole("alert")).toBeVisible();
  await page.unroute("**/api/core/admin/mutation-intents/*/execute");
  await restoreSession(page);
  await page.getByRole("button", { name: "Dispatch", exact: true }).click();
  await expect(
    page.getByText("dispatch.assign · CONFIRMED", { exact: true }),
  ).toBeVisible();
  const result = await (
    await request.get("http://127.0.0.1:3100/__fixture/dispatch")
  ).json();
  expect(result.data.effects).toBe(1);
  await page.getByRole("button", { name: "Ouvrir la mission " + job }).click();
  await page
    .getByRole("button", { name: "Générer le code de retrait", exact: true })
    .click();
  await expect(page.getByText("987654", { exact: true })).toBeVisible();
  await expect(
    page.getByText("Livraison :").filter({ hasText: "ASSIGNED" }),
  ).toBeVisible();
});
test("driver dossier review requires a reason and reads the updated status", async ({
  page,
}) => {
  await open(page);
  await page
    .getByRole("button", { name: "Consulter Candidat recette", exact: true })
    .click();
  await expect(
    page.getByRole("heading", { name: "Candidat recette · SUBMITTED" }),
  ).toBeVisible();
  await page
    .getByLabel("Motif de décision")
    .fill("Dossier synthétique vérifié");
  let release = () => {};
  const held = new Promise<void>((resolve) => {
    release = resolve;
  });
  await page.route("**/api/core/admin/drivers/*/approve", async (route) => {
    await held;
    await route.continue();
  });
  await page
    .getByRole("button", { name: "Approuver le dossier", exact: true })
    .click();
  try {
    await expect(
      page.getByRole("button", {
        name: "Consulter Livreur recette",
        exact: true,
      }),
    ).toBeDisabled();
    const refreshed = page.waitForResponse(
      (r) =>
        r.request().method() === "GET" &&
        r
          .url()
          .includes(
            "/api/core/admin/drivers/40000000-0000-4000-8000-000000000002?",
          ),
    );
    await page
      .getByRole("checkbox", { name: "Actualisation toutes les 60 s" })
      .uncheck();
    await refreshed;
  } finally {
    release();
  }
  await expect(
    page.getByRole("heading", { name: "Candidat recette · APPROVED" }),
  ).toBeVisible();
});
