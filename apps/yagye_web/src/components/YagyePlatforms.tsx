import React, { useState } from 'react';

const platformStories = [
  {
    id: 'mindbody',
    name: 'mindbody',
    logo: (
      <span className="font-extrabold text-[20px] sm:text-[22px] tracking-[-0.03em] font-sans text-[#0a2540] flex items-center gap-0.5">
        mindbody
      </span>
    ),
  },
  {
    id: 'jobber',
    name: 'JOBBER',
    logo: (
      <div className="flex items-center gap-1.5 text-[#303846]">
        <svg width="18" height="18" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2.8" strokeLinecap="round" strokeLinejoin="round">
          <rect x="3" y="3" width="18" height="18" rx="4" />
          <circle cx="12" cy="12" r="3" fill="currentColor" />
        </svg>
        <span className="font-black text-[17px] sm:text-[18px] tracking-wider uppercase font-sans">
          JOBBER
        </span>
      </div>
    ),
  },
  {
    id: 'substack',
    name: 'substack',
    logo: (
      <div className="flex items-center gap-2 text-[#303846]">
        <svg width="15" height="18" viewBox="0 0 15 18" fill="currentColor">
          <rect x="0" y="0" width="15" height="2.4" />
          <rect x="0" y="4.8" width="15" height="2.4" />
          <path d="M0 9.6V18L7.5 13.8L15 18V9.6H0Z" />
        </svg>
        <span className="font-semibold text-[17px] sm:text-[18px] tracking-tight font-sans">
          substack
        </span>
      </div>
    ),
  },
  {
    id: 'lightspeed',
    name: 'lightspeed',
    logo: (
      <div className="flex items-center gap-1.5 text-[#303846]">
        <svg width="18" height="20" viewBox="0 0 24 26" fill="currentColor">
          <path d="M11.5 0C8.5 4.5 4 10 4 15C4 19.5 7.5 23 12 23C16.5 23 20 19.5 20 15C20 12.5 18.5 9 16 6.5C16.5 9.5 14.5 12 12 12C9.5 12 9 9.5 11.5 0Z" />
        </svg>
        <span className="font-semibold text-[17px] sm:text-[18px] tracking-tight font-sans">
          lightspeed
        </span>
      </div>
    ),
  },
];

export const YagyePlatforms: React.FC = () => {
  const [activeCallout, setActiveCallout] = useState<string | null>(null);
  const [activeStoryIndex, setActiveStoryIndex] = useState(0);

  return (
    <section id="platforms" className="relative w-full bg-white select-none border-b border-[#e6e8eb]">
      {/* 2-Column Header Section */}
      <div className="pt-16 sm:pt-22 pb-12 sm:pb-14 px-6 sm:px-12 lg:px-16">
        <div className="grid grid-cols-1 lg:grid-cols-12 gap-8 lg:gap-14 items-start">
          {/* Left Column: Heading and Button */}
          <div className="lg:col-span-7 space-y-6">
            <h2 className="font-stripe-heading text-[32px] sm:text-[40px] lg:text-[44px] font-[500] text-[#0a2540] tracking-[-0.035em] leading-[1.14] max-w-[580px]">
              Make your SaaS platform or marketplace a complete financial operating system
            </h2>

            <div>
              <a
                href="/contact/sales"
                className="inline-flex items-center justify-center gap-1.5 h-[38px] px-4.5 rounded-[8px] bg-[#635bff] text-white font-medium text-[14px] tracking-tight shadow-sm hover:bg-[#0a2540] transition-colors select-none active:scale-95"
              >
                <span>Yagye for platforms</span>
                <span className="inline-block translate-x-0.5">
                  <svg width="6" height="9" fill="none" viewBox="0 0 6 9">
                    <path d="M5.84766 4.13379L6.45898 4.75L5.84766 5.36621L1.24219 8.99902L0 7.7666L3.99316 4.74902L0 1.73242L1.24219 0.5L5.84766 4.13379Z" fill="currentColor"/>
                  </svg>
                </span>
              </a>
            </div>
          </div>

          {/* Right Column: Descriptive paragraph */}
          <div className="lg:col-span-5 pt-1">
            <p className="text-[15px] sm:text-[16px] text-[#425466] leading-[1.65] max-w-[460px] font-normal">
              Vertical SaaS platforms and marketplaces use Yagye to onboard sellers, hold buyer funds in escrow, split transaction revenue automatically, and disburse payouts across Mobile Money and bank rails.
            </p>
          </div>
        </div>
      </div>

      {/* ========================================================= */}
      {/* 1. EMBEDDED COMPONENTS INTERACTIVE SHOWCASE CARD          */}
      {/* ========================================================= */}
      <div className="px-6 sm:px-12 lg:px-16 pb-16 sm:pb-20">
        <div 
          className="relative w-full rounded-[22px] sm:rounded-[26px] overflow-hidden pt-8 sm:pt-12 px-4 sm:px-10 pb-6 shadow-sm border border-black/[0.06] flex flex-col items-center justify-center min-h-[560px] sm:min-h-[620px]"
          style={{
            background: 'linear-gradient(130deg, #9bb0fc 0%, #b8a9fc 16%, #fed9a8 45%, #fca468 72%, #f97316 100%)',
          }}
        >
          {/* Main Simulated Browser Window ("dashboard.zenflow.com") */}
          <div className="relative w-full max-w-[820px] bg-white rounded-[14px] shadow-2xl overflow-hidden border border-black/10 transition-transform duration-300">
            {/* Browser top chrome */}
            <div className="h-10 bg-[#f8f9fa] border-b border-zinc-200/80 px-4 flex items-center justify-between">
              {/* Traffic light dots */}
              <div className="flex items-center gap-1.5">
                <span className="w-2.5 h-2.5 rounded-full bg-[#ff5f56]" />
                <span className="w-2.5 h-2.5 rounded-full bg-[#ffbd2e]" />
                <span className="w-2.5 h-2.5 rounded-full bg-[#27c93f]" />
              </div>

              {/* URL address pill */}
              <div className="flex items-center gap-1.5 px-3.5 py-1 rounded-full bg-white border border-zinc-200/90 text-[11px] text-[#425466] shadow-2xs font-mono">
                <svg width="10" height="10" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2.5">
                  <rect x="3" y="11" width="18" height="11" rx="2" ry="2" />
                  <path d="M7 11V7a5 5 0 0 1 10 0v4" />
                </svg>
                <span>dashboard.zenflow.com</span>
              </div>

              <div className="w-10" />
            </div>

            {/* App Layout: Left Dark Burgundy Sidebar + White Content Panel */}
            <div className="flex min-h-[380px] sm:min-h-[420px]">
              {/* Left Dark Burgundy Sidebar */}
              <div className="w-36 sm:w-44 bg-[#320826] text-white p-4 shrink-0 flex flex-col justify-between">
                <div>
                  {/* Zenflow Logo */}
                  <div className="flex items-center gap-2 mb-6">
                    <div className="w-5 h-5 rounded-full bg-gradient-to-tr from-rose-500 to-pink-400 flex items-center justify-center text-[10px] text-white font-bold shadow-xs">
                      <svg width="12" height="12" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2.5">
                        <circle cx="12" cy="12" r="3" />
                        <path d="M12 2a4 4 0 0 0-4 4v1a4 4 0 0 0 8 0V6a4 4 0 0 0-4-4z" />
                        <path d="M12 18a4 4 0 0 0-4 4v-1a4 4 0 0 0 8 0v1a4 4 0 0 0-4-4z" />
                      </svg>
                    </div>
                    <span className="font-semibold text-[13.5px] tracking-tight text-white/95">Zenflow</span>
                  </div>

                  {/* Nav Links */}
                  <div className="space-y-1.5 text-[12px] font-medium">
                    <div className="px-2 py-1 text-white/60 hover:text-white transition-colors cursor-pointer">
                      Home
                    </div>
                    <div className="px-2 py-1 text-[#f43f5e] font-semibold cursor-pointer">
                      Payments &amp; Splits
                    </div>
                    <div className="px-2 py-1 text-white/60 hover:text-white transition-colors cursor-pointer">
                      Escrow Holds
                    </div>
                    <div className="px-2 py-1 text-white/60 hover:text-white transition-colors cursor-pointer">
                      Settings
                    </div>
                  </div>
                </div>
              </div>

              {/* Main App Content Panel */}
              <div className="flex-1 bg-[#ffffff] p-5 sm:p-6 space-y-4 overflow-hidden">
                {/* Greeting */}
                <h4 className="text-[13.5px] font-semibold text-[#0a2540]">
                  Hello, Daybreak Yoga
                </h4>

                {/* Onboarding Banner Component */}
                <div className={`p-3 rounded-lg border border-pink-200/90 bg-[#fff5f7] flex items-center justify-between gap-3 text-[11px] transition-all duration-300 ${
                  activeCallout === 'banner' ? 'ring-2 ring-[#ec4899] shadow-sm' : ''
                }`}>
                  <div className="flex items-center gap-2">
                    <span className="w-4 h-4 rounded bg-rose-100 text-rose-600 flex items-center justify-center font-bold text-[9px] shrink-0">
                      !
                    </span>
                    <div>
                      <span className="font-semibold text-zinc-900">Verification required </span>
                      <span className="text-zinc-600 block sm:inline">Complete your business verification to enable live payouts and split settlements.</span>
                    </div>
                  </div>
                  <button className="px-2.5 py-1 rounded bg-white border border-rose-200 text-rose-600 font-semibold hover:bg-rose-50 text-[10.5px] shrink-0 shadow-2xs">
                    Verify business
                  </button>
                </div>

                {/* 2-Column Summary Cards: Total Balance & Escrow / Split Summary */}
                <div className="grid grid-cols-2 gap-3">
                  {/* Balance / Payouts Card */}
                  <div className={`p-3 rounded-lg border border-zinc-200/90 bg-white space-y-2 transition-all duration-300 ${
                    activeCallout === 'payouts' ? 'ring-2 ring-[#635bff] shadow-sm' : ''
                  }`}>
                    <div className="text-[10px] text-zinc-500 font-medium">Available balance</div>
                    <div className="text-[18px] sm:text-[21px] font-bold text-[#0a2540] tabular-nums tracking-tight">
                      GH₵ 77,953.20
                    </div>
                    <div className="flex items-center justify-between pt-0.5 text-[10px]">
                      <span className="text-zinc-500">Next scheduled settlement</span>
                      <span className="font-semibold text-rose-600">GH₵ 32,471.00</span>
                    </div>
                    <button className="w-full py-1 rounded bg-[#fff0f4] border border-rose-200/70 text-rose-600 text-[10.5px] font-semibold hover:bg-[#ffe4ec] transition-colors">
                      Pay out now
                    </button>
                  </div>

                  {/* Escrow Protection Card */}
                  <div className={`p-3 rounded-lg border border-zinc-200/90 bg-white space-y-1.5 transition-all duration-300 ${
                    activeCallout === 'capital' ? 'ring-2 ring-[#635bff] shadow-sm' : ''
                  }`}>
                    <div className="text-[10px] text-zinc-500">7-day auto-release window</div>
                    <div className="text-[11.5px] font-bold text-[#0a2540] leading-snug">
                      GH₵ 14,820.00 protected in active Escrow holds
                    </div>
                    <div className="text-[9.5px] text-zinc-500 leading-tight">
                      Funds release automatically to your balance once buyers confirm receipt.
                    </div>
                    <button className="w-full py-1 rounded bg-zinc-50 border border-zinc-200 text-zinc-700 text-[10.5px] font-semibold hover:bg-zinc-100 transition-colors">
                      Manage escrow holds
                    </button>
                  </div>
                </div>

                {/* Payments Table */}
                <div className={`pt-1 border-t border-zinc-100 transition-all duration-300 ${
                  activeCallout === 'payments' ? 'ring-2 ring-[#635bff] p-2 rounded-lg' : ''
                }`}>
                  <div className="text-[11.5px] font-bold text-[#0a2540] mb-2">Recent Payments &amp; Splits</div>
                  <div className="overflow-x-auto">
                    <table className="w-full text-left text-[10.5px]">
                      <thead>
                        <tr className="text-zinc-400 border-b border-zinc-100 font-normal">
                          <th className="pb-1.5 font-normal">Amount (GHS)</th>
                          <th className="pb-1.5 font-normal">Status</th>
                          <th className="pb-1.5 font-normal">Payment Method</th>
                          <th className="pb-1.5 font-normal">Distribution</th>
                        </tr>
                      </thead>
                      <tbody className="divide-y divide-zinc-100 text-zinc-700">
                        <tr>
                          <td className="py-2 font-semibold text-[#0a2540]">519.89</td>
                          <td className="py-2">
                            <span className="px-2 py-0.5 rounded-full bg-emerald-50 text-emerald-700 font-semibold text-[9px] border border-emerald-200/60">
                              Succeeded
                            </span>
                          </td>
                          <td className="py-2 text-zinc-600 font-mono text-[10px]">MTN MoMo •• 8910</td>
                          <td className="py-2 text-zinc-600">Split (70% / 20% / 10%)</td>
                        </tr>
                        <tr>
                          <td className="py-2 font-semibold text-[#0a2540]">519.89</td>
                          <td className="py-2">
                            <span className="px-2 py-0.5 rounded-full bg-amber-50 text-amber-700 font-semibold text-[9px] border border-amber-200">
                              In Escrow
                            </span>
                          </td>
                          <td className="py-2 text-zinc-600 font-mono text-[10px]">Visa •••• 4010</td>
                          <td className="py-2 text-zinc-600">Awaiting buyer receipt</td>
                        </tr>
                        <tr>
                          <td className="py-2 font-semibold text-[#0a2540]">9,499.00</td>
                          <td className="py-2">
                            <span className="px-2 py-0.5 rounded-full bg-emerald-50 text-emerald-700 font-semibold text-[9px] border border-emerald-200/60">
                              Settled
                            </span>
                          </td>
                          <td className="py-2 text-zinc-600">Telecel Cash</td>
                          <td className="py-2 text-zinc-600">Annual membership</td>
                        </tr>
                      </tbody>
                    </table>
                  </div>
                </div>
              </div>
            </div>
          </div>

          {/* ========================================================= */}
          {/* 4 FLOATING CODE CALLOUT TOOLTIPS                          */}
          {/* ========================================================= */}

          {/* 1. Top-Right: Merchant verification */}
          <div 
            onMouseEnter={() => setActiveCallout('banner')}
            onMouseLeave={() => setActiveCallout(null)}
            className="absolute top-5 sm:top-7 right-3 sm:right-8 bg-white/95 backdrop-blur-md p-3.5 sm:p-4 rounded-[12px] shadow-xl border border-zinc-200/90 w-[320px] sm:w-[370px] transition-all hover:scale-102 cursor-pointer z-20"
          >
            <div className="font-semibold text-[12.5px] sm:text-[13px] text-[#0a2540]">Merchant onboarding</div>
            <p className="text-[11px] text-[#425466] leading-snug mt-0.5">
              Verify connected businesses and beneficial owners with guided compliance workflows.
            </p>
            <div className="mt-2.5 font-mono text-[9.5px] sm:text-[10px] bg-[#f8fafc] border border-zinc-200/80 px-2.5 py-1.5 rounded-[6px] shadow-2xs whitespace-nowrap overflow-x-hidden">
              <span className="text-[#32325d]">yagyePlatform</span>.<span className="text-[#635bff]">create</span>(<span className="text-[#059669]">'onboarding-banner'</span>);
            </div>
          </div>

          {/* 2. Top-Left / Mid-Left: Payouts */}
          <div 
            onMouseEnter={() => setActiveCallout('payouts')}
            onMouseLeave={() => setActiveCallout(null)}
            className="absolute top-28 sm:top-36 left-3 sm:left-6 bg-white/95 backdrop-blur-md p-3.5 sm:p-4 rounded-[12px] shadow-xl border border-zinc-200/90 w-[290px] sm:w-[325px] transition-all hover:scale-102 cursor-pointer z-20"
          >
            <div className="font-semibold text-[12.5px] sm:text-[13px] text-[#0a2540]">Settlements &amp; Payouts</div>
            <p className="text-[11px] text-[#425466] leading-snug mt-0.5">
              Show real-time ledger balances and disburse funds to Mobile Money or bank accounts.
            </p>
            <div className="mt-2.5 font-mono text-[9.5px] sm:text-[10px] bg-[#f8fafc] border border-zinc-200/80 px-2.5 py-1.5 rounded-[6px] shadow-2xs whitespace-nowrap overflow-x-hidden">
              <span className="text-[#32325d]">yagyePlatform</span>.<span className="text-[#635bff]">create</span>(<span className="text-[#059669]">'payouts'</span>);
            </div>
          </div>

          {/* 3. Bottom-Left: Payments & Splits */}
          <div 
            onMouseEnter={() => setActiveCallout('payments')}
            onMouseLeave={() => setActiveCallout(null)}
            className="absolute bottom-5 sm:bottom-8 left-4 sm:left-8 bg-white/95 backdrop-blur-md p-3.5 sm:p-4 rounded-[12px] shadow-xl border border-zinc-200/90 w-[295px] sm:w-[335px] transition-all hover:scale-102 cursor-pointer z-20"
          >
            <div className="font-semibold text-[12.5px] sm:text-[13px] text-[#0a2540]">Payments &amp; Split Rules</div>
            <p className="text-[11px] text-[#425466] leading-snug mt-0.5">
              Display transactions with automated multi-party revenue splits, refunds, and dispute management.
            </p>
            <div className="mt-2.5 font-mono text-[9.5px] sm:text-[10px] bg-[#f8fafc] border border-zinc-200/80 px-2.5 py-1.5 rounded-[6px] shadow-2xs whitespace-nowrap overflow-x-hidden">
              <span className="text-[#32325d]">yagyePlatform</span>.<span className="text-[#635bff]">create</span>(<span className="text-[#059669]">'split-payments'</span>);
            </div>
          </div>

          {/* 4. Middle-Right: Escrow holds */}
          <div 
            onMouseEnter={() => setActiveCallout('capital')}
            onMouseLeave={() => setActiveCallout(null)}
            className="absolute bottom-20 sm:bottom-28 right-3 sm:right-8 bg-white/95 backdrop-blur-md p-3.5 sm:p-4 rounded-[12px] shadow-xl border border-zinc-200/90 w-[340px] sm:w-[415px] transition-all hover:scale-102 cursor-pointer z-20"
          >
            <div className="font-semibold text-[12.5px] sm:text-[13px] text-[#0a2540]">Escrow buyer protection</div>
            <p className="text-[11px] text-[#425466] leading-snug mt-0.5">
              Hold high-value payments safely until delivery is confirmed or auto-release timers complete.
            </p>
            <div className="mt-2.5 font-mono text-[9.5px] sm:text-[10px] bg-[#f8fafc] border border-zinc-200/80 px-2.5 py-1.5 rounded-[6px] shadow-2xs whitespace-nowrap overflow-x-hidden">
              <span className="text-[#32325d]">yagyePlatform</span>.<span className="text-[#635bff]">create</span>(<span className="text-[#059669]">'escrow-holds'</span>);
            </div>
          </div>

          {/* Bottom-right reload button */}
          <div className="absolute bottom-4 right-4 z-20">
            <button 
              onClick={() => {
                setActiveCallout(null);
              }}
              aria-label="Refresh preview"
              className="w-8.5 h-8.5 rounded-[8px] bg-white border border-zinc-200/90 text-zinc-600 hover:text-[#635bff] flex items-center justify-center transition-all shadow-sm active:scale-95 cursor-pointer"
            >
              <svg width="15" height="15" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2.3" strokeLinecap="round" strokeLinejoin="round">
                <path d="M21.5 2v6h-6M21.34 15.57a10 10 0 1 1-.57-8.38l5.67-5.67" />
              </svg>
            </button>
          </div>
        </div>
      </div>

      {/* ========================================================= */}
      {/* 2. THREE FEATURE COLUMNS                                  */}
      {/* ========================================================= */}
      <div className="px-6 sm:px-12 lg:px-16 pb-20 sm:pb-24">
        <div className="grid grid-cols-1 md:grid-cols-3 gap-10 lg:gap-14">
          {/* Col 1: Get to market faster */}
          <div className="flex flex-col items-start space-y-3.5">
            <div className="w-9 h-9 rounded-[8px] bg-white border border-[#635bff]/25 text-[#635bff] flex items-center justify-center shadow-2xs">
              <svg width="17" height="17" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round">
                <polygon points="5 4 15 12 5 20 5 4" />
                <line x1="19" y1="5" x2="19" y2="19" />
              </svg>
            </div>
            <p className="text-[14px] leading-[1.6]">
              <strong className="font-semibold text-[#0a2540]">Get to market faster. </strong>
              <span className="text-[#425466]">
                Launch customizable hosted checkouts, payment links, and escrow flows with drag-and-drop payment method ordering.
              </span>
            </p>
            <a
              href="/contact/sales"
              className="inline-flex items-center gap-1 text-[#635bff] font-medium text-[13.5px] hover:text-[#0a2540] transition-colors group pt-0.5"
            >
              <span>Read the guide</span>
              <span className="text-[12px] group-hover:translate-x-0.5 transition-transform">›</span>
            </a>
          </div>

          {/* Col 2: Automate marketplace splits */}
          <div className="flex flex-col items-start space-y-3.5">
            <div className="w-9 h-9 rounded-[8px] bg-white border border-[#635bff]/25 text-[#635bff] flex items-center justify-center shadow-2xs">
              <svg width="17" height="17" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round">
                <polyline points="23 6 13.5 15.5 8.5 10.5 1 18" />
                <polyline points="17 6 23 6 23 12" />
              </svg>
            </div>
            <p className="text-[14px] leading-[1.6]">
              <strong className="font-semibold text-[#0a2540]">Automate marketplace splits. </strong>
              <span className="text-[#425466]">
                Configure percentage or fixed-fee split rules that automatically distribute revenue across connected sellers and platform accounts.
              </span>
            </p>
            <a
              href="/contact/sales"
              className="inline-flex items-center gap-1 text-[#635bff] font-medium text-[13.5px] hover:text-[#0a2540] transition-colors group pt-0.5"
            >
              <span>Read the guide</span>
              <span className="text-[12px] group-hover:translate-x-0.5 transition-transform">›</span>
            </a>
          </div>

          {/* Col 3: Manage platform risk */}
          <div className="flex flex-col items-start space-y-3.5">
            <div className="w-9 h-9 rounded-[8px] bg-white border border-[#635bff]/25 text-[#635bff] flex items-center justify-center shadow-2xs">
              <svg width="17" height="17" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round">
                <path d="M12 22s8-4 8-10V5l-8-3-8 3v7c0 6 8 10 8 10z" />
              </svg>
            </div>
            <p className="text-[14px] leading-[1.6]">
              <strong className="font-semibold text-[#0a2540]">Manage platform risk. </strong>
              <span className="text-[#425466]">
                Stay ahead of regulations with built-in business verification, rolling reserves, real-time velocity checks, and compliance reporting.
              </span>
            </p>
            <a
              href="/contact/sales"
              className="inline-flex items-center gap-1 text-[#635bff] font-medium text-[13.5px] hover:text-[#0a2540] transition-colors group pt-0.5"
            >
              <span>Read the guide</span>
              <span className="text-[12px] group-hover:translate-x-0.5 transition-transform">›</span>
            </a>
          </div>
        </div>
      </div>

      {/* ========================================================= */}
      {/* 3. PLATFORM STORIES INTERACTIVE TAB CAROUSEL              */}
      {/* ========================================================= */}
      <div className="pt-8 border-t border-zinc-100">
        {/* Quote display */}
        <div className="px-6 sm:px-12 lg:px-16 pb-10">
          <div className="max-w-[880px] mx-auto text-center space-y-6">
            <blockquote className="font-stripe-heading text-[22px] sm:text-[28px] lg:text-[32px] text-[#425466] font-[450] leading-[1.38] tracking-[-0.025em] min-h-[96px] sm:min-h-[88px] flex items-center justify-center transition-all duration-300">
              {activeStoryIndex === 0 && (
                <span>“With Yagye’s split payouts and automated daily settlements, our wellness studios receive exact Mobile Money and bank payouts with zero manual spreadsheet reconciliation.”</span>
              )}
              {activeStoryIndex === 1 && (
                <span>“Yagye’s Escrow Checkout gave our field service customers the confidence to prepay large jobs, knowing funds only release once the service is completed.”</span>
              )}
              {activeStoryIndex === 2 && (
                <span>“By combining direct Mobile Money rails with intelligent multi-provider failover, Yagye lifted our recurring subscription approval rates across West and East Africa.”</span>
              )}
              {activeStoryIndex === 3 && (
                <span>“Yagye’s automated reconciliation and approval workflows turned a four-hour daily finance close into a five-minute review.”</span>
              )}
            </blockquote>

            <div className="space-y-3">
              <div className="text-[14px] sm:text-[14.5px]">
                {activeStoryIndex === 0 && (
                  <>
                    <strong className="font-semibold text-[#0a2540]">Kurtis Moyer</strong>
                    <span className="text-[#425466]">, Lead Product Manager of Payments, Mindbody</span>
                  </>
                )}
                {activeStoryIndex === 1 && (
                  <>
                    <strong className="font-semibold text-[#0a2540]">Sam Pillar</strong>
                    <span className="text-[#425466]">, CEO &amp; Co-founder, Jobber</span>
                  </>
                )}
                {activeStoryIndex === 2 && (
                  <>
                    <strong className="font-semibold text-[#0a2540]">Chris Best</strong>
                    <span className="text-[#425466]">, CEO &amp; Co-founder, Substack</span>
                  </>
                )}
                {activeStoryIndex === 3 && (
                  <>
                    <strong className="font-semibold text-[#0a2540]">Dax Dasilva</strong>
                    <span className="text-[#425466]">, Founder &amp; CEO, Lightspeed</span>
                  </>
                )}
              </div>

              <div>
                <a
                  href={`#story-${platformStories[activeStoryIndex].id}`}
                  className="inline-flex items-center gap-1 text-[#635bff] font-medium text-[14px] hover:text-[#0a2540] transition-colors group"
                >
                  <span>Read the story</span>
                  <span className="text-[13px] group-hover:translate-x-0.5 transition-transform">›</span>
                </a>
              </div>
            </div>
          </div>
        </div>

        {/* 4 Brand Logos Tab Bar */}
        <div className="w-full border-t border-zinc-200">
          <div className="grid grid-cols-2 md:grid-cols-4">
            {platformStories.map((story, idx) => {
              const isActive = activeStoryIndex === idx;
              return (
                <button
                  key={story.id}
                  onClick={() => setActiveStoryIndex(idx)}
                  className={`relative py-6 sm:py-8 px-4 flex items-center justify-center transition-all cursor-pointer group ${
                    isActive ? 'opacity-100' : 'opacity-40 hover:opacity-75'
                  }`}
                >
                  {/* Purple active top bar indicator */}
                  {isActive && (
                    <div className="absolute top-0 left-0 right-0 h-[2.5px] bg-[#635bff]" />
                  )}

                  {/* Brand Logo */}
                  <div className="flex items-center justify-center h-8">
                    {story.logo}
                  </div>
                </button>
              );
            })}
          </div>
        </div>
      </div>
    </section>
  );
};

export default YagyePlatforms;
