export class RequestError extends Error {
  constructor(
    readonly status: number,
    message: string,
  ) {
    super(message);
  }
}
export async function request<T>(
  url: string,
  options?: RequestInit,
): Promise<T> {
  const r = await fetch(url, {
    ...options,
    cache: "no-store",
    signal: AbortSignal.timeout(45000),
  });
  const body = await r.json();
  if (!r.ok)
    throw new RequestError(
      r.status,
      body.error?.message ?? "Service indisponible.",
    );
  return body.data as T;
}
