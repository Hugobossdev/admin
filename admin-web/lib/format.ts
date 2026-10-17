export function xof(value: number) {
  if (!Number.isSafeInteger(value)) return "Montant indisponible";
  return new Intl.NumberFormat("fr-FR", {
    style: "currency",
    currency: "XOF",
    maximumFractionDigits: 0,
  }).format(value);
}
