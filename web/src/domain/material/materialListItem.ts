export interface MaterialListItem {
  id: string;
  title: string;
  subjectName: string | null;
  professorName: string | null;
  year: number | null;
  type: string | null;
  status?: string;
  verified?: boolean;
  ratingCount?: number;
  ratingAverage?: number | null;
  authorReputation?: number;
  subjectId?: string | null;
  professorId?: string | null;
}
