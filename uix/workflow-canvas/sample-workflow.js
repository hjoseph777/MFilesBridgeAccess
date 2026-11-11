// Sample workflow for the canvas, in the README's input contract. Shown only when the
// dashboard is opened without real data (CustomData.workflow is null), so there is
// something visible to check the extension against. Illustrative — not a real vault workflow.
// Keep in sync with sample-workflow.json, which scripts/create-workflow-from-spec.ps1 reads
// to create the same workflow in a vault.
const SAMPLE_WORKFLOW = {
  name: 'Canvas Sample - Invoice Approval',
  states: [
    { id: 'received', name: 'Invoice Received', initial: true, x: 40, y: 160 },
    { id: 'vendor-check', name: 'Vendor Check', x: 260, y: 160 },
    { id: 'vendor-fix', name: 'Vendor Correction', x: 260, y: 330 },
    { id: 'review', name: 'Manager Review', x: 480, y: 160 },
    { id: 'approved', name: 'Approved', x: 700, y: 70 },
    { id: 'rejected', name: 'Rejected', x: 700, y: 250 },
    { id: 'erp', name: 'Sent to ERP', x: 920, y: 70 },
  ],
  transitions: [
    { from: 'received', to: 'vendor-check', name: 'Start', automatic: true },
    { from: 'vendor-check', to: 'review', name: 'Found', automatic: true },
    { from: 'vendor-check', to: 'vendor-fix', name: 'Not found', automatic: true },
    { from: 'vendor-fix', to: 'vendor-check', name: 'Retry' },
    { from: 'review', to: 'approved', name: 'Approve' },
    { from: 'review', to: 'rejected', name: 'Reject' },
    { from: 'approved', to: 'erp', name: 'Export', automatic: true },
  ],
};
