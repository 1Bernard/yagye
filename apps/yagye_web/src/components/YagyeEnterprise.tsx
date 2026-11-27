import React, { useState, useRef, useEffect } from 'react';
import { YagyeDandelionCanvas, TIME_OF_DAY_THEMES } from './YagyeDandelionCanvas';

export const YagyeEnterprise: React.FC = () => {
  const [timeOfDay, setTimeOfDay] = useState('dusk'); // Defaults to 'dusk' matching StripeEnterprise
  const [activeMetric, setActiveMetric] = useState(0);
  const [isMenuOpen, setIsMenuOpen] = useState(false);
  const menuRef = useRef<HTMLDivElement>(null);

  // Close menu on click outside
  useEffect(() => {
    const handleClickOutside = (e: MouseEvent) => {
      if (menuRef.current && !menuRef.current.contains(e.target as Node)) {
        setIsMenuOpen(false);
      }
    };
    document.addEventListener('mousedown', handleClickOutside);
    return () => document.removeEventListener('mousedown', handleClickOutside);
  }, []);

  const timeOptions = [
    {
      id: 'pre-dawn',
      name: 'Pre-dawn',
      icon: (
        <svg width="15" height="15" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round">
          <path d="M3 17h18M6 13a6 6 0 0 1 12 0M12 4v3M4.93 7.93l2.12 2.12M19.07 7.93l-2.12 2.12" />
        </svg>
      )
    },
    {
      id: 'sunrise',
      name: 'Sunrise',
      icon: (
        <svg width="15" height="15" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round">
          <path d="M12 2v4M4.93 6.93l2.83 2.83M19.07 6.93l-2.83 2.83M2 14h4M18 14h4M4 18h16M8 14a4 4 0 0 1 8 0" />
        </svg>
      )
    },
    {
      id: 'daytime',
      name: 'Daytime',
      icon: (
        <svg width="15" height="15" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round">
          <circle cx="12" cy="12" r="4" />
          <path d="M12 2v2M12 20v2M4.93 4.93l1.41 1.41M17.66 17.66l1.41 1.41M2 12h2M20 12h2M6.34 17.66l-1.41 1.41M19.07 4.93l-1.41 1.41" />
        </svg>
      )
    },
    {
      id: 'dusk',
      name: 'Dusk',
      icon: (
        <svg width="15" height="15" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round">
          <path d="M12 8a5 5 0 0 1 5 5M7 13a5 5 0 0 1 5-5M3 17h18M12 3v3M6.34 6.34l2.12 2.12M17.66 6.34l-2.12 2.12M2 13h3M19 13h3" />
        </svg>
      )
    },
    {
      id: 'sunset',
      name: 'Sunset',
      icon: (
        <svg width="15" height="15" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round">
          <path d="M12 10v4M4.93 12.93l2.83-2.83M19.07 12.93l-2.83-2.83M2 16h4M18 16h4M4 20h16M8 16a4 4 0 0 1 8 0" />
        </svg>
      )
    },
    {
      id: 'night',
      name: 'Night',
      icon: (
        <svg width="15" height="15" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round">
          <path d="M21 12.79A9 9 0 1 1 11.21 3 7 7 0 0 0 21 12.79z" />
        </svg>
      )
    },
  ];

  const currentTheme = TIME_OF_DAY_THEMES[timeOfDay] || TIME_OF_DAY_THEMES.dusk;
  const isDark = currentTheme.isDark || timeOfDay === 'night';
  const currentOption = timeOptions.find((opt) => opt.id === timeOfDay) || timeOptions[3];

  const metrics = [
    {
      stat: '15+',
      lines: ['Mobile Money, card & bank', 'payment rails unified'],
    },
    {
      stat: '100%',
      lines: ['double-entry ledger precision', 'for every transaction'],
    },
    {
      stat: '99.999%',
      lines: ['uptime with intelligent', 'multi-PSP failover'],
    },
    {
      stat: '<200ms',
      lines: ['real-time routing & fraud', 'decision latency'],
    },
  ];

  const caseStudies = [
    {
      id: 'hertz',
      company: 'Hertz',
      logo: (
        <div className="w-8 h-8 rounded-[6px] bg-[#ffd100] flex items-center justify-center text-black font-black text-[20px] leading-none shrink-0 shadow-xs">
          H
        </div>
      ),
      headline: 'Hertz unifies Mobile Money and card acceptance across regional branches with Yagye.',
      image: '/assets/stripe/hertz_intersection.jpg',
      stat1: '11',
      stat1Label: 'markets supported',
      stat2: '100%',
      stat2Label: 'automated daily reconciliation',
      productsUsed: 'Payments, Smart Routing, Automated Settlement and Reconciliation',
      readUrl: '#hertz-story',
    },
    {
      id: 'urbn',
      company: 'URBN',
      logo: (
        <div className="w-8 h-8 rounded-[6px] bg-black flex items-center justify-center text-white font-extrabold text-[10px] tracking-tight leading-none shrink-0 shadow-xs">
          URBN
        </div>
      ),
      headline: 'URBN increases checkout conversion with automated provider failover on Yagye.',
      image: null,
      stat1: '+4.8%',
      stat1Label: 'authorization rate uplift',
      stat2: '3 brands',
      stat2Label: 'unified on a single settlement ledger',
      productsUsed: 'Hosted Checkout, Smart Routing, Split Payouts, Analytics',
      readUrl: '#urbn-story',
    },
    {
      id: 'instacart',
      company: 'Instacart',
      logo: (
        <div className="w-8 h-8 rounded-[6px] bg-white border border-zinc-200/80 flex items-center justify-center shrink-0 shadow-xs">
          <svg width="20" height="20" viewBox="0 0 24 24" fill="none">
            <path d="M7 6c1.5-2 3-3 5-3s3.5 1 5 3M12 3v3" stroke="#22c55e" strokeWidth="2" strokeLinecap="round"/>
            <path d="M12 7L6 14c-1 1.5 0 3.5 1.5 4.5l3.5 2.5c.6.4 1.4.4 2 0l3.5-2.5c1.5-1 2.5-3 1.5-4.5L12 7z" fill="#f97316"/>
          </svg>
        </div>
      ),
      headline: 'Instacart automates multi-party merchant and courier payouts with Yagye.',
      image: null,
      stat1: '99.999%',
      stat1Label: 'uptime during peak order volume',
      stat2: 'Instant',
      stat2Label: 'split disbursements to sellers & couriers',
      productsUsed: 'Split Payouts, Escrow Checkout, Instant Payouts, Risk Protection',
      readUrl: '#instacart-story',
    },
    {
      id: 'lemonde',
      company: 'Le Monde',
      logo: (
        <div className="w-8 h-8 rounded-[6px] bg-black flex items-center justify-center text-white font-serif font-black text-[17px] leading-none shrink-0 shadow-xs">
          M
        </div>
      ),
      headline: 'Le Monde scales digital subscriptions across local Mobile Money and card rails with Yagye.',
      image: null,
      stat1: '+34%',
      stat1Label: 'regional subscriber growth',
      stat2: '11',
      stat2Label: 'local currencies settled seamlessly',
      productsUsed: 'Payment Links, Invoicing, Hosted Checkout, Enterprise SSO',
      readUrl: '#lemonde-story',
    },
  ];

  const [activeStory, setActiveStory] = useState(0); // Hertz open by default

  return (
    <section id="enterprises" className="relative w-full select-none">
      {/* ========================================================= */}
      {/* 1. FULL-BLEED STATS & DANDELION SECTION: TOUCHES BOTH      */}
      {/*    SCREEN WIDTH ENDS FROM EDGE TO EDGE                    */}
      {/* ========================================================= */}
      <div 
        className={`w-full relative overflow-hidden transition-all duration-700 ease-out border-b ${
          isDark ? 'border-white/[0.12]' : 'border-black/[0.08]'
        }`}
        style={{
          background: currentTheme.background,
        }}
      >
        <div className={`w-full max-w-[1340px] mx-auto border-l border-r transition-colors duration-500 ${
          isDark ? 'border-white/[0.12]' : 'border-[#0a2540]/[0.07]'
        }`}>
          {/* Title block */}
          <div className="pt-20 sm:pt-28 pb-14 sm:pb-20 px-6 sm:px-12 lg:px-16 text-center">
            <h2 className={`font-stripe-heading text-[38px] sm:text-[48px] lg:text-[54px] font-[500] tracking-[-0.035em] leading-[1.12] transition-colors duration-500 ${
              isDark ? 'text-white' : 'text-[#0a2540]'
            }`}>
              The backbone <br />
              of modern commerce
            </h2>
          </div>

          {/* Metrics Row with Dynamic Sliding Glowing Accent Line */}
          <div className={`relative w-full border-t transition-colors duration-500 ${
            isDark ? 'border-white/[0.12]' : 'border-black/[0.06]'
          }`}>
            {/* Luminous glow sliding directly above active/hovered metric */}
            <div 
              className="absolute -top-[1px] h-[2px] transition-all duration-500 ease-out pointer-events-none"
              style={{
                left: `${(activeMetric * 25) + 12.5}%`,
                transform: 'translateX(-50%)',
                width: 'min(240px, 80%)',
                background: isDark
                  ? 'linear-gradient(to right, transparent, #ffffff 42%, #ffffff 58%, transparent)'
                  : `linear-gradient(to right, transparent, ${currentTheme.colorTop} 35%, ${currentTheme.colorTop} 65%, transparent)`,
                boxShadow: isDark
                  ? '0 0 14px rgba(255, 255, 255, 0.95), 0 0 28px rgba(130, 133, 245, 0.7)'
                  : `0 0 16px ${currentTheme.colorTop}88`,
              }}
            />

            <div className="px-6 sm:px-12 lg:px-16 pt-10 pb-8 sm:pt-14 sm:pb-10">
              <div className="grid grid-cols-2 lg:grid-cols-4 gap-8 lg:gap-10 text-center">
                {metrics.map((m, idx) => {
                  const isActive = idx === activeMetric;
                  return (
                    <div 
                      key={idx} 
                      onClick={() => setActiveMetric(idx)}
                      onMouseEnter={() => setActiveMetric(idx)}
                      className="flex flex-col items-center cursor-pointer group transition-all duration-300"
                    >
                      <div className={`text-[36px] sm:text-[44px] lg:text-[48px] font-semibold tracking-tight tabular-nums leading-none transition-colors duration-300 ${
                        isDark 
                          ? isActive ? 'text-white drop-shadow-[0_0_12px_rgba(255,255,255,0.4)]' : 'text-[#6580b2] group-hover:text-white/80' 
                          : 'text-[#0a2540]'
                      }`}>
                        {m.stat}
                      </div>
                      <div className={`text-[13.5px] sm:text-[14px] leading-[1.35] mt-3.5 max-w-[210px] text-center font-normal transition-colors duration-300 ${
                        isDark 
                          ? isActive ? 'text-white/95' : 'text-[#6580b2] group-hover:text-white/70' 
                          : 'text-[#425466]'
                      }`}>
                        {m.lines.map((line, lIdx) => (
                          <div key={lIdx}>{line}</div>
                        ))}
                      </div>
                    </div>
                  );
                })}
              </div>
            </div>
          </div>

          {/* Interactive Dandelion Burst with Top-Border Divider & Night Mode Dial */}
          <div className={`relative w-full border-t transition-colors duration-500 flex flex-col items-center justify-end pb-0 ${
            isDark ? 'border-white/[0.12]' : 'border-black/[0.06]'
          }`}>
            {/* Top-Right Time-of-Day Control Icon & Floating Menu */}
            <div ref={menuRef} className="absolute top-3 right-6 sm:right-10 z-30">
              <button 
                onClick={() => setIsMenuOpen(!isMenuOpen)}
                aria-label="Toggle network time of day"
                className={`w-8 h-8 rounded-[8px] border flex items-center justify-center transition-all duration-300 active:scale-95 shadow-sm ${
                  isDark
                    ? 'bg-white/10 border-white/20 text-white/90 hover:bg-white/20 hover:border-white/40 shadow-lg'
                    : isMenuOpen 
                      ? 'border-[#635bff] text-[#635bff] shadow-md bg-white' 
                      : 'border-zinc-200/80 text-[#635bff] bg-white/90 hover:bg-white hover:border-zinc-300'
                }`}
              >
                {currentOption.icon}
              </button>

              {/* Floating Time-of-Day Menu */}
              {isMenuOpen && (
                <div className={`absolute right-0 top-10 mt-1 w-36 rounded-xl p-1.5 z-40 animate-in fade-in zoom-in-95 duration-150 backdrop-blur-xl border shadow-2xl ${
                  isDark
                    ? 'bg-[#141632]/95 border-white/20 text-white'
                    : 'bg-white/95 border-zinc-200/90 text-zinc-700'
                }`}>
                  <div className="space-y-0.5">
                    {timeOptions.map((opt) => {
                      const isActive = timeOfDay === opt.id;
                      return (
                        <button
                          key={opt.id}
                          onClick={() => {
                            setTimeOfDay(opt.id);
                            setIsMenuOpen(false);
                          }}
                          className={`w-full flex items-center gap-2.5 px-3 py-1.5 rounded-lg text-[12.5px] transition-colors text-left ${
                            isActive
                              ? isDark
                                ? 'bg-white/20 text-white font-medium'
                                : 'bg-sky-50 text-sky-600 font-medium'
                              : isDark
                                ? 'text-zinc-300 hover:bg-white/10 hover:text-white'
                                : 'text-[#425466] hover:bg-zinc-100/80 hover:text-[#0a2540]'
                          }`}
                        >
                          <span className={`w-4 h-4 flex items-center justify-center shrink-0 ${
                            isActive 
                              ? isDark ? 'text-white' : 'text-sky-600'
                              : isDark ? 'text-zinc-400' : 'text-zinc-500'
                          }`}>
                            {opt.icon}
                          </span>
                          <span>{opt.name}</span>
                        </button>
                      );
                    })}
                  </div>
                </div>
              )}
            </div>

            {/* High-Performance Interactive Dandelion Canvas with Sway Physics & Repulsion */}
            <div className="relative w-full max-w-[880px] h-[300px] sm:h-[350px] mx-auto flex items-end justify-center translate-y-1">
              <YagyeDandelionCanvas currentThemeKey={timeOfDay} />
            </div>
          </div>
        </div>
      </div>

      {/* ========================================================= */}
      {/* 2. PURE WHITE SECTION: "POWERING BUSINESSES OF ALL SIZES"  */}
      {/* ========================================================= */}
      <div className="w-full bg-white">
        <div className="w-full max-w-[1340px] mx-auto border-l border-r border-[#e6e8eb]">
          {/* Header */}
          <div className="pt-14 sm:pt-20 pb-12 sm:pb-14 px-6 sm:px-12 lg:px-16">
            <h2 className="font-stripe-heading text-[28px] sm:text-[36px] lg:text-[42px] leading-[1.2] tracking-[-0.03em] max-w-[840px]">
              <span className="font-semibold text-[#0a2540]">Powering businesses of all sizes. </span>
              <span className="font-normal text-[#425466]">
                Run your business on a reliable platform that adapts to your needs.
              </span>
            </h2>
          </div>

          {/* 2-Column Split: Enterprise Info & Button */}
          <div className="px-6 sm:px-12 lg:px-16 pb-12 border-t border-[#e6e8eb] pt-10 sm:pt-12">
            <div className="grid grid-cols-1 lg:grid-cols-12 gap-8 lg:gap-14 items-start">
              {/* Left Column: Heading & Button */}
              <div className="lg:col-span-6 space-y-6">
                <h3 className="text-[21px] sm:text-[25px] font-semibold text-[#0a2540] tracking-[-0.025em] leading-snug max-w-[440px]">
                  Transform your enterprise with agile financial infrastructure
                </h3>

                <div>
                  <a
                    href="/contact/sales"
                    className="inline-flex items-center justify-center gap-1.5 h-[38px] px-4.5 rounded-[8px] bg-[#635bff] text-white font-medium text-[14px] tracking-tight shadow-sm hover:bg-[#0a2540] transition-colors select-none active:scale-95"
                  >
                    <span>Yagye for enterprises</span>
                    <span className="inline-block translate-x-0.5">
                      <svg width="6" height="9" fill="none" viewBox="0 0 6 9">
                        <path d="M5.84766 4.13379L6.45898 4.75L5.84766 5.36621L1.24219 8.99902L0 7.7666L3.99316 4.74902L0 1.73242L1.24219 0.5L5.84766 4.13379Z" fill="currentColor"/>
                      </svg>
                    </span>
                  </a>
                </div>
              </div>

              {/* Right Column: Paragraph Description */}
              <div className="lg:col-span-6">
                <p className="text-[14.5px] sm:text-[15.5px] text-[#425466] leading-[1.65] max-w-[490px] font-normal">
                  Leading enterprises use Yagye to unify direct Mobile Money and card collections with multi-provider routing, automated daily reconciliation, and enterprise access controls.
                </p>
              </div>
            </div>

            {/* ========================================================= */}
            {/* AUTHENTIC ENTERPRISE CASE STUDY ACCORDION                 */}
            {/* ========================================================= */}
            <div className="mt-14 space-y-0">
              {caseStudies.map((study, idx) => {
                const isOpen = activeStory === idx;
                return (
                  <div 
                    key={study.id} 
                    className="border-b border-[#e6e8eb] first:border-t transition-colors duration-300"
                  >
                    {/* Header Row */}
                    <div 
                      onClick={() => setActiveStory(isOpen ? -1 : idx)}
                      className={`py-5 sm:py-6 flex items-center justify-between gap-4 cursor-pointer group select-none transition-colors ${
                        isOpen ? 'bg-transparent' : 'hover:bg-zinc-50/50'
                      }`}
                    >
                      <div className="flex items-center gap-4 sm:gap-5 min-w-0">
                        {study.logo}
                        <h4 className="text-[16px] sm:text-[18px] font-medium text-[#0a2540] tracking-tight truncate group-hover:text-[#635bff] transition-colors">
                          {study.headline}
                        </h4>
                      </div>

                      {isOpen ? (
                        <a
                          href={study.readUrl}
                          onClick={(e) => e.stopPropagation()}
                          className="inline-flex items-center gap-1.5 px-3.5 py-1.5 rounded-[8px] border border-zinc-200/90 text-[#635bff] text-[13.5px] font-medium bg-white hover:bg-zinc-50 transition-colors shadow-2xs shrink-0"
                        >
                          <span>Read the story</span>
                          <span className="text-[12px] translate-x-0.5">›</span>
                        </a>
                      ) : (
                        <div className="w-8 h-8 rounded-[6px] bg-[#f0f0ff] text-[#635bff] flex items-center justify-center shrink-0 group-hover:bg-[#635bff] group-hover:text-white transition-colors">
                          <svg width="14" height="14" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2.5" strokeLinecap="round">
                            <line x1="12" y1="5" x2="12" y2="19" />
                            <line x1="5" y1="12" x2="19" y2="12" />
                          </svg>
                        </div>
                      )}
                    </div>

                    {/* Expanded Content with Aerial Image & Stats Bar */}
                    {isOpen && (
                      <div className="pb-8 pt-2 animate-in fade-in duration-300">
                        {/* Aerial Photo with rounded corners */}
                        <div className="relative w-full aspect-[16/9] sm:max-h-[460px] rounded-[14px] sm:rounded-[18px] overflow-hidden border border-black/[0.06] shadow-sm bg-zinc-100">
                          <img 
                            src={study.image || '/assets/stripe/hertz_intersection.jpg'} 
                            alt={study.headline}
                            className="w-full h-full object-cover object-center"
                          />
                        </div>

                        {/* 3-Column Stats Footer Bar */}
                        <div className="mt-5 grid grid-cols-1 sm:grid-cols-3 gap-4 sm:gap-6 text-[13.5px] text-[#425466] border-t border-black/[0.04] pt-4">
                          <div>
                            <span className="font-bold text-[#0a2540] text-[14px] mr-1.5">{study.stat1}</span>
                            <span>{study.stat1Label}</span>
                          </div>
                          <div>
                            <span className="font-bold text-[#0a2540] text-[14px] mr-1.5">{study.stat2}</span>
                            <span>{study.stat2Label}</span>
                          </div>
                          <div>
                            <span className="font-bold text-[#0a2540] text-[14px] mr-1.5">Products used</span>
                            <span className="text-[#425466]">{study.productsUsed}</span>
                          </div>
                        </div>
                      </div>
                    )}
                  </div>
                );
              })}
            </div>
          </div>

          {/* ========================================================= */}
          {/* ENTERPRISE CONTROLS & DEDICATED CAPABILITIES              */}
          {/* ========================================================= */}
          <div className="px-6 sm:px-12 lg:px-16 pt-16 sm:pt-20 pb-20 sm:pb-24 border-t border-[#e6e8eb]">
            <h3 className="font-stripe-heading text-[22px] sm:text-[26px] font-[500] text-[#0a2540] tracking-[-0.025em] mb-10">
              Enterprise-grade controls built into every account
            </h3>

            <div className="grid grid-cols-1 md:grid-cols-3 gap-10 lg:gap-14">
              {/* Col 1: Visual Routing Builder */}
              <div className="flex flex-col items-start space-y-3.5">
                <div className="w-9 h-9 rounded-[8px] bg-[#f4f2ff] text-[#635bff] border border-[#635bff]/15 flex items-center justify-center shadow-xs">
                  <svg width="17" height="17" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round">
                    <rect x="3" y="3" width="7" height="7" rx="1.5" />
                    <rect x="14" y="3" width="7" height="7" rx="1.5" />
                    <rect x="14" y="14" width="7" height="7" rx="1.5" />
                    <rect x="3" y="14" width="7" height="7" rx="1.5" />
                  </svg>
                </div>
                <p className="text-[14px] leading-[1.6]">
                  <strong className="font-semibold text-[#0a2540]">Visual routing orchestration. </strong>
                  <span className="text-[#425466]">
                    Design custom routing rules across payment providers with conditional logic, traffic splits, and automatic fallback.
                  </span>
                </p>
                <a
                  href="#developers"
                  className="inline-flex items-center gap-1 text-[#635bff] font-medium text-[13.5px] hover:text-[#0a2540] transition-colors group pt-0.5"
                >
                  <span>Explore orchestration</span>
                  <span className="text-[12px] group-hover:translate-x-0.5 transition-transform">›</span>
                </a>
              </div>

              {/* Col 2: Financial Governance */}
              <div className="flex flex-col items-start space-y-3.5">
                <div className="w-9 h-9 rounded-[8px] bg-[#f4f2ff] text-[#635bff] border border-[#635bff]/15 flex items-center justify-center shadow-xs">
                  <svg width="17" height="17" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round">
                    <path d="M16 21v-2a4 4 0 0 0-4-4H6a4 4 0 0 0-4 4v2" />
                    <circle cx="9" cy="7" r="4" />
                    <path d="M22 21v-2a4 4 0 0 0-3-3.87" />
                    <path d="M16 3.13a4 4 0 0 1 0 7.75" />
                  </svg>
                </div>
                <p className="text-[14px] leading-[1.6]">
                  <strong className="font-semibold text-[#0a2540]">Multi-person approval workflows. </strong>
                  <span className="text-[#425466]">
                    Protect financial operations with role-based permissions, dual-approval controls, passkey authentication, and Enterprise SSO.
                  </span>
                </p>
                <a
                  href="/contact/sales"
                  className="inline-flex items-center gap-1 text-[#635bff] font-medium text-[13.5px] hover:text-[#0a2540] transition-colors group pt-0.5"
                >
                  <span>View security controls</span>
                  <span className="text-[12px] group-hover:translate-x-0.5 transition-transform">›</span>
                </a>
              </div>

              {/* Col 3: Automated Reconciliation */}
              <div className="flex flex-col items-start space-y-3.5">
                <div className="w-9 h-9 rounded-[8px] bg-[#f4f2ff] text-[#635bff] border border-[#635bff]/15 flex items-center justify-center shadow-xs">
                  <svg width="17" height="17" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round">
                    <path d="M21 11.5a8.38 8.38 0 0 1-.9 3.8 8.5 8.5 0 0 1-7.6 4.7 8.38 8.38 0 0 1-3.8-.9L3 21l1.9-5.7a8.38 8.38 0 0 1-.9-3.8 8.5 8.5 0 0 1 4.7-7.6 8.38 8.38 0 0 1 3.8-.9h.5a8.48 8.48 0 0 1 8 8v.5z" />
                    <path d="M9.09 9a3 3 0 0 1 5.83 1c0 2-3 3-3 3" />
                    <line x1="12" y1="17" x2="12.01" y2="17" />
                  </svg>
                </div>
                <p className="text-[14px] leading-[1.6]">
                  <strong className="font-semibold text-[#0a2540]">Automated reconciliation. </strong>
                  <span className="text-[#425466]">
                    Match every ledger entry against provider settlement statements automatically and resolve discrepancies in minutes.
                  </span>
                </p>
                <a
                  href="/contact/sales"
                  className="inline-flex items-center gap-1 text-[#635bff] font-medium text-[13.5px] hover:text-[#0a2540] transition-colors group pt-0.5"
                >
                  <span>Explore finance tools</span>
                  <span className="text-[12px] group-hover:translate-x-0.5 transition-transform">›</span>
                </a>
              </div>
            </div>
          </div>
        </div>
      </div>
    </section>
  );
};

export default YagyeEnterprise;
