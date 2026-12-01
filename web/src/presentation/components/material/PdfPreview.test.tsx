import { act, render, screen, waitFor } from '@testing-library/react';
import { beforeEach, describe, expect, it, vi } from 'vitest';
import { PdfPreview } from './PdfPreview';

describe('PdfPreview', () => {
  beforeEach(() => {
    window.fetch = vi.fn();
    window.URL.createObjectURL = vi.fn(() => 'blob:pdf-preview');
    window.URL.revokeObjectURL = vi.fn();
  });

  it('muestra la previsualización cuando el PDF carga correctamente', async () => {
    vi.mocked(window.fetch).mockResolvedValueOnce({
      ok: true,
      blob: () =>
        Promise.resolve(new Blob(['%PDF-1.7'], { type: 'application/pdf' })),
    } as unknown as Response);

    render(
      <PdfPreview
        previewUrl="/api/v1/materials/material-1/preview"
        downloadUrl="/api/v1/materials/material-1/download"
      />
    );

    expect(screen.getByRole('status')).toHaveTextContent(
      'Cargando previsualización'
    );
    expect(
      await screen.findByTitle('Previsualización del material')
    ).toHaveAttribute('src', 'blob:pdf-preview');
  });

  it('ofrece descarga alternativa ante 403 sin acceso', async () => {
    vi.mocked(window.fetch).mockResolvedValueOnce({
      ok: false,
      status: 403,
    } as Response);

    render(
      <PdfPreview
        previewUrl="/api/v1/materials/material-1/preview"
        downloadUrl="/api/v1/materials/material-1/download"
      />
    );

    expect(
      await screen.findByText(
        'La previsualización no está disponible por permisos o acceso al archivo.'
      )
    ).toBeInTheDocument();
    expect(screen.getByRole('link', { name: 'Descargar PDF' })).toHaveAttribute(
      'href',
      '/api/v1/materials/material-1/download'
    );
  });

  it.each([
    {
      status: 401,
      message:
        'La previsualización no está disponible por permisos o acceso al archivo.',
    },
    {
      status: 404,
      message:
        'La previsualización no está disponible por permisos o acceso al archivo.',
    },
    {
      status: 500,
      message: 'No fue posible cargar la previsualización del PDF.',
    },
  ])(
    'mantiene la descarga alternativa ante HTTP $status',
    async ({ status, message }) => {
      vi.mocked(window.fetch).mockResolvedValueOnce({
        ok: false,
        status,
      } as Response);

      render(
        <PdfPreview
          previewUrl="/api/v1/materials/material-1/preview"
          downloadUrl="/api/v1/materials/material-1/download"
        />
      );

      expect(await screen.findByRole('alert')).toHaveTextContent(message);
      expect(
        screen.getByRole('link', { name: 'Descargar PDF' })
      ).toHaveAttribute('href', '/api/v1/materials/material-1/download');
      expect(
        screen.queryByTitle('Previsualización del material')
      ).not.toBeInTheDocument();
    }
  );

  it('ofrece descarga alternativa ante un fallo de carga', async () => {
    vi.mocked(window.fetch).mockRejectedValueOnce(
      new TypeError('Failed to fetch')
    );

    render(
      <PdfPreview
        previewUrl="/api/v1/materials/material-1/preview"
        downloadUrl="/api/v1/materials/material-1/download"
      />
    );

    expect(
      await screen.findByText(
        'No fue posible cargar la previsualización del PDF.'
      )
    ).toBeInTheDocument();
    expect(
      screen.getByRole('link', { name: 'Descargar PDF' })
    ).toBeInTheDocument();
  });

  it('ofrece descarga cuando falla la lectura del PDF aunque la respuesta sea HTTP exitosa', async () => {
    vi.mocked(window.fetch).mockResolvedValueOnce({
      ok: true,
      blob: () => Promise.reject(new Error('PDF ilegible')),
    } as unknown as Response);

    render(
      <PdfPreview
        previewUrl="/api/v1/materials/material-1/preview"
        downloadUrl="/api/v1/materials/material-1/download"
      />
    );

    expect(
      await screen.findByText(
        'No fue posible cargar la previsualización del PDF.'
      )
    ).toBeInTheDocument();
    expect(screen.getByRole('link', { name: 'Descargar PDF' })).toHaveAttribute(
      'href',
      '/api/v1/materials/material-1/download'
    );
  });

  it('muestra la alternativa aun cuando no exista URL de previsualización', () => {
    render(
      <PdfPreview
        previewUrl={null}
        downloadUrl="/api/v1/materials/material-1/download"
      />
    );

    expect(screen.getByRole('link', { name: 'Descargar PDF' })).toHaveAttribute(
      'href',
      '/api/v1/materials/material-1/download'
    );
  });

  it('revoca el objeto creado al desmontar', async () => {
    vi.mocked(window.fetch).mockResolvedValueOnce({
      ok: true,
      blob: () =>
        Promise.resolve(new Blob(['%PDF-1.7'], { type: 'application/pdf' })),
    } as unknown as Response);

    const { unmount } = render(
      <PdfPreview
        previewUrl="/api/v1/materials/material-1/preview"
        downloadUrl="/api/v1/materials/material-1/download"
      />
    );
    await screen.findByTitle('Previsualización del material');

    unmount();
    await waitFor(() => {
      expect(window.URL.revokeObjectURL).toHaveBeenCalledWith(
        'blob:pdf-preview'
      );
    });
  });
  it('limpia el error al cambiar de URL y vuelve a mostrar carga', async () => {
    vi.mocked(fetch).mockResolvedValueOnce({
      ok: false,
      status: 403,
    } as Response);
    const { rerender } = render(
      <PdfPreview previewUrl="/first" downloadUrl="/download" />
    );
    await screen.findByRole('alert');
    let finish!: (response: Response) => void;
    vi.mocked(fetch).mockImplementationOnce(
      () =>
        new Promise((resolve) => {
          finish = resolve;
        })
    );
    rerender(<PdfPreview previewUrl="/second" downloadUrl="/download" />);
    expect(screen.queryByRole('alert')).not.toBeInTheDocument();
    expect(screen.getByRole('status')).toHaveTextContent('Cargando');
    finish(
      new Response('%PDF-1.7', {
        headers: { 'Content-Type': 'application/pdf' },
      })
    );
    await screen.findByTitle('Previsualización del material');
    expect(screen.queryByRole('alert')).not.toBeInTheDocument();
    rerender(<PdfPreview previewUrl={null} downloadUrl="/download" />);
    expect(
      screen.queryByTitle('Previsualización del material')
    ).not.toBeInTheDocument();
    expect(
      screen.getByRole('link', { name: 'Descargar PDF' })
    ).toBeInTheDocument();
    expect(URL.revokeObjectURL).toHaveBeenCalledWith('blob:pdf-preview');
  });

  it('no crea objetos ni actualiza el visor si termina una carga anterior', async () => {
    let finish!: (response: Response) => void;
    vi.mocked(fetch).mockImplementationOnce(
      () =>
        new Promise((resolve) => {
          finish = resolve;
        })
    );
    const { rerender } = render(<PdfPreview previewUrl="/old" />);
    rerender(<PdfPreview previewUrl={null} downloadUrl="/download" />);
    await act(async () => {
      finish(
        new Response('%PDF-1.7', {
          headers: { 'Content-Type': 'application/pdf' },
        })
      );
    });
    expect(URL.createObjectURL).not.toHaveBeenCalled();
    expect(
      screen.queryByTitle('Previsualización del material')
    ).not.toBeInTheDocument();
  });

  it('rechaza respuestas exitosas que no contienen PDF', async () => {
    vi.mocked(fetch).mockResolvedValueOnce(
      new Response('<html>login</html>', {
        headers: { 'Content-Type': 'text/html' },
      })
    );
    render(<PdfPreview previewUrl="/preview" downloadUrl="/download" />);
    await screen.findByRole('alert');
    expect(URL.createObjectURL).not.toHaveBeenCalled();
    expect(
      screen.getByRole('link', { name: 'Descargar PDF' })
    ).toBeInTheDocument();
  });
});
