import { useState, type Dispatch, type SetStateAction } from 'react';
import {
  emptyCatalogSelection,
  type CatalogFilterOptions,
  type CatalogSelection,
} from '../../../application/catalog/useCatalogSubjects';
import { Button } from '../Button';

interface CatalogFilterSidebarProps {
  options: CatalogFilterOptions;
  filters: CatalogSelection;
  setFilters: Dispatch<SetStateAction<CatalogSelection>>;
}

function toggleInSet(
  setState: Dispatch<SetStateAction<Set<string>>>,
  id: string
) {
  setState((prev) => {
    const next = new Set(prev);
    if (next.has(id)) {
      next.delete(id);
    } else {
      next.add(id);
    }
    return next;
  });
}

export function CatalogFilterSidebar({
  options,
  filters,
  setFilters,
}: CatalogFilterSidebarProps) {
  const [expanded, setExpanded] = useState<Set<string> | null>(null);
  const openUniversities =
    expanded ??
    new Set(
      options.universities.slice(0, 1).map((university) => university.id)
    );
  const setOpenUniversities: Dispatch<SetStateAction<Set<string>>> = (
    value
  ) => {
    setExpanded((previous) => {
      const current =
        previous ??
        new Set(
          options.universities.slice(0, 1).map((university) => university.id)
        );
      return typeof value === 'function' ? value(current) : value;
    });
  };
  const {
    universities: checkedUniversities,
    careers: checkedCareers,
    professors: checkedProfessors,
  } = filters;

  function toggleFilter(group: keyof CatalogSelection, id: string) {
    setFilters((previous) => {
      const next = new Set(previous[group]);
      if (next.has(id)) next.delete(id);
      else next.add(id);
      return { ...previous, [group]: next };
    });
  }
  const [isMobileOpen, setIsMobileOpen] = useState(false);

  const hasActiveFilters =
    checkedUniversities.size > 0 ||
    checkedCareers.size > 0 ||
    checkedProfessors.size > 0;

  function clearFilters() {
    setFilters(emptyCatalogSelection());
  }

  return (
    <aside
      className="w-full shrink-0 rounded-xs border border-catalog-line bg-catalog-paper lg:w-72"
      aria-label="Filtros del catálogo"
    >
      <div className="flex items-center justify-between border-b border-catalog-line px-4 py-3">
        <h2 className="font-display text-lg text-catalog-ink">Filtros</h2>
        <div className="flex items-center gap-2">
          {hasActiveFilters && (
            <Button
              type="button"
              onClick={clearFilters}
              variant="ghost"
              size="sm"
              className="text-xs font-medium !text-catalog-ink/60 underline-offset-2 hover:!text-catalog-ink hover:underline !p-0 !bg-transparent"
            >
              Limpiar filtros
            </Button>
          )}
          <button
            type="button"
            className="lg:hidden text-xs font-medium text-catalog-ink/70 hover:text-catalog-ink px-2 py-1 rounded-xs border border-catalog-line bg-catalog-paperMuted min-h-8"
            onClick={() => setIsMobileOpen(!isMobileOpen)}
            aria-expanded={isMobileOpen}
            aria-controls="mobile-filters-panel"
          >
            {isMobileOpen ? 'Ocultar filtros' : 'Mostrar filtros'}
          </button>
        </div>
      </div>

      <div
        id="mobile-filters-panel"
        className={`${isMobileOpen ? 'block' : 'hidden'} lg:block`}
      >
        <fieldset className="border-b border-catalog-line px-4 py-4">
          <legend className="font-display text-sm text-catalog-ink">
            Universidad
          </legend>

          <div className="mt-3 flex flex-col gap-3">
            {options.universities.map((university) => {
              const careers = options.careers.filter(
                (career) => career.universityId === university.id
              );
              const isOpen = openUniversities.has(university.id);
              const panelId = `careers-${university.id}`;

              return (
                <div key={university.id}>
                  <div className="flex items-center gap-2">
                    <label className="flex flex-1 items-center gap-2 text-sm text-catalog-ink">
                      <input
                        type="checkbox"
                        checked={checkedUniversities.has(university.id)}
                        onChange={() =>
                          toggleFilter('universities', university.id)
                        }
                        className="h-4 w-4 rounded-xs border-catalog-line accent-catalog-primary"
                      />
                      <span>{university.name}</span>
                    </label>

                    {careers.length > 0 && (
                      <Button
                        type="button"
                        variant="ghost"
                        size="sm"
                        onClick={() =>
                          toggleInSet(setOpenUniversities, university.id)
                        }
                        aria-expanded={isOpen}
                        aria-controls={panelId}
                        className="!rounded-xs !p-1 !text-catalog-ink/50 hover:!text-catalog-ink !bg-transparent"
                      >
                        <span className="sr-only">
                          {isOpen
                            ? 'Ocultar carreras de'
                            : 'Mostrar carreras de'}{' '}
                          {university.name}
                        </span>
                        <svg
                          viewBox="0 0 20 20"
                          className={`h-4 w-4 transition-transform ${isOpen ? 'rotate-180' : ''}`}
                          fill="none"
                          stroke="currentColor"
                          strokeWidth="1.5"
                          aria-hidden="true"
                        >
                          <path d="m6 8 4 4 4-4" />
                        </svg>
                      </Button>
                    )}
                  </div>

                  {isOpen && careers.length > 0 && (
                    <div
                      id={panelId}
                      className="ml-6 mt-2 flex flex-col gap-2 border-l border-catalog-line pl-3"
                    >
                      {careers.map((career) => (
                        <label
                          key={career.id}
                          className="flex items-center gap-2 text-sm text-catalog-ink/80"
                        >
                          <input
                            type="checkbox"
                            checked={checkedCareers.has(career.id)}
                            onChange={() => toggleFilter('careers', career.id)}
                            className="h-4 w-4 rounded-xs border-catalog-line accent-catalog-primary"
                          />
                          <span>{career.name}</span>
                        </label>
                      ))}
                    </div>
                  )}
                </div>
              );
            })}
          </div>
        </fieldset>

        <fieldset className="px-4 py-4">
          <legend className="font-display text-sm text-catalog-ink">
            Profesor
          </legend>

          <div className="mt-3 flex max-h-56 flex-col gap-2 overflow-y-auto pr-1">
            {options.professors.length === 0 && (
              <p className="text-sm text-catalog-ink/60">
                No hay profesores disponibles.
              </p>
            )}
            {options.professors.map((professor) => (
              <label
                key={professor.id}
                className="flex items-center gap-2 text-sm text-catalog-ink/80"
              >
                <input
                  type="checkbox"
                  checked={checkedProfessors.has(professor.id)}
                  onChange={() => toggleFilter('professors', professor.id)}
                  className="h-4 w-4 rounded-xs border-catalog-line accent-catalog-primary"
                />
                <span>{professor.name}</span>
              </label>
            ))}
          </div>
        </fieldset>
      </div>
    </aside>
  );
}
