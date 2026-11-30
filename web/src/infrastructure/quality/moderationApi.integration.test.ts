import { describe, expect, it } from 'vitest';
import {
  downloadModerationVersion,
  fetchModerationMaterial,
  fetchModerationOperation,
  fetchPendingModerationMaterials,
  submitModerationDecision,
} from './moderationApi';
import { getApiBaseUrl } from '../apiBaseUrl';

const environment = (
  globalThis as typeof globalThis & {
    process?: { env?: Record<string, string | undefined> };
  }
).process?.env;
const enabled = environment?.MODERATION_E2E_ENABLED === 'true';

function requiredEnvironmentValue(name: string): string {
  const value = environment?.[name]?.trim();
  if (!value) throw new Error(`${name} es obligatorio para la prueba E2E.`);
  return value;
}

async function publicStatus(path: string): Promise<number> {
  const response = await fetch(`${getApiBaseUrl()}${path}`, {
    cache: 'no-store',
  });
  await response.body?.cancel();
  return response.status;
}

async function waitForTerminalOperation(
  accessToken: string,
  operationId: string
) {
  const deadline = Date.now() + 60_000;
  while (Date.now() < deadline) {
    const operation = await fetchModerationOperation(accessToken, operationId);
    if (operation.state !== 'PENDING_APPLICATION') return operation;
    await new Promise((resolve) => setTimeout(resolve, 500));
  }
  throw new Error(`La operación ${operationId} no llegó a un estado terminal.`);
}

describe.skipIf(!enabled)('Moderation API con Gateway real', () => {
  it(
    'lee y descarga pendientes con permisos, aprueba/rechaza y mantiene privadas las rutas públicas',
    { timeout: 180_000 },
    async () => {
      const baseUrl = getApiBaseUrl();
      const host = new URL(baseUrl).hostname;
      if (!['localhost', '127.0.0.1', '[::1]'].includes(host)) {
        throw new Error(
          'La prueba E2E solo puede ejecutarse contra un Gateway local de pruebas.'
        );
      }

      const moderatorToken = requiredEnvironmentValue(
        'MODERATION_E2E_MODERATOR_TOKEN'
      );
      const studentToken = requiredEnvironmentValue(
        'MODERATION_E2E_STUDENT_TOKEN'
      );
      const approveMaterialId = requiredEnvironmentValue(
        'MODERATION_E2E_APPROVE_MATERIAL_ID'
      );
      const rejectMaterialId = requiredEnvironmentValue(
        'MODERATION_E2E_REJECT_MATERIAL_ID'
      );
      if (approveMaterialId === rejectMaterialId) {
        throw new Error(
          'La aprobación y el rechazo requieren materiales distintos.'
        );
      }

      const queue = await fetchPendingModerationMaterials(moderatorToken, 1);
      expect(queue.page).toBe(1);
      expect(queue.pageSize).toBeGreaterThan(0);

      const [approveMaterial, rejectMaterial] = await Promise.all([
        fetchModerationMaterial(moderatorToken, approveMaterialId),
        fetchModerationMaterial(moderatorToken, rejectMaterialId),
      ]);
      expect(approveMaterial.status).toBe('PENDING_REVIEW');
      expect(rejectMaterial.status).toBe('PENDING_REVIEW');
      expect(approveMaterial.versions.length).toBeGreaterThan(0);

      const currentVersion =
        approveMaterial.versions.find(
          (version) => version.id === approveMaterial.currentVersionId
        ) ?? approveMaterial.versions[0];
      const privateFile = await downloadModerationVersion(
        moderatorToken,
        approveMaterial.id,
        currentVersion.id
      );
      expect(privateFile.blob.size).toBeGreaterThan(0);

      await expect(
        fetchModerationMaterial(studentToken, approveMaterial.id)
      ).rejects.toMatchObject({ status: 403 });
      await expect(
        downloadModerationVersion(
          studentToken,
          approveMaterial.id,
          currentVersion.id
        )
      ).rejects.toMatchObject({ status: 403 });
      await expect(
        submitModerationDecision(studentToken, {
          materialId: approveMaterial.id,
          action: 'APPROVE',
          expectedRevision: approveMaterial.revision,
          idempotencyKey: crypto.randomUUID(),
        })
      ).rejects.toMatchObject({ status: 403 });

      for (const materialId of [approveMaterial.id, rejectMaterial.id]) {
        expect(await publicStatus(`/materials/${materialId}`)).toBe(404);
        expect(await publicStatus(`/materials/${materialId}/download`)).toBe(
          404
        );
      }

      const acceptedApproval = await submitModerationDecision(moderatorToken, {
        materialId: approveMaterial.id,
        action: 'APPROVE',
        expectedRevision: approveMaterial.revision,
        idempotencyKey: crypto.randomUUID(),
      });
      const appliedApproval = await waitForTerminalOperation(
        moderatorToken,
        acceptedApproval.id
      );
      expect(appliedApproval.state).toBe('APPLIED');
      expect(appliedApproval.result?.status).toBe('PUBLISHED');
      expect(await publicStatus(`/materials/${approveMaterial.id}`)).toBe(200);
      expect(
        await publicStatus(`/materials/${approveMaterial.id}/download`)
      ).toBe(200);

      const acceptedRejection = await submitModerationDecision(moderatorToken, {
        materialId: rejectMaterial.id,
        action: 'REJECT',
        expectedRevision: rejectMaterial.revision,
        reason: 'Rechazo de fixture E2E',
        idempotencyKey: crypto.randomUUID(),
      });
      const appliedRejection = await waitForTerminalOperation(
        moderatorToken,
        acceptedRejection.id
      );
      expect(appliedRejection.state).toBe('APPLIED');
      expect(appliedRejection.result?.status).toBe('REJECTED');
      expect(await publicStatus(`/materials/${rejectMaterial.id}`)).toBe(404);
      expect(
        await publicStatus(`/materials/${rejectMaterial.id}/download`)
      ).toBe(404);
    }
  );
});
