import assert from "node:assert/strict";
import { isEvidenceReadyForDownload } from "../supabase/functions/guest-collaboration/evidence-access.mjs";

const cases = [
  [{ upload_status: "complete", scan_status: "pending_scan", metadata_status: "not_processed" }, false],
  [{ upload_status: "uploading", scan_status: "clean", metadata_status: "stripped", operation_id: "op", invitation_id: "invite", session_id: "session", object_path: "op/invite/session/a.pdf", sanitized_object_path: "op/invite/session/sanitized/a.pdf" }, false],
  [{ upload_status: "complete", scan_status: "clean", metadata_status: "not_processed" }, false],
  [{ upload_status: "complete", scan_status: "clean", metadata_status: "processed" }, false],
  [{ upload_status: "complete", scan_status: "rejected", metadata_status: "stripped" }, false],
  [{ upload_status: "complete", scan_status: "pending_scan", metadata_status: "stripped" }, false],
  [{ upload_status: "complete", scan_status: "clean", metadata_status: "stripped" }, false],
  [{ upload_status: "complete", scan_status: "clean", metadata_status: "stripped", operation_id: "op", invitation_id: "invite", session_id: "session", object_path: "op/invite/session/a.pdf" }, false],
  [{ upload_status: "complete", scan_status: "clean", metadata_status: "stripped", operation_id: "op", invitation_id: "invite", session_id: "session", object_path: "op/invite/session/a.pdf", sanitized_object_path: "op/invite/session/a.pdf" }, false],
  [{ upload_status: "complete", scan_status: "clean", metadata_status: "stripped", operation_id: "op", invitation_id: "invite", session_id: "session", object_path: "op/invite/session/a.pdf", sanitized_object_path: "other/invite/session/sanitized/a.pdf" }, false],
  [{ upload_status: "complete", scan_status: "clean", metadata_status: "stripped", operation_id: "op", invitation_id: "invite", session_id: "session", object_path: "op/invite/session/a.pdf", sanitized_object_path: "op/invite/session/sanitized/a.pdf" }, true],
  [null, false],
  [undefined, false],
];

for (const [evidence, expected] of cases) {
  assert.equal(isEvidenceReadyForDownload(evidence), expected);
}

console.log("guest-evidence-access: PASS");
