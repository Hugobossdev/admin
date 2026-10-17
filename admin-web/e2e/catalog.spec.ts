import { test, expect } from "@playwright/test";
import { warmBff, submitLogin } from "./warm";
test.beforeEach(async ({ request }) => {
  await request.post("http://127.0.0.1:3100/__fixture/reset");
  await warmBff(request);
});
test("catalogue paginates, searches and reads central product configuration", async ({
  page,
}) => {
  await page.goto("/");
  await page.getByLabel("Adresse e-mail").fill("admin@example.test");
  await page.getByLabel("Mot de passe").fill("fixture-password-only");
  await page.getByLabel("Code MFA").fill("123456");
  await submitLogin(page);
  await page.getByRole("button", { name: "Catalogue", exact: true }).click();
  const catalog = page.getByRole("region", { name: "Catalogue des produits" });
  await expect(catalog).toContainText("25 produit(s) affiché(s) / 26");
  await catalog.getByRole("button", { name: "Suivant", exact: true }).click();
  await expect(catalog).toContainText("Page 2 · 1 produit(s) affiché(s) / 26");
  await catalog
    .getByRole("button", {
      name: "Consulter Repas synthétique 26",
      exact: true,
    })
    .click();
  const detail = page.getByRole("region", { name: "Détail du produit" });
  await expect(detail).toContainText("Grande portion");
  await expect(detail).toContainText("Sauces");
  await expect(detail).toContainText("Piment");
  await expect(detail).toContainText("arachide");
  await expect(detail).toContainText("Disponible : 8");
  await catalog.getByLabel("Rechercher un produit").fill("synthétique 26");
  await catalog
    .getByRole("button", { name: "Rechercher", exact: true })
    .click();
  await expect(catalog).toContainText("Page 1 · 1 produit(s) affiché(s) / 1");
  await expect(detail).toHaveCount(0);
  await page.getByLabel("Cuisine", { exact: true }).selectOption("global");
  await expect(catalog).toContainText("25 produit(s) affiché(s) / 26");
});

test("catalogue clears forbidden data and ignores detail arriving after a kitchen change", async ({
  page,
}) => {
  await page.goto("/");
  await page.getByLabel("Adresse e-mail").fill("admin@example.test");
  await page.getByLabel("Mot de passe").fill("fixture-password-only");
  await page.getByLabel("Code MFA").fill("123456");
  await submitLogin(page);
  await page.getByRole("button", { name: "Catalogue", exact: true }).click();
  const catalog = page.getByRole("region", { name: "Catalogue des produits" });
  await expect(catalog).toContainText("25 produit(s) affiché(s) / 26");
  let release!: () => void;
  const gate = new Promise<void>((resolve) => {
    release = resolve;
  });
  let entered!: () => void;
  const started = new Promise<void>((resolve) => {
    entered = resolve;
  });
  await page.route(
    "**/api/core/admin/catalog/products/70000000-0000-4000-8000-000000000001",
    async (route) => {
      const result = await route.fetch();
      entered();
      await gate;
      await route.fulfill({ response: result });
    },
  );
  await catalog
    .getByRole("button", { name: "Consulter Repas synthétique 1", exact: true })
    .click();
  await started;
  await page.getByLabel("Cuisine", { exact: true }).selectOption("global");
  release();
  await expect(catalog).toContainText("25 produit(s) affiché(s) / 26");
  await expect(
    page.getByRole("region", { name: "Détail du produit" }),
  ).toHaveCount(0);
  await page.route("**/api/core/admin/catalog/products?*", (route) =>
    route.fulfill({
      status: 403,
      contentType: "application/json",
      body: JSON.stringify({ error: { message: "Accès catalogue refusé" } }),
    }),
  );
  await catalog
    .getByRole("button", { name: "Rechercher", exact: true })
    .click();
  await expect(catalog.getByRole("alert")).toContainText(
    "Accès catalogue refusé",
  );
  await expect(catalog.getByRole("table")).toHaveCount(0);
});
