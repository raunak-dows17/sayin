# ADR 0003 — Express + Rawly Fetch bridge

- Status: accepted
- Date: 2026-12-06

## Context

`raw_lib` exposes Web-standard `Request`/`Response` handlers. Express exposes Node request/response
objects. We need streaming SSE, aborts, and cookies without giving up Express middleware.

## Decision

- Express owns routing, security headers, rate limiting, and process lifecycle.
- A small adapter converts Express requests to Fetch requests and writes Fetch responses back.
- Rawly/SSE routes mount before any JSON body parser.
- WebSocket attaches to the same Node HTTP server.
- Tests exercise a real HTTP query and a real SSE stream through the adapter.

## Consequences

- The adapter is a `raw_lib` integration surface; findings are tracked privately and upstreamed.
- If the bridge grows complex, move it into `raw_lib/rawly/node`.
