import type { APIRequestContext, Page } from "@playwright/test";
// Compile the development BFF before timing UI assertions. These requests are
// deliberately unauthenticated and cannot create a session or business effect.
export async function warmBff(request: APIRequestContext) {
  await request.get("/api/session", { timeout: 60000 });
  await request.get("/api/core/admin/kitchens?limit=1&page=1", {
    timeout: 60000,
  });
  await request.post("/api/login", {
    headers: { Origin: "http://127.0.0.1:3101" },
    data: { totp: "invalid-fixture-code" },
    timeout: 60000,
  });
}
const shellReady = (page: Page) =>
  page.waitForResponse(
    (r) =>
      r.status() === 200 &&
      r.url().includes("/api/core/admin/kitchens?limit=100&page=1"),
    { timeout: 60000 },
  );
export async function submitLogin(page: Page) {
  const initialized = shellReady(page);
  await page.getByRole("button", { name: "Se connecter", exact: true }).click();
  await initialized;
}
export async function restoreSession(page: Page) {
  const initialized = shellReady(page);
  await page.reload();
  await initialized;
}
