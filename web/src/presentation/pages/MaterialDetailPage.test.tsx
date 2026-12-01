import { render, screen } from '@testing-library/react';
import { MemoryRouter, Route, Routes } from 'react-router-dom';
import { describe, expect, it } from 'vitest';
import type {
  MaterialDetail,
  MaterialViewStatus,
} from '../../domain/material/material';
import { MaterialDetailPage } from './MaterialDetailPage';

function renderAt(
  path: string,
  status?: MaterialViewStatus,
  material: MaterialDetail | null = {
    id: 'abc-123',
    title: 'Material de prueba',
    status: 'PUBLISHED',
    verified: false,
    description: null,
    type: 'DOCUMENT',
    year: 2026,
    subjectName: null,
    professorName: null,
    version: null,
    downloadUrl: null,
  }
) {
  return render(
    <MemoryRouter initialEntries={[path]}>
      <Routes>
        <Route
          path="/material/:materialId"
          element={<MaterialDetailPage status={status} material={material} />}
        />
        <Route path="/catalog" element={<p>Catálogo</p>} />
      </Routes>
    </MemoryRouter>
  );
}

describe('MaterialDetailPage', () => {
  it('lee el materialId desde la ruta', () => {
    renderAt('/material/abc-123');
    expect(screen.getByTestId('material-id')).toHaveTextContent('abc-123');
  });

  it('muestra espacio para metadatos y versión actual', () => {
    renderAt('/material/abc-123');
    expect(screen.getByText('Datos del material')).toBeInTheDocument();
    expect(screen.getByText('Versión actual')).toBeInTheDocument();
  });

  it('incluye la acción visual de descarga', () => {
    renderAt('/material/abc-123');
    expect(
      screen.getByRole('button', { name: /descargar material/i })
    ).toBeInTheDocument();
  });

  it('muestra indicadores del estado público y verificación en el detalle', () => {
    renderAt('/material/abc-123', 'ready', {
      id: 'abc-123',
      title: 'Guía de cálculo',
      status: 'PUBLISHED',
      verified: true,
      description: null,
      type: 'DOCUMENT',
      year: 2026,
      subjectName: null,
      professorName: null,
      version: null,
      downloadUrl: null,
    });

    expect(screen.getByText('Publicado')).toBeInTheDocument();
    expect(screen.getByText('Material verificado')).toBeInTheDocument();
  });

  it('permite partir un título largo sin espacios dentro del contenedor', () => {
    const longTitle = `Título${'LargoSinEspacios'.repeat(30)}`;
    renderAt('/material/abc-123', 'ready', {
      id: 'abc-123',
      title: longTitle,
      status: 'PUBLISHED',
      verified: false,
      description: null,
      type: null,
      year: null,
      subjectName: null,
      professorName: null,
      version: null,
      downloadUrl: null,
    });

    const title = screen.getByRole('heading', { level: 1 });
    expect(title).toHaveTextContent(longTitle);
    expect(title).toHaveClass('break-words');
    expect(title).toHaveClass('[overflow-wrap:anywhere]');
  });

  it.each(['unavailable', 'not-found'] as const)(
    'representa el estado %s con una salida de navegación',
    (status) => {
      renderAt('/material/abc-123', status);
      expect(screen.getByRole('status')).toBeInTheDocument();
      expect(
        screen.getByRole('link', { name: /volver al catálogo/i })
      ).toHaveAttribute('href', '/catalog');
      expect(
        screen.queryByRole('button', { name: /descargar material/i })
      ).not.toBeInTheDocument();
    }
  );

  it.each([
    ['PENDING_REVIEW', 'Este material está pendiente de revisión'],
    ['REJECTED', 'Este material no está publicado'],
    ['RETIRED', 'Este material fue retirado'],
  ] as const)(
    'no expone contenido ni acciones cuando el DTO marca %s',
    (publicationStatus, message) => {
      renderAt('/material/abc-123', 'ready', {
        id: 'abc-123',
        title: 'No mostrar este título',
        status: publicationStatus,
        verified: false,
        description: null,
        type: 'DOCUMENT',
        year: 2026,
        subjectName: null,
        professorName: null,
        version: null,
        downloadUrl: '/download',
      });

      expect(screen.getByText(message)).toBeInTheDocument();
      expect(
        screen.queryByRole('heading', { name: 'No mostrar este título' })
      ).not.toBeInTheDocument();
      expect(
        screen.queryByRole('button', { name: /descargar material/i })
      ).not.toBeInTheDocument();
      expect(
        screen.getByRole('link', { name: /volver al catálogo/i })
      ).toHaveAttribute('href', '/catalog');
    }
  );
});
