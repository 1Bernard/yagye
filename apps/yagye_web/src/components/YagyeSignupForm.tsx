import { useState } from 'react';

const COUNTRIES = [
  { name: 'Ghana',         code: 'GH' },
  { name: 'Nigeria',       code: 'NG' },
  { name: 'Kenya',         code: 'KE' },
  { name: 'Uganda',        code: 'UG' },
  { name: 'Tanzania',      code: 'TZ' },
  { name: 'South Africa',  code: 'ZA' },
  { name: "Côte d'Ivoire", code: 'CI' },
  { name: 'Senegal',       code: 'SN' },
  { name: 'Cameroon',      code: 'CM' },
  { name: 'Rwanda',        code: 'RW' },
  { name: 'Guinea',        code: 'GN' },
];

const REVENUE_OPTIONS = [
  'None, just getting started',
  'Less than $100,000',
  '$100,000 to $1 million',
  '$1 million to $10 million',
  'More than $10 million',
];

const JOB_LEVELS = [
  'C-level', 'VP / SVP / EVP', 'Director', 'Manager', 'Non-Manager',
];

const JOB_FUNCTIONS = [
  'Chief Executive Officer', 'E-commerce', 'Finance', 'Information Technology',
  'Marketing', 'Operations', 'Payments', 'Procurement', 'Product',
  'Sales', 'Software Development', 'Other',
];

const USE_CASES = [
  { value: 'psp',   label: 'Accept payments directly',          desc: 'Use Yagye as your PSP — MoMo, cards, bank transfers' },
  { value: 'orch',  label: 'Route across multiple providers',   desc: 'Orchestrate payment flow across PSPs and networks' },
  { value: 'both',  label: 'Both',                              desc: 'Direct acceptance + smart routing' },
];

const inputCls =
  'w-full rounded-lg border border-gray-300 bg-white px-3.5 py-2.5 text-sm text-gray-900 ' +
  'focus:outline-none focus:ring-2 focus:ring-[#635bff]/20 focus:border-[#635bff] transition-all ' +
  'placeholder:text-gray-400';

const labelCls = 'block text-sm font-medium text-gray-700 mb-1.5';

function FieldError({ msg }: { msg?: string }) {
  if (!msg) return null;
  return <p className="text-xs text-red-500 mt-1">{msg}</p>;
}

function ChevronIcon() {
  return (
    <div className="absolute inset-y-0 right-3 flex items-center pointer-events-none">
      <svg className="w-4 h-4 text-gray-400" fill="none" stroke="currentColor" strokeWidth={2} viewBox="0 0 24 24">
        <path strokeLinecap="round" strokeLinejoin="round" d="M19 9l-7 7-7-7" />
      </svg>
    </div>
  );
}

function Spinner() {
  return (
    <svg className="w-4 h-4 animate-spin" fill="none" viewBox="0 0 24 24">
      <circle className="opacity-25" cx="12" cy="12" r="10" stroke="currentColor" strokeWidth="4" />
      <path className="opacity-75" fill="currentColor" d="M4 12a8 8 0 018-8V0C5.373 0 0 5.373 0 12h4z" />
    </svg>
  );
}

const STEPS = ['Your email', 'Your info', "Let's talk"];

function StepBreadcrumb({ step, onGoTo }: { step: number; onGoTo: (s: number) => void }) {
  return (
    <div className="flex items-center gap-2 text-[13px] mb-6">
      {STEPS.map((label, i) => {
        const n           = i + 1;
        const isCurrent   = n === step;
        const isCompleted = n < step;
        return (
          <span key={n} className="flex items-center gap-2">
            {i > 0 && <span className="text-gray-200 select-none">·</span>}
            <span
              onClick={() => isCompleted && onGoTo(n)}
              className={
                isCurrent   ? 'font-semibold text-gray-900' :
                isCompleted ? 'text-gray-400 cursor-pointer hover:text-gray-600 transition-colors' :
                              'text-gray-300 cursor-default'
              }
            >
              {label}
            </span>
          </span>
        );
      })}
    </div>
  );
}

export const YagyeSignupForm = () => {
  const [step, setStep]           = useState(1);
  const [done, setDone]           = useState(false);
  const [email, setEmail]         = useState('');
  const [country, setCountry]     = useState('GH');
  const [revenue, setRevenue]     = useState('');
  const [firstName, setFirstName] = useState('');
  const [lastName, setLastName]   = useState('');
  const [phone, setPhone]         = useState('');
  const [website, setWebsite]     = useState('');
  const [jobLevel, setJobLevel]   = useState('');
  const [jobFn, setJobFn]         = useState('');
  const [useCase, setUseCase]     = useState('');
  const [overseas, setOverseas]   = useState('');
  const [notes, setNotes]         = useState('');
  const [marketingOk, setMarketingOk] = useState(false);
  const [errors, setErrors]       = useState<Record<string, string>>({});
  const [loading, setLoading]     = useState(false);

  const portalBase = (): string =>
    (typeof window !== 'undefined' && (window as any).__PORTAL_URL) || 'http://localhost:3000';

  const clearErr = (key: string) =>
    setErrors(p => { const n = { ...p }; delete n[key]; return n; });

  const inputClass = (key: string) =>
    inputCls + (errors[key] ? ' border-red-400 focus:ring-red-400/20 focus:border-red-400' : '');

  const submitStep1 = () => {
    const errs: Record<string, string> = {};
    if (!email.trim()) errs.email = 'Email is required.';
    else if (!/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email)) errs.email = 'Enter a valid email.';
    if (!country) errs.country = 'Please select a country.';
    if (Object.keys(errs).length) { setErrors(errs); return; }
    setErrors({});
    setStep(2);
  };

  const selectRevenue = (option: string) => {
    setRevenue(option);
    setStep(3);
  };

  const submitStep3 = async () => {
    const errs: Record<string, string> = {};
    if (!firstName.trim()) errs.firstName = 'First name is required.';
    if (!lastName.trim())  errs.lastName  = 'Last name is required.';
    if (Object.keys(errs).length) { setErrors(errs); return; }
    setErrors({});
    setLoading(true);

    try {
      const res = await fetch(`${portalBase()}/leads`, {
        method: 'POST',
        headers: { 'Content-Type': 'application/json', Accept: 'application/json' },
        body: JSON.stringify({
          email,
          first_name: firstName,
          last_name:  lastName,
          phone:      phone || undefined,
          country,
          revenue_band:    revenue || undefined,
          job_level:       jobLevel || undefined,
          job_function:    jobFn || undefined,
          use_case:        useCase || undefined,
          website_url:     website || undefined,
          notes:           notes || undefined,
          marketing_opt_in: marketingOk,
          source: 'web_form',
        }),
      });
      if (!res.ok) {
        const body = await res.json().catch(() => ({}));
        setErrors({ submit: body.message || 'Something went wrong. Please try again.' });
        setLoading(false);
        return;
      }
      setDone(true);
    } catch {
      setErrors({ submit: 'Could not reach the server. Please try again.' });
    } finally {
      setLoading(false);
    }
  };

  // ── Thank-you screen ────────────────────────────────────────────────────────
  if (done) {
    return (
      <div
        className="w-full max-w-[460px] bg-white rounded-2xl border border-gray-200 shadow-sm px-8 py-10 flex flex-col items-center text-center gap-5"
        style={{ fontFamily: "'Plus Jakarta Sans', sans-serif" }}
      >
        <div
          className="w-14 h-14 rounded-full flex items-center justify-center"
          style={{ background: '#f0f2ff' }}
        >
          <svg className="w-7 h-7" viewBox="0 0 24 24" fill="none" stroke="#635bff" strokeWidth={2}>
            <path strokeLinecap="round" strokeLinejoin="round" d="M9 12.75L11.25 15 15 9.75M21 12a9 9 0 11-18 0 9 9 0 0118 0z" />
          </svg>
        </div>

        <div>
          <h2 className="text-xl font-semibold text-[#0a2540] mb-2">Thanks for reaching out!</h2>
          <p className="text-sm text-[#425466] leading-relaxed">
            We've received your details. Our team will be in touch with you at{' '}
            <span className="font-medium text-[#0a2540]">{email}</span> shortly.
          </p>
        </div>

        <div className="w-full h-px bg-gray-100" />

        <div className="flex flex-col gap-3 w-full">
          <p className="text-sm text-[#425466]">Want to start building right now?</p>
          <a
            href={`${portalBase()}/signup`}
            className="w-full flex items-center justify-center gap-2 py-2.5 rounded-lg font-semibold text-white text-sm bg-[#635bff] hover:bg-[#534be0] transition-colors"
          >
            Create your account →
          </a>
          <a
            href={`${portalBase()}/users/sign_in`}
            className="text-sm text-center text-gray-500 hover:text-gray-700 transition-colors"
          >
            Already have an account? Sign in
          </a>
        </div>
      </div>
    );
  }

  return (
    <div
      className="w-full max-w-[460px] bg-white rounded-2xl border border-gray-200 shadow-sm px-8 py-8"
      style={{ fontFamily: "'Plus Jakarta Sans', sans-serif" }}
    >
      <StepBreadcrumb step={step} onGoTo={s => setStep(s)} />

      {/* ── Step 1: Your email ─────────────────────────────────────────────── */}
      {step === 1 && (
        <div className="flex flex-col gap-4">
          <div>
            <h2 className="text-xl font-semibold text-gray-900 mb-1">Your email</h2>
            <p className="text-sm text-gray-500">Let's start with your work email.</p>
          </div>

          <div>
            <label className={labelCls}>Work email</label>
            <input
              type="email"
              autoFocus
              value={email}
              onChange={e => { setEmail(e.target.value); clearErr('email'); }}
              placeholder="you@company.com"
              className={inputClass('email')}
              autoComplete="email"
              onKeyDown={e => e.key === 'Enter' && submitStep1()}
            />
            <FieldError msg={errors.email} />
          </div>

          <div>
            <label className={labelCls}>Country / Region</label>
            <div className="relative">
              <select
                value={country}
                onChange={e => { setCountry(e.target.value); clearErr('country'); }}
                className={inputClass('country') + ' appearance-none pr-9 cursor-pointer'}
              >
                {COUNTRIES.map(c => (
                  <option key={c.code} value={c.code}>{c.name}</option>
                ))}
              </select>
              <ChevronIcon />
            </div>
            <FieldError msg={errors.country} />
          </div>

          <button
            type="button"
            onClick={submitStep1}
            className="w-full py-2.5 rounded-lg bg-[#635bff] hover:bg-[#534be0] text-white text-sm font-semibold transition-colors mt-1"
          >
            Continue →
          </button>
        </div>
      )}

      {/* ── Step 2: Revenue ───────────────────────────────────────────────── */}
      {step === 2 && (
        <div className="flex flex-col gap-4">
          <div>
            <h2 className="text-xl font-semibold text-gray-900 mb-1">What's your annual revenue?</h2>
            <p className="text-sm text-gray-500">Select the most accurate option.</p>
          </div>

          <div className="flex flex-col gap-2">
            {REVENUE_OPTIONS.map(opt => (
              <button
                key={opt}
                type="button"
                onClick={() => selectRevenue(opt)}
                className={
                  'w-full text-left px-4 py-3 rounded-lg border text-sm transition-all ' +
                  (revenue === opt
                    ? 'border-[#635bff] bg-[#f4f3ff] font-medium text-[#0a2540]'
                    : 'border-gray-200 text-gray-700 hover:border-[#635bff] hover:bg-[#f4f3ff]/60')
                }
              >
                {opt}
              </button>
            ))}
          </div>

          <button
            type="button"
            onClick={() => setStep(1)}
            className="text-sm text-gray-500 hover:text-gray-700 underline underline-offset-2 w-fit"
          >
            ← Back
          </button>
        </div>
      )}

      {/* ── Step 3: Let's talk ────────────────────────────────────────────── */}
      {step === 3 && (
        <div className="flex flex-col gap-4">
          <div>
            <h2 className="text-xl font-semibold text-gray-900 mb-1">How can we reach you?</h2>
            <p className="text-sm text-gray-500">Please provide your contact information.</p>
          </div>

          {/* Name row */}
          <div className="grid grid-cols-2 gap-3">
            <div>
              <label className={labelCls}>First name</label>
              <input
                type="text"
                autoFocus
                value={firstName}
                onChange={e => { setFirstName(e.target.value); clearErr('firstName'); }}
                placeholder="Kofi"
                className={inputClass('firstName')}
                autoComplete="given-name"
              />
              <FieldError msg={errors.firstName} />
            </div>
            <div>
              <label className={labelCls}>Last name</label>
              <input
                type="text"
                value={lastName}
                onChange={e => { setLastName(e.target.value); clearErr('lastName'); }}
                placeholder="Mensah"
                className={inputClass('lastName')}
                autoComplete="family-name"
              />
              <FieldError msg={errors.lastName} />
            </div>
          </div>

          {/* Phone */}
          <div>
            <label className={labelCls}>Phone number</label>
            <input
              type="tel"
              value={phone}
              onChange={e => setPhone(e.target.value)}
              placeholder="Enter your phone number"
              className={inputCls}
              autoComplete="tel"
            />
          </div>

          {/* Website */}
          <div>
            <label className={labelCls}>Company website</label>
            <input
              type="text"
              value={website}
              onChange={e => setWebsite(e.target.value)}
              placeholder="yourcompany.com"
              className={inputCls}
              autoComplete="url"
            />
          </div>

          {/* Job level */}
          <div>
            <label className={labelCls}>Job level</label>
            <div className="relative">
              <select
                value={jobLevel}
                onChange={e => setJobLevel(e.target.value)}
                className={inputCls + ' appearance-none pr-9 cursor-pointer'}
              >
                <option value="" disabled>Select a job level</option>
                {JOB_LEVELS.map(l => <option key={l} value={l}>{l}</option>)}
              </select>
              <ChevronIcon />
            </div>
          </div>

          {/* Job function */}
          <div>
            <label className={labelCls}>Job function</label>
            <div className="relative">
              <select
                value={jobFn}
                onChange={e => setJobFn(e.target.value)}
                className={inputCls + ' appearance-none pr-9 cursor-pointer'}
              >
                <option value="" disabled>Select a job function</option>
                {JOB_FUNCTIONS.map(j => <option key={j} value={j}>{j}</option>)}
              </select>
              <ChevronIcon />
            </div>
          </div>

          {/* Use case — PSP vs orchestration */}
          <div>
            <label className={labelCls}>What are you looking for?</label>
            <div className="flex flex-col gap-2 mt-1">
              {USE_CASES.map(uc => (
                <button
                  key={uc.value}
                  type="button"
                  onClick={() => setUseCase(uc.value)}
                  className={
                    'w-full text-left px-4 py-3 rounded-lg border text-sm transition-all ' +
                    (useCase === uc.value
                      ? 'border-[#635bff] bg-[#f4f3ff]'
                      : 'border-gray-200 hover:border-[#635bff]/60 hover:bg-[#f4f3ff]/60')
                  }
                >
                  <span className={
                    'font-medium block ' +
                    (useCase === uc.value ? 'text-[#0a2540]' : 'text-gray-800')
                  }>{uc.label}</span>
                  <span className="text-[12px] text-gray-400 mt-0.5 block">{uc.desc}</span>
                </button>
              ))}
            </div>
          </div>

          {/* Overseas entity */}
          <div>
            <label className={labelCls}>Does your business have an overseas entity?</label>
            <div className="relative">
              <select
                value={overseas}
                onChange={e => setOverseas(e.target.value)}
                className={inputCls + ' appearance-none pr-9 cursor-pointer'}
              >
                <option value="" disabled>Select an option</option>
                <option value="yes">Yes</option>
                <option value="no">No</option>
              </select>
              <ChevronIcon />
            </div>
          </div>

          {/* Notes */}
          <div>
            <label className={labelCls}>
              Anything else? <span className="text-gray-400 font-normal">Optional</span>
            </label>
            <textarea
              value={notes}
              onChange={e => setNotes(e.target.value)}
              placeholder="Tell us more about your project, needs and timeline"
              rows={3}
              className={inputCls + ' resize-none'}
            />
          </div>

          {/* Marketing opt-in */}
          <label className="flex items-start gap-2.5 cursor-pointer">
            <input
              type="checkbox"
              checked={marketingOk}
              onChange={e => setMarketingOk(e.target.checked)}
              className="mt-0.5 w-4 h-4 rounded border-gray-300 accent-[#635bff] cursor-pointer flex-shrink-0"
            />
            <span className="text-[12px] text-gray-500 leading-relaxed">
              You may receive marketing communications from Yagye including product updates,
              industry news, and events. You can unsubscribe at any time.
            </span>
          </label>

          {errors.submit && (
            <p className="text-xs text-red-500 text-center">{errors.submit}</p>
          )}

          <button
            type="button"
            onClick={submitStep3}
            disabled={loading}
            className="w-full flex items-center justify-center gap-2 py-2.5 rounded-lg bg-[#635bff] hover:bg-[#534be0] text-white text-sm font-semibold transition-colors disabled:opacity-60 disabled:cursor-not-allowed"
          >
            {loading ? <><Spinner /> Submitting…</> : 'Submit'}
          </button>

          <button
            type="button"
            onClick={() => setStep(2)}
            className="text-sm text-gray-500 hover:text-gray-700 underline underline-offset-2 w-fit"
          >
            Back
          </button>

          <p className="text-[11px] text-gray-400 leading-relaxed">
            Yagye will handle your data pursuant to its{' '}
            <a href="#" className="hover:underline">Privacy Policy</a>.
          </p>
        </div>
      )}
    </div>
  );
};
