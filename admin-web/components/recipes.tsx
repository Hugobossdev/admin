"use client";
import { useEffect, useRef, useState } from 'react';
import type { components } from '../../packages/api-contracts/core';
import type { Session } from '../lib/admin-contracts';
import { request, RequestError } from '../lib/browser-api';
import { ResourcePicker } from './resource-picker';
type Recipe = components['schemas']['RecipeContract'];
type Detail = components['schemas']['RecipeDetailContract'];
type Ingredient = components['schemas']['IngredientContract'];
type Product = components['schemas']['CatalogProductContract'];
type Input = components['schemas']['RecipeDto'];
type Editing = { id?: string; body: Input; ingredients: Ingredient[] };
function readableLines(value: unknown): value is Input['ingredients'] {
  return Array.isArray(value) && value.every(v => v && typeof v === 'object' && Object.keys(v).every(k => ['ingredientId', 'quantity'].includes(k)) && typeof v.ingredientId === 'string' && Number.isInteger(v.quantity));
}
export function Recipes({ session, kitchen, refresh, expired }: { session: Session; kitchen: string; refresh: string; expired: () => void }) {
  const [editing, setEditing] = useState<Editing | null>(null), [detail, setDetail] = useState<Detail | null>(null), [creating, setCreating] = useState(false);
  const [error, setError] = useState(''), [version, setVersion] = useState(0);
  const revision = useRef(0);
  useEffect(() => () => { revision.current++; }, []);
  const writable = kitchen !== 'global' && session.capabilities.permissions.includes('inventory.write');
  async function open(recipe: Recipe) {
    const current = ++revision.current; setError(''); setDetail(null);
    try {
      const data = await request<Detail>('/api/core/admin/recipes/' + recipe.id);
      if (current === revision.current) setDetail(data);
    } catch (e) { if (current !== revision.current) return; if (e instanceof RequestError && e.status === 401) expired(); else setError(e instanceof Error ? e.message : 'Recette indisponible.'); }
  }
  function close() { revision.current++; setEditing(null); setDetail(null); setCreating(false); setVersion(v => v + 1); }
  if (editing) return <RecipeEditor key={editing.id ?? editing.body.productId} initial={editing} session={session} kitchen={kitchen} expired={expired} close={close} />;
  return <section className="panel recipes" aria-label="Recettes de production"><h2>Recettes de production</h2><p>Les quantités sont exprimées dans l’unité de chaque ingrédient et pour une unité de produit. Les commandes conservent leurs besoins réservés.</p>
    {error && <p role="alert" className="error">{error}</p>}
    {writable && session.capabilities.permissions.includes('catalog.read') && <button onClick={() => { revision.current++; setDetail(null); setCreating(!creating); }}>Créer une recette</button>}
    {creating && <ResourcePicker<Product> path="/api/core/admin/catalog/products" kitchen={kitchen} label="Rechercher un produit pour la recette" expired={expired} choose={p => { if (p.kitchenId !== kitchen) return; setEditing({ body: { kitchenId: kitchen, productId: p.id, name: p.name, instructions: '', ingredients: [], expectedVersion: 0, reason: '' }, ingredients: [] }); }} />}
    {!creating && <ResourcePicker<Recipe> key={version + ':' + refresh} path="/api/core/admin/recipes" kitchen={kitchen} label="Rechercher une recette" choose={r => void open(r)} expired={expired} />}
    {detail && <section aria-label="Détail de la recette"><h3>{detail.name} · version {detail.version}</h3><p style={{ whiteSpace: 'pre-wrap' }}>{detail.instructions}</p>
      {!readableLines(detail.ingredients) ? <p role="alert">Recette historique non lisible, édition bloquée.</p> : <>
        <ul>{detail.ingredients.map(line => { const ingredient = detail.ingredientsCatalog.find(i => i.id === line.ingredientId); return <li key={line.ingredientId}>{ingredient?.name ?? 'Ingrédient manquant'} · {line.quantity} {ingredient?.unit ?? 'unité inconnue'} · disponible : {ingredient?.availableQuantity ?? 'inconnu'}</li>; })}</ul>
        {writable && detail.kitchenId === kitchen && detail.ingredients.every(l => detail.ingredientsCatalog.some(i => i.id === l.ingredientId)) && <button onClick={() => setEditing({ id: detail.id, body: { productId: detail.productId, kitchenId: detail.kitchenId, name: detail.name, instructions: detail.instructions, ingredients: structuredClone(detail.ingredients), expectedVersion: detail.version, reason: '' }, ingredients: detail.ingredientsCatalog })}>Modifier la recette</button>}
      </>}
    </section>}
  </section>;
}
function RecipeEditor({ initial, session, kitchen, expired, close }: { initial: Editing; session: Session; kitchen: string; expired: () => void; close: () => void }) {
  const [body, setBody] = useState<Input>(initial.body), [catalog, setCatalog] = useState(initial.ingredients), [adding, setAdding] = useState(false);
  const [pending, setPending] = useState<{ key: string; body: Input } | null>(null), [busy, setBusy] = useState(false), [error, setError] = useState(''), [conflict, setConflict] = useState(false);
  const mounted = useRef(true), flight = useRef(false);
  useEffect(() => { mounted.current = true; return () => { mounted.current = false; }; }, []);
  async function save() {
    if (flight.current || conflict) return;
    const action = pending ?? { key: crypto.randomUUID(), body: structuredClone(body) };
    flight.current = true; setBusy(true); setError(''); setPending(action); setAdding(false);
    try {
      await request<Recipe>('/api/core/admin/recipes' + (initial.id ? '/' + initial.id : ''), { method: initial.id ? 'PUT' : 'POST', headers: { 'content-type': 'application/json', 'x-csrf-token': session.csrf, 'idempotency-key': action.key }, body: JSON.stringify(action.body) });
      if (mounted.current) close();
    } catch (e) {
      if (!mounted.current) return;
      if (e instanceof RequestError && e.status === 401) expired();
      else { setError(e instanceof Error ? e.message : 'Résultat inconnu. Reprenez la même recette.'); if (e instanceof RequestError && [400, 403, 404, 409, 422].includes(e.status)) { setPending(null); if ([403, 404, 409].includes(e.status)) setConflict(true); } }
    } finally { flight.current = false; if (mounted.current) setBusy(false); }
  }
  return <section className="panel catalog-editor" aria-label="Édition de recette"><h2>{initial.id ? 'Modifier' : 'Créer'} une recette</h2><p>Version consultée : {body.expectedVersion}. Les quantités de stock et les réservations ne sont pas modifiées par ce formulaire.</p>
    {error && <p role="alert" className="error">{error}</p>}
    {pending && !busy && <p>Résultat incertain : reprendre la même action. Après fermeture, relire les recettes avant une nouvelle création.</p>}
    <form onSubmit={e => { e.preventDefault(); void save(); }}><fieldset disabled={busy || !!pending || conflict}><legend>Fiche recette</legend>
      <label>Nom de la recette<input required maxLength={120} value={body.name} onChange={e => setBody({ ...body, name: e.target.value })} /></label>
      <label>Instructions de production<textarea required maxLength={10000} value={body.instructions} onChange={e => setBody({ ...body, instructions: e.target.value })} /></label>
      {body.ingredients.map((line, index) => { const ingredient = catalog.find(i => i.id === line.ingredientId); return <fieldset key={line.ingredientId}><legend>{ingredient?.name ?? line.ingredientId}</legend><label>Quantité de {ingredient?.name ?? line.ingredientId} ({ingredient?.unit ?? 'unité inconnue'})<input type="number" step={1} required min={1} max={100000000} value={line.quantity} onChange={e => setBody({ ...body, ingredients: body.ingredients.map((l, i) => i === index ? { ...l, quantity: e.target.valueAsNumber } : l) })} /></label><button type="button" className="secondary" onClick={() => setBody({ ...body, ingredients: body.ingredients.filter((_, i) => i !== index) })}>Retirer {ingredient?.name ?? 'cet ingrédient'}</button></fieldset>; })}
      <button type="button" disabled={body.ingredients.length >= 100} onClick={() => setAdding(!adding)}>Ajouter un ingrédient</button>
      <label>Motif de modification<input required minLength={3} maxLength={500} value={body.reason ?? ''} onChange={e => setBody({ ...body, reason: e.target.value })} /></label>
      <button disabled={!body.ingredients.length}>Enregistrer la recette</button>
    </fieldset></form>
    {adding && !pending && !conflict && <ResourcePicker<Ingredient> path="/api/core/admin/ingredients" kitchen={kitchen} label="Rechercher un ingrédient" expired={expired} choose={ingredient => { if (ingredient.kitchenId !== kitchen || body.ingredients.some(l => l.ingredientId === ingredient.id)) { setError('Ingrédient déjà présent ou hors cuisine.'); return; } setCatalog(list => [...list.filter(i => i.id !== ingredient.id), ingredient]); setBody({ ...body, ingredients: [...body.ingredients, { ingredientId: ingredient.id, quantity: 1 }] }); setAdding(false); }} />}
    {pending && <button disabled={busy} onClick={() => void save()}>Reprendre la même recette</button>}
    <button className="secondary" disabled={busy} onClick={close}>{conflict ? 'Fermer et relire les recettes' : 'Fermer la recette'}</button>
  </section>;
}
