import { useEffect, useId, useMemo, useState } from 'react';
import { ArrowLeft, Dices, RefreshCw } from 'lucide-react';
import { Banner, buttonClass, Card, CopyButton, PageContainer, PageHeader, segmentClass, segmentedClass } from './ui';
import { inputClass } from './ParameterField';
import {
  decodeBase64,
  decodeUrl,
  encodeBase64,
  encodeUrl,
  formatTime,
  generatePassword,
  GENERATORS_TOOL,
  hashText,
  newGuid,
  parseTime,
  PASSWORD_MAX,
  PASSWORD_MIN,
  TIME_KIND_LABEL,
  type HashAlgorithm,
  type PasswordSet,
} from '../lib/generators';
import { cx } from '../lib/util';

const labelClass = 'mb-1.5 block text-body font-medium text-fg-2';

/** A read-only result with a copy button. */
function Output({ label, value, multiline = false }: { label: string; value: string; multiline?: boolean }) {
  const id = useId();
  return (
    <div>
      <label htmlFor={id} className={labelClass}>
        {label}
      </label>
      <div className="flex items-start gap-2">
        {multiline ? (
          <textarea id={id} readOnly value={value} rows={4} className={cx(inputClass, 'min-h-24 py-2 font-mono text-xs')} />
        ) : (
          <input id={id} readOnly value={value} className={cx(inputClass, 'h-9 font-mono text-xs')} />
        )}
        {value && <CopyButton value={value} label={`Kopieer ${label.toLowerCase()}`} />}
      </div>
    </div>
  );
}

const SET_LABEL: Record<PasswordSet, string> = {
  lower: 'Kleine letters',
  upper: 'Hoofdletters',
  digits: 'Cijfers',
  symbols: 'Leestekens',
};

interface PasswordChoice {
  length: string;
  sets: PasswordSet[];
  avoidAmbiguous: boolean;
}

function makePassword(choice: PasswordChoice): { password: string; error: string | null } {
  try {
    return { password: generatePassword({ ...choice, length: Number(choice.length) }), error: null };
  } catch (error) {
    return { password: '', error: error instanceof Error ? error.message : 'Geen wachtwoord gemaakt.' };
  }
}

const FIRST_CHOICE: PasswordChoice = { length: '20', sets: ['lower', 'upper', 'digits', 'symbols'], avoidAmbiguous: true };

function PasswordCard() {
  const lengthId = useId();
  const [choice, setChoice] = useState(FIRST_CHOICE);
  const [result, setResult] = useState(() => makePassword(FIRST_CHOICE));
  const { length, sets, avoidAmbiguous } = choice;
  const change = (patch: Partial<PasswordChoice>) => {
    const next = { ...choice, ...patch };
    setChoice(next);
    setResult(makePassword(next));
  };

  return (
    <Card title="Wachtwoord" description="Willekeurig, met de cryptografische generator van de browser.">
      <div className="space-y-4">
        <div>
          <label htmlFor={lengthId} className={labelClass}>
            Lengte ({PASSWORD_MIN} tot {PASSWORD_MAX})
          </label>
          <input
            id={lengthId}
            type="number"
            min={PASSWORD_MIN}
            max={PASSWORD_MAX}
            value={length}
            onChange={(event) => change({ length: event.target.value })}
            className={cx(inputClass, 'h-9 w-28')}
          />
        </div>
        <fieldset className="grid grid-cols-2 gap-2">
          <legend className="sr-only">Soorten tekens</legend>
          {(Object.keys(SET_LABEL) as PasswordSet[]).map((set) => (
            <label key={set} className="flex items-center gap-2 text-body text-fg-2">
              <input
                type="checkbox"
                checked={sets.includes(set)}
                onChange={(event) => change({ sets: event.target.checked ? [...sets, set] : sets.filter((item) => item !== set) })}
              />
              {SET_LABEL[set]}
            </label>
          ))}
          <label className="col-span-2 flex items-center gap-2 text-body text-fg-2">
            <input type="checkbox" checked={avoidAmbiguous} onChange={(event) => change({ avoidAmbiguous: event.target.checked })} />
            Geen tekens die op elkaar lijken (0 en O, 1 en l)
          </label>
        </fieldset>
        {result.error ? <Banner tone="danger">{result.error}</Banner> : <Output label="Wachtwoord" value={result.password} />}
        <button type="button" className={buttonClass.secondary} onClick={() => setResult(makePassword(choice))}>
          <RefreshCw className="size-3.5" aria-hidden="true" />
          Nieuw wachtwoord
        </button>
      </div>
    </Card>
  );
}

function GuidCard() {
  const [guid, setGuid] = useState(newGuid);
  return (
    <Card title="GUID" description="Een nieuwe willekeurige GUID (UUID versie 4).">
      <div className="space-y-4">
        <Output label="GUID" value={guid} />
        <button type="button" className={buttonClass.secondary} onClick={() => setGuid(newGuid())}>
          <RefreshCw className="size-3.5" aria-hidden="true" />
          Nieuwe GUID
        </button>
      </div>
    </Card>
  );
}

const ALGORITHMS: HashAlgorithm[] = ['SHA-256', 'SHA-1', 'SHA-512'];

function HashCard() {
  const inputId = useId();
  const [text, setText] = useState('');
  const [algorithm, setAlgorithm] = useState<HashAlgorithm>('SHA-256');
  const [result, setResult] = useState<{ hash: string; error: string | null }>({ hash: '', error: null });

  useEffect(() => {
    let active = true;
    hashText(algorithm, text)
      .then((hash) => active && setResult({ hash, error: null }))
      .catch((error: unknown) => active && setResult({ hash: '', error: error instanceof Error ? error.message : 'Geen hash gemaakt.' }));
    return () => {
      active = false;
    };
  }, [algorithm, text]);

  return (
    <Card title="Hash" description="Van de tekst als UTF-8, bijvoorbeeld om twee waarden te vergelijken.">
      <div className="space-y-4">
        <div className={cx(segmentedClass, 'h-8 w-fit')} role="group" aria-label="Algoritme">
          {ALGORITHMS.map((name) => (
            <button
              key={name}
              type="button"
              aria-pressed={algorithm === name}
              className={segmentClass(algorithm === name)}
              onClick={() => setAlgorithm(name)}
            >
              {name}
            </button>
          ))}
        </div>
        <div>
          <label htmlFor={inputId} className={labelClass}>
            Tekst
          </label>
          <textarea
            id={inputId}
            value={text}
            onChange={(event) => setText(event.target.value)}
            rows={3}
            className={cx(inputClass, 'py-2 font-mono text-xs')}
          />
        </div>
        {result.error ? <Banner tone="danger">{result.error}</Banner> : <Output label={`${algorithm} (hex)`} value={result.hash} />}
      </div>
    </Card>
  );
}

const CODINGS = [
  { id: 'b64-encode', label: 'Base64 coderen', run: encodeBase64 },
  { id: 'b64-decode', label: 'Base64 decoderen', run: decodeBase64 },
  { id: 'url-encode', label: 'URL coderen', run: encodeUrl },
  { id: 'url-decode', label: 'URL decoderen', run: decodeUrl },
] as const;

function CodingCard() {
  const inputId = useId();
  const [text, setText] = useState('');
  const [mode, setMode] = useState<(typeof CODINGS)[number]['id']>('b64-encode');
  const coding = CODINGS.find((item) => item.id === mode) ?? CODINGS[0];
  const result = useMemo(() => {
    try {
      return { output: coding.run(text), error: null };
    } catch (error) {
      return { output: '', error: error instanceof Error ? error.message : 'Niet gelukt.' };
    }
  }, [coding, text]);

  return (
    <Card title="Base64 en URL" description="Base64 decoderen leest ook Base64url, zoals in een JWT.">
      <div className="space-y-4">
        <div className="flex flex-wrap gap-2">
          {[CODINGS.slice(0, 2), CODINGS.slice(2)].map((group) => (
            <div key={group[0].id} className={cx(segmentedClass, 'h-8 w-fit')} role="group" aria-label={group[0].label.split(' ')[0]}>
              {group.map((item) => (
                <button
                  key={item.id}
                  type="button"
                  aria-pressed={mode === item.id}
                  className={segmentClass(mode === item.id)}
                  onClick={() => setMode(item.id)}
                >
                  {item.label}
                </button>
              ))}
            </div>
          ))}
        </div>
        <div>
          <label htmlFor={inputId} className={labelClass}>
            Invoer
          </label>
          <textarea
            id={inputId}
            value={text}
            onChange={(event) => setText(event.target.value)}
            rows={3}
            className={cx(inputClass, 'py-2 font-mono text-xs')}
          />
        </div>
        {result.error ? <Banner tone="danger">{result.error}</Banner> : <Output label="Uitvoer" value={result.output} multiline />}
      </div>
    </Card>
  );
}

function TimeCard() {
  const inputId = useId();
  const [text, setText] = useState(() => String(Math.floor(Date.now() / 1000)));
  const parsed = parseTime(text);
  const formats = parsed?.date ? formatTime(parsed.date) : null;

  return (
    <Card
      title="Tijd omzetten"
      description="Unix-tijd, Windows FILETIME en AD-tijd (zoals lastLogonTimestamp en pwdLastSet) of een ISO-datum."
    >
      <div className="space-y-4">
        <div>
          <label htmlFor={inputId} className={labelClass}>
            Tijd
          </label>
          <div className="flex gap-2">
            <input
              id={inputId}
              value={text}
              onChange={(event) => setText(event.target.value)}
              className={cx(inputClass, 'h-9 font-mono text-xs')}
            />
            <button type="button" className={buttonClass.secondary} onClick={() => setText(String(Math.floor(Date.now() / 1000)))}>
              Nu
            </button>
          </div>
        </div>
        <p className="text-xs text-muted" aria-live="polite">
          {parsed
            ? `Gelezen als: ${TIME_KIND_LABEL[parsed.kind]}.`
            : text.trim()
              ? 'Onbekend formaat: gebruik een getal (Unix of FILETIME) of een datum als 2024-02-29T12:00:00Z.'
              : ''}
        </p>
        {formats && (
          <div className="space-y-3">
            <Output label="UTC (ISO 8601)" value={formats.utc} />
            <Output label="Lokale tijd" value={formats.local} />
            <Output label="Unix (seconden)" value={formats.unixSeconds} />
            <Output label="Unix (milliseconden)" value={formats.unixMilliseconds} />
            <Output label="FILETIME / AD-tijd" value={formats.fileTime} />
          </div>
        )}
      </div>
    </Card>
  );
}

/** The Generators tile of the Toolbox: no run, nothing leaves the browser. */
export function GeneratorsPanel({ onBack }: { onBack: () => void }) {
  return (
    <>
      <PageHeader
        icon={Dices}
        title={GENERATORS_TOOL.name}
        description={GENERATORS_TOOL.description}
        actions={
          <button type="button" onClick={onBack} className={buttonClass.secondary}>
            <ArrowLeft className="size-3.5" aria-hidden="true" />
            Alle tools
          </button>
        }
      />
      <div className="min-h-0 flex-1 overflow-y-auto">
        <PageContainer className="space-y-5 py-5">
          <Banner tone="info">
            Alles gebeurt in je browser: er gaat niets naar de server, en er wordt niets bewaard in de geschiedenis.
          </Banner>
          <div className="grid items-start gap-5 lg:grid-cols-2">
            <PasswordCard />
            <GuidCard />
            <HashCard />
            <CodingCard />
            <TimeCard />
          </div>
        </PageContainer>
      </div>
    </>
  );
}
