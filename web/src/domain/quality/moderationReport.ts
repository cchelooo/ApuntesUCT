export type ModerationReportReason =
  | 'INAPPROPRIATE_CONTENT'
  | 'COPYRIGHT'
  | 'INCORRECT_INFORMATION'
  | 'BROKEN_RESOURCE'
  | 'OTHER';

export type ModerationReportStatus =
  'OPEN' | 'IN_REVIEW' | 'RESOLVED' | 'DISMISSED';

export type ModerationReportUpdateStatus =
  'IN_REVIEW' | 'RESOLVED' | 'DISMISSED';

export interface ModerationReport {
  id: string;
  materialId: string;
  userId: string;
  reason: ModerationReportReason;
  details: string | null;
  status: ModerationReportStatus;
  resolutionNote: string | null;
  createdAt: string;
  updatedAt: string;
}

export interface ModerationReportPage {
  items: ModerationReport[];
  page: number;
  pageSize: number;
  total: number;
}

export interface ModerationReportUpdate {
  reportId: string;
  status: ModerationReportUpdateStatus;
  expectedUpdatedAt: string;
  resolutionNote?: string;
  accessToken: string;
  role: string;
  idempotencyKey: string;
}
