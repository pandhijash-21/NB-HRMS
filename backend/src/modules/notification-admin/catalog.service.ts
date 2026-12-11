import { prisma } from '../../config/prisma';
import type { NotifyChannel } from './catalog.types';
import { kindToCatalogKey } from './catalog.types';

type CacheEntry = {
  at: number;
  byKey: Map<
    string,
    {
      id: string;
      key: string;
      enabledInbox: boolean;
      enabledPush: boolean;
      enabledEmail: boolean;
      requiredModule: string | null;
    }
  >;
};

const CACHE_TTL_MS = 30_000;
let cache: CacheEntry | null = null;

function invalidateCache() {
  cache = null;
}

async function loadCache(): Promise<CacheEntry> {
  if (cache && Date.now() - cache.at < CACHE_TTL_MS) return cache;
  const rows = await prisma.notificationTypeSetting.findMany({
    select: {
      id: true,
      key: true,
      enabledInbox: true,
      enabledPush: true,
      enabledEmail: true,
      requiredModule: true,
    },
  });
  const byKey = new Map(rows.map((r) => [r.key, r]));
  cache = { at: Date.now(), byKey };
  return cache;
}

const EMAIL_RE = /^[^\s@]+@[^\s@]+\.[^\s@]+$/i;

export const notificationCatalogService = {
  invalidateCache,

  async listAll() {
    return prisma.notificationTypeSetting.findMany({
      include: {
        recipients: { orderBy: { createdAt: 'asc' } },
      },
      orderBy: [{ category: 'asc' }, { sortOrder: 'asc' }],
    });
  },

  async isChannelEnabled(catalogKey: string | null, channel: NotifyChannel): Promise<boolean> {
    if (!catalogKey) return true; // unknown kinds: allow (safe fallback)
    try {
      const c = await loadCache();
      const row = c.byKey.get(catalogKey);
      if (!row) return true; // missing seed row → don't break senders
      if (channel === 'inbox') return row.enabledInbox;
      if (channel === 'push') return row.enabledPush;
      return row.enabledEmail;
    } catch {
      return true;
    }
  },

  async isChannelEnabledForKind(kind: string, channel: NotifyChannel): Promise<boolean> {
    return this.isChannelEnabled(kindToCatalogKey(kind), channel);
  },

  async updateChannels(
    key: string,
    actorUserId: string,
    input: { enabledInbox?: boolean; enabledPush?: boolean; enabledEmail?: boolean },
  ) {
    const existing = await prisma.notificationTypeSetting.findUnique({ where: { key } });
    if (!existing) throw Object.assign(new Error('Unknown notification type'), { status: 404 });

    const before = {
      enabledInbox: existing.enabledInbox,
      enabledPush: existing.enabledPush,
      enabledEmail: existing.enabledEmail,
    };
    const updated = await prisma.notificationTypeSetting.update({
      where: { key },
      data: {
        enabledInbox: input.enabledInbox != null ? Boolean(input.enabledInbox) : undefined,
        enabledPush: input.enabledPush != null ? Boolean(input.enabledPush) : undefined,
        enabledEmail: input.enabledEmail != null ? Boolean(input.enabledEmail) : undefined,
      },
    });
    await prisma.notificationSettingsAudit.create({
      data: {
        settingId: updated.id,
        settingKey: key,
        actorUserId,
        action: 'update_channels',
        beforeJson: before,
        afterJson: {
          enabledInbox: updated.enabledInbox,
          enabledPush: updated.enabledPush,
          enabledEmail: updated.enabledEmail,
        },
      },
    });
    invalidateCache();
    return updated;
  },

  async addRecipient(
    key: string,
    actorUserId: string,
    input: { kind: string; value: string },
  ) {
    const setting = await prisma.notificationTypeSetting.findUnique({ where: { key } });
    if (!setting) throw Object.assign(new Error('Unknown notification type'), { status: 404 });

    const kind = String(input.kind || '').trim().toLowerCase();
    let value = String(input.value || '').trim();
    if (!['email', 'user', 'role'].includes(kind)) {
      throw Object.assign(new Error('kind must be email, user, or role'), { status: 400 });
    }
    if (!value) throw Object.assign(new Error('value is required'), { status: 400 });
    if (kind === 'email') {
      value = value.toLowerCase();
      if (!EMAIL_RE.test(value)) {
        throw Object.assign(new Error('Invalid email address'), { status: 400 });
      }
    }
    if (kind === 'role') value = value.toUpperCase();

    try {
      const row = await prisma.notificationTypeRecipient.create({
        data: {
          settingId: setting.id,
          kind,
          value,
          createdBy: actorUserId,
        },
      });
      await prisma.notificationSettingsAudit.create({
        data: {
          settingId: setting.id,
          settingKey: key,
          actorUserId,
          action: 'add_recipient',
          afterJson: { kind, value },
        },
      });
      invalidateCache();
      return row;
    } catch (err: unknown) {
      if ((err as { code?: string })?.code === 'P2002') {
        throw Object.assign(new Error('Recipient already exists'), { status: 409 });
      }
      throw err;
    }
  },

  async removeRecipient(key: string, recipientId: string, actorUserId: string) {
    const setting = await prisma.notificationTypeSetting.findUnique({ where: { key } });
    if (!setting) throw Object.assign(new Error('Unknown notification type'), { status: 404 });
    const row = await prisma.notificationTypeRecipient.findFirst({
      where: { id: recipientId, settingId: setting.id },
    });
    if (!row) throw Object.assign(new Error('Recipient not found'), { status: 404 });
    await prisma.notificationTypeRecipient.delete({ where: { id: row.id } });
    await prisma.notificationSettingsAudit.create({
      data: {
        settingId: setting.id,
        settingKey: key,
        actorUserId,
        action: 'remove_recipient',
        beforeJson: { kind: row.kind, value: row.value },
      },
    });
    invalidateCache();
    return { ok: true };
  },

  async listAudits(limit = 50) {
    return prisma.notificationSettingsAudit.findMany({
      orderBy: { createdAt: 'desc' },
      take: Math.min(Math.max(limit, 1), 200),
    });
  },

  /** Resolve extra userIds from catalog recipients (user + role expansions). */
  async resolveExtraUserIds(catalogKey: string): Promise<string[]> {
    const setting = await prisma.notificationTypeSetting.findUnique({
      where: { key: catalogKey },
      include: { recipients: true },
    });
    if (!setting) return [];
    const userIds = new Set<string>();
    const roleNames: string[] = [];
    for (const r of setting.recipients) {
      if (r.kind === 'user') userIds.add(r.value);
      if (r.kind === 'role') roleNames.push(r.value);
    }
    if (roleNames.length) {
      const users = await prisma.user.findMany({
        where: {
          isActive: true,
          deletedAt: null,
          role: { name: { in: roleNames, mode: 'insensitive' } },
        },
        select: { id: true },
        take: 500,
      });
      for (const u of users) userIds.add(u.id);
    }
    return [...userIds];
  },

  async resolveExtraEmails(catalogKey: string): Promise<string[]> {
    const setting = await prisma.notificationTypeSetting.findUnique({
      where: { key: catalogKey },
      include: { recipients: { where: { kind: 'email' } } },
    });
    if (!setting) return [];
    return [...new Set(setting.recipients.map((r) => r.value.toLowerCase()))];
  },
};
