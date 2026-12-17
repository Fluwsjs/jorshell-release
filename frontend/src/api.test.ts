import { afterEach, describe, expect, it, vi } from 'vitest';
import { api, ApiError, LOCAL_TENANT } from './api';

function respond(status: number, body: unknown, contentType = 'application/json') {
  const fetchMock = vi.fn<(url: string, init?: RequestInit) => Promise<Response>>(
    async () => new Response(typeof body === 'string' ? body : JSON.stringify(body), { status, headers: { 'Content-Type': contentType } }),
  );
  vi.stubGlobal('fetch', fetchMock);
  return fetchMock;
}

afterEach(() => {
  vi.unstubAllGlobals();
});

describe('api requests', () => {
  it('sends the CSRF header only with requests that change something', async () => {
    const fetchMock = respond(200, { tenants: [] });
    await api.tenants();
    await api.inspectInstaller('C:\\setup.msi');
    const [getInit, postInit] = fetchMock.mock.calls.map(([, init]) => init?.headers as Record<string, string>);
    expect(getInit['X-Requested-With']).toBeUndefined();
    expect(postInit['X-Requested-With']).toBe('JorShell');
    expect(postInit['Content-Type']).toBe('application/json');
    expect(fetchMock.mock.calls[1][1]?.body).toBe(JSON.stringify({ path: 'C:\\setup.msi' }));
  });

  it('turns an error response into an ApiError with message, field problems, code and scopes', async () => {
    respond(403, {
      error: 'Deze aanmelding mag niet wijzigen.',
      code: 'change-access',
      scopes: ['GroupMember.ReadWrite.All', 7],
      problems: [{ field: 'Names', message: 'Verplicht.' }, { field: 1 }],
    });
    const error = await api.tenants().catch((caught: unknown) => caught);
    expect(error).toBeInstanceOf(ApiError);
    expect(error).toMatchObject({
      status: 403,
      message: 'Deze aanmelding mag niet wijzigen.',
      code: 'change-access',
      scopes: ['GroupMember.ReadWrite.All'],
      problems: [{ field: 'Names', message: 'Verplicht.' }],
    });
  });

  it('keeps the status text when the error is not JSON', async () => {
    respond(502, '<html>Bad gateway</html>', 'text/html');
    await expect(api.tenants()).rejects.toMatchObject({ status: 502, code: null, problems: [] });
  });

  it('says the server cannot be reached when fetch fails', async () => {
    vi.stubGlobal('fetch', vi.fn<typeof fetch>().mockRejectedValue(new TypeError('Failed to fetch')));
    await expect(api.health()).rejects.toMatchObject({ status: 0, message: 'De JorShell-server is niet bereikbaar.' });
  });
});

describe('tool runs', () => {
  it('uses /api/tools/runs for the pseudo tenant of this computer', () => {
    expect(api.runEventsUrl(LOCAL_TENANT, 'r1')).toBe('/api/tools/runs/r1/events');
    expect(api.runEventsUrl('contoso-test', 'r1')).toBe('/api/tenants/contoso-test/runs/r1/events');
  });
});
