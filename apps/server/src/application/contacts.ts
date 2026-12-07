import { RawLibError } from 'raw_lib';
import type { PublicUser } from 'raw_lib/auth';
import type { ProfileRecord } from '../domain/identity.js';
import type { Database } from '../infrastructure/db.js';

export type ConnectionStatus = 'pending' | 'accepted' | 'blocked';

export type ConnectionRecord = {
  userA: string;
  userB: string;
  status: ConnectionStatus;
  requestedBy: string;
  createdAt: string;
  updatedAt: string;
};

export type ContactUser = {
  id: string;
  username: string;
  displayName?: string;
  avatarMediaId?: string;
};

export type ContactSnapshot = {
  accepted: ContactUser[];
  incoming: ContactUser[];
  outgoing: ContactUser[];
  blocked: ContactUser[];
};

const USERNAME = /^[A-Za-z0-9_.-]{2,64}$/;

function pair(left: string, right: string): [string, string] {
  return left < right ? [left, right] : [right, left];
}

function snapshotEntry(user: PublicUser, profile?: ProfileRecord): ContactUser {
  return {
    id: user.id,
    username: user.username ?? user.email ?? user.id,
    ...(profile?.displayName ? { displayName: profile.displayName } : {}),
    ...(profile?.avatarMediaId ? { avatarMediaId: profile.avatarMediaId } : {}),
  };
}

async function findUser(
  database: Database,
  input: { userId?: string; username?: string; email?: string },
): Promise<PublicUser> {
  const users = database.db.entity<PublicUser>('users');
  if (input.userId) {
    const result = await users.get({ id: input.userId });
    if (!result.ok) throw new RawLibError(result.error.code, result.error.message);
    if (!result.data) throw new RawLibError('NOT_FOUND', 'User not found');
    return result.data;
  }
  if (input.username) {
    if (!USERNAME.test(input.username)) {
      throw new RawLibError('VALIDATION_FAILED', 'Username is invalid');
    }
    const result = await users.list({ where: { username: input.username }, page: { limit: 1 } });
    if (!result.ok) throw new RawLibError(result.error.code, result.error.message);
    if (!result.data[0]) throw new RawLibError('NOT_FOUND', 'User not found');
    return result.data[0];
  }
  if (input.email) {
    const result = await users.list({ where: { email: input.email }, page: { limit: 1 } });
    if (!result.ok) throw new RawLibError(result.error.code, result.error.message);
    if (!result.data[0]) throw new RawLibError('NOT_FOUND', 'User not found');
    return result.data[0];
  }
  throw new RawLibError('VALIDATION_FAILED', 'Provide a userId, username, or email');
}

async function profilesFor(
  database: Database,
  userIds: string[],
): Promise<Map<string, ProfileRecord>> {
  if (userIds.length === 0) return new Map();
  const result = await database.db.entity<ProfileRecord>('profiles').list({
    where: { userId: { in: userIds } },
  });
  if (!result.ok) throw new RawLibError(result.error.code, result.error.message);
  return new Map(result.data.map((profile) => [profile.userId, profile]));
}

async function usersFor(database: Database, userIds: string[]): Promise<Map<string, PublicUser>> {
  if (userIds.length === 0) return new Map();
  const result = await database.db.entity<PublicUser>('users').list({
    where: { id: { in: userIds } },
  });
  if (!result.ok) throw new RawLibError(result.error.code, result.error.message);
  return new Map(result.data.map((user) => [user.id, user]));
}

export async function searchUsers(
  database: Database,
  currentUserId: string,
  query: string,
): Promise<ContactUser[]> {
  const term = query.trim();
  if (term.length < 2 || term.length > 320) {
    throw new RawLibError('VALIDATION_FAILED', 'Search query must be at least 2 characters');
  }
  const users = database.db.entity<PublicUser>('users');
  // v1 has a small user directory. Filter in application code so search is
  // case-insensitive and also matches display names. A dedicated normalized
  // search table/trigram index can replace this when the directory grows.
  const result = await users.list({ page: { limit: 1000 } });
  if (!result.ok) throw new RawLibError(result.error.code, result.error.message);

  const allProfiles = await profilesFor(
    database,
    result.data.map((user) => user.id),
  );
  const needle = term.toLowerCase();
  const scored = result.data
    .filter((user) => user.id !== currentUserId)
    .flatMap((user) => {
      const profile = allProfiles.get(user.id);
      const username = (user.username ?? '').toLowerCase();
      const email = (user.email ?? '').toLowerCase();
      const displayName = (profile?.displayName ?? '').toLowerCase();
      if (!username.includes(needle) && !email.includes(needle) && !displayName.includes(needle)) {
        return [];
      }
      const score =
        username === needle || email === needle
          ? 0
          : username.startsWith(needle) || displayName.startsWith(needle)
            ? 1
            : 2;
      return [{ user, score }];
    })
    .sort((left, right) => {
      if (left.score !== right.score) return left.score - right.score;
      return (left.user.username ?? '').localeCompare(right.user.username ?? '');
    })
    .slice(0, 20);

  return scored.map(({ user }) => snapshotEntry(user, allProfiles.get(user.id)));
}

async function listConnections(database: Database, userId: string): Promise<ConnectionRecord[]> {
  const result = await database.db.entity<ConnectionRecord>('connections').list({
    where: { $or: [{ userA: userId }, { userB: userId }] },
  });
  if (!result.ok) throw new RawLibError(result.error.code, result.error.message);
  return result.data;
}

/** Rejects access unless the two users are accepted contacts (or the same user). */
export async function assertAcceptedContact(
  database: Database,
  userId: string,
  targetId: string,
): Promise<void> {
  if (userId === targetId) return;
  const [userA, userB] = pair(userId, targetId);
  const existing = await database.db
    .entity<ConnectionRecord>('connections')
    .get({ where: { userA, userB } });
  if (!existing.ok) throw new RawLibError(existing.error.code, existing.error.message);
  if (existing.data?.status !== 'accepted') {
    throw new RawLibError('FORBIDDEN', 'You are not connected to this user');
  }
}

export async function listContacts(database: Database, userId: string): Promise<ContactSnapshot> {
  const connections = await listConnections(database, userId);
  const otherIds = connections.map((connection) =>
    connection.userA === userId ? connection.userB : connection.userA,
  );
  const [users, profiles] = await Promise.all([
    usersFor(database, otherIds),
    profilesFor(database, otherIds),
  ]);

  const snapshot: ContactSnapshot = {
    accepted: [],
    incoming: [],
    outgoing: [],
    blocked: [],
  };

  for (const connection of connections) {
    const otherId = connection.userA === userId ? connection.userB : connection.userA;
    const user = users.get(otherId);
    if (!user) continue;
    const entry = snapshotEntry(user, profiles.get(otherId));
    if (connection.status === 'accepted') {
      snapshot.accepted.push(entry);
    } else if (connection.status === 'blocked') {
      snapshot.blocked.push(entry);
    } else if (connection.requestedBy === userId) {
      snapshot.outgoing.push(entry);
    } else {
      snapshot.incoming.push(entry);
    }
  }
  return snapshot;
}

export async function requestContact(
  database: Database,
  userId: string,
  input: { userId?: string; username?: string; email?: string },
): Promise<{ status: ConnectionStatus }> {
  const target = await findUser(database, input);
  if (target.id === userId) {
    throw new RawLibError('VALIDATION_FAILED', 'You cannot add yourself');
  }
  const [userA, userB] = pair(userId, target.id);
  const connections = database.db.entity<ConnectionRecord>('connections');
  const existing = await connections.get({ where: { userA, userB } });
  if (!existing.ok) throw new RawLibError(existing.error.code, existing.error.message);

  const now = new Date().toISOString();
  if (existing.data) {
    if (existing.data.status === 'blocked') {
      throw new RawLibError('FORBIDDEN', 'This connection is blocked');
    }
    if (existing.data.status === 'accepted') return { status: 'accepted' };
    if (existing.data.requestedBy !== userId) {
      const updated = await connections.update({
        where: { userA, userB },
        data: { status: 'accepted', updatedAt: now },
      });
      if (!updated.ok) throw new RawLibError(updated.error.code, updated.error.message);
      return { status: 'accepted' };
    }
    return { status: 'pending' };
  }

  const created = await connections.create({
    data: {
      userA,
      userB,
      status: 'pending',
      requestedBy: userId,
      createdAt: now,
      updatedAt: now,
    },
  });
  if (!created.ok) throw new RawLibError(created.error.code, created.error.message);
  return { status: 'pending' };
}

export async function acceptContact(
  database: Database,
  userId: string,
  targetId: string,
): Promise<void> {
  const [userA, userB] = pair(userId, targetId);
  const connections = database.db.entity<ConnectionRecord>('connections');
  const existing = await connections.get({ where: { userA, userB } });
  if (!existing.ok) throw new RawLibError(existing.error.code, existing.error.message);
  if (!existing.data) throw new RawLibError('NOT_FOUND', 'Contact request not found');
  if (existing.data.status === 'blocked') {
    throw new RawLibError('FORBIDDEN', 'This connection is blocked');
  }
  if (existing.data.status === 'accepted') return;
  if (existing.data.requestedBy === userId) {
    throw new RawLibError('VALIDATION_FAILED', 'You cannot accept your own request');
  }
  const updated = await connections.update({
    where: { userA, userB },
    data: { status: 'accepted', updatedAt: new Date().toISOString() },
  });
  if (!updated.ok) throw new RawLibError(updated.error.code, updated.error.message);
}

export async function removeContact(
  database: Database,
  userId: string,
  targetId: string,
): Promise<void> {
  const [userA, userB] = pair(userId, targetId);
  const connections = database.db.entity<ConnectionRecord>('connections');
  const existing = await connections.get({ where: { userA, userB } });
  if (!existing.ok) throw new RawLibError(existing.error.code, existing.error.message);
  if (!existing.data) return;
  const removed = await connections.delete({ where: { userA, userB } });
  if (!removed.ok) throw new RawLibError(removed.error.code, removed.error.message);
}

export async function setBlocked(
  database: Database,
  userId: string,
  targetId: string,
  blocked: boolean,
): Promise<void> {
  if (targetId === userId) {
    throw new RawLibError('VALIDATION_FAILED', 'You cannot block yourself');
  }
  const [userA, userB] = pair(userId, targetId);
  const connections = database.db.entity<ConnectionRecord>('connections');
  const existing = await connections.get({ where: { userA, userB } });
  if (!existing.ok) throw new RawLibError(existing.error.code, existing.error.message);

  if (!blocked) {
    if (existing.data) {
      const removed = await connections.delete({ where: { userA, userB } });
      if (!removed.ok) throw new RawLibError(removed.error.code, removed.error.message);
    }
    return;
  }

  const now = new Date().toISOString();
  if (existing.data) {
    const updated = await connections.update({
      where: { userA, userB },
      data: { status: 'blocked', requestedBy: userId, updatedAt: now },
    });
    if (!updated.ok) throw new RawLibError(updated.error.code, updated.error.message);
  } else {
    const created = await connections.create({
      data: {
        userA,
        userB,
        status: 'blocked',
        requestedBy: userId,
        createdAt: now,
        updatedAt: now,
      },
    });
    if (!created.ok) throw new RawLibError(created.error.code, created.error.message);
  }
}
