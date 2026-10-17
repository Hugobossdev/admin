import { test, expect, type Page } from "@playwright/test";
import { warmBff, submitLogin } from "./warm";
const ticket = "60000000-0000-4000-8000-000000000001",
  account = "60000000-0000-4000-8000-000000000099";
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
  await page
    .getByRole("button", { name: "Support et comptes", exact: true })
    .click();
}
test("support paginates, searches, reads older messages and retries a lost reply without duplicate", async ({
  page,
  request,
}) => {
  await open(page);
  await page
    .locator(".support")
    .getByRole("button", { name: "Suivant", exact: true })
    .click();
  await expect(
    page.getByText("Page 2 · 1 ticket(s) affiché(s)", { exact: true }),
  ).toBeVisible();
  await page.getByLabel("Rechercher un ticket").fill("Question commande");
  await page
    .locator(".support")
    .getByRole("button", { name: "Rechercher", exact: true })
    .click();
  await page
    .getByRole("button", { name: "Ouvrir le ticket " + ticket })
    .click();
  await expect(
    page.getByRole("region", { name: "Commande liée autorisée" }),
  ).toContainText("SUCCEEDED");
  await page.getByRole("button", { name: "Messages plus anciens" }).click();
  await expect(
    page.getByText("Message initial synthétique", { exact: true }),
  ).toBeVisible();
  let lose = true;
  await page.route(
    "**/api/core/support/tickets/" + ticket + "/messages",
    async (route) => {
      if (route.request().method() === "POST" && lose) {
        lose = false;
        await route.fetch();
        await route.fulfill({
          status: 503,
          contentType: "application/json",
          body: JSON.stringify({
            error: { message: "Réponse perdue synthétique" },
          }),
        });
      } else await route.continue();
    },
  );
  await page.getByLabel("Réponse au client").fill("Réponse unique de recette");
  await page.getByRole("button", { name: "Envoyer la réponse" }).click();
  await page.getByRole("button", { name: "Reprendre la même action" }).click();
  await expect(
    page.getByText("Réponse unique de recette", { exact: true }),
  ).toBeVisible();
  expect(
    (
      await (
        await request.get("http://127.0.0.1:3100/__fixture/support")
      ).json()
    ).data.replies,
  ).toBe(1);
  await page.getByRole("button", { name: "Marquer résolu" }).click();
  await expect(page.locator(".support-detail")).toContainText("Résolu");
  expect(
    (await page.request.get("/api/core/me/data-export/orders")).status(),
  ).toBe(404);
  await page
    .getByRole("button", { name: "Voir la commande", exact: true })
    .click();
  await expect(
    page.getByRole("heading", { level: 1, name: "Commandes", exact: true }),
  ).toBeVisible();
  await expect(page.getByText("Client filtré", { exact: true })).toBeVisible();
});
test("account request keeps receipt, review, processing and unavailable deletion confirmation separate", async ({
  page,
}) => {
  await open(page);
  await page
    .getByRole("combobox", { name: "File de support", exact: true })
    .selectOption("account");
  await page
    .getByRole("button", { name: "Ouvrir le ticket " + account })
    .click();
  await expect(
    page.getByText("Vérification : à effectuer", { exact: true }),
  ).toBeVisible();
  await page
    .getByLabel("Motif et vérifications effectuées")
    .fill("Identité du compte fictif vérifiée");
  await page
    .getByRole("button", { name: "Enregistrer la vérification" })
    .click();
  await expect(
    page.getByText("Vérification : enregistrée", { exact: true }),
  ).toBeVisible();
  await page
    .getByLabel("Motif et vérifications effectuées")
    .fill("Inventaire des obligations en cours");
  await page.getByRole("button", { name: "Démarrer le traitement" }).click();
  await expect(
    page.getByText("Traitement : en cours", { exact: true }),
  ).toBeVisible();
  await page.getByRole("button", { name: "Marquer résolu" }).click();
  await expect(page.locator(".support-detail")).toContainText("Résolu");
  await expect(
    page.getByText("Confirmation de suppression : indisponible", {
      exact: true,
    }),
  ).toBeVisible();
  await expect(
    page.getByRole("button", { name: /Supprimer le compte/ }),
  ).toHaveCount(0);
});
test("support reader has no reply, status or account review controls", async ({
  page,
  request,
}) => {
  await request.post("http://127.0.0.1:3100/__fixture/support-reader");
  await open(page);
  await page
    .getByRole("button", { name: "Ouvrir le ticket " + ticket })
    .click();
  await expect(
    page.getByText("Lecture seule dans ce périmètre ou avec vos permissions.", {
      exact: true,
    }),
  ).toBeVisible();
  await expect(
    page.getByRole("button", { name: "Envoyer la réponse" }),
  ).toHaveCount(0);
  await expect(
    page.getByRole("button", { name: "Marquer résolu" }),
  ).toHaveCount(0);
});

test("general account support without an order remains actionable only in its global queue", async ({
  page,
}) => {
  await open(page);
  await page.getByLabel("Cuisine", { exact: true }).selectOption("global");
  await page
    .getByRole("combobox", { name: "File de support", exact: true })
    .selectOption("account");
  await page
    .getByRole("button", {
      name: "Ouvrir le ticket 60000000-0000-4000-8000-000000000100",
    })
    .click();
  await expect(page.locator(".support-detail")).toContainText(
    "Assistance générale synthétique",
  );
  await expect(
    page.getByRole("region", { name: "Commande liée autorisée" }),
  ).toHaveCount(0);
  await expect(
    page.getByRole("heading", { name: "Suivi de la demande du compte" }),
  ).toHaveCount(0);
  await page
    .getByLabel("Réponse au client")
    .fill("Réponse au ticket général sans commande");
  await page.getByRole("button", { name: "Envoyer la réponse" }).click();
  await expect(
    page.getByText("Réponse au ticket général sans commande", { exact: true }),
  ).toBeVisible();
});
