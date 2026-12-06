import { once } from 'node:events';
import { Readable } from 'node:stream';

import type {
  Express,
  Request as ExpressRequest,
  Response as ExpressResponse,
  NextFunction,
} from 'express';

type FetchHandler = (request: Request) => Promise<Response>;

/**
 * Bridges Express's Node request/response pair to the Web `Request`/`Response`
 * shape used by raw_lib's HTTP and SSE handlers.
 *
 * This is intentionally small: raw_lib owns HTTP semantics, Express owns
 * routing, middleware, and process lifecycle. The adapter preserves streaming,
 * multiple `Set-Cookie` headers, and client aborts.
 */
export function mountFetchHandler(app: Express, path: string, handler: FetchHandler): void {
  app.all(path, (req: ExpressRequest, res: ExpressResponse, next: NextFunction) => {
    const controller = new AbortController();
    const abort = (): void => controller.abort();
    const onClose = (): void => {
      if (!res.writableEnded) abort();
    };

    req.once('aborted', abort);
    res.once('close', onClose);

    handleFetch(req, res, handler, controller.signal).catch((error: unknown) => {
      if (res.headersSent) {
        res.destroy(error instanceof Error ? error : undefined);
        return;
      }
      next(error);
    });
  });
}

export async function handleFetch(
  req: ExpressRequest,
  res: ExpressResponse,
  handler: FetchHandler,
  signal: AbortSignal,
): Promise<void> {
  const request = toFetchRequest(req, signal);
  const response = await handler(request);
  await writeFetchResponse(res, response);
}

export function toFetchRequest(req: ExpressRequest, signal: AbortSignal): Request {
  const protocol = req.protocol || 'http';
  const host = req.get('host') ?? '127.0.0.1';
  const url = new URL(req.originalUrl || req.url, `${protocol}://${host}`);

  const headers = new Headers();
  for (const [name, value] of Object.entries(req.headers)) {
    if (value === undefined) continue;
    if (Array.isArray(value)) {
      for (const item of value) headers.append(name, item);
    } else {
      headers.set(name, value);
    }
  }

  const method = (req.method ?? 'GET').toUpperCase();
  const body =
    method === 'GET' || method === 'HEAD'
      ? undefined
      : (Readable.toWeb(req) as unknown as ReadableStream<Uint8Array>);

  return new Request(url, {
    method,
    headers,
    signal,
    ...(body ? { body, duplex: 'half' } : {}),
  } as RequestInit);
}

export async function writeFetchResponse(res: ExpressResponse, response: Response): Promise<void> {
  if (res.headersSent || res.destroyed) return;

  res.status(response.status);

  const cookies = (
    response.headers as Headers & { getSetCookie?: () => string[] }
  ).getSetCookie?.();
  if (cookies && cookies.length > 0) {
    res.setHeader('set-cookie', cookies);
  }
  response.headers.forEach((value, name) => {
    if (name.toLowerCase() !== 'set-cookie') res.setHeader(name, value);
  });

  if (!response.body || response.status === 204 || response.status === 304) {
    res.end();
    return;
  }
  res.flushHeaders();

  const reader = response.body.getReader();
  try {
    while (true) {
      const { done, value } = await reader.read();
      if (done || res.destroyed) break;
      const writable = res.write(Buffer.from(value));
      if (!writable) {
        await waitForDrain(res);
      }
    }
    if (!res.destroyed) res.end();
  } finally {
    reader.releaseLock();
  }
}

async function waitForDrain(res: ExpressResponse): Promise<void> {
  if (res.destroyed) return;
  await Promise.race([once(res, 'drain'), once(res, 'close')]);
}
