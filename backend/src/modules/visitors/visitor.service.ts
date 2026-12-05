import { prisma } from '../../config/prisma';
import { emitErpUpdate } from '../collaboration/socket';

export interface CheckInVisitorInput {
  visitorName: string;
  phoneNumber: string;
  email?: string;
  companyName?: string;
  photoUrl?: string;
  govIdType?: string;
  govIdNumber?: string;
  visitorType: string;
  purpose: string;
  meetingLocation?: string;
  hostEmployeeId: number;
  assetsDeclared?: string;
  vehicleNumber?: string;
  remarks?: string;
  passNumber?: string;
  subOrganization?: string;
  buildingId?: string;
  buildingName?: string;
}

export const visitorService = {
  async generatePassNumber(prefix = 'NB-VIS-'): Promise<string> {
    const today = new Date();
    const dateStr = today.toISOString().slice(0, 10).replace(/-/g, '');
    const randomSuffix = Math.floor(1000 + Math.random() * 9000).toString();
    return `${prefix}${dateStr}-${randomSuffix}`;
  },

  async checkIn(input: CheckInVisitorInput, receptionistId?: string) {
    const passNumber = input.passNumber?.trim() || (await this.generatePassNumber());

    const row = await (prisma as any).visitorLog.create({
      data: {
        passNumber,
        visitorName: input.visitorName.trim(),
        phoneNumber: input.phoneNumber.trim(),
        email: input.email?.trim() || null,
        companyName: input.companyName?.trim() || null,
        photoUrl: input.photoUrl || null,
        govIdType: input.govIdType || null,
        govIdNumber: input.govIdNumber?.trim() || null,
        visitorType: input.visitorType || 'CLIENT',
        purpose: input.purpose.trim(),
        meetingLocation: input.meetingLocation?.trim() || null,
        hostEmployeeId: input.hostEmployeeId,
        assetsDeclared: input.assetsDeclared?.trim() || null,
        vehicleNumber: input.vehicleNumber?.trim() || null,
        remarks: input.remarks?.trim() || null,
        status: 'CHECKED_IN',
        checkInTime: new Date(),
        receptionistId: receptionistId || null,
        subOrganization: input.subOrganization || null,
        buildingId: input.buildingId || null,
        buildingName: input.buildingName || null,
      },
    });

    try {
      emitErpUpdate('visitors', 'desk', 'check-in');
    } catch (_) {}

    return row;
  },

  async checkOut(id: string, remarks?: string) {
    const existing = await (prisma as any).visitorLog.findUnique({
      where: { id },
    });
    if (!existing) {
      throw new Error('Visitor log not found');
    }

    const checkOutTime = new Date();
    const checkInTime = new Date(existing.checkInTime);
    const durationMinutes = Math.max(1, Math.round((checkOutTime.getTime() - checkInTime.getTime()) / 60000));

    const updated = await (prisma as any).visitorLog.update({
      where: { id },
      data: {
        status: 'CHECKED_OUT',
        checkOutTime,
        durationMinutes,
        remarks: remarks?.trim() || existing.remarks,
      },
    });

    try {
      emitErpUpdate('visitors', 'desk', 'check-out');
    } catch (_) {}

    return updated;
  },

  async preRegister(input: CheckInVisitorInput, receptionistId?: string) {
    const passNumber = input.passNumber?.trim() || (await this.generatePassNumber());

    const row = await (prisma as any).visitorLog.create({
      data: {
        passNumber,
        visitorName: input.visitorName.trim(),
        phoneNumber: input.phoneNumber.trim(),
        email: input.email?.trim() || null,
        companyName: input.companyName?.trim() || null,
        photoUrl: input.photoUrl || null,
        govIdType: input.govIdType || null,
        govIdNumber: input.govIdNumber?.trim() || null,
        visitorType: input.visitorType || 'CLIENT',
        purpose: input.purpose.trim(),
        meetingLocation: input.meetingLocation?.trim() || null,
        hostEmployeeId: input.hostEmployeeId,
        assetsDeclared: input.assetsDeclared?.trim() || null,
        vehicleNumber: input.vehicleNumber?.trim() || null,
        remarks: input.remarks?.trim() || null,
        status: 'EXPECTED',
        checkInTime: new Date(),
        receptionistId: receptionistId || null,
        subOrganization: input.subOrganization || null,
        buildingId: input.buildingId || null,
        buildingName: input.buildingName || null,
      },
    });

    try {
      emitErpUpdate('visitors', 'desk', 'pre-register');
    } catch (_) {}

    return row;
  },

  async lookupByPhone(phoneNumber: string) {
    const cleanPhone = phoneNumber.trim();
    const recent = await (prisma as any).visitorLog.findFirst({
      where: { phoneNumber: cleanPhone },
      orderBy: { createdAt: 'desc' },
    });
    if (!recent) return null;

    const totalVisits = await (prisma as any).visitorLog.count({
      where: { phoneNumber: cleanPhone },
    });

    return {
      visitorName: recent.visitorName,
      phoneNumber: recent.phoneNumber,
      email: recent.email,
      companyName: recent.companyName,
      photoUrl: recent.photoUrl,
      govIdType: recent.govIdType,
      govIdNumber: recent.govIdNumber,
      visitorType: recent.visitorType,
      totalVisits,
      lastVisitDate: recent.checkInTime,
      lastHostId: recent.hostEmployeeId,
    };
  },

  async list(query?: {
    status?: string;
    search?: string;
    subOrganization?: string;
    buildingId?: string;
    limit?: number;
    offset?: number;
  }) {
    const where: any = {};

    if (query?.status && query.status !== 'ALL') {
      where.status = query.status;
    }

    if (query?.subOrganization) {
      where.subOrganization = query.subOrganization;
    }

    if (query?.buildingId) {
      where.buildingId = query.buildingId;
    }

    if (query?.search?.trim()) {
      const q = query.search.trim();
      where.OR = [
        { visitorName: { contains: q, mode: 'insensitive' } },
        { phoneNumber: { contains: q, mode: 'insensitive' } },
        { companyName: { contains: q, mode: 'insensitive' } },
        { passNumber: { contains: q, mode: 'insensitive' } },
        { purpose: { contains: q, mode: 'insensitive' } },
      ];
    }

    return (prisma as any).visitorLog.findMany({
      where,
      orderBy: { checkInTime: 'desc' },
      take: query?.limit || 100,
      skip: query?.offset || 0,
    });
  },

  async getStats(subOrganization?: string, buildingId?: string) {
    const todayStart = new Date();
    todayStart.setHours(0, 0, 0, 0);

    const whereBase: any = {};
    if (subOrganization) whereBase.subOrganization = subOrganization;
    if (buildingId) whereBase.buildingId = buildingId;

    const [inBuilding, expectedToday, checkedOutToday, totalToday, couriersPending] = await Promise.all([
      (prisma as any).visitorLog.count({
        where: { ...whereBase, status: 'CHECKED_IN' },
      }),
      (prisma as any).visitorLog.count({
        where: {
          ...whereBase,
          status: 'EXPECTED',
          checkInTime: { gte: todayStart },
        },
      }),
      (prisma as any).visitorLog.count({
        where: {
          ...whereBase,
          status: 'CHECKED_OUT',
          checkOutTime: { gte: todayStart },
        },
      }),
      (prisma as any).visitorLog.count({
        where: {
          ...whereBase,
          checkInTime: { gte: todayStart },
        },
      }),
      (prisma as any).courierLog.count({
        where: { ...whereBase, status: 'PENDING' },
      }),
    ]);

    // Overstay: checked in earlier than 4 hours ago and still CHECKED_IN
    const fourHoursAgo = new Date(Date.now() - 4 * 60 * 60 * 1000);
    const overstayCount = await (prisma as any).visitorLog.count({
      where: {
        ...whereBase,
        status: 'CHECKED_IN',
        checkInTime: { lte: fourHoursAgo },
      },
    });

    return {
      inBuilding,
      expectedToday,
      checkedOutToday,
      totalToday,
      overstayCount,
      couriersPending,
    };
  },

  // ── Courier Management ───────────────────────────────────────────────────

  async createCourier(data: {
    courierCompany: string;
    trackingNumber?: string;
    senderName?: string;
    recipientId: number;
    remarks?: string;
    subOrganization?: string;
    receivedById?: string;
    buildingId?: string;
  }) {
    const row = await (prisma as any).courierLog.create({
      data: {
        courierCompany: data.courierCompany.trim(),
        trackingNumber: data.trackingNumber?.trim() || null,
        senderName: data.senderName?.trim() || null,
        recipientId: data.recipientId,
        remarks: data.remarks?.trim() || null,
        status: 'PENDING',
        receivedById: data.receivedById || null,
        subOrganization: data.subOrganization || null,
        buildingId: data.buildingId || null,
      },
    });

    try {
      emitErpUpdate('visitors', 'couriers', 'create');
    } catch (_) {}

    return row;
  },

  async collectCourier(id: string, remarks?: string) {
    const row = await (prisma as any).courierLog.update({
      where: { id },
      data: {
        status: 'COLLECTED',
        collectedAt: new Date(),
        remarks: remarks?.trim() || undefined,
      },
    });

    try {
      emitErpUpdate('visitors', 'couriers', 'collect');
    } catch (_) {}

    return row;
  },

  async listCouriers(query?: { status?: string; subOrganization?: string; buildingId?: string }) {
    const where: any = {};
    if (query?.status && query.status !== 'ALL') where.status = query.status;
    if (query?.subOrganization) where.subOrganization = query.subOrganization;
    if (query?.buildingId) where.buildingId = query.buildingId;

    return (prisma as any).courierLog.findMany({
      where,
      orderBy: { receivedAt: 'desc' },
      take: 100,
    });
  },

  // ── Building & Desk Operator Management ──────────────────────────────────

  async listBuildings(query?: { subOrganization?: string; includeInactive?: boolean }) {
    const where: any = {};
    if (!query?.includeInactive) where.isActive = true;
    if (query?.subOrganization) where.subOrganization = query.subOrganization;

    return (prisma as any).visitorBuilding.findMany({
      where,
      orderBy: { name: 'asc' },
    });
  },

  async getBuilding(id: string) {
    return (prisma as any).visitorBuilding.findUnique({
      where: { id },
    });
  },

  async createBuilding(data: {
    name: string;
    code?: string;
    address?: string;
    gateName?: string;
    operatorEmployeeId?: number;
    operatorUserId?: string;
    operatorName?: string;
    subOrganization?: string;
  }) {
    const row = await (prisma as any).visitorBuilding.create({
      data: {
        name: data.name.trim(),
        code: data.code?.trim() || null,
        address: data.address?.trim() || null,
        gateName: data.gateName?.trim() || null,
        operatorEmployeeId: data.operatorEmployeeId || null,
        operatorUserId: data.operatorUserId || null,
        operatorName: data.operatorName?.trim() || null,
        subOrganization: data.subOrganization || null,
        isActive: true,
      },
    });

    try {
      emitErpUpdate('visitors', 'buildings', 'create');
    } catch (_) {}

    return row;
  },

  async updateBuilding(
    id: string,
    data: {
      name?: string;
      code?: string;
      address?: string;
      gateName?: string;
      operatorEmployeeId?: number | null;
      operatorUserId?: string | null;
      operatorName?: string | null;
      isActive?: boolean;
    }
  ) {
    const row = await (prisma as any).visitorBuilding.update({
      where: { id },
      data: {
        ...(data.name ? { name: data.name.trim() } : {}),
        ...(data.code !== undefined ? { code: data.code?.trim() || null } : {}),
        ...(data.address !== undefined ? { address: data.address?.trim() || null } : {}),
        ...(data.gateName !== undefined ? { gateName: data.gateName?.trim() || null } : {}),
        ...(data.operatorEmployeeId !== undefined ? { operatorEmployeeId: data.operatorEmployeeId } : {}),
        ...(data.operatorUserId !== undefined ? { operatorUserId: data.operatorUserId } : {}),
        ...(data.operatorName !== undefined ? { operatorName: data.operatorName } : {}),
        ...(data.isActive !== undefined ? { isActive: data.isActive } : {}),
      },
    });

    try {
      emitErpUpdate('visitors', 'buildings', 'update');
    } catch (_) {}

    return row;
  },

  async deleteBuilding(id: string) {
    // Non-destructive soft delete
    const row = await (prisma as any).visitorBuilding.update({
      where: { id },
      data: { isActive: false },
    });

    try {
      emitErpUpdate('visitors', 'buildings', 'delete');
    } catch (_) {}

    return row;
  },

  async getOperatorAssignment(userId?: string, employeeId?: number) {
    if (!userId && !employeeId) return null;
    const orConditions: any[] = [];
    if (userId) orConditions.push({ operatorUserId: userId });
    if (employeeId) orConditions.push({ operatorEmployeeId: employeeId });

    return (prisma as any).visitorBuilding.findFirst({
      where: {
        isActive: true,
        OR: orConditions,
      },
    });
  },

  // ── Desk Configuration ───────────────────────────────────────────────────

  async getConfig(subOrganization?: string) {
    const conf = await (prisma as any).visitorDeskConfig.findFirst({
      where: subOrganization ? { subOrganization } : {},
    });
    return conf || {
      requirePhoto: false,
      requireGovtId: false,
      requireVehicle: false,
      overstayThresholdHours: 4,
      passNumberPrefix: 'NB-VIS-',
      autoNotifyHost: true,
    };
  },

  async updateConfig(subOrganization: string | undefined, data: any) {
    return (prisma as any).visitorDeskConfig.upsert({
      where: { subOrganization: subOrganization || '__GLOBAL__' },
      create: {
        subOrganization: subOrganization || '__GLOBAL__',
        ...data,
      },
      update: data,
    });
  },
};
