import { prisma } from '../../config/prisma';
import { isSmtpConfigured, sendBirthdayWishEmail } from '../../utils/mailer';

const IST_OFFSET_MS = 330 * 60 * 1000;
/** Send birthday emails starting at 10:30 AM IST */
const SEND_AT_MINUTES = 10 * 60 + 30;

let running = false;
/** Dedup within this process: `YYYY-MM-DD:employeeId` */
const sentToday = new Set<string>();
let lastYmd = '';

function istParts(now = new Date()) {
  const shifted = new Date(now.getTime() + IST_OFFSET_MS);
  const year = shifted.getUTCFullYear();
  const month = shifted.getUTCMonth();
  const day = shifted.getUTCDate();
  const minutes = shifted.getUTCHours() * 60 + shifted.getUTCMinutes();
  const ymd = `${year}-${String(month + 1).padStart(2, '0')}-${String(day).padStart(2, '0')}`;
  return { year, month, day, minutes, ymd };
}

function pickEmail(
  addresses: Array<{ personalEmail: string | null; instituteEmail: string | null }>,
): string | null {
  for (const a of addresses) {
    const inst = (a.instituteEmail || '').trim();
    if (inst && inst.includes('@')) return inst;
  }
  for (const a of addresses) {
    const pers = (a.personalEmail || '').trim();
    if (pers && pers.includes('@')) return pers;
  }
  return null;
}

/**
 * Auto-send birthday wish emails at/after 10:30 AM IST.
 * Safe to call every few minutes; each employee is emailed at most once per day.
 */
export async function runBirthdayEmails() {
  if (running) return;
  running = true;
  try {
    if (!isSmtpConfigured()) return;

    const { year, month, day, minutes, ymd } = istParts();
    if (minutes < SEND_AT_MINUTES) return;

    if (lastYmd !== ymd) {
      sentToday.clear();
      lastYmd = ymd;
    }

    const employees = await prisma.employee.findMany({
      where: {
        status: 'ACTIVE',
        personalInfo: { isNot: null },
      },
      select: {
        id: true,
        generalInfo: { select: { fullName: true } },
        personalInfo: { select: { birthDate: true } },
        addresses: {
          select: { personalEmail: true, instituteEmail: true },
        },
      },
      take: 5000,
    });

    let sent = 0;
    let skipped = 0;

    for (const emp of employees) {
      const bd = emp.personalInfo?.birthDate;
      if (!bd) {
        skipped++;
        continue;
      }
      const by = bd.getUTCFullYear();
      const bm = bd.getUTCMonth();
      const bdDay = bd.getUTCDate();
      if (by <= 1970 && bm === 0 && bdDay === 1) {
        skipped++;
        continue;
      }
      if (bm !== month || bdDay !== day) {
        skipped++;
        continue;
      }

      const key = `${ymd}:${emp.id}`;
      if (sentToday.has(key)) {
        skipped++;
        continue;
      }

      const email = pickEmail(emp.addresses);
      if (!email) {
        skipped++;
        continue;
      }

      const name = emp.generalInfo?.fullName?.trim() || `Employee #${emp.id}`;
      const turningAge = year - by;

      try {
        await sendBirthdayWishEmail(email, {
          name,
          age: turningAge > 0 && turningAge < 120 ? turningAge : null,
        });
        sentToday.add(key);
        sent++;
      } catch (err) {
        console.error(`[birthdayEmail] Failed for employee ${emp.id}:`, err);
      }
    }

    if (sent > 0) {
      console.log(`[birthdayEmail] Sent ${sent} wish(es) for ${ymd} IST (skipped ${skipped})`);
    }
  } catch (err) {
    console.error('[birthdayEmail] Job error:', err);
  } finally {
    running = false;
  }
}
