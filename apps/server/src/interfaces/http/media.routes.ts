import { type NextFunction, type Request, type Response, Router } from 'express';
import multer from 'multer';
import { RawLibError } from 'raw_lib';
import type { Auth } from 'raw_lib/auth';

import { createMedia, isRasterImageMime, readMedia } from '../../application/media.js';
import type { Database } from '../../infrastructure/db.js';
import type { MediaStorage } from '../../infrastructure/media-storage.js';

type MediaRouterOptions = {
  auth: Auth;
  database: Database;
  storage: MediaStorage;
};

function accessToken(req: Request): string | undefined {
  const authorization = req.get('authorization');
  if (!authorization?.toLowerCase().startsWith('bearer ')) return undefined;
  const token = authorization.slice(7).trim();
  return token.length > 0 ? token : undefined;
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

function statusFor(code: string): number {
  switch (code) {
    case 'VALIDATION_FAILED':
      return 400;
    case 'UNAUTHORIZED':
    case 'TOKEN_EXPIRED':
    case 'TOKEN_INVALID':
    case 'SESSION_REVOKED':
    case 'FINGERPRINT_MISMATCH':
      return 401;
    case 'FORBIDDEN':
      return 403;
    case 'NOT_FOUND':
      return 404;
    case 'RATE_LIMITED':
      return 429;
    default:
      return 500;
  }
}

function stringField(value: unknown, name: string): string {
  if (typeof value !== 'string' || value.trim().length === 0) {
    throw new RawLibError('VALIDATION_FAILED', `${name} is required`);
  }
  return value.trim();
}

export function createMediaRouter({ auth, database, storage }: MediaRouterOptions): Router {
  const router = Router();
  const upload = multer({
    storage: multer.memoryStorage(),
    limits: { fileSize: 25 * 1024 * 1024, files: 1 },
  });

  const requireUser = async (req: Request, res: Response, next: NextFunction) => {
    const token = accessToken(req);
    if (!token) {
      res.status(401).json({
        error: { code: 'UNAUTHORIZED', message: 'A bearer token is required' },
      });
      return;
    }
    const result = await auth.verify({ accessToken: token, device: deviceFromRequest(req) });
    if (!result.ok) {
      res.status(statusFor(result.error.code)).json({ error: result.error });
      return;
    }
    res.locals.user = result.data.user;
    next();
  };

  router.post('/', requireUser, upload.single('file'), async (req, res) => {
    try {
      const user = res.locals.user as { id: string };
      if (!req.file?.buffer?.length) {
        throw new RawLibError('VALIDATION_FAILED', 'A media file is required');
      }
      const kind = stringField(req.body.kind, 'kind');
      if (kind !== 'avatar' && kind !== 'chat') {
        throw new RawLibError('VALIDATION_FAILED', '`kind` must be avatar or chat');
      }
      const mimeType = stringField(req.body.mimeType, 'mimeType');
      const recipientUserId =
        typeof req.body.recipientUserId === 'string' && req.body.recipientUserId.length > 0
          ? req.body.recipientUserId
          : undefined;
      const record = await createMedia(database, storage, user.id, {
        kind,
        mimeType,
        bytes: req.file.buffer,
        ...(recipientUserId ? { recipientUserId } : {}),
      });
      res.status(201).json({
        id: record.id,
        kind: record.kind,
        mimeType: record.mimeType,
        size: record.size,
        sha256: record.sha256,
        createdAt: record.createdAt,
      });
    } catch (error) {
      if (error instanceof RawLibError) {
        res.status(statusFor(error.code)).json({ error: error.toJSON() });
        return;
      }
      req.log?.error({ err: error }, 'media upload failed');
      res.status(500).json({
        error: { code: 'INTERNAL_ERROR', message: 'Media upload failed' },
      });
    }
  });

  router.get('/:id', requireUser, async (req, res) => {
    try {
      const user = res.locals.user as { id: string };
      const rawId = req.params.id;
      const mediaId = Array.isArray(rawId) ? rawId[0] : rawId;
      if (!mediaId) {
        throw new RawLibError('VALIDATION_FAILED', '`mediaId` is required');
      }
      const { record, bytes } = await readMedia(database, storage, mediaId, user.id);
      // Legacy avatar rows may predate the raster-only upload check; only serve
      // an avatar inline when its stored type is still a safe raster image.
      const inlineAvatar = record.kind === 'avatar' && isRasterImageMime(record.mimeType);
      res.setHeader('Content-Type', inlineAvatar ? record.mimeType : 'application/octet-stream');
      res.setHeader('Content-Length', String(bytes.length));
      res.setHeader('Cache-Control', 'private, max-age=300');
      // Blobs are opaque or verified raster images. Never let a browser sniff
      // a different type or execute a media response as a document.
      res.setHeader('X-Content-Type-Options', 'nosniff');
      res.setHeader('Content-Security-Policy', "default-src 'none'; sandbox");
      res.setHeader('Content-Disposition', inlineAvatar ? 'inline' : 'attachment');
      res.send(bytes);
    } catch (error) {
      if (error instanceof RawLibError) {
        res.status(statusFor(error.code)).json({ error: error.toJSON() });
        return;
      }
      req.log?.error({ err: error }, 'media download failed');
      res.status(500).json({
        error: { code: 'INTERNAL_ERROR', message: 'Media download failed' },
      });
    }
  });

  router.use((error: unknown, _req: Request, res: Response, next: NextFunction) => {
    if (error instanceof multer.MulterError) {
      res.status(400).json({
        error: {
          code: 'VALIDATION_FAILED',
          message:
            error.code === 'LIMIT_FILE_SIZE' ? 'Media file is too large' : 'Invalid media upload',
        },
      });
      return;
    }
    next(error);
  });

  return router;
}
