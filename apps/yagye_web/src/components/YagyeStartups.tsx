import React, { useRef, useState, useEffect } from 'react';

export const YagyeStartups: React.FC = () => {
  const scrollRef = useRef<HTMLDivElement>(null);
  const [canScrollLeft, setCanScrollLeft] = useState(false);
  const [canScrollRight, setCanScrollRight] = useState(true);

  const checkScroll = () => {
    if (scrollRef.current) {
      const { scrollLeft, scrollWidth, clientWidth } = scrollRef.current;
      setCanScrollLeft(scrollLeft > 10);
      setCanScrollRight(scrollLeft < scrollWidth - clientWidth - 10);
    }
  };

  useEffect(() => {
    checkScroll();
    window.addEventListener('resize', checkScroll);
    return () => window.removeEventListener('resize', checkScroll);
  }, []);

  const handleScrollLeft = () => {
    if (scrollRef.current) {
      scrollRef.current.scrollBy({ left: -340, behavior: 'smooth' });
    }
  };

  const handleScrollRight = () => {
    if (scrollRef.current) {
      scrollRef.current.scrollBy({ left: 340, behavior: 'smooth' });
    }
  };

  const startupCards = [
    {
      id: 'lovable',
      name: 'Lovable',
      logo: (
        <div className="flex items-center gap-1.5 text-white font-semibold text-[14px] drop-shadow-md">
          <svg width="15" height="15" viewBox="0 0 24 24" fill="currentColor">
            <path d="M12 21.35l-1.45-1.32C5.4 15.36 2 12.28 2 8.5 2 5.42 4.42 3 7.5 3c1.74 0 3.41.81 4.5 2.09C13.09 3.81 14.76 3 16.5 3 19.58 3 22 5.42 22 8.5c0 3.78-3.4 6.86-8.55 11.54L12 21.35z"/>
          </svg>
          <span>Lovable</span>
        </div>
      ),
      type: 'image',
      image: '/assets/stripe/startup_heart.jpg',
      headline: 'Lovable launches in minutes with Yagye instant sandbox keys and guided checkout testing.',
      storyLink: '#lovable-story',
      storyText: "Read Lovable's story",
      storyArrow: '›',
    },
    {
      id: 'gamma',
      name: 'GAMMA',
      logo: (
        <div className="text-white font-black text-[15px] tracking-wider uppercase drop-shadow-md">
          GAMMA
        </div>
      ),
      type: 'image',
      image: '/assets/stripe/startup_girl.jpg',
      headline: 'Gamma completes business verification in 48 hours and scales across Ghana, Nigeria, and Kenya.',
      storyLink: '#gamma-story',
      storyText: "Read Gamma's story",
      storyArrow: '›',
    },
    {
      id: 'runway',
      name: 'runway',
      logo: (
        <div className="text-white font-bold text-[15px] tracking-tight lowercase drop-shadow-md">
          runway
        </div>
      ),
      type: 'river-logo',
      image: '/assets/stripe/startup_river.jpg',
      headline: 'Runway protects developer time with no-code payment links and customizable hosted checkouts.',
      storyLink: '#runway-story',
      storyText: "Read Runway's story",
      storyArrow: '›',
    },
    {
      id: 'supabase',
      name: 'supabase',
      logo: (
        <div className="flex items-center gap-1.5 text-white font-semibold text-[14px] drop-shadow-md">
          <svg width="15" height="15" viewBox="0 0 24 24" fill="currentColor">
            <path d="M12 2L3 13h8v9l9-11h-8z"/>
          </svg>
          <span>supabase</span>
        </div>
      ),
      type: 'grid-vector',
      headline: 'Supabase powers high-trust marketplace transactions with Yagye Escrow checkout.',
      storyLink: '#supabase-story',
      storyText: "Read Supabase's story",
      storyArrow: '→',
    },
  ];

  return (
    <section id="startups" className="relative w-full bg-white select-none border-b border-[#e6e8eb]">
      {/* 2-Column Header Section */}
      <div className="pt-16 sm:pt-22 pb-12 sm:pb-14 px-6 sm:px-12 lg:px-16">
        <div className="grid grid-cols-1 lg:grid-cols-12 gap-8 lg:gap-14 items-start">
          {/* Left Column: Heading and Button */}
          <div className="lg:col-span-7 space-y-6">
            <h2 className="font-stripe-heading text-[32px] sm:text-[40px] lg:text-[44px] font-[500] text-[#0a2540] tracking-[-0.035em] leading-[1.14] max-w-[540px]">
              Build a foundation for your startup that enables faster growth
            </h2>

            <div>
              <a
                href="/contact/sales"
                className="inline-flex items-center justify-center gap-1.5 h-[38px] px-4.5 rounded-[8px] bg-[#635bff] text-white font-medium text-[14px] tracking-tight shadow-sm hover:bg-[#0a2540] transition-colors select-none active:scale-95"
              >
                <span>Yagye for startups</span>
                <span className="inline-block translate-x-0.5">
                  <svg width="6" height="9" fill="none" viewBox="0 0 6 9">
                    <path d="M5.84766 4.13379L6.45898 4.75L5.84766 5.36621L1.24219 8.99902L0 7.7666L3.99316 4.74902L0 1.73242L1.24219 0.5L5.84766 4.13379Z" fill="currentColor"/>
                  </svg>
                </span>
              </a>
            </div>
          </div>

          {/* Right Column: Descriptive paragraph & carousel controls */}
          <div className="lg:col-span-5 flex flex-col justify-between h-full pt-1 space-y-8">
            <p className="text-[15px] sm:text-[16px] text-[#425466] leading-[1.65] max-w-[460px] font-normal">
              Go from instant sandbox API keys to live payments in 48 hours. Yagye helps ambitious startups accept Mobile Money and cards on easy-to-integrate financial infrastructure.
            </p>

            {/* Slider Navigation Buttons */}
            <div className="flex items-center justify-end gap-2.5 pt-2">
              <button
                onClick={handleScrollLeft}
                disabled={!canScrollLeft}
                aria-label="Previous startups"
                className={`w-9 h-9 rounded-[8px] border flex items-center justify-center transition-all ${
                  canScrollLeft
                    ? 'border-zinc-200/90 text-[#0a2540] hover:bg-zinc-50 active:scale-95 shadow-2xs'
                    : 'border-zinc-200/50 text-zinc-300 cursor-not-allowed bg-zinc-50/50'
                }`}
              >
                <svg width="15" height="15" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2.2" strokeLinecap="round" strokeLinejoin="round">
                  <path d="M19 12H5M12 19l-7-7 7-7" />
                </svg>
              </button>

              <button
                onClick={handleScrollRight}
                disabled={!canScrollRight}
                aria-label="Next startups"
                className={`w-9 h-9 rounded-[8px] flex items-center justify-center transition-all shadow-2xs ${
                  canScrollRight
                    ? 'bg-[#f0f0ff] text-[#635bff] hover:bg-[#635bff] hover:text-white active:scale-95'
                    : 'border border-zinc-200/50 text-zinc-300 cursor-not-allowed bg-zinc-50/50'
                }`}
              >
                <svg width="15" height="15" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2.2" strokeLinecap="round" strokeLinejoin="round">
                  <path d="M5 12h14M12 5l7 7-7 7" />
                </svg>
              </button>
            </div>
          </div>
        </div>
      </div>

      {/* Startup Showcase Carousel Cards */}
      <div className="px-6 sm:px-12 lg:px-16 pb-12 sm:pb-16">
        <div
          ref={scrollRef}
          onScroll={checkScroll}
          className="flex gap-5 sm:gap-6 overflow-x-auto scrollbar-none scroll-smooth pb-4 select-none -mx-2 px-2"
          style={{ scrollSnapType: 'x mandatory' }}
        >
          {startupCards.map((card) => (
            <div
              key={card.id}
              className="shrink-0 w-[255px] sm:w-[285px] flex flex-col group cursor-pointer"
              style={{ scrollSnapAlign: 'start' }}
            >
              {/* Card visual container */}
              <div className="relative w-full aspect-[3/4] rounded-[16px] sm:rounded-[20px] overflow-hidden shadow-sm hover:shadow-md transition-all duration-300 border border-black/[0.06] bg-zinc-900">
                {/* Card 1 & 2: Photographic / Illustrated art */}
                {card.type === 'image' && (
                  <img
                    src={card.image}
                    alt={card.name}
                    className="w-full h-full object-cover object-center group-hover:scale-103 transition-transform duration-700 ease-out"
                  />
                )}

                {/* Card 3: Rushing water rapids with bold white R logo overlay */}
                {card.type === 'river-logo' && (
                  <div className="relative w-full h-full overflow-hidden">
                    <img
                      src={card.image}
                      alt={card.name}
                      className="w-full h-full object-cover object-center group-hover:scale-103 transition-transform duration-700 ease-out brightness-95"
                    />
                    {/* Authentic White R Logo centered over water */}
                    <div className="absolute inset-0 flex items-center justify-center pointer-events-none">
                      <svg width="140" height="140" viewBox="0 0 100 100" fill="none" className="drop-shadow-lg">
                        <path
                          d="M32 26v48M32 26h18c11 0 18 6.5 18 15s-7 15-18 15H32M48 56l18 20"
                          stroke="#ffffff"
                          strokeWidth="12"
                          strokeLinecap="round"
                          strokeLinejoin="round"
                        />
                      </svg>
                    </div>
                  </div>
                )}

                {/* Card 4: Dark isometric grid with neon green ribbon & chat bubble */}
                {card.type === 'grid-vector' && (
                  <div className="relative w-full h-full bg-[#12161b] overflow-hidden flex flex-col justify-between p-6">
                    <div 
                      className="absolute inset-0 opacity-20 pointer-events-none"
                      style={{
                        backgroundImage: `linear-gradient(#ffffff 1px, transparent 1px), linear-gradient(90deg, #ffffff 1px, transparent 1px)`,
                        backgroundSize: '24px 24px',
                      }}
                    />

                    {/* Top-Right Speech Bubble with '...' and left pointer */}
                    <div className="relative z-10 flex items-center gap-1.5 self-center mt-6">
                      <div className="w-0 h-0 border-t-[5px] border-t-transparent border-b-[5px] border-b-transparent border-r-[7px] border-r-white/20" />
                      <div className="px-3 py-1.5 rounded-full bg-white/15 backdrop-blur-sm border border-white/10 flex items-center gap-1.5 shadow-sm">
                        <span className="w-1.5 h-1.5 rounded-full bg-white/70" />
                        <span className="w-1.5 h-1.5 rounded-full bg-white/70" />
                        <span className="w-1.5 h-1.5 rounded-full bg-white/70" />
                      </div>
                    </div>

                    {/* Emerald / Lime green folded 3D ribbon */}
                    <div className="relative z-10 self-end -mr-4 -mb-4 w-44 h-48 group-hover:scale-105 transition-transform duration-500">
                      <svg viewBox="0 0 160 180" fill="none" className="w-full h-full drop-shadow-2xl">
                        <defs>
                          <linearGradient id="greenRibbon1" x1="0%" y1="0%" x2="100%" y2="100%">
                            <stop offset="0%" stopColor="#34d399" />
                            <stop offset="100%" stopColor="#10b981" />
                          </linearGradient>
                          <linearGradient id="greenRibbon2" x1="0%" y1="100%" x2="100%" y2="0%">
                            <stop offset="0%" stopColor="#059669" />
                            <stop offset="100%" stopColor="#10b981" />
                          </linearGradient>
                        </defs>
                        <path
                          d="M85 20L135 70L85 120H35L85 70L35 20H85Z"
                          fill="url(#greenRibbon1)"
                        />
                        <path
                          d="M85 70V160L135 110V70H85Z"
                          fill="url(#greenRibbon2)"
                          opacity="0.9"
                        />
                      </svg>
                    </div>
                  </div>
                )}

                {/* Brand Logo inside card at bottom-left */}
                <div className="absolute bottom-4 left-4 z-20 pointer-events-none">
                  {card.logo}
                </div>
              </div>

              {/* Caption and Link underneath card */}
              <div className="pt-3.5 space-y-1.5">
                <p className="text-[13.5px] sm:text-[14px] text-[#0a2540] font-normal leading-[1.38]">
                  {card.headline}
                </p>
                <a
                  href={card.storyLink}
                  className="inline-flex items-center gap-1 text-[#635bff] font-medium text-[13px] hover:text-[#0a2540] transition-colors group-hover:underline"
                >
                  <span>{card.storyText}</span>
                  <span className="text-[12px]">{card.storyArrow}</span>
                </a>
              </div>
            </div>
          ))}
        </div>

        {/* ========================================================= */}
        {/* TWO PROGRAM PROMO BANNERS                                 */}
        {/* ========================================================= */}
        <div className="mt-12 sm:mt-16 grid grid-cols-1 md:grid-cols-2 gap-6 sm:gap-8">
          {/* Banner 1: Interactive Sandbox Simulator */}
          <div className="relative rounded-[16px] border border-zinc-200/90 bg-white overflow-hidden flex flex-col justify-between shadow-xs hover:shadow-md transition-shadow">
            <div className="p-6 sm:p-7 z-10 max-w-[62%] sm:max-w-[66%]">
              <p className="text-[14px] sm:text-[14.5px] leading-[1.6]">
                <strong className="font-semibold text-[#0a2540]">Interactive Sandbox Simulator. </strong>
                <span className="text-[#425466]">
                  Test every payment scenario – including successful charges, insufficient funds, timeouts, and webhook retries – before going live.
                </span>
              </p>
              <div className="mt-6">
                <a
                  href="/contact/sales"
                  className="inline-flex items-center gap-1 text-[#635bff] font-medium text-[13.5px] hover:text-[#0a2540] transition-colors group"
                >
                  <span>Get sandbox access</span>
                  <span className="text-[12px] group-hover:translate-x-0.5 transition-transform">›</span>
                </a>
              </div>
            </div>

            {/* Diagonal magenta/purple smooth gradient wash on right side */}
            <div 
              className="absolute inset-y-0 right-0 w-[42%] sm:w-[45%] pointer-events-none"
              style={{
                clipPath: 'polygon(35% 0%, 100% 0%, 100% 100%, 0% 100%)',
                background: 'linear-gradient(135deg, #7c3aed 0%, #c026d3 50%, #e11d48 100%)',
              }}
            />
          </div>

          {/* Banner 2: 48-Hour Live Onboarding */}
          <div className="relative rounded-[16px] border border-zinc-200/90 bg-white overflow-hidden flex flex-col justify-between shadow-xs hover:shadow-md transition-shadow">
            <div className="p-6 sm:p-7 z-10 max-w-[62%] sm:max-w-[66%]">
              <p className="text-[14px] sm:text-[14.5px] leading-[1.6]">
                <strong className="font-semibold text-[#0a2540]">48-hour live mode activation. </strong>
                <span className="text-[#425466]">
                  Complete digital business verification in the dashboard and start accepting live Mobile Money, card, and bank payments in two days.
                </span>
              </p>
              <div className="mt-6">
                <a
                  href="/contact/sales"
                  className="inline-flex items-center gap-1 text-[#635bff] font-medium text-[13.5px] hover:text-[#0a2540] transition-colors group"
                >
                  <span>Create your account</span>
                  <span className="text-[12px] group-hover:translate-x-0.5 transition-transform">›</span>
                </a>
              </div>
            </div>

            {/* Geometric origami orange & yellow folded polygon on right side */}
            <div className="absolute inset-y-0 right-0 w-[42%] sm:w-[45%] pointer-events-none overflow-hidden">
              <svg viewBox="0 0 200 160" fill="none" className="w-full h-full" preserveAspectRatio="none">
                {/* Yellow triangle */}
                <polygon points="30,160 120,0 200,0 200,160" fill="#facc15" />
                {/* Orange folded triangle */}
                <polygon points="80,160 150,0 200,0 200,160" fill="#f97316" />
                {/* Deep amber facet */}
                <polygon points="120,160 200,0 200,160" fill="#ea580c" />
              </svg>
            </div>
          </div>
        </div>
      </div>
    </section>
  );
};

export default YagyeStartups;
