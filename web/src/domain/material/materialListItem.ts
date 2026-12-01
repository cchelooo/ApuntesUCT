export interface MaterialListItem {
  id: string;
  title: string;
  subjectName: string | null;
  professorName: string | null;
  year: number | null;
  type: string | null;
  status?: string;
  verified?: boolean;
  subjectId?: string | null;
  professorId?: string | null;
}
