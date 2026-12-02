import { useCatalogSubjects } from '../../application/catalog/useCatalogSubjects';
import { CatalogFilterSidebar } from '../components/catalog/CatalogFilterSidebar';
import { CatalogGrid } from '../components/catalog/CatalogGrid';
import { Input } from '../components/Input';
import { Alert } from '../components/Alert';
import { Button } from '../components/Button';

export function CatalogPage() {
  const {
    subjects,
    query,
    setQuery,
    filters,
    setFilters,
    options,
    total,
    isLoading,
    isError,
    retry,
  } = useCatalogSubjects();

  return (
    <section className="bg-catalog-bg px-4 py-8 font-body text-catalog-ink sm:px-6 md:px-10 md:py-10">
      <header className="mx-auto mb-8 max-w-7xl">
        <h1 className="font-display text-3xl text-catalog-ink sm:text-4xl">
          Catálogo
        </h1>
        <p className="mt-2 max-w-md text-sm text-catalog-ink/70">
          Explora las asignaturas disponibles y encuentra los apuntes que ha
          compartido la comunidad.
        </p>

        <div className="mt-6 flex w-full max-w-sm items-center gap-2 rounded-xs border border-catalog-line bg-catalog-paper px-3 py-2 focus-within:ring-2 focus-within:ring-uct-sky focus-within:ring-offset-2">
          <svg
            viewBox="0 0 20 20"
            className="h-4 w-4 shrink-0 text-catalog-ink/50"
            fill="none"
            stroke="currentColor"
            strokeWidth="1.5"
            aria-hidden="true"
          >
            <circle cx="8.5" cy="8.5" r="5.5" />
            <path d="m16 16-3.2-3.2" />
          </svg>
          <Input
            label="Buscar asignaturas por nombre o código"
            type="text"
            hideLabel
            value={query}
            onChange={(event) => setQuery(event.target.value)}
            placeholder="Buscar por nombre o código"
            className="w-full !bg-transparent text-sm !text-catalog-ink placeholder:!text-catalog-ink/40 focus:!outline-hidden !border-none focus:!ring-0 focus:!ring-offset-0 !p-0 !m-0 !shadow-none"
            containerClassName="flex-1"
          />
        </div>

        <p className="mt-2 text-xs text-catalog-ink/50">
          {isLoading
            ? 'Cargando asignaturas…'
            : `${subjects.length} de ${total} asignaturas`}
        </p>
      </header>

      <div className="mx-auto flex max-w-7xl flex-col gap-8 lg:flex-row">
        <CatalogFilterSidebar
          options={options}
          filters={filters}
          setFilters={setFilters}
        />
        <div className="min-w-0 flex-1">
          {isError ? (
            <div className="space-y-3">
              <Alert
                variant="error"
                message="No se pudo cargar el catálogo. Comprueba tu conexión e inténtalo nuevamente."
              />
              <Button type="button" onClick={retry}>
                Reintentar
              </Button>
            </div>
          ) : isLoading ? (
            <div aria-busy="true">
              <p role="status" className="sr-only">
                Cargando asignaturas…
              </p>
              <div
                aria-hidden="true"
                className="grid grid-cols-1 gap-5 sm:grid-cols-2 lg:grid-cols-3 xl:grid-cols-4"
              >
                {Array.from({ length: 8 }).map((_, i) => (
                  <div
                    key={i}
                    className="h-40 animate-pulse rounded-xs border border-catalog-line bg-catalog-paperMuted"
                  />
                ))}
              </div>
            </div>
          ) : (
            <CatalogGrid
              subjects={subjects}
              query={query}
              hasFilters={
                filters.universities.size +
                  filters.careers.size +
                  filters.professors.size >
                0
              }
            />
          )}
        </div>
      </div>
    </section>
  );
}
