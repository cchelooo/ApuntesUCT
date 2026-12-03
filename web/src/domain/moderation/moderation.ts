export type AdministrativeRole = 'MODERATOR' | 'ADMIN';
export type ModerationAction =
  'APPROVE' | 'REJECT' | 'VERIFY' | 'REVOKE_VERIFICATION' | 'RETIRE' | 'REOPEN';
export type ModerationQueueStatus =
  'PENDING_REVIEW' | 'PUBLISHED' | 'REJECTED' | 'RETIRED';
export type ModerationOperationState =
  'PENDING_APPLICATION' | 'APPLIED' | 'FAILED';

export interface ModerationDecision {
  materialId: string;
  action: ModerationAction;
  reason?: string;
  expectedRevision: number;
  accessToken: string;
  role: AdministrativeRole | string;
  idempotencyKey: string;
}

export interface ModerationDecisionReceipt {
  httpStatus: number;
  state: ModerationOperationState;
  operationId: string;
  result: ModerationOperation['result'];
  failure: ModerationOperation['failure'];
}

export interface ModerationVersion {
  id: string;
  versionNumber: number;
  originalFilename: string;
  mimeType: string;
  fileSize: string;
  createdAt: string;
}

export interface ModerationMaterial {
  id: string;
  uploaderId: string;
  title: string;
  description: string | null;
  materialType: string;
  externalLink: string | null;
  status: string;
  verified: boolean;
  revision: number;
  currentVersionId: string | null;
  versions: ModerationVersion[];
  createdAt: string;
  updatedAt: string;
}

export interface ModerationMaterialPage {
  items: ModerationMaterial[];
  page: number;
  pageSize: number;
  total: number;
}

export interface ModerationFileDownload {
  blob: Blob;
  filename: string;
}

export interface ModerationOperationRequest {
  operationId: string;
  materialId: string;
  action: ModerationAction;
  accessToken: string;
  role: AdministrativeRole | string;
}

export interface ModerationOperation {
  operationId: string;
  materialId: string;
  action: ModerationAction;
  state: ModerationOperationState;
  result: {
    materialId: string;
    status: string;
    verified: boolean;
    revision: number;
  } | null;
  failure: {
    statusCode: number;
    code: string;
    message: string;
  } | null;
}

export interface ModerationAdapter {
  submitDecision(
    decision: ModerationDecision
  ): Promise<ModerationDecisionReceipt>;
  getOperation(
    request: ModerationOperationRequest,
    signal?: AbortSignal
  ): Promise<ModerationOperation>;
}

export function canModerate(role: unknown): role is AdministrativeRole {
  return role === 'MODERATOR' || role === 'ADMIN';
}
