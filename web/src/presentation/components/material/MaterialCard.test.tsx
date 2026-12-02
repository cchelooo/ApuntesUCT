import { render, screen } from '@testing-library/react';
import { MemoryRouter } from 'react-router-dom';
import { describe, expect, it } from 'vitest';
import type { MaterialListItem } from '../../../domain/material/materialListItem';
import { MaterialCard } from './MaterialCard';

function buildMaterial(
  overrides: Partial<MaterialListItem> = {}
): MaterialListItem {
  return {
    id: 'mat-1',
    title: 'Certamen 1 - Algoritmos y Árboles',
    subjectName: 'Estructuras de Datos',
    professorName: 'Carlos Ramírez',
    year: 2026,
    type: 'EXAM',
    ...overrides,
  };
}

function renderCard(material: MaterialListItem) {
  return render(
    <MemoryRouter>
      <MaterialCard material={material} />
    </MemoryRouter>
  );
}

describe('MaterialCard', () => {
  it('muestra título, asignatura, profesor, año y tipo', () => {
    renderCard(buildMaterial());

    expect(
      screen.getByText('Certamen 1 - Algoritmos y Árboles')
    ).toBeInTheDocument();
    expect(screen.getByText('Estructuras de Datos')).toBeInTheDocument();
    expect(screen.getByText('Carlos Ramírez')).toBeInTheDocument();
    expect(screen.getByText('2026')).toBeInTheDocument();
    expect(screen.getByText('Prueba')).toBeInTheDocument();
  });

  it('enlaza al detalle del material', () => {
    renderCard(buildMaterial({ id: 'abc-123' }));

    expect(screen.getByRole('link')).toHaveAttribute(
      'href',
      '/material/abc-123'
    );
  });

  it('muestra el tipo original si no tiene etiqueta conocida', () => {
    renderCard(buildMaterial({ type: 'Laboratorio' }));

    expect(screen.getByText('Laboratorio')).toBeInTheDocument();
  });

  it('representa PENDING_REVIEW sin presentarlo como publicado', () => {
    renderCard(buildMaterial({ status: 'PENDING_REVIEW' }));

    expect(screen.getByText('Pendiente de revisión')).toBeInTheDocument();
    expect(screen.queryByText('Publicado')).not.toBeInTheDocument();
  });

  it('muestra la señal de verificación solo cuando el DTO la confirma', () => {
    const { rerender } = render(
      <MemoryRouter>
        <MaterialCard material={buildMaterial({ verified: true })} />
      </MemoryRouter>
    );

    expect(screen.getByText('Material verificado')).toBeInTheDocument();
    rerender(
      <MemoryRouter>
        <MaterialCard material={buildMaterial({ verified: false })} />
      </MemoryRouter>
    );
    expect(screen.queryByText('Material verificado')).not.toBeInTheDocument();
  });

  it('muestra valoración, cantidad de votos y reputación cuando llegan en el DTO', () => {
    renderCard(
      buildMaterial({
        verified: true,
        ratingAverage: 4.25,
        ratingCount: 4,
        authorReputation: 87.5,
      })
    );

    expect(
      screen.getByText('Calificación promedio: 4,25 / 5 · 4 valoraciones')
    ).toBeInTheDocument();
    expect(screen.getByText('Material verificado')).toBeInTheDocument();
    expect(
      screen.getByText('Reputación del autor: 87,5/100')
    ).toBeInTheDocument();
  });

  it('indica que no hay valoraciones sin mostrar una puntuación', () => {
    const { container } = renderCard(
      buildMaterial({ ratingAverage: null, ratingCount: 0 })
    );

    expect(screen.getByText('Sin valoraciones')).toBeInTheDocument();
    expect(container.textContent).not.toMatch(/[1-5],[0-9]+\s*\/\s*5/);
  });

  it('omite las señales de calificación cuando Search solo devuelve métricas nulas', () => {
    renderCard(buildMaterial({ ratingAverage: null }));

    expect(
      screen.queryByRole('group', { name: 'Estado y señales de calidad' })
    ).not.toBeInTheDocument();
    expect(screen.queryByText(/Calificación promedio/)).not.toBeInTheDocument();
    expect(screen.queryByText(/Reputación del autor/)).not.toBeInTheDocument();
  });

  it('funciona sin datos opcionales ni información de Quality Service', () => {
    renderCard(
      buildMaterial({
        subjectName: null,
        professorName: null,
        year: null,
        type: null,
      })
    );

    expect(screen.getByText('Asignatura por definir')).toBeInTheDocument();
    expect(screen.getByText('Profesor por definir')).toBeInTheDocument();
    expect(screen.getByText('Año por definir')).toBeInTheDocument();
    expect(screen.getByText('Por definir')).toBeInTheDocument();
  });

  it('no muestra calificaciones inventadas ni estrellas', () => {
    const { container } = renderCard(buildMaterial());

    expect(container.textContent).not.toMatch(
      /★|⭐|rating|calificaci[óo]n|puntuaci[óo]n|\/5|\/10/i
    );
    expect(screen.queryByText(/★/)).not.toBeInTheDocument();
    expect(screen.queryByText(/rating/i)).not.toBeInTheDocument();
  });
});
