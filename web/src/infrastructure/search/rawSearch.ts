export interface RawSearchResult {
  id?: string | null;
  title?: string | null;
  academicYear?: number | null;
  materialType?: string | null;
  status?: string | null;
  verified?: boolean | null;
  ratingCount?: number | null;
  ratingAverage?: number | null;
  authorReputation?: number | null;
  subjectId?: string | null;
  professorId?: string | null;
  subjectName?: string | null;
  professorName?: string | null;
}

export interface RawSearchPage {
  items?: RawSearchResult[];
  results?: RawSearchResult[];
  page?: number;
  pageSize?: number;
  total?: number;
}
