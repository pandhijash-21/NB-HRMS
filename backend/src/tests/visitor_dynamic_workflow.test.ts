import assert from 'node:assert/strict';
import {
  DEFAULT_VISITOR_WORKFLOWS,
  mergeVisitorWorkflows,
  normalizeWorkflowItem,
  resolveWorkflowForType,
} from '../modules/visitors/visitorWorkflows';

function run() {
  // 1. Default workflows preserve expected behaviors
  const channelPartner = resolveWorkflowForType(DEFAULT_VISITOR_WORKFLOWS, 'CHANNEL_PARTNER');
  assert.equal(channelPartner.workflowMode, 'REGISTERED_CP');
  assert.equal(channelPartner.createsLeadOnCheckIn, true);
  assert.equal(channelPartner.syncsLeadToHub, true);
  assert.equal(channelPartner.requiresAssignedStaff, false);
  assert.equal(channelPartner.allowsCpTransfer, false);
  assert.equal(channelPartner.isUnregisteredCp, false);

  const visitorCp = resolveWorkflowForType(DEFAULT_VISITOR_WORKFLOWS, 'VISITOR_CP');
  assert.equal(visitorCp.workflowMode, 'UNREGISTERED_CP');
  assert.equal(visitorCp.isUnregisteredCp, true);
  assert.equal(visitorCp.createsLeadOnCheckIn, false);
  assert.equal(visitorCp.syncsLeadToHub, false);

  const directClient = resolveWorkflowForType(DEFAULT_VISITOR_WORKFLOWS, 'CLIENT');
  assert.equal(directClient.workflowMode, 'DIRECT_CLIENT');
  assert.equal(directClient.createsLeadOnCheckIn, false);

  const cpCustomer = resolveWorkflowForType(DEFAULT_VISITOR_WORKFLOWS, 'CP_CUSTOMER');
  assert.equal(cpCustomer.workflowMode, 'CP_CUSTOMER');
  assert.equal(cpCustomer.showReferringCpPicker, true);
  assert.equal(cpCustomer.requiresAssignedStaff, true);
  assert.equal(cpCustomer.createsLeadOnCheckIn, true);
  assert.equal(cpCustomer.syncsLeadToHub, true);
  assert.equal(cpCustomer.allowsCpTransfer, true);

  // 2. Merging stored custom workflows + SystemLookup rows overrides defaults cleanly
  const merged = mergeVisitorWorkflows(
    [
      {
        code: 'CORPORATE_PARTNER',
        label: 'Corporate Partner',
        workflowMode: 'REGISTERED_CP',
        requiresCompanyClient: true,
        requiresAssignedStaff: true,
        showHubCpPicker: true,
        createsLeadOnCheckIn: true,
        syncsLeadToHub: true,
        allowsCpTransfer: true,
        showInPublicForm: false,
      },
    ],
    [{ code: 'CLIENT', label: 'Direct Walk-In Client', isActive: true, sortOrder: 1 }],
  );

  const corp = resolveWorkflowForType(merged, 'CORPORATE_PARTNER');
  assert.equal(corp.label, 'Corporate Partner');
  assert.equal(corp.createsLeadOnCheckIn, true);
  assert.equal(corp.showInPublicForm, false);

  const updatedClient = resolveWorkflowForType(merged, 'CLIENT');
  assert.equal(updatedClient.label, 'Direct Walk-In Client');

  // 3. Normalization uppercases codes and replaces spaces
  const norm = normalizeWorkflowItem({ code: 'vip guest', label: 'VIP Guest' });
  assert.ok(norm);
  assert.equal(norm.code, 'VIP_GUEST');

  console.log('visitor_dynamic_workflow.test.ts: all assertions passed');
}

run();
