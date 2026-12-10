/** Default CRM dashboard analysis copy — stored in crm_settings.kpi_analysis_catalog and editable. */
export type KpiAnalysisEntry = {
  key: string;
  title: string;
  definition: string;
  calculation: string;
  action: string;
};

export const DEFAULT_KPI_ANALYSIS_CATALOG: KpiAnalysisEntry[] = [
  {
    key: 'active_leads',
    title: 'Active Leads',
    definition:
      'Total active customer inquiries currently progressing through your pre-sales telecalling pipeline (excludes soft-deleted and bin leads).',
    calculation: 'Count of non-deleted CRM leads across all campaigns where status is active.',
    action:
      'A high active count indicates a healthy pipeline. Ensure telecallers follow up regularly to keep turnaround times low.',
  },
  {
    key: 'total_leads',
    title: 'Total Leads',
    definition:
      'Total lifetime leads recorded in the CRM across all sources, including active pipeline leads and leads moved to the bin.',
    calculation:
      'Active Leads ({{totalActiveLeads}}) + Bin / Archived Leads ({{binCount}}) = {{totalLeads}} Total.',
    action: 'Evaluates cumulative top-of-funnel lead acquisition volume across historical campaigns.',
  },
  {
    key: 'today_followups',
    title: "Today's Calls",
    definition:
      'Follow-ups, scheduled callbacks, and site visit appointments due for calling today.',
    calculation: "Scheduled follow-up date and time match today's calendar date.",
    action:
      'Top daily priority. Calling scheduled leads on time prevents deal leakage and boosts client trust.',
  },
  {
    key: 'interested_deals',
    title: 'Interested Deals',
    definition:
      'High-intent prospective buyers marked Interested and ready for sales closing.',
    calculation: 'Leads where status is INTERESTED handed over to sales reps.',
    action:
      'Immediate revenue pipeline. Coordinate closely with sales reps to track site visits and token payments.',
  },
  {
    key: 'bin_count',
    title: 'In Bin / Archive',
    definition:
      'Leads removed from the active pipeline (duplicates, invalid phone numbers, or unresponsive leads).',
    calculation: 'Leads marked isDeleted = true in this CRM scope (fully restorable anytime).',
    action:
      'Regularly audit the bin to restore mistakenly deleted leads or permanently purge expired leads.',
  },
  {
    key: 'total_calls',
    title: 'Total Calls Logged',
    definition:
      'Total telephony calls placed by agents through the connected cloud telephony gateway.',
    calculation: 'Total call records synchronized from telephony API and incoming webhooks.',
    action: 'Reflects telecaller outbound cadence and overall team dialing activity.',
  },
  {
    key: 'answered_calls',
    title: 'Answered Calls',
    definition:
      'Successful call connections where the prospect answered the phone and spoke with the telecaller.',
    calculation:
      'Calls where call disposition is ANSWERED / ANSWER / COMPLETED / SUCCESS.',
    action:
      'Direct measure of lead contactability and connection rate. Aim to increase connection rates with optimal call timing.',
  },
  {
    key: 'missed_calls',
    title: 'Missed / Busy',
    definition:
      'Outbound dialing attempts where the customer line was busy, unanswered, or connection failed.',
    calculation:
      'Calls where telephony returned status MISSED, NOANSWER, BUSY, FAILED, or CANCELLED.',
    action:
      'Pending retry queue. Re-schedule outbound attempts at different hours or send automated WhatsApp follow-ups.',
  },
  {
    key: 'talk_time',
    title: 'Total Talk Time',
    definition: 'Cumulative customer conversation time logged across all telecallers.',
    calculation: 'Sum of all customer talk duration seconds converted into minutes ({{totalTalkTimeMinutes}}m).',
    action:
      'Quality benchmark. Higher talk time per call correlates strongly with thorough lead qualification and rapport building.',
  },
  {
    key: 'fresh_leads',
    title: 'Fresh Leads',
    definition:
      'New incoming leads from Excel imports or webhooks that have not yet progressed past Not Started.',
    calculation: 'Leads where status = NOT_STARTED.',
    action:
      'Speed-to-lead is critical. Prioritize first contact on new inquiries as soon as they enter the pipeline.',
  },
  {
    key: 'conversion_rate',
    title: 'Conversion Rate',
    definition:
      'Percentage of active leads that successfully progressed into Interested Deals.',
    calculation:
      'Interested Deals ({{interestedDeals}}) ÷ Active Pipeline Leads ({{totalActiveLeads}}) × 100%.',
    action:
      'Core efficiency KPI. Evaluates lead source quality, telecaller pitch effectiveness, and funnel health.',
  },
];
