import { useEffect, useRef, useState, type FormEvent } from 'react';
import {
  ArrowLeft,
  ArrowRight,
  Check,
  CircleAlert,
  CircleCheck,
  CircleX,
  ClipboardCopy,
  ExternalLink,
  Info,
  Play,
  Search,
  SearchX,
  Star,
  TriangleAlert,
  Wrench,
  X,
  type LucideIcon,
} from 'lucide-react';
import { api, ApiError, LOCAL_TENANT } from '../api';
import { EmptyState } from '../components/EmptyState';
import { GeneratorsPanel } from '../components/GeneratorsPanel';
import { ParameterField } from '../components/ParameterField';
import { RunLog } from '../components/RunLog';
import {
  badgeClass,
  Banner,
  buttonClass,
  Card,
  IconTile,
  PageContainer,
  PageHeader,
  RunStatusBadge,
  Sparkline,
  toneClass,
} from '../components/ui';
import { GENERATORS_TOOL } from '../lib/generators';
import { actionIcon } from '../lib/products';
import { isTargetType, targetProblem } from '../lib/targets';
import { addRecent, CHECK_STATUS_LABEL, pingSeries, ticketText } from '../lib/toolbox';
import { useLocalStorage } from '../lib/useLocalStorage';
import { useRun } from '../lib/useRun';
import { cx } from '../lib/util';
import type { ActionManifest, ActionParameter, CheckResult, CheckResultStatus, ParameterValue } from '../types';
import { copyText } from '../lib/toast';

/** The categories of the Toolbox, in this order (JorToolCategories on the server). */
const CATEGORIES = ['Netwerk', 'DNS & domein', 'Mail', 'Certificaten', 'VoIP', 'Hulpmiddelen'];

const STATUS_META: Record<CheckResultStatus, { icon: LucideIcon; tone: string }> = {
  Pass: { icon: CircleCheck, tone: toneClass.good },
  Warning: { icon: TriangleAlert, tone: toneClass.warn },
  Fail: { icon: CircleX, tone: toneClass.bad },
  Error: { icon: CircleAlert, tone: toneClass.bad },
  Info: { icon: Info, tone: toneClass.info },
};

const isStringList = (value: unknown): value is string[] => Array.isArray(value) && value.every((item) => typeof item === 'string');
const isRecentMap = (value: unknown): value is Record<string, string[]> =>
  typeof value === 'object' && value !== null && !Array.isArray(value) && Object.values(value).every(isStringList);

/** The icon of a tool: its own from action.json, else a wrench (the Toolbox has no product icon). */
const toolIcon = (tool: ActionManifest): LucideIcon => (tool.icon ? actionIcon(tool) : Wrench);

/** The field a run is "about": the first target field, else the first required one. */
const mainParameter = (tool: ActionManifest): ActionParameter | undefined =>
  tool.parameters.find((p) => isTargetType(p.type)) ?? tool.parameters.find((p) => p.required);

/** The Toolbox workspace (feature flag toolbox): network, DNS and web tools without a tenant. */
export default function ToolboxView() {
  const [tools, setTools] = useState<ActionManifest[] | null>(null);
  const [loadError, setLoadError] = useState<string | null>(null);
  const [selectedId, setSelectedId] = useState<string | null>(null);
  const [lastId, setLastId] = useState<string | null>(null);
  const [search, setSearch] = useState('');
  const [onlyFavorites, setOnlyFavorites] = useState(false);
  // Only in this browser, never on the server (FASE_2_PLAN, part B).
  const [favorites, setFavorites] = useLocalStorage<string[]>('jorshell.toolbox.favorites', [], isStringList);
  const [recent, setRecent] = useLocalStorage<Record<string, string[]>>('jorshell.toolbox.recent', {}, isRecentMap);

  useEffect(() => {
    let active = true;
    api
      .tools()
      .then((list) => active && setTools(list.tools))
      .catch((error: unknown) => active && setLoadError(error instanceof Error ? error.message : 'De tools konden niet worden geladen.'));
    return () => {
      active = false;
    };
  }, []);

  // The Generators run in the browser only: a tile of their own next to the tools of the server.
  const all = tools === null ? null : [...tools, GENERATORS_TOOL];
  const selected = all?.find((tool) => tool.id === selectedId) ?? null;
  const back = () => {
    setLastId(selectedId);
    setSelectedId(null);
  };

  return (
    <section aria-label="Toolbox" className="flex min-h-0 min-w-0 flex-1 flex-col">
      {selected?.id === GENERATORS_TOOL.id ? (
        <GeneratorsPanel onBack={back} />
      ) : selected ? (
        <ToolPanel
          key={selected.id}
          tool={selected}
          recent={recent[selected.id] ?? []}
          onUsed={(targets) =>
            setRecent((current) => ({
              ...current,
              [selected.id]: targets.reduce((list, value) => addRecent(list, value), current[selected.id] ?? []),
            }))
          }
          onBack={back}
        />
      ) : (
        <ToolGrid
          tools={all}
          loadError={loadError}
          search={search}
          onSearch={setSearch}
          onlyFavorites={onlyFavorites}
          onOnlyFavorites={setOnlyFavorites}
          favorites={favorites}
          onToggleFavorite={(id) => setFavorites((list) => (list.includes(id) ? list.filter((item) => item !== id) : [...list, id]))}
          onOpen={setSelectedId}
          focusId={lastId}
        />
      )}
    </section>
  );
}

interface GridProps {
  tools: ActionManifest[] | null;
  loadError: string | null;
  search: string;
  onSearch: (value: string) => void;
  onlyFavorites: boolean;
  onOnlyFavorites: (value: boolean) => void;
  favorites: string[];
  onToggleFavorite: (id: string) => void;
  onOpen: (id: string) => void;
  /** The tile to give focus back to, after returning from a tool. */
  focusId: string | null;
}

function ToolGrid({
  tools,
  loadError,
  search,
  onSearch,
  onlyFavorites,
  onOnlyFavorites,
  favorites,
  onToggleFavorite,
  onOpen,
  focusId,
}: GridProps) {
  const query = search.trim().toLowerCase();
  const shown = (tools ?? []).filter(
    (tool) =>
      (!onlyFavorites || favorites.includes(tool.id)) &&
      (query === '' || `${tool.name} ${tool.description} ${tool.category}`.toLowerCase().includes(query)),
  );
  const known = new Set(CATEGORIES);
  const groups = [...CATEGORIES, ...new Set(shown.map((tool) => tool.category).filter((c) => !known.has(c)))]
    .map((category) => [category, shown.filter((tool) => tool.category === category)] as const)
    .filter(([, items]) => items.length > 0);

  useEffect(() => {
    if (focusId) document.getElementById(`tool-tile-${focusId}`)?.focus();
  }, [focusId]);

  return (
    <>
      <PageHeader
        title="Toolbox"
        description={
          <span aria-live="polite">
            {tools === null ? 'Netwerk-, DNS- en webtools zonder tenant' : `${shown.length} van ${tools.length} tools`}
          </span>
        }
        actions={
          <>
            <button
              type="button"
              aria-pressed={onlyFavorites}
              onClick={() => onOnlyFavorites(!onlyFavorites)}
              className={cx(buttonClass.secondary, 'h-9', onlyFavorites && 'border-accent/50 text-accent')}
            >
              <Star className={cx('size-3.5', onlyFavorites && 'fill-current')} aria-hidden="true" />
              Favorieten
            </button>
            <div className="relative w-72 max-w-full">
              <Search className="pointer-events-none absolute top-1/2 left-3 size-4 -translate-y-1/2 text-subtle" aria-hidden="true" />
              <input
                type="search"
                value={search}
                onChange={(event) => onSearch(event.target.value)}
                onKeyDown={(event) => {
                  if (event.key === 'Escape') onSearch('');
                  if (event.key === 'Enter' && shown.length > 0) onOpen(shown[0].id);
                }}
                placeholder="Zoek tools…"
                aria-label="Zoek tools"
                className="h-9 w-full rounded-lg border border-line-input bg-panel pr-8 pl-9 text-body text-fg placeholder:text-subtle focus:border-accent/70 focus:ring-2 focus:ring-accent/20 focus:outline-none [&::-webkit-search-cancel-button]:hidden"
              />
              {search && (
                <button
                  type="button"
                  onClick={() => onSearch('')}
                  aria-label="Zoekterm wissen"
                  className="absolute top-1/2 right-1.5 -translate-y-1/2 rounded-sm p-1 text-subtle hover:text-fg-2"
                >
                  <X className="size-3.5" aria-hidden="true" />
                </button>
              )}
            </div>
          </>
        }
      />
      <div className="min-h-0 flex-1 overflow-y-auto">
        <PageContainer className="space-y-6 py-5">
          {loadError ? (
            <Banner tone="danger">{loadError}</Banner>
          ) : tools === null ? (
            <Banner tone="info" busy>
              De tools worden geladen…
            </Banner>
          ) : shown.length === 0 ? (
            <EmptyState
              icon={SearchX}
              title="Geen tools gevonden"
              action={
                (query || onlyFavorites) && (
                  <button
                    type="button"
                    className={buttonClass.secondary}
                    onClick={() => {
                      onSearch('');
                      onOnlyFavorites(false);
                    }}
                  >
                    Filters wissen
                  </button>
                )
              }
            >
              {onlyFavorites && favorites.length === 0
                ? 'Je hebt nog geen favorieten: klik op de ster van een tool.'
                : 'Probeer een ander woord.'}
            </EmptyState>
          ) : (
            groups.map(([category, items]) => (
              <section key={category} aria-labelledby={`tool-group-${category}`}>
                <h2 id={`tool-group-${category}`} className="eyebrow mb-2">
                  {category}
                </h2>
                <ul className="grid grid-cols-[repeat(auto-fill,minmax(16rem,1fr))] gap-3">
                  {items.map((tool) => {
                    const Icon = toolIcon(tool);
                    const favorite = favorites.includes(tool.id);
                    return (
                      <li key={tool.id} className="relative">
                        <button
                          id={`tool-tile-${tool.id}`}
                          type="button"
                          onClick={() => onOpen(tool.id)}
                          className="surface group flex h-full w-full items-start gap-3.5 rounded-2xl p-4 pr-11 text-left transition duration-150 hover:-translate-y-px hover:border-line-strong motion-reduce:hover:translate-y-0"
                        >
                          <IconTile icon={Icon} size="lg" />
                          <span className="min-w-0 flex-1">
                            <span className="block text-body font-semibold text-fg group-hover:text-accent">{tool.name}</span>
                            <span className="mt-1 line-clamp-2 text-xs text-muted">{tool.description}</span>
                          </span>
                          {/* Says what a click does, once the pointer or the focus is on the card. */}
                          <ArrowRight
                            className="absolute right-4 bottom-4 size-3.5 text-accent opacity-0 transition group-hover:translate-x-0.5 group-hover:opacity-100 group-focus-visible:opacity-100 motion-reduce:group-hover:translate-x-0"
                            aria-hidden="true"
                          />
                        </button>
                        <button
                          type="button"
                          aria-pressed={favorite}
                          aria-label={`${tool.name} als favoriet`}
                          data-tip={favorite ? 'Favoriet: klik om weg te halen' : 'Maak favoriet'}
                          onClick={() => onToggleFavorite(tool.id)}
                          className={cx(buttonClass.icon, 'absolute top-3 right-3')}
                        >
                          <Star className={cx('size-4', favorite && 'fill-current text-accent')} aria-hidden="true" />
                        </button>
                      </li>
                    );
                  })}
                </ul>
              </section>
            ))
          )}
        </PageContainer>
      </div>
    </>
  );
}

interface PanelProps {
  tool: ActionManifest;
  recent: string[];
  /** The target values of a run that started. */
  onUsed: (targets: string[]) => void;
  onBack: () => void;
}

function ToolPanel({ tool, recent, onUsed, onBack }: PanelProps) {
  const run = useRun();
  const Icon = toolIcon(tool);
  const [values, setValues] = useState<Record<string, ParameterValue>>(() =>
    Object.fromEntries(tool.parameters.flatMap((p) => (p.default === undefined ? [] : [[p.name, p.default]]))),
  );
  const [errors, setErrors] = useState<Record<string, string>>({});
  const [startError, setStartError] = useState<string | null>(null);
  const [starting, setStarting] = useState(false);
  const [copied, setCopied] = useState(false);
  const formRef = useRef<HTMLFormElement>(null);

  useEffect(() => {
    formRef.current?.querySelector<HTMLElement>('input, select, textarea')?.focus();
  }, []);

  const view = run.view;
  const record = view?.record;
  const busy = starting || record?.status === 'running';
  const checks: CheckResult[] = view?.result?.checks ?? [];
  const main = mainParameter(tool);
  const basic = tool.parameters.filter((p) => !p.advanced);
  const advanced = tool.parameters.filter((p) => p.advanced);

  const validate = () => {
    const found: Record<string, string> = {};
    for (const parameter of tool.parameters) {
      const value = values[parameter.name];
      const text = value === undefined ? '' : String(value);
      if (parameter.required && parameter.type !== 'bool' && text.trim() === '') {
        found[parameter.name] = `${parameter.label} is verplicht.`;
      } else if (isTargetType(parameter.type)) {
        const problem = targetProblem(parameter.type, text);
        if (problem) found[parameter.name] = `${parameter.label} ${problem}`;
      }
    }
    return found;
  };

  const submit = async (event: FormEvent) => {
    event.preventDefault();
    const found = validate();
    setErrors(found);
    setStartError(null);
    setCopied(false);
    const first = tool.parameters.find((p) => found[p.name]);
    if (first) {
      document.getElementById(`param-${first.name}`)?.focus();
      return;
    }
    setStarting(true);
    try {
      await run.start(LOCAL_TENANT, tool.id, values);
      onUsed(tool.parameters.filter((p) => isTargetType(p.type) && values[p.name] !== undefined).map((p) => String(values[p.name])));
    } catch (error) {
      if (error instanceof ApiError && error.problems.length > 0) {
        setErrors(Object.fromEntries(error.problems.map((problem) => [problem.field, problem.message])));
      } else {
        setStartError(error instanceof Error ? error.message : 'De tool kon niet starten.');
      }
    } finally {
      setStarting(false);
    }
  };

  const copy = () => {
    if (!record) return;
    const target = main ? String(record.parameters[main.name] ?? '') : '';
    void copyText(ticketText(tool.name, target, record.startedAt, checks), 'Resultaat gekopieerd voor een ticket').then(
      (ok) => ok && setCopied(true),
    );
  };

  const field = (parameter: ActionParameter) => (
    <ParameterField
      key={parameter.name}
      tenantId={LOCAL_TENANT}
      parameter={parameter}
      value={values[parameter.name]}
      error={errors[parameter.name]}
      values={values}
      suggestions={isTargetType(parameter.type) ? recent : undefined}
      onChange={(value) => {
        setValues((current) => ({ ...current, [parameter.name]: value }));
        setErrors((current) => {
          const next = { ...current };
          delete next[parameter.name];
          return next;
        });
      }}
    />
  );

  return (
    <>
      <PageHeader
        icon={Icon}
        title={tool.name}
        description={tool.description}
        actions={
          <button type="button" onClick={onBack} className={buttonClass.secondary}>
            <ArrowLeft className="size-3.5" aria-hidden="true" />
            Alle tools
          </button>
        }
      />
      <div className="min-h-0 flex-1 overflow-y-auto">
        <PageContainer className="grid items-start gap-5 py-5 lg:grid-cols-[minmax(0,26rem)_minmax(0,1fr)]">
          <Card title="Invullen">
            <form ref={formRef} onSubmit={(event) => void submit(event)} noValidate className="space-y-4">
              {basic.map(field)}
              {advanced.length > 0 && (
                <details className="rounded-lg border border-line px-3 py-2">
                  <summary className="cursor-pointer text-body font-medium text-fg-2">Meer opties</summary>
                  <div className="mt-3 space-y-4">{advanced.map(field)}</div>
                </details>
              )}
              {startError && <Banner tone="danger">{startError}</Banner>}
              <div className="flex items-center gap-2">
                <button type="submit" className={buttonClass.primary} disabled={busy}>
                  <Play className="size-3.5" aria-hidden="true" />
                  Starten
                </button>
                {record?.status === 'running' && (
                  <button type="button" className={buttonClass.secondary} onClick={run.cancel} disabled={view?.cancelling}>
                    Stoppen
                  </button>
                )}
              </div>
            </form>
            {tool.references && tool.references.length > 0 && (
              <div className="mt-5 border-t border-line pt-4">
                <h3 className="eyebrow mb-2">Bronnen</h3>
                <ul className="space-y-1.5">
                  {tool.references.map((reference) => (
                    <li key={reference.url}>
                      <a
                        href={reference.url}
                        target="_blank"
                        rel="noreferrer noopener"
                        className="inline-flex items-start gap-1.5 text-xs text-accent hover:underline"
                      >
                        <ExternalLink className="mt-0.5 size-3 shrink-0" aria-hidden="true" />
                        {reference.title}
                        <span className="sr-only">(opent in een nieuw venster)</span>
                      </a>
                    </li>
                  ))}
                </ul>
              </div>
            )}
          </Card>

          <Card
            title="Resultaat"
            action={record && <RunStatusBadge status={record.status} />}
            footer={
              checks.length > 0 && (
                <button type="button" onClick={copy} className={buttonClass.secondary}>
                  {copied ? (
                    <Check className="size-3.5 text-risk-read" aria-hidden="true" />
                  ) : (
                    <ClipboardCopy className="size-3.5" aria-hidden="true" />
                  )}
                  {copied ? 'Gekopieerd' : 'Kopieer voor ticket'}
                </button>
              )
            }
          >
            <p className="sr-only" aria-live="polite">
              {copied ? 'Het resultaat staat op het klembord, zonder ruwe gegevens.' : ''}
            </p>
            {!view ? (
              <EmptyState icon={Wrench} title="Nog geen resultaat" compact>
                Vul het formulier in en kies Starten.
              </EmptyState>
            ) : (
              <div className="space-y-3">
                {record?.status === 'running' && (
                  <Banner tone="info" busy>
                    {view.cancelling ? 'Wordt gestopt…' : 'Bezig…'}
                  </Banner>
                )}
                {record?.status === 'failed' && <Banner tone="danger">{record.error ?? 'De tool is mislukt.'}</Banner>}
                {view.resultError && <Banner tone="danger">{view.resultError}</Banner>}
                {checks.length > 0 && (
                  <ul aria-label="Checks" className="divide-y divide-line">
                    {checks.map((check, index) => (
                      <CheckItem key={`${check.check}-${index}`} check={check} />
                    ))}
                  </ul>
                )}
                {view.events.length > 0 && (
                  <details open={record?.status === 'running'}>
                    <summary className="cursor-pointer text-xs text-muted hover:text-fg-2">Logboek</summary>
                    <div className="mt-2" aria-live="polite">
                      <RunLog entries={view.events} />
                    </div>
                  </details>
                )}
              </div>
            )}
          </Card>
        </PageContainer>
      </div>
    </>
  );
}

function CheckItem({ check }: { check: CheckResult }) {
  const meta = STATUS_META[check.status] ?? STATUS_META.Info;
  const StatusIcon = meta.icon;
  const series = pingSeries(check);
  return (
    <li className="py-3">
      <div className="flex items-start gap-3">
        <span className={cx(badgeClass, meta.tone, 'mt-0.5 min-w-16 justify-center')}>
          <StatusIcon className="size-3" aria-hidden="true" />
          {CHECK_STATUS_LABEL[check.status] ?? check.status}
        </span>
        <div className="min-w-0 flex-1">
          <p className="text-body text-fg">{check.summary}</p>
          <p className="mt-0.5 font-mono text-xs break-all text-subtle">
            {check.check} · {check.target}
          </p>
          {series && (
            <div className="mt-2 flex items-end gap-2">
              <Sparkline values={series} width={240} height={44} />
              <span className="text-meta text-subtle tabular-nums">
                {Math.min(...series)}–{Math.max(...series)} ms
              </span>
              <span className="sr-only">Tijd per pakket in milliseconden: {series.join(', ')}</span>
            </div>
          )}
          {check.evidence !== null && check.evidence !== undefined && (
            <details className="mt-2">
              <summary className="cursor-pointer text-xs text-muted hover:text-fg-2">Ruwe gegevens</summary>
              {/* Edge makes a scrolling region reachable with the keyboard by itself. */}
              <pre className="mt-2 max-h-80 overflow-auto rounded-lg bg-raised p-3 font-mono text-xs text-fg-2">
                {JSON.stringify(check.evidence, null, 2)}
              </pre>
            </details>
          )}
        </div>
      </div>
    </li>
  );
}
