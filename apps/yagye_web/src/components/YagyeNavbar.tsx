import { useState } from 'react';
import { YagyeLogo } from './BrandLogos';
import { ChevronDown, ChevronUp } from 'lucide-react';

export const YagyeNavbar = ({
  hideGetStarted = false,
  minimal = false,
}: {
  hideGetStarted?: boolean;
  minimal?: boolean;
}) => {
  const [activeDropdown, setActiveDropdown] = useState<string | null>(null);
  const signInUrl = import.meta.env.PUBLIC_PORTAL_URL
    ? `${import.meta.env.PUBLIC_PORTAL_URL}/users/sign_in`
    : 'http://localhost:3000/users/sign_in';

  return (
    <>
      <header className="relative z-50 bg-white border-b border-[#e6e8eb]">
        <div className="max-w-[1340px] mx-auto px-6 sm:px-10 lg:px-12">
          <div className="flex items-center justify-between h-[72px]">
            {/* Left: Yagye Logo */}
            <div className="flex items-center gap-9">
              <a href="/" className="flex items-center transition-opacity hover:opacity-85" aria-label="Yagye homepage">
                <YagyeLogo fill="#0a2540" />
              </a>

              {/* Navigation links */}
              {!minimal && (
                <nav className="hidden lg:flex items-center gap-7">
                  {/* Products */}
                  <button
                    type="button"
                    onClick={() => setActiveDropdown(activeDropdown === 'products' ? null : 'products')}
                    onMouseEnter={() => setActiveDropdown('products')}
                    className={`flex items-center gap-1 text-[14.5px] font-medium tracking-[-0.01em] transition-colors ${
                      activeDropdown === 'products' ? 'text-[#0a2540] font-semibold' : 'text-[#0a2540] hover:text-[#425466]'
                    }`}
                  >
                    <span>Products</span>
                    {activeDropdown === 'products' ? (
                      <ChevronUp className="w-3.5 h-3.5 text-[#0a2540]" />
                    ) : (
                      <ChevronDown className="w-3.5 h-3.5 text-[#6b7c93]" />
                    )}
                  </button>

                  {/* Solutions */}
                  <button
                    type="button"
                    onClick={() => setActiveDropdown(activeDropdown === 'solutions' ? null : 'solutions')}
                    onMouseEnter={() => setActiveDropdown('solutions')}
                    className={`flex items-center gap-1 text-[14.5px] font-medium tracking-[-0.01em] transition-colors ${
                      activeDropdown === 'solutions' ? 'text-[#0a2540] font-semibold' : 'text-[#0a2540] hover:text-[#425466]'
                    }`}
                  >
                    <span>Solutions</span>
                    {activeDropdown === 'solutions' ? (
                      <ChevronUp className="w-3.5 h-3.5 text-[#0a2540]" />
                    ) : (
                      <ChevronDown className="w-3.5 h-3.5 text-[#6b7c93]" />
                    )}
                  </button>

                  {/* Developers */}
                  <button
                    type="button"
                    onClick={() => setActiveDropdown(activeDropdown === 'developers' ? null : 'developers')}
                    onMouseEnter={() => setActiveDropdown('developers')}
                    className={`flex items-center gap-1 text-[14.5px] font-medium tracking-[-0.01em] transition-colors ${
                      activeDropdown === 'developers' ? 'text-[#0a2540] font-semibold' : 'text-[#0a2540] hover:text-[#425466]'
                    }`}
                  >
                    <span>Developers</span>
                    {activeDropdown === 'developers' ? (
                      <ChevronUp className="w-3.5 h-3.5 text-[#0a2540]" />
                    ) : (
                      <ChevronDown className="w-3.5 h-3.5 text-[#6b7c93]" />
                    )}
                  </button>

                  {/* Resources */}
                  <button
                    type="button"
                    onClick={() => setActiveDropdown(activeDropdown === 'resources' ? null : 'resources')}
                    onMouseEnter={() => setActiveDropdown('resources')}
                    className={`flex items-center gap-1 text-[14.5px] tracking-[-0.01em] transition-colors ${
                      activeDropdown === 'resources' ? 'text-[#0a2540] font-bold' : 'text-[#0a2540] font-medium hover:text-[#425466]'
                    }`}
                  >
                    <span>Resources</span>
                    {activeDropdown === 'resources' ? (
                      <ChevronUp className="w-3.5 h-3.5 text-[#0a2540] stroke-[2.5]" />
                    ) : (
                      <ChevronDown className="w-3.5 h-3.5 text-[#6b7c93]" />
                    )}
                  </button>

                  {/* Pricing */}
                  <a
                    href="#pricing"
                    className="text-[14.5px] font-medium tracking-[-0.01em] text-[#0a2540] hover:text-[#425466] transition-colors"
                  >
                    Pricing
                  </a>
                </nav>
              )}
            </div>

            {/* Right Action Buttons */}
            <div className="flex items-center gap-3">
              <a
                href={signInUrl}
                className="stripe-btn-outline inline-flex items-center justify-center h-[36px] px-4 rounded-full font-semibold text-[13.5px] tracking-[-0.01em] select-none"
              >
                Sign in
              </a>
              {!hideGetStarted && (
                <a
                  href="/contact/sales"
                  className="group stripe-btn-primary inline-flex items-center justify-center gap-1.5 h-[36px] px-4 rounded-full font-semibold text-[13.5px] tracking-[-0.01em] select-none"
                >
                  <span>Contact sales</span>
                  <span className="stripe-arrow">
                    <svg width="5" height="8" fill="none" viewBox="0 0 5 8">
                      <path d="M4.84766 3.63379L5.45898 4.25L4.84766 4.86621L1.24219 8.49902L0 7.2666L2.99316 4.24902L0 1.23242L1.24219 0L4.84766 3.63379Z" fill="currentColor"/>
                    </svg>
                  </span>
                </a>
              )}
            </div>
          </div>
        </div>

        {/* Mega Dropdown Menu - Resources */}
        {activeDropdown === 'resources' && (
          <div
            className="absolute top-full left-0 right-0 z-50 bg-white border-b border-[#e6e8eb] shadow-2xl transition-all duration-150"
            onMouseLeave={() => setActiveDropdown(null)}
          >
            <div className="max-w-[1340px] mx-auto px-6 sm:px-10 lg:px-12 py-10">
              <div className="grid grid-cols-2 md:grid-cols-4 gap-10">
                <div>
                  <h4 className="text-[13px] font-semibold text-[#0a2540] mb-5 tracking-[-0.01em]">Learn</h4>
                  <ul className="space-y-3 text-[14px]">
                    <li><a href="#news" className="text-[#635bff] hover:underline font-medium block tracking-[-0.01em]">Blog</a></li>
                    <li><a href="#enterprises" className="text-[#635bff] hover:underline font-medium block tracking-[-0.01em]">Customer stories</a></li>
                    <li><a href="#developers" className="text-[#635bff] hover:underline font-medium block tracking-[-0.01em]">Integration guides</a></li>
                  </ul>
                </div>

                <div>
                  <h4 className="text-[13px] font-semibold text-[#0a2540] mb-5 tracking-[-0.01em]">Support</h4>
                  <ul className="space-y-3 text-[14px]">
                    <li><a href="/contact/sales" className="text-[#635bff] hover:underline font-medium block tracking-[-0.01em]">Get support</a></li>
                    <li><a href="/contact/sales" className="text-[#635bff] hover:underline font-medium block tracking-[-0.01em]">Managed support plans</a></li>
                    <li><a href="/contact/sales" className="text-[#635bff] hover:underline font-medium block tracking-[-0.01em]">Implementation services</a></li>
                  </ul>
                </div>

                <div>
                  <h4 className="text-[13px] font-semibold text-[#0a2540] mb-5 tracking-[-0.01em]">Company</h4>
                  <ul className="space-y-3 text-[14px]">
                    <li><a href="#news" className="text-[#635bff] hover:underline font-medium block tracking-[-0.01em]">Product updates</a></li>
                    <li><a href="#news" className="text-[#635bff] hover:underline font-medium block tracking-[-0.01em]">Sessions annual conference</a></li>
                    <li><a href="#news" className="text-[#635bff] hover:underline font-medium block tracking-[-0.01em]">Careers</a></li>
                    <li><a href="#news" className="text-[#635bff] hover:underline font-medium block tracking-[-0.01em]">Newsroom</a></li>
                    <li><a href="#news" className="text-[#635bff] hover:underline font-medium block tracking-[-0.01em]">Yagye Press</a></li>
                  </ul>
                </div>

                <div>
                  <h4 className="text-[13px] font-semibold text-[#0a2540] mb-5 tracking-[-0.01em]">Contact</h4>
                  <ul className="space-y-3 text-[14px]">
                    <li><a href="/contact/sales" className="text-[#635bff] hover:underline font-medium block tracking-[-0.01em]">Contact sales</a></li>
                    <li><a href={signInUrl} className="text-[#635bff] hover:underline font-medium block tracking-[-0.01em]">Sign in to Dashboard</a></li>
                  </ul>
                </div>
              </div>
            </div>
          </div>
        )}

        {/* Products dropdown */}
        {activeDropdown === 'products' && (
          <div
            className="absolute top-full left-0 right-0 z-50 bg-white border-b border-[#e6e8eb] shadow-2xl transition-all duration-150"
            onMouseLeave={() => setActiveDropdown(null)}
          >
            <div className="max-w-[1340px] mx-auto px-6 sm:px-10 lg:px-12 py-10 grid grid-cols-2 md:grid-cols-4 gap-10">
              <div>
                <h4 className="text-[13px] font-semibold text-[#0a2540] mb-5 tracking-[-0.01em]">Payments &amp; Checkout</h4>
                <ul className="space-y-3 text-[14px]">
                  <li><a href="#solutions" className="text-[#635bff] hover:underline font-medium block tracking-[-0.01em]">Mobile Money &amp; Cards</a></li>
                  <li><a href="#solutions" className="text-[#635bff] hover:underline font-medium block tracking-[-0.01em]">Hosted Checkout</a></li>
                  <li><a href="#solutions" className="text-[#635bff] hover:underline font-medium block tracking-[-0.01em]">Payment Links &amp; Invoicing</a></li>
                  <li><a href="#solutions" className="text-[#635bff] hover:underline font-medium block tracking-[-0.01em]">Escrow Checkout</a></li>
                </ul>
              </div>
              <div>
                <h4 className="text-[13px] font-semibold text-[#0a2540] mb-5 tracking-[-0.01em]">Orchestration &amp; Payouts</h4>
                <ul className="space-y-3 text-[14px]">
                  <li><a href="#solutions" className="text-[#635bff] hover:underline font-medium block tracking-[-0.01em]">Smart Routing</a></li>
                  <li><a href="#solutions" className="text-[#635bff] hover:underline font-medium block tracking-[-0.01em]">Multi-PSP Failover</a></li>
                  <li><a href="#solutions" className="text-[#635bff] hover:underline font-medium block tracking-[-0.01em]">Split Payouts</a></li>
                  <li><a href="#solutions" className="text-[#635bff] hover:underline font-medium block tracking-[-0.01em]">Automated Settlements</a></li>
                </ul>
              </div>
              <div>
                <h4 className="text-[13px] font-semibold text-[#0a2540] mb-5 tracking-[-0.01em]">Financial Operations</h4>
                <ul className="space-y-3 text-[14px]">
                  <li><a href="#solutions" className="text-[#635bff] hover:underline font-medium block tracking-[-0.01em]">Automated Reconciliation</a></li>
                  <li><a href="#solutions" className="text-[#635bff] hover:underline font-medium block tracking-[-0.01em]">Real-Time Ledger</a></li>
                  <li><a href="#solutions" className="text-[#635bff] hover:underline font-medium block tracking-[-0.01em]">Refunds &amp; Disputes</a></li>
                  <li><a href="#solutions" className="text-[#635bff] hover:underline font-medium block tracking-[-0.01em]">Revenue Analytics</a></li>
                </ul>
              </div>
              <div>
                <h4 className="text-[13px] font-semibold text-[#0a2540] mb-5 tracking-[-0.01em]">Risk &amp; Security</h4>
                <ul className="space-y-3 text-[14px]">
                  <li><a href="#solutions" className="text-[#635bff] hover:underline font-medium block tracking-[-0.01em]">Fraud &amp; Velocity Protection</a></li>
                  <li><a href="#solutions" className="text-[#635bff] hover:underline font-medium block tracking-[-0.01em]">Business Verification</a></li>
                  <li><a href="#solutions" className="text-[#635bff] hover:underline font-medium block tracking-[-0.01em]">Team Approval Workflows</a></li>
                  <li><a href="#solutions" className="text-[#635bff] hover:underline font-medium block tracking-[-0.01em]">Passkeys &amp; Enterprise SSO</a></li>
                </ul>
              </div>
            </div>
          </div>
        )}

        {/* Solutions dropdown */}
        {activeDropdown === 'solutions' && (
          <div
            className="absolute top-full left-0 right-0 z-50 bg-white border-b border-[#e6e8eb] shadow-2xl transition-all duration-150"
            onMouseLeave={() => setActiveDropdown(null)}
          >
            <div className="max-w-[1340px] mx-auto px-6 sm:px-10 lg:px-12 py-10 grid grid-cols-2 md:grid-cols-4 gap-10">
              <div>
                <h4 className="text-[13px] font-semibold text-[#0a2540] mb-5 tracking-[-0.01em]">By Stage</h4>
                <ul className="space-y-3 text-[14px]">
                  <li><a href="#enterprises" className="text-[#635bff] hover:underline font-medium block tracking-[-0.01em]">Enterprises</a></li>
                  <li><a href="#startups" className="text-[#635bff] hover:underline font-medium block tracking-[-0.01em]">Startups</a></li>
                </ul>
              </div>
              <div>
                <h4 className="text-[13px] font-semibold text-[#0a2540] mb-5 tracking-[-0.01em]">By Business Model</h4>
                <ul className="space-y-3 text-[14px]">
                  <li><a href="#platforms" className="text-[#635bff] hover:underline font-medium block tracking-[-0.01em]">Platforms &amp; Marketplaces</a></li>
                  <li><a href="#solutions" className="text-[#635bff] hover:underline font-medium block tracking-[-0.01em]">E-commerce &amp; Retail</a></li>
                  <li><a href="#solutions" className="text-[#635bff] hover:underline font-medium block tracking-[-0.01em]">SaaS &amp; Subscriptions</a></li>
                </ul>
              </div>
            </div>
          </div>
        )}

        {/* Developers dropdown */}
        {activeDropdown === 'developers' && (
          <div
            className="absolute top-full left-0 right-0 z-50 bg-white border-b border-[#e6e8eb] shadow-2xl transition-all duration-150"
            onMouseLeave={() => setActiveDropdown(null)}
          >
            <div className="max-w-[1340px] mx-auto px-6 sm:px-10 lg:px-12 py-10 grid grid-cols-2 md:grid-cols-4 gap-10">
              <div>
                <h4 className="text-[13px] font-semibold text-[#0a2540] mb-5 tracking-[-0.01em]">Documentation</h4>
                <ul className="space-y-3 text-[14px]">
                  <li><a href="#developers" className="text-[#635bff] hover:underline font-medium block tracking-[-0.01em]">Quickstarts &amp; Guides</a></li>
                  <li><a href="#developers" className="text-[#635bff] hover:underline font-medium block tracking-[-0.01em]">API Reference</a></li>
                  <li><a href="#developers" className="text-[#635bff] hover:underline font-medium block tracking-[-0.01em]">Hosted Checkout Integration</a></li>
                </ul>
              </div>
              <div>
                <h4 className="text-[13px] font-semibold text-[#0a2540] mb-5 tracking-[-0.01em]">Developer Tools</h4>
                <ul className="space-y-3 text-[14px]">
                  <li><a href="#developers" className="text-[#635bff] hover:underline font-medium block tracking-[-0.01em]">Sandbox Simulator</a></li>
                  <li><a href="#developers" className="text-[#635bff] hover:underline font-medium block tracking-[-0.01em]">Webhooks &amp; Event Logs</a></li>
                  <li><a href="#developers" className="text-[#635bff] hover:underline font-medium block tracking-[-0.01em]">SDKs &amp; Libraries</a></li>
                </ul>
              </div>
            </div>
          </div>
        )}
      </header>

      {/* Soft backdrop blur/overlay when dropdown is open */}
      {activeDropdown && (
        <div
          className="fixed inset-0 z-40 bg-black/10 backdrop-blur-[2px] transition-opacity"
          onClick={() => setActiveDropdown(null)}
        />
      )}
    </>
  );
};

export default YagyeNavbar;
