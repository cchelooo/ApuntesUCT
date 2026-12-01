import type { MaterialPublicationStatus } from './material';

export type MaterialKind =
  'DOCUMENT' | 'PRESENTATION' | 'LINK' | 'EXAM' | 'SUMMARY';

export interface MaterialSummary {
  id: string;
  title: string;
  description: string | null;
  uploaderId: string;
  academicOfferingId: string | null;
  universityId: string | null;
  careerId: string | null;
  subjectId: string;
  professorId: string | null;
  materialTypeId: string;
  materialType: string;
  academicYear: number;
  status: MaterialPublicationStatus;
  verified: boolean;
  createdAt: string;
  updatedAt: string;
}

export interface MaterialPage {
  items: MaterialSummary[];
  page: number;
  pageSize: number;
  total: number;
}

export interface ListMaterialsParams {
  page?: number;
  pageSize?: number;
}

export interface CreateMaterialRequest {
  title: string;
  description?: string;
  year: string;
  type: MaterialKind;
  subjectId: string;
  careerId?: string;
  professorId?: string;
  externalLink?: string;
  file?: File;
}

export interface CreatedMaterial {
  status: 'PENDING_REVIEW';
  universityId?: string | null;
  id: string;
  title: string;
  description?: string | null;
  year: string;
  type: MaterialKind;
  subjectId: string;
  careerId?: string | null;
  professorId?: string | null;
  fileUrl?: string | null;
  fileSize?: number | null;
  mimeType?: string | null;
  externalLink?: string | null;
  createdAt: string;
}

export interface CreateMaterialResponse {
  status: 'success';
  isSimulatedResponse: boolean;
  message: string;
  data: CreatedMaterial;
}

export interface MaterialCurrentVersion {
  id: string;
  versionNumber: number;
  originalFilename: string;
  mimeType: string;
  fileSize: string;
  createdAt: string;
}

export interface MaterialDetailResponse extends MaterialSummary {
  versions?: MaterialCurrentVersion[];
  externalLink: string | null;
  currentVersion: MaterialCurrentVersion | null;
}
