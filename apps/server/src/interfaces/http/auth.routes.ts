import { type Request, type Response, Router } from 'express';
import type { RawLibErrorShape } from 'raw_lib';
import type { Auth } from 'raw_lib/auth';
import { parseDeviceInput, registerDevice, upsertProfile } from '../../application/identity.js';
import type { Database } from '../../infrastructure/db.js';

type AuthRouterOptions = {
  auth: Auth;
  database: Database;
};

function statusFor(code: string): number {
  switch (code) {
    case 'VALIDATION_FAILED':
      return 400;
    case 'UNAUTHORIZED':
    case 'INVALID_CREDENTIALS':
    case 'TOKEN_EXPIRED':
    case 'TOKEN_INVALID':
    case 'SESSION_REVOKED':
    case 'FINGERPRINT_MISMATCH':
      return 401;
    case 'FORBIDDEN':
      return 403;
    case 'NOT_FOUND':
      return 404;
    case 'CONFLICT':
      return 409;
    case 'RATE_LIMITED':
      return 429;
    default:
      return 500;
  }
}

function sendError(res: Response, error: RawLibErrorShape): void {
  res.status(statusFor(error.code)).json({ error });
}

function stringField(value: unknown, name: string, max = 320): string {
  if (typeof value !== 'string' || value.trim().length === 0) {
    throw new Error(`${name} is required`);
  }
  if (value.length > max) throw new Error(`${name} is too long`);
  return value.trim();
}

function passwordField(value: unknown): string {
  if (typeof value !== 'string' || value.length === 0) {
    throw new Error('password is required');
  }
  if (value.length > 1024) throw new Error('password is too long');
  return value;
}

function deviceFromRequest(req: Request) {
  const deviceId = req.get('x-device-id')?.trim();
  const userAgent = req.get('user-agent');
  return {
    ...(deviceId ? { deviceId } : {}),
    ...(userAgent ? { userAgent } : {}),
    ...(req.ip ? { ip: req.ip } : {}),
  };
}

function accessToken(req: Request): string | undefined {
  const authorization = req.get('authorization');
  if (!authorization?.toLowerCase().startsWith('bearer ')) return undefined;
  const token = authorization.slice(7).trim();
  return token.length > 0 ? token : undefined;
}

export function createAuthRouter({ auth, database }: AuthRouterOptions): Router {
  const router = Router();

  router.post('/register', async (req, res) => {
    try {
      const body = req.body as Record<string, unknown>;
      const email = stringField(body.email, 'email');
      const username = stringField(body.username, 'username', 64);
      const password = passwordField(body.password);
      const displayName = typeof body.displayName === 'string' ? body.displayName : undefined;
      const device =
        body.device === undefined
          ? undefined
          : parseDeviceInput({
              ...(body.device as Record<string, unknown>),
              ...(body.keyBackup !== undefined ? { keyBackup: body.keyBackup } : {}),
            });

      const result = await auth.register({
        email,
        username,
        password,
        device: deviceFromRequest(req),
      });
      if (!result.ok) {
        sendError(res, result.error);
        return;
      }

      try {
        await upsertProfile(database, result.data.user.id, displayName);
        if (device) await registerDevice(database, result.data.user.id, device);
      } catch (error) {
        req.log?.error({ err: error }, 'account created but identity setup failed');
        res.status(201).json({
          ...result.data,
          identitySetup: 'pending',
        });
        return;
      }

      res.status(201).json(result.data);
    } catch (error) {
      res.status(400).json({
        error: {
          code: 'VALIDATION_FAILED',
          message: error instanceof Error ? error.message : 'Invalid registration body',
        },
      });
    }
  });

  router.post('/login', async (req, res) => {
    try {
      const body = req.body as Record<string, unknown>;
      const identifier = body.identifier ?? body.email ?? body.username;
      if (typeof identifier !== 'string' || identifier.trim().length === 0) {
        throw new Error('identifier is required');
      }
      const password = passwordField(body.password);

      const result = await auth.login.password({
        identifier: identifier.trim(),
        password,
        device: deviceFromRequest(req),
      });
      if (!result.ok) {
        sendError(res, result.error);
        return;
      }
      res.json(result.data);
    } catch (error) {
      res.status(400).json({
        error: {
          code: 'VALIDATION_FAILED',
          message: error instanceof Error ? error.message : 'Invalid login body',
        },
      });
    }
  });

  router.post('/refresh', async (req, res) => {
    try {
      const body = req.body as Record<string, unknown>;
      const refreshToken = stringField(body.refreshToken, 'refreshToken', 4096);
      const result = await auth.refresh({
        refreshToken,
        device: deviceFromRequest(req),
      });
      if (!result.ok) {
        sendError(res, result.error);
        return;
      }
      res.json(result.data);
    } catch (error) {
      res.status(400).json({
        error: {
          code: 'VALIDATION_FAILED',
          message: error instanceof Error ? error.message : 'Invalid refresh body',
        },
      });
    }
  });

  router.post('/logout', async (req, res) => {
    try {
      const body = req.body as Record<string, unknown>;
      const refreshToken = typeof body.refreshToken === 'string' ? body.refreshToken : undefined;
      if (!refreshToken) {
        res.status(400).json({
          error: { code: 'VALIDATION_FAILED', message: 'refreshToken is required' },
        });
        return;
      }
      const result = await auth.logout({ refreshToken });
      if (!result.ok) {
        sendError(res, result.error);
        return;
      }
      res.json(result.data);
    } catch (error) {
      res.status(400).json({
        error: {
          code: 'VALIDATION_FAILED',
          message: error instanceof Error ? error.message : 'Invalid logout body',
        },
      });
    }
  });

  router.get('/me', async (req, res) => {
    const token = accessToken(req);
    if (!token) {
      res.status(401).json({
        error: { code: 'UNAUTHORIZED', message: 'A bearer token is required' },
      });
      return;
    }
    const result = await auth.verify({ accessToken: token, device: deviceFromRequest(req) });
    if (!result.ok) {
      sendError(res, result.error);
      return;
    }
    res.json({ user: result.data.user, session: result.data.session });
  });

  return router;
}
