export type ModerationAction = 'APPROVE' | 'REJECT';

export interface ModerationMaterialVersion {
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
  versions: ModerationMaterialVersion[];
  createdAt: string;
  updatedAt: string;
}

export interface ModerationMaterialPage {
  items: ModerationMaterial[];
  page: number;
  pageSize: number;
  total: number;
}

export interface ModerationOperation {
  id: string;
  materialId: string;
  actorId: string;
  action: ModerationAction;
  reason: string | null;
  expectedRevision: number;
  state: 'PENDING_APPLICATION' | 'APPLIED' | 'FAILED';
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
  createdAt: string;
  updatedAt: string;
}
