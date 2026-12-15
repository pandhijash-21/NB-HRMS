import '../../lookups/domain/lookup_models.dart';

/// System lookup categories for Visitor Management & Front Desk.
/// These map directly to [LOOKUP_CATEGORIES] in backend and [systemLookup] rows in DB.
const String kVisitorType = 'VISITOR_TYPE';
const String kVisitorPurpose = 'VISITOR_PURPOSE';
const String kVisitorMeetingLocation = 'VISITOR_MEETING_LOCATION';
const String kVisitorIdType = 'VISITOR_ID_TYPE';
const String kCourierCompany = 'COURIER_COMPANY';
const String kVisitorAssetType = 'VISITOR_ASSET_TYPE';

/// Built-in fallback options so front desk dropdowns are fully functional
/// even before custom lookup configurations are seeded in DB.
final List<LookupOption> kDefaultVisitorIdTypes = [
  const LookupOption(id: 'v_id_1', category: kVisitorIdType, code: 'AADHAAR', label: 'Aadhaar Card', sortOrder: 1),
  const LookupOption(id: 'v_id_2', category: kVisitorIdType, code: 'PAN', label: 'PAN Card', sortOrder: 2),
  const LookupOption(id: 'v_id_3', category: kVisitorIdType, code: 'DRIVING_LICENSE', label: 'Driving License', sortOrder: 3),
  const LookupOption(id: 'v_id_4', category: kVisitorIdType, code: 'PASSPORT', label: 'Passport', sortOrder: 4),
  const LookupOption(id: 'v_id_5', category: kVisitorIdType, code: 'VOTER_ID', label: 'Voter ID', sortOrder: 5),
  const LookupOption(id: 'v_id_6', category: kVisitorIdType, code: 'COMPANY_ID', label: 'Company / Employee ID', sortOrder: 6),
  const LookupOption(id: 'v_id_7', category: kVisitorIdType, code: 'OTHER_GOVT_ID', label: 'Other Govt ID', sortOrder: 7),
];

final List<LookupOption> kDefaultVisitorTypes = [
  const LookupOption(id: 'v_typ_1', category: kVisitorType, code: 'VISITOR', label: 'Visitor', sortOrder: 1),
  const LookupOption(id: 'v_typ_cp', category: kVisitorType, code: 'CP', label: 'CP', sortOrder: 2),
  const LookupOption(id: 'v_typ_ca', category: kVisitorType, code: 'CA', label: 'CA', sortOrder: 3),
  const LookupOption(id: 'v_typ_dsa', category: kVisitorType, code: 'DSA', label: 'DSA', sortOrder: 4),
  const LookupOption(id: 'v_typ_cpc', category: kVisitorType, code: 'CP_CUSTOMER', label: 'CP Customer', sortOrder: 5),
  const LookupOption(id: 'v_typ_cac', category: kVisitorType, code: 'CA_CUSTOMER', label: 'CA Customer', sortOrder: 6),
  const LookupOption(id: 'v_typ_dsac', category: kVisitorType, code: 'DSA_CUSTOMER', label: 'DSA Customer', sortOrder: 7),
  const LookupOption(id: 'v_typ_dc', category: kVisitorType, code: 'DIRECT_CLIENT', label: 'Direct Client', sortOrder: 8),
  const LookupOption(id: 'v_typ_vcp', category: kVisitorType, code: 'VISITOR_CP', label: 'Visitor CP (Unregistered)', sortOrder: 9),
  const LookupOption(id: 'v_typ_vca', category: kVisitorType, code: 'VISITOR_CA', label: 'Visitor CA (Unregistered)', sortOrder: 10),
  const LookupOption(id: 'v_typ_vdsa', category: kVisitorType, code: 'VISITOR_DSA', label: 'Visitor DSA (Unregistered)', sortOrder: 11),
  const LookupOption(id: 'v_typ_7', category: kVisitorType, code: 'OTHER', label: 'Other', sortOrder: 12),
];

final List<LookupOption> kDefaultVisitorPurposes = [
  const LookupOption(id: 'v_pur_1', category: kVisitorPurpose, code: 'BUSINESS_MEETING', label: 'Business Meeting', sortOrder: 1),
  const LookupOption(id: 'v_pur_2', category: kVisitorPurpose, code: 'JOB_INTERVIEW', label: 'Job Interview', sortOrder: 2),
  const LookupOption(id: 'v_pur_3', category: kVisitorPurpose, code: 'VENDOR_MEET', label: 'Vendor Discussion', sortOrder: 3),
  const LookupOption(id: 'v_pur_4', category: kVisitorPurpose, code: 'MAINTENANCE_SERVICE', label: 'Maintenance / Service', sortOrder: 4),
  const LookupOption(id: 'v_pur_5', category: kVisitorPurpose, code: 'SITE_INSPECTION', label: 'Site Inspection / Audit', sortOrder: 5),
  const LookupOption(id: 'v_pur_6', category: kVisitorPurpose, code: 'DELIVERY_PICKUP', label: 'Delivery / Pickup', sortOrder: 6),
  const LookupOption(id: 'v_pur_7', category: kVisitorPurpose, code: 'OTHER', label: 'Other', sortOrder: 7),
];

final List<LookupOption> kDefaultVisitorMeetingLocations = [
  const LookupOption(id: 'v_loc_1', category: kVisitorMeetingLocation, code: 'CONF_MAIN', label: 'Main Conference Room', sortOrder: 1),
  const LookupOption(id: 'v_loc_2', category: kVisitorMeetingLocation, code: 'MEET_A', label: 'Meeting Room A', sortOrder: 2),
  const LookupOption(id: 'v_loc_3', category: kVisitorMeetingLocation, code: 'MEET_B', label: 'Meeting Room B', sortOrder: 3),
  const LookupOption(id: 'v_loc_4', category: kVisitorMeetingLocation, code: 'POD_1', label: 'Discussion Pod 1', sortOrder: 4),
  const LookupOption(id: 'v_loc_5', category: kVisitorMeetingLocation, code: 'POD_2', label: 'Discussion Pod 2', sortOrder: 5),
  const LookupOption(id: 'v_loc_6', category: kVisitorMeetingLocation, code: 'RECEPTION_LOUNGE', label: 'Reception Lounge', sortOrder: 6),
  const LookupOption(id: 'v_loc_7', category: kVisitorMeetingLocation, code: 'DIRECTOR_CABIN', label: 'Director Cabin', sortOrder: 7),
];

final List<LookupOption> kDefaultCourierCompanies = [
  const LookupOption(id: 'c_cmp_1', category: kCourierCompany, code: 'BLUE_DART', label: 'Blue Dart', sortOrder: 1),
  const LookupOption(id: 'c_cmp_2', category: kCourierCompany, code: 'DTDC', label: 'DTDC', sortOrder: 2),
  const LookupOption(id: 'c_cmp_3', category: kCourierCompany, code: 'DHL', label: 'DHL Express', sortOrder: 3),
  const LookupOption(id: 'c_cmp_4', category: kCourierCompany, code: 'FEDEX', label: 'FedEx', sortOrder: 4),
  const LookupOption(id: 'c_cmp_5', category: kCourierCompany, code: 'DELHIVERY', label: 'Delhivery', sortOrder: 5),
  const LookupOption(id: 'c_cmp_6', category: kCourierCompany, code: 'SPEED_POST', label: 'Speed Post / India Post', sortOrder: 6),
  const LookupOption(id: 'c_cmp_7', category: kCourierCompany, code: 'PROFESSIONAL', label: 'The Professional Couriers', sortOrder: 7),
  const LookupOption(id: 'c_cmp_8', category: kCourierCompany, code: 'HAND_DELIVERY', label: 'Hand Delivery / Local Courier', sortOrder: 8),
  const LookupOption(id: 'c_cmp_9', category: kCourierCompany, code: 'OTHER', label: 'Other', sortOrder: 9),
];
