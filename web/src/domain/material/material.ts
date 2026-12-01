export type MaterialViewStatus =
  'ready' | 'loading' | 'unavailable' | 'not-found' | 'forbidden';

export type MaterialPublicationStatus =
  'PENDING_REVIEW' | 'PUBLISHED' | 'REJECTED' | 'RETIRED' | 'WITHDRAWN';

export type MaterialUnavailableStatus =
  | 'unavailable'
  | 'not-found'
  | 'forbidden'
  | 'pending-review'
  | 'rejected'
  | 'retired'
  | 'publication-unknown';

export interface MaterialVersion {
  id?: string;
  originalFilename?: string;
  downloadUrl?: string;
  number: number;
  uploadedAt: string | null;
  uploadedBy: string | null;
  fileFormat: string | null;
  fileSizeLabel: string | null;
}

export interface MaterialDetail {
  id: string;
  title: string;
  status?: MaterialPublicationStatus;
  verified?: boolean;
  description: string | null;
  type: string | null;
  year: number | null;
  subjectName: string | null;
  professorName: string | null;
  versions?: MaterialVersion[];
  version: MaterialVersion | null;
  downloadUrl: string | null;
}
