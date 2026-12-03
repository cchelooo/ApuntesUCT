import { useMemo, useState, type SetStateAction } from 'react';
import { mapRawSubjectsToSubjects } from '../../infrastructure/catalog/mapCatalogSubject';
import type { RawCatalogSubject } from '../../infrastructure/catalog/rawCatalogSubject';
import { useCatalogSubjectsQuery } from './useCatalogSubjectsQuery';

type FilterOption = { id: string; name: string };
export type CareerOption = FilterOption & { universityId: string };
export interface CatalogFilterOptions {
  universities: FilterOption[];
  careers: CareerOption[];
  professors: FilterOption[];
}
export interface CatalogSelection {
  universities: Set<string>;
  careers: Set<string>;
  professors: Set<string>;
}

export function emptyCatalogSelection(): CatalogSelection {
  return { universities: new Set(), careers: new Set(), professors: new Set() };
}

function normalizeText(value: string): string {
  return value
    .trim()
    .toLowerCase()
    .normalize('NFD')
    .replace(/[\u0300-\u036f]/g, '');
}

function buildOptions(subjects: RawCatalogSubject[]): CatalogFilterOptions {
  const universities = new Map<string, FilterOption>();
  const careers = new Map<string, CareerOption>();
  const professors = new Map<string, FilterOption>();

  for (const subject of subjects) {
    const career = subject.career;
    const university = career?.university;
    if (career && university) {
      universities.set(university.id, {
        id: university.id,
        name: university.name,
      });
      careers.set(career.id, {
        id: career.id,
        name: career.name,
        universityId: university.id,
      });
    }
    for (const professor of subject.professors ?? []) {
      professors.set(professor.id, { id: professor.id, name: professor.name });
    }
  }

  return {
    universities: [...universities.values()],
    careers: [...careers.values()],
    professors: [...professors.values()],
  };
}

function academicSubjects(
  subjects: RawCatalogSubject[],
  filters: CatalogSelection,
  careers: CareerOption[]
): RawCatalogSubject[] {
  const restrictedUniversities = new Set(
    careers
      .filter((career) => filters.careers.has(career.id))
      .map((career) => career.universityId)
  );
  return subjects.filter((subject) => {
    const universityId = subject.career?.university?.id;
    if (filters.universities.size === 0) return true;
    if (!universityId || !filters.universities.has(universityId)) return false;
    return (
      !restrictedUniversities.has(universityId) ||
      filters.careers.has(subject.careerId)
    );
  });
}

function normalizeSelection(
  previous: CatalogSelection,
  requested: CatalogSelection,
  subjects: RawCatalogSubject[],
  options: CatalogFilterOptions
): CatalogSelection {
  const universities = new Set(requested.universities);
  const careers = new Set(requested.careers);
  // Elegir una carrera marca también su universidad. Desmarcar una
  // universidad elimina sus carreras, sin afectar a las demás.
  for (const career of options.careers) {
    if (careers.has(career.id) && !previous.careers.has(career.id)) {
      universities.add(career.universityId);
    }
    if (!universities.has(career.universityId)) {
      careers.delete(career.id);
    }
  }
  const next = {
    universities,
    careers,
    professors: new Set(requested.professors),
  };
  const compatible = new Set(
    academicSubjects(subjects, next, options.careers).flatMap((subject) =>
      (subject.professors ?? []).map((professor) => professor.id)
    )
  );
  for (const id of next.professors) {
    if (!compatible.has(id)) next.professors.delete(id);
  }
  // Al quitar la última universidad se vuelve al catálogo sin selección académica.
  if (previous.universities.size > 0 && universities.size === 0) {
    next.professors.clear();
  }
  return next;
}

export function useCatalogSubjects() {
  const [query, setQuery] = useState('');
  const [filters, updateFilters] = useState(emptyCatalogSelection);
  const { data, isLoading, isError, refetch } = useCatalogSubjectsQuery();
  const allSubjects = useMemo(() => data ?? [], [data]);
  const allOptions = useMemo(() => buildOptions(allSubjects), [allSubjects]);
  const scopedSubjects = useMemo(
    () => academicSubjects(allSubjects, filters, allOptions.careers),
    [allSubjects, filters, allOptions]
  );
  const options = useMemo(
    () => ({
      ...allOptions,
      professors: buildOptions(scopedSubjects).professors,
    }),
    [allOptions, scopedSubjects]
  );

  function setFilters(action: SetStateAction<CatalogSelection>) {
    updateFilters((previous) =>
      normalizeSelection(
        previous,
        typeof action === 'function' ? action(previous) : action,
        allSubjects,
        allOptions
      )
    );
  }

  const subjects = useMemo(() => {
    const normalized = normalizeText(query);
    const filtered = scopedSubjects.filter(
      (subject) =>
        (!normalized ||
          normalizeText(subject.name).includes(normalized) ||
          normalizeText(subject.code).includes(normalized)) &&
        (filters.professors.size === 0 ||
          (subject.professors ?? []).some((professor) =>
            filters.professors.has(professor.id)
          ))
    );
    return mapRawSubjectsToSubjects(filtered);
  }, [scopedSubjects, filters, query]);

  return {
    subjects,
    query,
    setQuery,
    filters,
    setFilters,
    options,
    total: allSubjects.length,
    isLoading,
    isError,
    retry: () => {
      void refetch();
    },
  };
}
