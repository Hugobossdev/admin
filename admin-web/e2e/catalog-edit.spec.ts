import { test, expect, type Page } from "@playwright/test";
import { warmBff, submitLogin } from "./warm";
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
  await page.getByRole("button", { name: "Catalogue", exact: true }).click();
  await page
    .getByRole("button", { name: "Consulter Repas synthétique 1", exact: true })
    .click();
  await expect(
    page.getByRole("region", { name: "Détail du produit" }),
  ).toBeVisible();
}
test("catalogue edits Food Builder and replays a lost response exactly once", async ({
  page,
}, info) => {
  await open(page);
  await page
    .getByRole("button", { name: "Modifier le produit", exact: true })
    .click();
  const editor = page.getByRole("region", { name: "Édition du produit" });
  await editor.getByLabel("Prix de base en FCFA", { exact: true }).fill("1800");
  await editor.getByLabel("Supplément en FCFA", { exact: true }).fill("250");
  await editor.getByLabel("Type de choix").selectOption("multiple");
  await editor
    .getByRole("button", { name: "Ajouter une option", exact: true })
    .click();
  await editor
    .getByLabel("Libellé de l’option", { exact: true })
    .nth(1)
    .fill("Douce");
  await editor.getByLabel("Maximum de choix", { exact: true }).fill("2");
  await editor
    .getByLabel("Motif de modification")
    .fill("Révision de recette synthétique");
  await page.screenshot({
    path: info.outputPath("catalogue-editor.png"),
    fullPage: true,
  });
  const sent: { key: string | undefined; body: string | null }[] = [];
  await page.route(
    "**/api/core/admin/catalog/products/*/configuration",
    async (route) => {
      sent.push({
        key: route.request().headers()["idempotency-key"],
        body: route.request().postData(),
      });
      const result = await route.fetch();
      if (sent.length === 1)
        await route.fulfill({
          status: 503,
          contentType: "application/json",
          body: JSON.stringify({
            error: { message: "Réponse perdue synthétique" },
          }),
        });
      else await route.fulfill({ response: result });
    },
  );
  await editor
    .getByRole("button", { name: "Enregistrer les modifications" })
    .click();
  await expect(editor.getByRole("alert")).toContainText("Réponse perdue");
  await expect(editor.getByLabel("Prix de base en FCFA")).toBeDisabled();
  await editor
    .getByRole("button", { name: "Reprendre la même modification" })
    .click();
  await expect(editor).toHaveCount(0);
  const detail = page.getByRole("region", { name: "Détail du produit" });
  await expect(detail).toContainText("Version 4");
  await expect(detail).toContainText("Douce");
  expect(sent).toHaveLength(2);
  expect(sent[1]).toEqual(sent[0]);
  await page.reload();
  await page.getByRole("button", { name: "Catalogue", exact: true }).click();
  await page
    .getByRole("button", { name: "Consulter Repas synthétique 1", exact: true })
    .click();
  await expect(detail).toContainText("Version 4");
  await expect(detail).toContainText("Douce");
});
test("catalogue conflict preserves the draft and requires rereading before another edit", async ({
  page,
}) => {
  await open(page);
  await page
    .getByRole("button", { name: "Modifier le produit", exact: true })
    .click();
  const editor = page.getByRole("region", { name: "Édition du produit" });
  await editor
    .getByLabel("Nom du produit", { exact: true })
    .fill("Brouillon à conserver");
  await editor.getByLabel("Motif de modification").fill("Recette conflit");
  await page.route(
    "**/api/core/admin/catalog/products/*/configuration",
    (route) =>
      route.fulfill({
        status: 409,
        contentType: "application/json",
        body: JSON.stringify({
          error: { message: "Le produit a changé. Rechargez sa version." },
        }),
      }),
  );
  await editor
    .getByRole("button", { name: "Enregistrer les modifications" })
    .click();
  await expect(editor.getByRole("alert")).toContainText("Le produit a changé");
  await expect(
    editor.getByLabel("Nom du produit", { exact: true }),
  ).toHaveValue("Brouillon à conserver");
  await expect(
    editor.getByRole("button", { name: "Enregistrer les modifications" }),
  ).toBeDisabled();
  await editor
    .getByRole("button", { name: "Fermer et relire la version actuelle" })
    .click();
  await expect(
    page.getByRole("region", { name: "Détail du produit" }),
  ).toContainText("Version 3");
});
test("catalogue reader and global view offer no mutation controls", async ({
  page,
  request,
}) => {
  await request.post("http://127.0.0.1:3100/__fixture/catalog-reader");
  await open(page);
  await expect(
    page.getByRole("button", { name: "Modifier le produit", exact: true }),
  ).toHaveCount(0);
  await page.getByLabel("Cuisine", { exact: true }).selectOption("global");
  await page
    .getByRole("button", { name: "Consulter Repas synthétique 1", exact: true })
    .click();
  await expect(
    page.getByRole("region", { name: "Détail du produit" }),
  ).toBeVisible();
  await expect(
    page.getByRole("button", { name: "Modifier le produit", exact: true }),
  ).toHaveCount(0);
});
