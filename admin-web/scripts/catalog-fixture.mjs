// Synthetic Core catalogue for browser tests only.
const edits = new Map(),
  receipts = new Map();
export function resetCatalog() {
  edits.clear();
  receipts.clear();
}
export function catalogFixture(url, method = "GET", input = {}, key) {
  if (!url.pathname.includes("/admin/catalog/products")) return null;
  const kitchenId = "10000000-0000-4000-8000-000000000001";
  const products = Array.from({ length: 26 }, (_, i) => ({
    id: `70000000-0000-4000-8000-${String(i + 1).padStart(12, "0")}`,
    kitchenId,
    name: `Repas synthétique ${i + 1}`,
    description: "Produit de recette navigateur",
    status: "ACTIVE",
    currency: "XOF",
    basePriceMinor: 1500,
    available: true,
    configurable: true,
    prepMinutes: 20,
    stockQuantity: 10,
    reservedQuantity: 2,
    version: 3,
    allergens: ["arachide"],
    tags: [],
    variants: [
      {
        id: kitchenId,
        name: "Grande portion",
        sku: "GRAND",
        priceMinor: 2000,
        available: true,
      },
    ],
    modifierGroups: [
      {
        id: "sauce",
        title: "Sauces",
        selection: "single",
        min: 1,
        max: 1,
        options: [
          {
            id: "piment",
            label: "Piment",
            priceDelta: 100,
            available: true,
            allergens: [],
            incompatibleWith: [],
          },
        ],
      },
    ],
  }));
  const id = url.pathname.split("/")[6];
  if (id && url.pathname.endsWith("/configuration") && method === "PATCH") {
    if (receipts.has(key)) {
      const receipt = receipts.get(key);
      return receipt.fingerprint === JSON.stringify(input)
        ? { data: receipt.product, status: 200 }
        : { data: {}, status: 409 };
    }
    const product = edits.get(id) ?? products.find((p) => p.id === id);
    if (!product || product.version !== input.expectedVersion)
      return { data: {}, status: 409 };
    const { expectedVersion, reason, ...fields } = input;
    const next = { ...product, ...fields, version: expectedVersion + 1 };
    edits.set(id, next);
    receipts.set(key, {
      fingerprint: JSON.stringify(input),
      product: next,
      reason,
    });
    return { data: next, status: 200 };
  }
  if (id)
    return {
      data: edits.get(id) ?? products.find((p) => p.id === id),
      status: products.some((p) => p.id === id) ? 200 : 404,
    };
  const page = Number(url.searchParams.get("page") || 1);
  const search = (url.searchParams.get("search") || "").toLowerCase();
  const rows = products
    .map((p) => edits.get(p.id) ?? p)
    .filter((p) => p.name.toLowerCase().includes(search));
  return {
    data: {
      items: rows.slice((page - 1) * 25, page * 25),
      total: rows.length,
      page,
      limit: 25,
      hasMore: page * 25 < rows.length,
    },
    status: 200,
  };
}
