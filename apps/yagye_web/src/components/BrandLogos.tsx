export const YagyeLogo = ({ fill = "#0a2540", className = "" }: { fill?: string; className?: string }) => (
  <span
    style={{ color: fill }}
    className={`font-extrabold text-[23px] tracking-[-0.045em] leading-none select-none font-sans ${className}`}
  >
    yagye
  </span>
);

export const ShopifyLogo = ({ className = "h-8 w-auto" }: { className?: string }) => (
  <div className={`flex items-center gap-2 ${className}`}>
    <svg viewBox="0 0 109 124" className="h-7 w-auto" fill="none">
      <path d="M79.4 17.5c-.3-.2-.7-.2-.9 0-.2.2-4.4 3.7-4.4 3.7s-2.9-7.3-3.2-8.1c-.8-2.1-2.9-3.2-5-3.3-1.6-.1-3.2.7-4.1 2.1-.9 1.4-1.3 3.3-1.1 5.4.4 4.5 1.5 9.7 2.1 13.9-6.3 1.9-10.7 3.3-10.8 3.3-.8.2-1.3.9-1.2 1.7.9 7.4 6.2 55.4 6.2 55.4s-14.8-6.8-15.1-7c-.4-.2-.8-.2-1.1 0-.3.2-.5.5-.5.8l-1.9 28.5c-.1.8.4 1.5 1.2 1.8 1.5.5 15.6 5.5 25.1 8.8 9.5 3.3 26.6 9.3 28.2 9.9.5.2 1 .1 1.4-.2.4-.3.7-.8.7-1.3l8.7-98.3c.1-.8-.4-1.5-1.1-1.7-.5-.1-17.6-5.4-23.1-7.5zm-15.3 5.4c.1-1.5.7-3.6 2.1-4.7.9-.7 2-1 3-.9.9.1 1.7.6 2 1.5.4 1 2.3 8.3 3.3 12.3-3.6 1.1-7.1 2.2-10.4 3.2 0-3.9-.2-8.6 0-11.4z" fill="#95BF47"/>
      <path d="M78.5 17.5c-.3-.2-.7-.2-.9 0-.2.2-4.4 3.7-4.4 3.7s-2.9-7.3-3.2-8.1c-.8-2.1-2.9-3.2-5-3.3-1.6-.1-3.2.7-4.1 2.1-.9 1.4-1.3 3.3-1.1 5.4.4 4.5 1.5 9.7 2.1 13.9-6.3 1.9-10.7 3.3-10.8 3.3-.8.2-1.3.9-1.2 1.7.9 7.4 6.2 55.4 6.2 55.4l28.1-15.3 8.7-57c.1-.8-.4-1.5-1.1-1.7-.5-.1-17.6-5.4-23.1-7.5zm-14.4 5.4c.1-1.5.7-3.6 2.1-4.7.9-.7 2-1 3-.9.9.1 1.7.6 2 1.5.4 1 2.3 8.3 3.3 12.3-3.6 1.1-7.1 2.2-10.4 3.2 0-3.9-.2-8.6 0-11.4z" fill="#5E8E3E"/>
      <path d="M57.6 38.6c.4 4.5 1.5 9.7 2.1 13.9l-8.9 2.8s-3.7-27.1-3.7-27.4c.1.2 4.2 8.7 10.5 10.7z" fill="#fff" opacity=".3"/>
      <path d="M60.2 60.1l-6.8 2.1s-1.8-13.3-2.6-19.6l7.8-2.4c.5 4.3 1.2 12.8 1.6 19.9z" fill="#fff" opacity=".2"/>
    </svg>
    <span className="font-bold text-xl tracking-tight text-[#0a2540] font-sans">shopify</span>
  </div>
);

export const MindbodyLogo = ({ className = "h-6 w-auto" }: { className?: string }) => (
  <div className={`flex items-center gap-2 ${className}`}>
    <span className="font-bold text-xl tracking-tight text-[#0a2540]">mindbody</span>
  </div>
);

export const MetLifeLogo = ({ className = "h-6 w-auto" }: { className?: string }) => (
  <div className={`flex items-center gap-2 ${className}`}>
    <div className="flex h-5 w-5 items-center justify-center relative">
      <div className="w-2.5 h-4 bg-[#007ABC] rounded-l-sm transform -skew-x-12" />
      <div className="w-2.5 h-4 bg-[#A4D233] rounded-r-sm transform skew-x-12 -ml-0.5" />
    </div>
    <span className="font-bold text-xl tracking-tight text-[#0a2540]">MetLife</span>
  </div>
);

export const RampLogo = ({ className = "h-6 w-auto" }: { className?: string }) => (
  <div className={`flex items-center gap-1.5 ${className}`}>
    <span className="font-bold text-xl tracking-tight text-[#0a2540]">ramp</span>
    <svg className="w-4 h-4 fill-current text-[#0a2540]" viewBox="0 0 24 24">
      <path d="M5 19L19 5M19 5H9M19 5V15" stroke="currentColor" strokeWidth="3" strokeLinecap="round" strokeLinejoin="round"/>
    </svg>
  </div>
);

export const MarriottLogo = ({ className = "h-7 w-auto" }: { className?: string }) => (
  <div className={`flex flex-col items-center justify-center ${className}`}>
    <svg viewBox="0 0 60 40" className="h-6 w-auto fill-[#B91C1C]">
      <path d="M30 5 C20 5 16 14 16 24 C16 34 22 36 26 36 C28 36 29 34 30 31 C31 34 32 36 34 36 C38 36 44 34 44 24 C44 14 40 5 30 5 Z M26 28 C24 28 22 24 22 18 C22 13 25 10 27 10 C29 10 30 12 30 15 L30 24 C30 27 28 28 26 28 Z M34 28 C32 28 30 27 30 24 L30 15 C30 12 31 10 33 10 C35 10 38 13 38 18 C38 24 36 28 34 28 Z" />
    </svg>
    <span className="text-[7px] font-black uppercase tracking-widest text-[#B91C1C] -mt-1">MARRIOTT</span>
  </div>
);

export const FigmaLogo = ({ className = "h-6 w-auto" }: { className?: string }) => (
  <div className={`flex items-center gap-1.5 ${className}`}>
    <span className="font-semibold text-xl tracking-tight text-[#0a2540]">Figma</span>
  </div>
);

export const WooLogo = ({ className = "h-7 w-auto" }: { className?: string }) => (
  <div className={`flex items-center gap-1.5 ${className}`}>
    <div className="bg-[#7F54B3] text-white font-extrabold text-xs px-2 py-0.5 rounded-full flex items-center justify-center">
      woo
    </div>
  </div>
);
