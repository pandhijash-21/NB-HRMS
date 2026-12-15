import { prisma } from '../../config/prisma';
import {
  hasCompanyAdminPrivileges,
  isSuperAdminRole,
} from '../auth/permissions-map';
import { notifyUsers } from '../push/notifyUsers';

export type BroadcastActor = {
  id: string;
  role?: string | null;
  companyAdminGranted?: boolean | null;
  subOrganization?: string | null;
};

function canBroadcast(actor: BroadcastActor): boolean {
  return (
    isSuperAdminRole(actor.role) ||
    hasCompanyAdminPrivileges(actor.role, actor.companyAdminGranted)
  );
}

async function resolveAudienceUserIds(actor: BroadcastActor): Promise<string[]> {
  if (isSuperAdminRole(actor.role)) {
    const rows = await prisma.user.findMany({
      where: { isActive: true, deletedAt: null },
      select: { id: true },
    });
    return rows.map((r) => r.id);
  }

  const org = String(actor.subOrganization ?? '').trim();
  if (!org) {
    throw new Error('Your account is not linked to a company. Cannot broadcast.');
  }

  const rows = await prisma.user.findMany({
    where: {
      isActive: true,
      deletedAt: null,
      subOrganization: { equals: org, mode: 'insensitive' },
    },
    select: { id: true },
  });
  return rows.map((r) => r.id);
}

export const notificationsService = {
  canBroadcast,

  async listForUser(userId: string, limit = 50) {
    const take = Math.min(Math.max(Number(limit) || 50, 1), 100);
    return prisma.userNotification.findMany({
      where: { userId },
      orderBy: { createdAt: 'desc' },
      take,
    });
  },

  async unreadCount(userId: string) {
    return prisma.userNotification.count({
      where: { userId, readAt: null },
    });
  },

  async markRead(userId: string, id: string) {
    const row = await prisma.userNotification.findFirst({
      where: { id, userId },
    });
    if (!row) throw new Error('Notification not found');
    if (row.readAt) return row;
    return prisma.userNotification.update({
      where: { id },
      data: { readAt: new Date() },
    });
  },

  async markAllRead(userId: string) {
    await prisma.userNotification.updateMany({
      where: { userId, readAt: null },
      data: { readAt: new Date() },
    });
    return { ok: true };
  },

  async broadcast(
    actor: BroadcastActor,
    input: { title: string; body: string; path?: string | null },
  ) {
    if (!canBroadcast(actor)) {
      throw Object.assign(new Error('Only System Admin can send company notifications'), {
        status: 403,
      });
    }

    const title = String(input.title ?? '').trim();
    const body = String(input.body ?? '').trim();
    if (title.length < 2) throw new Error('Title is required');
    if (body.length < 2) throw new Error('Message is required');
    if (title.length > 120) throw new Error('Title is too long (max 120)');
    if (body.length > 4000) throw new Error('Message is too long (max 4000)');

    const audience = await resolveAudienceUserIds(actor);
    const recipients = audience.filter((id) => id && id !== actor.id);
    if (recipients.length === 0) {
      throw new Error('No employees found to notify in your company.');
    }

    const path = input.path?.trim() || '/notifications';
    const kind = 'announce';

    await notifyUsers({
      userIds: recipients,
      title,
      body,
      kind,
      path,
      senderId: actor.id,
      persist: true,
      socket: true,
      push: true,
    });

    return {
      sent: recipients.length,
      title,
      body,
      path,
    };
  },

  async broadcastRich(
    actor: BroadcastActor,
    input: {
      displayType?: 'standard' | 'banner' | 'multi_slide' | 'alert';
      deliveryMode?: 'push_and_inapp' | 'email_only' | 'both';
      title: string;
      subtitle?: string;
      body: string;
      badge?: string;
      accentColor?: string;
      bannerImageUrl?: string;
      ctaLabel?: string;
      ctaPath?: string;
      slides?: Array<{
        title: string;
        body: string;
        imageUrl?: string;
        ctaLabel?: string;
        ctaPath?: string;
      }>;
      audience?: 'all' | 'roles' | 'users' | 'partners' | 'audience_list';
      roleNames?: string[];
      userIds?: string[];
      partnerRoles?: string[];
      partnerIds?: string[];
      audienceListIds?: string[];
      extraEmails?: string[];
      saveAsListName?: string;
    },
  ) {
    if (!canBroadcast(actor)) {
      throw Object.assign(new Error('Only System Admin can send dynamic notifications & mails'), {
        status: 403,
      });
    }

    const title = String(input.title ?? '').trim();
    const body = String(input.body ?? '').trim();
    if (title.length < 2) throw new Error('Title is required');
    if (body.length < 2) throw new Error('Message is required');

    const displayType = input.displayType || 'standard';
    const deliveryMode = input.deliveryMode || 'both';
    const slides = Array.isArray(input.slides)
      ? input.slides
          .map((s) => ({
            title: String(s?.title || '').trim(),
            body: String(s?.body || '').trim(),
            imageUrl: s?.imageUrl?.trim() || null,
            ctaLabel: s?.ctaLabel?.trim() || null,
            ctaPath: s?.ctaPath?.trim() || null,
          }))
          .filter((s) => s.title.length > 0 || s.body.length > 0)
      : [];

    let recipients: string[] = [];
    const targetedEmails: string[] = [];

    if (input.audience === 'users' && Array.isArray(input.userIds) && input.userIds.length) {
      recipients = [...new Set(input.userIds.filter(Boolean))];
    } else if (input.audience === 'roles' && Array.isArray(input.roleNames) && input.roleNames.length) {
      const rows = await prisma.user.findMany({
        where: {
          isActive: true,
          deletedAt: null,
          role: { name: { in: input.roleNames.map((r) => r.trim().toUpperCase()) } },
        },
        select: { id: true },
      });
      recipients = rows.map((r) => r.id);
    } else if (input.audience === 'partners') {
      const { hubApiService } = await import('../hub/hub.service');
      const allPartners = await hubApiService.listChannelPartners().catch(() => []);
      const wantedRoles = (input.partnerRoles || [])
        .map((r) => String(r || '').trim().toUpperCase())
        .filter(Boolean);
      const wantedIds = new Set((input.partnerIds || []).map((id) => String(id || '').trim()).filter(Boolean));
      const matchedPartners = allPartners.filter((p) => {
        if (wantedIds.size > 0) return wantedIds.has(p.id);
        if (wantedRoles.length === 0 || wantedRoles.includes('ALL')) return true;
        return wantedRoles.includes(String((p as any).role || 'CP').toUpperCase());
      });
      for (const p of matchedPartners) {
        const em = (p.email || '').trim().toLowerCase();
        if (em && em.includes('@')) targetedEmails.push(em);
      }
      if (targetedEmails.length > 0) {
        const partnerUsers = await prisma.user.findMany({
          where: {
            isActive: true,
            deletedAt: null,
            OR: [
              { username: { in: targetedEmails, mode: 'insensitive' } },
              {
                employee: {
                  addresses: {
                    some: {
                      OR: [
                        { personalEmail: { in: targetedEmails, mode: 'insensitive' } },
                        { instituteEmail: { in: targetedEmails, mode: 'insensitive' } },
                      ],
                    },
                  },
                },
              },
            ],
          },
          select: { id: true },
        });
        recipients = partnerUsers.map((u) => u.id);
      }
    } else if (input.audience === 'audience_list' && Array.isArray(input.audienceListIds) && input.audienceListIds.length) {
      const members = await (prisma as any).notificationAudienceMember.findMany({
        where: { listId: { in: input.audienceListIds } },
      });
      for (const m of members) {
        if (m.userId) recipients.push(String(m.userId));
        if (m.email && String(m.email).includes('@')) targetedEmails.push(String(m.email).trim().toLowerCase());
      }
      recipients = [...new Set(recipients)];
    } else {
      recipients = (await resolveAudienceUserIds(actor)).filter((id) => id && id !== actor.id);
    }

    const extraEmails = (input.extraEmails || [])
      .map((e) => e.trim().toLowerCase())
      .filter((e) => /^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(e));
    const combinedExternalEmails = [...new Set([...targetedEmails, ...extraEmails])];

    if (recipients.length === 0 && combinedExternalEmails.length === 0) {
      throw new Error('No recipients matched the selected audience.');
    }

    if (input.saveAsListName && input.saveAsListName.trim().length >= 2 && combinedExternalEmails.length > 0) {
      await this.createAudienceList(actor, {
        name: input.saveAsListName.trim(),
        members: combinedExternalEmails.map((email) => ({ email, sourceType: 'MANUAL' })),
      }).catch(() => {});
    }

    const kindMap: Record<string, string> = {
      banner: 'announce_banner',
      multi_slide: 'announce_multi_slide',
      alert: 'announce_alert',
      standard: 'announce',
    };
    const kind = kindMap[displayType] || 'announce';
    const ctaPath = input.ctaPath?.trim() || '/notifications';

    let pushSent = 0;
    if ((deliveryMode === 'push_and_inapp' || deliveryMode === 'both') && recipients.length > 0) {
      const richPayload = {
        displayType,
        badge: input.badge?.trim() || null,
        accentColor: input.accentColor?.trim() || null,
        bannerImageUrl: input.bannerImageUrl?.trim() || null,
        ctaLabel: input.ctaLabel?.trim() || null,
        ctaPath,
        slides,
      };
      // Encode rich payload cleanly in path query when banner/multi_slide so in-app host renders it
      const encodedRich =
        displayType === 'banner' ||
        displayType === 'multi_slide' ||
        Boolean(input.bannerImageUrl?.trim()) ||
        Boolean(input.badge?.trim()) ||
        Boolean(input.ctaLabel?.trim())
          ? `${ctaPath}${ctaPath.includes('?') ? '&' : '?'}__rich=${encodeURIComponent(JSON.stringify(richPayload))}`
          : ctaPath;

      const res = await notifyUsers({
        userIds: recipients,
        title,
        body,
        kind,
        path: encodedRich,
        senderId: actor.id,
        persist: true,
        socket: true,
        push: true,
        catalogKey: 'announce',
      });
      pushSent = res.recipients;
    }

    let emailSent = 0;
    if (deliveryMode === 'email_only' || deliveryMode === 'both') {
      const empUsers = recipients.length
        ? await prisma.user.findMany({
            where: { id: { in: recipients } },
            select: {
              employee: {
                select: {
                  addresses: {
                    select: { personalEmail: true, instituteEmail: true },
                    take: 2,
                  },
                },
              },
            },
          })
        : [];
      const resolvedEmails = empUsers
        .flatMap((u) => u.employee?.addresses || [])
        .flatMap((a) => [a.instituteEmail, a.personalEmail])
        .filter((e): e is string => Boolean(e && e.includes('@')));
      const allEmails = [...new Set([...resolvedEmails, ...combinedExternalEmails])];
      if (allEmails.length > 0) {
        const { sendDynamicCampaignEmail } = await import('../../utils/mailer');
        const { env } = await import('../../config/env');
        const base = (env.FRONTEND_URL || '').replace(/\/+$/, '');
        const mailRes = await sendDynamicCampaignEmail({
          to: allEmails,
          subject: title,
          badge: input.badge?.trim() || 'NB INFRA PROJECTS LTD.',
          title,
          subtitle: input.subtitle?.trim() || undefined,
          body,
          bannerImageUrl: input.bannerImageUrl?.trim() || null,
          slides: slides.map((s) => ({
            title: s.title,
            body: s.body,
            imageUrl: s.imageUrl,
            ctaLabel: s.ctaLabel,
            ctaUrl: s.ctaPath ? (s.ctaPath.startsWith('http') ? s.ctaPath : `${base}${s.ctaPath}`) : null,
          })),
          ctaLabel: input.ctaLabel?.trim() || 'Open in NB CRM',
          ctaUrl: ctaPath.startsWith('http') ? ctaPath : `${base}${ctaPath}`,
          accentColor: input.accentColor?.trim() || undefined,
        });
        emailSent = mailRes.sent;
      }
    }

    return {
      ok: true,
      displayType,
      deliveryMode,
      pushSent,
      emailSent,
    };
  },

  async listUsersForTargeting(actor: BroadcastActor) {
    if (!canBroadcast(actor)) {
      throw Object.assign(new Error('Only System Admin can list users for targeting'), { status: 403 });
    }
    const users = await prisma.user.findMany({
      where: { isActive: true, deletedAt: null },
      select: {
        id: true,
        username: true,
        role: { select: { name: true } },
        employee: {
          select: {
            generalInfo: { select: { fullName: true, employeeCode: true } },
            addresses: {
              select: { instituteEmail: true, personalEmail: true },
              take: 2,
            },
          },
        },
      },
      orderBy: { username: 'asc' },
      take: 500,
    });
    return users.map((u) => {
      const addrs = u.employee?.addresses || [];
      const email =
        addrs.map((a) => a.instituteEmail).find((e) => e && e.includes('@')) ||
        addrs.map((a) => a.personalEmail).find((e) => e && e.includes('@')) ||
        (u.username && u.username.includes('@') ? u.username : '');
      return {
        userId: u.id,
        username: u.username,
        fullName: u.employee?.generalInfo?.fullName || u.username,
        employeeCode: u.employee?.generalInfo?.employeeCode || '',
        role: u.role?.name || '',
        email: email || '',
      };
    });
  },

  async sendDirectEmail(
    actor: BroadcastActor,
    input: {
      to: string[];
      cc?: string[];
      bcc?: string[];
      subject: string;
      body: string;
      useBrandedShell?: boolean;
    },
  ) {
    if (!canBroadcast(actor)) {
      throw Object.assign(new Error('Only System Admin can send direct emails'), { status: 403 });
    }
    const subject = String(input.subject || '').trim();
    const body = String(input.body || '').trim();
    if (!subject) throw new Error('Subject is required');
    if (!body) throw new Error('Email body is required');

    const resolveList = (items?: string[]) =>
      (items || [])
        .map((e) => String(e || '').trim().toLowerCase())
        .filter((e) => /^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(e));

    const to = resolveList(input.to);
    const cc = resolveList(input.cc);
    const bcc = resolveList(input.bcc);
    if (to.length === 0 && cc.length === 0 && bcc.length === 0) {
      throw new Error('At least one valid recipient email (To, CC, or BCC) is required');
    }

    const sender = await prisma.user.findUnique({
      where: { id: actor.id },
      select: {
        username: true,
        employee: { select: { generalInfo: { select: { fullName: true } } } },
      },
    });
    const senderName = sender?.employee?.generalInfo?.fullName || sender?.username || 'NB Infra Projects LTD.';

    const { sendDirectGmailEmail } = await import('../../utils/mailer');
    const res = await sendDirectGmailEmail({
      to,
      cc,
      bcc,
      subject,
      body,
      senderName,
      useBrandedShell: Boolean(input.useBrandedShell),
    });
    return {
      ok: true,
      sent: res.sent,
      skipped: res.skipped,
      toCount: to.length,
      ccCount: cc.length,
      bccCount: bcc.length,
    };
  },

  // ── Saved Audience Lists, Bulk CSV Upload & Email Management ──────────────

  async listAudienceLists(actor: BroadcastActor) {
    if (!canBroadcast(actor)) {
      throw Object.assign(new Error('Only System Admin can manage audience lists'), { status: 403 });
    }
    const where: any = {};
    if (!isSuperAdminRole(actor.role) && actor.subOrganization?.trim()) {
      where.OR = [
        { subOrganization: null },
        { subOrganization: { equals: actor.subOrganization.trim(), mode: 'insensitive' } },
      ];
    }
    return (prisma as any).notificationAudienceList.findMany({
      where,
      include: {
        _count: { select: { members: true } },
        members: { orderBy: { createdAt: 'desc' }, take: 100 },
      },
      orderBy: { updatedAt: 'desc' },
    });
  },

  async createAudienceList(
    actor: BroadcastActor,
    input: {
      name: string;
      description?: string;
      members?: Array<{
        name?: string;
        email?: string;
        phone?: string;
        userId?: string;
        partnerRole?: string;
        sourceType?: string;
      }>;
    },
  ) {
    if (!canBroadcast(actor)) {
      throw Object.assign(new Error('Only System Admin can create audience lists'), { status: 403 });
    }
    const name = String(input.name || '').trim();
    if (name.length < 2) throw new Error('Audience list name is required');

    const list = await (prisma as any).notificationAudienceList.create({
      data: {
        name,
        description: input.description?.trim() || null,
        subOrganization: isSuperAdminRole(actor.role) ? null : (actor.subOrganization?.trim() || null),
        createdBy: actor.id,
      },
    });
    if (Array.isArray(input.members) && input.members.length > 0) {
      await this.addAudienceMembers(actor, list.id, input.members);
    }
    return (prisma as any).notificationAudienceList.findUnique({
      where: { id: list.id },
      include: { _count: { select: { members: true } }, members: true },
    });
  },

  async deleteAudienceList(actor: BroadcastActor, listId: string) {
    if (!canBroadcast(actor)) {
      throw Object.assign(new Error('Only System Admin can delete audience lists'), { status: 403 });
    }
    await (prisma as any).notificationAudienceList.delete({ where: { id: listId } });
    return { ok: true };
  },

  async addAudienceMembers(
    actor: BroadcastActor,
    listId: string,
    members: Array<{
      name?: string;
      email?: string;
      phone?: string;
      userId?: string;
      partnerRole?: string;
      sourceType?: string;
    }>,
  ) {
    if (!canBroadcast(actor)) {
      throw Object.assign(new Error('Only System Admin can update audience lists'), { status: 403 });
    }
    const EMAIL_RE = /^[^\s@]+@[^\s@]+\.[^\s@]+$/;
    let added = 0;
    let skipped = 0;

    for (const m of members) {
      const email = m.email ? m.email.trim().toLowerCase() : null;
      if (email && !EMAIL_RE.test(email)) {
        skipped++;
        continue;
      }
      if (!email && !m.userId) {
        skipped++;
        continue;
      }
      try {
        await (prisma as any).notificationAudienceMember.create({
          data: {
            listId,
            name: m.name?.trim() || null,
            email,
            phone: m.phone?.trim() || null,
            userId: m.userId?.trim() || null,
            partnerRole: m.partnerRole?.trim().toUpperCase() || null,
            sourceType: m.sourceType || 'MANUAL',
          },
        });
        added++;
      } catch {
        skipped++;
      }
    }
    await (prisma as any).notificationAudienceList
      .update({ where: { id: listId }, data: { updatedAt: new Date() } })
      .catch(() => {});
    return { added, skipped };
  },

  async importCsvToAudienceList(actor: BroadcastActor, listId: string, csvText: string) {
    if (!canBroadcast(actor)) {
      throw Object.assign(new Error('Only System Admin can bulk import emails'), { status: 403 });
    }
    const EMAIL_RE = /^[^\s@]+@[^\s@]+\.[^\s@]+$/;
    const lines = String(csvText || '')
      .split(/\r?\n/)
      .map((l) => l.trim())
      .filter(Boolean);

    const parsed: Array<{ name?: string; email: string; phone?: string; partnerRole?: string; sourceType: string }> = [];
    const invalidLines: string[] = [];

    for (const line of lines) {
      // Skip header row
      if (/^name\s*[,;\t]/i.test(line) && /email/i.test(line)) continue;
      const parts = line.split(/[,;\t]/).map((p) => p.trim().replace(/^["']|["']$/g, ''));
      const emailPart = parts.find((p) => EMAIL_RE.test(p));
      if (!emailPart) {
        invalidLines.push(line);
        continue;
      }
      const nonEmail = parts.filter((p) => p !== emailPart);
      parsed.push({
        email: emailPart.toLowerCase(),
        name: nonEmail[0] || undefined,
        phone: nonEmail.find((p) => /^\+?\d{10,13}$/.test(p.replace(/[\s-]/g, ''))) || undefined,
        partnerRole: nonEmail.find((p) => ['CP', 'CA', 'DSA', 'MEMBER'].includes(p.toUpperCase()))?.toUpperCase(),
        sourceType: 'CSV_UPLOAD',
      });
    }

    const res = await this.addAudienceMembers(actor, listId, parsed);
    const totalInList = await (prisma as any).notificationAudienceMember.count({ where: { listId } });
    return {
      ...res,
      invalidCount: invalidLines.length,
      invalidLines: invalidLines.slice(0, 10),
      totalInList,
    };
  },

  async removeAudienceMember(actor: BroadcastActor, listId: string, memberId: string) {
    if (!canBroadcast(actor)) {
      throw Object.assign(new Error('Only System Admin can remove audience members'), { status: 403 });
    }
    await (prisma as any).notificationAudienceMember.deleteMany({
      where: { id: memberId, listId },
    });
    return { ok: true };
  },

  async listPartnersForTargeting(actor: BroadcastActor, role?: string) {
    if (!canBroadcast(actor)) {
      throw Object.assign(new Error('Only System Admin can list partners for targeting'), { status: 403 });
    }
    const { hubApiService } = await import('../hub/hub.service');
    const all = await hubApiService.listChannelPartners().catch(() => []);
    const roleFilter = role && role.trim().toUpperCase() !== 'ALL' ? role.trim().toUpperCase() : null;
    return all
      .filter((p) => !roleFilter || String((p as any).role || 'CP').toUpperCase() === roleFilter)
      .map((p) => ({
        id: p.id,
        role: String((p as any).role || 'CP').toUpperCase(),
        name: p.contact_person_name || p.company_or_firm_name || p.email || p.id,
        firm: p.company_or_firm_name || null,
        email: p.email || null,
        phone: p.phone || null,
      }));
  },

  /**
   * Notify company System Admins when an employee updates their profile.
   * Only ADMIN / System Admin / company-admin-granted users — not HR or staff.
   */
  async notifyProfileChange(input: {
    employeeId: number;
    actorUserId?: string | null;
    summary: string;
    fieldName?: string | null;
  }) {
    const emp = await prisma.employee.findUnique({
      where: { id: input.employeeId },
      select: {
        id: true,
        abbreviation: true,
        generalInfo: { select: { fullName: true } },
        user: { select: { id: true, subOrganization: true } },
      },
    });
    if (!emp) return;

    let actorLabel: string | null = null;
    if (input.actorUserId) {
      const actor = await prisma.user.findUnique({
        where: { id: input.actorUserId },
        select: {
          username: true,
          role: { select: { name: true } },
          employee: { select: { generalInfo: { select: { fullName: true } } } },
        },
      });
      actorLabel =
        actor?.employee?.generalInfo?.fullName?.trim() ||
        actor?.username?.trim() ||
        actor?.role?.name?.replace(/_/g, ' ') ||
        null;
    }

    const subject =
      emp.generalInfo?.fullName?.trim() ||
      emp.abbreviation ||
      `Employee #${emp.id}`;
    const title = 'Profile updated';
    // Prefer actor in the sentence so admin edits read clearly.
    const body = actorLabel
      ? `${actorLabel} ${input.summary}${subject !== actorLabel ? ` for ${subject}` : ''}`
      : `${subject} ${input.summary}`.trim();
    const path = `/workforce/employees/${emp.id}`;
    const kind = 'profile';

    const org = String(emp.user?.subOrganization ?? '').trim();
    const admins = await prisma.user.findMany({
      where: {
        isActive: true,
        deletedAt: null,
        id: input.actorUserId ? { not: input.actorUserId } : undefined,
        OR: [
          {
            role: {
              name: {
                in: [
                  'ADMIN',
                  'SYSTEMADMIN',
                  'SYSTEM_ADMIN',
                  'SYSTEM_ADMINISTRATOR',
                ],
              },
            },
          },
          { companyAdminGranted: true },
        ],
        ...(org
          ? { subOrganization: { equals: org, mode: 'insensitive' as const } }
          : {}),
      },
      select: { id: true },
      take: 200,
    });

    const recipients = [...new Set(admins.map((a) => a.id).filter(Boolean))];
    if (!recipients.length) return;

    await notifyUsers({
      userIds: recipients,
      title,
      body,
      kind,
      path,
      senderId: input.actorUserId ?? emp.user?.id ?? null,
      persist: true,
      socket: true,
      push: true,
    });
  },
};
