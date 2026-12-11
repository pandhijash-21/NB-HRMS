import { prisma } from '../../config/prisma';
import {
  DEFAULT_MODULE_PREFS,
  PUSH_MODULES,
  kindToModule,
  type PushModule,
} from './pushKinds';
import {
  DEFAULT_QUIET_HOURS,
  shouldSuppressOsPush,
  type QuietHoursConfig,
} from './quietHours';

function mergeModules(raw: unknown): Record<PushModule, boolean> {
  const out = { ...DEFAULT_MODULE_PREFS };
  if (raw && typeof raw === 'object' && !Array.isArray(raw)) {
    for (const key of PUSH_MODULES) {
      if (Object.prototype.hasOwnProperty.call(raw, key)) {
        out[key] = Boolean((raw as Record<string, unknown>)[key]);
      }
    }
  }
  return out;
}

function rowToQuiet(row: {
  quietHoursEnabled: boolean;
  quietHoursStart: string;
  quietHoursEnd: string;
  timezone: string;
}): QuietHoursConfig {
  return {
    enabled: row.quietHoursEnabled,
    start: row.quietHoursStart || DEFAULT_QUIET_HOURS.start,
    end: row.quietHoursEnd || DEFAULT_QUIET_HOURS.end,
    timezone: row.timezone || DEFAULT_QUIET_HOURS.timezone,
  };
}

export const pushPreferencesService = {
  async getOrCreate(userId: string) {
    const existing = await prisma.notificationPreference.findUnique({ where: { userId } });
    if (existing) {
      return {
        ...existing,
        modules: mergeModules(existing.modules),
      };
    }
    const created = await prisma.notificationPreference.create({
      data: {
        userId,
        modules: DEFAULT_MODULE_PREFS,
        quietHoursEnabled: true,
        quietHoursStart: '22:00',
        quietHoursEnd: '07:00',
        timezone: 'Asia/Kolkata',
      },
    });
    return { ...created, modules: mergeModules(created.modules) };
  },

  async update(
    userId: string,
    input: {
      modules?: Partial<Record<PushModule, boolean>>;
      quietHoursEnabled?: boolean;
      quietHoursStart?: string;
      quietHoursEnd?: string;
      timezone?: string;
    },
  ) {
    const current = await this.getOrCreate(userId);
    const modules = mergeModules({
      ...current.modules,
      ...(input.modules || {}),
    });

    const quietHoursStart = input.quietHoursStart ?? current.quietHoursStart;
    const quietHoursEnd = input.quietHoursEnd ?? current.quietHoursEnd;
    if (!/^\d{1,2}:\d{2}$/.test(quietHoursStart) || !/^\d{1,2}:\d{2}$/.test(quietHoursEnd)) {
      throw Object.assign(new Error('quiet hours must be HH:mm'), { status: 400 });
    }

    const updated = await prisma.notificationPreference.update({
      where: { userId },
      data: {
        modules,
        quietHoursEnabled:
          input.quietHoursEnabled != null ? Boolean(input.quietHoursEnabled) : undefined,
        quietHoursStart,
        quietHoursEnd,
        timezone: input.timezone?.trim() || undefined,
      },
    });
    return { ...updated, modules: mergeModules(updated.modules) };
  },

  async isModuleEnabled(userId: string, kind: string): Promise<boolean> {
    const prefs = await this.getOrCreate(userId);
    const mod = kindToModule(kind);
    return prefs.modules[mod] !== false;
  },

  async shouldSendOsPush(userId: string, kind: string, now = new Date()): Promise<boolean> {
    const prefs = await this.getOrCreate(userId);
    const mod = kindToModule(kind);
    if (prefs.modules[mod] === false) return false;
    if (shouldSuppressOsPush(kind, rowToQuiet(prefs), now)) return false;
    return true;
  },

  async filterUsersForOsPush(userIds: string[], kind: string, now = new Date()): Promise<string[]> {
    const unique = [...new Set(userIds.filter(Boolean))];
    if (!unique.length) return [];
    const allowed: string[] = [];
    // Batch-load prefs; missing rows get defaults
    const rows = await prisma.notificationPreference.findMany({
      where: { userId: { in: unique } },
    });
    const byUser = new Map(rows.map((r) => [r.userId, r]));
    for (const userId of unique) {
      const row = byUser.get(userId);
      const modules = mergeModules(row?.modules);
      const mod = kindToModule(kind);
      if (modules[mod] === false) continue;
      const quiet: QuietHoursConfig = row
        ? rowToQuiet(row)
        : DEFAULT_QUIET_HOURS;
      if (shouldSuppressOsPush(kind, quiet, now)) continue;
      allowed.push(userId);
    }
    return allowed;
  },
};
