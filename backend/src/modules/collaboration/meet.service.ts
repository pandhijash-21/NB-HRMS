import crypto from 'crypto';
import fs from 'fs/promises';
import os from 'os';
import path from 'path';
import jwt from 'jsonwebtoken';
import { prisma } from '../../config/prisma';
import { env } from '../../config/env';
import { cloudinary, getCloudinaryCredentials } from '../../config/cloudinary';
import { getProfile, getProfiles } from './profiles';
import { issueLiveKitToken, livekitPublicUrl, stopRoomRecording, deleteLiveKitRoom, removeLiveKitParticipant } from './livekit';
import { generateMeetingSummary } from './summary.service';
import { sendMeetingInviteEmail, sendMeetingSummaryEmail } from '../../utils/mailer';
import { collabStorage } from './storage';
import {
  formatConversationNotes,
  getSttHealth,
  isSttConfigured,
  normalizeTranscriptLanguage,
  transcribeSpeech,
} from './stt.service';
import { clearMeetingWhisperEnabled, getMeetingWhisperEnabled } from './whisperRoomState';
import { isSuperAdminRole } from '../auth/permissions-map';

export type MeetEndProgress = {
  step: 'stop_recording' | 'save_cloud' | 'close_room' | 'summary';
  status: 'running' | 'done' | 'skipped' | 'error';
  label: string;
};

type ProgressFn = (p: MeetEndProgress) => void;

function makeMeetCode() {
  const alphabet = 'abcdefghijklmnopqrstuvwxyz';
  const pick = (n: number) =>
    Array.from({ length: n }, () => alphabet[crypto.randomInt(alphabet.length)]).join('');
  return `${pick(3)}-${pick(4)}-${pick(3)}`;
}

function meetingJoinUrl(code: string) {
  const base = env.FRONTEND_URL.replace(/\/$/, '');
  // Flutter web in this app uses hash routes (`/#/meet/r/...`). A path-only
  // URL drops people on login instead of the lobby.
  return `${base}/#/meet/r/${code}`;
}

async function uniqueCode() {
  for (let i = 0; i < 8; i++) {
    const code = makeMeetCode();
    const exists = await prisma.meeting.findUnique({ where: { code } });
    if (!exists) return code;
  }
  return `${makeMeetCode()}-${crypto.randomBytes(2).toString('hex')}`;
}

function canAdminMeetings(user: { roleName?: string; role?: string; permissions?: Record<string, string[]> }) {
  if (isSuperAdminRole(user.roleName ?? user.role)) return true;
  const meetings = user.permissions?.MEETINGS ?? [];
  return meetings.includes('WRITE') || meetings.includes('APPROVE') || meetings.includes('DELETE');
}

function isMeetingElevated(user: { roleName?: string; role?: string; permissions?: Record<string, string[]> }) {
  return canAdminMeetings(user);
}

function sleep(ms: number) {
  return new Promise((resolve) => setTimeout(resolve, ms));
}

function isCloudinaryUrl(url: string | null | undefined) {
  return Boolean(url && /res\.cloudinary\.com|cloudinary\.com/i.test(url));
}

async function uploadRecordingToCloudinary(code: string, objectKey: string) {
  const creds = getCloudinaryCredentials();
  if (!creds) {
    throw new Error(
      'Cloudinary is not configured. Set CLOUDINARY_URL or CLOUDINARY_CLOUD_NAME + API key/secret to save meeting recordings.',
    );
  }
  cloudinary.config(creds);

  let size = 0;
  for (let i = 0; i < 30; i++) {
    const objectStat = await collabStorage.objectStat(objectKey);
    if (objectStat && objectStat.size > 0) {
      size = objectStat.size;
      break;
    }
    await sleep(1000);
  }
  if (!size) {
    throw new Error('Recording file is not in storage yet. Wait a few seconds and try Watch recording again.');
  }

  const safeId = code.replace(/[^a-z0-9-]/gi, '') || `meet-${Date.now()}`;
  const tmp = path.join(os.tmpdir(), `nb-meet-${safeId}-${Date.now()}.mp4`);
  await collabStorage.downloadToFile(objectKey, tmp);
  try {
    const stat = await fs.stat(tmp);
    if (!stat.size) throw new Error('Recording file is empty');
    const filePath = tmp.replace(/\\/g, '/');
    const result = (await cloudinary.uploader.upload_large(filePath, {
      resource_type: 'video',
      chunk_size: 6_000_000,
      folder: 'hrms/meetings',
      public_id: safeId,
      overwrite: true,
      invalidate: true,
      timeout: 180_000,
      access_mode: 'public',
    })) as { secure_url?: string };
    if (!result.secure_url) throw new Error('Cloudinary did not return a recording URL');
    return result.secure_url;
  } catch (err: unknown) {
    const anyErr = err as { error?: { message?: string }; message?: string };
    const detail = anyErr.error?.message || anyErr.message || String(err);
    throw new Error(`Cloudinary upload failed: ${detail}`);
  } finally {
    await fs.unlink(tmp).catch(() => undefined);
  }
}

async function waitForRecordingFile(
  meeting: { code: string; recordingKey: string | null; recordingUrl: string | null },
  attempts = 4,
) {
  let signed = await playableRecordingUrl(meeting, { lookupStorage: true });
  for (let i = 0; i < attempts && !signed.url; i++) {
    await sleep(1000);
    signed = await playableRecordingUrl(meeting, { lookupStorage: true });
  }
  return signed;
}

async function finalizeMeetingRecording(
  meeting: {
    id: string;
    code: string;
    egressId: string | null;
    recordingKey: string | null;
    recordingUrl: string | null;
  },
  progress?: ProgressFn,
) {
  const livekitEgress = Boolean(meeting.egressId && meeting.egressId !== 'local');
  const hasJob = Boolean(livekitEgress || meeting.recordingKey || meeting.recordingUrl);
  if (!hasJob) {
    if (meeting.egressId === 'local') {
      await prisma.meeting.update({
        where: { id: meeting.id },
        data: { recordEnabled: false, egressId: null },
      });
    }
    progress?.({ step: 'stop_recording', status: 'skipped', label: 'No recording to stop' });
    progress?.({ step: 'save_cloud', status: 'skipped', label: 'No recording to save' });
    return null;
  }
  progress?.({ step: 'stop_recording', status: 'running', label: 'Stopping recording' });
  if (livekitEgress && meeting.egressId) {
    try {
      await stopRoomRecording(meeting.egressId);
    } catch (err) {
      console.warn('LiveKit egress stop failed:', err);
    }
  }
  progress?.({ step: 'stop_recording', status: 'done', label: 'Recording stopped' });

  progress?.({ step: 'save_cloud', status: 'running', label: 'Saving recording to Cloudinary' });
  const signed = await waitForRecordingFile(
    {
      code: meeting.code,
      recordingKey: meeting.recordingKey,
      recordingUrl: meeting.recordingUrl,
    },
    45,
  );
  let cloudUrl: string | null = isCloudinaryUrl(signed.url) ? signed.url : null;
  const objectKey = signed.key || meeting.recordingKey;
  if (!cloudUrl && objectKey) {
    try {
      cloudUrl = await uploadRecordingToCloudinary(meeting.code, objectKey);
    } catch (err) {
      console.warn('Cloudinary recording upload failed:', err);
      progress?.({
        step: 'save_cloud',
        status: 'error',
        label: err instanceof Error ? err.message : 'Could not save recording to Cloudinary',
      });
    }
  }
  const playbackUrl = cloudUrl || signed.url;
  if (playbackUrl) {
    progress?.({ step: 'save_cloud', status: 'done', label: 'Recording saved' });
  } else if (!getCloudinaryCredentials()) {
    progress?.({
      step: 'save_cloud',
      status: 'error',
      label: 'Cloudinary is not configured in backend/.env',
    });
  } else {
    progress?.({ step: 'save_cloud', status: 'error', label: 'Recording file was not found' });
  }
  await prisma.meeting.update({
    where: { id: meeting.id },
    data: {
      recordEnabled: false,
      recordingKey: objectKey,
      recordingUrl: playbackUrl,
      egressId: null,
    },
  });
  return { key: objectKey, url: playbackUrl };
}

function canRecordMeeting(
  meetingHostId: string,
  user: { id: string; roleName?: string; role?: string; permissions?: Record<string, string[]> },
) {
  return meetingHostId === user.id;
}

async function resolveRecordingKey(
  meeting: { code: string; recordingKey: string | null; recordingUrl: string | null },
  opts?: { index?: Map<string, string>; lookupStorage?: boolean },
) {
  if (meeting.recordingKey) return meeting.recordingKey;
  const stored = meeting.recordingUrl?.match(/meetings\/[^/?#]+\.mp4/i)?.[0];
  if (stored) return stored;
  if (opts?.index) return opts.index.get(meeting.code) ?? null;
  if (!opts?.lookupStorage) return null;
  try {
    const keys = await collabStorage.listObjectKeys(`meetings/${meeting.code}`);
    keys.sort();
    return keys.length ? keys[keys.length - 1] : null;
  } catch {
    return null;
  }
}

async function playableRecordingUrl(
  meeting: { code: string; recordingKey: string | null; recordingUrl: string | null },
  opts?: { index?: Map<string, string>; lookupStorage?: boolean },
) {
  if (isCloudinaryUrl(meeting.recordingUrl)) {
    return { key: meeting.recordingKey, url: meeting.recordingUrl };
  }
  const key = await resolveRecordingKey(meeting, opts);
  if (key && collabStorage.isMinioConfigured()) {
    try {
      if (await collabStorage.objectExists(key)) {
        return { key, url: await collabStorage.presignGet(key) };
      }
    } catch (err) {
      console.warn('Could not sign meeting recording:', err);
    }
  }
  if (meeting.recordingUrl) return { key, url: meeting.recordingUrl };
  return { key, url: null as string | null };
}

function serializeParticipant(p: {
  id: string;
  userId: string | null;
  guestName: string | null;
  role: string;
  admission?: string;
  photoUrl: string | null;
  email: string | null;
  joinedAt: Date | null;
  leftAt: Date | null;
  profile?: { name: string; photoUrl: string | null; email: string | null; department?: string | null } | null;
}) {
  return {
    id: p.id,
    userId: p.userId,
    name: p.profile?.name || p.guestName || 'Guest',
    photoUrl: p.profile?.photoUrl || p.photoUrl,
    email: p.profile?.email || p.email,
    department: p.profile?.department || null,
    role: p.role,
    admission: p.admission || 'ADMITTED',
    isGuest: !p.userId,
    joinedAt: p.joinedAt,
    leftAt: p.leftAt,
  };
}

async function serializeMeeting(meetingId: string, viewerUserId?: string | null) {
  const meeting = await prisma.meeting.findUnique({
    where: { id: meetingId },
    include: { participants: true },
  });
  if (!meeting) return null;
  const profiles = await getProfiles(
    meeting.participants.map((p) => p.userId).filter((id): id is string => Boolean(id)),
  );
  const host = profiles.get(meeting.hostUserId) ?? (await getProfile(meeting.hostUserId));
  const recordingUrl = meeting.recordingUrl || null;
    const hasRecording = Boolean(recordingUrl);
  const stt = await getSttHealth();
  return {
    id: meeting.id,
    code: meeting.code,
    title: meeting.title,
    agenda: meeting.agenda,
    status: meeting.status,
    scheduledStart: meeting.scheduledStart,
    scheduledEnd: meeting.scheduledEnd,
    startedAt: meeting.startedAt,
    endedAt: meeting.endedAt,
    allowGuests: meeting.allowGuests,
    waitingRoom: meeting.waitingRoom,
    recordEnabled: meeting.recordEnabled,
    hasRecording,
    recordingUrl,
    summaryText: meeting.summaryText,
    conversationText: meeting.conversationText,
    transcriptLanguage: meeting.transcriptLanguage,
    transcriptEnabled: stt.enabled,
    whisperOnline: stt.online,
    whisperEnabled: getMeetingWhisperEnabled(meeting.id),
    livekitRoom: meeting.livekitRoom,
    host,
    hostUserId: meeting.hostUserId,
    isHost: viewerUserId === meeting.hostUserId,
    joinUrl: meetingJoinUrl(meeting.code),
    participants: meeting.participants
      .filter((p) => p.admission !== 'WAITING' && p.admission !== 'DENIED')
      .map((p) =>
        serializeParticipant({ ...p, profile: p.userId ? profiles.get(p.userId) ?? null : null }),
      ),
    waitingParticipants: meeting.participants
      .filter((p) => p.admission === 'WAITING')
      .map((p) =>
        serializeParticipant({ ...p, profile: p.userId ? profiles.get(p.userId) ?? null : null }),
      ),
  };
}

function serializeUtterance(row: {
  id: string;
  speakerName: string;
  speakerUserId: string | null;
  speakerParticipantId: string | null;
  spokenAt: Date;
  endedAt: Date | null;
  text: string;
  language: string;
}) {
  return {
    id: row.id,
    speakerName: row.speakerName,
    speakerUserId: row.speakerUserId,
    speakerParticipantId: row.speakerParticipantId,
    spokenAt: row.spokenAt,
    endedAt: row.endedAt,
    text: row.text,
    language: row.language,
  };
}

async function listUtteranceRows(meetingId: string) {
  const rows = await prisma.meetingUtterance.findMany({
    where: { meetingId },
    orderBy: { spokenAt: 'asc' },
    take: 2000,
  });
  return rows.map(serializeUtterance);
}

async function refreshConversationText(meetingId: string) {
  const rows = await prisma.meetingUtterance.findMany({
    where: { meetingId },
    orderBy: { spokenAt: 'asc' },
    take: 2000,
  });
  const conversationText = formatConversationNotes(rows) || null;
  await prisma.meeting.update({
    where: { id: meetingId },
    data: { conversationText },
  });
  return conversationText;
}

export type GuestActor = {
  kind: 'guest';
  participantId: string;
  meetingId: string;
  name: string;
  photoUrl: string | null;
};

export type UserActor = {
  kind: 'user';
  userId: string;
  name: string;
  photoUrl: string | null;
};

function resolveChatRecipient(
  admitted: { id: string; userId: string | null; guestName: string | null }[],
  opts: { participantId?: string; userId?: string },
) {
  const participantId = opts.participantId?.trim();
  const userId = opts.userId?.trim();
  if (participantId) {
    const byId = admitted.find((p) => p.id === participantId);
    if (byId) return byId;
  }
  if (userId) {
    const byUser = admitted.find((p) => p.userId === userId);
    if (byUser) return byUser;
  }
  return null;
}

function chatVisibleTo(
  row: {
    scope: string;
    senderUserId: string | null;
    recipientUserId: string | null;
    senderParticipantId: string | null;
    recipientParticipantId: string | null;
  },
  actor: UserActor | GuestActor,
  actorParticipantId?: string | null,
) {
  if (row.scope !== 'DIRECT') return true;
  if (actor.kind === 'guest') {
    return (
      row.senderParticipantId === actor.participantId ||
      row.recipientParticipantId === actor.participantId
    );
  }
  return (
    row.senderUserId === actor.userId ||
    row.recipientUserId === actor.userId ||
    Boolean(
      actorParticipantId &&
        (row.senderParticipantId === actorParticipantId ||
          row.recipientParticipantId === actorParticipantId),
    )
  );
}

function serializeChatRow(
  row: {
    id: string;
    meetingId: string;
    senderUserId: string | null;
    senderParticipantId: string | null;
    recipientUserId: string | null;
    recipientParticipantId: string | null;
    scope: string;
    content: string;
    createdAt: Date;
    senderPhotoUrl?: string | null;
  },
  names: { senderName: string; senderPhotoUrl?: string | null; recipientName?: string | null },
) {
  return {
    id: row.id,
    meetingId: row.meetingId,
    senderUserId: row.senderUserId,
    senderParticipantId: row.senderParticipantId,
    senderName: names.senderName,
    senderPhotoUrl: names.senderPhotoUrl ?? row.senderPhotoUrl ?? null,
    scope: row.scope,
    recipientUserId: row.recipientUserId,
    recipientParticipantId: row.recipientParticipantId,
    recipientName: names.recipientName ?? null,
    content: row.content,
    createdAt: row.createdAt,
  };
}

export const meetService = {
  canAdminMeetings,

  async create(
    hostUserId: string,
    input: {
      title: string;
      agenda?: string;
      scheduledStart?: string;
      scheduledEnd?: string;
      inviteeIds?: string[];
      allowGuests?: boolean;
      waitingRoom?: boolean;
      recordEnabled?: boolean;
      instant?: boolean;
    },
  ) {
    const host = await getProfile(hostUserId);
    if (!host) throw new Error('Host not found');
    const title = (input.title || 'Meeting').trim();
    const code = await uniqueCode();
    const instant = input.instant !== false && !input.scheduledStart;
    const meeting = await prisma.meeting.create({
      data: {
        code,
        title,
        agenda: input.agenda?.trim() || null,
        hostUserId,
        scheduledStart: input.scheduledStart ? new Date(input.scheduledStart) : instant ? new Date() : null,
        scheduledEnd: input.scheduledEnd ? new Date(input.scheduledEnd) : null,
        status: instant ? 'LIVE' : 'SCHEDULED',
        startedAt: instant ? new Date() : null,
        livekitRoom: `crm-${code.replace(/-/g, '')}`,
        allowGuests: input.allowGuests !== false,
        waitingRoom: Boolean(input.waitingRoom),
        recordEnabled: Boolean(input.recordEnabled),
        participants: {
          create: [
            {
              userId: hostUserId,
              role: 'HOST',
              admission: 'ADMITTED',
              photoUrl: host.photoUrl,
              email: host.email,
              joinedAt: instant ? new Date() : null,
            },
            ...(input.inviteeIds ?? [])
              .filter((id) => id && id !== hostUserId)
              .map((userId) => ({
                userId,
                role: 'ATTENDEE' as const,
                admission: 'ADMITTED' as const,
              })),
          ],
        },
      },
    });
    const serialized = await serializeMeeting(meeting.id, hostUserId);
    if (input.inviteeIds?.length) {
      await this.notifyInvitees(meeting.id, input.inviteeIds.filter((id) => id !== hostUserId));
    }
    return serialized;
  },

  async listMine(userId: string) {
    const rows = await prisma.meeting.findMany({
      where: {
        OR: [{ hostUserId: userId }, { participants: { some: { userId } } }],
      },
      orderBy: [{ scheduledStart: 'desc' }, { createdAt: 'desc' }],
      take: 100,
    });
    return Promise.all(rows.map((m) => serializeMeeting(m.id, userId)));
  },

  async listAdmin() {
    const rows = await prisma.meeting.findMany({
      orderBy: [{ scheduledStart: 'desc' }, { createdAt: 'desc' }],
      take: 300,
      include: {
        host: {
          include: {
            employee: { select: { photoUrl: true, generalInfo: { select: { fullName: true } } } },
            role: { select: { name: true } },
          },
        },
        participants: true,
      },
    });
    return rows.map((m) => ({
      id: m.id,
      code: m.code,
      title: m.title,
      agenda: m.agenda,
      status: m.status,
      scheduledStart: m.scheduledStart,
      scheduledEnd: m.scheduledEnd,
      startedAt: m.startedAt,
      endedAt: m.endedAt,
      hostName: m.host.employee?.generalInfo?.fullName || m.host.username || 'Host',
      attendeeCount: m.participants.length,
      hasRecording: Boolean(m.recordingUrl),
      recordingUrl: m.recordingUrl,
      joinUrl: meetingJoinUrl(m.code),
    }));
  },

  async getByCode(code: string, viewerUserId?: string | null) {
    const meeting = await prisma.meeting.findUnique({ where: { code: code.trim().toLowerCase() } });
    if (!meeting) throw new Error('Meeting not found');
    if (meeting.status === 'LIVE') {
      await this.closeAbandonedLive(meeting.id);
    }
    const serialized = await serializeMeeting(meeting.id, viewerUserId);
    if (!serialized) throw new Error('Meeting not found');
    return { ...serialized, utterances: await listUtteranceRows(meeting.id) };
  },

  async getById(id: string, viewerUserId?: string | null) {
    const data = await serializeMeeting(id, viewerUserId);
    if (!data) throw new Error('Meeting not found');
    return { ...data, utterances: await listUtteranceRows(id) };
  },

  async cancel(id: string, userId: string) {
    const meeting = await prisma.meeting.findUnique({ where: { id } });
    if (!meeting) throw new Error('Meeting not found');
    if (meeting.hostUserId !== userId) throw new Error('Only the host can cancel');
    if (meeting.status === 'ENDED') throw new Error('Meeting already ended');
    await prisma.meeting.update({ where: { id }, data: { status: 'CANCELLED', endedAt: new Date() } });
    return serializeMeeting(id, userId);
  },

  async invite(id: string, hostUserId: string, userIds: string[]) {
    const meeting = await prisma.meeting.findUnique({ where: { id } });
    if (!meeting) throw new Error('Meeting not found');
    if (meeting.hostUserId !== hostUserId) throw new Error('Only the host can invite');
    const added: string[] = [];
    for (const userId of userIds) {
      const existing = await prisma.meetingParticipant.findFirst({ where: { meetingId: id, userId } });
      if (existing) continue;
      const profile = await getProfile(userId);
      await prisma.meetingParticipant.create({
        data: {
          meetingId: id,
          userId,
          role: 'ATTENDEE',
          admission: 'ADMITTED',
          photoUrl: profile?.photoUrl,
          email: profile?.email,
        },
      });
      added.push(userId);
    }
    const serialized = await serializeMeeting(id, hostUserId);
    if (added.length) await this.notifyInvitees(id, added);
    return serialized;
  },

  async update(
    id: string,
    hostUserId: string,
    input: {
      title?: string;
      agenda?: string;
      scheduledStart?: string;
      scheduledEnd?: string | null;
      waitingRoom?: boolean;
      recordEnabled?: boolean;
      allowGuests?: boolean;
      inviteeIds?: string[];
    },
  ) {
    const meeting = await prisma.meeting.findUnique({
      where: { id },
      include: { participants: true },
    });
    if (!meeting) throw new Error('Meeting not found');
    if (meeting.hostUserId !== hostUserId) throw new Error('Only the host can edit this meeting');
    if (meeting.status !== 'SCHEDULED') throw new Error('Only scheduled meetings can be edited');

    const title = input.title !== undefined ? input.title.trim() : meeting.title;
    if (!title) throw new Error('Title is required');

    await prisma.meeting.update({
      where: { id },
      data: {
        title,
        agenda: input.agenda !== undefined ? input.agenda.trim() || null : meeting.agenda,
        scheduledStart: input.scheduledStart ? new Date(input.scheduledStart) : meeting.scheduledStart,
        scheduledEnd:
          input.scheduledEnd === undefined
            ? meeting.scheduledEnd
            : input.scheduledEnd
              ? new Date(input.scheduledEnd)
              : null,
        waitingRoom: input.waitingRoom ?? meeting.waitingRoom,
        recordEnabled: input.recordEnabled ?? meeting.recordEnabled,
        allowGuests: input.allowGuests ?? meeting.allowGuests,
      },
    });

    let addedIds: string[] = [];
    if (input.inviteeIds) {
      const wanted = new Set(input.inviteeIds.filter((uid) => uid && uid !== hostUserId));
      const existing = meeting.participants.filter((p) => p.userId && p.userId !== hostUserId);
      for (const row of existing) {
        if (!row.userId || wanted.has(row.userId)) continue;
        if (row.joinedAt) continue;
        await prisma.meetingParticipant.delete({ where: { id: row.id } });
      }
      const have = new Set(existing.map((p) => p.userId).filter((uid): uid is string => Boolean(uid)));
      addedIds = [...wanted].filter((uid) => !have.has(uid));
      for (const userId of addedIds) {
        const profile = await getProfile(userId);
        await prisma.meetingParticipant.create({
          data: {
            meetingId: id,
            userId,
            role: 'ATTENDEE',
            admission: 'ADMITTED',
            photoUrl: profile?.photoUrl,
            email: profile?.email,
          },
        });
      }
    }

    const serialized = await serializeMeeting(id, hostUserId);
    if (addedIds.length) await this.notifyInvitees(id, addedIds);
    return serialized;
  },

  async notifyInvitees(meetingId: string, inviteeIds: string[]) {
    const unique = [...new Set(inviteeIds.filter(Boolean))];
    if (unique.length === 0) return;
    const meeting = await prisma.meeting.findUnique({ where: { id: meetingId } });
    if (!meeting) return;
    const [host, profiles] = await Promise.all([getProfile(meeting.hostUserId), getProfiles(unique)]);
    const emails = unique
      .map((id) => profiles.get(id)?.email)
      .filter((e): e is string => Boolean(e));
    const when = (meeting.scheduledStart || meeting.createdAt).toLocaleString();
    const joinUrl = meetingJoinUrl(meeting.code);
    try {
      await sendMeetingInviteEmail({
        to: emails,
        title: meeting.title,
        code: meeting.code,
        when,
        agenda: meeting.agenda,
        hostName: host?.name || 'Host',
        joinUrl,
      });
    } catch (err) {
      console.warn('Meeting invite email failed:', err);
    }
    try {
      const { notifyUsers } = await import('../push/notifyUsers');
      void notifyUsers({
        userIds: unique,
        title: `Meeting invite: ${meeting.title}`,
        body: `${host?.name || 'Host'} invited you (${when})`,
        kind: 'meet',
        path: `/meet/r/${meeting.code}`,
        senderId: meeting.hostUserId,
        id: `meet-inv:${meeting.id}`,
        catalogKey: 'meet_invite',
        skipPermissionFilter: true,
      });
    } catch (_) {}
    return {
      meetingId,
      title: meeting.title,
      code: meeting.code,
      agenda: meeting.agenda,
      scheduledStart: meeting.scheduledStart,
      hostName: host?.name || 'Host',
      joinUrl,
      inviteeIds: unique,
    };
  },

  async joinAsUser(code: string, userId: string) {
    const meeting = await prisma.meeting.findUnique({
      where: { code: code.trim().toLowerCase() },
      include: { participants: true },
    });
    if (!meeting) throw new Error('Meeting not found');
    if (meeting.status === 'CANCELLED') throw new Error('This meeting was cancelled');
    if (meeting.status === 'ENDED') throw new Error('This meeting has ended');

    const profile = await getProfile(userId);
    if (!profile) throw new Error('User not found');

    const isHost = meeting.hostUserId === userId;

    let participant = meeting.participants.find((p) => p.userId === userId);
    if (participant?.admission === 'DENIED' && !isHost) {
      throw new Error('You were removed from this meeting');
    }

    // Host always enters. Waiting room only knocks other people, and only when
    // the host turned it on. Invitees already admitted (joinedAt set) may re-enter.
    const previouslyLetIn =
      isHost ||
      participant?.role === 'HOST' ||
      (participant?.admission === 'ADMITTED' && participant.joinedAt != null);
    const nextAdmission = isHost || !meeting.waitingRoom || previouslyLetIn ? 'ADMITTED' : 'WAITING';

    if (!participant) {
      participant = await prisma.meetingParticipant.create({
        data: {
          meetingId: meeting.id,
          userId,
          role: isHost ? 'HOST' : 'ATTENDEE',
          admission: nextAdmission,
          photoUrl: profile.photoUrl,
          email: profile.email,
          joinedAt: nextAdmission === 'ADMITTED' ? new Date() : null,
        },
      });
    } else {
      participant = await prisma.meetingParticipant.update({
        where: { id: participant.id },
        data: {
          leftAt: null,
          photoUrl: profile.photoUrl,
          admission: nextAdmission,
          joinedAt: nextAdmission === 'ADMITTED' ? new Date() : participant.joinedAt,
          role: isHost ? 'HOST' : participant.role,
        },
      });
    }

    if (meeting.status === 'SCHEDULED' && (isHost || nextAdmission === 'ADMITTED')) {
      await prisma.meeting.update({
        where: { id: meeting.id },
        data: { status: 'LIVE', startedAt: meeting.startedAt ?? new Date() },
      });
    }

    if (nextAdmission === 'WAITING') {
      return {
        waiting: true,
        meeting: await serializeMeeting(meeting.id, userId),
        participant: serializeParticipant({ ...participant, profile }),
      };
    }

    await Promise.race([
      removeLiveKitParticipant(meeting.livekitRoom, `user:${userId}`),
      sleep(2000),
    ]);
    const token = await issueLiveKitToken({
      roomName: meeting.livekitRoom,
      identity: `user:${userId}`,
      name: profile.name,
      metadata: { userId, photoUrl: profile.photoUrl, role: participant.role },
    });

    return {
      waiting: false,
      meeting: await serializeMeeting(meeting.id, userId),
      livekit: { url: livekitPublicUrl(), token, room: meeting.livekitRoom },
      participant: serializeParticipant({ ...participant, profile }),
    };
  },

  async guestJoin(code: string, displayName: string, email?: string) {
    const meeting = await prisma.meeting.findUnique({
      where: { code: code.trim().toLowerCase() },
    });
    if (!meeting) throw new Error('Meeting not found');
    if (meeting.status === 'CANCELLED') throw new Error('This meeting was cancelled');
    if (meeting.status === 'ENDED') throw new Error('This meeting has ended');
    const name = displayName.trim();
    if (name.length < 2) throw new Error('Please enter your name');

    if (meeting.allowGuests === false) {
      throw new Error('This meeting does not allow guests');
    }

    const guestToken = crypto.randomBytes(24).toString('hex');
    const admission = meeting.waitingRoom ? 'WAITING' : 'ADMITTED';
    const participant = await prisma.meetingParticipant.create({
      data: {
        meetingId: meeting.id,
        guestName: name,
        guestToken,
        role: 'GUEST',
        admission,
        email: email?.trim() || null,
        joinedAt: admission === 'ADMITTED' ? new Date() : null,
      },
    });

    if (meeting.status === 'SCHEDULED' && admission === 'ADMITTED') {
      await prisma.meeting.update({
        where: { id: meeting.id },
        data: { status: 'LIVE', startedAt: meeting.startedAt ?? new Date() },
      });
    }

    const appJwt = jwt.sign(
      {
        typ: 'meet-guest',
        meetingId: meeting.id,
        participantId: participant.id,
        name,
      },
      env.JWT_SECRET,
      { expiresIn: '12h' },
    );

    if (admission === 'WAITING') {
      return {
        waiting: true,
        guestToken: appJwt,
        meeting: await serializeMeeting(meeting.id),
        participant: serializeParticipant({ ...participant, profile: null }),
      };
    }

    const token = await issueLiveKitToken({
      roomName: meeting.livekitRoom,
      identity: `guest:${participant.id}`,
      name,
      metadata: { guest: true, participantId: participant.id },
    });

    return {
      waiting: false,
      guestToken: appJwt,
      meeting: await serializeMeeting(meeting.id),
      livekit: { url: livekitPublicUrl(), token, room: meeting.livekitRoom },
      participant: serializeParticipant({ ...participant, profile: null }),
    };
  },

  async enterAsGuest(actor: GuestActor) {
    const participant = await prisma.meetingParticipant.findUnique({
      where: { id: actor.participantId },
      include: { meeting: true },
    });
    if (!participant || participant.meetingId !== actor.meetingId) {
      throw new Error('Guest session is not valid');
    }
    const meeting = participant.meeting;
    if (meeting.status === 'CANCELLED') throw new Error('This meeting was cancelled');
    if (meeting.status === 'ENDED') throw new Error('This meeting has ended');
    if (participant.admission === 'DENIED') {
      throw new Error('You were removed from this meeting');
    }
    if (participant.admission !== 'ADMITTED') {
      return {
        waiting: true,
        meeting: await serializeMeeting(meeting.id),
        participant: serializeParticipant({ ...participant, profile: null }),
      };
    }

    const name = participant.guestName || actor.name;
    const token = await issueLiveKitToken({
      roomName: meeting.livekitRoom,
      identity: `guest:${participant.id}`,
      name,
      metadata: { guest: true, participantId: participant.id },
    });
    return {
      waiting: false,
      meeting: await serializeMeeting(meeting.id),
      livekit: { url: livekitPublicUrl(), token, room: meeting.livekitRoom },
      participant: serializeParticipant({ ...participant, profile: null }),
    };
  },

  async admit(meetingId: string, hostUserId: string, participantId: string) {
    const meeting = await prisma.meeting.findUnique({ where: { id: meetingId } });
    if (!meeting) throw new Error('Meeting not found');
    if (meeting.hostUserId !== hostUserId) throw new Error('Only the host can admit people');
    const participant = await prisma.meetingParticipant.findUnique({ where: { id: participantId } });
    if (!participant || participant.meetingId !== meetingId) throw new Error('Participant not found');

    const updated = await prisma.meetingParticipant.update({
      where: { id: participantId },
      data: { admission: 'ADMITTED', joinedAt: new Date(), leftAt: null },
    });

    if (meeting.status === 'SCHEDULED') {
      await prisma.meeting.update({
        where: { id: meetingId },
        data: { status: 'LIVE', startedAt: meeting.startedAt ?? new Date() },
      });
    }

    const profile = updated.userId ? await getProfile(updated.userId) : null;
    return {
      meeting: await serializeMeeting(meetingId, hostUserId),
      participant: serializeParticipant({ ...updated, profile }),
    };
  },

  async deny(meetingId: string, hostUserId: string, participantId: string) {
    const meeting = await prisma.meeting.findUnique({ where: { id: meetingId } });
    if (!meeting) throw new Error('Meeting not found');
    if (meeting.hostUserId !== hostUserId) throw new Error('Only the host can decline people');
    const participant = await prisma.meetingParticipant.findUnique({ where: { id: participantId } });
    if (!participant || participant.meetingId !== meetingId) throw new Error('Participant not found');

    const updated = await prisma.meetingParticipant.update({
      where: { id: participantId },
      data: { admission: 'DENIED', leftAt: new Date() },
    });
    const profile = updated.userId ? await getProfile(updated.userId) : null;
    return {
      meeting: await serializeMeeting(meetingId, hostUserId),
      participant: serializeParticipant({ ...updated, profile }),
    };
  },

  async removeFromMeeting(
    meetingId: string,
    hostUserId: string,
    participantIdOrIdentity: string,
    actor?: { roleName?: string; role?: string },
  ) {
    const meeting = await prisma.meeting.findUnique({ where: { id: meetingId } });
    if (!meeting) throw new Error('Meeting not found');
    const isHost = meeting.hostUserId === hostUserId;
    if (!isHost && !isMeetingElevated(actor ?? {})) {
      throw new Error('Only the host can remove people from this meeting');
    }

    const raw = String(participantIdOrIdentity || '').trim();
    const cleanId = raw.replace(/^guest:/, '').replace(/^user:/, '');

    let participant = await prisma.meetingParticipant.findUnique({ where: { id: cleanId } });
    if (!participant || participant.meetingId !== meetingId) {
      participant = await prisma.meetingParticipant.findFirst({
        where: {
          meetingId,
          OR: [
            { id: cleanId },
            { userId: cleanId },
            { id: raw },
            { userId: raw },
          ],
        },
      });
    }

    if (!participant || participant.meetingId !== meetingId) {
      // If DB record not found, still drop them from the LiveKit room if identity was supplied
      const fallbackIdentity = raw.startsWith('user:') || raw.startsWith('guest:')
        ? raw
        : `user:${cleanId}`;
      await removeLiveKitParticipant(meeting.livekitRoom, fallbackIdentity);
      return {
        meeting: await serializeMeeting(meetingId, hostUserId),
        participant: {
          id: cleanId,
          userId: raw.startsWith('user:') ? cleanId : null,
          name: 'Participant',
          photoUrl: null,
          role: 'MEMBER',
          isGuest: raw.startsWith('guest:'),
          admission: 'DENIED',
        },
        identity: fallbackIdentity,
      };
    }

    if (participant.userId === meeting.hostUserId || participant.role === 'HOST') {
      throw new Error('The host cannot be removed');
    }
    const updated = await prisma.meetingParticipant.update({
      where: { id: participant.id },
      data: { admission: 'DENIED', leftAt: new Date() },
    });
    const identity = updated.userId ? `user:${updated.userId}` : `guest:${updated.id}`;
    await removeLiveKitParticipant(meeting.livekitRoom, identity);
    if (raw.startsWith('user:') || raw.startsWith('guest:')) {
      await removeLiveKitParticipant(meeting.livekitRoom, raw);
    }
    const profile = updated.userId ? await getProfile(updated.userId) : null;
    return {
      meeting: await serializeMeeting(meetingId, hostUserId),
      participant: serializeParticipant({ ...updated, profile }),
      identity,
    };
  },

  async moderateParticipant(
    meetingId: string,
    hostUserId: string,
    opts: {
      action: 'mute_mic' | 'unmute_mic' | 'stop_video' | 'allow_video' | 'stop_screen' | 'allow_screen' | 'mute_all';
      targetIdentity?: string;
      targetParticipantId?: string;
      targetUserId?: string;
      actor?: { roleName?: string; role?: string };
    },
  ) {
    const meeting = await prisma.meeting.findUnique({ where: { id: meetingId } });
    if (!meeting) throw new Error('Meeting not found');
    const isHost = meeting.hostUserId === hostUserId;
    if (!isHost && !isMeetingElevated(opts.actor ?? {})) {
      throw new Error('Only the host can moderate participants in this meeting');
    }
    const hostProfile = await getProfile(hostUserId);
    const hostName = hostProfile?.name || 'Host';

    const payload = {
      meetingId,
      action: opts.action,
      targetIdentity: opts.targetIdentity,
      targetParticipantId: opts.targetParticipantId,
      targetUserId: opts.targetUserId,
      byHostUserId: hostUserId,
      byHostName: hostName,
    };

    const { emitMeetingModeration } = await import('./socket');
    emitMeetingModeration(payload);

    return {
      success: true,
      ...payload,
    };
  },
  async closeAbandonedLive(meetingId: string) {
    clearMeetingWhisperEnabled(meetingId);
    const meeting = await prisma.meeting.findUnique({
      where: { id: meetingId },
      include: { participants: { select: { userId: true } } },
    });
    if (!meeting || meeting.status !== 'LIVE') return false;
    const started = meeting.startedAt ?? meeting.createdAt;
    if (Date.now() - started.getTime() < 90_000) return false;
    let occupied = false;
    try {
      const { getIo } = await import('./socket');
      const io = getIo();
      if (io) {
        const sockets = await io.in(`meeting:${meeting.id}`).fetchSockets();
        occupied = sockets.length > 0;
      }
    } catch {
      occupied = false;
    }
    if (occupied) return false;
    await prisma.meeting.update({
      where: { id: meeting.id },
      data: { status: 'ENDED', endedAt: new Date() },
    });
    try {
      await deleteLiveKitRoom(meeting.livekitRoom);
    } catch {
      /* room may already be gone */
    }
    try {
      const { emitMeetingEnded } = await import('./socket');
      emitMeetingEnded({
        meetingId: meeting.id,
        code: meeting.code,
        userIds: [
          meeting.hostUserId,
          ...meeting.participants.map((p) => p.userId).filter((id): id is string => Boolean(id)),
        ],
      });
    } catch {
      /* sockets optional */
    }
    return true;
  },

  async endMeeting(
    id: string,
    userId: string,
    onClosed?: (ended: { meetingId: string; code: string; userIds: string[] }) => void,
    onProgress?: ProgressFn,
  ) {
    const meeting = await prisma.meeting.findUnique({
      where: { id },
      include: { participants: true, chatMessages: { orderBy: { createdAt: 'asc' } } },
    });
    if (!meeting) throw new Error('Meeting not found');
    if (meeting.hostUserId !== userId) throw new Error('Only the host can end the meeting');
    if (meeting.status === 'ENDED') return serializeMeeting(id, userId);

    clearMeetingWhisperEnabled(id);

    await finalizeMeetingRecording(meeting, onProgress);

    onProgress?.({ step: 'close_room', status: 'running', label: 'Closing the meeting room' });
    await prisma.meeting.update({
      where: { id },
      data: { status: 'ENDED', endedAt: new Date() },
    });
    await deleteLiveKitRoom(meeting.livekitRoom);
    onClosed?.({
      meetingId: meeting.id,
      code: meeting.code,
      userIds: [
        meeting.hostUserId,
        ...meeting.participants.map((p) => p.userId).filter((x): x is string => Boolean(x)),
      ],
    });
    onProgress?.({ step: 'close_room', status: 'done', label: 'Meeting closed' });

    onProgress?.({ step: 'summary', status: 'running', label: 'Preparing meeting summary' });

    const profiles = await getProfiles(
      [
        meeting.hostUserId,
        ...meeting.participants.map((p) => p.userId).filter((x): x is string => Boolean(x)),
        ...meeting.chatMessages.map((c) => c.senderUserId).filter((x): x is string => Boolean(x)),
      ],
    );
    const host = profiles.get(meeting.hostUserId);
    const attendees = meeting.participants.map(
      (p) => (p.userId ? profiles.get(p.userId)?.name : p.guestName) || 'Guest',
    );
    const transcript = meeting.chatMessages.map((c) => ({
      who: c.senderUserId
        ? profiles.get(c.senderUserId)?.name || 'Member'
        : c.senderGuestName || 'Guest',
      at: c.createdAt,
      text: c.content,
      scope: c.scope,
    }));
    const spokenRows = await listUtteranceRows(id).catch(() => []);
    const spokenTranscript = spokenRows.map((row) => ({
      who: row.speakerName,
      at: row.spokenAt,
      text: row.text,
    }));
    const conversationText = formatConversationNotes(spokenRows) || null;

    let summary = 'Meeting ended.';
    try {
      summary = await generateMeetingSummary({
        title: meeting.title,
        agenda: meeting.agenda,
        hostName: host?.name || 'Host',
        startedAt: meeting.startedAt,
        endedAt: new Date(),
        attendees,
        transcript,
        spokenTranscript,
      });
      await prisma.meeting.update({
        where: { id },
        data: {
          summaryText: summary,
          conversationText,
          summarySentAt: new Date(),
        },
      });
    } catch (err) {
      console.warn('Meeting summary failed:', err);
      await prisma.meeting.update({
        where: { id },
        data: { conversationText },
      }).catch(() => undefined);
    }

    const emails = [
      host?.email,
      ...meeting.participants.map((p) => p.email || (p.userId ? profiles.get(p.userId)?.email : null)),
    ].filter((e): e is string => Boolean(e));

    const when = (meeting.startedAt || meeting.scheduledStart || meeting.createdAt).toLocaleString();
    try {
      await sendMeetingSummaryEmail({
        to: emails,
        title: meeting.title,
        code: meeting.code,
        when,
        agenda: meeting.agenda,
        summary,
        conversation: conversationText,
        joinUrl: meetingJoinUrl(meeting.code),
      });
    } catch (err) {
      console.warn('Meeting summary email failed:', err);
    }

    onProgress?.({ step: 'summary', status: 'done', label: 'All done' });
    const ended = await serializeMeeting(id, userId);
    return ended ? { ...ended, utterances: await listUtteranceRows(id) } : ended;
  },

  async startRecording(
    id: string,
    user: { id: string; roleName?: string; role?: string; permissions?: Record<string, string[]> },
  ) {
    const meeting = await prisma.meeting.findUnique({ where: { id } });
    if (!meeting) throw new Error('Meeting not found');
    if (!canRecordMeeting(meeting.hostUserId, user)) {
      throw new Error('Only the host can record this meeting');
    }
    if (meeting.status !== 'LIVE') throw new Error('Start the meeting before recording');
    await prisma.meeting.update({
      where: { id },
      data: {
        recordEnabled: true,
        egressId: 'local',
      },
    });
    return serializeMeeting(id, user.id);
  },

  async stopRecording(
    id: string,
    user: { id: string; roleName?: string; role?: string; permissions?: Record<string, string[]> },
  ) {
    const meeting = await prisma.meeting.findUnique({ where: { id } });
    if (!meeting) throw new Error('Meeting not found');
    if (!canRecordMeeting(meeting.hostUserId, user)) {
      throw new Error('Only the host can stop recording');
    }
    if (meeting.egressId && meeting.egressId !== 'local') {
      try {
        await stopRoomRecording(meeting.egressId);
      } catch (err) {
        console.warn('Stop LiveKit egress skipped:', err);
      }
    }
    await prisma.meeting.update({
      where: { id },
      data: { recordEnabled: false, egressId: null },
    });
    return serializeMeeting(id, user.id);
  },

  async recordingActive(id: string) {
    const meeting = await prisma.meeting.findUnique({
      where: { id },
      select: { egressId: true },
    });
    return Boolean(meeting?.egressId);
  },

  async getRecordingPlayback(
    id: string,
    user: { id: string; roleName?: string; role?: string; permissions?: Record<string, string[]> },
  ) {
    const meeting = await prisma.meeting.findUnique({
      where: { id },
      include: { participants: true },
    });
    if (!meeting) throw new Error('Meeting not found');
    const allowed =
      meeting.hostUserId === user.id ||
      meeting.participants.some((p) => p.userId === user.id) ||
      canAdminMeetings(user);
    if (!allowed) throw new Error('You do not have access to this recording');
    let signed = await playableRecordingUrl(meeting, { lookupStorage: true });
    if (!signed.url && (meeting.recordingKey || meeting.egressId)) {
      signed = await waitForRecordingFile(meeting, 8);
    }
    if (!signed.url && !meeting.recordingKey && !meeting.recordingUrl) {
      throw new Error('No recording is available for this meeting');
    }
    if (signed.key && signed.key !== meeting.recordingKey) {
      await prisma.meeting.update({
        where: { id },
        data: { recordingKey: signed.key, recordingUrl: signed.url },
      });
    }
    const profiles = await getProfiles(
      meeting.participants.map((p) => p.userId).filter((uid): uid is string => Boolean(uid)),
    );
    const host = profiles.get(meeting.hostUserId) ?? (await getProfile(meeting.hostUserId));
    return {
      url: signed.url || '',
      ready: Boolean(signed.url),
      title: meeting.title,
      code: meeting.code,
      agenda: meeting.agenda,
      summaryText: meeting.summaryText,
      conversationText: meeting.conversationText,
      utterances: await listUtteranceRows(id),
      startedAt: meeting.startedAt,
      endedAt: meeting.endedAt,
      hostName: host?.name || 'Host',
      canDelete: isMeetingElevated(user),
      attendees: meeting.participants
        .filter((p) => p.admission !== 'WAITING' && p.admission !== 'DENIED')
        .map((p) =>
          serializeParticipant({ ...p, profile: p.userId ? profiles.get(p.userId) ?? null : null }),
        ),
    };
  },

  async deleteRecording(
    id: string,
    user: { id: string; roleName?: string; role?: string; permissions?: Record<string, string[]> },
  ) {
    if (!isMeetingElevated(user)) {
      throw new Error('Only an admin can delete a meeting recording');
    }
    const meeting = await prisma.meeting.findUnique({ where: { id } });
    if (!meeting) throw new Error('Meeting not found');
    if (meeting.recordEnabled && meeting.egressId) {
      throw new Error('Stop recording before deleting it');
    }
    const key = await resolveRecordingKey(meeting, { lookupStorage: true });
    if (key) {
      await collabStorage.removeObject(key);
    }
    try {
      const extras = await collabStorage.listObjectKeys(`meetings/${meeting.code}`);
      for (const extra of extras) {
        await collabStorage.removeObject(extra);
      }
    } catch (err) {
      console.warn('Could not list meeting recordings to delete:', err);
    }
    await prisma.meeting.update({
      where: { id },
      data: {
        recordingUrl: null,
        recordingKey: null,
        egressId: null,
      },
    });
    return serializeMeeting(id, user.id);
  },

  async postChat(opts: {
    meetingId: string;
    actor: UserActor | GuestActor;
    content: string;
    scope?: 'ROOM' | 'DIRECT';
    recipientUserId?: string;
    recipientParticipantId?: string;
  }) {
    const content = opts.content.trim();
    if (!content) throw new Error('Message is empty');
    const meeting = await prisma.meeting.findUnique({
      where: { id: opts.meetingId },
      include: { participants: true },
    });
    if (!meeting) throw new Error('Meeting not found');
    if (meeting.status === 'ENDED' || meeting.status === 'CANCELLED') {
      throw new Error('Meeting is not active');
    }
    if (opts.actor.kind === 'guest' && opts.actor.meetingId !== opts.meetingId) {
      throw new Error('Not in this meeting');
    }

    const actor = opts.actor;
    const admitted = meeting.participants.filter(
      (p) => p.admission !== 'WAITING' && p.admission !== 'DENIED',
    );
    const senderParticipant = (() => {
      if (actor.kind === 'guest') {
        const participantId = actor.participantId;
        return (
          admitted.find((p) => p.id === participantId) ??
          meeting.participants.find((p) => p.id === participantId)
        );
      }
      const userId = actor.userId;
      return (
        admitted.find((p) => p.userId === userId) ??
        meeting.participants.find((p) => p.userId === userId)
      );
    })();
    if (!senderParticipant) throw new Error('Join the meeting before sending chat');

    const scope = opts.scope === 'DIRECT' ? 'DIRECT' : 'ROOM';
    let recipient =
      scope === 'DIRECT'
        ? resolveChatRecipient(admitted, {
            participantId: opts.recipientParticipantId,
            userId: opts.recipientUserId,
          })
        : null;
    if (scope === 'DIRECT' && !recipient) {
      throw new Error('Pick someone in this meeting to send a direct message');
    }
    if (recipient && recipient.id === senderParticipant.id) {
      throw new Error('Pick someone else for a direct message');
    }

    const row = await prisma.meetingChatMessage.create({
      data: {
        meetingId: opts.meetingId,
        senderUserId: opts.actor.kind === 'user' ? opts.actor.userId : senderParticipant.userId,
        senderParticipantId: senderParticipant.id,
        senderGuestName: opts.actor.kind === 'guest' ? opts.actor.name : null,
        senderPhotoUrl: opts.actor.photoUrl,
        scope,
        recipientUserId: scope === 'DIRECT' ? recipient?.userId || null : null,
        recipientParticipantId: scope === 'DIRECT' ? recipient?.id || null : null,
        content,
      },
    });
    const recipientName =
      recipient != null
        ? recipient.userId
          ? (await getProfile(recipient.userId))?.name || recipient.guestName || 'Teammate'
          : recipient.guestName || 'Guest'
        : null;
    return serializeChatRow(row, {
      senderName: opts.actor.name,
      senderPhotoUrl: opts.actor.photoUrl,
      recipientName,
    });
  },

  async sttStatus() {
    return getSttHealth();
  },

  async listTranscript(meetingId: string, actor: UserActor | GuestActor) {
    const meeting = await prisma.meeting.findUnique({
      where: { id: meetingId },
      include: { participants: true },
    });
    if (!meeting) throw new Error('Meeting not found');
    const inMeeting =
      actor.kind === 'guest'
        ? actor.meetingId === meetingId &&
          meeting.participants.some((p) => p.id === actor.participantId)
        : meeting.hostUserId === actor.userId ||
          meeting.participants.some((p) => p.userId === actor.userId);
    if (!inMeeting) throw new Error('You are not in this meeting');
    const stt = await getSttHealth();
    return {
      enabled: stt.enabled,
      whisperOnline: stt.online,
      language: meeting.transcriptLanguage,
      conversationText: meeting.conversationText,
      utterances: await listUtteranceRows(meetingId),
    };
  },

  async setTranscriptLanguage(meetingId: string, userId: string, language: string) {
    const meeting = await prisma.meeting.findUnique({ where: { id: meetingId } });
    if (!meeting) throw new Error('Meeting not found');
    if (meeting.hostUserId !== userId) throw new Error('Only the host can change transcript language');
    if (meeting.status === 'ENDED' || meeting.status === 'CANCELLED') {
      throw new Error('This meeting has already ended');
    }
    const transcriptLanguage = normalizeTranscriptLanguage(language);
    await prisma.meeting.update({
      where: { id: meetingId },
      data: { transcriptLanguage },
    });
    return { language: transcriptLanguage };
  },

  async ingestSpeechChunk(
    meetingId: string,
    actor: UserActor | GuestActor,
    input: {
      audioBase64: string;
      audioFormat?: string;
      samplingRate?: number;
      language?: string;
      startedAt?: string;
      endedAt?: string;
    },
  ) {
    if (!isSttConfigured()) {
      return { skipped: true as const, enabled: false };
    }
    if (!getMeetingWhisperEnabled(meetingId)) {
      return { skipped: true as const, enabled: false, whisperPaused: true as const };
    }
    const meeting = await prisma.meeting.findUnique({
      where: { id: meetingId },
      include: { participants: true },
    });
    if (!meeting) throw new Error('Meeting not found');
    if (meeting.status !== 'LIVE') throw new Error('Meeting is not live');

    const participant =
      actor.kind === 'guest'
        ? meeting.participants.find((p) => p.id === actor.participantId)
        : meeting.participants.find((p) => p.userId === actor.userId);
    if (!participant || participant.admission !== 'ADMITTED') {
      throw new Error('You are not in this meeting');
    }
    if (actor.kind === 'guest' && actor.meetingId !== meetingId) {
      throw new Error('You are not in this meeting');
    }

    const audio = (input.audioBase64 || '').replace(/\s/g, '');
    if (audio.length < 80) return { skipped: true as const, enabled: true };
    if (audio.length > 2_500_000) throw new Error('Audio chunk is too large');

    const language = normalizeTranscriptLanguage(input.language || meeting.transcriptLanguage);
    const spoken = await transcribeSpeech({
      audioBase64: audio,
      audioFormat: input.audioFormat,
      samplingRate: input.samplingRate,
      language,
    });
    const text = spoken.text.replace(/\s+/g, ' ').trim();
    if (!text) return { skipped: true as const, enabled: true };

    const spokenAt = input.startedAt ? new Date(input.startedAt) : new Date();
    const endedAt = input.endedAt ? new Date(input.endedAt) : new Date();
    const speakerName = actor.name || participant.guestName || 'Participant';
    const speakerUserId = actor.kind === 'user' ? actor.userId : participant.userId;
    const speakerParticipantId = participant.id;

    const last = await prisma.meetingUtterance.findFirst({
      where: { meetingId },
      orderBy: { spokenAt: 'desc' },
    });
    const gapMs = last?.endedAt ? +spokenAt - +last.endedAt : Number.POSITIVE_INFINITY;
    const sameSpeaker =
      last &&
      last.speakerParticipantId === speakerParticipantId &&
      last.language === language;
    const merged =
      sameSpeaker && last && Number.isFinite(gapMs) && gapMs >= 0 && gapMs < 8000
        ? await prisma.meetingUtterance.update({
            where: { id: last.id },
            data: {
              text: `${last.text} ${text}`.trim(),
              endedAt,
            },
          })
        : await prisma.meetingUtterance.create({
            data: {
              meetingId,
              speakerUserId,
              speakerParticipantId,
              speakerName,
              spokenAt,
              endedAt,
              text,
              language,
              source: spoken.source,
            },
          });

    await refreshConversationText(meetingId).catch(() => undefined);
    return { skipped: false as const, enabled: true, utterance: serializeUtterance(merged) };
  },

  async listChat(meetingId: string, actor: UserActor | GuestActor) {
    const rows = await prisma.meetingChatMessage.findMany({
      where: { meetingId },
      orderBy: { createdAt: 'asc' },
      take: 500,
    });
    const meeting = await prisma.meeting.findUnique({
      where: { id: meetingId },
      include: { participants: true },
    });
    const actorParticipant = (() => {
      if (actor.kind === 'guest') {
        const participantId = actor.participantId;
        return meeting?.participants.find((p) => p.id === participantId);
      }
      const userId = actor.userId;
      return meeting?.participants.find((p) => p.userId === userId);
    })();
    const profiles = await getProfiles([
      ...rows.map((r) => r.senderUserId).filter((id): id is string => Boolean(id)),
      ...rows.map((r) => r.recipientUserId).filter((id): id is string => Boolean(id)),
    ]);
    const participantName = (id: string | null | undefined) => {
      if (!id) return null;
      const p = meeting?.participants.find((row) => row.id === id);
      if (!p) return null;
      if (p.userId) return profiles.get(p.userId)?.name || p.guestName || 'Member';
      return p.guestName || 'Guest';
    };
    return rows
      .filter((r) => chatVisibleTo(r, actor, actorParticipant?.id))
      .map((r) =>
        serializeChatRow(r, {
          senderName: r.senderUserId
            ? profiles.get(r.senderUserId)?.name || 'Member'
            : r.senderGuestName || participantName(r.senderParticipantId) || 'Guest',
          senderPhotoUrl: r.senderUserId
            ? profiles.get(r.senderUserId)?.photoUrl || r.senderPhotoUrl
            : r.senderPhotoUrl,
          recipientName: r.recipientUserId
            ? profiles.get(r.recipientUserId)?.name || 'Teammate'
            : participantName(r.recipientParticipantId),
        }),
      );
  },

  async resolveGuest(token: string): Promise<GuestActor | null> {
    try {
      const decoded = jwt.verify(token, env.JWT_SECRET) as jwt.JwtPayload;
      if (decoded.typ !== 'meet-guest') return null;
      const participant = await prisma.meetingParticipant.findUnique({
        where: { id: String(decoded.participantId) },
      });
      if (!participant || participant.meetingId !== decoded.meetingId) return null;
      return {
        kind: 'guest',
        participantId: participant.id,
        meetingId: participant.meetingId,
        name: participant.guestName || String(decoded.name || 'Guest'),
        photoUrl: participant.photoUrl,
      };
    } catch {
      return null;
    }
  },
};
