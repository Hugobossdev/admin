"use client";
import { useEffect, useRef, useState } from 'react';
import type { components } from '../../packages/api-contracts/core';
import type { Session } from '../lib/admin-contracts';
import { editableGroups } from '../lib/catalog-editor';
import { request, RequestError } from '../lib/browser-api';
import { xof } from '../lib/format';
type Product = components['schemas']['CatalogProductContract'];
type Result = components['schemas']['CatalogPreviewContract'];
type Selection = components['schemas']['CatalogSelectionDto'];
export function CatalogPreview({ product, session, expired }: { product: Product; session: Session; expired: () => void }) {
  const [quantity, setQuantity] = useState(1), [variant, setVariant] = useState('');
  const [selected, setSelected] = useState<Selection[]>([]), [result, setResult] = useState<Result | null>(null);
  const [busy, setBusy] = useState(false), [error, setError] = useState('');
  const revision = useRef(0), mounted = useRef(true);
  useEffect(() => { mounted.current = true; return () => { mounted.current = false; revision.current++; }; }, []);
  function invalidate() { revision.current++; setResult(null); setError(''); setBusy(false); }
  async function preview() {
    const current = ++revision.current; setBusy(true); setError(''); setResult(null);
    try {
      const next = await request<Result>('/api/core/admin/catalog/products/' + product.id + '/preview', { method: 'POST', headers: { 'content-type': 'application/json', 'x-csrf-token': session.csrf }, body: JSON.stringify({ expectedVersion: product.version, quantity, ...(variant ? { variantId: variant } : {}), modifiers: selected }) });
      if (mounted.current && current === revision.current) setResult(next);
    } catch (e) {
      if (mounted.current && current === revision.current) {
        if (e instanceof RequestError && e.status === 401) expired();
        else setError(e instanceof Error ? e.message : 'Prévisualisation indisponible.');
      }
    } finally { if (mounted.current && current === revision.current) setBusy(false); }
  }
  const readable = editableGroups(product.modifierGroups);
  return <section aria-label="Prévisualisation de composition" className="catalog-editor">
    <h3>Vérifier une composition</h3><p>Prix et choix du catalogue enregistré. Aucun panier, commande ou stock réservé. Adresse, délai de livraison et disponibilité complète restent à vérifier au checkout.</p>
    {!readable ? <p>Configuration historique non prise en charge dans ce formulaire.</p> : <form onSubmit={e => { e.preventDefault(); void preview(); }}>
      <label>Quantité à vérifier<input type="number" min={1} max={20} step={1} required value={quantity} onChange={e => { invalidate(); setQuantity(e.target.valueAsNumber); }} /></label>
      <label>Variante à vérifier<select value={variant} onChange={e => { invalidate(); setVariant(e.target.value); }}><option value="">Prix de base</option>{product.variants.map(v => <option value={v.id} key={v.id} disabled={!v.available}>{v.name}</option>)}</select></label>
      {product.modifierGroups.map(g => <fieldset key={g.id}><legend>{g.title} · {g.min} à {g.max} choix</legend>{g.options.map(o => <label key={o.id}><input type="checkbox" disabled={!o.available} checked={selected.some(s => s.groupId === g.id && s.optionId === o.id)} onChange={e => { invalidate(); setSelected(list => e.target.checked ? [...(g.selection === 'single' ? list.filter(s => s.groupId !== g.id) : list), { groupId: g.id, optionId: o.id }] : list.filter(s => s.groupId !== g.id || s.optionId !== o.id)); }} />{o.label} · {xof(o.priceDelta)}{!o.available && ' · Indisponible'}</label>)}</fieldset>)}
      <button disabled={busy}>Vérifier côté serveur</button>
    </form>}
    {busy && <p role="status">Validation serveur…</p>}{error && <p role="alert" className="error">{error}</p>}
    {result && <div role="status"><p>Composition acceptée · version {result.productVersion} · {result.details}</p><p>Prix unitaire : {xof(result.unitPrice)} · Total articles : {xof(result.lineTotal)}</p><p>Allergènes déclarés : {result.allergens.join(', ') || 'aucun renseigné'}. Contamination croisée possible.</p>{result.requiresSchedule && <p>Ce produit nécessite une date de production au checkout.</p>}<p>Lecture serveur : {result.generatedAt}</p></div>}
  </section>;
}
