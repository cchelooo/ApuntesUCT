import {
  act,
  cleanup,
  render,
  screen,
  waitFor,
  within,
} from '@testing-library/react';
import userEvent from '@testing-library/user-event';
import { QueryClient, QueryClientProvider } from '@tanstack/react-query';
import { afterEach, beforeEach, expect, it, vi } from 'vitest';
import { SessionContext } from '../../application/auth/session';
import { ModerationPage } from './ModerationPage';

const api = 'https://gateway.test/api/v1';
const materialId = '11111111-1111-4111-8111-111111111111';
const versionId = '44444444-4444-4444-8444-444444444444';
const version = {
  id: versionId,
  versionNumber: 1,
  originalFilename: 'calculo.pdf',
  mimeType: 'application/pdf',
  fileSize: '1024',
  createdAt: '2026-01-03T10:00:00Z',
};
const secondVersion = {
  ...version,
  id: '55555555-5555-4555-8555-555555555555',
  versionNumber: 2,
  originalFilename: 'calculo-v2.pdf',
};
const imageVersion = {
  ...version,
  id: '66666666-6666-4666-8666-666666666666',
  originalFilename: 'imagen.png',
  mimeType: 'image/png',
};
const material = {
  id: materialId,
  uploaderId: '22222222-2222-4222-8222-222222222222',
  title: 'Material pendiente',
  description: 'Apuntes de cálculo.',
  materialType: 'DOCUMENT',
  externalLink: null,
  status: 'PENDING_REVIEW',
  verified: false,
  revision: 7,
  currentVersionId: versionId,
  versions: [version],
  createdAt: version.createdAt,
  updatedAt: version.createdAt,
};
const otherMaterial = {
  ...material,
  id: '77777777-7777-4777-8777-777777777777',
  title: 'Otro material',
  currentVersionId: secondVersion.id,
  versions: [secondVersion],
};
const fetchMock = vi.fn();
const createObjectURL = vi.fn();
const revokeObjectURL = vi.fn();
const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), {
    status,
    headers: { 'Content-Type': 'application/json' },
  });
const pdfResponse = () =>
  new Response('%PDF-1.7', {
    status: 200,
    headers: { 'Content-Type': 'application/pdf' },
  });
const previewUrl = (id = materialId, vid = versionId) =>
  `${api}/materials/admin/${id}/preview?versionId=${vid}`;
const previewCalls = () =>
  fetchMock.mock.calls.filter(([url]) => String(url).includes('/preview?'));

function mockMaterials(
  materials: (typeof material)[] = [material],
  preview: () => Response | Promise<Response> = pdfResponse
) {
  fetchMock.mockImplementation((input) => {
    const url = String(input);
    if (url.includes('/preview?')) return Promise.resolve(preview());
    if (url.endsWith('/download')) {
      return Promise.resolve(
        new Response('private file', {
          headers: {
            'Content-Type': 'application/pdf',
            'Content-Disposition': 'attachment; filename="calculo.pdf"',
          },
        })
      );
    }
    const detail = materials.find((item) =>
      url.endsWith(`/materials/${item.id}`)
    );
    if (detail) return Promise.resolve(json(detail));
    if (url.startsWith(`${api}/quality/moderation/materials?`)) {
      return Promise.resolve(
        json({
          items: materials,
          page: 1,
          pageSize: 20,
          total: materials.length,
        })
      );
    }
    return Promise.resolve(json({}, 404));
  });
}

type Role = 'STUDENT' | 'MODERATOR' | 'ADMIN';
function mount(role: Role = 'MODERATOR') {
  const client = new QueryClient({
    defaultOptions: { queries: { retry: false } },
  });
  const tree = (currentRole: Role, token: string | null) => (
    <QueryClientProvider client={client}>
      <SessionContext.Provider
        value={{
          session:
            token === null
              ? null
              : {
                  accessToken: token,
                  tokenType: 'Bearer',
                  expiresIn: 3600,
                  user: {
                    id: '33333333-3333-4333-8333-333333333333',
                    name: 'Moderador',
                    email: 'mod@uct.cl',
                    role: currentRole,
                    active: true,
                  },
                },
          logout: vi.fn(),
          startSession: vi.fn(),
          notice: '',
        }}
      >
        <ModerationPage />
      </SessionContext.Provider>
    </QueryClientProvider>
  );
  const view = render(tree(role, 'admin-token'));
  return {
    ...view,
    changeSession: (nextRole: Role, token: string | null) =>
      view.rerender(tree(nextRole, token)),
  };
}

beforeEach(() => {
  vi.stubEnv('VITE_API_URL', api);
  vi.stubGlobal('fetch', fetchMock);
  fetchMock.mockReset();
  createObjectURL.mockReset();
  createObjectURL.mockReturnValue('blob:moderation-preview');
  revokeObjectURL.mockReset();
  vi.stubGlobal(
    'URL',
    class extends URL {
      static createObjectURL = createObjectURL;
      static revokeObjectURL = revokeObjectURL;
    }
  );
  mockMaterials();
});

afterEach(() => {
  cleanup();
  vi.restoreAllMocks();
  vi.unstubAllGlobals();
  vi.unstubAllEnvs();
});

it.each(['MODERATOR', 'ADMIN'] as const)(
  'previsualiza un PDF pendiente con JWT como %s y libera el objeto al cerrar',
  async (role) => {
    const user = userEvent.setup();
    mount(role);
    const button = await screen.findByRole('button', {
      name: 'Previsualizar PDF',
    });
    expect(previewCalls()).toHaveLength(0);
    await user.click(button);
    expect(await screen.findByTitle('Previsualización PDF v1')).toHaveAttribute(
      'src',
      'blob:moderation-preview'
    );
    expect(previewCalls()).toHaveLength(1);
    expect(previewCalls()[0][0]).toBe(previewUrl());
    expect(previewCalls()[0][1]).toMatchObject({
      method: 'GET',
      headers: {
        Authorization: 'Bearer admin-token',
        Accept: 'application/pdf',
      },
      cache: 'no-store',
    });
    await user.click(
      screen.getByRole('button', { name: 'Cerrar previsualización' })
    );
    expect(
      screen.queryByTitle('Previsualización PDF v1')
    ).not.toBeInTheDocument();
    expect(revokeObjectURL).toHaveBeenCalledWith('blob:moderation-preview');
  }
);

it('no permite la previsualización administrativa a un estudiante', () => {
  mount('STUDENT');
  expect(
    screen.queryByRole('button', { name: 'Previsualizar PDF' })
  ).not.toBeInTheDocument();
  expect(fetchMock).not.toHaveBeenCalled();
});

it('no ofrece el visor para archivos que no son PDF', async () => {
  mockMaterials([
    {
      ...material,
      versions: [imageVersion],
      currentVersionId: imageVersion.id,
    },
  ]);
  mount();
  expect(
    await screen.findByRole('button', { name: 'Descargar imagen.png' })
  ).toBeInTheDocument();
  expect(
    screen.queryByRole('button', { name: 'Previsualizar PDF' })
  ).not.toBeInTheDocument();
  expect(previewCalls()).toHaveLength(0);
});

it.each([401, 403, 404, 500])(
  'muestra un mensaje ante HTTP %i y conserva la descarga',
  async (status) => {
    mockMaterials([material], () => json({}, status));
    const user = userEvent.setup();
    mount();
    await user.click(
      await screen.findByRole('button', { name: 'Previsualizar PDF' })
    );
    const region = screen.getByRole('region', {
      name: 'Previsualización PDF v1',
    });
    expect(await within(region).findByRole('alert')).toHaveTextContent(
      status === 500
        ? 'No fue posible cargar la previsualización del PDF.'
        : 'La previsualización no está disponible por permisos o acceso al archivo.'
    );
    expect(
      screen.queryByTitle('Previsualización PDF v1')
    ).not.toBeInTheDocument();
    expect(
      screen.getByRole('button', { name: 'Descargar calculo.pdf' })
    ).toBeEnabled();
    expect(createObjectURL).not.toHaveBeenCalled();
  }
);

it('permite descargar mediante Quality cuando falla la previsualización', async () => {
  mockMaterials([material], () => json({}, 500));
  vi.spyOn(HTMLAnchorElement.prototype, 'click').mockImplementation(() => {});
  const user = userEvent.setup();
  mount();
  await user.click(
    await screen.findByRole('button', { name: 'Previsualizar PDF' })
  );
  await screen.findByText('No fue posible cargar la previsualización del PDF.');
  await user.click(
    screen.getByRole('button', { name: 'Descargar calculo.pdf' })
  );
  await waitFor(() =>
    expect(revokeObjectURL).toHaveBeenCalledWith('blob:moderation-preview')
  );
  expect(fetchMock).toHaveBeenCalledWith(
    `${api}/quality/moderation/materials/${materialId}/versions/${versionId}/download`,
    expect.objectContaining({
      headers: { Authorization: 'Bearer admin-token' },
    })
  );
});

it('cambia entre versiones PDF sin conservar el visor anterior', async () => {
  mockMaterials([{ ...material, versions: [version, secondVersion] }]);
  createObjectURL.mockReturnValueOnce('blob:v1').mockReturnValueOnce('blob:v2');
  const user = userEvent.setup();
  mount();
  const buttons = await screen.findAllByRole('button', {
    name: 'Previsualizar PDF',
  });
  expect(buttons).toHaveLength(2);
  await user.click(buttons[0]);
  expect(await screen.findByTitle('Previsualización PDF v1')).toHaveAttribute(
    'src',
    'blob:v1'
  );
  await user.click(buttons[1]);
  expect(await screen.findByTitle('Previsualización PDF v2')).toHaveAttribute(
    'src',
    'blob:v2'
  );
  expect(
    screen.queryByTitle('Previsualización PDF v1')
  ).not.toBeInTheDocument();
  expect(revokeObjectURL).toHaveBeenCalledWith('blob:v1');
  expect(previewCalls().map(([url]) => url)).toEqual([
    previewUrl(),
    previewUrl(materialId, secondVersion.id),
  ]);
});

it('libera el PDF cuando se selecciona otro material', async () => {
  mockMaterials([material, otherMaterial]);
  const user = userEvent.setup();
  mount();
  await user.click(
    await screen.findByRole('button', { name: 'Previsualizar PDF' })
  );
  await screen.findByTitle('Previsualización PDF v1');
  await user.click(screen.getByRole('button', { name: /Otro material/ }));
  expect(
    await screen.findByRole('heading', { name: 'Otro material' })
  ).toBeInTheDocument();
  expect(
    screen.queryByTitle('Previsualización PDF v1')
  ).not.toBeInTheDocument();
  expect(revokeObjectURL).toHaveBeenCalledWith('blob:moderation-preview');
  expect(previewCalls()).toHaveLength(1);
});

it('libera el PDF al cerrar sesión', async () => {
  const user = userEvent.setup();
  const view = mount();
  await user.click(
    await screen.findByRole('button', { name: 'Previsualizar PDF' })
  );
  await screen.findByTitle('Previsualización PDF v1');
  view.changeSession('MODERATOR', null);
  expect(
    screen.queryByTitle('Previsualización PDF v1')
  ).not.toBeInTheDocument();
  expect(revokeObjectURL).toHaveBeenCalledWith('blob:moderation-preview');
});

it('cancela una carga al cerrar el visor e ignora una respuesta tardía', async () => {
  let resolvePreview!: (response: Response) => void;
  mockMaterials(
    [material],
    () =>
      new Promise<Response>((resolve) => {
        resolvePreview = resolve;
      })
  );
  const user = userEvent.setup();
  mount();
  await user.click(
    await screen.findByRole('button', { name: 'Previsualizar PDF' })
  );
  await waitFor(() => expect(previewCalls()).toHaveLength(1));
  const signal = previewCalls()[0][1].signal as AbortSignal;
  await user.click(
    screen.getByRole('button', { name: 'Cerrar previsualización' })
  );
  expect(signal.aborted).toBe(true);
  await act(async () => {
    resolvePreview(pdfResponse());
  });
  expect(
    screen.queryByTitle('Previsualización PDF v1')
  ).not.toBeInTheDocument();
  expect(createObjectURL).not.toHaveBeenCalled();
});

it.each(['PUBLISHED', 'REJECTED'])(
  'bloquea la vista previa pero permite descargar cuando el material cambia a %s',
  async (status) => {
    const user = userEvent.setup();
    let currentMaterial = material;
    const clickDownload = vi
      .spyOn(HTMLAnchorElement.prototype, 'click')
      .mockImplementation(() => {});

    fetchMock.mockImplementation((input) => {
      const url = String(input);
      if (url === previewUrl()) return Promise.resolve(pdfResponse());
      if (url.endsWith('/download')) {
        return Promise.resolve(
          new Response('private file', {
            headers: {
              'Content-Type': 'application/pdf',
              'Content-Disposition': 'attachment; filename="calculo.pdf"',
            },
          })
        );
      }
      if (url.endsWith(`/materials/${materialId}`)) {
        return Promise.resolve(json(currentMaterial));
      }
      if (url.startsWith(`${api}/quality/moderation/materials?`)) {
        return Promise.resolve(
          json({ items: [material], page: 1, pageSize: 20, total: 1 })
        );
      }
      return Promise.resolve(json({}, 404));
    });

    mount('MODERATOR');
    await user.click(
      await screen.findByRole('button', { name: 'Previsualizar PDF' })
    );
    await screen.findByTitle('Previsualización PDF v1');

    // Otro moderador cambia el estado; nuestra cola aún contiene el pendiente.
    currentMaterial = {
      ...material,
      status,
      revision: material.revision + 1,
      verified: status === 'PUBLISHED',
    };

    await user.click(
      screen.getByRole('button', { name: 'Actualizar detalle' })
    );

    // Esperar el nuevo estado real del detalle, no el bloqueo durante la carga.
    await screen.findByText(status, { exact: true });
    await waitFor(() => {
      expect(
        screen.getByRole('button', { name: 'Actualizar detalle' })
      ).toBeEnabled();
      expect(
        screen.getByRole('button', { name: 'Previsualizar PDF' })
      ).toBeDisabled();
      expect(
        screen.getByRole('button', { name: 'Descargar calculo.pdf' })
      ).toBeEnabled();
      expect(
        screen.queryByTitle('Previsualización PDF v1')
      ).not.toBeInTheDocument();
      expect(
        screen.queryByRole('button', { name: 'Aprobar' })
      ).not.toBeInTheDocument();
      expect(
        screen.queryByRole('button', { name: 'Rechazar' })
      ).not.toBeInTheDocument();
      if (status === 'PUBLISHED') {
        expect(
          screen.getByRole('button', { name: 'Revocar verificación' })
        ).toBeDisabled();
        expect(
          screen.getByRole('button', { name: 'Retirar material' })
        ).toBeDisabled();
      }
    });

    expect(revokeObjectURL).toHaveBeenCalledWith('blob:moderation-preview');
    await user.click(screen.getByRole('button', { name: 'Previsualizar PDF' }));
    expect(previewCalls()).toHaveLength(1);

    await user.click(
      screen.getByRole('button', { name: 'Descargar calculo.pdf' })
    );
    await waitFor(() => expect(clickDownload).toHaveBeenCalledTimes(1));
    expect(fetchMock).toHaveBeenCalledWith(
      `${api}/quality/moderation/materials/${materialId}/versions/${versionId}/download`,
      expect.objectContaining({
        headers: { Authorization: 'Bearer admin-token' },
      })
    );
  }
);
