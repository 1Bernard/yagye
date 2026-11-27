import React, { useState } from 'react';

export const YagyeNews: React.FC = () => {
  const [activeStory, setActiveStory] = useState(0);

  const stories = [
    {
      id: 0,
      title: 'Annual letter 2026',
      boldPrefix: 'Unifying Mobile Money, card acceptance, and multi-PSP orchestration. ',
      description:
        'Our annual letter explores the trends defining African digital commerce – including instant mobile money settlement, automated multi-party split payouts, escrow buyer protection, and intelligent routing.',
      buttonText: 'Read the letter',
      buttonUrl: '#annual-letter',
    },
    {
      id: 1,
      title: 'Automated Reconciliation',
      boldPrefix: 'Yagye eliminates manual month-end close for high-volume merchants. ',
      description:
        'Discover how enterprises use Yagye’s automated reconciliation and double-entry ledger to match every mobile money and card settlement down to the last pesewa.',
      buttonText: 'Explore finance tools',
      buttonUrl: '#milestone',
    },
    {
      id: 2,
      title: 'Escrow & Split Payouts',
      boldPrefix: 'Built-in Escrow Checkout and Split Payouts for digital marketplaces. ',
      description:
        'Protect buyers on high-value purchases with automated escrow holds while distributing proceeds across multiple sellers and couriers in a single API call.',
      buttonText: 'View release notes',
      buttonUrl: '#escrow-splits',
    },
    {
      id: 3,
      title: 'Smart Routing & Uptime',
      boldPrefix: 'How intelligent failover lifts checkout conversion across networks. ',
      description:
        'A look at how real-time provider health monitoring and automated status recovery keep checkout conversion high even during telecom and bank maintenance windows.',
      buttonText: 'Read the guide',
      buttonUrl: '#interview',
    },
  ];

  const handlePrev = () => {
    setActiveStory((prev) => (prev === 0 ? stories.length - 1 : prev - 1));
  };

  const handleNext = () => {
    setActiveStory((prev) => (prev === stories.length - 1 ? 0 : prev + 1));
  };

  const currentStory = stories[activeStory];

  return (
    <section id="news" className="w-full bg-white text-[#0a2540] py-16 sm:py-24 px-6 sm:px-12 lg:px-16 selection:bg-[#635bff] selection:text-white">
      {/* ========================================================= */}
      {/* 1. WHAT'S HAPPENING / SEE THE LATEST FROM YAGYE          */}
      {/* ========================================================= */}
      <div>
        {/* Header with Navigation Controls */}
        <div className="flex items-start justify-between mb-8 sm:mb-10">
          <div>
            <h2 className="font-stripe-heading text-[28px] sm:text-[34px] font-semibold text-[#0a2540] tracking-tight leading-tight">
              What's happening
            </h2>
            <p className="font-stripe-heading text-[28px] sm:text-[34px] font-normal text-[#6b7c93] tracking-tight leading-tight">
              See the latest from Yagye.
            </p>
          </div>

          {/* Carousel Arrow Buttons */}
          <div className="flex items-center gap-2 pt-2">
            <button
              onClick={handlePrev}
              aria-label="Previous story"
              className="w-8 h-8 rounded-[8px] bg-[#f0f2ff] hover:bg-[#e4e7ff] text-[#635bff] flex items-center justify-center transition-colors cursor-pointer active:scale-95 shadow-xs"
            >
              <svg width="14" height="14" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2.5" strokeLinecap="round" strokeLinejoin="round">
                <path d="M15 18l-6-6 6-6" />
              </svg>
            </button>
            <button
              onClick={handleNext}
              aria-label="Next story"
              className="w-8 h-8 rounded-[8px] bg-[#f0f2ff] hover:bg-[#e4e7ff] text-[#635bff] flex items-center justify-center transition-colors cursor-pointer active:scale-95 shadow-xs"
            >
              <svg width="14" height="14" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2.5" strokeLinecap="round" strokeLinejoin="round">
                <path d="M9 18l6-6-6-6" />
              </svg>
            </button>
          </div>
        </div>

        {/* Carousel Visual Cards Row */}
        <div className="w-full flex items-stretch gap-3 overflow-hidden rounded-[16px] h-[280px] sm:h-[320px]">
          {/* Card 1: Annual letter 2026 (Hero Large Card) */}
          <div 
            onClick={() => setActiveStory(0)}
            className={`cursor-pointer transition-all duration-500 rounded-[16px] relative overflow-hidden flex flex-col justify-between p-6 sm:p-8 shrink-0 ${
              activeStory === 0 ? 'w-[56%] lg:w-[58%]' : 'w-[20%]'
            }`}
            style={{
              background: 'linear-gradient(135deg, #7c3aed 0%, #9333ea 30%, #a855f7 65%, #c084fc 100%)',
            }}
          >
            {/* Luminous dynamic silky wave ribbons overlay */}
            <div className="absolute inset-0 pointer-events-none opacity-50">
              <svg className="w-full h-full" viewBox="0 0 600 320" preserveAspectRatio="none">
                <defs>
                  <linearGradient id="silkGrad" x1="0%" y1="0%" x2="100%" y2="100%">
                    <stop offset="0%" stopColor="#ffffff" stopOpacity="0.45" />
                    <stop offset="50%" stopColor="#e9d5ff" stopOpacity="0.2" />
                    <stop offset="100%" stopColor="#7c3aed" stopOpacity="0" />
                  </linearGradient>
                </defs>
                {Array.from({ length: 30 }).map((_, i) => (
                  <path
                    key={i}
                    d={`M -40 ${20 + i * 11} C 200 ${90 + i * 9}, 360 ${20 + i * 12}, 640 ${120 + i * 7}`}
                    stroke="url(#silkGrad)"
                    strokeWidth="1.4"
                    fill="none"
                  />
                ))}
              </svg>
            </div>

            {/* Headline */}
            <div className="relative z-10 text-white font-stripe-heading">
              <div className="text-[28px] sm:text-[34px] font-light leading-none">
                Annual letter
              </div>
              <div className="text-[28px] sm:text-[34px] font-normal leading-tight mt-1">
                2026
              </div>
            </div>

            {/* Bottom Right: Angled Parallelogram Logo Glyph */}
            <div className="relative z-10 self-end">
              <div 
                className="w-7 h-5 sm:w-8 sm:h-6 bg-white rounded-[2px] shadow-sm"
                style={{
                  transform: 'skewX(-16deg)',
                }}
              />
            </div>
          </div>

          {/* Card 2: Retro Skyscraper with Glowing Globe */}
          <div 
            onClick={() => setActiveStory(1)}
            className={`cursor-pointer transition-all duration-500 rounded-[16px] relative overflow-hidden bg-[#574d3f] flex flex-col justify-end shrink-0 shadow-md ${
              activeStory === 1 ? 'w-[56%] lg:w-[58%]' : 'w-[18%] sm:w-[17%]'
            }`}
          >
            {/* Illustrated vintage art-deco building graphic */}
            <div className="absolute inset-0 flex flex-col items-center justify-between pt-6 pb-2 bg-gradient-to-b from-[#706452] via-[#524637] to-[#2c2317]">
              {/* Retro cloud wisps */}
              <div className="absolute top-3 left-2 w-16 h-4 bg-white/10 rounded-full blur-xs" />
              <div className="absolute top-8 right-2 w-20 h-5 bg-white/10 rounded-full blur-xs" />

              {/* Globe antenna with luminous text */}
              <div className="relative z-10 w-16 h-16 rounded-full bg-gradient-to-tr from-[#997b47] to-[#ffd700] border-2 border-amber-300 shadow-[0_0_20px_rgba(255,215,0,0.6)] flex items-center justify-center p-1.5 text-center mt-2">
                <span className="text-[8px] font-extrabold text-[#241a05] leading-none uppercase tracking-tighter">
                  100% RECONCILED
                </span>
              </div>

              {/* Skyscraper body with glowing yellow windows */}
              <div className="relative z-10 w-24 h-48 bg-[#3d3326] border-t-2 border-l-2 border-r-2 border-amber-600/70 rounded-t-md p-1.5 flex flex-col justify-around shadow-2xl">
                <div className="text-[7.5px] text-amber-300 font-mono text-center tracking-widest leading-none font-bold">
                  SETTLEMENT VOLUME
                </div>
                <div className="grid grid-cols-4 gap-1 px-1">
                  {Array.from({ length: 24 }).map((_, idx) => (
                    <div key={idx} className="w-2.5 h-3 bg-amber-200/90 rounded-[1px] shadow-[0_0_4px_rgba(254,240,138,0.5)]" />
                  ))}
                </div>
              </div>
            </div>
          </div>

          {/* Card 3: Aerial Ocean Waves */}
          <div 
            onClick={() => setActiveStory(2)}
            className={`cursor-pointer transition-all duration-500 rounded-[16px] relative overflow-hidden shrink-0 shadow-md ${
              activeStory === 2 ? 'w-[56%] lg:w-[58%]' : 'w-[10%] sm:w-[11%]'
            }`}
          >
            <div 
              className="absolute inset-0 bg-cover bg-center"
              style={{
                backgroundImage: 'url("https://images.unsplash.com/photo-1505118380757-91f5f5632de0?auto=format&fit=crop&w=600&q=80")',
              }}
            >
              <div className="absolute inset-0 bg-[#063339]/20 backdrop-contrast-125" />
            </div>
          </div>

          {/* Card 4: Speaker Portrait */}
          <div 
            onClick={() => setActiveStory(3)}
            className={`cursor-pointer transition-all duration-500 rounded-[16px] relative overflow-hidden bg-[#242b35] shrink-0 shadow-md ${
              activeStory === 3 ? 'w-[56%] lg:w-[58%]' : 'w-[6%] sm:w-[7%]'
            }`}
          >
            <div 
              className="absolute inset-0 bg-cover bg-center"
              style={{
                backgroundImage: 'url("https://images.unsplash.com/photo-1534528741775-53994a69daeb?auto=format&fit=crop&w=600&q=80")',
              }}
            >
              <div className="absolute inset-0 bg-gradient-to-t from-black/70 via-black/20 to-transparent" />
            </div>
          </div>

          {/* Card 5: Vertical Color Stripes */}
          <div className="w-[3%] sm:w-[4%] rounded-[16px] overflow-hidden flex shrink-0 shadow-md">
            <div className="w-1/2 h-full bg-[#1e40af]" />
            <div className="w-1/2 h-full bg-[#fbbf24]" />
          </div>
        </div>

        {/* Active Story Description & Button Row */}
        <div className="flex flex-col sm:flex-row sm:items-center justify-between gap-4 mt-6">
          <div className="max-w-[760px]">
            <p className="text-[14px] sm:text-[14.5px] leading-relaxed">
              <strong className="text-[#0a2540] font-semibold">{currentStory.boldPrefix}</strong>
              <span className="text-[#425466]">{currentStory.description}</span>
            </p>
          </div>

          <a
            href={currentStory.buttonUrl}
            className="inline-flex items-center justify-center h-[38px] px-4 rounded-[8px] border border-[#d8e0ea] text-[#635bff] hover:border-[#635bff] hover:bg-[#f6f9fc] font-medium text-[14px] tracking-tight whitespace-nowrap transition-colors self-start sm:self-center select-none active:scale-95"
          >
            <span>{currentStory.buttonText}</span>
            <span className="ml-1 text-xs">›</span>
          </a>
        </div>
      </div>

      {/* Horizontal Divider Line */}
      <div className="w-full border-t border-[#e6e8eb] my-14 sm:my-18" />

      {/* ========================================================= */}
      {/* 2. BOOK OF THE WEEK / ENTREPRENEURSHIP STARTS WITH IDEAS */}
      {/* ========================================================= */}
      <div>
        {/* Header with "The Library of Yagye" Seal */}
        <div className="flex items-start justify-between mb-8 sm:mb-10">
          <div>
            <h2 className="font-stripe-heading text-[28px] sm:text-[34px] font-semibold text-[#0a2540] tracking-tight leading-tight">
              Book of the week
            </h2>
            <p className="font-stripe-heading text-[28px] sm:text-[34px] font-normal text-[#6b7c93] tracking-tight leading-tight">
              Entrepreneurship starts with ideas.
            </p>
          </div>

          {/* "The Library of Yagye" Heraldic Seal */}
          <div className="w-[66px] h-[94px] rounded-[33px] border-2 border-[#5469d4] bg-white p-1 flex flex-col items-center justify-between py-1.5 shadow-sm shrink-0 select-none">
            {/* Heraldic filigree border inner ring */}
            <div className="w-full h-full border border-dashed border-[#5469d4]/60 rounded-[30px] p-1 flex flex-col items-center justify-between">
              {/* Stylized ornate heraldic monogram with engraved flourishes */}
              <div className="relative w-8 h-10 flex items-center justify-center mt-1">
                <svg viewBox="0 0 36 44" className="w-full h-full stroke-[#5469d4] fill-none" strokeWidth="1.6">
                  <path d="M8 8 C 14 4, 26 4, 30 12 C 34 20, 20 22, 14 26 C 6 30, 4 36, 12 40 C 20 44, 30 38, 32 30" strokeWidth="2.4" strokeLinecap="round" />
                  <path d="M12 12 Q 18 8 24 12" strokeWidth="1" strokeDasharray="1 1" />
                  <path d="M12 32 Q 18 36 24 32" strokeWidth="1" strokeDasharray="1 1" />
                  <circle cx="18" cy="20" r="1.5" fill="#5469d4" />
                </svg>
              </div>

              {/* Heraldic ribbon text bottom */}
              <div className="text-[6.5px] uppercase tracking-wider text-[#5469d4] font-serif font-bold text-center leading-tight mb-1">
                The Library<br />
                <span className="text-[5.5px] tracking-normal font-sans">of Yagye</span>
              </div>
            </div>
          </div>
        </div>

        {/* Book Feature Card */}
        <div className="w-full rounded-[20px] bg-[#fafbff] border border-[#e6e8eb] p-6 sm:p-10 flex flex-col md:flex-row gap-8 lg:gap-14 items-center md:items-start shadow-xs">
          {/* Left: Warm Sepia Canvas with 3D Book Cover */}
          <div className="w-full md:w-[360px] lg:w-[410px] h-[360px] sm:h-[430px] rounded-[14px] bg-[#71553d] flex items-center justify-center p-6 shadow-md shrink-0 relative overflow-hidden">
            {/* Realistic 3D Hardcover Book */}
            <div className="w-[210px] sm:w-[235px] h-[310px] sm:h-[355px] bg-[#1a1410] rounded-[6px] shadow-[0_20px_35px_rgba(0,0,0,0.55)] border-l-4 border-[#3d2d22] relative overflow-hidden flex flex-col justify-between p-4 text-white">
              {/* Historical hospital ward photography background */}
              <div 
                className="absolute inset-0 opacity-45 mix-blend-luminosity bg-cover bg-center"
                style={{
                  backgroundImage: 'url("https://images.unsplash.com/photo-1584515979956-d9f6e5d09982?auto=format&fit=crop&w=600&q=80")',
                }}
              />

              {/* Top Quote */}
              <div className="relative z-10 text-[6.5px] font-sans text-zinc-300 leading-tight border-b border-white/20 pb-1.5 text-center italic">
                "Road-trip, action reading... filled with ambitious characters; it is science writing at its most engrossing."
                <div className="text-[6px] font-bold mt-0.5 not-italic text-zinc-400">— Floyd Skloot, Newsday</div>
              </div>

              {/* Title Block */}
              <div className="relative z-10 text-center my-auto">
                <h4 className="font-serif font-black text-[34px] sm:text-[38px] tracking-tight leading-none text-white drop-shadow-md">
                  POLIO
                </h4>
                <div className="text-[10.5px] sm:text-[11.5px] font-serif font-bold text-amber-100 tracking-normal mt-1 leading-snug">
                  An American Story
                </div>
                <div className="text-[6.5px] text-zinc-300 font-sans tracking-tight mt-1 max-w-[170px] mx-auto leading-tight opacity-90">
                  The Crusade That Mobilized the Nation Against the 20th Century's Most Feared Disease
                </div>
              </div>

              {/* Author at bottom */}
              <div className="relative z-10 text-center pt-1.5 border-t border-white/20">
                <div className="font-serif font-bold text-[11px] text-white tracking-wide">
                  David M. Oshinsky
                </div>
              </div>
            </div>
          </div>

          {/* Right: Book Details & Text */}
          <div className="flex-1 flex flex-col justify-between h-full pt-1">
            <div>
              <h3 className="font-stripe-heading text-[22px] sm:text-[25px] font-semibold text-[#0a2540] mb-1 leading-snug">
                Polio: An American Story
              </h3>
              <p className="text-[16px] sm:text-[17px] text-[#6b7c93] font-normal mb-6">
                David M. Oshinsky
              </p>

              <p className="text-[14px] sm:text-[14.5px] leading-relaxed text-[#425466]">
                For much of the twentieth century, polio paralysed thousands of American children each summer and sent parents into a state of dread despite being, as Oshinsky reveals, a relatively uncommon disease. Oshinsky details how the National Foundation for Infantile Paralysis pioneered a new model for funding scientific breakthroughs, while the friction between competing research teams led by Jonas Salk and Albert Sabin accelerated the pace of discovery. The{' '}
                <a href="#book" className="text-[#0a2540] underline hover:text-[#635bff] font-medium transition-colors">
                  book
                </a>{' '}
                is a history of the financing, regulatory frameworks, and media operations that revolutionised fundraising and the perception of disease in America.
              </p>
            </div>

            {/* In-House Publications Footer Row */}
            <div className="mt-8 pt-6 border-t border-[#e6e8eb]">
              <div className="text-[11.5px] text-[#6b7c93] mb-3">
                For more ideas on economic progress and technological advancement, see our in-house publications:
              </div>

              <div className="flex flex-wrap items-center gap-3">
                {/* Yagye Press Badge */}
                <a
                  href="#press"
                  className="px-3.5 py-2 rounded-[8px] bg-white border border-[#d8e0ea] hover:border-[#635bff] hover:shadow-xs flex items-center gap-2.5 transition-all select-none cursor-pointer"
                >
                  <div className="w-5 h-5 rounded-[4px] bg-black text-white flex items-center justify-center font-bold text-[9.5px] leading-none">
                    B
                  </div>
                  <span className="text-[12.5px] font-medium text-[#0a2540]">Yagye Press</span>
                </a>

                {/* Works in Progress Badge */}
                <a
                  href="https://worksinprogress.co"
                  target="_blank"
                  rel="noopener noreferrer"
                  className="px-3.5 py-2 rounded-[8px] bg-white border border-[#d8e0ea] hover:border-[#635bff] hover:shadow-xs flex items-center gap-2.5 transition-all select-none cursor-pointer"
                >
                  <div className="w-5 h-5 rounded-full bg-[#f0f2ff] text-[#635bff] flex items-center justify-center">
                    <svg width="12" height="12" viewBox="0 0 24 24" fill="currentColor">
                      <path d="M12 2C6.48 2 2 6.48 2 12s4.48 10 10 10 10-4.48 10-10S17.52 2 12 2zm0 3c1.66 0 3 1.34 3 3s-1.34 3-3 3-3-1.34-3-3 1.34-3 3-3zm0 14.2c-2.5 0-4.71-1.28-6-3.22.03-1.99 4-3.08 6-3.08 1.99 0 5.97 1.09 6 3.08-1.29 1.94-3.5 3.22-6 3.22z"/>
                    </svg>
                  </div>
                  <span className="text-[12.5px] font-medium text-[#0a2540]">Works in Progress</span>
                </a>
              </div>
            </div>
          </div>
        </div>
      </div>
    </section>
  );
};

export default YagyeNews;
